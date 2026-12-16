import '../safr/safr_v2_payloads.dart';
import '../when_words.dart';

// The user's sensor limits (protocol §15, v3.17; phase 4 brief §9.2, §9.4):
// the board's table as the tablet holds it, what a unit's effective limits
// are, the rules of the editor's −/+ and the words of a save's progress.
// Pure: no Flutter, no database — tested on their own.

/// What an entry of the limit table is for: a zone's default or one unit's
/// own limits.
class LimitTarget {
  const LimitTarget.zone(int this.zoneId) : mac = null;
  const LimitTarget.unit(String this.mac) : zoneId = null;

  final int? zoneId;
  final String? mac;

  bool get isZone => zoneId != null;

  SafrLimitScope get scope =>
      isZone ? SafrLimitScope.zone : SafrLimitScope.unit;

  /// The record the board would hold for [values].
  SafrLimit limit(SafrLimitValues values) =>
      isZone ? SafrLimit.zone(zoneId!, values) : SafrLimit.unit(mac!, values);

  @override
  bool operator ==(Object other) =>
      other is LimitTarget && other.zoneId == zoneId && other.mac == mac;

  @override
  int get hashCode => Object.hash(zoneId, mac);

  @override
  String toString() => isZone ? 'zone:$zoneId' : 'unit:$mac';
}

/// The board's limit table as it last sent it (LIMIT_TABLE, §15.3). Never
/// what was typed: an entry is here only once the board said so.
class LimitTable {
  const LimitTable({
    this.rev,
    this.zones = const {},
    this.units = const {},
    this.at,
  });

  /// Nothing received from the board yet.
  const LimitTable.unknown()
      : rev = null,
        zones = const {},
        units = const {},
        at = null;

  /// When the Central last sent it; null = not known.
  final DateTime? at;

  /// The table's revision; null = the board never sent one (an older board,
  /// or not asked yet).
  final int? rev;
  final Map<int, SafrLimitValues> zones;
  final Map<String, SafrLimitValues> units;

  bool get known => rev != null;

  SafrLimitValues? of(LimitTarget t) =>
      t.isZone ? zones[t.zoneId] : units[t.mac];

  /// A unit's effective limits (§15.1): its own entry, else its zone's,
  /// else none. Switched-off pairs are kept as stored.
  SafrLimitValues? effective(String mac, int? zoneId) =>
      units[mac] ?? (zoneId == null || zoneId == 0 ? null : zones[zoneId]);

  /// The board holds exactly [values] for [t] (null = holds no entry).
  bool holds(LimitTarget t, SafrLimitValues? values) => of(t) == values;
}

// ── The limit an event was judged against (2026-12-03) ─────────────────────

/// The limit a unit's limit EVENT (§15.5) was judged against, kept with the
/// event's line so the line says it for good — also after the limits
/// change: whose entry it was (the unit's own, or its zone's default, with
/// the zone's name of that moment) and the one value the event's code is
/// about (the maximum for "alta", the minimum for "baixa").
class LimitStamp {
  const LimitStamp({required this.own, this.zoneName, required this.value});

  /// The unit's own entry; false = its zone's default.
  final bool own;

  /// The zone's name when the line was written ([own] false); null = the
  /// tablet did not hold it.
  final String? zoneName;

  /// °C × 10 for a temperature code, whole % for a humidity code.
  final int value;

  Map<String, Object?> toJson() => {
        'own': own,
        if (!own && zoneName?.isNotEmpty == true) 'zone': zoneName,
        'value': value,
      };

