import 'dart:math' as math;
import 'dart:ui';

// Where everything of "Fluxo 3D" stands, worked out from how many devices
// and outputs a rule has — nothing is measured after a layout. Also when
// each step of the movement happens. No widgets, no painting.

/// The steps of one run of a rule, in seconds from its start.
abstract final class MachineTime {
  static const toRule = 1.6;
  static const atRule = 2.3;
  static const gearsStop = 4.6;
  static const atButton = 5.3;
  static const toUnits = 6.1;
  static const atUnits = 6.8;

  /// A real run: every step was played.
  static const played = 7.4;

  /// The demonstration lets go…
  static const fade = 10.2;

  /// …and is over.
  static const end = 10.9;

  /// A tapped device's run holds at [played] for longer, so what the sirens
  /// do can be seen (evacuation repeats every 4 s): [end] comes at this
  /// second, and the steps between are spread over it.
  static const heroEnd = 14.9;

  /// The step of a tapped device's run, [seconds] from its start.
  static double heroAge(double seconds) {
    const letsGo = heroEnd - (end - fade);
    if (seconds <= played) return seconds;
    if (seconds >= letsGo) return fade + seconds - letsGo;
    return played + (seconds - played) / (letsGo - played) * (fade - played);
  }

  /// "Enquanto durar": the cause is over, then the sound.
  static const causeOver = 9.0;
  static const soundOver = 9.4;

  /// A rule stands still between one demonstration of it and the next.
  static const rest = 1.2;

  /// The rules in sight begin one after the other, this far apart.
  static const apart = 0.4;

  /// 0..1: how far [age] is in a step.
  static double part(double age, double from, double to) =>
      ((age - from) / (to - from)).clamp(0.0, 1.0);

  /// 0..1: how lit a thing is that lights at [from]; [live] never lets go.
  static double lit(double age, double from, {required bool live}) {
    if (age < from) return 0;
    final up = part(age, from, from + 0.35);
    return live ? up : up * (1 - part(age, fade, end));
  }
}

/// A tray of devices: the room of its devices ([stage]), the plate they
/// stand on ([plate]: its upper face), a cell per device drawn and the
/// words under it.
class MachineTray {
  MachineTray._(this.stage, this.width, this.cells, this.more, this.caption);

  /// [devices] drawn, and one more place when [more] are not.
  factory MachineTray(
    Offset at, {
    required int devices,
    required bool more,
    required double height,
    double biggest = 104,
  }) {
    final stage = Rect.fromLTWH(at.dx, at.dy, trayW, height);
    final width = devices == 1 && !more ? smallW : trayW;
    return MachineTray._placed(stage, width, devices, more, biggest);
  }

  factory MachineTray._placed(
      Rect stage, double width, int devices, bool more, double biggest) {
    final size = more
        ? 58.0
        : devices == 1
            ? math.min(biggest, stage.height - 18)
            : 72.0;
    const gap = 2.0;
    final all = devices * size +
        (more ? moreSize + gap : 0) +
        math.max(0, devices - 1) * gap;
    final floor = stage.bottom - 25;
    var x = stage.center.dx - all / 2;
    final cells = <Rect>[];
    for (var i = 0; i < devices; i++) {
      cells.add(Rect.fromLTWH(x, floor - size, size, size));
      x += size + gap;
    }
    return MachineTray._(
      stage,
      width,
      cells,
      more
          ? Rect.fromLTWH(x, floor - moreSize - 2, moreSize, moreSize)
          : Rect.zero,
      Rect.fromLTWH(stage.left, stage.bottom + 4, stage.width, captionH),
    );
  }

  /// The same tray with its plate and devices at the left of its room: a
  /// small one stands over the cable of an upright phone.
  factory MachineTray.left(
    Offset at, {
    required int devices,
    required bool more,
    required double height,
    double biggest = 104,
  }) {
    final small = devices == 1 && !more;
    final w = small ? smallW : trayW;
    final t = MachineTray._placed(
        Rect.fromLTWH(at.dx, at.dy, w, height), w, devices, more, biggest);
    return MachineTray._(
      t.stage,
      w,
      t.cells,
      t.more,
      Rect.fromLTWH(
          at.dx, at.dy + height + 4, MachineLayout.columnInner, captionH),
    );
  }

