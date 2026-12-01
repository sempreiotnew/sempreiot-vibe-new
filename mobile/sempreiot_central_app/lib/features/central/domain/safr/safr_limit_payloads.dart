part of 'safr_v2_payloads.dart';

// ── v3.17 sensor limits (docs/safr/protocol-safr-v3.md §15) ──────────────────
//
// The LIMIT record (§15.2), the board's LIMIT_TABLE (§15.3) and the ARGS of
// SET_LIMIT / DEL_LIMIT / GET_LIMITS (§7.6 0x27–0x29) and of the board's
// SET_LIMITS to a unit (§7.6 0x09, decoded for the console only). Byte
// layouts mirror firmware/components/core/siot_safr/src/safr_limits.c and are
// asserted against its host-test vectors (test/safr/safr_v317_limits_test
// .dart ↔ firmware/test/host/main/test_limits.c). Big-endian throughout.

/// Bytes of one LIMIT record.
const safrLimitRecordLen = 14;

/// LIMIT_TABLE header: PAGE ‖ PAGE_COUNT ‖ TOTAL u16 ‖ REV u16 ‖ COUNT.
const safrLimitTableHeaderLen = 7;

/// Records per LIMIT_TABLE page (§15.3: COUNT ≤ 13).
const safrLimitsPerPage = 13;

/// Bytes of SET_LIMITS ARGS (board → unit).
const safrSetLimitsLen = 9;

/// The ranges of §15.2, °C × 10 and whole %.
const safrLimitTempLoTenths = -200;
const safrLimitTempHiTenths = 550;
const safrLimitTempGapTenths = 20;
const safrLimitHumLo = 5;
const safrLimitHumHi = 95;
const safrLimitHumGap = 10;

/// LIMIT FLAGS bits (§15.2).
const safrLimitFlagTemp = 0x01;
const safrLimitFlagHum = 0x02;

/// What a limit entry is for (§15.2 SCOPE).
enum SafrLimitScope {
  /// The default of a zone's units.
  zone(1),

  /// One unit's own limits — they replace its zone's.
  unit(2);

  const SafrLimitScope(this.wire);
  final int wire;

  static SafrLimitScope? fromWire(int v) {
    for (final s in values) {
      if (s.wire == v) return s;
    }
    return null;
  }
}

/// The four values and their two switches (§15.2 FLAGS..H_MAX). With a
/// switch off its two values are kept as typed and not checked.
class SafrLimitValues {
  const SafrLimitValues({
    this.tempOn = false,
    required this.tMinTenths,
    required this.tMaxTenths,
    this.humOn = false,
    required this.hMin,
    required this.hMax,
  });

  /// No limits at all (`FLAGS = 0`), with the numbers a new entry starts
  /// from.
  const SafrLimitValues.off()
      : tempOn = false,
        tMinTenths = 100,
        tMaxTenths = 350,
        humOn = false,
        hMin = 20,
        hMax = 80;

  final bool tempOn;
  final int tMinTenths;
  final int tMaxTenths;
  final bool humOn;
  final int hMin;
  final int hMax;

  int get flags =>
      (tempOn ? safrLimitFlagTemp : 0) | (humOn ? safrLimitFlagHum : 0);

  /// Neither pair is switched on.
  bool get isOff => !tempOn && !humOn;

  /// The board takes it (§15.2): every switched-on pair inside its range
  /// and far enough apart.
  bool get isValid {
    if (tempOn &&
        (tMinTenths < safrLimitTempLoTenths ||
            tMaxTenths > safrLimitTempHiTenths ||
            tMinTenths > tMaxTenths - safrLimitTempGapTenths)) {
      return false;
    }
    if (humOn &&
        (hMin < safrLimitHumLo ||
            hMax > safrLimitHumHi ||
            hMin > hMax - safrLimitHumGap)) {
      return false;
    }
    return true;
  }

  SafrLimitValues copyWith({
    bool? tempOn,
    int? tMinTenths,
    int? tMaxTenths,
    bool? humOn,
    int? hMin,
    int? hMax,
  }) =>
      SafrLimitValues(
        tempOn: tempOn ?? this.tempOn,
        tMinTenths: tMinTenths ?? this.tMinTenths,
        tMaxTenths: tMaxTenths ?? this.tMaxTenths,
        humOn: humOn ?? this.humOn,
        hMin: hMin ?? this.hMin,
        hMax: hMax ?? this.hMax,
      );

