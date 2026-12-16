import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/rules/cause_rules.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'central_mirror_viewer.dart';
import 'config_link.dart';
import 'credentials_admin_provider.dart';
import 'device_command_provider.dart';
import 'safr_downlink_provider.dart';
import 'table_save.dart';
import 'topology_provider.dart';

export 'table_save.dart';

// Rules and actions on the tablet (protocol §14.3–§14.12, v3.18; phase 4
// brief §9.13): the board's two tables as it last sent them, the units as
// the rules see them, the saves of this session with what came back for
// them, and the dry run. Nothing here is ever shown as confirmed before the
// board's table said so.

final _ruleRowsProvider = StreamProvider<List<CauseRule>>(
    (ref) => ref.watch(appDatabaseProvider).watchCauseRules());

final _actionRowsProvider = StreamProvider<List<RuleAction>>(
    (ref) => ref.watch(appDatabaseProvider).watchRuleActions());

/// A mirrored table's REV and when it arrived, live; null = never received.
final _tableMetaProvider =
    StreamProvider.family<({int rev, DateTime? at})?, String>(
        (ref, key) => ref.watch(appDatabaseProvider).watchTableMeta(key));

/// The board's rule table as the tablet holds it. Unknown until the board
/// answered GET_RULES once — a board that never does runs older firmware.
/// On a phone viewing a central: that central's table, as its mirror sent
/// it (docs/cloud/central-mirror.md §4.8); so is every table below.
final ruleTableProvider = Provider<RuleTable>((ref) {
  if (ref.watch(viewedCentralProvider) != null) {
    return ref.watch(centralMirrorProvider.select((v) => v.config?.rules)) ??
        const RuleTable.unknown();
  }
  final rows = ref.watch(_ruleRowsProvider).valueOrNull;
  final meta = ref.watch(_tableMetaProvider(ruleTableMetaKey)).valueOrNull;
  if (rows == null || meta == null) return const RuleTable.unknown();
  return RuleTable(rev: meta.rev, at: meta.at, rules: [
    for (final r in rows)
      if (SafrRule.parse(r.record) case final rule?) rule,
  ]);
});

/// The board's user actions as the tablet holds them.
final actionTableProvider = Provider<ActionTable>((ref) {
  if (ref.watch(viewedCentralProvider) != null) {
    return ref.watch(centralMirrorProvider.select((v) => v.config?.actions)) ??
        const ActionTable.unknown();
  }
  final rows = ref.watch(_actionRowsProvider).valueOrNull;
  final meta = ref.watch(_tableMetaProvider(actionTableMetaKey)).valueOrNull;
  if (rows == null || meta == null) return const ActionTable.unknown();
  return ActionTable(rev: meta.rev, at: meta.at, actions: [
    for (final r in rows)
      SafrAction(
        id: r.actionId,
        kind: r.kind,
        mode: r.mode,
        durationS: r.durationS,
        name: r.name,
      ),
  ]);
});

/// A unit as the rules see it. The Central itself (layer 0) is never one.
RuleUnit ruleUnitOf(TopologyNode n) => RuleUnit(
      mac: n.mac,
      name: n.name?.isNotEmpty == true ? n.name! : n.mac,
      zoneId: n.zoneId ?? 0,
      hasSounder: n.hasSounder,
      measuresTemp: (n.caps ?? 0) & SafrCaps.temperature != 0,
      measuresHumidity: (n.caps ?? 0) & SafrCaps.humidity != 0,
      // A unit that states its CAPS and has no sensor at all only reacts.
      canAlarm: n.caps == null
          ? n.productCode != 0x0201
          : n.caps! &
                  (SafrCaps.smoke | SafrCaps.temperature | SafrCaps.humidity) !=
              0,
      retired: n.retired,
      battery: n.isLeaf,
    );

/// Every unit of the installation but the Central, retired ones included
/// (a rule naming one is a fault to show, not a row to hide).
final ruleNodesProvider = Provider<List<TopologyNode>>((ref) => [
      for (final n in ref.watch(topologyProvider))
        if (n.layer != 0) n,
    ]);

final ruleUnitsProvider = Provider<List<RuleUnit>>(
    (ref) => [for (final n in ref.watch(ruleNodesProvider)) ruleUnitOf(n)]);

// ── Saves ──────────────────────────────────────────────────────────────────

/// Where an entry stands: its draft, its save of this session, or — with
/// neither — what the table holds. Null = the Central holds nothing and
/// nothing was typed. [tableAt]: when the Central last sent the table — the
/// moment said for an entry no save of this session touched.
TableSyncStatus? tableSyncStatus<T>({
  required T? held,
  required T? draft,
  required TableSave<T>? save,
  bool off = false,
  DateTime? tableAt,
}) {
  if (draft != null && draft != held) {
    // Typed after (or instead of) the last save.
    if (save == null || save.value != draft) {
      return const TableSyncStatus(TableSyncPhase.draft);
    }
  }
  if (save != null) {
    final confirmed = save.centralAt != null && held == save.value;
    if (!confirmed) {
      return switch (save.ack) {
        TableAck.refused =>
          TableSyncStatus(TableSyncPhase.refused, refusal: save.refusal),
        TableAck.noAnswer =>
          TableSyncStatus(TableSyncPhase.noAnswer, refusal: save.refusal),
        TableAck.noTable => const TableSyncStatus(TableSyncPhase.noTable),
        _ => const TableSyncStatus(TableSyncPhase.sending),
      };
    }
    if (held == null) return null; // deleted, and the table says so
    return TableSyncStatus(TableSyncPhase.confirmed,
        at: save.centralAt, off: off);
  }
  if (held == null) return null;
  return TableSyncStatus(TableSyncPhase.confirmed, at: tableAt, off: off);
}