  static const trayW = 262.0;
  static const smallW = 138.0;
  static const moreSize = 46.0;
  static const captionH = 60.0;
  static const plateH = 26.0;
  static const thick = 15.0;

  final Rect stage;
  final double width;
  final List<Rect> cells;

  /// The "+N" button; empty = everybody is drawn.
  final Rect more;
  final Rect caption;

  Rect get plate => Rect.fromLTWH(
      stage.center.dx - width / 2, stage.bottom - 44, width, plateH);
}

/// One output of a rule: the button that is pressed and its devices.
class MachineOut {
  const MachineOut(this.button, this.caption, this.tray);

  /// The button's base: a square.
  final Rect button;
  final Rect caption;
  final MachineTray tray;
}

/// How many devices a side's tray draws, and whether more are behind "+N".
typedef TraySlots = ({int devices, bool more});

/// One rule as a machine. [column]: from top to bottom, for an upright
/// phone; else from left to right.
class MachineLayout {
  const MachineLayout._({
    required this.size,
    required this.column,
    required this.head,
    required this.causes,
    required this.housing,
    required this.caption,
    required this.outs,
    required this.causeCables,
    required this.ruleCables,
    required this.outCables,
  });

  final Size size;
  final bool column;
  final Rect head;
  final List<MachineTray> causes;
  final Rect housing;
  final Rect caption;
  final List<MachineOut> outs;

  /// From each tray to the machine, from the machine to each button, from
  /// each button to its tray. A column has one cable for all.
  final List<List<Offset>> causeCables;
  final List<List<Offset>> ruleCables;
  final List<List<Offset>> outCables;

  static const housingSize = Size(310, 176);
  static const buttonSize = 112.0;
  static const _pad = 20.0;
  static const _headH = 56.0;
  static const _gap = 64.0;
  static const _buttonCol = 140.0;
  static const _outCable = 44.0;
  static const _ruleCaptionH = 70.0;

  static const flowWidth = _pad * 2 +
      MachineTray.trayW * 2 +
      _gap * 2 +
      310 +
      _buttonCol +
      _outCable;

  static const columnInner = 310.0;
  static const columnWidth = columnInner + 32;

  /// The gears' window and the conditions' inside the machine.
  Rect get well => Rect.fromLTWH(housing.left + 13, housing.top + 12, 154, 150);
  Rect get gates =>
      Rect.fromLTRB(well.right + 10, well.top, housing.right - 13, well.bottom);

  /// The window of condition [i] of [n].
  Rect gate(int i, int n) {
    final g = gates;
    if (n < 2) return g;
    final h = (g.height - 8) / 2;
    return Rect.fromLTWH(g.left, g.top + i * (h + 8), g.width, h);
  }

  factory MachineLayout(
    List<TraySlots> causes,
    List<TraySlots> outs, {
    required bool column,
  }) =>
      column ? _column(causes, outs) : _flow(causes, outs);

