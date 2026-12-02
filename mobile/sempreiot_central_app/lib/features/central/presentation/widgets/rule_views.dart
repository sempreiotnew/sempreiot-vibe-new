import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/rules_view_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/rules/cause_rules.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import 'device_avatar.dart';
import 'device_temp_widgets.dart' show SounderPill;
import 'rule_widgets.dart';

// The three views of "O que acontece" (phase 4 brief §9.4, §9.8): Frases
// (each rule as a sentence), Matriz (rules × outputs) and Mapa (who
// triggers whom, by zone). Dumb widgets over the rows the providers built.

Color _causeColor(SafrRule r) => r.isFire ? AppColors.error : AppColors.trouble;

// ── Frases ─────────────────────────────────────────────────────────────────

/// One rule as a sentence: QUANDO … em … / SE … / ENTÃO … → ação [duração],
/// its switch, its status and "Testar sem som".
class RuleCard extends StatelessWidget {
  const RuleCard({
    super.key,
    required this.row,
    required this.selected,
    required this.causeNode,
    required this.canEdit,
    required this.canTest,
    required this.onPick,
    required this.onToggle,
    required this.onTest,
  });

  final RuleRow row;
  final bool selected;

  /// The cause's unit, when the rule names one (a direct link).
  final TopologyNode? causeNode;
  final bool canEdit;
  final bool canTest;
  final VoidCallback onPick;
  final ValueChanged<bool> onToggle;
  final VoidCallback onTest;

  static ValueKey<String> cardKey(int id) => ValueKey('rule-card-$id');
  static ValueKey<String> switchKey(int id) => ValueKey('rule-switch-$id');
  static ValueKey<String> statusKey(int id) => ValueKey('rule-status-$id');
  static ValueKey<String> testKey(int id) => ValueKey('rule-test-$id');

  @override
  Widget build(BuildContext context) {
    final rule = row.rule;
    final muted = TextStyle(color: context.textSecondary, fontSize: 14);

    Widget line(String caps, List<Widget> words) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 64,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: RuleCaps(caps),
                ),
              ),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: words,
                ),
              ),
            ],
          ),
        );

    final sentence = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        line('QUANDO', [
          RuleToken(row.cause, color: _causeColor(rule)),
          Text('em', style: muted),
          RuleToken(
            row.where,
            leading: causeNode == null
                ? null
                : DeviceModelAvatar(
                    node: causeNode!, size: 22, typeIcon: false),
          ),
          if (rule.cause.isUnit)
            Text('vínculo direto',
                style: TextStyle(
                    color: Color.lerp(
                        AppColors.secondary, context.textPrimary, 0.3),
                    fontSize: 12)),
        ]),
        line('SE', [
          if (row.conditions.isEmpty)
            const RuleToken('sempre (sem condição)', outlined: true),
          for (var i = 0; i < row.conditions.length; i++) ...[
            if (i > 0) Text('e', style: muted),
            RuleToken(row.conditions[i], color: ruleConditionColor),
          ],
        ]),
        line('ENTÃO', [
          if (row.effects.isEmpty)
            const RuleToken('escolha uma saída', outlined: true),
          for (final e in row.effects) RuleToken(e, color: AppColors.secondary),
          Text('→', style: muted),
          RuleToken(
            row.action?.name ?? 'ação apagada',
            color: row.action == null ? AppColors.error : AppColors.warning,
          ),
          RuleToken(
            row.duration,
            outlined: true,
            color: rule.duration == SafrRuleDuration.whileCause
                ? AppColors.success
                : null,
          ),
        ]),
      ],
    );

    final run = row.dryRun;
    final Widget status = run != null
        ? DryRunLine(run)
        : row.status == null
            ? const SizedBox.shrink()
            : SyncStatusLine(
                status: row.status!, textKey: RuleCard.statusKey(row.id));
    final reach = Text(
      sirenCount(row.outputs.length),
      style: TextStyle(color: context.textSecondary, fontSize: 13),
    );
    final test = OutlinedButton(
      key: RuleCard.testKey(row.id),
      onPressed: canTest ? onTest : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: context.textPrimary,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        textStyle: const TextStyle(fontSize: 13),
      ),
      child: const Text('Testar sem som'),
    );

    return Semantics(
      selected: selected,
      child: Container(
        key: RuleCard.cardKey(row.id),
        decoration: BoxDecoration(
          color: context.surfaceColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? AppColors.secondary
                : context.borderColor.withValues(alpha: 0.6),
            width: selected ? 2 : 1,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: onPick,
                    child: Opacity(
                        opacity: rule.enabled ? 1 : 0.6, child: sentence),
                  ),
                ),
                const SizedBox(width: 6),
                Semantics(
                  label: 'Regra ${row.number} ativa',
                  child: Switch(
                    key: RuleCard.switchKey(row.id),
                    value: rule.enabled,
                    onChanged: canEdit ? onToggle : null,
                    activeTrackColor: AppColors.success,
                  ),
                ),
              ],
            ),
            for (final f in row.faults)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.error_outline_rounded,
                        size: 16, color: AppColors.error),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(f,
                          style: const TextStyle(
                              color: AppColors.error, fontSize: 13)),
                    ),
                  ],
                ),
              ),
            Divider(
                height: 12, color: context.borderColor.withValues(alpha: 0.5)),
            LayoutBuilder(builder: (context, c) {
              if (c.maxWidth < 440) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    status,
                    const SizedBox(height: 6),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 6,
                      children: [reach, test],
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: status),
                  const SizedBox(width: 12),
                  reach,
                  const SizedBox(width: 12),
                  test,
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}

