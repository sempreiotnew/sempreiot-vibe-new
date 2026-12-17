import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../../../shared/widgets/app_notice.dart';
import '../../application/cause_rules_provider.dart';
import '../../application/device_labels_provider.dart';
import '../../application/rule_live_provider.dart';
import '../../application/rules_view_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/rules/cause_rules.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import 'rule_editor.dart';
import 'rule_flow.dart';
import 'rule_machine.dart';
import 'rule_views.dart';
import 'rule_widgets.dart';
import 'table_send_sheet.dart';

/// The ways to look at the rules.
enum RulesView {
  frases('Frases'),
  mapa('Mapa'),
  fluxo('Fluxo de Regras'),

  /// The same rules as 3D machines, on trial beside [fluxo] (2026-12-16).
  fluxo3d('Fluxo 3D');

  const RulesView(this.label);
  final String label;

  /// A canvas: it takes the whole tab, and a rule tapped on it opens in
  /// Frases with the way back to it.
  bool get isCanvas => this == fluxo || this == fluxo3d;
}

/// Where a rule on show was opened from, when that was the canvas: "Back"
/// returns there.
enum _FlowOrigin { tab, fullScreen }

/// "O que acontece" (phase 4 brief §9.4, §9.13; protocol §14.3–§14.7): the
/// Central's rules as sentences, as a matrix, as a map and as a flow (who
/// triggers → the rule → the action → who acts), with the editor
/// beside them (in their place on a narrow screen). What is shown as
/// confirmed is the Central's own table, never what was typed; a rule typed
/// here is amber until its table comes back. Changing asks for the PIN
/// once; viewing and "Testar sem som" ask for nothing.
class RulesTab extends ConsumerStatefulWidget {
  const RulesTab({
    super.key,
    this.initialView = RulesView.frases,
    this.initialRuleId,
  });

  final RulesView initialView;

  /// The rule to open in the editor when the tab is built (a line of
  /// Eventos led here); ignored when the Central does not hold it.
  final int? initialRuleId;

  static const keyAdd = ValueKey('rules-add');
  static const keyBlocked = ValueKey('rules-blocked');
  static const keyWarningNow = ValueKey('rules-warning-now');
  static const keyTemplateGeneral = ValueKey('rules-template-general');
  static const keyTemplateZones = ValueKey('rules-template-zones');
  static const keySaveAll = ValueKey('rules-save-all');
  static const keyBack = ValueKey('rules-back');
  static const keyUnknown = ValueKey('rules-unknown');
  static ValueKey<String> viewKey(RulesView v) =>
      ValueKey('rules-view-${v.name}');

  /// An open rule's editor sits beside the list from this width; it takes
  /// the list's place under it. "Fluxo de Regras" has no editor beside it at any
  /// width: the canvas takes the whole tab.
  static const twoPaneWidth = 1000.0;

  @override
  ConsumerState<RulesTab> createState() => _RulesTabState();
}