  static MachineLayout _flow(List<TraySlots> causes, List<TraySlots> outs) {
    // Everything hangs on one axis: the middle of the machine.
    final many = causes.length > 1;
    final trayH = many ? 104.0 : 130.0;
    const below = MachineTray.captionH + 4;
    final pitch = trayH + below + 8;
    const outH = 132.0;
    const outPitch = outH + below + 10;
    final nc = causes.length, no = outs.length;
    final causeHalf = (nc - 1) / 2 * pitch + trayH / 2;
    final outHalf = (no - 1) / 2 * outPitch + outH / 2;
    final ruleHalf = housingSize.height / 2;
    final above = [causeHalf, outHalf, ruleHalf].reduce(math.max);
    final under = [
      causeHalf + below,
      outHalf + below,
      ruleHalf + 12 + _ruleCaptionH,
    ].reduce(math.max);
    final axis = _headH + 12 + above;

    const causeX = _pad;
    const ruleX = causeX + MachineTray.trayW + _gap;
    final buttonX = ruleX + housingSize.width + _gap;
    final outX = buttonX + _buttonCol + _outCable;

    final left = [
      for (var i = 0; i < nc; i++)
        MachineTray(
          Offset(causeX, axis + (i - (nc - 1) / 2) * pitch - trayH / 2),
          devices: causes[i].devices,
          more: causes[i].more,
          height: trayH,
        ),
    ];
    final housing = Rect.fromLTWH(ruleX, axis - housingSize.height / 2,
        housingSize.width, housingSize.height);
    final right = [
      for (var i = 0; i < no; i++)
        () {
          final y = axis + (i - (no - 1) / 2) * outPitch;
          return MachineOut(
            Rect.fromCenter(
                center: Offset(buttonX + _buttonCol / 2, y),
                width: buttonSize,
                height: buttonSize),
            Rect.fromLTWH(buttonX - 14, y + outH / 2 + 4, _buttonCol + 28,
                MachineTray.captionH),
            MachineTray(
              Offset(outX, y - outH / 2),
              devices: outs[i].devices,
              more: outs[i].more,
              height: outH,
              biggest: 92,
            ),
          );
        }(),
    ];
    return MachineLayout._(
      size: Size(flowWidth, axis + under + 10),
      column: false,
      head: const Rect.fromLTWH(_pad, 6, flowWidth - _pad * 2, _headH - 6),
      causes: left,
      housing: housing,
      caption: Rect.fromLTWH(housing.left - 20, housing.bottom + 14,
          housing.width + 40, _ruleCaptionH),
      outs: right,
      causeCables: [
        for (final t in left)
          _bend(Offset(t.plate.right - 3, t.plate.center.dy + 4),
              Offset(housing.left, axis)),
      ],
      ruleCables: [
        for (final o in right)
          _bend(Offset(housing.right, axis),
              Offset(o.button.left + 2, o.button.center.dy)),
      ],
      outCables: [
        for (final o in right)
          _bend(Offset(o.button.right - 2, o.button.center.dy),
              Offset(o.tray.plate.left + 3, o.tray.plate.center.dy + 4)),
      ],
    );
  }

  static MachineLayout _column(List<TraySlots> causes, List<TraySlots> outs) {
    const x = 16.0;
    // The cable runs down the middle of a small plate.
    const axis = x + MachineTray.smallW / 2;
    const cable = 30.0;
    var y = 92.0;
    const head = Rect.fromLTWH(x, 8, columnInner, 82);
    List<Offset> down(double from, double to) =>
        [Offset(axis, from), Offset(axis, to)];

    final left = <MachineTray>[];
    for (final c in causes) {
      if (left.isNotEmpty) y += 10;
      left.add(MachineTray.left(Offset(x, y),
          devices: c.devices, more: c.more, height: 112));
      y += 112 + 4 + MachineTray.captionH;
    }
    final causeCable = down(y, y + cable);
    y += cable;
    final housing = Rect.fromLTWH(x, y, housingSize.width, housingSize.height);
    final caption =
        Rect.fromLTWH(x, housing.bottom + 14, columnInner, _ruleCaptionH);
    y = caption.bottom;
    final ruleCable = down(y, y + cable);
    y += cable + 4;
    final right = <MachineOut>[];
    final outCables = <List<Offset>>[];
    for (final o in outs) {
      if (right.isNotEmpty) y += 16;
      final button =
          Rect.fromLTWH(axis - buttonSize / 2, y, buttonSize, buttonSize);
      final words = Rect.fromLTRB(
          button.right + 14, button.top + 24, x + columnInner, button.bottom);
      y = button.bottom + 12;
      outCables.add(down(y, y + cable));
      y += cable - 8;
      final tray = MachineTray.left(Offset(x, y),
          devices: o.devices, more: o.more, height: 112, biggest: 88);
      right.add(MachineOut(button, words, tray));
      y = tray.caption.bottom;
    }
    return MachineLayout._(
      size: Size(columnWidth, y + 8),
      column: true,
      head: head,
      causes: left,
      housing: housing,
      caption: caption,
      outs: right,
      causeCables: [for (final _ in left) causeCable],
      ruleCables: [for (final _ in right) ruleCable],
      outCables: outCables,
    );
  }

  /// A soft bend from [a] to [b], as points: the movement never draws a
  /// Path (on the web each one leaks).
  static List<Offset> _bend(Offset a, Offset b) {
    const n = 24;
    final m = (a.dx + b.dx) / 2;
    return [
      for (var i = 0; i <= n; i++)
        () {
          final t = i / n, u = 1 - t;
          double at(double p0, double p1, double p2, double p3) =>
              u * u * u * p0 +
              3 * u * u * t * p1 +
              3 * u * t * t * p2 +
              t * t * t * p3;
          return Offset(at(a.dx, m, m, b.dx), at(a.dy, a.dy, b.dy, b.dy));
        }(),
    ];
  }
}
