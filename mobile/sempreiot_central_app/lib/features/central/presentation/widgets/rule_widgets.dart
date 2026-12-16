import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../../../shared/widgets/app_notice.dart';
import '../../application/cause_rules_provider.dart';
import '../../application/credentials_admin_provider.dart';
import '../../application/rules_view_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/readings/temp_reading.dart';
import '../../domain/rules/cause_rules.dart';
import 'device_avatar.dart';
import 'device_temp_widgets.dart';
import 'editor_gate.dart';
import 'sensor_limits_tab.dart' show configEditorRoleProvider;

// The pieces the "O que acontece" and "Ações" tabs share (phase 4 brief
// §9.4): the coloured words of a sentence, the status line of a save, the
// device rows with their 3D model, the small choice controls. Dumb widgets:
// values in, taps out. Nothing here opens a dialog.

/// The colour of a condition (SE) — the one tint the theme has no token
/// for.
const ruleConditionColor = Color(0xFFA78BFA);

/// "QUANDO", "EM", "AÇÃO": a section's small caps label.
class RuleCaps extends StatelessWidget {
  const RuleCaps(this.text, {super.key, this.note});

  final String text;

  /// Plain words after it: "· opcional".
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(children: [
        TextSpan(
          text: text,
          style: const TextStyle(
              fontWeight: FontWeight.w700, letterSpacing: 0.7, fontSize: 12),
        ),
        if (note != null)
          TextSpan(text: ' $note', style: const TextStyle(fontSize: 12)),
      ]),
      style: TextStyle(color: context.textSecondary),
    );
  }
}

/// One word of a rule's sentence, tinted by what it is.
class RuleToken extends StatelessWidget {
  const RuleToken(
    this.text, {
    super.key,
    this.color,
    this.outlined = false,
    this.leading,
  });

  final String text;

  /// Null = neutral.
  final Color? color;

  /// A border and no fill: a placeholder, or the duration.
  final bool outlined;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? context.textSecondary;
    final fg = color == null
        ? context.textPrimary
        : Color.lerp(tint, context.textPrimary, context.isDark ? 0.45 : 0.25)!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: outlined
            ? Colors.transparent
            : tint.withValues(alpha: color == null ? 0.14 : 0.16),
        borderRadius: BorderRadius.circular(6),
        border:
            outlined ? Border.all(color: tint.withValues(alpha: 0.6)) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: outlined && color == null ? context.textSecondary : fg,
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

/// The status of a rule or an action, from what came back only: amber
/// while the Central does not hold it, green once its table does, red when
/// it refused or did not answer, grey for a rule held switched off.
class SyncStatusLine extends StatelessWidget {
  const SyncStatusLine({super.key, required this.status, this.textKey});

  final TableSyncStatus status;
  final Key? textKey;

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
      color = status.off ? context.textSecondary : AppColors.success;
      mark = Icon(Icons.check_rounded, size: 18, color: color);
    }
    return Semantics(
      liveRegion: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 18, child: Center(child: mark)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              status.text,
              key: textKey,
              style: TextStyle(
                  color: color, fontSize: 13.5, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// A dry run's line: blue, it is a test and nothing sounds.
class DryRunLine extends StatelessWidget {
  const DryRunLine(this.run, {super.key});

  final DryRun run;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Text(
        run.text,
        style: const TextStyle(
            color: AppColors.info, fontSize: 13.5, fontWeight: FontWeight.w500),
      ),
    );
  }
}

/// The pills of a device row in these tabs: its crossed limits and what
/// its sounder says it is doing. Empty when there is nothing to say.
List<Widget> deviceStatePills(TopologyNode node) {
  final warnings = limitWarningList(node.limitWarnings);
  return [
    if (warnings.isNotEmpty)
      LimitWarningPill(
        warnings.length == 1
            ? warnings.first
            : '${warnings.first} +${warnings.length - 1}',
        compact: true,
      ),
    if (SounderPill.of(node, compact: true) case final pill?) pill,
  ];
}

/// A device in a pick list: its 3D model with its live LED, its name, a
/// line under it and its state pills.
class RuleDeviceRow extends StatelessWidget {
  const RuleDeviceRow({
    super.key,
    required this.node,
    required this.subtitle,
    this.selected = false,
    this.onTap,
    this.avatarSize = 36,
  });

