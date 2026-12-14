import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../domain/limits/sensor_limits.dart';
import '../../domain/readings/temp_reading.dart';
import '../../domain/safr/safr_v2_payloads.dart'
    show SafrLimitValues, safrHeatAlarmTenths;
import 'chart_frame.dart';

// The temperature and humidity chart, on its own (2026-12-09): plain data
// in — the points, the time, the limits — and no provider read here, so
// any screen can draw it. [TempHumidityChart] is the whole block (period,
// legend, chart, note) inside the shared [ChartFrame]; [TempChart] is the
// drawing alone. Another measurement (smoke) gets its own drawing and the
// same frame.

/// What the chart draws and where: the readings of its span, the two
/// scales and which neighbours are joined. Pure numbers — tested without a
/// canvas.
///
/// Two ways of choosing the temperature scale:
///  - the last-hour chart of the Dispositivo screen ([fit] false): whole
///    10 °C steps that always contain the 57 °C alarm line;
///  - the readings screen ([fit] true): around the readings in view, the
///    narrower the closer the zoom ([chartMinTempSpanTenths]), so the 57 °C
///    line is drawn only when it is inside what is shown.
/// Humidity has its own scale on the right in both.
class TempChartGeometry {
  TempChartGeometry({
    required List<TempPoint> points,
    required this.now,
    this.window = tempChartWindow,
    this.fit = false,
    this.limits,
  }) : points = [
          for (final p in points)
            if (!p.at.isBefore(now.subtract(window)) && !p.at.isAfter(now)) p,
        ] {
    if (fit) {
      _fitTemperature();
    } else {
      var lo = safrHeatAlarmTenths;
      var hi = safrHeatAlarmTenths;
      for (final p in this.points) {
        if (p.tenths < lo) lo = p.tenths;
        if (p.tenths > hi) hi = p.tenths;
      }
      // The user's limits are always in view on this scale.
      final l = limits;
      if (l != null && l.tempOn) {
        if (l.tMinTenths < lo) lo = l.tMinTenths;
        if (l.tMaxTenths > hi) hi = l.tMaxTenths;
      }
      // Whole steps of 10 °C around what is drawn, the 57 °C line included.
      // With nothing to draw: 0 … 60 °C (lower for a minimum below 0).
      minTenths =
          this.points.isEmpty && (l == null || !l.tempOn || l.tMinTenths >= 0)
              ? 0
              : (lo / 100).floor() * 100;
      maxTenths = (hi / 100).floor() * 100 + 100;
      tempStepTenths = maxTenths - minTenths > 600 ? 200 : 100;
    }
    _fitHumidity();
  }

  void _fitTemperature() {
    var lo = 200, hi = 300;
    if (points.isNotEmpty) {
      lo = hi = points.first.tenths;
      for (final p in points) {
        if (p.tenths < lo) lo = p.tenths;
        if (p.tenths > hi) hi = p.tenths;
      }
    }
    final least = chartMinTempSpanTenths(window);
    if (hi - lo < least) {
      final mid = (hi + lo) ~/ 2;
      lo = mid - least ~/ 2;
      hi = lo + least;
    }
    // Out to whole steps, with a little air above and below.
    var step = 200;
    for (final (upTo, s) in const [
      (12, 2),
      (30, 5),
      (60, 10),
      (120, 20),
      (300, 50),
      (600, 100),
    ]) {
      if (hi - lo <= upTo) {
        step = s;
        break;
      }
    }
    minTenths = ((lo - step / 4) / step).floor() * step;
    maxTenths = ((hi + step / 4) / step).ceil() * step;
    tempStepTenths = step;
  }

