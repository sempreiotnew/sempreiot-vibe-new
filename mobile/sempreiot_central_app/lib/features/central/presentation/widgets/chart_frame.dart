import 'package:flutter/material.dart';

import '../../../../core/theme/theme_ext.dart';

/// The frame every chart of a unit is shown in (2026-12-09): the period it
/// covers and its legend on one wrapping line, the drawing, and a note
/// under it. Layout only — it knows nothing of what is measured, so the
/// temperature and humidity chart, and a smoke chart after it, sit in the
/// same frame wherever they are shown (the Dispositivo screen, the
/// readings screen, the unit's card).
///
/// It takes the width it is given and the height of its [chart]; nothing
/// here has a fixed width.
class ChartFrame extends StatelessWidget {
  const ChartFrame({
    super.key,
    required this.period,
    required this.chart,
    this.periodKey,
    this.legend,
    this.note,
  });

  /// "Última hora · hoje".
  final String period;
  final Key? periodKey;
  final Widget? legend;
  final Widget chart;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              period,
              key: periodKey,
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (legend != null) legend!,
          ],
        ),
        const SizedBox(height: 8),
        chart,
        if (note != null) ...[
          const SizedBox(height: 6),
          Text(
            note!,
            style: TextStyle(
              color: context.textSecondary.withValues(alpha: 0.7),
              fontSize: 11.5,
            ),
          ),
        ],
      ],
    );
  }
}
