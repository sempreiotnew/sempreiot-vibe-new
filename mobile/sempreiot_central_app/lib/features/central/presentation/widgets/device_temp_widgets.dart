import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/central_mirror_viewer.dart';
import '../../application/device_readings_provider.dart';
import '../../application/sensor_limits_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/readings/reading_status.dart';
import '../../domain/readings/temp_reading.dart';
import 'device_detail_widgets.dart';
import 'reading_status_icon.dart';
import 'temp_chart.dart';

export 'chart_frame.dart';
export 'temp_chart.dart';

// Temperature and humidity on screen (phase 5 brief §8): the pills of a
// Dispositivos card and the "Temperatura e umidade" block of the Dispositivo
// screen. Quiet while normal; every number with its age; the chart draws
// the points that arrived and nothing else. Nothing here is an LED and
// nothing goes on the Rede map.

/// One reading on a Dispositivos card: its picture and its number, in the
/// colours of the device's own card (reading_status_icon.dart, 2026-12-15):
/// green (temperature) or blue (humidity) inside the user's limits, orange
/// above, yellow below, red only in a heat alarm, grey when the unit is not
/// heard. A temperature that is rising fast keeps its amber arrow.
class ReadingPill extends StatelessWidget {
  const ReadingPill({super.key, required this.node, required this.kind});

  final TopologyNode node;
  final ReadingKind kind;

  /// The pill, or null for a reading the unit never sent.
  static Widget? of(TopologyNode node, ReadingKind kind, {Key? key}) =>
      readingStatusOfNode(node).of(kind) == null
          ? null
          : ReadingPill(key: key, node: node, kind: kind);

  @override
  Widget build(BuildContext context) {
    final temp = kind == ReadingKind.temperature;
    final level = readingStatusOfNode(node).of(kind) ?? ReadingLevel.ok;
    final offline = !node.online;
    final alarm = temp && node.heatAlarm && !offline;
    final rising = temp &&
        node.tempRising &&
        !offline &&
        !alarm &&
        level == ReadingLevel.ok;
    final color = offline
        ? context.textSecondary.withValues(alpha: 0.55)
        : alarm
            ? AppColors.error
            : rising
                ? AppColors.warning
                : readingLevelColor(context, kind, level);
    final value =
        temp ? tempText(node.tempTenths!) : humidityText(node.humidityPct!);
    final name = temp ? 'temperatura' : 'umidade';
    final words = offline
        ? 'Última $name $value, sem comunicação'
        : alarm
            ? 'Temperatura $value, alarme de calor'
            : rising
                ? 'Temperatura $value, subindo'
                : '${readingStatusWords(kind, level)}, $value';
    return Semantics(
      label: words,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(4, 2, 7, 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (rising)
              Icon(Icons.trending_up_rounded, size: 14, color: color)
            else
              ReadingStatusIcon(
                kind: kind,
                level: level,
                size: 14,
                muted: offline,
                alarm: alarm,
              ),
            const SizedBox(width: 2),
            Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "TEMPERATURA E UMIDADE" on the Dispositivo screen: the last reading
/// with its age (moving by itself), grey when the unit is not heard, and
/// the last hour of temperature with the 57 °C line. Renders nothing for a
/// unit that never sent a reading.
class DeviceTempSection extends ConsumerStatefulWidget {
  const DeviceTempSection({
    super.key,
    required this.node,
    this.zoomable = false,
  });

  final TopologyNode node;

  /// The readings screen: two fingers on the chart choose how much time it
  /// shows (5 min … 24 h) and its scales follow. Off: the last hour.
  final bool zoomable;

  static const keySpan = ValueKey('device-chart-span');

  static const keyTemp = ValueKey('device-temp-value');
  static const keyHumidity = ValueKey('device-humidity-value');
  static const keyAge = ValueKey('device-reading-age');
  static const keyChart = ValueKey('device-temp-chart');
  static const keyWarnings = ValueKey('device-limit-warnings');

  @override
  ConsumerState<DeviceTempSection> createState() => _DeviceTempSectionState();
}

class _DeviceTempSectionState extends ConsumerState<DeviceTempSection> {
  Timer? _tick;

  /// The readings screen: how much time the chart shows, and where the
  /// pinch in progress began.
  Duration _window = tempChartWindow;
  Duration _pinchFrom = tempChartWindow;

  @override
  void initState() {
    super.initState();
    // The age of the reading counts by itself.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final temp = node.tempTenths;
    final at = node.readingAt;
    if (temp == null || at == null) return const SizedBox.shrink();

    final now = DateTime.now().toUtc();
    final offline = !node.online;
    final viewOnly = ref.watch(mirrorViewOnlyProvider);
    final points = viewOnly
        ? const <TempPoint>[]
        : (widget.zoomable
                    ? ref.watch(deviceChartAllProvider(node.mac))
                    : ref.watch(deviceChartProvider(node.mac)))
                .valueOrNull ??
            const <TempPoint>[];
    // The user's limits that reach this unit (protocol §15.1): dashed lines
    // on its chart. None: nothing drawn.
    final limits =
        viewOnly ? null : ref.watch(effectiveLimitsProvider(node.mac));
    final warnings = limitWarningList(node.limitWarnings);
    final muted = context.textSecondary.withValues(alpha: 0.7);
    final valueColor = offline
        ? muted
        : node.heatAlarm
            ? AppColors.error
            : context.textPrimary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const InfoSectionHeader('TEMPERATURA E UMIDADE'),
        const SizedBox(height: 10),
        InfoCard(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Wrap(
              spacing: 28,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                _Reading(
                  key: DeviceTempSection.keyTemp,
                  icon: Icons.thermostat_rounded,
                  label: 'Temperatura',
                  value: tempText(temp),
                  color: valueColor,
                ),
                _Reading(
                  key: DeviceTempSection.keyHumidity,
                  icon: Icons.water_drop_outlined,
                  label: 'Umidade',
                  value: node.humidityPct == null
                      ? '—'
                      : humidityText(node.humidityPct!),
                  color: offline ? muted : context.textPrimary,
                ),
              ],
            ),
          ),
          // A crossed limit (§15.6): amber, a warning — never the alarm red.
          if (warnings.isNotEmpty)
            Padding(
              key: DeviceTempSection.keyWarnings,
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [for (final w in warnings) LimitWarningPill(w)],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              offline
                  ? 'Última leitura ${readingAgeText(at, now)} · '
                      'sem comunicação'
                  : 'Leitura ${readingAgeText(at, now)}',
              key: DeviceTempSection.keyAge,
              style: TextStyle(
                color: offline ? AppColors.trouble : context.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const InfoRowDivider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: viewOnly
                ? Text(
                    'O gráfico da última hora fica na central.',
                    style:
                        TextStyle(color: context.textSecondary, fontSize: 12.5),
                  )
                : TempHumidityChart(
                    points: points,
                    now: now,
                    muted: offline,
                    limits: limits,
                    periodKey: DeviceTempSection.keySpan,
                    chartKey: DeviceTempSection.keyChart,
                    window: widget.zoomable ? _window : null,
                    note: widget.zoomable
                        ? 'Afaste dois dedos sobre o gráfico para ver '
                            'mais de perto, aproxime para ver mais '
                            'tempo. $tempChartNote'
                        : tempChartNote,
                    // Two fingers: apart = closer (less time, finer
                    // scales), together = further. One finger is left
                    // to the screen's own scrolling.
                    wrapChart: !widget.zoomable
                        ? null
                        : (chart) => GestureDetector(
                              onScaleStart: (_) => _pinchFrom = _window,
                              onScaleUpdate: (d) {
                                if (d.pointerCount < 2) return;
                                final next =
                                    pinchedChartWindow(_pinchFrom, d.scale);
                                if (next != _window) {
                                  setState(() => _window = next);
                                }
                              },
                              child: chart,
                            ),
                  ),
          ),
        ]),
      ],
    );
  }
}

