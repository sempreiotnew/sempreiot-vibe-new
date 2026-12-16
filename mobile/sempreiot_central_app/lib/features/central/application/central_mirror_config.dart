import 'dart:convert';

import '../domain/limits/sensor_limits.dart';
import '../domain/rules/cause_rules.dart';
import '../domain/rules/rule_runs.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'central_mirror_codec.dart' show mirrorVersion;
import 'device_labels_provider.dart';

// "Automação" on the wire (docs/cloud/central-mirror.md §4.8): the tables
// the board confirmed, central → phones, and one change of them,
// phone → central. A rule, an action and a limit travel as the protocol's
// own record (§14, §15) in base64: one encoder and one parser for the
// cable and for the cloud.

/// What the central holds of "Automação", as its board last sent it.
class MirrorConfig {
  const MirrorConfig({
    this.labels = const LabelIndex.empty(),
    this.rules = const RuleTable.unknown(),
    this.actions = const ActionTable.unknown(),
    this.limits = const LimitTable.unknown(),
    this.runs = const [],
  });

  final LabelIndex labels;
  final RuleTable rules;
  final ActionTable actions;
  final LimitTable limits;

  /// The last reports of what the board did with a rule (RULE_EVENT).
  final List<RuleRun> runs;

  /// The very same tables: nothing to look at again.
  bool sameAs(MirrorConfig? o) =>
      o != null &&
      identical(o.labels, labels) &&
      identical(o.rules, rules) &&
      identical(o.actions, actions) &&
      identical(o.limits, limits) &&
      identical(o.runs, runs);
}

/// Reports sent with the tables: more than a rule run ever needs to be
/// drawn, few enough to stay small.
const mirrorConfigRuns = 10;

/// Sent on `{id}/state` beside the snapshots: the topic every phone with
/// access already receives. An older app finds no units in it and ignores
/// it. Says nothing of when it was sent: the same tables, the same text.
String encodeMirrorConfig(MirrorConfig c) => jsonEncode({
      'v': mirrorVersion,
      'type': 'config',
      'labels': [
        for (final kind in SafrLabelKind.values)
          for (final l in c.labels.of(kind)) [kind.wire, l.id, l.name],
      ],
      if (c.rules.known)
        'rules': _table(c.rules.rev!, c.rules.at,
            [for (final r in c.rules.rules) base64Encode(r.build())]),
      if (c.actions.known)
        'actions': _table(c.actions.rev!, c.actions.at,
            [for (final a in c.actions.actions) base64Encode(a.build())]),
      if (c.limits.known)
        'limits': _table(c.limits.rev!, c.limits.at, [
          for (final e in c.limits.zones.entries)
            base64Encode(LimitTarget.zone(e.key).limit(e.value).build()),
          for (final e in c.limits.units.entries)
            base64Encode(LimitTarget.unit(e.key).limit(e.value).build()),
        ]),
      'runs': [
        for (final r in c.runs.take(mirrorConfigRuns))
          [
            r.id,
            r.at.toUtc().toIso8601String(),
            r.ruleId,
            r.what.wire,
            r.causeMac,
            r.code.wire,
            r.seconds,
            r.units,
          ],
      ],
    });

Map<String, Object?> _table(int rev, DateTime? at, List<String> records) => {
      'rev': rev,
      if (at != null) 'at': at.toUtc().toIso8601String(),
      'r': records,
    };

({int rev, DateTime? at, List<String> r})? _readTable(Object? raw) {
  if (raw is! Map || raw['rev'] is! num || raw['r'] is! List) return null;
  final at = raw['at'];
  return (
    rev: (raw['rev'] as num).toInt(),
    at: at is String ? DateTime.tryParse(at) : null,
    r: [
      for (final e in raw['r'] as List)
        if (e is String) e
    ],
  );
}

