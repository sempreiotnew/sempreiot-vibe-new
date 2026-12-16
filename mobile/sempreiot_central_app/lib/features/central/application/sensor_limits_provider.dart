import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/limits/sensor_limits.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'central_mirror_viewer.dart';
import 'config_link.dart';
import 'credentials_admin_provider.dart';
import 'safr_downlink_provider.dart';
import 'topology_provider.dart';

// The user's sensor limits on the tablet (protocol §15, v3.17; phase 4
// brief §9.2 item 5, §9.4): the board's table as it last sent it, each
// unit's effective limits, and the saves of this session with what came
// back for them. Nothing here is ever shown as confirmed before the board —
// and then the units — said so.

/// The board's limit table rows, live (DB `SensorLimits`).
final _limitRowsProvider = StreamProvider<List<SensorLimit>>(
    (ref) => ref.watch(appDatabaseProvider).watchSensorLimits());

/// The table's REV and when it arrived, live; null = never received.
final _limitMetaProvider = StreamProvider<({int rev, DateTime? at})?>(
    (ref) => ref.watch(appDatabaseProvider).watchTableMeta(limitTableMetaKey));

/// The board's limit table as the tablet holds it.
final limitTableProvider = Provider<LimitTable>((ref) {
  if (ref.watch(viewedCentralProvider) != null) {
    // A phone viewing a central: its table, through the mirror.
    return ref.watch(centralMirrorProvider.select((v) => v.config?.limits)) ??
        const LimitTable.unknown();
  }
  final rows = ref.watch(_limitRowsProvider).valueOrNull;
  final meta = ref.watch(_limitMetaProvider).valueOrNull;
  final rev = meta?.rev;
  if (rows == null || (rev == null && rows.isEmpty)) {
    return const LimitTable.unknown();
  }
  final zones = <int, SafrLimitValues>{};
  final units = <String, SafrLimitValues>{};
  for (final r in rows) {
    final v = SafrLimitValues(
      tempOn: r.flags & safrLimitFlagTemp != 0,
      tMinTenths: r.tMinTenths,
      tMaxTenths: r.tMaxTenths,
      humOn: r.flags & safrLimitFlagHum != 0,
      hMin: r.hMin,
      hMax: r.hMax,
    );
    if (r.scope == SafrLimitScope.zone.wire) {
      final id = int.tryParse(r.ref);
      if (id != null) zones[id] = v;
    } else if (r.scope == SafrLimitScope.unit.wire) {
      units[r.ref] = v;
    }
  }
  return LimitTable(rev: rev ?? 0, zones: zones, units: units, at: meta?.at);
});

/// A unit's effective limits (§15.1): its own entry, else its zone's, else
/// null — the limit lines of its chart.
final effectiveLimitsProvider =
    Provider.family<SafrLimitValues?, String>((ref, mac) {
  final table = ref.watch(limitTableProvider);
  int? zoneId;
  for (final n in ref.watch(topologyProvider)) {
    if (n.mac == mac) {
      zoneId = n.zoneId;
      break;
    }
  }
  return table.effective(mac, zoneId);
});

/// The units an entry reaches: for a zone, its units that take limits
/// (CAPS) and have no entry of their own; for a unit, that unit when it
/// takes limits. Retired units are not reached (§15.4).
List<TopologyNode> limitUnitsOf(
    LimitTarget target, List<TopologyNode> nodes, LimitTable table) {
  bool takes(TopologyNode n) => n.takesLimits && !n.retired;
  return [
    for (final n in nodes)
      if (n.layer != 0 &&
          takes(n) &&
          (target.isZone
              ? n.zoneId == target.zoneId && !table.units.containsKey(n.mac)
              : n.mac == target.mac))
        n,
  ];
}

final limitUnitsProvider =
    Provider.family<List<TopologyNode>, LimitTarget>((ref, target) {
  return limitUnitsOf(
      target, ref.watch(topologyProvider), ref.watch(limitTableProvider));
});

/// The board's answer to a save.
/// [noTable]: ACK ok, and the table holding it never came back.
enum LimitAck { waiting, ok, refused, noAnswer, noTable }

