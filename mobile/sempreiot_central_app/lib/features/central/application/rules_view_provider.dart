import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/rules/cause_rules.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'cause_rules_provider.dart';
import 'device_labels_provider.dart';
import 'serial_link_provider.dart';
import 'topology_provider.dart';

// What the "O que acontece" and "Ações" tabs show (phase 4 brief §9.4):
// the Central's tables merged with what was typed here and not sent yet,
// each rule with its number, its words, the outputs it reaches, what is
// wrong with it and where its save stands. The widgets only draw this.

/// Rules typed here that the Central does not hold (yet): a changed rule,
/// or a new one under the RULE_ID the tablet chose for it. Lives while
/// "Configuração do sistema" is open.
final ruleDraftsProvider =
    StateProvider.autoDispose<Map<int, SafrRule>>((_) => const {});

/// The same for the user actions.
final actionDraftsProvider =
    StateProvider.autoDispose<Map<int, SafrAction>>((_) => const {});

/// The rule in the editor (its RULE_ID); null = the first of the list.
final ruleSelectionProvider = StateProvider.autoDispose<int?>((_) => null);

/// The action in the editor; null = the first of the user's, else the
/// first built-in.
final actionSelectionProvider = StateProvider.autoDispose<int?>((_) => null);

/// Why nothing can be changed right now; null = it can. Viewing is always
/// possible.
final configWriteBlockProvider = Provider.autoDispose<String?>((ref) {
  final linkUp = ref.watch(serialLinkProvider) == SerialLinkStatus.connected;
  if (!linkUp) {
    return 'Central desconectada: só leitura. Conecte o cabo USB para '
        'alterar.';
  }
  if (!ref.watch(ruleTableProvider).known ||
      !ref.watch(actionTableProvider).known) {
    return rulesNeedFirmwareText;
  }
  // A fire alarm is on: what the sirens do does not move under it
  // (2026-12-02). A limit warning does not lock (it may last for days), and
  // neither does a siren that is only sounding ("Sirene acionada").
  if (ref.watch(fireAlarmActiveProvider)) return rulesFireLockText;
  return null;
});

/// A detector is held in a fire alarm (smoke, heat, a cause this tablet
/// does not know) — never a siren's own "Sirene acionada", never a removed
/// unit.
final fireAlarmActiveProvider = Provider.autoDispose<bool>((ref) => ref
    .watch(topologyProvider)
    .any((n) =>
        n.layer != 0 &&
        !n.retired &&
        n.alarmLatched &&
        n.alarmCode != SafrEventCode.sounderOn));

const rulesFireLockText =
    'Há alarme de incêndio ativo: as regras e as ações ficam travadas. '
    'Rearme o alarme para alterar.';

/// Names of the units with a limit warning raised right now. A rule fires
/// when a warning starts: one changed meanwhile takes effect at the next.
final limitWarningNowProvider = Provider.autoDispose<List<String>>((ref) => [
      for (final n in ref.watch(topologyProvider))
        if (n.layer != 0 && !n.retired && n.limitWarnings != 0)
          n.name?.isNotEmpty == true ? n.name! : n.mac,
    ]);

/// A Central that never answers GET_RULES / GET_ACTIONS runs firmware
/// older than protocol 3.18: said, never shown as an empty list.
const rulesNeedFirmwareText =
    'A Central ainda não enviou as regras e as ações. Se isto não mudar em '
    'alguns segundos, a Central precisa do firmware novo (protocolo 3.18).';

/// One rule as the screens draw it.
class RuleRow {
  const RuleRow({
    required this.number,
    required this.rule,
    required this.stored,
    required this.status,
    required this.faults,
    required this.outputs,
    required this.action,
    required this.cause,
    required this.where,
    required this.effects,
    required this.conditions,
    required this.duration,
    this.dryRun,
  });

  /// Its place in the list, 1-based — how every screen names it.
  final int number;

  /// What is shown: the draft when there is one, else the Central's.
  final SafrRule rule;

  /// What the Central holds; null = not there yet.
  final SafrRule? stored;
  final TableSyncStatus? status;

  /// It names something that is no longer there.
  final List<String> faults;

  /// The units it acts on, resolved by the tablet (§14.7).
  final List<RuleUnit> outputs;

  /// Null = its action does not exist.
  final ActionSpec? action;
  final String cause;
  final String where;
  final List<String> effects;
  final List<String> conditions;
  final String duration;
  final DryRun? dryRun;

  int get id => rule.id;

  /// Something typed that the Central does not hold.
  bool get dirty => stored != rule;

  /// Not (yet) exactly this on the Central: dashed on the Matriz.
  bool get unconfirmed => dirty || (status?.pending ?? false);

  /// "Regra 3 · Incêndio · Zona A".
  String get oneLine => ruleOneLine(number, rule, where);
}