String _hex(List<int> b) =>
    b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();

/// SET_RULE / DEL_RULE of this session. The result of a call is the board's
/// ACK; the confirmation is the RULE_TABLE that comes back.
class RuleSaveController extends TableSaveController<int, SafrRule> {
  Future<LifecycleResult> save(SafrRule rule, EditorRole role,
          {String? actor}) =>
      send(
          rule.id, rule, role, () => ref.read(configLinkProvider).setRule(rule),
          actor: actor);

  Future<LifecycleResult> remove(int ruleId, EditorRole role,
          {String? actor}) =>
      send(ruleId, null, role,
          () => ref.read(configLinkProvider).deleteRule(ruleId),
          actor: actor);

  @override
  SafrRule? held(int id) => ref.read(ruleTableProvider).byId(id);

  @override
  void listenTable(void Function() onChange) =>
      ref.listen<RuleTable>(ruleTableProvider, (_, __) => onChange());

  @override
  Future<void> askTable() => ref.read(configLinkProvider).askRules();

  @override
  (String, Map<String, Object?>) auditOf(
          int id, SafrRule? value, SafrRule? before) =>
      value == null
          ? ('rule_delete', {'id': id})
          : (
              'rule_set',
              {
                'id': id,
                'enabled': value.enabled,
                'record': _hex(value.build()),
              }
            );
}

final ruleSaveProvider =
    NotifierProvider<RuleSaveController, Map<int, TableSave<SafrRule>>>(
        RuleSaveController.new);

/// SET_ACTION / DEL_ACTION of this session.
class ActionSaveController extends TableSaveController<int, SafrAction> {
  Future<LifecycleResult> save(SafrAction action, EditorRole role,
          {String? actor}) =>
      send(action.id, action, role,
          () => ref.read(configLinkProvider).setAction(action),
          actor: actor);

  Future<LifecycleResult> remove(int actionId, EditorRole role,
          {String? actor}) =>
      send(actionId, null, role,
          () => ref.read(configLinkProvider).deleteAction(actionId),
          actor: actor);

  @override
  SafrAction? held(int id) => ref.read(actionTableProvider).user(id);

  @override
  void listenTable(void Function() onChange) =>
      ref.listen<ActionTable>(actionTableProvider, (_, __) => onChange());

  @override
  Future<void> askTable() => ref.read(configLinkProvider).askActions();

  @override
  (String, Map<String, Object?>) auditOf(
          int id, SafrAction? value, SafrAction? before) =>
      value == null
          ? ('action_delete', {'id': id})
          : (
              'action_set',
              {
                'id': id,
                'name': value.name,
                'mode': value.mode,
                'duration_s': value.durationS,
              }
            );
}

final actionSaveProvider =
    NotifierProvider<ActionSaveController, Map<int, TableSave<SafrAction>>>(
        ActionSaveController.new);

// ── Dry run (§14.7) ────────────────────────────────────────────────────────

/// How long a dry run's line stays on screen: as long as the IDENTIFY
/// blink it asks for.
const dryRunSeconds = identifyBlinkSeconds;

/// A dry run in progress: who it was for and how many units were sent
/// IDENTIFY. [key]: `rule:<id>` or `action:<id>`.
@immutable
class DryRun {
  const DryRun({required this.key, required this.sent, required this.taken});

  final String key;

  /// Units the IDENTIFY was sent to.
  final int sent;

  /// Of those, how many the Central confirmed taking so far.
  final int taken;

  /// "Teste: 2 sirenes piscando, sem som…" — nothing sounds.
  String get text => sent == 0
      ? 'Teste: nenhuma sirene alcançada, nada foi enviado.'
      : 'Teste: ${sirenCount(sent)} piscando, sem som… '
          '(a Central aceitou $taken de $sent)';
}

/// "Testar sem som" (§14.7): the tablet resolves the outputs itself and
/// sends IDENTIFY to each — the same command as "Identificar" on a unit
/// (`deviceCommandProvider`), so each unit's LED on screen starts its blue
/// blink when the unit's own ACK says it has it. Nothing sounds; one run at
/// a time on screen.
class DryRunController extends StateNotifier<DryRun?> {
  DryRunController(this._ref) : super(null);

  final Ref _ref;
  Timer? _clear;

  Future<void> run(String key, List<String> macs) async {
    _clear?.cancel();
    var run = DryRun(key: key, sent: macs.length, taken: 0);
    state = run;
    _clear = Timer(const Duration(seconds: dryRunSeconds), () {
      if (mounted && state?.key == key) state = null;
    });
    final commands = _ref.read(deviceCommandProvider.notifier);
    await Future.wait([
      for (final mac in macs)
        commands.run(mac, DeviceCommandKind.identify).then((ok) {
          if (!ok || !mounted || !identical(state, run)) return;
          run = DryRun(key: key, sent: run.sent, taken: run.taken + 1);
          state = run;
        }),
    ]);
  }

  @override
  void dispose() {
    _clear?.cancel();
    super.dispose();
  }
}

final dryRunProvider =
    StateNotifierProvider<DryRunController, DryRun?>(DryRunController.new);
