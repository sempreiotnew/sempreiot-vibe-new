import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import 'device_command_widgets.dart'
    show CommandRipple, alarmRippleEveryMs, paintAlarmRings;
import 'rule_machine_layout.dart';

// What "Fluxo 3D" draws itself: the plates, the cables, the machine and the
// buttons, once; and over them what moves, every frame, with lines, circles
// and rounded boxes only — never a Path nor a blur (each leaks on the web,
// or is slow on the Central's tablet).

/// The colours of the soft 3D, for the app's two themes.
class MachineColors {
  const MachineColors({
    required this.card,
    required this.hi,
    required this.face,
    required this.edge,
    required this.tube,
    required this.well,
    required this.lamp,
    required this.shade,
  });

  factory MachineColors.of(BuildContext context) =>
      context.isDark ? _dark : _light;

  static const _light = MachineColors(
    card: Color(0xFFE9EDF4),
    hi: Color(0xFFFFFFFF),
    face: Color(0xFFE6EBF2),
    edge: Color(0xFFBCC8D6),
    tube: Color(0xFFCFD8E4),
    well: Color(0xFFD6DEE9),
    lamp: Color(0xFFC3CCDA),
    shade: Color(0x33475569),
  );
  static const _dark = MachineColors(
    card: Color(0xFF1B2538),
    hi: Color(0xFF445678),
    face: Color(0xFF303F5B),
    edge: Color(0xFF0F1728),
    tube: Color(0xFF3A4B69),
    well: Color(0xFF0D1422),
    lamp: Color(0xFF33415B),
    shade: Color(0x66000000),
  );

  final Color card;
  final Color hi;
  final Color face;
  final Color edge;
  final Color tube;
  final Color well;
  final Color lamp;
  final Color shade;
}

/// Seconds into the run of one rule, and which run it is (the devices that
/// trigger it take turns). Below 0 = still. Only the rule that moves hears
/// from it, so only that one is drawn again.
class MachineClock extends ChangeNotifier {
  double _age = -1;
  double _seconds = -1;
  int _turn = 0;

  double get age => _age;
  int get turn => _turn;

  /// Since the run began; more than [age] while that one is held back.
  double get seconds => _seconds;

  void set(double age, {int? turn, double? seconds}) {
    final s = seconds ?? age;
    if (age == _age && s == _seconds && (turn == null || turn == _turn)) {
      return;
    }
    _age = age;
    _seconds = s;
    _turn = turn ?? _turn;
    notifyListeners();
  }
}

/// What still stands: the plates, cables, machine and buttons of one rule.
class MachineStillPainter extends CustomPainter {
  const MachineStillPainter({
    required this.layout,
    required this.colors,
    required this.gates,
    required this.cut,
    required this.dashed,
    required this.dashColor,
  });

  final MachineLayout layout;
  final MachineColors colors;

  /// Conditions shown: 0 and 1 share the one window.
  final int gates;

  /// Outputs whose cable leads to nobody.
  final Set<int> cut;

  /// The rule is not on the Central as drawn: a dashed line round it.
  final bool dashed;
  final Color dashColor;

  @override
  void paint(Canvas canvas, Size size) {
    for (final c in {...layout.causeCables, ...layout.ruleCables}) {
      _cable(canvas, c);
    }
    for (var i = 0; i < layout.outCables.length; i++) {
      cut.contains(i)
          ? _loose(canvas, layout.outCables[i])
          : _cable(canvas, layout.outCables[i]);
    }
    for (final t in layout.causes) {
      _plate(canvas, t.plate);
    }
    for (final o in layout.outs) {
      _plate(canvas, o.tray.plate);
      _base(canvas, o.button);
    }
    _housing(canvas);
  }

  void _cable(Canvas canvas, List<Offset> line) {
    void stroke(Offset by, double w, Color c) {
      final p = Paint()
        ..color = c
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round;
      // One call for the whole cable: far cheaper to draw again than a call
      // per piece.
      canvas.drawPoints(PointMode.polygon, [for (final at in line) at + by], p);
    }

    final up = layout.column;
    stroke(up ? const Offset(2, 0) : const Offset(0, 2.5), 11, colors.edge);
    stroke(Offset.zero, 10, colors.tube);
    stroke(up ? const Offset(-2.5, 0) : const Offset(0, -2.5), 2.5,
        Color.lerp(colors.tube, colors.hi, 0.8)!);
  }