  /// Null for a row that kept none (every line written before 2026-12-03).
  static LimitStamp? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final own = raw['own'];
    final value = raw['value'];
    if (own is! bool || value is! num) return null;
    final zone = raw['zone'];
    return LimitStamp(
      own: own,
      zoneName: zone is String && zone.isNotEmpty ? zone : null,
      value: value.toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LimitStamp &&
      other.own == own &&
      other.zoneName == zoneName &&
      other.value == value;

  @override
  int get hashCode => Object.hash(own, zoneName, value);

  @override
  String toString() => 'LimitStamp(${own ? 'own' : 'zone $zoneName'}, $value)';
}

/// How far inside its limit a reading is when the unit says the warning
/// ended (§15.5): 1.0 °C, 3 %.
const limitClearTempTenths = 10;
const limitClearHumidity = 3;

/// The limit to keep with a limit EVENT of [code], or null when the tablet
/// cannot say which one the unit used — a line then shows its reading
/// alone, never a limit that may be wrong:
///
/// - [pending]: the unit has not confirmed the limits the Central last sent
///   it (`PENDING_LIMITS`, §15.4), so it may still judge by the ones before;
/// - the entry that applies ([own], else [zone]) is switched off for this
///   reading, or there is none;
/// - the reading does not agree with the limit (the table changed between
///   the unit's decision and the event's arrival). The unit judges on
///   hundredths and the event carries tenths / whole %, so a reading equal
///   to the limit agrees.
LimitStamp? limitStampOf({
  required SafrEventCode code,
  required bool cleared,
  required int? tempTenths,
  required int? humidityPct,
  required SafrLimitValues? own,
  required SafrLimitValues? zone,
  String? zoneName,
  bool pending = false,
}) {
  if (pending) return null;
  final entry = own ?? zone;
  if (entry == null) return null;
  final (int? reading, int limit, bool on, bool high, int margin) =
      switch (code) {
    SafrEventCode.tempHigh => (
        tempTenths,
        entry.tMaxTenths,
        entry.tempOn,
        true,
        limitClearTempTenths
      ),
    SafrEventCode.tempLow => (
        tempTenths,
        entry.tMinTenths,
        entry.tempOn,
        false,
        limitClearTempTenths
      ),
    SafrEventCode.humidityHigh => (
        humidityPct,
        entry.hMax,
        entry.humOn,
        true,
        limitClearHumidity
      ),
    SafrEventCode.humidityLow => (
        humidityPct,
        entry.hMin,
        entry.humOn,
        false,
        limitClearHumidity
      ),
    _ => (null, 0, false, false, 0),
  };
  if (!on || reading == null) return null;
  final agrees = cleared
      ? (high ? reading <= limit - margin : reading >= limit + margin)
      : (high ? reading >= limit : reading <= limit);
  if (!agrees) return null;
  return LimitStamp(
    own: own != null,
    zoneName: own != null ? null : zoneName,
    value: limit,
  );
}

// ── Editor rules (§15.2) ───────────────────────────────────────────────────

/// One step of the temperature −/+: 1 °C.
const limitTempStepTenths = 10;

/// One step of the humidity −/+: 1 %.
const limitHumStep = 1;

/// The −/+ of the editor: every value stays inside §15.2 — the range of the
/// pair and its distance to the other value of the pair. A value that
/// reaches the other one of its pair pushes it along, keeping that distance
/// (2026-12-08; until then it stopped there): the minimum going up carries
/// the maximum, the maximum going down carries the minimum, and each stops
/// only where the range ends.
extension LimitSteps on SafrLimitValues {
  SafrLimitValues stepTempMin(int steps) {
    final lo = _clamp(tMinTenths + steps * limitTempStepTenths,
        safrLimitTempLoTenths, safrLimitTempHiTenths - safrLimitTempGapTenths);
    final pushed = lo + safrLimitTempGapTenths;
    return copyWith(
        tMinTenths: lo, tMaxTenths: tMaxTenths < pushed ? pushed : tMaxTenths);
  }

  SafrLimitValues stepTempMax(int steps) {
    final hi = _clamp(tMaxTenths + steps * limitTempStepTenths,
        safrLimitTempLoTenths + safrLimitTempGapTenths, safrLimitTempHiTenths);
    final pushed = hi - safrLimitTempGapTenths;
    return copyWith(
        tMaxTenths: hi, tMinTenths: tMinTenths > pushed ? pushed : tMinTenths);
  }

  SafrLimitValues stepHumMin(int steps) {
    final lo = _clamp(hMin + steps * limitHumStep, safrLimitHumLo,
        safrLimitHumHi - safrLimitHumGap);
    final pushed = lo + safrLimitHumGap;
    return copyWith(hMin: lo, hMax: hMax < pushed ? pushed : hMax);
  }

  SafrLimitValues stepHumMax(int steps) {
    final hi = _clamp(hMax + steps * limitHumStep,
        safrLimitHumLo + safrLimitHumGap, safrLimitHumHi);
    final pushed = hi - safrLimitHumGap;
    return copyWith(hMax: hi, hMin: hMin > pushed ? pushed : hMin);
  }

  bool get canLowerTempMin => tMinTenths > safrLimitTempLoTenths;
  bool get canRaiseTempMin =>
      tMinTenths < safrLimitTempHiTenths - safrLimitTempGapTenths;
  bool get canLowerTempMax =>
      tMaxTenths > safrLimitTempLoTenths + safrLimitTempGapTenths;
  bool get canRaiseTempMax => tMaxTenths < safrLimitTempHiTenths;
  bool get canLowerHumMin => hMin > safrLimitHumLo;
  bool get canRaiseHumMin => hMin < safrLimitHumHi - safrLimitHumGap;
  bool get canLowerHumMax => hMax > safrLimitHumLo + safrLimitHumGap;
  bool get canRaiseHumMax => hMax < safrLimitHumHi;