/// Null on anything that is not the tables.
MirrorConfig? decodeMirrorConfig(String payload) {
  try {
    final map = jsonDecode(payload);
    if (map is! Map || map['v'] != mirrorVersion || map['type'] != 'config') {
      return null;
    }
    final rules = _readTable(map['rules']);
    final actions = _readTable(map['actions']);
    final limits = _readTable(map['limits']);
    final zones = <int, SafrLimitValues>{};
    final units = <String, SafrLimitValues>{};
    for (final e in limits?.r ?? const <String>[]) {
      final l = SafrLimit.parse(base64Decode(e));
      if (l == null) continue;
      if (l.zoneId case final zone?) zones[zone] = l.values;
      if (l.mac case final mac?) units[mac] = l.values;
    }
    return MirrorConfig(
      labels: LabelIndex({
        for (final l in map['labels'] as List? ?? const [])
          if (l is List && l.length == 3)
            ((l[0] as num).toInt(), (l[1] as num).toInt()): l[2] as String,
      }),
      rules: rules == null
          ? const RuleTable.unknown()
          : RuleTable(rev: rules.rev, at: rules.at, rules: [
              for (final e in rules.r)
                if (SafrRule.parse(base64Decode(e)) case final rule?) rule,
            ]),
      actions: actions == null
          ? const ActionTable.unknown()
          : ActionTable(rev: actions.rev, at: actions.at, actions: [
              for (final e in actions.r)
                if (SafrAction.parse(base64Decode(e)) case final action?)
                  action,
            ]),
      limits: limits == null
          ? const LimitTable.unknown()
          : LimitTable(
              rev: limits.rev, at: limits.at, zones: zones, units: units),
      runs: [
        for (final r in map['runs'] as List? ?? const [])
          if (_readRun(r) case final run?) run,
      ],
    );
  } catch (_) {
    return null;
  }
}

RuleRun? _readRun(Object? raw) {
  if (raw is! List || raw.length < 8) return null;
  final at = DateTime.tryParse(raw[1] as String);
  final what = SafrRuleEventWhat.fromWire((raw[3] as num).toInt());
  if (at == null || what == null) return null;
  return RuleRun(
    id: (raw[0] as num).toInt(),
    at: at,
    ruleId: (raw[2] as num).toInt(),
    what: what,
    causeMac: raw[4] as String,
    code: SafrEventCode.fromWire((raw[5] as num).toInt()),
    seconds: (raw[6] as num).toInt(),
    units: [for (final m in raw[7] as List) m as String],
  );
}

// ── One change, phone → central ────────────────────────────────────────────

/// One change of what the board keeps. `was` is what the phone's copy held
/// when the user saved: the central refuses the change when its own table
/// says something else by then, so two people never overwrite each other
/// without knowing.
sealed class ConfigChange {
  const ConfigChange();
}

/// SET_RULE, or DEL_RULE with [value] null.
class RuleChange extends ConfigChange {
  const RuleChange(this.id, this.value, {this.was});
  final int id;
  final SafrRule? value;
  final SafrRule? was;
}

/// SET_ACTION, or DEL_ACTION with [value] null.
class ActionChange extends ConfigChange {
  const ActionChange(this.id, this.value, {this.was});
  final int id;
  final SafrAction? value;
  final SafrAction? was;
}

/// SET_LIMIT, or DEL_LIMIT with [value] null. [again]: one attempt more of
/// a save already made, for the units that did not confirm it.
class LimitChange extends ConfigChange {
  const LimitChange(this.target, this.value, {this.was, this.again = false});
  final LimitTarget target;
  final SafrLimitValues? value;
  final SafrLimitValues? was;
  final bool again;
}

/// SET_LABEL, or DEL_LABEL with [value] null.
class LabelChange extends ConfigChange {
  const LabelChange(this.kind, this.id, this.value, {this.was});
  final SafrLabelKind kind;
  final int id;
  final String? value;
  final String? was;
}

/// A unit's zone and endereçamento (0 = none).
class PlaceChange extends ConfigChange {
  const PlaceChange(this.mac, this.value, {required this.was});
  final String mac;
  final (int, int) value;
  final (int, int) was;
}

/// A change with who asks: [id] pairs the central's `config_answer` with
/// it, [name] is the label the audit shows.
class MirrorConfigCommand {
  const MirrorConfigCommand(
      {required this.id, required this.change, this.name});
  final String id;
  final ConfigChange change;
  final String? name;
}

