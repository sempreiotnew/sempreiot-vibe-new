import 'dart:convert';

import '../safr/safr_v2_payloads.dart';
import 'cause_rules.dart';

// "Ao vivo" of Fluxo de Regras: which rules are running now, from what came
// back and nothing else — the Central's RULE_EVENT (protocol §14.12), and
// each unit's own alarm and sounder state. The tablet's reading of the
// rules never makes one "run".

/// One RULE_EVENT, as the event history keeps it.
class RuleRun {
  const RuleRun({
    required this.id,
    required this.at,
    required this.ruleId,
    required this.what,
    required this.causeMac,
    required this.code,
    this.seconds = 0,
    this.units = const [],
  });

  /// The history row's id: a newer report has a larger one.
  final int id;

  /// When the report arrived.
  final DateTime at;

  /// 0 = the safety floor.
  final int ruleId;
  final SafrRuleEventWhat what;
  final String causeMac;
  final SafrEventCode code;

  /// Duration sent; 0 = until the rearme.
  final int seconds;

  /// The units it was sent to (fired) or that were released (ended).
  final List<String> units;

  /// From a `rule_event` row's details; null when they cannot be read.
  static RuleRun? fromDetail(int id, DateTime at, String json) {
    try {
      final d = jsonDecode(json) as Map<String, dynamic>;
      final what = SafrRuleEventWhat.fromWire(d['what'] as int);
      if (what == null) return null;
      return RuleRun(
        id: id,
        at: at,
        ruleId: d['rule_id'] as int,
        what: what,
        causeMac: d['cause_mac'] as String,
        code: SafrEventCode.fromWire(d['event_code'] as int),
        seconds: d['seconds'] as int? ?? 0,
        units: [for (final m in d['units'] as List? ?? const []) m as String],
      );
    } catch (_) {
      return null;
    }
  }
}

/// What a unit says of itself now.
class RunUnit {
  const RunUnit({
    this.alarmAt,
    this.alarmCode,
    this.limitWarnings = 0,
    this.ringing = false,
  });

  /// Since when it is held in alarm; null = it is not.
  final DateTime? alarmAt;
  final SafrEventCode? alarmCode;
  final int limitWarnings;

  /// Its sounder plays an alarm sound, by its own word.
  final bool ringing;

  /// A siren held in its own alarm ("Sirene acionada").
  bool get sounderHeld =>
      alarmAt != null && alarmCode == SafrEventCode.sounderOn;
}

/// A rule that is running now, or just said what it did.
class LiveRule {
  const LiveRule({
    required this.ruleId,
    required this.runId,
    required this.at,
    required this.fresh,
    required this.what,
    required this.code,
    required this.causes,
    required this.units,
    required this.capped,
  });

  final int ruleId;

  /// The newest report behind it.
  final int runId;
  final DateTime at;

  /// It arrived moments ago: its steps are played. An older one is shown
  /// as it stands.
  final bool fresh;
  final SafrRuleEventWhat what;
  final SafrEventCode code;
  final Set<String> causes;
  final Set<String> units;

  /// More units were sent to than the report can name.
  final bool capped;

  bool get isFloor => ruleId == 0;
  bool get fired => what == SafrRuleEventWhat.fired;
}

/// A report stays on the canvas at least this long.
const ruleRunShown = Duration(seconds: 20);

/// A report younger than this has its steps played.
const ruleRunFresh = Duration(seconds: 10);

/// A limit rule whose sirens never said they ring is shown this long.
const _whileUnanswered = Duration(seconds: 60);

