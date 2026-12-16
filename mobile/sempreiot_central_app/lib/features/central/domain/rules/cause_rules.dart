import '../limits/sensor_limits.dart' show limitTempText;
import '../readings/temp_reading.dart' show limitWarningWords;
import '../safr/safr_v2_payloads.dart';
import '../when_words.dart';

// Rules and actions on the tablet (protocol §14.3–§14.12, v3.18; phase 4
// brief §9.3, §9.4, §9.8, §9.10, §9.12, §9.13): the board's two tables as
// the tablet holds them, which units a rule reaches, what is wrong with a
// rule, the editor's rules and every word the screens say. Pure: no
// Flutter, no database — tested on its own.

// ── Actions ────────────────────────────────────────────────────────────────

/// An action as a rule names it: one of the two the board has built in, or
/// one of the user's (ACTION_TABLE).
class ActionSpec {
  const ActionSpec({
    required this.id,
    required this.name,
    required this.mode,
    this.durationS = 0,
    this.builtin = false,
  });

  final int id;
  final String name;
  final SafrSoundMode mode;

  /// 0 = until the rearme.
  final int durationS;
  final bool builtin;

  bool get isEvacuation => mode == SafrSoundMode.evacuate;

  /// "Evacuação · até o RESET".
  String get summary => '${soundName(mode)} · ${actionDurationName(durationS)}';

  /// The short word of a Mapa line.
  String get shortName => switch (id) {
        safrActionEvacuateId => 'Evacuação',
        safrActionAlertId => 'Alerta',
        _ => name,
      };
}

/// Built in, never stored, never changed (§14.11).
const actionEvacuate = ActionSpec(
  id: safrActionEvacuateId,
  name: 'Tocar evacuação',
  mode: SafrSoundMode.evacuate,
  builtin: true,
);
const actionAlert = ActionSpec(
  id: safrActionAlertId,
  name: 'Alerta contínuo',
  mode: SafrSoundMode.alert,
  builtin: true,
);
const builtinActions = [actionEvacuate, actionAlert];

/// The sound of a mode, as the Ações tab names it.
String soundName(SafrSoundMode m) => switch (m) {
      SafrSoundMode.silent => 'Sem som',
      SafrSoundMode.evacuate => 'Evacuação',
      SafrSoundMode.alert => 'Alerta contínuo',
      SafrSoundMode.chirp => 'Bipe curto',
    };

/// What a sounding unit is doing: "evacuação", "alerta", "bipe". Null for
/// silent or a mode this app does not know.
String? soundingWord(int? mode) => switch (mode) {
      1 => 'evacuação',
      2 => 'alerta',
      3 => 'bipe',
      _ => null,
    };

/// "30 s", "2 min", "1 min 30 s".
String secondsLabel(int s) {
  if (s < 60) return '$s s';
  if (s % 60 == 0) return '${s ~/ 60} min';
  return '${s ~/ 60} min ${s % 60} s';
}

/// An action's own time: "até o RESET", "2 min".
String actionDurationName(int durationS) =>
    durationS == 0 ? 'até o RESET' : secondsLabel(durationS);

/// The times the Ações editor offers (brief §9.3 item 3); 0 = até o RESET.
const actionDurationChoices = [0, 10, 30, 120, 300];

/// The times of a rule's "Por um tempo".
const ruleTimedChoices = [30, 60, 300, 900];

/// The board's user actions as it last sent them. Never what was typed.
class ActionTable {
  const ActionTable({this.rev, this.actions = const [], this.at});
  const ActionTable.unknown()
      : rev = null,
        actions = const [],
        at = null;

  /// When the Central last sent it; null = not known.
  final DateTime? at;

  /// Null = the board never sent one (older firmware, or not asked yet).
  final int? rev;

  /// Ascending id.
  final List<SafrAction> actions;

  bool get known => rev != null;
  bool get full => actions.length >= safrActionCap;