/// Every rule: the Central's merged with the drafts, by RULE_ID.
final ruleRowsProvider = Provider.autoDispose<List<RuleRow>>((ref) {
  final table = ref.watch(ruleTableProvider);
  final actions = ref.watch(actionTableProvider);
  final actionDrafts = ref.watch(actionDraftsProvider);
  final drafts = ref.watch(ruleDraftsProvider);
  final saves = ref.watch(ruleSaveProvider);
  final units = ref.watch(ruleUnitsProvider);
  final labels = ref.watch(labelIndexProvider);
  final dryRun = ref.watch(dryRunProvider);
  final zones = labels.of(SafrLabelKind.zone);
  final zoneIds = {for (final z in zones) z.id};

  String? zoneName(int id) => labels.name(SafrLabelKind.zone, id);
  String? unitName(String mac) {
    for (final u in units) {
      if (u.mac == mac) return u.name;
    }
    return null;
  }

  final ids = {...table.rules.map((r) => r.id), ...drafts.keys}.toList()
    ..sort();
  var number = 0;
  return [
    for (final id in ids)
      () {
        number++;
        final stored = table.byId(id);
        final rule = drafts[id] ?? stored!;
        // An action typed here and not saved yet still has a name to show.
        final action = actions.spec(rule.actionId) ??
            (actionDrafts[rule.actionId] == null
                ? null
                : actionSpecOf(actionDrafts[rule.actionId]!));
        return RuleRow(
          number: number,
          rule: rule,
          stored: stored,
          status: tableSyncStatus<SafrRule>(
            held: stored,
            draft: drafts[id],
            save: saves[id],
            off: stored != null && !stored.enabled,
          ),
          faults: ruleFaults(rule,
              units: units, zoneIds: zoneIds, actions: actions),
          outputs: ruleOutputs(rule, units),
          action: action,
          cause: ruleCauseLabel(rule),
          where:
              selectorWhere(rule.cause, zoneName: zoneName, unitName: unitName),
          effects: [
            for (final e in rule.effects)
              selectorOutput(e, zoneName: zoneName, unitName: unitName),
          ],
          conditions: [
            for (final c in rule.conditions)
              conditionLabel(c, unitName: unitName),
          ],
          duration: ruleDurationLabel(rule, action),
          dryRun: dryRun?.key == 'rule:$id' ? dryRun : null,
        );
      }(),
  ];
});

/// One action as the Ações tab draws it.
class ActionRow {
  const ActionRow({
    required this.spec,
    required this.user,
    required this.stored,
    required this.status,
    required this.usedBy,
    required this.usedOnCentral,
    this.dryRun,
  });

  final ActionSpec spec;

  /// The record in the editor (the draft, else the Central's); null for a
  /// built-in action.
  final SafrAction? user;
  final SafrAction? stored;
  final TableSyncStatus? status;

  /// The rules naming it, as the list shows them.
  final List<String> usedBy;

  /// How many rules the Central holds name it: with any, DEL_ACTION would
  /// be refused.
  final int usedOnCentral;
  final DryRun? dryRun;

  int get id => spec.id;
  bool get dirty => user != null && user != stored;
}

/// The built-in actions, then the user's (the Central's merged with the
/// drafts, by id).
final actionRowsProvider = Provider.autoDispose<List<ActionRow>>((ref) {
  final table = ref.watch(actionTableProvider);
  final drafts = ref.watch(actionDraftsProvider);
  final saves = ref.watch(actionSaveProvider);
  final rules = ref.watch(ruleRowsProvider);
  final ruleTable = ref.watch(ruleTableProvider);
  final dryRun = ref.watch(dryRunProvider);

  List<String> usedBy(int id) => [
        for (final r in rules)
          if (r.rule.actionId == id) r.oneLine,
      ];
  int onCentral(int id) =>
      ruleTable.rules.where((r) => r.actionId == id).length;
  DryRun? run(int id) => dryRun?.key == 'action:$id' ? dryRun : null;

  final ids = {...table.actions.map((a) => a.id), ...drafts.keys}.toList()
    ..sort();
  return [
    for (final b in builtinActions)
      ActionRow(
        spec: b,
        user: null,
        stored: null,
        status: null,
        usedBy: usedBy(b.id),
        usedOnCentral: onCentral(b.id),
        dryRun: run(b.id),
      ),
    for (final id in ids)
      () {
        final stored = table.user(id);
        final user = drafts[id] ?? stored!;
        return ActionRow(
          spec: actionSpecOf(user),
          user: user,
          stored: stored,
          status: tableSyncStatus<SafrAction>(
              held: stored, draft: drafts[id], save: saves[id]),
          usedBy: usedBy(id),
          usedOnCentral: onCentral(id),
          dryRun: run(id),
        );
      }(),
  ];
});