/// "⚠ Temperatura alta": a crossed user limit (protocol §15.6) — amber, a
/// warning. Never latched: it leaves when the unit says it is normal again.
class LimitWarningPill extends StatelessWidget {
  const LimitWarningPill(this.text, {super.key, this.compact = false});

  final String text;

  /// The size of a Dispositivos card's pills.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    const color = AppColors.warning;
    return Semantics(
      label: 'Aviso: $text',
      excludeSemantics: true,
      child: Container(
        padding: compact
            ? const EdgeInsets.symmetric(horizontal: 7, vertical: 3)
            : const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(compact ? 8 : 10),
          border: Border.all(color: color.withValues(alpha: 0.45), width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.warning_amber_rounded,
                size: compact ? 11 : 15, color: color),
            SizedBox(width: compact ? 3 : 6),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: compact ? 10.5 : 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: context.textSecondary),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(color: context.textSecondary, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 28,
              height: 1.1,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      );
}

/// "🔊 Tocando: evacuação" — the unit's own word (HEARTBEAT `OUT_STATE`,
/// protocol §7.3), never anything the tablet inferred. Red for the
/// evacuation, amber otherwise.
class SounderPill extends StatelessWidget {
  const SounderPill(this.word, {super.key, this.compact = false});

  /// "evacuação" / "alerta" / "bipe" (`TopologyNode.soundingWord`).
  final String word;

  /// The size of a Dispositivos card's pills.
  final bool compact;

  /// The pill for [node], or null when it does not say it is sounding.
  static Widget? of(TopologyNode node, {Key? key, bool compact = false}) {
    final word = node.soundingWord;
    return word == null ? null : SounderPill(word, key: key, compact: compact);
  }

  @override
  Widget build(BuildContext context) {
    final color = word == 'evacuação' ? AppColors.error : AppColors.warning;
    return Semantics(
      label: 'Tocando: $word',
      excludeSemantics: true,
      child: Container(
        padding: compact
            ? const EdgeInsets.symmetric(horizontal: 7, vertical: 3)
            : const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(compact ? 8 : 10),
          border: Border.all(color: color.withValues(alpha: 0.45), width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.volume_up_rounded,
                size: compact ? 11 : 15, color: color),
            SizedBox(width: compact ? 3 : 6),
            Flexible(
              child: Text(
                'Tocando: $word',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: compact ? 10.5 : 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