  /// A cable that reaches nobody: dashes.
  void _loose(Canvas canvas, List<Offset> line) {
    final p = Paint()
      ..color = AppColors.warning
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final length = machineLength(line);
    for (var s = 4.0; s < length - 4; s += 10) {
      canvas.drawLine(machineAt(line, s), machineAt(line, s + 4), p);
    }
  }

  void _shadow(Canvas canvas, Rect r) => canvas.drawOval(
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [colors.shade, colors.shade.withValues(alpha: 0)],
            stops: const [0.55, 1],
            transform: _Squash(r),
          ).createShader(Rect.fromCenter(
              center: r.center, width: r.width, height: r.width)),
      );

  void _plate(Canvas canvas, Rect top) {
    const t = MachineTray.thick;
    _shadow(canvas, top.shift(const Offset(0, t + 3)).inflate(7));
    final side = Paint()
      ..shader = LinearGradient(
        colors: [colors.edge, colors.face, colors.hi, colors.face, colors.edge],
        stops: const [0, 0.25, 0.45, 0.7, 1],
      ).createShader(top);
    canvas.drawOval(top.shift(const Offset(0, t)), side);
    canvas.drawRect(
        Rect.fromLTRB(top.left, top.center.dy, top.right, top.center.dy + t),
        side);
    canvas.drawOval(
      top,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.face, colors.hi],
        ).createShader(top),
    );
    canvas.drawOval(
        top.deflate(0.75),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Color.lerp(colors.hi, colors.edge, 0.45)!);
  }

  void _base(Canvas canvas, Rect box) {
    final c = box.center, r = box.width / 2;
    _shadow(
        canvas,
        Rect.fromCenter(
            center: c + Offset(0, r + 4), width: r * 2.1, height: 34));
    canvas.drawCircle(c + const Offset(0, 7), r, Paint()..color = colors.edge);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [colors.hi, colors.face],
          ).createShader(box));
  }

  void _housing(Canvas canvas) {
    final h = layout.housing;
    const radius = Radius.circular(26);
    _shadow(
        canvas,
        Rect.fromCenter(
            center: h.bottomCenter + const Offset(0, 8),
            width: h.width * 1.02,
            height: 34));
    canvas.drawRRect(
        RRect.fromRectAndRadius(h.shift(const Offset(0, 9)), radius),
        Paint()..color = colors.edge);
    canvas.drawRRect(
        RRect.fromRectAndRadius(h, radius),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [colors.hi, colors.face],
          ).createShader(h));
    _window(canvas, layout.well);
    for (var i = 0; i < math.max(1, gates); i++) {
      _window(canvas, layout.gate(i, gates));
    }
    if (dashed) {
      final p = Paint()
        ..color = dashColor
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      final line = _roundBox(h.inflate(7).translate(0, 4), 31);
      final length = machineLength(line);
      for (var s = 0.0; s < length; s += 11) {
        canvas.drawLine(
            machineAt(line, s), machineAt(line, math.min(length, s + 5)), p);
      }
    }
  }

  /// A window sunk in the machine: darker at its top edge.
  void _window(Canvas canvas, Rect r) {
    const radius = Radius.circular(14);
    canvas.drawRRect(RRect.fromRectAndRadius(r, radius),
        Paint()..color = Color.lerp(colors.well, colors.edge, 0.6)!);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTRB(r.left + 1.5, r.top + 3, r.right, r.bottom), radius),
        Paint()..color = colors.well);
  }

  static List<Offset> _roundBox(Rect r, double radius) {
    final out = <Offset>[];
    void corner(Offset c, double from) {
      for (var i = 0; i <= 8; i++) {
        final a = from + i / 8 * math.pi / 2;
        out.add(c + Offset(math.cos(a), math.sin(a)) * radius);
      }
    }

    final i = r.deflate(radius);
    corner(i.topRight, -math.pi / 2);
    corner(i.bottomRight, 0);
    corner(i.bottomLeft, math.pi / 2);
    corner(i.topLeft, math.pi);
    return out..add(out.first);
  }

  @override
  bool shouldRepaint(MachineStillPainter old) =>
      old.layout != layout ||
      old.colors != colors ||
      old.gates != gates ||
      old.dashed != dashed ||
      old.dashColor != dashColor ||
      !setEquals(old.cut, cut);
}

/// Flattens a round gradient into the oval [box].
class _Squash extends GradientTransform {
  const _Squash(this.box);

  final Rect box;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final k = box.height / box.width;
    return Matrix4.identity()
      ..translateByDouble(0, box.center.dy * (1 - k), 0, 1)
      ..scaleByDouble(1, k, 1, 1);
  }
}

