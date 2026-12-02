part of 'safr_v2_payloads.dart';

// ── v3.18 rules, actions and the sounder (docs/safr/protocol-safr-v3.md §14) ─
//
// The SELECTOR, CONDITION and RULE records (§14.3), the board's RULE_TABLE
// (§14.4), the ACTION record and ACTION_TABLE (§14.11), RULE_EVENT (§14.12)
// and the ARGS of SET_RULE / DEL_RULE / GET_RULES / SET_ACTION / DEL_ACTION /
// GET_ACTIONS (§7.6 0x23–0x25, 0x2A–0x2C) and of SOUND (0x06, read by the
// console only: the board sends it). Big-endian throughout. The 68-byte
// vector of the firmware's host test is asserted in
// test/safr/safr_v318_rules_test.dart.

/// Bytes of one SELECTOR, one CONDITION, one RULE.
const safrSelectorLen = 7;
const safrConditionLen = 10;
const safrRuleRecordLen = 68;

/// RULE_TABLE / ACTION_TABLE header: PAGE ‖ PAGE_COUNT ‖ TOTAL u16 ‖ REV u16
/// ‖ COUNT.
const safrRuleTableHeaderLen = 7;

/// Records per page (§14.4: COUNT ≤ 2; §14.11: COUNT ≤ 4).
const safrRulesPerPage = 2;
const safrActionsPerPage = 4;

/// Caps (§14.1).
const safrRuleCap = 32;
const safrActionCap = 16;
const safrRuleMaxEffects = 4;
const safrRuleMaxConditions = 2;

/// The first id a user action may take; 1–15 are the board's own (§14.11).
const safrFirstUserActionId = 16;
const safrActionEvacuateId = 1;
const safrActionAlertId = 2;
const safrActionNameMaxLen = 32;

/// TIMED / an action's DURATION_S: 1–3600 s.
const safrRuleMaxSeconds = 3600;

/// What a unit's sounder does (`SOUND` `MODE`, §7.6; `OUT_STATE` bits 4–6).
enum SafrSoundMode {
  silent(0),

  /// Temporal-3 — reserved to fire.
  evacuate(1),

  /// Continuous.
  alert(2),

  /// A short beep every 2 s.
  chirp(3);

  const SafrSoundMode(this.wire);
  final int wire;

  static SafrSoundMode? fromWire(int v) {
    for (final m in values) {
      if (m.wire == v) return m;
    }
    return null;
  }
}

/// SELECTOR `KIND` (§14.3).
enum SafrSelectorKind {
  everywhere(0),
  unit(1),
  zone(2);

  const SafrSelectorKind(this.wire);
  final int wire;
}

/// Where a cause is, or one output (§14.3, 7 bytes).
class SafrSelector {
  const SafrSelector.everywhere()
      : kind = SafrSelectorKind.everywhere,
        mac = null,
        zoneId = null;
  const SafrSelector.unit(String this.mac)
      : kind = SafrSelectorKind.unit,
        zoneId = null;
  const SafrSelector.zone(int this.zoneId)
      : kind = SafrSelectorKind.zone,
        mac = null;

  final SafrSelectorKind kind;

  /// KIND unit: the MAC, as the registry spells it.
  final String? mac;

  /// KIND zone: the zone's label id.
  final int? zoneId;

  bool get isEverywhere => kind == SafrSelectorKind.everywhere;
  bool get isUnit => kind == SafrSelectorKind.unit;
  bool get isZone => kind == SafrSelectorKind.zone;

  List<int> _bytes() => switch (kind) {
        SafrSelectorKind.everywhere => const [0, 0, 0, 0, 0, 0, 0],
        SafrSelectorKind.unit => [kind.wire, ...safrMacToBytes(mac!)],
        SafrSelectorKind.zone => [
            kind.wire,
            (zoneId! >> 8) & 0xFF,
            zoneId! & 0xFF,
            0,
            0,
            0,
            0,
          ],
      };

