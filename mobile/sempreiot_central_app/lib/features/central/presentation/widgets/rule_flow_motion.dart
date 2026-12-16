import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import 'device_command_widgets.dart' show alarmRingColor;

// What moves on "Fluxo de Regras", drawn over the canvas by one painter.
//
// Two things that never mix:
//  · the demonstration — packets that go round and round along the rules the
//    Central holds, in a colour no LED and no alarm uses. A drawing: nothing
//    is sent;
//  · "ao vivo" — a rule the Central said it ran. Its steps are played once
//    and stay lit for as long as it holds.

/// The demonstration's colour: not one of the LED language, nor an alarm's.
Color ruleDemoColor(BuildContext context) =>
    context.isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4F46E5);

/// Where a box of devices is, and the devices drawn in it.
class FlowBox {
  const FlowBox({required this.box, required this.devices, this.action});

  final Rect box;
  final Map<String, Rect> devices;

  /// An output's action box; null on the side that triggers.
  final Rect? action;

  @override
  bool operator ==(Object other) =>
      other is FlowBox &&
      other.box == box &&
      other.action == action &&
      mapEquals(other.devices, devices);

  @override
  int get hashCode => Object.hash(box, action, devices.length);
}

/// Where everything of one rule is on the canvas, measured after layout.
class FlowLane {
  const FlowLane({
    required this.ruleId,
    required this.bounds,
    required this.rule,
    required this.causes,
    required this.outputs,
    required this.vertical,
    required this.gap,
  });

  final int ruleId;
  final Rect bounds;
  final Rect rule;
  final List<FlowBox> causes;
  final List<FlowBox> outputs;

  /// Drawn as a tree (top to bottom).
  final bool vertical;

  /// The room the lines between two columns have: they turn half way.
  final double gap;

  /// From a device that triggers to the rule's box.
  List<Offset> causeLeg(FlowBox b, Rect device) {
    final turn = gap / 2;
    final c = device.center;
    if (vertical) {
      final x = b.box.left + 5;
      final y = b.box.bottom + turn;
      return [
        Offset(device.left, c.dy),
        Offset(x, c.dy),
        Offset(x, b.box.bottom),
        Offset(b.box.center.dx, b.box.bottom),
        Offset(b.box.center.dx, y),
        Offset(rule.center.dx, y),
        rule.topCenter,
      ];
    }
    final x = b.box.right - 5;
    final out = b.box.right + turn;
    // Under the device's name, not across it.
    final y = device.bottom + 6;
    return [
      Offset(c.dx, device.bottom),
      Offset(c.dx, y),
      Offset(x, y),
      Offset(x, b.box.center.dy),
      Offset(out, b.box.center.dy),
      Offset(out, rule.center.dy),
      rule.centerLeft,
    ];
  }

  /// From the rule's box to an output's action.
  List<Offset> actionLeg(FlowBox b) {
    final a = b.action!;
    if (vertical) {
      final y = rule.bottom + gap / 2;
      return [
        rule.bottomCenter,
        Offset(rule.center.dx, y),
        Offset(a.center.dx, y),
        a.topCenter,
      ];
    }
    final x = rule.right + gap / 2;
    return [
      rule.centerRight,
      Offset(x, rule.center.dy),
      Offset(x, a.center.dy),
      a.centerLeft,
    ];
  }

  /// From an output's action to a device it reaches.
  List<Offset> outputLeg(FlowBox b, Rect device) {
    final a = b.action!;
    final x = b.box.left + 5;
    return [
      if (vertical) ...[
        a.bottomCenter,
        b.box.topCenter,
        Offset(x, b.box.top),
      ] else ...[
        a.centerRight,
        Offset(x, b.box.center.dy),
      ],
      Offset(x, device.center.dy),
      Offset(device.left, device.center.dy),
    ];
  }

  @override
  bool operator ==(Object other) =>
      other is FlowLane &&
      other.ruleId == ruleId &&
      other.bounds == bounds &&
      other.rule == rule &&
      other.vertical == vertical &&
      listEquals(other.causes, causes) &&
      listEquals(other.outputs, outputs);

  @override
  int get hashCode => Object.hash(ruleId, bounds, rule, vertical);
}

/// A running rule, as the painter needs it.
class FlowLive {
  const FlowLive({
    required this.color,
    required this.startedAt,
    required this.fired,
    required this.ended,
    required this.causes,
    required this.units,
    required this.alarmed,
  });

  final Color color;

  /// The clock when its steps began to play; far in the past = played.
  final double startedAt;
  final bool fired;
  final bool ended;
  final Set<String> causes;
  final Set<String> units;

  /// Devices in alarm or ringing now, by their own word.
  final Set<String> alarmed;
}

class RuleFlowMotionPainter extends CustomPainter {
  RuleFlowMotionPainter({
    required this.clock,
    required this.lanes,
    required this.transform,
    required this.viewport,
    required this.demo,
    required this.demoColor,
    required this.live,
  }) : super(repaint: Listenable.merge([clock, lanes, transform]));