/// One save of this session (SET_LIMIT, or DEL_LIMIT when [values] is
/// null) and what came back for it.
class LimitSave {
  const LimitSave({
    required this.target,
    required this.values,
    required this.startedAt,
    this.ack = LimitAck.waiting,
    this.refusal,
    this.centralAt,
    this.armed = const {},
    this.done = const {},
    this.lastUnitAt,
  });

  final LimitTarget target;
  final SafrLimitValues? values;
  final DateTime startedAt;
  final LimitAck ack;
  final String? refusal;

  /// When the LIMIT_TABLE holding it arrived.
  final DateTime? centralAt;

  /// Units whose PENDING_LIMITS was seen set since the save left (or was
  /// already set then) — the board is sending them their limits.
  final Set<String> armed;

  /// Units seen clearing it after that: they acknowledged.
  final Set<String> done;
  final DateTime? lastUnitAt;

  bool get deleting => values == null;

  LimitSave copyWith({
    LimitAck? ack,
    String? refusal,
    DateTime? centralAt,
    Set<String>? armed,
    Set<String>? done,
    DateTime? lastUnitAt,
  }) =>
      LimitSave(
        target: target,
        values: values,
        startedAt: startedAt,
        ack: ack ?? this.ack,
        refusal: refusal ?? this.refusal,
        centralAt: centralAt ?? this.centralAt,
        armed: armed ?? this.armed,
        done: done ?? this.done,
        lastUnitAt: lastUnitAt ?? this.lastUnitAt,
      );
}

/// Where [save] stands, from what came back only.
LimitSaveStatus limitSaveStatus({
  required LimitSave save,
  required LimitTable table,
  required List<TopologyNode> units,
}) {
  final held = save.centralAt != null && table.holds(save.target, save.values);
  if (!held) {
    return switch (save.ack) {
      LimitAck.refused =>
        LimitSaveStatus(phase: LimitSavePhase.refused, refusal: save.refusal),
      LimitAck.noAnswer =>
        LimitSaveStatus(phase: LimitSavePhase.noAnswer, refusal: save.refusal),
      LimitAck.noTable => const LimitSaveStatus(phase: LimitSavePhase.noTable),
      _ => const LimitSaveStatus(phase: LimitSavePhase.sending),
    };
  }
  // Only units the board lists carry a flag that means something.
  final listed = [
    for (final n in units)
      if (n.boardState != null) n
  ];
  final done = [
    for (final n in listed)
      if (save.done.contains(n.mac) && !n.pendingLimits) n
  ];
  if (done.length == listed.length) {
    return LimitSaveStatus(
      phase: LimitSavePhase.done,
      unitsDone: done.length,
      unitsTotal: listed.length,
      at: listed.isEmpty ? save.centralAt : (save.lastUnitAt ?? save.centralAt),
    );
  }
  return LimitSaveStatus(
    phase: LimitSavePhase.units,
    unitsDone: done.length,
    unitsTotal: listed.length,
    batteryWaiting: listed.any((n) => n.isLeaf && !save.done.contains(n.mac)),
    at: save.centralAt,
  );
}

/// The saves of this session, one per entry (the newest), and the sending.
class LimitSaveController extends Notifier<Map<LimitTarget, LimitSave>> {
  Timer? _ask;
  int _asked = 0;
  Timer? _settle;

  /// How often the table is asked for again, and how many times, when the
  /// Central took a save and its table did not come back.
  static const tableAskEvery = Duration(seconds: 5);
  static const tableAsks = 3;

  /// After the Central's table came back: how long a unit's "waiting" flag
  /// has to show up. The Central raises it in the same breath as the table;
  /// a unit without it by then already holds these limits.
  static const unitsSettle = Duration(seconds: 6);