  void _fitHumidity() {
    int? lo, hi;
    for (final p in points) {
      final h = p.humidityPct;
      if (h == null) continue;
      if (lo == null || h < lo) lo = h;
      if (hi == null || h > hi) hi = h;
    }
    hasHumidity = lo != null;
    // On the fixed scale the humidity limits are always in view.
    final l = limits;
    if (!fit && hasHumidity && l != null && l.humOn) {
      if (l.hMin < lo!) lo = l.hMin;
      if (l.hMax > hi!) hi = l.hMax;
    }
    final least = fit ? chartMinHumiditySpan(window) : 20;
    // Bounds on whole 10 % — on whole 2 % when the zoom allows under 20 %.
    final unit = least >= 20 ? 10 : 2;
    var a = (lo ?? 40) ~/ unit * unit;
    var b = ((hi ?? 60) / unit).ceil() * unit;
    while (b - a < least) {
      a -= unit;
      if (b - a < least) b += unit;
    }
    if (a < 0) {
      b -= a;
      a = 0;
    }
    if (b > 100) {
      a -= b - 100;
      b = 100;
    }
    minHumidity = a < 0 ? 0 : a;
    maxHumidity = b;
  }

  final DateTime now;

  /// How much time is drawn, ending at [now].
  final Duration window;

  /// The scales follow the readings in view (the readings screen).
  final bool fit;

  /// The unit's effective limits (protocol §15.1): dashed lines. Null =
  /// none.
  final SafrLimitValues? limits;

  /// The temperature limits drawn: switched on and inside the scale.
  List<int> get tempLimitLines => [
        if (limits case final l? when l.tempOn)
          for (final t in [l.tMinTenths, l.tMaxTenths])
            if (t >= minTenths && t <= maxTenths) t,
      ];

  /// The humidity limits drawn: switched on, a humidity scale drawn, and
  /// inside it.
  List<int> get humidityLimitLines => [
        if (limits case final l? when l.humOn && hasHumidity)
          for (final h in [l.hMin, l.hMax])
            if (h >= minHumidity && h <= maxHumidity) h,
      ];

  /// The points drawn, oldest first.
  final List<TempPoint> points;
  late final int minTenths;
  late final int maxTenths;

  /// The distance between two grid lines, °C × 10.
  late final int tempStepTenths;

  /// At least one point carries a humidity.
  late final bool hasHumidity;
  late final int minHumidity;
  late final int maxHumidity;

  /// The 57 °C alarm line is inside the temperature scale.
  bool get showsLimit =>
      safrHeatAlarmTenths >= minTenths && safrHeatAlarmTenths <= maxTenths;

  /// Index pairs (i, i + 1) a temperature line is drawn between.
  List<(int, int)> get segments => [
        for (var i = 0; i + 1 < points.length; i++)
          if (points[i + 1].at.difference(points[i].at) <= tempChartGap)
            (i, i + 1),
      ];

  /// The same for humidity: both ends must carry one.
  List<(int, int)> get humiditySegments => [
        for (final (a, b) in segments)
          if (points[a].humidityPct != null && points[b].humidityPct != null)
            (a, b),
      ];

  /// 0 at the start of the span, 1 at [now].
  double xOf(DateTime at) =>
      1 - now.difference(at).inMilliseconds / window.inMilliseconds;

  /// 0 at the bottom, 1 at the top.
  double yOf(int tenths) => (tenths - minTenths) / (maxTenths - minTenths);

  /// 0 at the bottom, 1 at the top.
  double yOfHumidity(int pct) =>
      (pct - minHumidity) / (maxHumidity - minHumidity);
}

/// A unit's temperature (left scale) and humidity (right scale): the points
/// that arrived, a line between two that followed each other, a gap where
/// none arrived, and the 57 °C alarm line. No smoothing, no value between
/// two points. [window] null = the last hour on the fixed scale of the
/// Dispositivo screen; given = the readings screen's zoom.
class TempChart extends StatelessWidget {
  const TempChart({
    super.key,
    required this.points,
    required this.now,
    this.muted = false,
    this.window,
    this.limits,
  });

