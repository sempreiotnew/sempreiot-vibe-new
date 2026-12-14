import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/topology_provider.dart';
import '../../domain/readings/reading_status.dart';

// A unit's temperature and humidity against the user's limits, drawn
// (2026-12-09): one picture per reading — a 3D thermometer, a 3D drop —
// whose colour and fill say the status, on the unit's card: its labels and its readings
// tile. On the unit's picture a crossed limit is an aura
// (device_limit_aura.dart), never an icon.
//
//   temperature   normal green · high orange · low yellow
//   humidity      normal blue  · high orange · low yellow
//   fill          high full · normal half · low nearly empty
//
// Never the alarm's red for a limit: a crossed limit is a warning (protocol
// §15.6); the red thermometer is a heat alarm's. Nothing here is an LED. A unit with no sensor draws nothing.

/// Orange: a reading above the user's maximum.
const readingHighColor = Color(0xFFF97316);

/// Yellow: a reading below the user's minimum (darker on a light theme, so
/// it still reads on white).
const readingLowColorDark = Color(0xFFFACC15);
const readingLowColorLight = Color(0xFFCA8A04);

/// The colour of a reading's status.
Color readingLevelColor(
        BuildContext context, ReadingKind kind, ReadingLevel level) =>
    switch (level) {
      ReadingLevel.high => readingHighColor,
      ReadingLevel.low =>
        context.isDark ? readingLowColorDark : readingLowColorLight,
      ReadingLevel.ok =>
        kind == ReadingKind.temperature ? AppColors.success : AppColors.info,
    };

/// What [node] measures against the limits — empty for a unit that sent no
/// reading (no sensor connected).
ReadingStatus readingStatusOfNode(TopologyNode node) => ReadingStatus.of(
      tempTenths: node.tempTenths,
      humidityPct: node.humidityPct,
      limitWarnings: node.limitWarnings,
    );

/// The picture of a reading's status: `assets/icons/reading_<kind>_<level>.png`.
String readingIconAsset(ReadingKind kind, ReadingLevel level,
    {bool alarm = false}) {
  final what = kind == ReadingKind.temperature ? 'temp' : 'hum';
  if (alarm && kind == ReadingKind.temperature) {
    return 'assets/icons/reading_temp_alarm.png';
  }
  return 'assets/icons/reading_${what}_${level.name}.png';
}

/// The thermometer or the drop of one reading, as a small 3D picture
/// (2026-12-10; rendered by tool/blender/reading_icons.py) in the colour of
/// its [level] and filled by it: full when high, half when normal, nearly
/// empty when low. Still — what moves for a crossed limit is the aura
/// around the unit (device_limit_aura.dart).
class ReadingStatusIcon extends StatelessWidget {
  const ReadingStatusIcon({
    super.key,
    required this.kind,
    required this.level,
    this.size = 18,
    this.muted = false,
    this.alarm = false,
  });

  final ReadingKind kind;
  final ReadingLevel level;
  final double size;

  /// The unit is not heard: the same picture in grey, faded.
  final bool muted;

  /// A heat alarm: the thermometer full and red — the alarm's colour, only
  /// here.
  final bool alarm;

  static const _grey = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 0.6, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final picture = Image.asset(
      readingIconAsset(kind, level, alarm: alarm && !muted),
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      errorBuilder: (_, __, ___) => SizedBox(width: size, height: size),
    );
    return muted ? ColorFiltered(colorFilter: _grey, child: picture) : picture;
  }
}

/// "Temperatura alta" with its icon: the label of one reading's status on
/// a unit's card.
class ReadingStatusLabel extends StatelessWidget {
  const ReadingStatusLabel({
    super.key,
    required this.kind,
    required this.level,
    this.muted = false,
  });

  final ReadingKind kind;
  final ReadingLevel level;

  /// The unit is not heard: the last status it said, in grey and still.
  final bool muted;

  static ValueKey<String> keyOf(ReadingKind kind) =>
      ValueKey('reading-status-label-${kind.name}');

  @override
  Widget build(BuildContext context) {
    final color = muted
        ? context.textSecondary.withValues(alpha: 0.8)
        : readingLevelColor(context, kind, level);
    final words = readingStatusWords(kind, level);
    return Semantics(
      label: words,
      excludeSemantics: true,
      child: Container(
        key: keyOf(kind),
        padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.13),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ReadingStatusIcon(
              kind: kind,
              level: level,
              size: 16,
              muted: muted,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                words,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