  @override
  Map<LimitTarget, LimitSave> build() {
    ref.listen<LimitTable>(
        limitTableProvider, (_, table) => _tableChanged(table));
    // On a phone: another central opened has other saves, and the units'
    // flags come with the snapshots (the tablet's ingest tells the rest).
    if (ref.watch(viewedCentralProvider) != null) {
      ref.listen<List<TopologyNode>>(topologyProvider, (prev, next) {
        final before = {
          for (final n in prev ?? const <TopologyNode>[]) n.mac: n.pendingLimits
        };
        for (final n in next) {
          if (before[n.mac] != null && before[n.mac] != n.pendingLimits) {
            pendingLimitsChanged(n.mac, n.pendingLimits);
          }
        }
      });
    }
    ref.onDispose(() {
      _ask?.cancel();
      _settle?.cancel();
    });
    return const {};
  }

  /// SET_LIMIT. The result is the board's ACK; the confirmation is the
  /// table that comes back (watched through [limitTableProvider]).
  Future<LifecycleResult> save(
      LimitTarget target, SafrLimitValues values, EditorRole role,
      {String? actor}) {
    return _send(target, values, role,
        () => ref.read(configLinkProvider).setLimit(target, values),
        actor: actor);
  }

  /// DEL_LIMIT: a unit back to its zone's default.
  Future<LifecycleResult> remove(LimitTarget target, EditorRole role,
      {String? actor}) {
    return _send(target, null, role,
        () => ref.read(configLinkProvider).deleteLimit(target),
        actor: actor);
  }

  /// An attempt more of the save this session made for [target]: the same
  /// SET_LIMIT again. The Central then sends every unit of it its limits at
  /// once (it does so for any SET_LIMIT it takes, §15.4) instead of at its
  /// once-a-minute pace. The save itself is not replaced: what the units
  /// already confirmed stays. Null = nothing to send again (no save, or a
  /// delete — a second DEL_LIMIT is refused, the entry is gone).
  Future<LifecycleResult?> resend(LimitTarget target) async {
    final values = state[target]?.values;
    if (values == null) return null;
    return ref.read(configLinkProvider).setLimit(target, values, again: true);
  }

  Future<LifecycleResult> _send(LimitTarget target, SafrLimitValues? values,
      EditorRole role, Future<LifecycleResult> Function() send,
      {String? actor}) async {
    // A phone keeps no audit: the central that made the change does. Asked
    // now, not after the answer: the user may have left that central by then.
    final remote = ref.read(viewedCentralProvider) != null;
    // Units already waiting for limits are being sent them: their clear
    // counts from now.
    final armed = {
      for (final n in ref.read(topologyProvider))
        if (n.pendingLimits) n.mac
    };
    _put(LimitSave(
      target: target,
      values: values,
      startedAt: DateTime.now().toUtc(),
      armed: armed,
    ));
    final r = await send();
    final current = state[target];
    if (current != null && current.values == values) {
      _put(current.copyWith(
        ack: r.ok
            ? LimitAck.ok
            : r.isSilent
                ? LimitAck.noAnswer
                : LimitAck.refused,
        refusal: r.ok
            ? null
            : r.words ??
                (r.detail == null || r.detail == SafrAckDetail.none
                    ? null
                    : r.detail!.label),
      ));
      _tableChanged(ref.read(limitTableProvider));
      // ACKed and no table yet: ask for it once (the pages may have been
      // lost on the cable).
      if (r.ok && state[target]?.centralAt == null) {
        _asked = 0;
        _askAgain();
      }
    }
    if (remote) return r;
    await ref.read(appDatabaseProvider).addAudit(
      actor ?? role.auditName,
      values == null ? 'limit_delete' : 'limit_set',
      {
        'target': '$target',
        if (values != null) ...{
          'flags': values.flags,
          't_min': values.tMinTenths,
          't_max': values.tMaxTenths,
          'h_min': values.hMin,
          'h_max': values.hMax,
        },
        'ok': r.ok,
      },
    );
    return r;
  }

  void _put(LimitSave s) => state = {...state, s.target: s};

  bool get _tableOwed =>
      state.values.any((s) => s.ack == LimitAck.ok && s.centralAt == null);

