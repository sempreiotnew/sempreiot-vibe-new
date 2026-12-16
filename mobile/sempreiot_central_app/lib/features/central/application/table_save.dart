import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'central_mirror_viewer.dart';
import 'credentials_admin_provider.dart';
import 'safr_downlink_provider.dart';

// What was sent to the Central in this session and what came back for it:
// the ACK, then the Central's own table holding it. Every screen that
// changes something the Central keeps goes through a controller of this
// kind, and its sheet (table_send_sheet.dart) says only what it says.

/// The board's answer to a save.
/// [noTable]: ACK ok, and the table holding it never came back.
enum TableAck { waiting, ok, refused, noAnswer, noTable }

/// One save of this session (a SET, or a DEL when [value] is null) and
/// what came back for it.
@immutable
class TableSave<T> {
  const TableSave({
    required this.id,
    required this.value,
    this.ack = TableAck.waiting,
    this.refusal,
    this.centralAt,
  });

  /// The entry's key in its table (RULE_ID, ACTION_ID, a [SetupKey]).
  final Object id;
  final T? value;
  final TableAck ack;

  /// Why it was refused, or — on a phone — who did not answer.
  final String? refusal;

  /// When the table holding it arrived.
  final DateTime? centralAt;

  TableSave<T> copyWith(
          {TableAck? ack, String? refusal, DateTime? centralAt}) =>
      TableSave<T>(
        id: id,
        value: value,
        ack: ack ?? this.ack,
        refusal: refusal ?? this.refusal,
        centralAt: centralAt ?? this.centralAt,
      );
}

/// Why the board refused, in the words of these two tables.
String tableRefusalWords(SafrAckDetail d) => switch (d) {
      SafrAckDetail.unknownId => 'uma zona ou ação que a Central não tem',
      SafrAckDetail.tableFull => 'a Central não guarda mais nenhuma',
      SafrAckDetail.inUse => 'ainda usada por uma regra',
      SafrAckDetail.refused => 'é uma ação do sistema',
      _ => d.label,
    };

/// The saves of one table, one per id (the newest), and the sending.
abstract class TableSaveController<K extends Object, T extends Object>
    extends Notifier<Map<K, TableSave<T>>> {
  Timer? _ask;
  int _asked = 0;

  /// The SET / DEL itself is an acknowledged frame, sent again by the
  /// downlink until the Central's ACK. The table that confirms it is not:
  /// when it does not come back it is asked for again, this often and this
  /// many times — and only then.
  static const tableAskEvery = Duration(seconds: 5);
  static const tableAsks = 3;

  bool get _tableOwed =>
      state.values.any((s) => s.ack == TableAck.ok && s.centralAt == null);

  /// How long after the ACK the table is first asked for. The rules' and
  /// the actions' tables come by themselves: asked only when they did not.
  Duration get firstAsk => tableAskEvery;

  void _askAgain([Duration wait = tableAskEvery]) {
    _ask?.cancel();
    _ask = Timer(wait, () {
      if (!_tableOwed) return;
      if (_asked >= tableAsks) {
        state = {
          for (final e in state.entries)
            e.key: e.value.ack == TableAck.ok && e.value.centralAt == null
                ? e.value.copyWith(ack: TableAck.noTable)
                : e.value,
        };
        return;
      }
      _asked++;
      askTable();
      _askAgain();
    });
  }

  /// What the table holds for [id] right now.
  T? held(K id);
  void listenTable(void Function() onChange);
  Future<void> askTable();

  /// Whether what [held] says of [id] came from the Central after this
  /// save. A table the tablet itself never writes always does.
  bool fresh(K id) => true;

  String refusalWords(K id, T? value, SafrAckDetail d) => tableRefusalWords(d);

  /// The audit line of a save: its action and its detail.
  (String, Map<String, Object?>) auditOf(K id, T? value, T? before);

  @override
  Map<K, TableSave<T>> build() {
    // On a phone, another central opened: its tables have other saves.
    ref.watch(viewedCentralProvider);
    listenTable(tableChanged);
    ref.onDispose(() => _ask?.cancel());
    return const {};
  }

  /// Sends [value] (null = delete) with [by], and follows it. [actor]: who
  /// the audit names when it was a phone that asked (`remote:<name>`).
  @protected
  Future<LifecycleResult> send(
      K id, T? value, EditorRole role, Future<LifecycleResult> Function() by,
      {String? actor}) async {
    // A phone keeps no audit: the central that made the change does. Asked
    // now, not after the answer: the user may have left that central by then.
    final remote = ref.read(viewedCentralProvider) != null;
    final before = held(id);
    state = {...state, id: TableSave<T>(id: id, value: value)};
    final r = await by();
    final current = state[id];
    if (current != null && current.value == value) {
      state = {
        ...state,
        id: current.copyWith(
          ack: r.ok
              ? TableAck.ok
              : r.isSilent
                  ? TableAck.noAnswer
                  : TableAck.refused,
          refusal: r.ok
              ? null
              : r.words ??
                  (r.detail == null || r.detail == SafrAckDetail.none
                      ? null
                      : refusalWords(id, value, r.detail!)),
        ),
      };
      tableChanged();
      // ACKed and no table yet: ask for it once (the pages may have been
      // lost on the cable).
      if (r.ok && state[id]?.centralAt == null) {
        _asked = 0;
        _askAgain(firstAsk);
      }
    }
    if (!remote) {
      final (action, detail) = auditOf(id, value, before);
      await ref
          .read(appDatabaseProvider)
          .addAudit(actor ?? role.auditName, action, {...detail, 'ok': r.ok});
    }
    return r;
  }

  @protected
  void tableChanged() {
    var changed = false;
    final next = {...state};
    final now = DateTime.now().toUtc();
    for (final e in state.entries) {
      final s = e.value;
      if (s.centralAt == null &&
          s.ack != TableAck.refused &&
          fresh(e.key) &&
          held(e.key) == s.value) {
        // A table that came late still counts.
        next[e.key] = s.copyWith(
            centralAt: now,
            ack: s.ack == TableAck.noTable ? TableAck.ok : null);
        changed = true;
      }
    }
    if (changed) state = next;
    if (!next.values.any((s) => s.ack == TableAck.ok && s.centralAt == null)) {
      _ask?.cancel();
    }
  }
}
