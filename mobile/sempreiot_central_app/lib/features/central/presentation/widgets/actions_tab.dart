import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../../../shared/widgets/app_notice.dart';
import '../../application/cause_rules_provider.dart';
import '../../application/rules_view_provider.dart';
import '../../domain/rules/cause_rules.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import 'rule_widgets.dart';
import 'table_send_sheet.dart';

/// "Ações" (phase 4 brief §9.3, §9.4; protocol §14.11): the two actions of
/// the system, locked, and the user's own — a name for something a siren
/// already knows how to do. What is shown as confirmed is the Central's
/// table; an action typed here is amber until that table comes back.
/// Changing asks for the PIN once; viewing asks for nothing.
class ActionsTab extends ConsumerStatefulWidget {
  const ActionsTab({super.key});

  static const keyAdd = ValueKey('actions-add');
  static const keySave = ValueKey('action-save');
  static const keyDelete = ValueKey('action-delete');
  static const keyTest = ValueKey('action-test');
  static const keyName = ValueKey('action-name');
  static const keyStatus = ValueKey('action-status-text');
  static const keyDeleteHint = ValueKey('action-delete-hint');
  static const keyBack = ValueKey('actions-back');
  static const keyUnknown = ValueKey('actions-unknown');
  static ValueKey<String> itemKey(int id) => ValueKey('action-item-$id');
  static ValueKey<String> soundKey(SafrSoundMode m) =>
      ValueKey('action-sound-${m.name}');
  static ValueKey<String> durationKey(int s) => ValueKey('action-duration-$s');

  /// Two panes from this width; the editor takes the list's place under it.
  static const twoPaneWidth = 720.0;

  @override
  ConsumerState<ActionsTab> createState() => _ActionsTabState();
}