  /// Values a stored entry may carry outside the rules (a switched-off pair
  /// is not checked, §15.2) brought inside them, so switching it on sends
  /// something the board takes.
  SafrLimitValues normalised() {
    var tMin = _clamp(tMinTenths, safrLimitTempLoTenths,
        safrLimitTempHiTenths - safrLimitTempGapTenths);
    final tMax = _clamp(
        tMaxTenths, tMin + safrLimitTempGapTenths, safrLimitTempHiTenths);
    tMin = _clamp(tMin, safrLimitTempLoTenths, tMax - safrLimitTempGapTenths);
    var hMn = _clamp(hMin, safrLimitHumLo, safrLimitHumHi - safrLimitHumGap);
    final hMx = _clamp(hMax, hMn + safrLimitHumGap, safrLimitHumHi);
    hMn = _clamp(hMn, safrLimitHumLo, hMx - safrLimitHumGap);
    return copyWith(tMinTenths: tMin, tMaxTenths: tMax, hMin: hMn, hMax: hMx);
  }
}

int _clamp(int v, int lo, int hi) => v < lo ? lo : (v > hi ? hi : v);

/// "18–30 °C · 20–70 %", or "sem limites, só incêndio".
String limitSummary(SafrLimitValues? v) {
  if (v == null || v.isOff) return 'sem limites, só incêndio';
  return [
    if (v.tempOn)
      '${limitTempText(v.tMinTenths)}–${limitTempText(v.tMaxTenths)} °C',
    if (v.humOn) '${v.hMin}–${v.hMax} %',
  ].join(' · ');
}

/// A limit's temperature without the unit: "18", "-1,5".
String limitTempText(int tenths) {
  if (tenths % 10 == 0) return '${tenths ~/ 10}';
  final sign = tenths < 0 ? '-' : '';
  final abs = tenths.abs();
  return '$sign${abs ~/ 10},${abs % 10}';
}

// ── A save and its confirmations (brief §9.2 item 5) ───────────────────────

/// Where a save stands — read only from what came back: the board's ACK,
/// the LIMIT_TABLE it sent and the units' PENDING_LIMITS flags.
enum LimitSavePhase {
  /// Sent; the LIMIT_TABLE holding it has not come back.
  sending,

  /// The board refused it (its ACK said ERROR).
  refused,

  /// The board never answered.
  noAnswer,

  /// The board took it (ACK) and its table never came back, asked again
  /// three times: nothing is shown as confirmed, Salvar is free again.
  noTable,

  /// The table that came back holds it; the units are taking it.
  units,

  /// The table holds it and every unit that takes it acknowledged it (or
  /// no unit takes it).
  done,
}

class LimitSaveStatus {
  const LimitSaveStatus({
    required this.phase,
    this.unitsDone = 0,
    this.unitsTotal = 0,
    this.batteryWaiting = false,
    this.at,
    this.refusal,
  });

  final LimitSavePhase phase;
  final int unitsDone;
  final int unitsTotal;

  /// A battery unit still has to take it (it does on its next wake).
  final bool batteryWaiting;

  /// When the last confirmation arrived: the board's table or the last
  /// unit of this session's save, else the last table the Central sent.
  final DateTime? at;

  /// Why the board refused; with [LimitSavePhase.noAnswer], what a phone
  /// was told of who did not answer (null on the tablet: its cable).
  final String? refusal;

  bool get pending =>
      phase == LimitSavePhase.sending || phase == LimitSavePhase.units;
  bool get failed =>
      phase == LimitSavePhase.refused ||
      phase == LimitSavePhase.noAnswer ||
      phase == LimitSavePhase.noTable;

  /// The status line.
  String text({bool deleting = false}) {
    final when = at == null ? '' : ' em ${dateTimeWords(at!)}';
    return switch (phase) {
      LimitSavePhase.sending => 'Enviando à Central…',
      LimitSavePhase.refused =>
        'A Central recusou${refusal == null ? '' : ': $refusal'}.',
      LimitSavePhase.noAnswer => refusal == null
          ? 'A Central não respondeu. Verifique o cabo USB e tente de novo.'
          : 'Sem confirmação: $refusal.',
      LimitSavePhase.noTable =>
        'A Central aceitou, mas não devolveu a tabela para conferir. '
            'Toque em Salvar de novo.',
      LimitSavePhase.units => 'Confirmado pela Central · enviando aos '
          'detectores ($unitsDone de $unitsTotal)'
          '${batteryWaiting ? ' · bateria recebe ao acordar, até 60 s' : ''}',
      LimitSavePhase.done => unitsTotal == 0
          ? 'Confirmado pela Central$when'
          : 'Confirmado pela Central e '
              '${unitsTotal == 1 ? 'pelo detector' : 'pelos $unitsTotal detectores'}'
              '$when',
    };
  }
}

// ── One unit of a save, on the confirmation sheet ──────────────────────────

/// Where one unit stands in a save — from what came back only.
enum LimitUnitSend {
  /// The Central has not confirmed the save yet: nothing was sent to it.
  waiting,

