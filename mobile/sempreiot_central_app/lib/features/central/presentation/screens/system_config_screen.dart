import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../../../shared/widgets/wheel_stop.dart';
import '../../application/cause_rules_provider.dart';
import '../../application/central_mirror_viewer.dart';
import '../../application/device_labels_provider.dart';
import '../../application/rules_view_provider.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import '../widgets/actions_tab.dart';
import '../widgets/mirror_status_strip.dart';
import '../widgets/rule_flow.dart';
import '../widgets/rule_widgets.dart';
import '../widgets/rules_tab.dart';
import '../widgets/sensor_limits_tab.dart';
import 'labels_screen.dart';
import 'system_config_help_screen.dart';

/// "Automação" (phase 4 brief §9.4): what the Central keeps
/// and runs — Zonas · O que acontece · Ações · Limites dos sensores, the
/// mockup's order. Everything goes to the Central over the USB cable;
/// the internet is never needed. Viewing is open; changing asks for the
/// Master or Nível 4 PIN. On a user's phone viewing a central it is the
/// same screen over the mirror (docs/cloud/central-mirror.md §4.8): the
/// central's tables, changed only by an account granted Administrador or
/// Master there, through the central. The "?" opens [SystemConfigHelpScreen], where the
/// link's state, the editor and the explanations live. No dialog: inline
/// panels and full screens only.
class SystemConfigScreen extends ConsumerWidget {
  const SystemConfigScreen({
    super.key,
    this.initialTab = 0,
    this.initialRuleId,
  });

  /// One of [tabZones], [tabRules], [tabActions], [tabLimits].
  final int initialTab;

  /// The rule "O que acontece" opens in its editor — the way in from a
  /// line of Eventos; null = the first of the list, as always.
  final int? initialRuleId;

  static const tabZones = 0;
  static const tabRules = 1;
  static const tabActions = 2;
  static const tabLimits = 3;

  static const keyHelp = ValueKey('config-help');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // What was typed and not sent, and who is picked, live for as long as
    // this screen is open — not only while their tab is the one on show.
    ref.listen(ruleDraftsProvider, (_, __) {});
    ref.listen(actionDraftsProvider, (_, __) {});
    ref.listen(ruleSelectionProvider, (_, __) {});
    ref.listen(actionSelectionProvider, (_, __) {});
    return DefaultTabController(
      length: 4,
      initialIndex: initialTab,
      child: Scaffold(
        backgroundColor: context.bgColor,
        appBar: AppBar(
          backgroundColor: context.surfaceColor,
          elevation: 0,
          iconTheme: IconThemeData(color: context.textPrimary),
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Automação',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Zonas, regras e limites · guardados na Central',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.textSecondary, fontSize: 12.5),
              ),
            ],
          ),
          actions: [
            IconButton(
              key: keyHelp,
              tooltip: 'Sobre a automação',
              icon:
                  Icon(Icons.help_outline_rounded, color: context.textPrimary),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                    builder: (_) => const SystemConfigHelpScreen()),
              ),
            ),
            const SizedBox(width: 8),
          ],
          bottom: TabBar(
            // Four tabs do not fit a phone in portrait: they scroll.
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: context.textPrimary,
            unselectedLabelColor: context.textSecondary,
            indicatorColor: AppColors.secondary,
            indicatorWeight: 3,
            labelStyle:
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
            tabs: const [
              Tab(text: 'Zonas'),
              Tab(text: 'O que acontece'),
              Tab(text: 'Ações'),
              Tab(text: 'Limites dos sensores'),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: ConfigFromMirror(
              child: TabBarView(
            // A finger on the rules' canvas pans the canvas, not the tabs.
            physics: ref.watch(ruleCanvasTouchProvider)
                ? const NeverScrollableScrollPhysics()
                : null,
            children: [
              // The wheel scrolls the page, never the tabs.
              const WheelStop(
                child: LabelsBody(
                  kind: SafrLabelKind.zone,
                  header: ConfigStats(),
                ),
              ),
              WheelStop(child: RulesTab(initialRuleId: initialRuleId)),
              const WheelStop(child: ActionsTab()),
              const WheelStop(child: SensorLimitsTab()),
            ],
          )),
        ),
      ),
    );
  }
}

/// On a user's phone: the line that says the picture is not live, and no
/// tab before the central sent its tables — an empty list would say it has
/// no zones. On the tablet, [child] alone.
class ConfigFromMirror extends ConsumerWidget {
  const ConfigFromMirror({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(mirrorViewOnlyProvider)) return child;
    final arrived =
        ref.watch(centralMirrorProvider.select((v) => v.config != null));
    return Column(
      children: [
        const MirrorStatusStrip(),
        Expanded(
          child: arrived
              ? child
              : Align(
                  alignment: Alignment.topCenter,
                  child: RuleTableLoading(
                    what: 'a automação',
                    blocked:
                        ref.watch(centralMirrorProvider.select((v) => v.live))
                            ? null
                            : ref.watch(configLinkDownProvider),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Devices, zones, rules and alarms held now, at the top of Zonas.
class ConfigStats extends ConsumerWidget {
  const ConfigStats({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nodes = ref.watch(ruleNodesProvider);
    final rows = ref.watch(ruleRowsProvider);
    return RuleFlowStats(
      devices: nodes.where((n) => !n.retired).length,
      zones: ref.watch(labelIndexProvider).of(SafrLabelKind.zone).length,
      rules: ref.watch(ruleTableProvider).known ? rows.length : null,
      rulesOn: rows.where((r) => r.rule.enabled).length,
      alarms: nodes.where((n) => n.alarmLatched).length,
    );
  }
}