  final List<TempPoint> points;
  final DateTime now;

  /// The unit's effective limits: dashed lines. Null = none.
  final SafrLimitValues? limits;

  /// The unit is not heard: drawn grey.
  final bool muted;

  /// The readings screen: how much time is drawn; the scales follow.
  final Duration? window;

  /// The colour of the humidity line and of its scale.
  static const humidityColor = AppColors.info;

  /// The colour of the temperature line and of its scale: warm, so it is
  /// never taken for the humidity's blue (the theme's secondary is a blue
  /// too — the two lines could not be told apart).
  static const tempColor = AppColors.warning;

  @override
  Widget build(BuildContext context) {
    final geometry = TempChartGeometry(
      points: points,
      now: now,
      window: window ?? tempChartWindow,
      fit: window != null,
      limits: limits,
    );
    final grey = context.textSecondary.withValues(alpha: 0.6);
    final span = chartWindowText(geometry.window);
    final last = geometry.points.isEmpty ? null : geometry.points.last;
    return Semantics(
      label: last == null
          ? 'Gráfico de temperatura e umidade: nenhuma leitura, $span'
          : 'Gráfico de temperatura e umidade, $span, '
              '${geometry.points.length} leituras, última '
              '${tempText(last.tenths)}'
              '${last.humidityPct == null ? '' : ', ${humidityText(last.humidityPct!)}'}',
      child: LayoutBuilder(builder: (context, c) {
        // The same picture in both orientations: as wide as the card, a
        // height that follows the width inside limits.
        final height = (c.maxWidth * 0.36).clamp(140.0, 220.0);
        return SizedBox(
          width: double.infinity,
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _TempChartPainter(
                    geometry: geometry,
                    line: muted ? grey : tempColor,
                    humidity: muted ? grey : humidityColor,
                    grid: context.borderColor.withValues(alpha: 0.6),
                    label: context.textSecondary,
                    limit: AppColors.error,
                  ),
                ),
              ),
              if (geometry.points.isEmpty)
                Center(
                  child: Text(
                    window == null
                        ? 'Nenhuma leitura na última hora.'
                        : 'Nenhuma leitura neste período.',
                    style:
                        TextStyle(color: context.textSecondary, fontSize: 12.5),
                  ),
                ),
            ],
          ),
        );
      }),
    );
  }
}

/// "● Temperatura  ● Umidade": which line is which — and, for a unit with
/// limits, "- - Limites 18–30 °C" in the colour of the line they bound.
class TempChartLegend extends StatelessWidget {
  const TempChartLegend({super.key, this.muted = false, this.limits});
  final bool muted;
  final SafrLimitValues? limits;

  static const keyLimits = ValueKey('temp-chart-legend-limits');

  @override
  Widget build(BuildContext context) {
    final grey = context.textSecondary.withValues(alpha: 0.6);
    Widget item(Color color, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              text,
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        );
    Widget dashed(Color color, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Container(
                width: 4,
                height: 2,
                margin: const EdgeInsets.only(right: 2),
                color: color,
              ),
            const SizedBox(width: 3),
            Text(
              text,
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        );
    final l = limits;
    return Wrap(
      spacing: 14,
      runSpacing: 4,
      children: [
        item(muted ? grey : TempChart.tempColor, 'Temperatura'),
        item(muted ? grey : TempChart.humidityColor, 'Umidade'),
        if (l != null && l.tempOn)
          KeyedSubtree(
            key: keyLimits,
            child: dashed(
              muted ? grey : TempChart.tempColor,
              'Limites ${limitTempText(l.tMinTenths)}–'
              '${limitTempText(l.tMaxTenths)} °C',
            ),
          ),
        if (l != null && l.humOn)
          dashed(
            muted ? grey : TempChart.humidityColor,
            'Limites ${l.hMin}–${l.hMax} %',
          ),
      ],
    );
  }
}

class _TempChartPainter extends CustomPainter {
  _TempChartPainter({
    required this.geometry,
    required this.line,
    required this.humidity,
    required this.grid,
    required this.label,
    required this.limit,
  });