class _RulesTabState extends ConsumerState<RulesTab>
    with ConfigEditing<RulesTab> {
  late RulesView _view = widget.initialView;

  /// The rule asked for from outside, while nothing else was picked here.
  late final int? _asked = switch (widget.initialRuleId) {
    final id? when ref.read(ruleTableProvider).byId(id) != null => id,
    _ => null,
  };

  /// A rule is open in the editor. Until one is tapped the list has the
  /// whole width, so that a tap is always seen to open something.
  late bool _editing = _asked != null;
  String? _mapSel;
  bool _busy = false;

  /// The canvas the rule on show was tapped on; null = it was opened from
  /// Frases, and Back leaves the screen as always.
  _FlowOrigin? _origin;

  /// Which of the two canvases that was.
  RulesView _canvas = RulesView.fluxo;

  static const _what = 'as regras';

  Map<int, SafrRule> get _drafts => ref.read(ruleDraftsProvider);

  void _putDraft(SafrRule r) {
    final stored = ref.read(ruleTableProvider).byId(r.id);
    final next = {..._drafts};
    if (stored == r) {
      next.remove(r.id);
    } else {
      next[r.id] = r;
    }
    ref.read(ruleDraftsProvider.notifier).state = next;
  }

  void _dropDraft(int id) =>
      ref.read(ruleDraftsProvider.notifier).state = {..._drafts}..remove(id);

  void _pick(int id) {
    ref.read(ruleSelectionProvider.notifier).state = id;
    setState(() {
      _editing = true;
      // Picked on the list: the way back is the list's again.
      _origin = null;
    });
  }

  /// A rule tapped on "Fluxo de Regras" opens where rules are edited:
  /// Frases, with it picked. Back returns to that canvas.
  void _openFromFlow(int id, {_FlowOrigin origin = _FlowOrigin.tab}) {
    final from = _view;
    _pick(id);
    setState(() {
      if (from.isCanvas) _canvas = from;
      _view = RulesView.frases;
      _origin = origin;
    });
  }

  /// Back — the app bar's, the system's or "Voltar ao fluxo" — from a rule
  /// opened on the canvas: the canvas again, full screen if it was.
  void _backToFlow() {
    final origin = _origin;
    setState(() {
      _view = _canvas;
      _editing = false;
      _origin = null;
    });
    if (origin == _FlowOrigin.fullScreen) _openFlowFullScreen();
  }

  /// A finger on the canvas holds the page and the tabs still. Said after
  /// the pointer event is done: the canvas may be going away under it.
  void _canvasTouch(bool down) => Future.microtask(() {
        if (!mounted) return;
        ref.read(ruleCanvasTouchProvider.notifier).state = down;
      });

  /// The canvas alone on the whole screen; a rule tapped there comes back
  /// as the route's result and opens here.
  Future<void> _openFlowFullScreen() async {
    final id = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) =>
            RuleFlowFullScreen(machines: _view == RulesView.fluxo3d),
      ),
    );
    if (id != null && mounted) {
      _openFromFlow(id, origin: _FlowOrigin.fullScreen);
    }
  }

  int get _room =>
      safrRuleCap -
      {...ref.read(ruleTableProvider).rules.map((r) => r.id), ..._drafts.keys}
          .length;

  void _add(List<SafrRule> Function(int firstId) make) {
    if (_room <= 0) {
      notice(
          'A Central guarda até $safrRuleCap regras.', AppNoticeKind.warning);
      return;
    }
    final rules = make(ref.read(ruleTableProvider).nextId(_drafts.keys))
        .take(_room)
        .toList();
    if (rules.isEmpty) {
      notice(
          'Nenhuma zona tem sirene ainda: escolha as zonas das sirenes na '
          'aba Zonas.',
          AppNoticeKind.info);
      return;
    }
    ref.read(ruleDraftsProvider.notifier).state = {
      ..._drafts,
      for (final r in rules) r.id: r,
    };
    ref.read(ruleSelectionProvider.notifier).state = rules.first.id;
    setState(() {
      _view = RulesView.frases;
      _origin = null;
      // One new rule opens in the editor; several are read first.
      _editing = rules.length == 1;
    });
  }

  static const _sheetNote =
      'As regras ficam guardadas na Central, que as executa. Nada é enviado '
      'aos dispositivos.';

  /// Sends, and shows the sheet of the limits' saves: one check when the
  /// Central took a rule, two when its table came back holding it. All
  /// confirmed: the sheet closes and the notice says so. A failure is said
  /// in the sheet, with "Tentar de novo".
  Future<void> _sendRules(List<RuleRow> rows) async {
    if (rows.isEmpty) return;
    final role = await editorRole(_what);
    if (role == null || !mounted) return;
    setState(() => _busy = true);
    final one = rows.length == 1;
    final allConfirmed = await showTableSendSheet(
      context,
      title: one ? 'Enviando a regra' : 'Enviando ${rows.length} regras',
      note: _sheetNote,
      saves: ruleSaveProvider,
      items: [
        for (final row in rows)
          TableSendItem(
            id: row.id,
            title: row.oneLine,
            send: () =>
                ref.read(ruleSaveProvider.notifier).save(row.rule, role),
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (allConfirmed) {
      notice(
        one
            ? 'Regra confirmada pela Central.'
            : '${rows.length} regras confirmadas pela Central.',
        AppNoticeKind.success,
      );
    }
  }

  Future<void> _save(RuleRow row) async {
    final problem = row.rule.problem;
    if (problem != null) {
      notice('Falta: $problem.', AppNoticeKind.warning);
      return;
    }
    await _sendRules([row]);
  }

  Future<void> _saveAll(List<RuleRow> rows) => _sendRules([
        for (final row in rows)
          if (row.dirty && row.rule.isValid) row,
      ]);

  /// The switch sends at once — the rule as the Central holds it, with
  /// only the switch changed; anything else typed here stays unsent.
  Future<void> _toggle(RuleRow row, bool on) async {
    final stored = row.stored;
    if (stored == null) {
      _putDraft(row.rule.copyWith(enabled: on));
      return;
    }
    final role = await editorRole(_what);
    if (role == null || !mounted) return;
    _putDraft(row.rule.copyWith(enabled: on));
    setState(() => _busy = true);
    final confirmed = await showTableSendSheet(
      context,
      title: on ? 'Ligando a regra' : 'Desligando a regra',
      note: _sheetNote,
      saves: ruleSaveProvider,
      items: [
        TableSendItem(
          id: row.id,
          title: row.oneLine,
          send: () => ref
              .read(ruleSaveProvider.notifier)
              .save(stored.copyWith(enabled: on), role),
        ),
      ],
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (confirmed) {
      notice(
        on
            ? 'Regra ligada: confirmado pela Central.'
            : 'Regra desligada: confirmado pela Central.',
        AppNoticeKind.success,
      );
    }
  }

  Future<void> _delete(RuleRow row) async {
    if (row.stored == null) {
      _dropDraft(row.id);
      setState(() => _editing = false);
      return;
    }
    final role = await editorRole(_what);
    if (role == null || !mounted) return;
    setState(() => _busy = true);
    final gone = await showTableSendSheet(
      context,
      title: 'Apagando a regra',
      note: _sheetNote,
      saves: ruleSaveProvider,
      items: [
        TableSendItem(
          id: row.id,
          title: row.oneLine,
          deleting: true,
          send: () async {
            final r =
                await ref.read(ruleSaveProvider.notifier).remove(row.id, role);
            if (r.ok && mounted) {
              _dropDraft(row.id);
              setState(() => _editing = false);
            }
            return r;
          },
        ),
      ],
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (gone) notice('Regra apagada da Central.', AppNoticeKind.success);
  }

  /// §14.7 dry run: the outputs the tablet resolved blink; nothing sounds.
  void _test(RuleRow row) {
    ref
        .read(dryRunProvider.notifier)
        .run('rule:${row.id}', [for (final u in row.outputs) u.mac]);
  }

  @override
  Widget build(BuildContext context) {
    // What the Central now holds exactly as typed is no longer a draft.
    ref.listen<RuleTable>(ruleTableProvider, (_, table) {
      final drafts = ref.read(ruleDraftsProvider);
      final kept = {
        for (final e in drafts.entries)
          if (table.byId(e.key) != e.value) e.key: e.value,
      };
      if (kept.length != drafts.length) {
        ref.read(ruleDraftsProvider.notifier).state = kept;
      }
    });

    final table = ref.watch(ruleTableProvider);
    final blocked = ref.watch(configWriteBlockProvider);
    final warningNow = ref.watch(limitWarningNowProvider);
    if (!table.known) {
      return RuleTableLoading(
        key: RulesTab.keyUnknown,
        what: 'as regras',
        blocked: ref.watch(configLinkDownProvider),
      );
    }

    final rows = ref.watch(ruleRowsProvider);
    final actions = ref.watch(actionTableProvider);
    final nodes = ref.watch(ruleNodesProvider);
    final units = ref.watch(ruleUnitsProvider);
    final zones = ref.watch(labelIndexProvider).of(SafrLabelKind.zone);
    final selId = ref.watch(ruleSelectionProvider) ?? _asked;
    final sel =
        rows.where((r) => r.id == selId).firstOrNull ?? rows.firstOrNull;
    final floorApplies = !table.hasEnabledFireRule;
    final canEdit = blocked == null && !_busy;
    final linkUp = blocked == null;

    TopologyNode? nodeOf(String? mac) =>
        nodes.where((n) => n.mac == mac).firstOrNull;

    final Widget view = switch (_view) {
      RulesView.frases => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Nenhuma regra ainda. Comece de um modelo ou toque em '
                  '"Nova regra".',
                  style: TextStyle(color: context.textSecondary, fontSize: 14),
                ),
              ),
            for (final r in rows) ...[
              RuleCard(
                row: r,
                selected: _editing && r.id == sel?.id,
                causeNode:
                    r.rule.cause.isUnit ? nodeOf(r.rule.cause.mac) : null,
                canEdit: canEdit,
                canTest: linkUp,
                onPick: () => _pick(r.id),
                onToggle: (on) => _toggle(r, on),
                onTest: () => _test(r),
              ),
              const SizedBox(height: 10),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: context.borderColor.withValues(alpha: 0.5)),
              ),
              child: Text(
                'Em breve · módulo I/O: destravar portas e acionar relés '
                'pelas mesmas regras.',
                style: TextStyle(
                  color: context.textSecondary,
                  fontSize: 13,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: RulesTab.keyAdd,
              onPressed: canEdit ? () => _add((id) => [newRule(id)]) : null,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Nova regra'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.secondary,
                side: const BorderSide(color: AppColors.secondary),
                minimumSize: const Size(0, 52),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                textStyle:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      RulesView.mapa => RuleMap(
          rows: rows,
          nodes: nodes,
          units: units,
          zones: zones,
          selectedMac: _mapSel,
          floorApplies: floorApplies,
          onPick: (mac) => setState(() => _mapSel = mac),
        ),
      RulesView.fluxo => RuleFlowCanvas(
          rows: rows,
          nodes: nodes,
          units: units,
          zones: zones,
          onPick: _openFromFlow,
          onFullScreen: _openFlowFullScreen,
          tree: ref.watch(ruleFlowTreeProvider),
          onTree: (v) => ref.read(ruleFlowTreeProvider.notifier).state = v,
          paused: ref.watch(ruleFlowPausedProvider),
          onPaused: (v) => ref.read(ruleFlowPausedProvider.notifier).state = v,
          live: ref.watch(ruleLiveProvider),
          linkDown: ref.watch(configLinkDownProvider) != null,
          onTouch: _canvasTouch,
          // Most of the screen, whatever its shape; on a tall one, all that
          // the bars, the switch and the canvas's own toolbar leave.
          maxHeight: math.max(MediaQuery.sizeOf(context).height * 0.7,
              MediaQuery.sizeOf(context).height - 340),
        ),
      RulesView.fluxo3d => RuleMachineCanvas(
          rows: rows,
          nodes: nodes,
          units: units,
          zones: zones,
          onPick: _openFromFlow,
          onFullScreen: _openFlowFullScreen,
          paused: ref.watch(ruleFlowPausedProvider),
          onPaused: (v) => ref.read(ruleFlowPausedProvider.notifier).state = v,
          live: ref.watch(ruleLiveProvider),
          linkDown: ref.watch(configLinkDownProvider) != null,
          onTouch: _canvasTouch,
          maxHeight: math.max(MediaQuery.sizeOf(context).height * 0.7,
              MediaQuery.sizeOf(context).height - 300),
        ),
    };

    final active = rows.where((r) => r.rule.enabled).length;
    final dirty = rows.where((r) => r.dirty && r.rule.isValid).length;

    final viewSwitch = _ViewSwitch(
      view: _view,
      onChanged: (v) => setState(() {
        _view = v;
        _origin = null;
      }),
    );

    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            viewSwitch,
            Text('Começar de um modelo:',
                style: TextStyle(color: context.textSecondary, fontSize: 13)),
            RuleChoice(
              key: RulesTab.keyTemplateGeneral,
              label: 'Evacuação geral',
              selected: false,
              onTap: canEdit ? () => _add((id) => [templateGeneral(id)]) : null,
            ),
            RuleChoice(
              key: RulesTab.keyTemplateZones,
              label: 'Cada zona toca as suas sirenes',
              selected: false,
              onTap: canEdit
                  ? () => _add((id) =>
                      templatePerZone(id, [for (final z in zones) z.id], units))
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (blocked != null) ...[
          RuleNote(
            key: RulesTab.keyBlocked,
            icon: Icons.lock_outline_rounded,
            color: AppColors.trouble,
            child: Text(blocked),
          ),
          const SizedBox(height: 12),
        ] else if (warningNow.isNotEmpty &&
            rows.any((r) => r.rule.causeEvent == SafrRuleCause.limit)) ...[
          RuleNote(
            key: RulesTab.keyWarningNow,
            icon: Icons.info_outline_rounded,
            color: AppColors.info,
            child: Text(
              'Há um aviso de limite ativo agora '
              '(${warningNow.take(3).join(', ')}'
              '${warningNow.length > 3 ? '…' : ''}). Uma regra salva ou '
              'ligada agora passa a valer já, também para esse aviso.',
            ),
          ),
          const SizedBox(height: 12),
        ],
        view,
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '$active ${active == 1 ? 'regra ativa' : 'regras ativas'} · a '
              'Central guarda até $safrRuleCap',
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            ),
            if (dirty > 0)
              FilledButton(
                key: RulesTab.keySaveAll,
                onPressed: canEdit ? () => _saveAll(rows) : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.secondary,
                  foregroundColor: AppColors.backgroundDark,
                  minimumSize: const Size(0, 44),
                  textStyle: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700),
                ),
                child: const Text('Salvar tudo na Central'),
              ),
          ],
        ),
      ],
    );

    final Widget editor = sel == null
        ? Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: context.surfaceColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'Escolha uma regra para editar, ou crie uma.',
              style: TextStyle(color: context.textSecondary, fontSize: 14),
            ),
          )
        : RuleEditor(
            row: sel,
            zones: zones,
            nodes: nodes,
            units: units,
            actions: actions.all,
            blocked: blocked,
            busy: _busy,
            onChanged: _putDraft,
            onSave: () => _save(sel),
            onTest: () => _test(sel),
            onDelete: () => _delete(sel),
          );

    final layout = LayoutBuilder(builder: (context, c) {
      // A canvas has the whole tab, at any width: the canvas and
      // the switch, nothing else (2026-12-16).
      if (_view.isCanvas) {
        return SingleChildScrollView(
          physics: ref.watch(ruleCanvasTouchProvider)
              ? const NeverScrollableScrollPhysics()
              : null,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(alignment: Alignment.centerLeft, child: viewSwitch),
              const SizedBox(height: 12),
              view,
            ],
          ),
        );
      }
      final open = _editing && sel != null;
      final back = RuleBackBar(
        key: RulesTab.keyBack,
        label: _origin == null ? 'Voltar às regras' : 'Voltar ao fluxo',
        onBack: _origin == null
            ? () => setState(() => _editing = false)
            : _backToFlow,
      );
      if (open && c.maxWidth >= RulesTab.twoPaneWidth) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 24),
                child: list,
              ),
            ),
            SizedBox(
              width: c.maxWidth >= 1200 ? 420 : 380,
              child: SingleChildScrollView(
                // Another rule starts from its top.
                key: ValueKey('rule-pane-${sel.id}'),
                padding: const EdgeInsets.fromLTRB(8, 4, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [back, editor],
                ),
              ),
            ),
          ],
        );
      }
      // Narrow: the editor takes the list's place, with the way back.
      if (open) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              back,
              editor,
            ],
          ),
        );
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: list,
      );
    });

    // Only a rule opened on the canvas holds Back, to return there.
    return PopScope(
      canPop: _origin == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _origin != null) _backToFlow();
      },
      child: layout,
    );
  }
}