  /// The Central took a save and its table is not here: ask for it, a few
  /// times (the pages are not acknowledged frames: one may be lost on the
  /// cable). Then say so and stop — never "Enviando…" for ever.
  void _askAgain() {
    _ask?.cancel();
    _ask = Timer(tableAskEvery, () {
      if (!_tableOwed) return;
      if (_asked >= tableAsks) {
        state = {
          for (final e in state.entries)
            e.key: e.value.ack == LimitAck.ok && e.value.centralAt == null
                ? e.value.copyWith(ack: LimitAck.noTable)
                : e.value,
        };
        return;
      }
      _asked++;
      ref.read(configLinkProvider).askLimits();
      _askAgain();
    });
  }

  /// [unitsSettle] after a table arrived: a unit the entry reaches whose
  /// flag is not raised holds the limits already (it confirmed before this
  /// tablet saw the flag, or nothing changed for it).
  void _settleUnits() {
    final nodes = ref.read(topologyProvider);
    final table = ref.read(limitTableProvider);
    final now = DateTime.now().toUtc();
    var changed = false;
    final next = {...state};
    for (final e in state.entries) {
      final s = e.value;
      if (s.centralAt == null || !table.holds(s.target, s.values)) continue;
      final quiet = {
        for (final n in limitUnitsOf(s.target, nodes, table))
          if (!n.pendingLimits && !s.done.contains(n.mac)) n.mac
      };
      if (quiet.isEmpty) continue;
      next[e.key] = s.copyWith(
        armed: {...s.armed, ...quiet},
        done: {...s.done, ...quiet},
        lastUnitAt: s.lastUnitAt ?? now,
      );
      changed = true;
    }
    if (changed) state = next;
  }

  void _tableChanged(LimitTable table) {
    var changed = false;
    final next = {...state};
    final now = DateTime.now().toUtc();
    for (final e in state.entries) {
      final s = e.value;
      if (s.centralAt == null &&
          s.ack != LimitAck.refused &&
          table.holds(s.target, s.values)) {
        // A table that came late still counts.
        next[e.key] = s.copyWith(
            centralAt: now,
            ack: s.ack == LimitAck.noTable ? LimitAck.ok : null);
        changed = true;
      }
    }
    if (changed) {
      state = next;
      _settle?.cancel();
      _settle = Timer(unitsSettle, _settleUnits);
    }
    // Every acknowledged save is held: no need to ask for the table again.
    if (!next.values.any((s) => s.ack == LimitAck.ok && s.centralAt == null)) {
      _ask?.cancel();
    }
  }

  /// From the ingest: a unit's PENDING_LIMITS changed (§15.4).
  void pendingLimitsChanged(String mac, bool pending) {
    if (state.isEmpty) return;
    final now = DateTime.now().toUtc();
    state = {
      for (final e in state.entries)
        e.key: pending
            ? e.value.copyWith(
                armed: {...e.value.armed, mac},
                done: {...e.value.done}..remove(mac),
              )
            : e.value.armed.contains(mac)
                ? e.value
                    .copyWith(done: {...e.value.done, mac}, lastUnitAt: now)
                : e.value,
    };
  }
}

final limitSaveProvider =
    NotifierProvider<LimitSaveController, Map<LimitTarget, LimitSave>>(
        LimitSaveController.new);

/// What the screen says of an entry: its save of this session, or — with
/// none — what the table and the units' flags say. Null = nothing to say.
final limitStatusProvider =
    Provider.family<LimitSaveStatus?, LimitTarget>((ref, target) {
  final table = ref.watch(limitTableProvider);
  final units = ref.watch(limitUnitsProvider(target));
  final save = ref.watch(limitSaveProvider)[target];
  if (save != null) {
    return limitSaveStatus(save: save, table: table, units: units);
  }
  return limitRestingStatus(
    held: table.of(target) != null,
    tableAt: table.at,
    units: [
      for (final n in units)
        LimitUnit(
          mac: n.mac,
          pendingLimits: n.pendingLimits,
          battery: n.isLeaf,
          inBoardTable: n.boardState != null,
        ),
    ],
  );
});