  /// Seconds, while something moves.
  final ValueListenable<double> clock;
  final ValueListenable<List<FlowLane>> lanes;
  final TransformationController transform;
  final Size viewport;

  /// Rules the demonstration runs; empty = it is not playing.
  final Set<int> demo;
  final Color demoColor;
  final Map<int, FlowLive> live;

  /// A packet leaves every [_every] seconds, so one is always on its way.
  static const _every = 2.6;

  // The steps, in seconds from the departure.
  static const _toRule = 1.5;
  static const _leaveRule = 1.9;
  static const _toAction = 2.7;
  static const _leaveAction = 2.95;
  static const _toUnit = 4.1;
  static const _end = 5.0;

  /// The steps of a real run are all played by then.
  static const played = _end;

  @override
  void paint(Canvas canvas, Size size) {
    final m = transform.value;
    final zoom = m.getMaxScaleOnAxis();
    // Zoomed out, a packet keeps a size that can be seen.
    final px = (1 / zoom).clamp(1.0, 2.2).toDouble();
    final t = clock.value;
    final seen = Rect.fromPoints(
      transform.toScene(Offset.zero),
      transform.toScene(viewport.bottomRight(Offset.zero)),
    );
    for (var i = 0; i < lanes.value.length; i++) {
      final lane = lanes.value[i];
      if (!lane.bounds.overlaps(seen)) continue;
      final run = live[lane.ruleId];
      if (run != null) {
        _live(canvas, lane, run, t, px);
      } else if (demo.contains(lane.ruleId)) {
        // The rules do not beat together.
        _demo(canvas, lane, t + i * 0.9, px);
      }
    }
  }

  void _demo(Canvas canvas, FlowLane lane, double t, double px) {
    final from = [
      for (final b in lane.causes)
        for (final d in b.devices.values) (b, d),
    ];
    if (from.isEmpty) return;
    for (var k = (t / _every).floor(); k >= 0; k--) {
      final age = t - k * _every;
      if (age >= _end) break;
      // The devices that can trigger it take turns.
      final (box, device) = from[k % from.length];
      _ring(canvas, device, age / 0.8, demoColor, px);
      _packet(canvas, lane.causeLeg(box, device), age / _toRule, demoColor, px);
      _glow(canvas, lane.rule, (age - _toRule) / 0.9, demoColor, px);
      for (final out in lane.outputs) {
        if (out.devices.isEmpty) continue;
        _packet(canvas, lane.actionLeg(out),
            (age - _leaveRule) / (_toAction - _leaveRule), demoColor, px);
        _glow(canvas, out.action!, (age - _toAction) / 0.7, demoColor, px);
        for (final d in out.devices.values) {
          _packet(canvas, lane.outputLeg(out, d),
              (age - _leaveAction) / (_toUnit - _leaveAction), demoColor, px);
          _ring(canvas, d, (age - _toUnit) / 0.8, demoColor, px);
        }
      }
    }
  }

  void _live(Canvas canvas, FlowLane lane, FlowLive run, double t, double px) {
    final age = t - run.startedAt;
    if (!run.ended) {
      for (final b in lane.causes) {
        for (final d in b.devices.entries) {
          if (!run.causes.contains(d.key)) continue;
          _trail(
              canvas, lane.causeLeg(b, d.value), age / _toRule, run.color, px);
        }
      }
    }
    if (age >= _toRule) _outline(canvas, lane.rule, run, px);
    if (run.fired) {
      for (final out in lane.outputs) {
        final sent = [
          for (final d in out.devices.entries)
            if (run.units.contains(d.key)) d.value,
        ];
        if (sent.isEmpty) continue;
        _trail(canvas, lane.actionLeg(out),
            (age - _leaveRule) / (_toAction - _leaveRule), run.color, px);
        if (age >= _toAction) _outline(canvas, out.action!, run, px);
        for (final d in sent) {
          _trail(canvas, lane.outputLeg(out, d),
              (age - _leaveAction) / (_toUnit - _leaveAction), run.color, px);
        }
      }
    }
    for (final b in [...lane.causes, ...lane.outputs]) {
      for (final d in b.devices.entries) {
        if (!run.alarmed.contains(d.key)) continue;
        _ring(canvas, d.value, 0.15, alarmRingColor, px);
        _ring(canvas, d.value, (t / 1.4) % 1, alarmRingColor, px);
      }
    }
  }