class _ActionsTabState extends ConsumerState<ActionsTab>
    with ConfigEditing<ActionsTab> {
  bool _editing = false;
  bool _busy = false;

  static const _what = 'as ações';

  Map<int, SafrAction> get _drafts => ref.read(actionDraftsProvider);

  void _putDraft(SafrAction a) {
    final stored = ref.read(actionTableProvider).user(a.id);
    final next = {..._drafts};
    if (stored == a) {
      next.remove(a.id);
    } else {
      next[a.id] = a;
    }
    ref.read(actionDraftsProvider.notifier).state = next;
  }

  void _dropDraft(int id) =>
      ref.read(actionDraftsProvider.notifier).state = {..._drafts}..remove(id);

  void _pick(int id) {
    ref.read(actionSelectionProvider.notifier).state = id;
    setState(() => _editing = true);
  }

  void _add() {
    final table = ref.read(actionTableProvider);
    final count = {...table.actions.map((a) => a.id), ..._drafts.keys}.length;
    if (count >= safrActionCap) {
      notice('A Central guarda até $safrActionCap ações criadas por você.',
          AppNoticeKind.warning);
      return;
    }
    final a = newAction(table.nextId(_drafts.keys));
    _putDraft(a);
    _pick(a.id);
  }

  Future<void> _save(ActionRow row) async {
    final action = row.user;
    if (action == null) return;
    final problem = action.problem;
    if (problem != null) {
      notice('Falta: $problem.', AppNoticeKind.warning);
      return;
    }
    final role = await editorRole(_what);
    if (role == null || !mounted) return;
    setState(() => _busy = true);
    final confirmed = await showTableSendSheet(
      context,
      title: 'Enviando a ação',
      note: _sheetNote,
      icon: Icons.campaign_outlined,
      saves: actionSaveProvider,
      items: [
        TableSendItem(
          id: action.id,
          title: action.name,
          send: () => ref.read(actionSaveProvider.notifier).save(action, role),
        ),
      ],
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (confirmed) {
      notice('Ação confirmada pela Central.', AppNoticeKind.success);
    }
  }

  static const _sheetNote =
      'As ações ficam guardadas na Central. Nada é enviado aos dispositivos.';

  Future<void> _delete(ActionRow row) async {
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
      title: 'Apagando a ação',
      note: _sheetNote,
      icon: Icons.campaign_outlined,
      saves: actionSaveProvider,
      items: [
        TableSendItem(
          id: row.id,
          title: row.spec.name,
          deleting: true,
          send: () async {
            final r = await ref
                .read(actionSaveProvider.notifier)
                .remove(row.id, role);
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
    if (gone) notice('Ação apagada da Central.', AppNoticeKind.success);
  }

  /// "Testar sem som": every siren of the installation blinks (IDENTIFY);
  /// nothing sounds. An action is not tied to one siren — the rules say
  /// where it plays.
  void _test(ActionRow row) {
    ref.read(dryRunProvider.notifier).run('action:${row.id}', [
      for (final u in ref.read(ruleUnitsProvider))
        if (u.hasSounder && !u.retired) u.mac,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    // What the Central now holds exactly as typed is no longer a draft.
    ref.listen<ActionTable>(actionTableProvider, (_, table) {
      final drafts = ref.read(actionDraftsProvider);
      final kept = {
        for (final e in drafts.entries)
          if (table.user(e.key) != e.value) e.key: e.value,
      };
      if (kept.length != drafts.length) {
        ref.read(actionDraftsProvider.notifier).state = kept;
      }
    });

    final table = ref.watch(actionTableProvider);
    final blocked = ref.watch(configWriteBlockProvider);
    if (!table.known) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: RuleNote(
          key: ActionsTab.keyUnknown,
          icon: Icons.system_update_alt_rounded,
          color: AppColors.trouble,
          child: Text(blocked ?? rulesNeedFirmwareText),
        ),
      );
    }

    final rows = ref.watch(actionRowsProvider);
    final selId = ref.watch(actionSelectionProvider);
    final sel = rows.where((r) => r.id == selId).firstOrNull ??
        rows.where((r) => !r.spec.builtin).firstOrNull ??
        rows.first;
    final canEdit = blocked == null && !_busy;

    final list = _ActionList(
      rows: rows,
      selectedId: sel.id,
      onPick: _pick,
      onAdd: canEdit ? _add : null,
    );
    final editor = _ActionEditor(
      key: ValueKey('action-editor-${sel.id}'),
      row: sel,
      blocked: blocked,
      canEdit: canEdit,
      canTest: blocked == null,
      onChanged: _putDraft,
      onSave: () => _save(sel),
      onDelete: () => _delete(sel),
      onTest: () => _test(sel),
    );

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= ActionsTab.twoPaneWidth) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: c.maxWidth >= 1100 ? 340 : 290,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 24),
                child: list,
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 16, 16, 24),
                child: editor,
              ),
            ),
          ],
        );
      }
      if (_editing) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RuleBackBar(
                key: ActionsTab.keyBack,
                label: 'Voltar às ações',
                onBack: () => setState(() => _editing = false),
              ),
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
  }
}

/// DO SISTEMA (locked) and CRIADAS POR VOCÊ.
class _ActionList extends StatelessWidget {
  const _ActionList({
    required this.rows,
    required this.selectedId,
    required this.onPick,
    required this.onAdd,
  });