/// What a tapped device's run shows of an alarm that is not real: which
/// devices would be in alarm, which sirens would be told to sound, and how.
class MachineSimulation {
  const MachineSimulation({
    required this.alarms,
    required this.sirens,
    required this.mode,
    required this.causeUntil,
    required this.soundUntil,
  });

  /// Who triggers and would be in alarm: (tray, cell).
  final Set<(int, int)> alarms;

  /// Who would sound: (output, cell).
  final Set<(int, int)> sirens;
  final SafrSoundMode mode;

  /// The steps at which the alarm of who triggered and the sound end.
  final double causeUntil;
  final double soundUntil;

  /// Evacuation and alert put a siren in alarm; a beep does not (protocol
  /// §14.13).
  bool get rings =>
      mode == SafrSoundMode.evacuate || mode == SafrSoundMode.alert;

  static const _alarmAt = 0.6;
  static double sirenAt(int cell) => MachineTime.atUnits + cell * 0.25;

  bool alarm((int, int) at, double age) =>
      alarms.contains(at) && age >= _alarmAt && age < causeUntil;

  bool sounds((int, int) at, double age) =>
      mode != SafrSoundMode.silent &&
      sirens.contains(at) &&
      age >= sirenAt(at.$2) &&
      age < soundUntil;

  /// How long a device has been in that alarm.
  static double alarmFor(double seconds) => seconds - _alarmAt;
  static double soundFor(int cell, double seconds) => seconds - sirenAt(cell);

  /// The sounder is on, [s] seconds into its pattern (protocol §14.13:
  /// temporal-3 in a 4 s cycle, continuous, a beep every 2 s — drawn a
  /// little longer than its 0.1 s, to be seen).
  bool beats(double s) => switch (mode) {
        SafrSoundMode.evacuate => s % 4 < 3 && s % 1 < 0.5,
        SafrSoundMode.alert => true,
        SafrSoundMode.chirp => s % 2 < 0.2,
        SafrSoundMode.silent => false,
      };

  @override
  bool operator ==(Object other) =>
      other is MachineSimulation &&
      setEquals(other.alarms, alarms) &&
      setEquals(other.sirens, sirens) &&
      other.mode == mode &&
      other.causeUntil == causeUntil &&
      other.soundUntil == soundUntil;

  @override
  int get hashCode =>
      Object.hash(alarms.length, sirens.length, mode, causeUntil, soundUntil);
}

/// What one rule's run is made of, as the painter needs it.
class MachineRun {
  const MachineRun({
    required this.live,
    required this.color,
    required this.causes,
    required this.smokes,
    required this.liveCauses,
    required this.ended,
    required this.conditionFalse,
    required this.outs,
    required this.timed,
    required this.gates,
    required this.jammed,
    this.hero,
    this.simulation,
  });

  /// A real run; else the demonstration.
  final bool live;
  final Color color;

  /// Every device drawn on the side that triggers: (tray, cell).
  final List<(int, int)> causes;

  /// Of those, the ones that give off smoke in the demonstration.
  final Set<(int, int)> smokes;

  /// A real run: the ones that triggered it.
  final Set<(int, int)> liveCauses;
  final bool ended;
  final bool conditionFalse;

  /// Outputs it goes to.
  final Set<int> outs;

  /// It stops by itself: the ring round the button runs out.
  final bool timed;
  final int gates;

  /// The rule names what is gone: its gears are stuck.
  final bool jammed;

  /// The device that was tapped, when it is one that triggers.
  final Set<(int, int)>? hero;

  /// Set while a tapped device runs.
  final MachineSimulation? simulation;

  /// Who triggers it in run [turn].
  Set<(int, int)> picked(int turn) => live
      ? liveCauses
      : hero ?? (causes.isEmpty ? const {} : {causes[turn % causes.length]});

  @override
  bool operator ==(Object other) =>
      other is MachineRun &&
      other.live == live &&
      other.color == color &&
      listEquals(other.causes, causes) &&
      setEquals(other.smokes, smokes) &&
      setEquals(other.liveCauses, liveCauses) &&
      other.ended == ended &&
      other.conditionFalse == conditionFalse &&
      setEquals(other.outs, outs) &&
      other.timed == timed &&
      other.gates == gates &&
      other.jammed == jammed &&
      setEquals(other.hero, hero) &&
      other.simulation == simulation;

  @override
  int get hashCode => Object.hash(live, color, causes.length, ended,
      conditionFalse, outs.length, timed, gates, jammed, simulation);
}