  /// FLAGS ‖ T_MIN i16 ‖ T_MAX i16 ‖ H_MIN ‖ H_MAX (7 bytes).
  List<int> _bytes() => [
        flags,
        (tMinTenths >> 8) & 0xFF,
        tMinTenths & 0xFF,
        (tMaxTenths >> 8) & 0xFF,
        tMaxTenths & 0xFF,
        hMin & 0xFF,
        hMax & 0xFF,
      ];

  static SafrLimitValues _read(Uint8List p, int off) => SafrLimitValues(
        tempOn: p[off] & safrLimitFlagTemp != 0,
        humOn: p[off] & safrLimitFlagHum != 0,
        tMinTenths: ((p[off + 1] << 8) | p[off + 2]).toSigned(16),
        tMaxTenths: ((p[off + 3] << 8) | p[off + 4]).toSigned(16),
        hMin: p[off + 5],
        hMax: p[off + 6],
      );

  @override
  bool operator ==(Object other) =>
      other is SafrLimitValues &&
      other.tempOn == tempOn &&
      other.tMinTenths == tMinTenths &&
      other.tMaxTenths == tMaxTenths &&
      other.humOn == humOn &&
      other.hMin == hMin &&
      other.hMax == hMax;

  @override
  int get hashCode =>
      Object.hash(tempOn, tMinTenths, tMaxTenths, humOn, hMin, hMax);

  @override
  String toString() => 'SafrLimitValues(T ${tempOn ? 'on' : 'off'} '
      '$tMinTenths..$tMaxTenths, H ${humOn ? 'on' : 'off'} $hMin..$hMax)';
}

/// One LIMIT record (§15.2): a zone's default or a unit's own limits.
class SafrLimit {
  const SafrLimit.zone(int this.zoneId, this.values)
      : scope = SafrLimitScope.zone,
        mac = null;

  const SafrLimit.unit(String this.mac, this.values)
      : scope = SafrLimitScope.unit,
        zoneId = null;

  final SafrLimitScope scope;

  /// SCOPE zone: the zone's label id (≠ 0).
  final int? zoneId;

  /// SCOPE unit: the unit's MAC, as the registry spells it.
  final String? mac;
  final SafrLimitValues values;

  /// `SCOPE ‖ REF[6]` — what DEL_LIMIT names.
  List<int> get key => _scopeRef(scope, zoneId: zoneId, mac: mac);

  /// The 14 bytes of §15.2.
  Uint8List build() => Uint8List.fromList([...key, ...values._bytes()]);