  /// A dot with its tail, [at] 0..1 of the way along [line].
  void _packet(
      Canvas canvas, List<Offset> line, double at, Color color, double px) {
    if (at <= 0 || at >= 1) return;
    final length = _length(line);
    final head = Curves.easeInOut.transform(at) * length;
    for (var i = 6; i >= 1; i--) {
      final s = head - i * 6 * px;
      if (s < 0) continue;
      canvas.drawCircle(_at(line, s), (4.6 - i * 0.5) * px,
          Paint()..color = color.withValues(alpha: 0.5 - i * 0.07));
    }
    final p = _at(line, head);
    canvas.drawCircle(
        p, 9 * px, Paint()..color = color.withValues(alpha: 0.25));
    canvas.drawCircle(p, 5 * px, Paint()..color = color);
    canvas.drawCircle(p, 2 * px, Paint()..color = Colors.white);
  }

  /// The real packet: what it has gone over stays lit.
  void _trail(
      Canvas canvas, List<Offset> line, double at, Color color, double px) {
    if (at <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3 * px
      ..strokeCap = StrokeCap.round;
    var left = at >= 1
        ? double.infinity
        : Curves.easeInOut.transform(at) * _length(line);
    for (var i = 1; i < line.length && left > 0; i++) {
      final d = (line[i] - line[i - 1]).distance;
      if (d == 0) continue;
      canvas.drawLine(line[i - 1],
          Offset.lerp(line[i - 1], line[i], math.min(1, left / d))!, paint);
      left -= d;
    }
    _packet(canvas, line, at, color, px);
  }

  /// One ring that leaves [device], [at] 0..1.
  void _ring(Canvas canvas, Rect device, double at, Color color, double px) {
    if (at < 0 || at >= 1) return;
    final r = device.shortestSide / 2;
    canvas.drawCircle(
      device.center,
      r * (0.85 + 0.5 * Curves.easeOut.transform(at)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2 * px
        ..color = color.withValues(alpha: 1 - at),
    );
  }

  /// A box lights up and fades, [at] 0..1.
  void _glow(Canvas canvas, Rect box, double at, Color color, double px) {
    if (at < 0 || at >= 1) return;
    final a = math.sin(math.pi * math.sqrt(at));
    final shape = RRect.fromRectAndRadius(box, const Radius.circular(12));
    canvas.drawRRect(shape, Paint()..color = color.withValues(alpha: 0.16 * a));
    canvas.drawRRect(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * px
        ..color = color.withValues(alpha: a),
    );
  }

  void _outline(Canvas canvas, Rect box, FlowLive run, double px) =>
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(12)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * px
          ..color = run.color,
      );

  static double _length(List<Offset> line) {
    var sum = 0.0;
    for (var i = 1; i < line.length; i++) {
      sum += (line[i] - line[i - 1]).distance;
    }
    return sum;
  }

  static Offset _at(List<Offset> line, double s) {
    var left = s;
    for (var i = 1; i < line.length; i++) {
      final d = (line[i] - line[i - 1]).distance;
      if (left <= d && d > 0) {
        return Offset.lerp(line[i - 1], line[i], left / d)!;
      }
      left -= d;
    }
    return line.last;
  }

  @override
  bool shouldRepaint(RuleFlowMotionPainter old) =>
      old.viewport != viewport ||
      old.demoColor != demoColor ||
      !setEquals(old.demo, demo) ||
      old.live != live;
}

/// The line over the canvas that says what the movement is: a
/// demonstration, or the real system.
class RuleFlowStatus extends StatelessWidget {
  const RuleFlowStatus({
    super.key,
    required this.live,
    required this.color,
    required this.text,
    required this.button,
    required this.buttonIcon,
    required this.onButton,
  });

  final bool live;
  final Color color;
  final String text;
  final String button;
  final IconData buttonIcon;

  /// Null = there is nothing to pause or to see again.
  final VoidCallback? onButton;

  static const keyTag = ValueKey('rule-flow-status-tag');
  static const keyText = ValueKey('rule-flow-status-text');
  static const keyButton = ValueKey('rule-flow-status-button');

  @override
  Widget build(BuildContext context) {
    final tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: live ? color : color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        live ? 'AO VIVO' : 'DEMONSTRAÇÃO',
        key: keyTag,
        style: TextStyle(
          color: live ? Colors.white : color,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    );
    final words = Text(
      text,
      key: keyText,
      style: TextStyle(
        color: live ? context.textPrimary : context.textSecondary,
        fontSize: 13,
        fontWeight: live ? FontWeight.w600 : FontWeight.w400,
      ),
    );
    final action = onButton == null
        ? const SizedBox(height: 40)
        : TextButton.icon(
            key: keyButton,
            onPressed: onButton,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.secondary,
              minimumSize: const Size(0, 40),
            ),
            icon: Icon(buttonIcon, size: 18),
            label: Text(button),
          );
    return Container(
      color: live ? color.withValues(alpha: 0.12) : null,
      padding: const EdgeInsets.fromLTRB(14, 2, 8, 2),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 560
            ? Row(
                children: [
                  tag,
                  const SizedBox(width: 10),
                  Expanded(child: words),
                  action,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [tag, const Spacer(), action]),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: words,
                  ),
                ],
              ),
      ),
    );
  }
}