/// What moves, under the devices: lit cables, the gears, the lamps of the
/// conditions, the ring of the button, the plates' rims.
class MachineMotionPainter extends CustomPainter {
  MachineMotionPainter({
    required this.clock,
    required this.layout,
    required this.colors,
    required this.run,
  }) : super(repaint: clock);

  final MachineClock clock;
  final MachineLayout layout;
  final MachineColors colors;
  final MachineRun run;

  static const gearFace = Color(0xFF7BA7CE);
  static const _gearSide = Color(0xFF4F7FA8);
  static const _gearDark = Color(0xFF5D8DB6);

  double _lit(double from) => MachineTime.lit(clock.age, from, live: run.live);

  @override
  void paint(Canvas canvas, Size size) {
    final age = clock.age;
    final moving = age >= 0;
    final go = run.color;

    if (moving && !run.ended) {
      final picks = run.picked(clock.turn);
      for (final (tray, cell) in picks) {
        if (run.simulation?.alarm((tray, cell), age) ?? false) {
          _alarm(canvas, layout.causes[tray].cells[cell],
              MachineSimulation.alarmFor(clock.seconds));
        }
        _halo(canvas, layout.causes[tray].cells[cell], go, _lit(0));
        if (!run.live && run.smokes.contains((tray, cell))) {
          _smoke(canvas, layout.causes[tray].cells[cell], age);
        }
      }
      for (final tray in {for (final (t, _) in picks) t}) {
        _power(canvas, layout.causeCables[tray], MachineTime.toRule,
            MachineTime.atRule);
      }
    }

    _gears(canvas, age);
    final rule = _lit(MachineTime.atRule);
    if (rule > 0) {
      _frame(canvas, layout.housing, 26, go, rule);
    }
    _lamps(canvas, age);

    for (var i = 0; i < layout.outs.length; i++) {
      final out = layout.outs[i];
      if (!moving || !run.outs.contains(i)) continue;
      _power(canvas, layout.ruleCables[i], MachineTime.gearsStop,
          MachineTime.atButton);
      _ring(canvas, out.button, age, go);
      _power(canvas, layout.outCables[i], MachineTime.toUnits,
          MachineTime.atUnits);
      final on = _lit(MachineTime.atUnits);
      if (on > 0) {
        canvas.drawOval(
            out.tray.plate.deflate(1.25),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5
              ..color = go.withValues(alpha: on));
        final simulation = run.simulation;
        if (simulation != null) {
          for (var c = 0; c < out.tray.cells.length; c++) {
            if (simulation.rings && simulation.sounds((i, c), age)) {
              _alarm(canvas, out.tray.cells[c],
                  MachineSimulation.soundFor(c, clock.seconds));
            }
          }
        } else if (!run.live) {
          for (var c = 0; c < out.tray.cells.length; c++) {
            _waves(canvas, out.tray.cells[c],
                age - MachineTime.atUnits - c * 0.25, go, on);
          }
        }
      }
    }
  }

  /// The red rings of a device in alarm, as on the Rede map.
  void _alarm(Canvas canvas, Rect cell, double seconds) => paintAlarmRings(
        canvas,
        cell.center,
        inner: cell.width * 0.5,
        outer: cell.width * 0.8,
        t: (seconds * 1000 % alarmRippleEveryMs) / CommandRipple.spreadMs,
      );

  /// The cable lights up behind a light that runs along it.
  void _power(Canvas canvas, List<Offset> line, double from, double to) {
    final at = MachineTime.part(clock.age, from, to);
    if (at <= 0) return;
    final on = run.live
        ? 1.0
        : 1 - MachineTime.part(clock.age, MachineTime.fade, MachineTime.end);
    if (on <= 0) return;
    final length = machineLength(line);
    var left = Curves.easeInOut.transform(at) * length;
    // An opaque mix, not a see-through colour: the joints do not show.
    final p = Paint()
      ..color = Color.lerp(colors.tube, run.color, 0.65 * on)!
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    final head = machineAt(line, left);
    for (var i = 1; i < line.length && left > 0; i++) {
      final d = (line[i] - line[i - 1]).distance;
      if (d == 0) continue;
      canvas.drawLine(line[i - 1],
          Offset.lerp(line[i - 1], line[i], math.min(1, left / d))!, p);
      left -= d;
    }
    if (at < 1) {
      canvas.drawCircle(
          head, 11, Paint()..color = run.color.withValues(alpha: 0.25));
      canvas.drawCircle(head, 6.5, Paint()..color = run.color);
      canvas.drawCircle(head, 2.5, Paint()..color = Colors.white);
    }
  }