  /// Null for a record the board would refuse (bad scope, zone 0, padding
  /// that is not zero) or a short one. The values are taken as sent: what
  /// the board holds is what the tablet shows.
  static SafrLimit? parse(Uint8List p, [int off = 0]) {
    if (p.length < off + safrLimitRecordLen) return null;
    final scope = SafrLimitScope.fromWire(p[off]);
    final values = SafrLimitValues._read(p, off + 7);
    switch (scope) {
      case SafrLimitScope.zone:
        for (var i = off + 3; i < off + 7; i++) {
          if (p[i] != 0) return null;
        }
        final id = (p[off + 1] << 8) | p[off + 2];
        return id == 0 ? null : SafrLimit.zone(id, values);
      case SafrLimitScope.unit:
        return SafrLimit.unit(
            safrMacToString(p.sublist(off + 1, off + 7)), values);
      case null:
        return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SafrLimit &&
      other.scope == scope &&
      other.zoneId == zoneId &&
      other.mac == mac &&
      other.values == values;

  @override
  int get hashCode => Object.hash(scope, zoneId, mac, values);
}

List<int> _scopeRef(SafrLimitScope scope, {int? zoneId, String? mac}) =>
    switch (scope) {
      SafrLimitScope.zone => [
          scope.wire,
          (zoneId! >> 8) & 0xFF,
          zoneId & 0xFF,
          0,
          0,
          0,
          0,
        ],
      SafrLimitScope.unit => [scope.wire, ...safrMacToBytes(mac!)],
    };

/// `LIMIT_TABLE` (0x1A, §15.3): one page of the board's limit table.
class SafrLimitTablePayload extends SafrV2Payload {
  const SafrLimitTablePayload({
    required this.page,
    required this.pageCount,
    required this.total,
    required this.rev,
    required this.limits,
  });

  final int page; // 1-based
  final int pageCount;
  final int total;

  /// The table's revision: bumped by the board on every change.
  final int rev;
  final List<SafrLimit> limits;

  bool get isLastPage => page >= pageCount;

  /// Null for a page that is short or holds a record the board could not
  /// have sent.
  static SafrLimitTablePayload? parse(Uint8List p) {
    if (p.length < safrLimitTableHeaderLen) return null;
    final count = p[6];
    if (count > safrLimitsPerPage ||
        p.length < safrLimitTableHeaderLen + count * safrLimitRecordLen) {
      return null;
    }
    final limits = <SafrLimit>[];
    for (var i = 0; i < count; i++) {
      final l =
          SafrLimit.parse(p, safrLimitTableHeaderLen + i * safrLimitRecordLen);
      if (l == null) return null;
      limits.add(l);
    }
    return SafrLimitTablePayload(
      page: p[0],
      pageCount: p[1],
      total: (p[2] << 8) | p[3],
      rev: (p[4] << 8) | p[5],
      limits: limits,
    );
  }

  static Uint8List build({
    required int page,
    required int pageCount,
    required int total,
    required int rev,
    required List<SafrLimit> limits,
  }) {
    if (limits.length > safrLimitsPerPage) {
      throw ArgumentError('more than $safrLimitsPerPage limits in one page');
    }
    return Uint8List.fromList([
      page & 0xFF,
      pageCount & 0xFF,
      (total >> 8) & 0xFF,
      total & 0xFF,
      (rev >> 8) & 0xFF,
      rev & 0xFF,
      limits.length,
      for (final l in limits) ...l.build(),
    ]);
  }
}

/// `SET_LIMIT` ARGS (CMD 0x27): one LIMIT record.
abstract final class SafrSetLimitArgs {
  static Uint8List build(SafrLimit limit) => limit.build();

  static SafrLimit? parse(Uint8List p) =>
      p.length == safrLimitRecordLen ? SafrLimit.parse(p) : null;
}

/// `DEL_LIMIT` ARGS (CMD 0x28): `SCOPE ‖ REF[6]`.
abstract final class SafrDelLimitArgs {
  static Uint8List zone(int zoneId) =>
      Uint8List.fromList(_scopeRef(SafrLimitScope.zone, zoneId: zoneId));

  static Uint8List unit(String mac) =>
      Uint8List.fromList(_scopeRef(SafrLimitScope.unit, mac: mac));

  /// `(scope, zoneId, mac)`; null for a wrong length or scope.
  static ({SafrLimitScope scope, int? zoneId, String? mac})? parse(
      Uint8List p) {
    if (p.length != 7) return null;
    final scope = SafrLimitScope.fromWire(p[0]);
    return switch (scope) {
      SafrLimitScope.zone => (
          scope: scope!,
          zoneId: (p[1] << 8) | p[2],
          mac: null,
        ),
      SafrLimitScope.unit => (
          scope: scope!,
          zoneId: null,
          mac: safrMacToString(p.sublist(1, 7)),
        ),
      null => null,
    };
  }
}

/// `GET_LIMITS` ARGS (CMD 0x29): `PAGE u8` (0 = all).
abstract final class SafrGetLimitsArgs {
  static Uint8List build({int page = 0}) => Uint8List.fromList([page & 0xFF]);
}

/// `SET_LIMITS` ARGS (CMD 0x09, board → one unit, §15.4): `REV u16 ‖ FLAGS
/// ‖ T_MIN i16 ‖ T_MAX i16 ‖ H_MIN ‖ H_MAX`. The tablet never sends it; the
/// console reads it.
abstract final class SafrSetLimitsArgs {
  static Uint8List build({required int rev, required SafrLimitValues values}) =>
      Uint8List.fromList([(rev >> 8) & 0xFF, rev & 0xFF, ...values._bytes()]);

  static ({int rev, SafrLimitValues values})? parse(Uint8List p) =>
      p.length == safrSetLimitsLen
          ? (rev: (p[0] << 8) | p[1], values: SafrLimitValues._read(p, 2))
          : null;
}