  SafrAction? user(int id) {
    for (final a in actions) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// The built-in or user action behind [id]; null = it does not exist.
  ActionSpec? spec(int id) {
    for (final b in builtinActions) {
      if (b.id == id) return b;
    }
    final a = user(id);
    return a == null ? null : actionSpecOf(a);
  }

  /// Built-ins first, then the user's.
  List<ActionSpec> get all =>
      [...builtinActions, for (final a in actions) actionSpecOf(a)];

  /// The id a new action takes (the tablet chooses it, ≥ 16): one above
  /// the highest of [taken] and the table.
  int nextId([Iterable<int> taken = const []]) =>
      _nextId([...actions.map((a) => a.id), ...taken], safrFirstUserActionId);

  bool holds(int id, SafrAction? a) => user(id) == a;
}

ActionSpec actionSpecOf(SafrAction a) => ActionSpec(
      id: a.id,
      name: a.name,
      mode: SafrSoundMode.fromWire(a.mode) ?? SafrSoundMode.alert,
      durationS: a.durationS,
    );

int _nextId(Iterable<int> used, int first) {
  var max = first - 1;
  for (final id in used) {
    if (id > max) max = id;
  }
  if (max < 0xFFFF) return max + 1;
  final set = used.toSet();
  for (var id = first; id <= 0xFFFF; id++) {
    if (!set.contains(id)) return id;
  }
  return 0xFFFF;
}

/// A new action as the editor starts it (the mockup's "Nova ação").
SafrAction newAction(int id) => SafrAction(
      id: id,
      mode: SafrSoundMode.alert.wire,
      durationS: 30,
      name: 'Nova ação',
    );

/// [name] cut to the 32 bytes of UTF-8 the board keeps, never in the middle
/// of a character.
String clampActionName(String name) {
  var out = name;
  while (_utf8Len(out) > safrActionNameMaxLen) {
    out = String.fromCharCodes(out.runes.toList()..removeLast());
  }
  return out;
}

int _utf8Len(String s) {
  var n = 0;
  for (final r in s.runes) {
    n += r < 0x80
        ? 1
        : r < 0x800
            ? 2
            : r < 0x10000
                ? 3
                : 4;
  }
  return n;
}

// ── Rules ──────────────────────────────────────────────────────────────────

/// The board's rule table as it last sent it. Never a rule as submitted.
class RuleTable {
  const RuleTable({this.rev, this.rules = const [], this.at});
  const RuleTable.unknown()
      : rev = null,
        rules = const [],
        at = null;

  /// When the Central last sent it; null = not known.
  final DateTime? at;

  /// Null = the board never sent one (older firmware, or not asked yet).
  final int? rev;

  /// Ascending RULE_ID.
  final List<SafrRule> rules;

  bool get known => rev != null;

  SafrRule? byId(int id) {
    for (final r in rules) {
      if (r.id == id) return r;
    }
    return null;
  }

  bool holds(int id, SafrRule? r) => byId(id) == r;

  /// The RULE_ID a new rule takes (the tablet chooses it, ≥ 1): one above
  /// the highest of [taken] and the table, so a rule's place in the list
  /// never moves an older one.
  int nextId([Iterable<int> taken = const []]) =>
      _nextId([...rules.map((r) => r.id), ...taken], 1);

  /// The Central runs at least one fire rule: the rules alone decide who
  /// sounds on a fire alarm (§14.6 item 6). False = the floor: every siren.
  bool get hasEnabledFireRule => rules.any((r) => r.enabled && r.isFire);
}

/// One unit as the rules see it.
class RuleUnit {
  const RuleUnit({
    required this.mac,
    required this.name,
    this.zoneId = 0,
    this.hasSounder = false,
    this.measuresTemp = false,
    this.measuresHumidity = false,
    this.canAlarm = true,
    this.retired = false,
    this.battery = false,
  });

  final String mac;
  final String name;

  /// 0 = no zone.
  final int zoneId;
  final bool hasSounder;
  final bool measuresTemp;
  final bool measuresHumidity;

  /// It can raise a fire alarm (it is not only an output).
  final bool canAlarm;
  final bool retired;
  final bool battery;

