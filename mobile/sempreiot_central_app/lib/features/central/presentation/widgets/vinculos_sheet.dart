import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/cause_rules_provider.dart';
import '../../application/device_labels_provider.dart';
import '../../application/rules_view_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import 'device_avatar.dart';
import 'rule_widgets.dart';

/// "Vínculos" of one unit: the devices it triggers and — when it has a
/// sounder — the devices that trigger it, each with the action and the
/// rule. Read from the rules the tablet holds ([unitLinks]); only the ones
/// that are switched on. Read only.
Future<void> showVinculosSheet(BuildContext context, String mac) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => VinculosSheet(mac: mac),
    );

class VinculosSheet extends ConsumerWidget {
  const VinculosSheet({super.key, required this.mac});

  final String mac;

  static const keyTitle = ValueKey('vinculos-title');
  static const keyClose = ValueKey('vinculos-close');
  static ValueKey<String> triggersKey(String mac) =>
      ValueKey('vinculos-triggers-$mac');
  static ValueKey<String> triggeredByKey(String mac) =>
      ValueKey('vinculos-by-$mac');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nodes = ref.watch(ruleNodesProvider);
    final units = ref.watch(ruleUnitsProvider);
    final zones = ref.watch(labelIndexProvider).of(SafrLabelKind.zone);
    final floorApplies = !ref.watch(ruleTableProvider).hasEnabledFireRule;
    final node = nodes.where((n) => n.mac == mac).firstOrNull;
    final unit = units.where((u) => u.mac == mac).firstOrNull;
    final links = unitLinks(ref.watch(ruleRowsProvider), units, mac);

    TopologyNode? nodeOf(String m) =>
        nodes.where((n) => n.mac == m && !n.retired).firstOrNull;
    String zoneOf(TopologyNode n) =>
        zones.where((z) => z.id == n.zoneId).map((z) => z.name).firstOrNull ??
        'Sem zona';

    List<Widget> rows(
      Map<String, List<UnitLink>> side,
      Key Function(String) keyOf,
    ) =>
        [
          for (final e in side.entries)
            if (nodeOf(e.key) case final n?)
              _LinkRow(
                key: keyOf(n.mac),
                node: n,
                zone: zoneOf(n),
                words: [for (final l in e.value) l.words],
              ),
        ];

    final out = links == null
        ? const <Widget>[]
        : rows(links.triggers, VinculosSheet.triggersKey);
    final by = links == null
        ? const <Widget>[]
        : rows(links.triggeredBy, VinculosSheet.triggeredByKey);
    // A unit that only reacts (a siren with no sensor) triggers nothing:
    // nothing to say about that side.
    final showOut =
        unit != null && (unit.canAlarm || unit.measures || out.isNotEmpty);
    final showBy = unit != null && unit.hasSounder;

    // A sheet in landscape has little height: capped, and it scrolls.
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            decoration: BoxDecoration(
              color: context.surfaceColor,
              borderRadius: BorderRadius.circular(16),
              border:
                  Border.all(color: context.borderColor.withValues(alpha: 0.6)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 4, 8),
                  child: Row(
                    children: [
                      if (node != null) ...[
                        DeviceModelAvatar(node: node, size: 48),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'VÍNCULOS',
                              style: TextStyle(
                                color: context.textSecondary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.7,
                              ),
                            ),
                            Text(
                              node == null
                                  ? 'Dispositivo não encontrado'
                                  : deviceDisplayName(node),
                              key: keyTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (node != null)
                              Text(
                                zoneOf(node),
                                style: TextStyle(
                                    color: context.textSecondary, fontSize: 13),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: keyClose,
                        tooltip: 'Fechar',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.close_rounded,
                            color: context.textSecondary),
                      ),
                    ],
                  ),
                ),
                Divider(
                    height: 1,
                    color: context.borderColor.withValues(alpha: 0.6)),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (showOut) ...[
                          RuleCaps('ACIONA', note: '· ${out.length}'),
                          const SizedBox(height: 6),
                          if (out.isEmpty)
                            _None(floorApplies
                                ? 'Nenhuma sirene por regra: num alarme de '
                                    'incêndio vale o piso de segurança (todas '
                                    'tocam).'
                                : 'Nenhuma sirene: nenhuma regra ligada cobre '
                                    'este dispositivo.'),
                          ...out,
                        ],
                        if (showOut && showBy) const SizedBox(height: 14),
                        if (showBy) ...[
                          RuleCaps('É ACIONADO POR', note: '· ${by.length}'),
                          const SizedBox(height: 6),
                          if (by.isEmpty)
                            _None(floorApplies
                                ? 'Nenhuma regra o aciona: só toca pelo piso '
                                    'de segurança.'
                                : 'Nenhuma regra ligada o aciona: não toca em '
                                    'nenhum alarme.'),
                          ...by,
                        ],
                        const SizedBox(height: 12),
                        Text(
                          'Só as regras ligadas contam. As regras são '
                          'editadas em "O que acontece".',
                          style: TextStyle(
                              color: context.textSecondary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _None extends StatelessWidget {
  const _None(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          text,
          style: TextStyle(
              color: context.textSecondary, fontSize: 13.5, height: 1.35),
        ),
      );
}

/// One linked device: its 3D model with the live LED, its name and zone,
/// and under them the action and the rule of each link.
class _LinkRow extends StatelessWidget {
  const _LinkRow({
    super.key,
    required this.node,
    required this.zone,
    required this.words,
  });

  final TopologyNode node;
  final String zone;
  final List<String> words;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              DeviceModelAvatar(node: node, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${deviceDisplayName(node)} · $zone',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    for (final w in words)
                      Text(
                        w,
                        style: const TextStyle(
                          color: AppColors.secondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}
