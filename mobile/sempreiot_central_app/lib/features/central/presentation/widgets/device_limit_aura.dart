import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/theme_ext.dart';
import '../../application/topology_provider.dart';
import '../../domain/readings/reading_status.dart';
import 'reading_status_icon.dart';

/// A unit whose temperature or humidity is outside the user's limits
/// (protocol §15.6) breathes an aura around its picture, wherever it is
/// drawn (2026-12-10; a bright band and a wide glow since 2026-12-15: it could
/// barely be seen on Rede): orange when a reading is above its maximum, yellow
/// when one is below its minimum (orange wins when both happen). Slow —
/// one breath every [period], in which it swells a little and never leaves
/// the picture — so it can not be taken for an alarm, which is red rings
/// running outwards and the ALARME tag.
///
/// Always shown: it is the warning itself, not one of the icons Rede's
/// strip can hide. Not drawn for a unit that is not heard (its reading is
/// old), in alarm (the alarm speaks), with no sensor, or inside its limits.
/// It is not the unit's LED and mirrors nothing of it: a limit never
/// changes the LED.
///
/// A direct child of the avatar's Stack, behind everything else. Only its
/// opacity and its scale move — the glow is painted once. With reduced motion it is a
/// still glow.
class DeviceLimitAura extends StatefulWidget {
  const DeviceLimitAura({super.key, required this.node, required this.size});

  final TopologyNode node;

  /// The avatar's layout box; the aura reaches [spread] of it beyond.
  final double size;

  static const auraKey = ValueKey('device-limit-aura');
  static const period = Duration(milliseconds: 3200);
  static const spread = 0.60;

  /// The glow at its faintest and, still, with reduced motion.
  static const minOpacity = 0.80;
  static const stillOpacity = 1.0;

  /// How small it is at its faintest; full size at its brightest.
  static const minScale = 0.88;

  /// The level the aura of [node] says — null: no aura.
  static ReadingLevel? levelFor(TopologyNode node) {
    if (node.layer == 0 || !node.online || node.alarmLatched) return null;
    final status = readingStatusOfNode(node);
    if (!status.crossed) return null;
    return status.temperature == ReadingLevel.high ||
            status.humidity == ReadingLevel.high
        ? ReadingLevel.high
        : ReadingLevel.low;
  }

  @override
  State<DeviceLimitAura> createState() => _DeviceLimitAuraState();
}

/// One breath over the period, from [min] to 1 and back — a cosine, no
/// corners.
class _Breath extends Animatable<double> {
  const _Breath(this.min);

  final double min;

  @override
  double transform(double t) =>
      min + (1 - min) * (0.5 - 0.5 * math.cos(2 * math.pi * t));
}

class _DeviceLimitAuraState extends State<DeviceLimitAura>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: DeviceLimitAura.period);
  late final Animation<double> _breath =
      _controller.drive(const _Breath(DeviceLimitAura.minOpacity));
  late final Animation<double> _swell =
      _controller.drive(const _Breath(DeviceLimitAura.minScale));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      // Every aura on screen breathes together: the phase is the clock's.
      final ms = DeviceLimitAura.period.inMilliseconds;
      _controller.value = (DateTime.now().millisecondsSinceEpoch % ms) / ms;
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final level = DeviceLimitAura.levelFor(widget.node) ?? ReadingLevel.high;
    final color = readingLevelColor(context, ReadingKind.temperature, level);
    final bright = Color.lerp(color, Colors.white, 0.25)!;
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final out = -widget.size * DeviceLimitAura.spread;
    return Positioned(
      left: out,
      top: out,
      right: out,
      bottom: out,
      child: IgnorePointer(
        child: FadeTransition(
          key: DeviceLimitAura.auraKey,
          opacity: still
              ? const AlwaysStoppedAnimation(DeviceLimitAura.stillOpacity)
              : _breath,
          child: ScaleTransition(
            scale: still ? const AlwaysStoppedAnimation(1) : _swell,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                // The picture ends at 0.45 of the way out: a solid, bright
                // band against it, a hard edge, then the glow.
                gradient: RadialGradient(
                  colors: [
                    color,
                    bright,
                    bright,
                    color.withValues(alpha: 0.75),
                    color.withValues(alpha: 0.35),
                    color.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.45, 0.60, 0.62, 0.80, 1.0],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the aura is about, beside the unit on Rede (2026-12-15): the
/// thermometer, the drop or both, side by side, level with the picture — the
/// pictures of the unit's own card ([ReadingStatusIcon]), still, each on a
/// plate so it reads over the glow. Only the readings that are out, and only
/// while there is an aura.
///
/// A direct child of the Stack that holds the avatar. [maxIcons] of them
/// (smoke and battery are to come) fit in the room the map keeps beside a
/// unit, so they never reach a neighbour.
class DeviceLimitIcons extends StatelessWidget {
  const DeviceLimitIcons({
    super.key,
    required this.node,
    required this.size,
    this.onRight = false,
  });

  final TopologyNode node;

  /// The avatar's layout box.
  final double size;

  /// On the right of the picture: the radial map, when a neighbour is in the
  /// way on the left.
  final bool onRight;

  static const maxIcons = 4;
  static const _gap = 1.0;

  /// Between the row and the picture, clear of the moon / plug.
  static const aside = 2.0;

  static double plateFor(double size) => size * 0.34;

  static double widthFor(int count, double size) =>
      count * plateFor(size) + (count - 1) * _gap;

  static ValueKey<String> keyOf(ReadingKind kind) =>
      ValueKey('device-limit-icon-${kind.name}');

  /// The readings of [node] that are out; empty when it has no aura.
  static List<ReadingKind> outOf(TopologyNode node) {
    if (DeviceLimitAura.levelFor(node) == null) return const [];
    final status = readingStatusOfNode(node);
    return [
      for (final kind in ReadingKind.values)
        if ((status.of(kind) ?? ReadingLevel.ok) != ReadingLevel.ok) kind,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final status = readingStatusOfNode(node);
    final out = outOf(node);
    final plate = plateFor(size);
    return Positioned(
      left: onRight ? size + aside : null,
      right: onRight ? null : size + aside,
      top: (size - plate) / 2,
      width: widthFor(maxIcons, size),
      height: plate,
      child: IgnorePointer(
        child: Row(
          // Against the picture, whatever their number.
          mainAxisAlignment:
              onRight ? MainAxisAlignment.start : MainAxisAlignment.end,
          children: [
            for (final (i, kind) in out.indexed) ...[
              if (i > 0) const SizedBox(width: _gap),
              _plate(context, kind, status.of(kind)!, plate),
            ],
          ],
        ),
      ),
    );
  }

  Widget _plate(BuildContext context, ReadingKind kind, ReadingLevel level,
          double plate) =>
      Semantics(
        label: readingStatusWords(kind, level),
        child: Container(
          key: keyOf(kind),
          width: plate,
          height: plate,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: context.surfaceColor,
            border: Border.all(
                color: readingLevelColor(context, kind, level), width: 1),
          ),
          child: ReadingStatusIcon(kind: kind, level: level, size: plate * 0.8),
        ),
      );
}