  bool get measures => measuresTemp || measuresHumidity;
}

/// The units [r] acts on (§14.6 item 3): each effect selector's units that
/// have a sounder, are not retired and — for "enquanto durar" — are mains
/// powered; each unit once, in the order of [units].
List<RuleUnit> ruleOutputs(SafrRule r, List<RuleUnit> units) => [
      for (final u in units)
        if (u.hasSounder &&
            !u.retired &&
            !(r.duration == SafrRuleDuration.whileCause && u.battery) &&
            r.effects.any((e) => selectorHolds(e, u)))
          u,
    ];

/// [s] names [u]: everywhere, that unit, or the unit's zone (a unit with no
/// zone matches no zone, §14.6 item 1).
bool selectorHolds(SafrSelector s, RuleUnit u) => switch (s.kind) {
      SafrSelectorKind.everywhere => true,
      SafrSelectorKind.unit => s.mac == u.mac,
      SafrSelectorKind.zone => u.zoneId != 0 && s.zoneId == u.zoneId,
    };

/// An event of [r]'s kind from [u] would match its cause (§14.6 item 1).
/// A retired unit raises nothing.
bool ruleCauseHits(SafrRule r, RuleUnit u) =>
    !u.retired &&
    (r.isFire ? u.canAlarm : u.measures) &&
    selectorHolds(r.cause, u);

/// What is wrong with [r] against the tables — it names something that is
/// no longer there. The board keeps such a rule and never fires it for the
/// missing part (§14.6); the tablet shows it. Empty = nothing.
List<String> ruleFaults(
  SafrRule r, {
  required List<RuleUnit> units,
  required Set<int> zoneIds,
  required ActionTable actions,
}) {
  RuleUnit? unit(String? mac) {
    for (final u in units) {
      if (u.mac == mac && !u.retired) return u;
    }
    return null;
  }

  final out = <String>[];
  if (r.cause.isZone && !zoneIds.contains(r.cause.zoneId)) {
    out.add('A zona da causa foi apagada.');
  }
  if (r.cause.isUnit && unit(r.cause.mac) == null) {
    out.add('O dispositivo da causa não está mais na instalação.');
  }
  for (final e in r.effects) {
    if (e.isZone && !zoneIds.contains(e.zoneId)) {
      out.add('Uma zona de saída foi apagada.');
    }
    if (e.isUnit) {
      final u = unit(e.mac);
      if (u == null) {
        out.add('Uma saída (${e.mac}) não está mais na instalação.');
      } else if (!u.hasSounder) {
        out.add('${u.name} não tem sirene.');
      }
    }
  }
  if (actions.known && actions.spec(r.actionId) == null) {
    out.add('A ação desta regra foi apagada.');
  }
  for (final c in r.conditions) {
    if (c is SafrReadingCondition && unit(c.mac) == null) {
      out.add('O sensor de uma condição não está mais na instalação.');
    }
  }
  return out;
}

// ── The editor's rules (§14.3: never offer what the board refuses) ─────────

/// A new rule as the editor starts it (the mockup's "Nova regra").
SafrRule newRule(int id) => SafrRule(
      id: id,
      causeEvent: SafrRuleCause.fire,
      cause: const SafrSelector.everywhere(),
      actionId: safrActionEvacuateId,
    );

/// [r] with another kind of cause, and everything that kind does not allow
/// taken out: a fire rule has no mask, no condition and no "enquanto
/// durar"; a limit rule never plays the evacuation.
SafrRule ruleWithCause(SafrRule r, SafrRuleCause cause) {
  if (cause == r.causeEvent) return r;
  if (cause == SafrRuleCause.fire) {
    return r.copyWith(
      causeEvent: cause,
      causeMask: 0,
      conditions: const [],
      duration: r.duration == SafrRuleDuration.whileCause
          ? SafrRuleDuration.asAction
          : r.duration,
    );
  }
  return r.copyWith(
    causeEvent: cause,
    causeMask: safrRuleMaskAny,
    actionId: r.actionId == safrActionEvacuateId ? safrActionAlertId : null,
  );
}

/// [r] lasting [d]; the seconds follow.
SafrRule ruleWithDuration(SafrRule r, SafrRuleDuration d) => r.copyWith(
      duration: d,
      seconds: d == SafrRuleDuration.timed
          ? (r.seconds >= 1 && r.seconds <= safrRuleMaxSeconds ? r.seconds : 60)
          : 0,
    );

/// Template "Evacuação geral": fire anywhere → every siren, evacuation.
SafrRule templateGeneral(int id) => SafrRule(
      id: id,
      causeEvent: SafrRuleCause.fire,
      cause: const SafrSelector.everywhere(),
      actionId: safrActionEvacuateId,
      effects: const [SafrSelector.everywhere()],
    );

/// Template "Cada zona toca as suas sirenes": one fire rule per zone that
/// has a sounder, ids from [firstId] up.
List<SafrRule> templatePerZone(
    int firstId, List<int> zoneIds, List<RuleUnit> units) {
  var id = firstId;
  return [
    for (final z in zoneIds)
      if (units.any((u) => u.zoneId == z && u.hasSounder && !u.retired))
        SafrRule(
          id: id++,
          causeEvent: SafrRuleCause.fire,
          cause: SafrSelector.zone(z),
          actionId: safrActionEvacuateId,
          effects: [SafrSelector.zone(z)],
        ),
  ];
}

// ── Words ──────────────────────────────────────────────────────────────────

const _maskCodes = [
  SafrEventCode.tempHigh,
  SafrEventCode.tempLow,
  SafrEventCode.humidityHigh,
  SafrEventCode.humidityLow,
];

/// The warnings a LIMIT mask names, in words; empty for "any".
List<String> maskWords(int mask) => mask & safrRuleMaskAny == safrRuleMaskAny
    ? const []
    : [
        for (final c in _maskCodes)
          if (mask & c.limitBit != 0) limitWarningWords(c)!,
      ];

/// "Alarme de incêndio", "Fora do limite", "Temperatura alta".
String ruleCauseLabel(SafrRule r) {
  if (r.isFire) return 'Alarme de incêndio';
  final words = maskWords(r.causeMask);
  return words.isEmpty ? 'Fora do limite' : words.join(' ou ');
}

/// The short cause: "Incêndio", "Fora do limite".
String ruleCauseShort(SafrRule r) => r.isFire ? 'Incêndio' : ruleCauseLabel(r);

/// Where a cause is: a zone's name, "Qualquer lugar", a unit's name.
String selectorWhere(
  SafrSelector s, {
  required String? Function(int zoneId) zoneName,
  required String? Function(String mac) unitName,
}) =>
    switch (s.kind) {
      SafrSelectorKind.everywhere => 'Qualquer lugar',
      SafrSelectorKind.zone =>
        zoneName(s.zoneId!) ?? 'zona ${s.zoneId} (apagada)',
      SafrSelectorKind.unit => unitName(s.mac!) ?? s.mac!,
    };

/// An output: "Todas as sirenes", "Sirenes de Zona A", a unit's name.
String selectorOutput(
  SafrSelector s, {
  required String? Function(int zoneId) zoneName,
  required String? Function(String mac) unitName,
}) =>
    switch (s.kind) {
      SafrSelectorKind.everywhere => 'Todas as sirenes',
      SafrSelectorKind.zone =>
        'Sirenes de ${zoneName(s.zoneId!) ?? 'zona ${s.zoneId} (apagada)'}',
      SafrSelectorKind.unit => unitName(s.mac!) ?? s.mac!,
    };

/// "18:00".
String minutesLabel(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:'
    '${(m % 60).toString().padLeft(2, '0')}';

const _dayNames = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];

/// "todos os dias", "seg–sex", "sáb–dom", "seg, qua".
String daysLabel(int days) => switch (days & SafrTimeCondition.allDays) {
      SafrTimeCondition.allDays => 'todos os dias',
      SafrTimeCondition.weekdays => 'seg–sex',
      SafrTimeCondition.weekend => 'sáb–dom',
      final d => [
          for (var i = 0; i < 7; i++)
            if (d & (1 << i) != 0) _dayNames[i],
        ].join(', '),
    };

/// A reading condition's value with its unit: "30 °C", "40 %".
String readingValueLabel(SafrReadingCondition c) =>
    c.humidity ? '${c.value} %' : '${limitTempText(c.value)} °C';

/// "entre 18:00 e 08:00", "entre 08:00 e 18:00, seg–sex", "Detector — rack
/// 2 acima de 30 °C".
String conditionLabel(SafrCondition c,
        {required String? Function(String mac) unitName}) =>
    switch (c) {
      SafrTimeCondition t =>
        'entre ${minutesLabel(t.fromMin)} e ${minutesLabel(t.toMin)}'
            '${t.days & SafrTimeCondition.allDays == SafrTimeCondition.allDays ? '' : ', ${daysLabel(t.days)}'}',
      SafrReadingCondition r => '${unitName(r.mac) ?? r.mac} '
          '${r.humidity ? 'com umidade ' : ''}'
          '${r.above ? 'acima de' : 'abaixo de'} ${readingValueLabel(r)}',
    };

/// How long [r]'s effect lasts, as its chip says: "até o rearme", "por 2
/// min", "enquanto durar". [action] = its action; null = not known.
String ruleDurationLabel(SafrRule r, ActionSpec? action) =>
    switch (r.duration) {
      SafrRuleDuration.whileCause => 'enquanto durar',
      SafrRuleDuration.timed => 'por ${secondsLabel(r.seconds)}',
      SafrRuleDuration.asAction => action == null || action.durationS == 0
          ? 'até o rearme'
          : 'por ${secondsLabel(action.durationS)}',
    };

/// The editor's first duration choice — the action's own time (brief §9.13
/// item 4).
String ruleAsActionLabel(ActionSpec? action) =>
    action == null || action.durationS == 0
        ? 'Até o rearme'
        : 'O tempo da ação (${secondsLabel(action.durationS)})';

/// A fire rule whose sirens stop by themselves — "Por um tempo", or an
/// action with a time of its own — while the fire alarm is still held:
/// allowed, and never saved without the red alert and its two
/// confirmations (2026-12-08). Null = no such risk; otherwise the time
/// after which they stop, in words.
String? ruleFireStopsAlone(SafrRule rule, ActionSpec? action) {
  if (!rule.isFire) return null;
  if (rule.duration == SafrRuleDuration.timed) {
    return rule.seconds > 0 ? secondsLabel(rule.seconds) : null;
  }
  if (rule.duration == SafrRuleDuration.asAction &&
      action != null &&
      action.durationS != 0) {
    return secondsLabel(action.durationS);
  }
  return null;
}

/// "1 sirene", "3 sirenes".
String sirenCount(int n) => '$n ${n == 1 ? 'sirene' : 'sirenes'}';

/// "Regra 3 · Incêndio · Zona A" — a rule in a list of the Ações tab.
String ruleOneLine(int number, SafrRule r, String where) =>
    'Regra $number · ${ruleCauseShort(r)} · $where';

// ── A save and what came back ──────────────────────────────────────────────

/// Where a rule or an action stands — read only from what came back.
enum TableSyncPhase {
  /// Typed here; the Central does not hold it.
  draft,