/// Frases · Mapa · Fluxo de Regras · Fluxo 3D.
class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({required this.view, required this.onChanged});

  final RulesView view;
  final ValueChanged<RulesView> onChanged;

  @override
  Widget build(BuildContext context) {
    // Scaled down rather than cut on the narrowest phone with a large font.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: context.surfaceColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.borderColor.withValues(alpha: 0.6)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final v in RulesView.values)
              Semantics(
                button: true,
                selected: v == view,
                child: Material(
                  key: RulesTab.viewKey(v),
                  color: v == view
                      ? context.textSecondary.withValues(alpha: 0.18)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(7),
                    onTap: () => onChanged(v),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 40),
                      alignment: Alignment.center,
                      // Four of them: closer together on a phone.
                      padding: EdgeInsets.symmetric(
                          horizontal:
                              MediaQuery.sizeOf(context).width < 480 ? 9 : 16),
                      child: Text(
                        v.label,
                        style: TextStyle(
                          color: v == view
                              ? context.textPrimary
                              : context.textSecondary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "Fluxo de Regras" in full screen: the canvas and nothing else, over the
/// same live rows as the tab. Its button leaves; a tap on a rule leaves
/// with that rule, which the tab opens.
class RuleFlowFullScreen extends ConsumerWidget {
  const RuleFlowFullScreen({super.key, this.machines = false});

  /// "Fluxo 3D" instead of "Fluxo de Regras".
  final bool machines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: context.bgColor,
      body: SafeArea(
        child: machines
            ? _machines(context, ref)
            : RuleFlowCanvas(
                fullScreen: true,
                rows: ref.watch(ruleRowsProvider),
                nodes: ref.watch(ruleNodesProvider),
                units: ref.watch(ruleUnitsProvider),
                zones: ref.watch(labelIndexProvider).of(SafrLabelKind.zone),
                onPick: (id) => Navigator.of(context).pop(id),
                onFullScreen: () => Navigator.of(context).pop(),
                tree: ref.watch(ruleFlowTreeProvider),
                onTree: (v) =>
                    ref.read(ruleFlowTreeProvider.notifier).state = v,
                paused: ref.watch(ruleFlowPausedProvider),
                onPaused: (v) =>
                    ref.read(ruleFlowPausedProvider.notifier).state = v,
                live: ref.watch(ruleLiveProvider),
                linkDown: ref.watch(configLinkDownProvider) != null,
              ),
      ),
    );
  }

  Widget _machines(BuildContext context, WidgetRef ref) => RuleMachineCanvas(
        fullScreen: true,
        rows: ref.watch(ruleRowsProvider),
        nodes: ref.watch(ruleNodesProvider),
        units: ref.watch(ruleUnitsProvider),
        zones: ref.watch(labelIndexProvider).of(SafrLabelKind.zone),
        onPick: (id) => Navigator.of(context).pop(id),
        onFullScreen: () => Navigator.of(context).pop(),
        paused: ref.watch(ruleFlowPausedProvider),
        onPaused: (v) => ref.read(ruleFlowPausedProvider.notifier).state = v,
        live: ref.watch(ruleLiveProvider),
        linkDown: ref.watch(configLinkDownProvider) != null,
      );
}
