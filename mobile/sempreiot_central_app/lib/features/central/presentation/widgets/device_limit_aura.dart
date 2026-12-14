import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../application/topology_provider.dart';
import '../../domain/readings/reading_status.dart';
import 'reading_status_icon.dart';

/// A unit whose temperature or humidity is outside the user's limits
/// (protocol §15.6) breathes a soft aura around its picture, wherever it is
/// drawn (2026-12-10): orange when a reading is above its maximum, yellow
/// when one is below its minimum (orange wins when both happen). Slow and
/// quiet — one breath every [period] — so it can never be taken for an
/// alarm, which is red rings and the ALARME tag.
///
/// Always shown: it is the warning itself, not one of the icons Rede's
/// strip can hide. Not drawn for a unit that is not heard (its reading is
/// old), in alarm (the alarm speaks), with no sensor, or inside its limits.
/// It is not the unit's LED and mirrors nothing of it: a limit never
/// changes the LED.
///
/// A direct child of the avatar's Stack, behind everything else. Only its
/// opacity moves — the glow is painted once. With reduced motion it is a
/// still glow.
class DeviceLimitAura extends StatefulWidget {
  const DeviceLimitAura({super.key, required this.node, required this.size});

  final TopologyNode node;

  /// The avatar's layout box; the aura reaches [spread] of it beyond.
  final double size;

  static const auraKey = ValueKey('device-limit-aura');
  static const period = Duration(milliseconds: 3200);
  static const spread = 0.30;

  /// The glow at its faintest and, still, with reduced motion.
  static const minOpacity = 0.35;
  static const stillOpacity = 0.8;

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

/// One breath over the period: faint, full, faint — a cosine, no corners.
class _Breath extends Animatable<double> {
  const _Breath();

  @override
  double transform(double t) =>
      DeviceLimitAura.minOpacity +
      (1 - DeviceLimitAura.minOpacity) *
          (0.5 - 0.5 * math.cos(2 * math.pi * t));
}

class _DeviceLimitAuraState extends State<DeviceLimitAura>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: DeviceLimitAura.period);
  late final Animation<double> _breath = _controller.drive(const _Breath());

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
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  color.withValues(alpha: 0.55),
                  color.withValues(alpha: 0.30),
                  color.withValues(alpha: 0.0),
                ],
                stops: const [0.0, 0.6, 1.0],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