  void _halo(Canvas canvas, Rect cell, Color go, double on) {
    if (on <= 0) return;
    final oval = Rect.fromCenter(
        center: cell.bottomCenter + const Offset(0, -2),
        width: cell.width * 0.92,
        height: 18);
    canvas.drawOval(oval, Paint()..color = go.withValues(alpha: 0.18 * on));
    canvas.drawOval(
        oval,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = go.withValues(alpha: on));
  }

  void _smoke(Canvas canvas, Rect cell, double age) {
    for (var i = 0; i < 4; i++) {
      final at = (age - 0.15 - i * 0.28) / 1.5;
      if (at <= 0 || at >= 1) continue;
      final c = cell.topCenter +
          Offset(math.sin(at * 5 + i * 2) * 6 + (i - 1.5) * 5,
              cell.height * 0.2 - at * 44);
      final r = 5.0 + at * 11;
      final a = math.sin(math.pi * at);
      for (var k = 3; k >= 1; k--) {
        canvas.drawCircle(
            c,
            r * k / 3,
            Paint()
              ..color = const Color(0xFF8793A5).withValues(alpha: 0.17 * a));
      }
    }
  }

  // ── The machine ──

  void _gears(Canvas canvas, double age) {
    final well = layout.well;
    final a = well.topLeft + const Offset(57, 92);
    final b = well.topLeft + const Offset(111, 54);
    // One whole turn, so it ends as it began; the small one meshes: 12
    // teeth to 8, a tooth in each gap.
    final turn = run.ended || run.jammed
        ? 0.0
        : Curves.easeInOutCubic.transform(MachineTime.part(
                math.max(0, age), MachineTime.atRule, MachineTime.gearsStop)) *
            2 *
            math.pi;
    final toB = math.atan2(b.dy - a.dy, b.dx - a.dx);
    _gear(canvas, b, 8, 21, 33, toB + math.pi * 1.125 - 1.5 * (turn - toB));
    _gear(canvas, a, 12, 34, 46, turn);
    if (run.jammed) {
      final at = Offset.lerp(a, b, 0.6)!;
      const d = Offset(11, -15);
      canvas.drawLine(
          at - d,
          at + d,
          Paint()
            ..color = const Color(0xFFA04A12)
            ..strokeWidth = 15
            ..strokeCap = StrokeCap.round);
      canvas.drawLine(
          at - d,
          at + d,
          Paint()
            ..color = const Color(0xFFF08030)
            ..strokeWidth = 11
            ..strokeCap = StrokeCap.round);
    }
  }