  final List<ActionRow> rows;
  final int selectedId;
  final ValueChanged<int> onPick;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    Widget item(ActionRow r) {
      final selected = r.id == selectedId;
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            key: ActionsTab.itemKey(r.id),
            color: selected
                ? AppColors.secondary.withValues(alpha: 0.10)
                : context.bgColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color: selected
                    ? AppColors.secondary
                    : context.borderColor.withValues(alpha: 0.6),
                width: selected ? 2 : 1,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onPick(r.id),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              r.spec.name.isEmpty ? 'Sem nome' : r.spec.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              r.dirty
                                  ? '${r.spec.summary} · não salva'
                                  : r.spec.summary,
                              style: TextStyle(
                                color: r.dirty
                                    ? AppColors.warning
                                    : context.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (r.spec.builtin)
                        Icon(Icons.lock_outline_rounded,
                            size: 16, color: context.textSecondary),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final user = [
      for (final r in rows)
        if (!r.spec.builtin) r
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                'Ações',
                style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              OutlinedButton.icon(
                key: ActionsTab.keyAdd,
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Nova ação'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.secondary,
                  side: const BorderSide(color: AppColors.secondary),
                  minimumSize: const Size(0, 40),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Uma ação é um nome para algo que o dispositivo já sabe fazer. '
            'Você monta com as peças do editor e usa nas regras de "O que '
            'acontece".',
            style: TextStyle(
                color: context.textSecondary, fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 14),
          const RuleCaps('DO SISTEMA'),
          const SizedBox(height: 8),
          for (final r in rows)
            if (r.spec.builtin) item(r),
          const SizedBox(height: 8),
          const RuleCaps('CRIADAS POR VOCÊ'),
          const SizedBox(height: 8),
          if (user.isEmpty)
            Text(
              'Nenhuma ainda. Toque em "Nova ação".',
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            ),
          for (final r in user) item(r),
          const SizedBox(height: 4),
          Text(
            '${user.length} de $safrActionCap · guardadas na Central',
            style: TextStyle(color: context.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// No more than 32 bytes of UTF-8 (the Central's name field, §14.11).
class _NameBytesFormatter extends TextInputFormatter {
  const _NameBytesFormatter();

  @override
  TextEditingValue formatEditUpdate(
          TextEditingValue oldValue, TextEditingValue newValue) =>
      utf8.encode(newValue.text).length > safrActionNameMaxLen
          ? oldValue
          : newValue;
}

class _ActionEditor extends StatelessWidget {
  const _ActionEditor({
    super.key,
    required this.row,
    required this.blocked,
    required this.canEdit,
    required this.canTest,
    required this.onChanged,
    required this.onSave,
    required this.onDelete,
    required this.onTest,
  });

  final ActionRow row;
  final String? blocked;
  final bool canEdit;
  final bool canTest;
  final ValueChanged<SafrAction> onChanged;
  final VoidCallback onSave;
  final VoidCallback onDelete;
  final VoidCallback onTest;

  static const _sounds = [
    (
      SafrSoundMode.evacuate,
      'Padrão temporal-3 da norma. Reservado ao incêndio: só a ação do '
          'sistema usa.'
    ),
    (SafrSoundMode.alert, 'Som contínuo, para avisos que não são incêndio.'),
    (SafrSoundMode.chirp, 'Bipes espaçados, para testes e lembretes.'),
  ];

  @override
  Widget build(BuildContext context) {
    final spec = row.spec;
    final user = row.user;
    final builtin = spec.builtin;
    final edit = canEdit && user != null;
    final label = TextStyle(color: context.textSecondary, fontSize: 13);
    final used = row.usedBy.length;
    final cantDelete = row.usedOnCentral > 0;

    Widget sound(SafrSoundMode mode, String desc) {
      final on = spec.mode == mode;
      final offered = edit && mode != SafrSoundMode.evacuate;
      return Semantics(
        inMutuallyExclusiveGroup: true,
        checked: on,
        enabled: offered,
        child: Opacity(
          opacity: !offered && !on ? 0.5 : 1,
          child: Material(
            key: ActionsTab.soundKey(mode),
            color: on
                ? AppColors.secondary.withValues(alpha: 0.10)
                : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(
                color: on ? AppColors.secondary : context.borderColor,
                width: on ? 2 : 1,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: offered
                  ? () => onChanged(user.copyWith(mode: mode.wire))
                  : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          on
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 20,
                          color:
                              on ? AppColors.secondary : context.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            soundName(mode),
                            style: TextStyle(
                              color: context.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(desc,
                        style: TextStyle(
                            color: context.textSecondary,
                            fontSize: 12,
                            height: 1.4)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final run = row.dryRun;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (blocked != null) ...[
            RuleNote(
              icon: Icons.lock_outline_rounded,
              color: AppColors.trouble,
              child: Text(blocked!),
            ),
            const SizedBox(height: 14),
          ],
          if (builtin) ...[
            RuleNote(
              icon: Icons.lock_rounded,
              color: context.textSecondary,
              child: Text(spec.isEvacuation
                  ? 'Ação do sistema: o som de evacuação é definido pela '
                      'norma. Não pode ser alterada nem apagada.'
                  : 'Ação do sistema: não pode ser alterada nem apagada. '
                      'Para outro tempo ou som, crie uma ação nova.'),
            ),
            const SizedBox(height: 14),
          ],
          Text('Nome da ação', style: label),
          const SizedBox(height: 6),
          TextFormField(
            key: ActionsTab.keyName,
            initialValue: spec.name,
            readOnly: !edit,
            maxLines: 1,
            inputFormatters: const [_NameBytesFormatter()],
            onChanged:
                edit ? (v) => onChanged(user.copyWith(name: v.trim())) : null,
            style: TextStyle(color: context.textPrimary, fontSize: 17),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: context.bgColor,
              helperText: builtin ? null : 'Até 32 letras.',
              helperStyle:
                  TextStyle(color: context.textSecondary, fontSize: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: context.borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: context.borderColor),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Em qual dispositivo', style: label),
          const SizedBox(height: 8),
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              RuleChoice(label: 'Sirene', selected: true),
              RuleChoice(
                label: 'Saída do módulo I/O · em breve',
                selected: false,
                dashed: true,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Som', style: label),
          const SizedBox(height: 8),
          LayoutBuilder(builder: (context, c) {
            if (c.maxWidth < 520) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final s in _sounds) ...[
                    sound(s.$1, s.$2),
                    const SizedBox(height: 8),
                  ],
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < _sounds.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: sound(_sounds[i].$1, _sounds[i].$2)),
                  ],
                ],
              ),
            );
          }),
          const SizedBox(height: 16),
          Text('Por quanto tempo', style: label),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s
                  in {...actionDurationChoices, spec.durationS}.toList()
                    ..sort())
                RuleChoice(
                  key: ActionsTab.durationKey(s),
                  label: actionDurationName(s),
                  selected: spec.durationS == s,
                  onTap: edit
                      ? () => onChanged(user.copyWith(durationS: s))
                      : null,
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text('SILENCIAR e RESET param qualquer ação, sempre.',
              style: TextStyle(color: context.textSecondary, fontSize: 12)),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border:
                  Border.all(color: context.borderColor.withValues(alpha: 0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Mais tarde (depende da norma ou do hardware)',
                    style: label),
                const SizedBox(height: 4),
                Text(
                  'Atraso antes de tocar · Travar / destravar portas · Pulso '
                  'no relé',
                  style: TextStyle(
                      color: context.textSecondary.withValues(alpha: 0.7),
                      fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text('Usada em', style: label),
          const SizedBox(height: 4),
          if (used == 0)
            Text('Nenhuma regra ainda.',
                style: TextStyle(color: context.textSecondary, fontSize: 14))
          else
            for (final u in row.usedBy)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(u,
                    style: TextStyle(
                        color: Color.lerp(
                            AppColors.secondary, context.textPrimary, 0.25),
                        fontSize: 14)),
              ),
          const SizedBox(height: 18),
          if (run != null) ...[
            DryRunLine(run),
            const SizedBox(height: 8),
          ] else if (row.status != null) ...[
            SyncStatusLine(status: row.status!, textKey: ActionsTab.keyStatus),
            const SizedBox(height: 8),
          ],
          if (user != null && user.problem != null && row.dirty) ...[
            Text('Falta: ${user.problem}.',
                style: const TextStyle(color: AppColors.warning, fontSize: 13)),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!builtin)
                FilledButton(
                  key: ActionsTab.keySave,
                  onPressed: edit && row.dirty && user.isValid ? onSave : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.secondary,
                    foregroundColor: AppColors.backgroundDark,
                    minimumSize: const Size(0, 48),
                    textStyle: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  child: const Text('Salvar na Central'),
                ),
              OutlinedButton(
                key: ActionsTab.keyTest,
                onPressed: canTest ? onTest : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.textPrimary,
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('Testar sem som'),
              ),
              if (!builtin)
                TextButton(
                  key: ActionsTab.keyDelete,
                  onPressed: edit && !cantDelete ? onDelete : null,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.error,
                    minimumSize: const Size(48, 48),
                  ),
                  child: const Text('Apagar'),
                ),
            ],
          ),
          if (!builtin && cantDelete)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Em uso por ${row.usedOnCentral} '
                '${row.usedOnCentral == 1 ? 'regra' : 'regras'} na Central: '
                'troque a ação nessas regras antes de apagar.',
                key: ActionsTab.keyDeleteHint,
                style: TextStyle(color: context.textSecondary, fontSize: 12),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            '"Testar sem som" faz o LED de todas as sirenes piscar em azul '
            'por $dryRunSeconds s. Nenhuma toca.',
            style: TextStyle(color: context.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