String encodeMirrorConfigCommand(
    {required String id, required ConfigChange change, String? name}) {
  String? limit(LimitTarget t, SafrLimitValues? v) =>
      v == null ? null : base64Encode(t.limit(v).build());
  final fields = switch (change) {
    RuleChange c => {
        'type': c.value == null ? 'rule_del' : 'rule_set',
        'ref': c.id,
        'value': c.value == null ? null : base64Encode(c.value!.build()),
        'was': c.was == null ? null : base64Encode(c.was!.build()),
      },
    ActionChange c => {
        'type': c.value == null ? 'action_del' : 'action_set',
        'ref': c.id,
        'value': c.value == null ? null : base64Encode(c.value!.build()),
        'was': c.was == null ? null : base64Encode(c.was!.build()),
      },
    LimitChange c => {
        'type': c.value == null ? 'limit_del' : 'limit_set',
        'ref': c.target.zoneId ?? c.target.mac,
        'value': limit(c.target, c.value),
        'was': limit(c.target, c.was),
        if (c.again) 'again': true,
      },
    LabelChange c => {
        'type': c.value == null ? 'label_del' : 'label_set',
        'kind': c.kind.wire,
        'ref': c.id,
        'value': c.value,
        'was': c.was,
      },
    PlaceChange c => {
        'type': 'unit_place',
        'ref': c.mac,
        'value': [c.value.$1, c.value.$2],
        'was': [c.was.$1, c.was.$2],
      },
  };
  return jsonEncode({
    'v': mirrorVersion,
    'id': id,
    for (final e in fields.entries)
      if (e.value != null) e.key: e.value,
    if (name != null && name.isNotEmpty) 'name': name,
  });
}

/// Null = not a change of "Automação", or malformed (a record that does
/// not parse, or that names another entry than the message does).
MirrorConfigCommand? decodeMirrorConfigCommand(String payload) {
  try {
    final map = jsonDecode(payload);
    if (map is! Map || map['v'] != mirrorVersion || map['id'] is! String) {
      return null;
    }
    final change = _readChange(map);
    if (change == null) return null;
    return MirrorConfigCommand(
      id: map['id'] as String,
      change: change,
      name: map['name'] is String ? map['name'] as String : null,
    );
  } catch (_) {
    return null;
  }
}

ConfigChange? _readChange(Map<Object?, Object?> map) {
  final type = map['type'];
  final ref = map['ref'];
  final value = map['value'];
  final was = map['was'];

  SafrRule? rule(Object? raw) =>
      raw == null ? null : SafrRule.parse(base64Decode(raw as String));
  SafrAction? action(Object? raw) =>
      raw == null ? null : SafrAction.parse(base64Decode(raw as String));
  SafrLimit? limit(Object? raw) =>
      raw == null ? null : SafrLimit.parse(base64Decode(raw as String));
  (int, int) pair(Object? raw) {
    final l = raw as List;
    return ((l[0] as num).toInt(), (l[1] as num).toInt());
  }

  switch (type) {
    case 'rule_set':
      final r = rule(value);
      return r == null || r.id != ref
          ? null
          : RuleChange(r.id, r, was: rule(was));
    case 'rule_del':
      return RuleChange(ref as int, null, was: rule(was));
    case 'action_set':
      final a = action(value);
      return a == null || a.id != ref
          ? null
          : ActionChange(a.id, a, was: action(was));
    case 'action_del':
      return ActionChange(ref as int, null, was: action(was));
    case 'limit_set' || 'limit_del':
      final target =
          ref is int ? LimitTarget.zone(ref) : LimitTarget.unit(ref as String);
      final l = limit(value);
      if (type == 'limit_set' &&
          (l == null || l.zoneId != target.zoneId || l.mac != target.mac)) {
        return null;
      }
      return LimitChange(target, type == 'limit_set' ? l!.values : null,
          was: limit(was)?.values, again: map['again'] == true);
    case 'label_set' || 'label_del':
      final kind =
          SafrLabelKind.values.where((k) => k.wire == map['kind']).firstOrNull;
      if (kind == null || (type == 'label_set') != (value is String)) {
        return null;
      }
      return LabelChange(kind, ref as int, value as String?,
          was: was as String?);
    case 'unit_place':
      return PlaceChange(ref as String, pair(value), was: pair(was));
  }
  return null;
}

/// What the central says of a change a phone asked for.
class MirrorConfigAnswer {
  /// The board took it.
  const MirrorConfigAnswer.taken()
      : ok = true,
        silent = false,
        words = null;

  /// The central or its board refused it, and why.
  const MirrorConfigAnswer.refused(String this.words)
      : ok = false,
        silent = false;

  /// Nobody answered: the board, or the central itself.
  const MirrorConfigAnswer.silent(String this.words)
      : ok = false,
        silent = true;

  final bool ok;
  final bool silent;
  final String? words;

  static const boardSilent =
      'a Central não teve resposta da placa · tente de novo';
}
