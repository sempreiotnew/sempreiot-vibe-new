import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../domain/limits/sensor_limits.dart';

// The pieces of the "Limites dos sensores" tab (phase 4 brief §9.4,
// protocol §15): a pair's card with its switch and −/+ steppers, the locked
// fire row, the status line of a save. Dumb widgets: values in, taps out.

/// One −/+ value: "Mínimo  [−] 18 °C [+]".
class LimitStepper extends StatelessWidget {
  const LimitStepper({
    super.key,
    required this.label,
    required this.value,
    required this.minusLabel,
    required this.plusLabel,
    this.onMinus,
    this.onPlus,
  });

  final String label;
  final String value;
  final String minusLabel;
  final String plusLabel;

  /// Null = at its bound, or the pair is off / not editable.
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, String tip, VoidCallback? onTap) => Semantics(
          button: true,
          label: tip,
          child: Material(
            color: context.isDark
                ? AppColors.divider
                : context.borderColor.withValues(alpha: 0.35),
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                width: 48,
                height: 48,
                child: Icon(
                  icon,
                  size: 22,
                  color: onTap == null
                      ? context.textSecondary.withValues(alpha: 0.4)
                      : context.textPrimary,
                ),
              ),
            ),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label,
            style: TextStyle(color: context.textSecondary, fontSize: 13)),
        const SizedBox(height: 6),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              button(Icons.remove_rounded, minusLabel, onMinus),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              button(Icons.add_rounded, plusLabel, onPlus),
            ],
          ),
        ),
      ],
    );
  }
}

/// A pair (temperature or humidity): its switch, minimum and maximum, and
/// the line under them that says what the numbers mean.
class LimitPairCard extends StatelessWidget {
  const LimitPairCard({
    super.key,
    required this.title,
    required this.on,
    required this.min,
    required this.max,
    required this.hint,
    this.hintWarns = false,
    this.onToggle,
  });

  final String title;
  final bool on;
  final LimitStepper min;
  final LimitStepper max;
  final String hint;

  /// The hint is a caution (a value at its cap): amber.
  final bool hintWarns;

  /// Null = not editable here.
  final ValueChanged<bool>? onToggle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: context.borderColor.withValues(alpha: 0.6), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: context.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                on ? 'Ativo' : 'Desligado',
                style: TextStyle(color: context.textSecondary, fontSize: 13),
              ),
              const SizedBox(width: 6),
              Switch(
                value: on,
                onChanged: onToggle,
                activeTrackColor: AppColors.success,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Opacity(
            opacity: on ? 1 : 0.4,
            child: Row(
              children: [
                Expanded(child: min),
                const SizedBox(width: 12),
                Expanded(child: max),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            hint,
            style: TextStyle(
              color: hintWarns ? AppColors.warning : context.textSecondary,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// The fire rule, fixed by the standard: shown locked so nobody looks for
/// it among the limits (brief §9.2 item 2).
class FireRuleNotice extends StatelessWidget {
  const FireRuleNotice({super.key});

  static const text = 'Alarme de incêndio por calor: 57 °C ou subida rápida '
      '(8 °C em 60 s) — fixo pela norma';

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lock_rounded, size: 20, color: AppColors.error),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: '$text. ',
                  style: TextStyle(
                    color: context.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const TextSpan(
                  text: 'Vale em todo detector e não pode ser alterado nem '
                      'desligado. Os limites acima só acrescentam avisos.',
                ),
              ]),
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The status of a save, as far as what came back says: amber while the
/// Central or the units have not confirmed, green only once they did, red
/// when the Central refused or did not answer.
class LimitStatusLine extends StatelessWidget {
  const LimitStatusLine({super.key, required this.status});

  final LimitSaveStatus status;

  static const keyText = ValueKey('limit-status-text');

  @override
  Widget build(BuildContext context) {
    final Color color;
    final Widget mark;
    if (status.failed) {
      color = AppColors.error;
      mark = const Icon(Icons.error_outline_rounded,
          size: 18, color: AppColors.error);
    } else if (status.pending) {
      color = AppColors.warning;
      mark = Container(
        width: 10,
        height: 10,
        decoration: const BoxDecoration(
            color: AppColors.warning, shape: BoxShape.circle),
      );
    } else {
      color = AppColors.success;
      mark =
          const Icon(Icons.check_rounded, size: 18, color: AppColors.success);
    }
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 18, child: Center(child: mark)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              status.text(),
              key: keyText,
              style: TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A rounded tag of the header: "● Central conectada (USB)".
class ConfigChip extends StatelessWidget {
  const ConfigChip({
    super.key,
    required this.text,
    required this.color,
    this.icon,
    this.dot = false,
  });

  final String text;
  final Color color;
  final IconData? icon;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot)
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          if (icon != null) Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