  /// Sent; the table holding it has not come back.
  sending,

  /// The Central refused it.
  refused,

  /// The Central never answered.
  noAnswer,

  /// The Central took it (ACK) and its table never came back, asked again
  /// three times: nothing is shown as confirmed.
  noTable,

  /// The Central's table holds exactly this.
  confirmed,
}

class TableSyncStatus {
  const TableSyncStatus(this.phase, {this.at, this.refusal, this.off = false});

  final TableSyncPhase phase;

  /// When the Central confirmed it: the table that answered this
  /// session's save, else the last table the Central sent.
  final DateTime? at;

  /// Why it was refused; with [TableSyncPhase.noAnswer], what a phone was
  /// told of who did not answer (null on the tablet: its cable).
  final String? refusal;

  /// A rule the Central holds switched off.
  final bool off;

  bool get pending =>
      phase == TableSyncPhase.draft || phase == TableSyncPhase.sending;
  bool get failed =>
      phase == TableSyncPhase.refused ||
      phase == TableSyncPhase.noAnswer ||
      phase == TableSyncPhase.noTable;

  String get text {
    final when = at == null ? '' : ' em ${dateTimeWords(at!)}';
    return switch (phase) {
      TableSyncPhase.draft => 'Alterada · ainda não está na Central',
      TableSyncPhase.sending => 'Enviando à Central…',
      TableSyncPhase.refused =>
        'A Central recusou${refusal == null ? '' : ': $refusal'}.',
      TableSyncPhase.noAnswer => refusal == null
          ? 'A Central não respondeu. Verifique o cabo USB e tente de novo.'
          : 'Sem confirmação: $refusal.',
      TableSyncPhase.noTable =>
        'A Central aceitou, mas não devolveu a tabela para conferir. '
            'Salve de novo.',
      TableSyncPhase.confirmed => off
          ? 'Desligada · confirmada pela Central$when'
          : 'Confirmado pela Central$when',
    };
  }
}

// ── RULE_EVENT in the event history (§14.12) ───────────────────────────────

/// The cause of a RULE_EVENT in words: "Temperatura alta", "Alarme de
/// fumaça", "Alarme de calor", "Alarme de incêndio".
String ruleEventCauseWords(SafrEventCode code) =>
    limitWarningWords(code) ??
    switch (code) {
      SafrEventCode.smokeAlarm => 'Alarme de fumaça',
      SafrEventCode.heatAlarm ||
      SafrEventCode.heatRiseAlarm =>
        'Alarme de calor',
      _ => 'Alarme de incêndio',
    };

/// One line of the event history for what the Central did with a rule:
/// "Regra 3 disparou: Temperatura alta em Rack 2 → Alerta contínuo em 2
/// sirenes". [ruleNumber]: the rule's place in the list, 1-based; null = a
/// rule the tablet does not hold. RULE_ID 0 is the floor. [causeReading]:
/// the reading behind the cause and the limit it was judged against, as the
/// unit's own EVENT carried them (`ruleCauseReadingWords`) — said on a rule
/// that fired or ended: "Umidade baixa em Rack 2 (28 %, limite da zona
/// Câmara fria: mín. 30 %)".
String ruleEventWords({
  required SafrRuleEventPayload event,
  required int? ruleNumber,
  required String causeUnit,
  required String? actionName,
  String? causeReading,
}) {
  final who = event.isFloor
      ? 'Piso de segurança'
      : ruleNumber == null
          ? 'Regra (id ${event.ruleId})'
          : 'Regra $ruleNumber';
  final cause = '${ruleEventCauseWords(event.eventCode)} em $causeUnit';
  final measured = causeReading == null ? cause : '$cause ($causeReading)';
  final n = event.units.length;
  // More than 16 are sent to and not listed (§14.12): never a wrong count.
  final sirens =
      n >= SafrRuleEventPayload.maxUnits ? '$n ou mais sirenes' : sirenCount(n);
  final action = actionName ?? 'ação ${event.actionId}';
  return switch (event.what) {
    // COUNT 0 (§14.12): the rule fired, and every siren behind it was
    // already taken by another rule or is held until the rearme.
    SafrRuleEventWhat.fired => n == 0
        ? '$who disparou: $measured → $action, sem enviar a nenhuma sirene '
            '(já acionadas por outra regra ou até o rearme)'
        : '$who disparou: $measured → $action em $sirens',
    SafrRuleEventWhat.ended => n == 0
        ? '$who terminou: $measured'
        : '$who terminou: $measured → $sirens '
            '${n == 1 ? 'liberada' : 'liberadas'}',
    SafrRuleEventWhat.conditionFalse =>
      '$who não disparou: condição não atendida ($cause)',
    SafrRuleEventWhat.noOutput =>
      '$who não disparou: nenhuma saída encontrada ($cause)',
  };
}