  /// The Central holds the limits and is sending them to this unit (one
  /// check).
  sent,

  /// The unit acknowledged them (two checks).
  confirmed,

  /// Every attempt went unanswered: timed out, offered again.
  failed,
}

/// The attempts of a save, per kind of unit (2026-12-08). The tablet sends
/// the save again by itself — which makes the Central send every unit of it
/// its limits at once — and says which attempt it is on; only when all of
/// them went unanswered is the unit shown as timed out, with "Tentar de
/// novo".
///
/// A mains unit answers in seconds: an attempt every 10 s. A battery unit
/// only listens when it wakes, every 60 s (§15.7): one attempt per wake.
const limitMainsAttempts = 4;
const limitMainsAttemptEvery = Duration(seconds: 10);
const limitBatteryAttempts = 3;
const limitBatteryAttemptEvery = Duration(seconds: 65);

/// A save that cannot be sent again (a DEL_LIMIT: the entry is gone, a
/// second one is refused): one attempt, and the Central's own resending
/// (once a minute, §15.4) is what the unit is waited for.
const limitUnitTimeoutMains = Duration(seconds: 90);
const limitUnitTimeoutBattery = Duration(seconds: 150);

/// One unit of a save, as its row says it.
class LimitUnitProgress {
  const LimitUnitProgress(this.state,
      {this.attempt = 1, this.attempts = 1, this.secondsLeft = 0});

  final LimitUnitSend state;

  /// Which attempt is waiting for its answer (1-based), of [attempts].
  final int attempt;
  final int attempts;

  /// Until the next attempt — or, on the last one, until it is given up.
  final int secondsLeft;

  bool get lastAttempt => attempt >= attempts;
}

/// [started]: the Central's table holding the save arrived. [confirmed]:
/// the unit was seen acknowledging it. [elapsedS]: seconds since the first
/// attempt (or since "Tentar de novo"). [resends]: the save can be sent
/// again (false = a delete: one attempt, the long wait).
LimitUnitProgress limitUnitProgress({
  required bool started,
  required bool confirmed,
  required bool battery,
  required int elapsedS,
  bool resends = true,
}) {
  if (confirmed) return const LimitUnitProgress(LimitUnitSend.confirmed);
  if (!started) return const LimitUnitProgress(LimitUnitSend.waiting);
  final attempts = !resends
      ? 1
      : battery
          ? limitBatteryAttempts
          : limitMainsAttempts;
  final every = (!resends
          ? (battery ? limitUnitTimeoutBattery : limitUnitTimeoutMains)
          : (battery ? limitBatteryAttemptEvery : limitMainsAttemptEvery))
      .inSeconds;
  if (elapsedS >= attempts * every) {
    return LimitUnitProgress(LimitUnitSend.failed,
        attempt: attempts, attempts: attempts);
  }
  return LimitUnitProgress(
    LimitUnitSend.sent,
    attempt: elapsedS ~/ every + 1,
    attempts: attempts,
    secondsLeft: every - elapsedS % every,
  );
}

/// True when a new attempt is due at [elapsedS] for a unit of this kind
/// that has not confirmed.
bool limitAttemptDue({required bool battery, required int elapsedS}) {
  final attempts = battery ? limitBatteryAttempts : limitMainsAttempts;
  final every =
      (battery ? limitBatteryAttemptEvery : limitMainsAttemptEvery).inSeconds;
  return elapsedS > 0 && elapsedS % every == 0 && elapsedS < attempts * every;
}

/// One unit an entry reaches, as the screen knows it.
class LimitUnit {
  const LimitUnit({
    required this.mac,
    required this.pendingLimits,
    this.battery = false,
    this.inBoardTable = true,
  });

  final String mac;

  /// Its PENDING_LIMITS flag as the board last said (§7.12).
  final bool pendingLimits;
  final bool battery;

  /// The board lists it (DEVICE_TABLE): its flag means something.
  final bool inBoardTable;
}

/// Where an entry stands when no save of this session is in flight: from
/// the table and the units' flags alone. Null = nothing to say (no entry,
/// no unit waiting).
LimitSaveStatus? limitRestingStatus({
  required bool held,
  required List<LimitUnit> units,
  DateTime? tableAt,
}) {
  final listed = [
    for (final u in units)
      if (u.inBoardTable) u
  ];
  final waiting = [
    for (final u in listed)
      if (u.pendingLimits) u
  ];
  if (waiting.isNotEmpty) {
    return LimitSaveStatus(
      phase: LimitSavePhase.units,
      unitsDone: listed.length - waiting.length,
      unitsTotal: listed.length,
      batteryWaiting: waiting.any((u) => u.battery),
    );
  }
  if (!held) return null;
  return LimitSaveStatus(
      phase: LimitSavePhase.done, unitsTotal: listed.length, at: tableAt);
}