  void _gear(Canvas canvas, Offset at, int teeth, double root, double tip,
      double angle) {
    void body(Offset c, Color color) {
      final p = Paint()..color = color;
      canvas.drawCircle(c, root, p);
      final wide = <Offset>[], narrow = <Offset>[];
      for (var i = 0; i < teeth; i++) {
        final t = angle + i * 2 * math.pi / teeth;
        final d = Offset(math.cos(t), math.sin(t));
        wide.addAll([c + d * (root - 4), c + d * (tip - 5)]);
        narrow.addAll([c + d * (tip - 6), c + d * tip]);
      }
      canvas.drawPoints(PointMode.lines, wide, p..strokeWidth = 13);
      canvas.drawPoints(PointMode.lines, narrow, p..strokeWidth = 9.5);
    }

    body(at + const Offset(0, 6), _gearSide);
    body(at, gearFace);
    final spoke = Paint()
      ..color = _gearDark
      ..strokeWidth = root * 0.15
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 4; i++) {
      final t = angle + i * math.pi / 2;
      final d = Offset(math.cos(t), math.sin(t));
      canvas.drawLine(at + d * root * 0.4, at + d * root * 0.78, spoke);
    }
    final hub = root * 0.36;
    canvas.drawCircle(at + const Offset(0, 2), hub, Paint()..color = _gearDark);
    canvas.drawCircle(at, hub, Paint()..color = const Color(0xFFC9DAE9));
    canvas.drawCircle(at + Offset(-hub * 0.25, -hub * 0.3), hub * 0.6,
        Paint()..color = const Color(0xFFEAF2F9));
    canvas.drawCircle(at, hub * 0.4, Paint()..color = _gearSide);
  }

  /// Where the lamp of window [i] is.
  static Offset lampAt(MachineLayout l, int i, int gates) {
    final g = l.gate(i, gates);
    return gates < 2
        ? Offset(g.center.dx, g.bottom - 28)
        : Offset(g.right - 17, g.bottom - 17);
  }

  static double lampSize(int gates) => gates < 2 ? 14 : 10;

  void _lamps(Canvas canvas, double age) {
    final n = math.max(1, run.gates);
    for (var i = 0; i < n; i++) {
      final c = lampAt(layout, i, run.gates);
      final r = lampSize(run.gates);
      canvas.drawCircle(c, r, Paint()..color = colors.lamp);
      final on = run.ended ? 0.0 : _lit(MachineTime.atRule + 0.7 + i * 0.5);
      if (on <= 0) continue;
      canvas.drawCircle(c, r, Paint()..color = run.color.withValues(alpha: on));
      final mark = Paint()
        ..color = Colors.white.withValues(alpha: on)
        ..strokeWidth = r * 0.22
        ..strokeCap = StrokeCap.round;
      if (run.conditionFalse) {
        final d = r * 0.36;
        canvas.drawLine(c + Offset(-d, -d), c + Offset(d, d), mark);
        canvas.drawLine(c + Offset(d, -d), c + Offset(-d, d), mark);
      } else {
        final elbow = c + Offset(-r * 0.1, r * 0.32);
        canvas.drawLine(c + Offset(-r * 0.42, r * 0.02), elbow, mark);
        canvas.drawLine(elbow, c + Offset(r * 0.42, -r * 0.3), mark);
      }
    }
  }

  void _frame(Canvas canvas, Rect box, double radius, Color color, double on) =>
      canvas.drawRRect(
        RRect.fromRectAndRadius(box.deflate(1.25), Radius.circular(radius - 1)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = color.withValues(alpha: on),
      );

  void _ring(Canvas canvas, Rect button, double age, Color go) {
    final on = _lit(MachineTime.atButton);
    if (on <= 0) return;
    // The time that runs out is drawn only in the demonstration: of a real
    // run the tablet is not told how much is left.
    final left = run.timed && !run.live
        ? 1 - MachineTime.part(age, MachineTime.atButton, MachineTime.fade)
        : 1.0;
    canvas.drawArc(
        button.deflate(5),
        -math.pi / 2,
        2 * math.pi * left,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round
          ..color = go.withValues(alpha: on));
  }

  /// Sound waves on both sides of a siren, in the demonstration's colour.
  /// Of a real one its own picture shows them, from its own word.
  void _waves(Canvas canvas, Rect cell, double age, Color go, double on) {
    if (age <= 0) return;
    for (var k = 0; k < 2; k++) {
      final at = (age / 1.1 + k * 0.5) % 1;
      final r = cell.width * (0.34 + 0.22 * at);
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..color = go.withValues(alpha: on * math.sin(math.pi * at) * 0.8);
      final box = Rect.fromCircle(center: cell.center, radius: r);
      canvas.drawArc(box, -0.6, 1.2, false, p);
      canvas.drawArc(box, math.pi - 0.6, 1.2, false, p);
    }
  }

  @override
  bool shouldRepaint(MachineMotionPainter old) =>
      old.layout != layout || old.colors != colors || old.run != run;
}

/// The length of a line of points.
double machineLength(List<Offset> line) {
  var sum = 0.0;
  for (var i = 1; i < line.length; i++) {
    sum += (line[i] - line[i - 1]).distance;
  }
  return sum;
}

/// The place [s] along a line of points.
Offset machineAt(List<Offset> line, double s) {
  var left = s;
  for (var i = 1; i < line.length; i++) {
    final d = (line[i] - line[i - 1]).distance;
    if (left <= d && d > 0) {
      return Offset.lerp(line[i - 1], line[i], math.max(0, left / d))!;
    }
    left -= d;
  }
  return line.last;
}

/// The round top of a button, drawn once; pressing moves it.
class MachineCapPainter extends CustomPainter {
  const MachineCapPainter({required this.off});

  /// Its action is gone: grey.
  final bool off;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.drawCircle(
      box.center,
      size.width / 2,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.55),
          radius: 0.95,
          colors: off
              ? const [Color(0xFFD5DAE1), Color(0xFFA9B2BF), Color(0xFF8B95A5)]
              : const [Color(0xFFFFDB97), Color(0xFFF5A524), Color(0xFFD98208)],
          stops: const [0, 0.55, 1],
        ).createShader(box),
    );
  }

  @override
  bool shouldRepaint(MachineCapPainter old) => old.off != off;
}