/// The rules running at [now], the ones that fired first, newest first.
/// [runs]: the last reports, in any order. [whileCause]: the rules that
/// last as long as their cause — their `seconds` is a lease the Central
/// renews without saying so.
List<LiveRule> liveRules({
  required List<RuleRun> runs,
  required Map<String, RunUnit> units,
  required Set<int> whileCause,
  required DateTime now,
}) {
  final newest = [...runs]..sort((a, b) => b.id.compareTo(a.id));
  // The last word about a (rule, cause) is the one that counts; about a
  // siren, the last run that was sent to it.
  final latest = <(int, String, bool), RuleRun>{};
  final lastFor = <String, int>{};
  for (final r in newest) {
    // "Did not fire" takes nothing back from a run that did.
    final ran =
        r.what == SafrRuleEventWhat.fired || r.what == SafrRuleEventWhat.ended;
    latest.putIfAbsent((r.ruleId, r.causeMac, ran), () => r);
    if (r.what == SafrRuleEventWhat.fired) {
      for (final u in r.units) {
        lastFor.putIfAbsent(u, () => r.id);
      }
    }
  }

  bool inForce(RuleRun r) {
    final age = now.difference(r.at);
    if (age < ruleRunShown) return true;
    if (r.what == SafrRuleEventWhat.ended) return false;
    final cause = units[r.causeMac];
    if (!r.code.isLimit) {
      // The same alarm, still held: one raised after the report is another
      // (times are kept to the second).
      final held = cause?.alarmAt;
      if (held != null &&
          !cause!.sounderHeld &&
          !held.isAfter(r.at.add(const Duration(seconds: 2)))) {
        return true;
      }
    }
    if (r.what != SafrRuleEventWhat.fired) return false;
    final mine = [
      for (final m in r.units)
        if (lastFor[m] == r.id && units[m] != null) units[m]!,
    ];
    final ringing = mine.any((u) => u.ringing);
    if (whileCause.contains(r.ruleId)) {
      return (cause?.limitWarnings ?? 0) & r.code.limitBit != 0 &&
          (ringing || age < _whileUnanswered);
    }
    if (r.seconds != 0) {
      return ringing && age < Duration(seconds: r.seconds + 10);
    }
    return ringing || mine.any((u) => u.sounderHeld);
  }

  final byRule = <int, List<RuleRun>>{};
  for (final r in latest.values) {
    if (inForce(r)) (byRule[r.ruleId] ??= []).add(r);
  }
  final out = <LiveRule>[];
  for (final rs in byRule.values) {
    // [rs] is newest first. One that fired and still holds says more than a
    // later report about another cause.
    final head =
        rs.where((r) => r.what == SafrRuleEventWhat.fired).firstOrNull ??
            rs.first;
    final same = rs.where((r) => r.what == head.what).toList();
    out.add(LiveRule(
      ruleId: head.ruleId,
      runId: head.id,
      at: head.at,
      fresh: now.difference(head.at) < ruleRunFresh,
      what: head.what,
      code: head.code,
      causes: {for (final r in same) r.causeMac},
      units: {for (final r in same) ...r.units},
      capped: same.any((r) => r.units.length >= SafrRuleEventPayload.maxUnits),
    ));
  }
  out.sort((a, b) =>
      a.fired != b.fired ? (a.fired ? -1 : 1) : b.runId.compareTo(a.runId));
  return out;
}

/// What the canvas shows of the real system now.
class RuleLiveView {
  const RuleLiveView({
    this.rules = const [],
    this.fire = false,
    this.ringing = false,
  });

  final List<LiveRule> rules;

  /// A detector is held in a fire alarm.
  final bool fire;

  /// A siren plays an alarm sound.
  final bool ringing;

  /// Nothing real is going on: the demonstration may play.
  bool get idle => rules.isEmpty && !fire && !ringing;

  LiveRule? of(int ruleId) =>
      rules.where((r) => r.ruleId == ruleId).firstOrNull;
}

/// The line over the canvas while something real goes on: the newest rule
/// that fired, else what is known without one. [numberOf]: the rule's place
/// in the list; null = a rule the tablet does not hold.
String ruleLiveWords(
  RuleLiveView view, {
  required int? Function(int ruleId) numberOf,
  required String Function(String mac) nameOf,
  required bool Function(String mac) ringing,
}) {
  final r = view.rules.firstOrNull;
  if (r == null) {
    return view.fire
        ? 'Há alarme de incêndio ativo, mas nenhuma regra foi informada pela '
            'Central.'
        : 'Há sirene tocando, mas nenhuma regra foi informada pela Central.';
  }
  final number = numberOf(r.ruleId);
  final who = r.isFloor
      ? 'Piso de segurança'
      : number == null
          ? 'Regra (id ${r.ruleId})'
          : 'Regra $number';
  String two(int v) => v.toString().padLeft(2, '0');
  final at = r.at.toLocal();
  final when = 'às ${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
  final cause = r.causes.length == 1
      ? nameOf(r.causes.first)
      : '${r.causes.length} dispositivos';
  final n = r.units.length;
  final on = r.units.where(ringing).length;
  final said = switch (r.what) {
    SafrRuleEventWhat.fired => n == 0
        ? '$who disparou $when · $cause · sirenes já acionadas antes'
        : '$who disparou $when · $cause · enviada a '
            '${r.capped ? '$n ou mais sirenes' : sirenCount(n)}, $on tocando',
    SafrRuleEventWhat.ended => '$who terminou $when · $cause',
    SafrRuleEventWhat.conditionFalse =>
      '$who não disparou $when · $cause · condição não atendida',
    SafrRuleEventWhat.noOutput =>
      '$who não disparou $when · $cause · nenhuma sirene encontrada',
  };
  final more = view.rules.length - 1;
  return more == 0
      ? said
      : '$said · mais $more ${more == 1 ? 'regra' : 'regras'}';
}