  /// Null for a kind that does not exist or padding that is not zero.
  static SafrSelector? _read(Uint8List p, int off) {
    bool zeros(int from) {
      for (var i = off + from; i < off + safrSelectorLen; i++) {
        if (p[i] != 0) return false;
      }
      return true;
    }

    switch (p[off]) {
      case 0:
        return zeros(1) ? const SafrSelector.everywhere() : null;
      case 1:
        return SafrSelector.unit(safrMacToString(p.sublist(off + 1, off + 7)));
      case 2:
        return zeros(3)
            ? SafrSelector.zone((p[off + 1] << 8) | p[off + 2])
            : null;
      default:
        return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SafrSelector &&
      other.kind == kind &&
      other.mac == mac &&
      other.zoneId == zoneId;

  @override
  int get hashCode => Object.hash(kind, mac, zoneId);

  @override
  String toString() => switch (kind) {
        SafrSelectorKind.everywhere => 'all',
        SafrSelectorKind.unit => 'unit:$mac',
        SafrSelectorKind.zone => 'zone:$zoneId',
      };
}

/// `SE` (§14.3, 10 bytes): a time window or a unit's reading.
sealed class SafrCondition {
  const SafrCondition();

  List<int> _bytes();

  /// The board takes it (§14.3).
  bool get isValid;

  static SafrCondition? _read(Uint8List p, int off) {
    switch (p[off]) {
      case 1:
        for (var i = off + 6; i < off + safrConditionLen; i++) {
          if (p[i] != 0) return null;
        }
        return SafrTimeCondition(
          fromMin: (p[off + 1] << 8) | p[off + 2],
          toMin: (p[off + 3] << 8) | p[off + 4],
          days: p[off + 5],
        );
      case 2:
        return SafrReadingCondition._(
          mac: safrMacToString(p.sublist(off + 1, off + 7)),
          sensorOp: p[off + 7],
          value: ((p[off + 8] << 8) | p[off + 9]).toSigned(16),
        );
      default:
        return null;
    }
  }
}

/// `TIME`: between two minutes of the local day, on some days of the week.
class SafrTimeCondition extends SafrCondition {
  const SafrTimeCondition({
    required this.fromMin,
    required this.toMin,
    this.days = allDays,
  });

  /// Bit 0 Monday … bit 6 Sunday.
  static const allDays = 0x7F;
  static const weekdays = 0x1F;
  static const weekend = 0x60;

  /// Minutes of the local day, 0–1439. `from > to` crosses midnight.
  final int fromMin;
  final int toMin;
  final int days;

  @override
  bool get isValid =>
      fromMin >= 0 &&
      fromMin < 1440 &&
      toMin >= 0 &&
      toMin < 1440 &&
      fromMin != toMin &&
      days != 0 &&
      days & ~allDays == 0;

  SafrTimeCondition copyWith({int? fromMin, int? toMin, int? days}) =>
      SafrTimeCondition(
        fromMin: fromMin ?? this.fromMin,
        toMin: toMin ?? this.toMin,
        days: days ?? this.days,
      );

  @override
  List<int> _bytes() => [
        1,
        (fromMin >> 8) & 0xFF,
        fromMin & 0xFF,
        (toMin >> 8) & 0xFF,
        toMin & 0xFF,
        days & 0xFF,
        0,
        0,
        0,
        0,
      ];

  @override
  bool operator ==(Object other) =>
      other is SafrTimeCondition &&
      other.fromMin == fromMin &&
      other.toMin == toMin &&
      other.days == days;

  @override
  int get hashCode => Object.hash(fromMin, toMin, days);
}

/// `READING`: a unit's last temperature or humidity above / below a value.
class SafrReadingCondition extends SafrCondition {
  const SafrReadingCondition({
    required this.mac,
    required bool humidity,
    required bool above,
    required this.value,
  }) : sensorOp = (humidity ? 2 : 1) | ((above ? 1 : 2) << 4);

  const SafrReadingCondition._({
    required this.mac,
    required this.sensorOp,
    required this.value,
  });

  final String mac;

  /// As on the wire: bits 0–3 the sensor (1 temperature, 2 humidity), bits
  /// 4–7 the comparison (1 above, 2 below).
  final int sensorOp;

  /// °C × 10, or whole %.
  final int value;

  bool get humidity => sensorOp & 0x0F == 2;
  bool get above => sensorOp >> 4 == 1;

  @override
  bool get isValid {
    final sensor = sensorOp & 0x0F;
    final op = sensorOp >> 4;
    return (sensor == 1 || sensor == 2) &&
        (op == 1 || op == 2) &&
        value >= -32768 &&
        value <= 32767;
  }

  SafrReadingCondition copyWith(
          {String? mac, bool? humidity, bool? above, int? value}) =>
      SafrReadingCondition(
        mac: mac ?? this.mac,
        humidity: humidity ?? this.humidity,
        above: above ?? this.above,
        value: value ?? this.value,
      );

  @override
  List<int> _bytes() => [
        2,
        ...safrMacToBytes(mac),
        sensorOp & 0xFF,
        (value >> 8) & 0xFF,
        value & 0xFF,
      ];

  @override
  bool operator ==(Object other) =>
      other is SafrReadingCondition &&
      other.mac == mac &&
      other.sensorOp == sensorOp &&
      other.value == value;

  @override
  int get hashCode => Object.hash(mac, sensorOp, value);
}

/// RULE `CAUSE_EVENT` (§14.3). `3` BUTTON is reserved and refused.
enum SafrRuleCause {
  fire(1),
  limit(2);

  const SafrRuleCause(this.wire);
  final int wire;

  static SafrRuleCause? fromWire(int v) {
    for (final c in values) {
      if (c.wire == v) return c;
    }
    return null;
  }
}

/// RULE `DURATION` (§14.3, §14.10).
enum SafrRuleDuration {
  /// The action's own time ("até o rearme" when it has none).
  asAction(0),

  /// For `SECONDS`, whatever the action says.
  timed(1),

  /// While the cause lasts.
  whileCause(2);

  const SafrRuleDuration(this.wire);
  final int wire;

  static SafrRuleDuration? fromWire(int v) {
    for (final d in values) {
      if (d.wire == v) return d;
    }
    return null;
  }
}

/// Every limit warning (`CAUSE_MASK` = any).
const safrRuleMaskAny = 0x0F;

/// One RULE record (§14.3, 68 bytes): one cause, up to four outputs, one
/// action, how long it lasts and up to two conditions.
class SafrRule {
  const SafrRule({
    required this.id,
    this.enabled = true,
    required this.causeEvent,
    this.causeMask = 0,
    required this.cause,
    required this.actionId,
    this.duration = SafrRuleDuration.asAction,
    this.seconds = 0,
    this.effects = const [],
    this.conditions = const [],
  });

  final int id;
  final bool enabled;
  final SafrRuleCause causeEvent;

  /// LIMIT: which warnings (the `OUT_STATE` bits 0–3); FIRE: 0.
  final int causeMask;
  final SafrSelector cause;
  final int actionId;
  final SafrRuleDuration duration;

  /// TIMED: 1–3600; otherwise 0.
  final int seconds;
  final List<SafrSelector> effects;
  final List<SafrCondition> conditions;

  bool get isFire => causeEvent == SafrRuleCause.fire;
  bool get conditioned => conditions.isNotEmpty;

  /// Why the board would refuse this record with `DETAIL 0x04` (§14.3);
  /// null = it takes it. (An unknown zone or action is `0x07`: that needs
  /// the tables, see `ruleFaults`.)
  String? get problem {
    if (id <= 0 || id > 0xFFFF) return 'número de regra inválido';
    if (isFire) {
      if (causeMask != 0) return 'incêndio não tem tipos de aviso';
      if (duration == SafrRuleDuration.whileCause) {
        return 'um alarme de incêndio só termina no rearme';
      }
      if (conditions.isNotEmpty) {
        return 'nenhuma condição pode impedir a evacuação';
      }
    } else {
      if (causeMask == 0 || causeMask & ~safrRuleMaskAny != 0) {
        return 'escolha ao menos um aviso';
      }
      if (actionId == safrActionEvacuateId) {
        return 'o som de evacuação é reservado ao incêndio';
      }
    }
    if (cause.isZone && cause.zoneId == 0) return 'zona inválida';
    if (actionId <= 0 || actionId > 0xFFFF) return 'escolha uma ação';
    if (duration == SafrRuleDuration.timed) {
      if (seconds < 1 || seconds > safrRuleMaxSeconds) {
        return 'tempo fora de 1 s a 60 min';
      }
    } else if (seconds != 0) {
      return 'tempo sem "por um tempo"';
    }
    if (effects.isEmpty) return 'escolha uma saída';
    if (effects.length > safrRuleMaxEffects) {
      return 'no máximo $safrRuleMaxEffects saídas';
    }
    if (effects.any((e) => e.isZone && e.zoneId == 0)) return 'zona inválida';
    if (conditions.length > safrRuleMaxConditions) {
      return 'no máximo $safrRuleMaxConditions condições';
    }
    if (conditions.any((c) => !c.isValid)) return 'condição inválida';
    return null;
  }

  bool get isValid => problem == null;

  SafrRule copyWith({
    int? id,
    bool? enabled,
    SafrRuleCause? causeEvent,
    int? causeMask,
    SafrSelector? cause,
    int? actionId,
    SafrRuleDuration? duration,
    int? seconds,
    List<SafrSelector>? effects,
    List<SafrCondition>? conditions,
  }) =>
      SafrRule(
        id: id ?? this.id,
        enabled: enabled ?? this.enabled,
        causeEvent: causeEvent ?? this.causeEvent,
        causeMask: causeMask ?? this.causeMask,
        cause: cause ?? this.cause,
        actionId: actionId ?? this.actionId,
        duration: duration ?? this.duration,
        seconds: seconds ?? this.seconds,
        effects: effects ?? this.effects,
        conditions: conditions ?? this.conditions,
      );

  /// The 68 bytes of §14.3. More than four effects or two conditions cannot
  /// be written at all.
  Uint8List build() {
    if (effects.length > safrRuleMaxEffects ||
        conditions.length > safrRuleMaxConditions) {
      throw ArgumentError('too many effects or conditions for a RULE');
    }
    final out = <int>[
      (id >> 8) & 0xFF,
      id & 0xFF,
      enabled ? 0x01 : 0x00,
      causeEvent.wire,
      causeMask & 0xFF,
      ...cause._bytes(),
      (actionId >> 8) & 0xFF,
      actionId & 0xFF,
      duration.wire,
      (seconds >> 8) & 0xFF,
      seconds & 0xFF,
      effects.length,
      for (final e in effects) ...e._bytes(),
      for (var i = effects.length; i < safrRuleMaxEffects; i++) ...const [
        0,
        0,
        0,
        0,
        0,
        0,
        0
      ],
      conditions.length,
      for (final c in conditions) ...c._bytes(),
      for (var i = conditions.length; i < safrRuleMaxConditions; i++) ...const [
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0
      ],
      0,
    ];
    assert(out.length == safrRuleRecordLen);
    return Uint8List.fromList(out);
  }

  /// Null for a record whose shape the board could not have sent (a kind,
  /// cause, duration or count that does not exist, a short record). What it
  /// says is taken as sent: what the board holds is what the tablet shows.
  static SafrRule? parse(Uint8List p, [int off = 0]) {
    if (p.length < off + safrRuleRecordLen) return null;
    final causeEvent = SafrRuleCause.fromWire(p[off + 3]);
    final cause = SafrSelector._read(p, off + 5);
    final duration = SafrRuleDuration.fromWire(p[off + 14]);
    final effectCount = p[off + 17];
    final condCount = p[off + 46];
    if (causeEvent == null ||
        cause == null ||
        duration == null ||
        effectCount > safrRuleMaxEffects ||
        condCount > safrRuleMaxConditions) {
      return null;
    }
    final effects = <SafrSelector>[];
    for (var i = 0; i < effectCount; i++) {
      final e = SafrSelector._read(p, off + 18 + i * safrSelectorLen);
      if (e == null) return null;
      effects.add(e);
    }
    final conditions = <SafrCondition>[];
    for (var i = 0; i < condCount; i++) {
      final c = SafrCondition._read(p, off + 47 + i * safrConditionLen);
      if (c == null) return null;
      conditions.add(c);
    }
    return SafrRule(
      id: (p[off] << 8) | p[off + 1],
      enabled: p[off + 2] & 0x01 != 0,
      causeEvent: causeEvent,
      causeMask: p[off + 4],
      cause: cause,
      actionId: (p[off + 12] << 8) | p[off + 13],
      duration: duration,
      seconds: (p[off + 15] << 8) | p[off + 16],
      effects: effects,
      conditions: conditions,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SafrRule &&
      other.id == id &&
      other.enabled == enabled &&
      other.causeEvent == causeEvent &&
      other.causeMask == causeMask &&
      other.cause == cause &&
      other.actionId == actionId &&
      other.duration == duration &&
      other.seconds == seconds &&
      _listEq(other.effects, effects) &&
      _listEq(other.conditions, conditions);

  @override
  int get hashCode => Object.hash(
      id,
      enabled,
      causeEvent,
      causeMask,
      cause,
      actionId,
      duration,
      seconds,
      Object.hashAll(effects),
      Object.hashAll(conditions));

  @override
  String toString() => 'SafrRule($id ${enabled ? 'on' : 'off'} '
      '${causeEvent.name}/$causeMask @$cause → $effects action $actionId '
      '${duration.name} $seconds, ${conditions.length} cond)';
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// `RULE_TABLE` (0x17, §14.4): one page of the board's rule table.
class SafrRuleTablePayload extends SafrV2Payload {
  const SafrRuleTablePayload({
    required this.page,
    required this.pageCount,
    required this.total,
    required this.rev,
    required this.rules,
  });

  final int page; // 1-based
  final int pageCount;
  final int total;
  final int rev;
  final List<SafrRule> rules;

  bool get isLastPage => page >= pageCount;

  static SafrRuleTablePayload? parse(Uint8List p) {
    if (p.length < safrRuleTableHeaderLen) return null;
    final count = p[6];
    if (count > safrRulesPerPage ||
        p.length < safrRuleTableHeaderLen + count * safrRuleRecordLen) {
      return null;
    }
    final rules = <SafrRule>[];
    for (var i = 0; i < count; i++) {
      final r =
          SafrRule.parse(p, safrRuleTableHeaderLen + i * safrRuleRecordLen);
      if (r == null) return null;
      rules.add(r);
    }
    return SafrRuleTablePayload(
      page: p[0],
      pageCount: p[1],
      total: (p[2] << 8) | p[3],
      rev: (p[4] << 8) | p[5],
      rules: rules,
    );
  }

  static Uint8List build({
    required int page,
    required int pageCount,
    required int total,
    required int rev,
    required List<SafrRule> rules,
  }) {
    if (rules.length > safrRulesPerPage) {
      throw ArgumentError('more than $safrRulesPerPage rules in one page');
    }
    return Uint8List.fromList([
      page & 0xFF,
      pageCount & 0xFF,
      (total >> 8) & 0xFF,
      total & 0xFF,
      (rev >> 8) & 0xFF,
      rev & 0xFF,
      rules.length,
      for (final r in rules) ...r.build(),
    ]);
  }
}

/// One user ACTION record (§14.11, 7 + n bytes): a name for something a
/// unit's firmware already does.
class SafrAction {
  const SafrAction({
    required this.id,
    this.kind = kindSounder,
    required this.mode,
    this.durationS = 0,
    required this.name,
  });

  /// `KIND`: 1 sounder (2 relay is reserved).
  static const kindSounder = 1;

  final int id;
  final int kind;

  /// `SOUND` `MODE`: 2 alert · 3 chirp — never 1 for a user action.
  final int mode;

  /// 0 = until the rearme, else 1–3600 s.
  final int durationS;
  final String name;

  /// Why the board would refuse it (`DETAIL 0x04` / `0x05`); null = it
  /// takes it.
  String? get problem {
    if (id < safrFirstUserActionId || id > 0xFFFF) {
      return 'número reservado às ações do sistema';
    }
    if (kind != kindSounder) return 'tipo de dispositivo ainda não suportado';
    if (mode != SafrSoundMode.alert.wire && mode != SafrSoundMode.chirp.wire) {
      return 'som não permitido numa ação criada por você';
    }
    if (durationS < 0 || durationS > safrRuleMaxSeconds) {
      return 'tempo fora de 1 s a 60 min';
    }
    final n = utf8.encode(name).length;
    if (n < 1) return 'dê um nome à ação';
    if (n > safrActionNameMaxLen) return 'nome longo demais';
    return null;
  }

  bool get isValid => problem == null;

  SafrAction copyWith({int? mode, int? durationS, String? name}) => SafrAction(
        id: id,
        kind: kind,
        mode: mode ?? this.mode,
        durationS: durationS ?? this.durationS,
        name: name ?? this.name,
      );

  Uint8List build() => Uint8List.fromList([
        (id >> 8) & 0xFF,
        id & 0xFF,
        kind & 0xFF,
        mode & 0xFF,
        (durationS >> 8) & 0xFF,
        durationS & 0xFF,
        ..._str(name, safrActionNameMaxLen),
      ]);

  static SafrAction _read(_Reader r) => SafrAction(
        id: r.u16(),
        kind: r.u8(),
        mode: r.u8(),
        durationS: r.u16(),
        name: r.str(safrActionNameMaxLen),
      );

  /// Null for a record that is short or has bytes left over.
  static SafrAction? parse(Uint8List p) {
    try {
      final r = _Reader(p);
      final a = _read(r);
      return r.atEnd ? a : null;
    } on FormatException {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SafrAction &&
      other.id == id &&
      other.kind == kind &&
      other.mode == mode &&
      other.durationS == durationS &&
      other.name == name;

  @override
  int get hashCode => Object.hash(id, kind, mode, durationS, name);

  @override
  String toString() => 'SafrAction($id "$name" mode $mode, $durationS s)';
}

/// `ACTION_TABLE` (0x1B, §14.11): one page of the board's user actions. The
/// built-in actions are never in it.
class SafrActionTablePayload extends SafrV2Payload {
  const SafrActionTablePayload({
    required this.page,
    required this.pageCount,
    required this.total,
    required this.rev,
    required this.actions,
  });

  final int page; // 1-based
  final int pageCount;
  final int total;
  final int rev;
  final List<SafrAction> actions;

  bool get isLastPage => page >= pageCount;

  static SafrActionTablePayload? parse(Uint8List p) {
    try {
      final r = _Reader(p);
      final page = r.u8();
      final pageCount = r.u8();
      final total = r.u16();
      final rev = r.u16();
      final count = r.u8();
      if (count > safrActionsPerPage) return null;
      final actions = [for (var i = 0; i < count; i++) SafrAction._read(r)];
      return SafrActionTablePayload(
        page: page,
        pageCount: pageCount,
        total: total,
        rev: rev,
        actions: actions,
      );
    } on FormatException {
      return null;
    }
  }

  static Uint8List build({
    required int page,
    required int pageCount,
    required int total,
    required int rev,
    required List<SafrAction> actions,
  }) {
    if (actions.length > safrActionsPerPage) {
      throw ArgumentError('more than $safrActionsPerPage actions in one page');
    }
    return Uint8List.fromList([
      page & 0xFF,
      pageCount & 0xFF,
      (total >> 8) & 0xFF,
      total & 0xFF,
      (rev >> 8) & 0xFF,
      rev & 0xFF,
      actions.length,
      for (final a in actions) ...a.build(),
    ]);
  }
}

/// RULE_EVENT `WHAT` (§14.12).
enum SafrRuleEventWhat {
  fired(1),

  /// The cause of a WHILE rule ended; its outputs were released.
  ended(2),

  /// Matched, a condition was false — nothing sent.
  conditionFalse(3),

  /// Matched, no sounder behind its selectors.
  noOutput(4);

  const SafrRuleEventWhat(this.wire);
  final int wire;

  static SafrRuleEventWhat? fromWire(int v) {
    for (final w in values) {
      if (w.wire == v) return w;
    }
    return null;
  }
}

/// `RULE_EVENT` (0x1C, §14.12): what the board did with a rule, the moment
/// it did it.
class SafrRuleEventPayload extends SafrV2Payload {
  const SafrRuleEventPayload({
    required this.ruleId,
    required this.what,
    required this.causeMac,
    required this.eventCodeRaw,
    required this.actionId,
    this.mode = 0,
    this.seconds = 0,
    this.units = const [],
  });

  /// Outputs listed at most (§14.12 COUNT).
  static const maxUnits = 16;
  static const headerLen = 16;

  /// 0 = the floor (§14.6 item 6).
  final int ruleId;
  final SafrRuleEventWhat what;
  final String causeMac;
  final int eventCodeRaw;
  final int actionId;

  /// `MODE` sent (0 for anything but [SafrRuleEventWhat.fired]).
  final int mode;

  /// `T` sent, seconds; 0 = until the rearme.
  final int seconds;

  /// The units the board sent to (fired) or released (ended).
  final List<String> units;

  bool get isFloor => ruleId == 0;
  SafrEventCode get eventCode => SafrEventCode.fromWire(eventCodeRaw);

  static SafrRuleEventPayload? parse(Uint8List p) {
    if (p.length < headerLen) return null;
    final what = SafrRuleEventWhat.fromWire(p[2]);
    final count = p[15];
    if (what == null || count > maxUnits || p.length < headerLen + 6 * count) {
      return null;
    }
    return SafrRuleEventPayload(
      ruleId: (p[0] << 8) | p[1],
      what: what,
      causeMac: safrMacToString(p.sublist(3, 9)),
      eventCodeRaw: p[9],
      actionId: (p[10] << 8) | p[11],
      mode: p[12],
      seconds: (p[13] << 8) | p[14],
      units: [
        for (var i = 0; i < count; i++)
          safrMacToString(p.sublist(headerLen + 6 * i, headerLen + 6 * i + 6)),
      ],
    );
  }

  Uint8List build() {
    if (units.length > maxUnits) {
      throw ArgumentError('more than $maxUnits units in a RULE_EVENT');
    }
    return Uint8List.fromList([
      (ruleId >> 8) & 0xFF,
      ruleId & 0xFF,
      what.wire,
      ...safrMacToBytes(causeMac),
      eventCodeRaw & 0xFF,
      (actionId >> 8) & 0xFF,
      actionId & 0xFF,
      mode & 0xFF,
      (seconds >> 8) & 0xFF,
      seconds & 0xFF,
      units.length,
      for (final m in units) ...safrMacToBytes(m),
    ]);
  }
}

/// `SET_RULE` ARGS (CMD 0x23): one RULE record.
abstract final class SafrSetRuleArgs {
  static Uint8List build(SafrRule rule) => rule.build();

  static SafrRule? parse(Uint8List p) =>
      p.length == safrRuleRecordLen ? SafrRule.parse(p) : null;
}

/// `DEL_RULE` (0x24) / `DEL_ACTION` (0x2B) ARGS: the id, `u16`.
abstract final class SafrIdArgs {
  static Uint8List build(int id) =>
      Uint8List.fromList([(id >> 8) & 0xFF, id & 0xFF]);

  static int? parse(Uint8List p) => p.length == 2 ? (p[0] << 8) | p[1] : null;
}

/// `GET_RULES` (0x25) / `GET_ACTIONS` (0x2C) ARGS: `PAGE u8` (0 = all).
abstract final class SafrGetPageArgs {
  static Uint8List build({int page = 0}) => Uint8List.fromList([page & 0xFF]);
}

/// `SET_ACTION` ARGS (CMD 0x2A): one ACTION record.
abstract final class SafrSetActionArgs {
  static Uint8List build(SafrAction action) => action.build();

  static SafrAction? parse(Uint8List p) => SafrAction.parse(p);
}

/// `SOUND` ARGS (CMD 0x06): `MODE u8 ‖ DURATION_S u16`. The board sends it;
/// the console reads it.
abstract final class SafrSoundArgs {
  static Uint8List build({required int mode, int durationS = 0}) =>
      Uint8List.fromList(
          [mode & 0xFF, (durationS >> 8) & 0xFF, durationS & 0xFF]);

  static ({int mode, int durationS})? parse(Uint8List p) =>
      p.length == 3 ? (mode: p[0], durationS: (p[1] << 8) | p[2]) : null;
}