  final TempChartGeometry geometry;
  final Color line;
  final Color humidity;
  final Color grid;
  final Color label;
  final Color limit;

  static const _left = 40.0;
  static const _bottom = 18.0;
  static const _top = 6.0;
  static const _right = 34.0;

  /// More readings than this in view: no dot on each (they would be one
  /// thick band); the line says it.
  static const _dotsUpTo = 240;

  void _text(Canvas canvas, String text, Offset at, Color color,
      {bool right = false, bool centre = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: 10, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = right
        ? at.dx - tp.width
        : centre
            ? at.dx - tp.width / 2
            : at.dx;
    tp.paint(canvas, Offset(dx, at.dy));
  }

  /// One line: a stroke between two readings that followed each other, a
  /// dot on every reading — a lone one between two gaps is still seen.
  void _series(Canvas canvas, List<Offset?> where, List<(int, int)> segments,
      Color color) {
    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (final (a, b) in segments) {
      canvas.drawLine(where[a]!, where[b]!, linePaint);
    }
    final joined = <int>{
      for (final (a, b) in segments) ...[a, b],
    };
    final dots = [
      for (var i = 0; i < where.length; i++)
        if (where[i] != null &&
            (where.length <= _dotsUpTo || !joined.contains(i)))
          where[i]!,
    ];
    if (dots.isEmpty) return;
    canvas.drawPoints(
      PointMode.points,
      dots,
      Paint()
        ..color = color
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot =
        Rect.fromLTRB(_left, _top, size.width - _right, size.height - _bottom);
    if (plot.width <= 0 || plot.height <= 0) return;
    final g = geometry;
    Offset at(double x, double y) =>
        Offset(plot.left + x * plot.width, plot.bottom - y * plot.height);

    // Horizontal grid on the temperature steps; its numbers on the left,
    // with the tenths when the lines are closer than 1 °C.
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 0.6;
    for (var t = g.minTenths; t <= g.maxTenths; t += g.tempStepTenths) {
      final y = at(0, g.yOf(t)).dy;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final text = g.tempStepTenths < 10
          ? '${(t / 10).toStringAsFixed(1).replaceAll('.', ',')}°'
          : '${t ~/ 10}°';
      _text(canvas, text, Offset(plot.left - 5, y - 5), line, right: true);
    }
    // Humidity on the right, in its colour: bottom, middle, top.
    if (g.hasHumidity) {
      for (final h in {
        g.minHumidity,
        (g.minHumidity + g.maxHumidity) ~/ 2,
        g.maxHumidity,
      }) {
        final y = at(0, g.yOfHumidity(h)).dy;
        _text(canvas, '$h%', Offset(plot.right + 5, y - 5), humidity);
      }
    }
    // Time: the tablet's clock on round times (14:00, 14:15…), the day
    // in place of a midnight. As many marks as fit without touching.
    final start = g.now.subtract(g.window);
    for (final t in chartTimeTicks(start, g.now, (plot.width / 64).floor())) {
      final px = plot.left + g.xOf(t) * plot.width;
      canvas.drawLine(
          Offset(px, plot.bottom), Offset(px, plot.bottom + 3), gridPaint);
      final local = t.toLocal();
      final midnight = local.hour == 0 && local.minute == 0;
      _text(canvas, midnight ? chartDayText(t) : chartClockText(t),
          Offset(px, plot.bottom + 6), label,
          centre: true);
    }

    // The fixed-temperature alarm: 57 °C, dashed (short lines — never a
    // Path: Flutter web leaks on drawPath in this project's version).
    if (g.showsLimit) {
      final limitPaint = Paint()
        ..color = limit.withValues(alpha: 0.85)
        ..strokeWidth = 1.2;
      final ly = at(0, g.yOf(safrHeatAlarmTenths)).dy;
      for (var x = plot.left; x < plot.right; x += 9) {
        final end = x + 5 > plot.right ? plot.right : x + 5;
        canvas.drawLine(Offset(x, ly), Offset(end, ly), limitPaint);
      }
      _text(canvas, '57 °C', Offset(plot.right - 2, ly - 13), limit,
          right: true);
    }

    // The user's limits (protocol §15.1), dashed in the colour of the line
    // they bound, each with its value at the left end.
    void limitLine(double y, Color color, String text) {
      final paint = Paint()
        ..color = color.withValues(alpha: 0.9)
        ..strokeWidth = 1.2;
      for (var x = plot.left; x < plot.right; x += 10) {
        final end = x + 6 > plot.right ? plot.right : x + 6;
        canvas.drawLine(Offset(x, y), Offset(end, y), paint);
      }
      _text(canvas, text, Offset(plot.left + 3, y - 12), color);
    }

    for (final t in g.tempLimitLines) {
      limitLine(at(0, g.yOf(t)).dy, line, '${limitTempText(t)} °C');
    }
    for (final h in g.humidityLimitLines) {
      limitLine(at(0, g.yOfHumidity(h)).dy, humidity, '$h %');
    }

    // Humidity first, the temperature over it.
    if (g.hasHumidity) {
      _series(
        canvas,
        [
          for (final p in g.points)
            p.humidityPct == null
                ? null
                : at(g.xOf(p.at), g.yOfHumidity(p.humidityPct!)),
        ],
        g.humiditySegments,
        humidity,
      );
    }
    _series(
      canvas,
      [for (final p in g.points) at(g.xOf(p.at), g.yOf(p.tenths))],
      g.segments,
      line,
    );
  }

  @override
  bool shouldRepaint(_TempChartPainter old) =>
      old.geometry.points.length != geometry.points.length ||
      old.geometry.now != geometry.now ||
      old.geometry.window != geometry.window ||
      old.geometry.limits != geometry.limits ||
      old.line != line ||
      old.humidity != humidity ||
      old.grid != grid ||
      old.label != label;
}

String _capital(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// The note under the chart: what an empty stretch means.
const tempChartNote =
    'Só as leituras que chegaram: onde não há linha, nenhuma chegou.';

/// The whole temperature and humidity block — period, legend, chart and
/// note in a [ChartFrame] — from plain data. [window] null: the last hour,
/// on the fixed scale that holds the 57 °C line; set: that much time, the
/// scales fitted to what is in view (the readings screen's zoom).
/// [wrapChart] puts something around the drawing alone (the pinch of the
/// readings screen).
class TempHumidityChart extends StatelessWidget {
  const TempHumidityChart({
    super.key,
    required this.points,
    required this.now,
    this.limits,
    this.muted = false,
    this.window,
    this.note = tempChartNote,
    this.periodKey,
    this.chartKey,
    this.wrapChart,
  });

  final List<TempPoint> points;
  final DateTime now;
  final SafrLimitValues? limits;
  final bool muted;
  final Duration? window;
  final String? note;
  final Key? periodKey;
  final Key? chartKey;
  final Widget Function(Widget chart)? wrapChart;

  @override
  Widget build(BuildContext context) {
    final shown = window ?? tempChartWindow;
    final chart = TempChart(
      key: chartKey,
      points: points,
      now: now,
      muted: muted,
      window: window,
      limits: limits,
    );
    return ChartFrame(
      // how much, and of which day
      period:
          '${window == null ? 'Última hora' : _capital(chartWindowText(shown))}'
          ' · ${chartDateText(now.subtract(shown), now)}',
      periodKey: periodKey,
      legend: TempChartLegend(muted: muted, limits: limits),
      chart: wrapChart?.call(chart) ?? chart,
      note: note,
    );
  }
}