// ── Matriz ─────────────────────────────────────────────────────────────────

/// Rules × outputs: rows = what triggers, columns = who reacts; each cell
/// says the action (+ "· SE" when conditioned). Dashed = not on the Central
/// yet; grey = rule off. The last row counts the rules per output and flags
/// an output with none.
class RuleMatrix extends StatelessWidget {
  const RuleMatrix({
    super.key,
    required this.rows,
    required this.outputs,
    required this.zoneOf,
    required this.selectedId,
    required this.floorApplies,
    required this.onPick,
  });

  final List<RuleRow> rows;

  /// Every unit with a sounder: the columns.
  final List<TopologyNode> outputs;
  final String Function(TopologyNode) zoneOf;
  final int? selectedId;

  /// The Central runs no fire rule: every siren sounds on a fire alarm by
  /// the floor. False: a siren with no rule sounds on nothing.
  final bool floorApplies;
  final ValueChanged<int> onPick;

  static const _headWidth = 190.0;
  static const _cellWidth = 108.0;

  static ValueKey<String> cellKey(int ruleId, String mac) =>
      ValueKey('rule-cell-$ruleId-$mac');
  static ValueKey<String> countKey(String mac) =>
      ValueKey('rule-matrix-count-$mac');

  @override
  Widget build(BuildContext context) {
    final border =
        BorderSide(color: context.borderColor.withValues(alpha: 0.6));

    Widget cell(RuleRow r, TopologyNode out) {
      final hit = r.outputs.any((u) => u.mac == out.mac);
      if (!hit) {
        return Semantics(
          label: 'não reage',
          child: Text('—',
              style: TextStyle(
                  color: context.textSecondary.withValues(alpha: 0.5),
                  fontSize: 16)),
        );
      }
      final evac = r.action?.isEvacuation ?? false;
      final tint = evac ? AppColors.warning : AppColors.trouble;
      final off = !r.rule.enabled;
      final text = off
          ? 'desligada'
          : '${r.action?.shortName ?? 'ação apagada'}'
              '${r.rule.conditioned ? ' · SE' : ''}';
      final dashed = r.unconfirmed;
      final selected = r.id == selectedId;
      return Semantics(
        button: true,
        label: '${ruleCauseShort(r.rule)} em ${r.where}: '
            '${deviceDisplayName(out)}, $text'
            '${dashed ? ', ainda não está na Central' : ''}',
        excludeSemantics: true,
        child: _DashedBox(
          dashed: dashed && !selected,
          color: AppColors.warning,
          child: Material(
            key: RuleMatrix.cellKey(r.id, out.mac),
            color: off
                ? context.textSecondary.withValues(alpha: 0.14)
                : dashed
                    ? Colors.transparent
                    : tint.withValues(alpha: 0.18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: selected
                  ? const BorderSide(color: AppColors.secondary, width: 2)
                  : BorderSide.none,
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onPick(r.id),
              child: Container(
                constraints: const BoxConstraints(minHeight: 40),
                width: _cellWidth - 12,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: off
                        ? context.textSecondary
                        : Color.lerp(tint, context.textPrimary,
                            context.isDark ? 0.45 : 0.25),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget head(RuleRow r) {
      final String sub;
      var subColor = context.textSecondary;
      if (!r.rule.enabled) {
        sub = 'Regra ${r.number} · desligada';
      } else if (r.status?.phase == TableSyncPhase.sending) {
        sub = 'Regra ${r.number} · enviando…';
        subColor = AppColors.warning;
      } else if (r.dirty) {
        sub = 'Regra ${r.number} · não enviada';
        subColor = AppColors.warning;
      } else if (r.faults.isNotEmpty) {
        sub = 'Regra ${r.number} · com falha';
        subColor = AppColors.error;
      } else if (r.rule.cause.isUnit) {
        sub = 'Regra ${r.number} · vínculo direto';
      } else {
        sub = 'Regra ${r.number} · confirmada';
      }
      return InkWell(
        onTap: () => onPick(r.id),
        child: Opacity(
          opacity: r.rule.enabled ? 1 : 0.6,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                          color: _causeColor(r.rule), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${ruleCauseShort(r.rule)} · ${r.where}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.textPrimary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(sub, style: TextStyle(color: subColor, fontSize: 12)),
              ],
            ),
          ),
        ),
      );
    }

    int ruleCount(TopologyNode out) => rows
        .where((r) => r.rule.enabled && r.outputs.any((u) => u.mac == out.mac))
        .length;

    final table = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // The outputs.
        Container(
          decoration: BoxDecoration(border: Border(bottom: border)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const SizedBox(
                width: _headWidth,
                child: Padding(
                  padding: EdgeInsets.all(8),
                  child: RuleCaps('QUANDO…'),
                ),
              ),
              for (final out in outputs)
                SizedBox(
                  width: _cellWidth,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DeviceModelAvatar(node: out, size: 40),
                        const SizedBox(height: 2),
                        Text(
                          deviceDisplayName(out),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: context.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          zoneOf(out),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: context.textSecondary, fontSize: 11),
                        ),
                        if (SounderPill.of(out, compact: true) case final pill?)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: pill,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (final r in rows)
          Container(
            decoration: BoxDecoration(
              color: r.id == selectedId
                  ? AppColors.secondary.withValues(alpha: 0.07)
                  : null,
              border: Border(bottom: border),
            ),
            child: Row(
              children: [
                SizedBox(width: _headWidth, child: head(r)),
                for (final out in outputs)
                  SizedBox(
                    width: _cellWidth,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Center(child: cell(r, out)),
                    ),
                  ),
              ],
            ),
          ),
        Row(
          children: [
            SizedBox(
              width: _headWidth,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text('Acionada por',
                    style:
                        TextStyle(color: context.textSecondary, fontSize: 12)),
              ),
            ),
            for (final out in outputs)
              SizedBox(
                width: _cellWidth,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Builder(builder: (context) {
                    final n = ruleCount(out);
                    return Text(
                      n == 0
                          ? 'nenhuma regra'
                          : '$n ${n == 1 ? 'regra' : 'regras'}',
                      key: RuleMatrix.countKey(out.mac),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color:
                            n == 0 ? AppColors.warning : context.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    );
                  }),
                ),
              ),
          ],
        ),
      ],
    );

    Widget legend(Widget swatch, String text, {Color? color}) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            swatch,
            const SizedBox(width: 6),
            Flexible(
              child: Text(text,
                  style: TextStyle(
                      color: color ?? context.textSecondary, fontSize: 12)),
            ),
          ],
        );
    Widget box(Color c) => Container(
          width: 14,
          height: 14,
          decoration:
              BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
        );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.borderColor.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Linhas: o que dispara. Colunas: quem reage. Toque numa célula '
            'para editar a regra.',
            style: TextStyle(
                color: context.textSecondary, fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 10),
          if (outputs.isEmpty)
            Text(
              'Nenhuma sirene na instalação ainda: não há quem reaja.',
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: table,
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              legend(box(AppColors.warning.withValues(alpha: 0.30)),
                  'Evacuação (temporal-3)'),
              legend(box(AppColors.trouble.withValues(alpha: 0.30)),
                  'Alerta ou ação criada por você'),
              legend(
                  const _DashedBox(
                    dashed: true,
                    color: AppColors.warning,
                    child: SizedBox(width: 14, height: 14),
                  ),
                  'Ainda não está na Central'),
              legend(box(context.textSecondary.withValues(alpha: 0.25)),
                  'Regra desligada'),
              legend(
                const Icon(Icons.warning_amber_rounded,
                    size: 14, color: AppColors.warning),
                floorApplies
                    ? 'Sirene sem regra: só toca pelo piso de segurança '
                        '(nenhuma regra de incêndio ligada na Central)'
                    : 'Sirene sem regra: não toca em nenhum alarme enquanto '
                        'houver regra de incêndio ligada',
                color: AppColors.warning,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A dashed outline around [child] (the Matriz's "not on the Central yet").
/// Drawn once with straight dashes — never a per-frame path.
class _DashedBox extends StatelessWidget {
  const _DashedBox(
      {required this.dashed, required this.color, required this.child});

  final bool dashed;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => dashed
      ? CustomPaint(foregroundPainter: _DashPainter(color), child: child)
      : child;
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    const dash = 4.0;
    const gap = 3.0;
    void run(Offset from, Offset to) {
      final length = (to - from).distance;
      if (length <= 0) return;
      final dir = (to - from) / length;
      for (var d = 0.0; d < length; d += dash + gap) {
        final end = d + dash > length ? length : d + dash;
        canvas.drawLine(from + dir * d, from + dir * end, paint);
      }
    }

    const r = 4.0;
    run(const Offset(r, 0), Offset(size.width - r, 0));
    run(Offset(size.width, r), Offset(size.width, size.height - r));
    run(Offset(size.width - r, size.height), Offset(r, size.height));
    run(Offset(0, size.height - r), const Offset(0, r));
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

// ── Mapa ───────────────────────────────────────────────────────────────────

/// Who triggers whom, by zone: tap a unit to see the outputs it triggers
/// (lit with the action and the rule's number) and — when it has a sounder
/// — the units that trigger it. Only the rules that are switched on.
class RuleMap extends StatelessWidget {
  const RuleMap({
    super.key,
    required this.rows,
    required this.nodes,
    required this.units,
    required this.zones,
    required this.selectedMac,
    required this.floorApplies,
    required this.onPick,
  });

  final List<RuleRow> rows;
  final List<TopologyNode> nodes;
  final List<RuleUnit> units;
  final List<SafrLabel> zones;
  final String? selectedMac;
  final bool floorApplies;
  final ValueChanged<String> onPick;

  static ValueKey<String> tileKey(String mac) => ValueKey('rule-map-$mac');
  static const keyTitle = ValueKey('rule-map-title');

  @override
  Widget build(BuildContext context) {
    final live = [
      for (final r in rows)
        if (r.rule.enabled) r,
    ];
    RuleUnit? unitOf(String mac) {
      for (final u in units) {
        if (u.mac == mac) return u;
      }
      return null;
    }

    final shown = [
      for (final n in nodes)
        if (!n.retired) n,
    ];
    final sel = shown.where((n) => n.mac == selectedMac).firstOrNull ??
        shown.firstOrNull;
    final selUnit = sel == null ? null : unitOf(sel.mac);

    // What the picked unit triggers, and who triggers it.
    final triggers = <String, List<String>>{};
    final triggeredBy = <String, List<String>>{};
    if (selUnit != null) {
      for (final r in live) {
        final se = r.rule.conditioned ? ' · SE' : '';
        if (ruleCauseHits(r.rule, selUnit)) {
          for (final out in r.outputs) {
            (triggers[out.mac] ??= []).add(
                '${r.action?.shortName ?? 'ação apagada'} · R${r.number}$se');
          }
        }
        if (r.outputs.any((u) => u.mac == selUnit.mac)) {
          for (final u in units) {
            if (ruleCauseHits(r.rule, u)) {
              (triggeredBy[u.mac] ??= [])
                  .add('${ruleCauseShort(r.rule)} · R${r.number}$se');
            }
          }
        }
      }
    }

    Widget tile(TopologyNode n) {
      final picked = n.mac == sel?.mac;
      final out = triggers[n.mac];
      final cause = triggeredBy[n.mac];
      final lit = out != null || cause != null;
      final tint = out != null ? AppColors.warning : AppColors.error;
      final String badge;
      Color badgeColor = context.textSecondary;
      if (picked) {
        badge = 'selecionado';
        badgeColor = AppColors.secondary;
      } else if (lit) {
        badge = [
          if (out != null) 'aciona: ${out.join(' · ')}',
          if (cause != null) 'dispara: ${cause.join(' · ')}',
        ].join(' | ');
        badgeColor =
            Color.lerp(tint, context.textPrimary, context.isDark ? 0.4 : 0.2)!;
      } else {
        badge = n.hasSounder ? 'Sirene' : 'Detector';
      }
      final pill = SounderPill.of(n, compact: true);
      return Semantics(
        button: true,
        selected: picked,
        child: Opacity(
          opacity: picked || lit ? 1 : 0.5,
          child: Material(
            key: RuleMap.tileKey(n.mac),
            color: picked
                ? AppColors.secondary.withValues(alpha: 0.12)
                : lit
                    ? tint.withValues(alpha: 0.10)
                    : context.surfaceColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(
                color: picked
                    ? AppColors.secondary
                    : lit
                        ? tint
                        : context.borderColor.withValues(alpha: 0.6),
                width: picked ? 2 : 1,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onPick(n.mac),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    children: [
                      DeviceModelAvatar(node: n, size: 34),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              deviceDisplayName(n),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: context.textPrimary, fontSize: 13),
                            ),
                            Text(
                              badge,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: badgeColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (pill != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: pill,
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
        ),
      );
    }

    final groups = <(String, List<TopologyNode>)>[
      for (final z in zones)
        (
          z.name,
          [
            for (final n in shown)
              if (n.zoneId == z.id) n
          ]
        ),
      (
        'Sem zona',
        [
          for (final n in shown)
            if ((n.zoneId ?? 0) == 0 || !zones.any((z) => z.id == n.zoneId)) n
        ]
      ),
    ];

    final String title;
    final lines = <String>[];
    if (sel == null || selUnit == null) {
      title = 'Nenhum dispositivo na instalação ainda';
    } else {
      title = deviceDisplayName(sel);
      final nOut = triggers.length;
      // A unit that only reacts (a siren with no sensor) triggers nothing:
      // nothing to say about it.
      if (selUnit.canAlarm || selUnit.measures || nOut > 0) {
        lines.add(nOut == 0
            ? (floorApplies
                ? 'Não aciona nenhuma sirene por regra: num alarme de '
                    'incêndio vale o piso de segurança (todas tocam).'
                : 'Não aciona nenhuma sirene: nenhuma regra ligada cobre este '
                    'dispositivo.')
            : 'Aciona ${sirenCount(nOut)}, acesas abaixo com a ação e a regra '
                'de cada uma.');
      }
      if (selUnit.hasSounder) {
        final nIn = triggeredBy.length;
        lines.add(nIn == 0
            ? (floorApplies
                ? 'Nenhuma regra a aciona: só toca pelo piso de segurança.'
                : 'Nenhuma regra ligada a aciona: não toca em nenhum alarme.')
            : 'É acionada por $nIn '
                '${nIn == 1 ? 'dispositivo' : 'dispositivos'}, acesos abaixo.');
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: context.surfaceColor,
            borderRadius: BorderRadius.circular(10),
            border:
                Border.all(color: context.borderColor.withValues(alpha: 0.6)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (sel != null) ...[
                DeviceModelAvatar(node: sel, size: 40),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      key: RuleMap.keyTitle,
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    for (final l in lines)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(l,
                            style: TextStyle(
                                color: context.textSecondary,
                                fontSize: 13,
                                height: 1.4)),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Toque num dispositivo para ver o que ele aciona e '
                        'quem o aciona. Só as regras ligadas contam.',
                        style: TextStyle(
                            color: context.textSecondary, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(builder: (context, c) {
          const gap = 10.0;
          final twoZones = c.maxWidth >= 620;
          final zoneWidth = twoZones ? (c.maxWidth - gap) / 2 : c.maxWidth;
          final twoTiles = zoneWidth >= 420;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final g in groups)
                if (g.$2.isNotEmpty)
                  Container(
                    width: zoneWidth,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                    decoration: BoxDecoration(
                      color: context.bgColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                          color: context.borderColor.withValues(alpha: 0.6)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RuleCaps(g.$1.toUpperCase()),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final n in g.$2)
                              SizedBox(
                                // Inside the card's padding and border.
                                width: twoTiles
                                    ? (zoneWidth - 26 - 6) / 2 - 0.5
                                    : zoneWidth - 26,
                                child: tile(n),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
            ],
          );
        }),
      ],
    );
  }
}