  final TopologyNode node;
  final String subtitle;
  final bool selected;
  final VoidCallback? onTap;
  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    final pills = deviceStatePills(node);
    return Semantics(
      selected: selected,
      button: onTap != null,
      child: Material(
        color: selected
            ? AppColors.secondary.withValues(alpha: 0.12)
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: selected ? AppColors.secondary : Colors.transparent,
            width: 2,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  DeviceModelAvatar(node: node, size: avatarSize),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          deviceDisplayName(node),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: context.textPrimary, fontSize: 14),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: context.textSecondary, fontSize: 12),
                        ),
                        if (pills.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Wrap(
                                spacing: 4, runSpacing: 3, children: pills),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One of a few choices, as a rounded button: selected, plain, or greyed
/// with why ("em breve").
class RuleChoice extends StatelessWidget {
  const RuleChoice({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.color = AppColors.secondary,
    this.dashed = false,
  });

  final String label;
  final bool selected;

  /// Null = not offered here.
  final VoidCallback? onTap;
  final Color color;

  /// Something that does not exist yet.
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    final fg = off && !selected
        ? context.textSecondary.withValues(alpha: 0.7)
        : context.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      enabled: !off,
      child: Material(
        color: selected ? color.withValues(alpha: 0.16) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: selected
                ? color
                : context.borderColor.withValues(alpha: dashed ? 0.5 : 1),
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: fg,
                        fontSize: 13.5,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400,
                        fontStyle: dashed ? FontStyle.italic : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The Central's table has not arrived yet: a turning ring and one line,
/// in the tab's place. With the cable out there is nothing on its way, so
/// [blocked] (why nothing can be read) is said instead of the ring. A
/// Central that still has not answered after [patience] runs firmware
/// older than protocol 3.18: the ring keeps turning and that is said
/// under it ([rulesNeedFirmwareText]) — never a ring with no way out.
class RuleTableLoading extends ConsumerWidget {
  const RuleTableLoading({super.key, required this.what, this.blocked});

  /// "as regras" / "as ações".
  final String what;
  final String? blocked;

  static const patience = Duration(seconds: 8);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blocked = this.blocked;
    final missing = ref.watch(configMissingTextProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: blocked != null
          ? RuleNote(
              icon: Icons.usb_off_rounded,
              color: AppColors.trouble,
              child: Text(blocked),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: AppColors.secondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Carregando $what da Central…',
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(color: context.textSecondary, fontSize: 14),
                  ),
                  // An animation, not a timer: it stops with the tab.
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: patience,
                    builder: (context, t, _) => t < 1
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 20),
                            child: RuleNote(
                              icon: Icons.system_update_alt_rounded,
                              color: AppColors.trouble,
                              child: Text(missing),
                            ),
                          ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// A note in a tinted box: the safety floor, why nothing can be changed.
class RuleNote extends StatelessWidget {
  const RuleNote({
    super.key,
    required this.icon,
    required this.color,
    required this.child,
  });

  final IconData icon;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: DefaultTextStyle.merge(
              style: TextStyle(
                  color: context.textSecondary, fontSize: 13, height: 1.5),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

/// "‹ Voltar": the way back from the editor on a narrow screen, where the
/// editor takes the list's place.
class RuleBackBar extends StatelessWidget {
  const RuleBackBar({super.key, required this.label, required this.onBack});

  final String label;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: onBack,
        icon: const Icon(Icons.arrow_back_rounded, size: 20),
        label: Text(label),
        style: TextButton.styleFrom(
          foregroundColor: AppColors.secondary,
          minimumSize: const Size(48, 44),
        ),
      ),
    );
  }
}

/// What both tabs do the same way when something is changed: the PIN is
/// asked once while "Automação" is open, and what
/// happened is said in a notice.
mixin ConfigEditing<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  Future<EditorRole?> editorRole(String what) async {
    final held = ref.read(configEditorRoleProvider);
    if (held != null) return held;
    final role = await requestEditorRole(
      context,
      subtitle: 'Digite o PIN Master ou o PIN de Nível 4\npara alterar $what.',
    );
    if (role != null && mounted) {
      ref.read(configEditorRoleProvider.notifier).state = role;
    }
    return role;
  }

  void notice(String text, AppNoticeKind kind) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(appNotice(text, kind: kind));
  }
}
