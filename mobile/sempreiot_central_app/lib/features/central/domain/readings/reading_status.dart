import '../safr/safr_v2_payloads.dart' show SafrEventCode;

// What a unit's temperature and humidity are against the user's limits
// (protocol §15.5 / §15.6), from the unit's own word: its active limit
// warnings (`MeshDevices.limitWarnings`). Decided 2026-12-09: every unit
// that measures says it on its card — a label per reading, the readings
// tile — and, when a limit is crossed, as a soft aura around its picture
// wherever it is drawn (2026-12-10). A unit with no sensor says nothing.

/// What is measured.
enum ReadingKind { temperature, humidity }

/// Where a reading stands against the user's limits. [ok]: no limit of
/// its kind is crossed (also when none was set — nothing is crossed).
enum ReadingLevel { ok, high, low }

/// A unit's two readings against the limits; null for one it does not
/// measure.
class ReadingStatus {
  const ReadingStatus({this.temperature, this.humidity});

  final ReadingLevel? temperature;
  final ReadingLevel? humidity;

  /// The unit measures nothing: nothing is drawn for it.
  bool get isEmpty => temperature == null && humidity == null;

  /// A limit is crossed.
  bool get crossed =>
      (temperature != null && temperature != ReadingLevel.ok) ||
      (humidity != null && humidity != ReadingLevel.ok);

  ReadingLevel? of(ReadingKind kind) => switch (kind) {
        ReadingKind.temperature => temperature,
        ReadingKind.humidity => humidity,
      };

  /// From what the unit sent: a kind it never sent a reading of is not
  /// measured (no sensor connected). [limitWarnings] are the
  /// `safrLimitWarn*` bits; high wins should both bits of a kind be set.
  factory ReadingStatus.of({
    required int? tempTenths,
    required int? humidityPct,
    required int limitWarnings,
  }) {
    ReadingLevel level(SafrEventCode high, SafrEventCode low) =>
        limitWarnings & high.limitBit != 0
            ? ReadingLevel.high
            : limitWarnings & low.limitBit != 0
                ? ReadingLevel.low
                : ReadingLevel.ok;
    return ReadingStatus(
      temperature: tempTenths == null
          ? null
          : level(SafrEventCode.tempHigh, SafrEventCode.tempLow),
      humidity: humidityPct == null
          ? null
          : level(SafrEventCode.humidityHigh, SafrEventCode.humidityLow),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReadingStatus &&
      other.temperature == temperature &&
      other.humidity == humidity;

  @override
  int get hashCode => Object.hash(temperature, humidity);
}

/// "Temperatura alta" / "Umidade normal": the status in words.
String readingStatusWords(ReadingKind kind, ReadingLevel level) {
  final what = kind == ReadingKind.temperature ? 'Temperatura' : 'Umidade';
  return switch (level) {
    ReadingLevel.ok => '$what normal',
    ReadingLevel.high => '$what alta',
    ReadingLevel.low => '$what baixa',
  };
}

/// How full the icon is drawn for a level, 0..1: full when high, half when
/// normal, nearly empty when low.
double readingFillOf(ReadingLevel level) => switch (level) {
      ReadingLevel.high => 1.0,
      ReadingLevel.ok => 0.5,
      ReadingLevel.low => 0.15,
    };
