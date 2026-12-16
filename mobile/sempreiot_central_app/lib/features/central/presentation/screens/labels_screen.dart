import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/central_mirror_viewer.dart';
import '../../application/config_access_provider.dart';
import '../../application/credentials_admin_provider.dart';
import '../../application/device_labels_provider.dart';
import '../../application/setup_save_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import '../widgets/device_avatar.dart';
import '../widgets/editor_gate.dart';
import '../widgets/table_send_sheet.dart';
import '../widgets/vinculos_sheet.dart';
import '../../../../shared/widgets/app_notice.dart';

/// Zonas / Endereçamentos — the board's label table of one kind (protocol
/// §14.1 / §14.2) on a screen of its own: [LabelsBody] under an app bar.
/// The Zonas tab of "Automação" carries the same body.
class LabelsScreen extends StatelessWidget {
  const LabelsScreen({super.key, required this.kind});

  final SafrLabelKind kind;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        backgroundColor: context.bgColor,
        elevation: 0,
        iconTheme: IconThemeData(color: context.textPrimary),
        title: Text(
          kind.plural,
          style: TextStyle(
            color: context.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: Divider(
            height: 0.5,
            thickness: 0.5,
            color: context.borderColor.withValues(alpha: 0.5),
          ),
        ),
      ),
      body: SafeArea(top: false, child: LabelsBody(kind: kind)),
    );
  }
}

/// The board's label table of one kind: the names the user sees behind the
/// ids every unit carries. Create, rename and delete go to the Central (PIN
/// Master / Nível 4) and are typed inline — no dialog on the central; the
/// list shown is the table as the Central sent it back. A label a unit
/// still carries cannot be deleted.
class LabelsBody extends ConsumerStatefulWidget {
  const LabelsBody({super.key, required this.kind, this.header});

  final SafrLabelKind kind;

  /// Over the list, scrolling with it: the counters on "Automação".
  final Widget? header;

  static const keyNew = ValueKey('labels-new');
  static const keyNameField = ValueKey('labels-name-field');
  static const keyNoLabel = ValueKey('labels-box-none');
  static ValueKey<String> boxKey(int id) => ValueKey('labels-box-$id');
  static ValueKey<String> chooseKey(int id) => ValueKey('labels-choose-$id');
  static ValueKey<String> tileKey(String mac) => ValueKey('labels-tile-$mac');

  @override
  ConsumerState<LabelsBody> createState() => _LabelsBodyState();
}

/// What the body is typing or asking right now.
sealed class _Inline {
  const _Inline();
}

/// Typing a name: a new label ([label] null) or a rename.
class _Naming extends _Inline {
  const _Naming(this.label);
  final SafrLabel? label;
}

/// "Apagar X?" under its row.
class _Deleting extends _Inline {
  const _Deleting(this.label);
  final SafrLabel label;
}

class _LabelsBodyState extends ConsumerState<LabelsBody> {
  static const _maxWidth = 1200.0;

  SafrLabelKind get kind => widget.kind;

  _Inline? _inline;
  bool _busy = false;

  /// The label whose box lists every device, to tick and untick.
  int? _open;

  /// Who unlocked the ticking, asked once while this screen stays open.
  EditorRole? _role;

  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = ref.watch(labelIndexProvider).of(kind);
    final nodes = ref.watch(topologyProvider);
    // The cable — or, on a user's phone, the central and the account's level.
    final blocked = ref.watch(configEditBlockProvider);
    final linkUp = blocked == null;
    final counts = <int, int>{};
    for (final n in nodes) {
      // A removed unit holds no label in place: the Central lets it go when
      // the label is deleted (it is still listed under it, to be unticked).
      if (n.retired) continue;
      final id = kind == SafrLabelKind.zone ? n.zoneId : n.addressId;
      if (id != null && id != 0) counts[id] = (counts[id] ?? 0) + 1;
    }
    final inline = _inline;
    // The label being renamed / asked about, read here and compared as
    // plain ids in the boxes' loop. Reading `inline.label.id` inside that
    // loop crashed the 32-bit release build (2026-12-14): the compiler
    // moved the read ahead of the `is` test, and with nothing being
    // edited it read through null — the app closed on the tablet.
    final int? renamingId = inline is _Naming ? inline.label?.id : null;
    final int? deletingId = inline is _Deleting ? inline.label.id : null;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            if (widget.header case final header?) ...[
              header,
              const SizedBox(height: 16),
            ],
            Text(
              kind == SafrLabelKind.zone
                  ? 'Uma zona é um grupo de dispositivos acionado em '
                      'conjunto. A Central guarda a lista; cada dispositivo '
                      'fica em uma zona só. Toque num dispositivo para ver '
                      'os vínculos dele; "Escolher dispositivos" marca os '
                      'da zona.'
                  : 'Um endereçamento diz onde o dispositivo está '
                      '(ex.: 1º andar). A Central guarda a lista. Toque num '
                      'dispositivo para ver os vínculos dele; "Escolher '
                      'dispositivos" marca os do endereçamento.',
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            ),
            if (!linkUp) ...[
              const SizedBox(height: 12),
              ref.watch(mirrorViewOnlyProvider)
                  ? _Notice(icon: Icons.lock_outline_rounded, text: blocked)
                  : const _Notice(
                      icon: Icons.usb_off_rounded,
                      text: 'Sem a Central na USB a lista não pode ser '
                          'alterada.',
                    ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: LabelsBody.keyNew,
                onPressed: linkUp && !_busy && inline is! _Naming
                    ? () => _startNaming(null)
                    : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.secondary,
                  side: BorderSide(
                      color:
                          linkUp ? AppColors.secondary : context.borderColor),
                  minimumSize: const Size(0, 44),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(kind == SafrLabelKind.zone
                    ? 'Nova zona'
                    : 'Novo endereçamento'),
              ),
            ),
            const SizedBox(height: 12),
            if (inline is _Naming && inline.label == null) ...[
              _NameEditor(
                controller: _name,
                kind: kind,
                creating: true,
                busy: _busy,
                onSave: () => _save(null),
                onCancel: _close,
              ),
              const SizedBox(height: 12),
            ],
            if (labels.isEmpty)
              _Empty(kind: kind)
            else
              LayoutBuilder(builder: (context, c) {
                // The boxes of Mapa: two side by side when there is room.
                const gap = 10.0;
                final two = c.maxWidth >= 620;
                final boxWidth = two ? (c.maxWidth - gap) / 2 : c.maxWidth;
                int idOf(TopologyNode n) =>
                    (kind == SafrLabelKind.zone ? n.zoneId : n.addressId) ?? 0;
                final units = [
                  for (final n in nodes)
                    if (n.layer != 0) n,
                ];
                final none = [
                  for (final n in units)
                    if (!n.retired && !labels.any((l) => l.id == idOf(n))) n,
                ];
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final label in labels)
                      _LabelBox(
                        key: LabelsBody.boxKey(label.id),
                        width: boxWidth,
                        title: label.name,
                        chooseKey: LabelsBody.chooseKey(label.id),
                        choosing: _open == label.id,
                        nodes: [
                          for (final n in units)
                            if (!n.retired && idOf(n) == label.id) n,
                        ],
                        onChoose: () => setState(
                            () => _open = _open == label.id ? null : label.id),
                        onRename:
                            linkUp && !_busy ? () => _startNaming(label) : null,
                        onDelete: linkUp && !_busy
                            ? () => _askDelete(label, counts[label.id] ?? 0)
                            : null,
                        canDelete: (counts[label.id] ?? 0) == 0,
                        onTile: (n) => showVinculosSheet(context, n.mac),
                        body: renamingId == label.id
                            ? _NameEditor(
                                controller: _name,
                                kind: kind,
                                creating: false,
                                busy: _busy,
                                onSave: () => _save(label),
                                onCancel: _close,
                              )
                            : _open == label.id
                                ? _AssignList(
                                    kind: kind,
                                    label: label,
                                    labels: labels,
                                    // A removed unit is offered only where
                                    // it still is: what the Central holds
                                    // is what is shown.
                                    nodes: [
                                      for (final n in units)
                                        if (!n.retired || idOf(n) == label.id)
                                          n,
                                    ],
                                    enabled: linkUp && !_busy,
                                    onToggle: (n, into) =>
                                        _assign(n, label, into),
                                  )
                                : null,
                        footer: deletingId == label.id
                            ? _DeleteConfirm(
                                label: label,
                                busy: _busy,
                                onCancel: _close,
                                onDelete: () => _delete(label),
                              )
                            : null,
                      ),
                    if (none.isNotEmpty)
                      _LabelBox(
                        key: LabelsBody.keyNoLabel,
                        width: boxWidth,
                        title: kind == SafrLabelKind.zone
                            ? 'Sem zona'
                            : 'Sem endereçamento',
                        nodes: none,
                        onTile: (n) => showVinculosSheet(context, n.mac),
                      ),
                  ],
                );
              }),
          ],
        ),
      ),
    );
  }

  Future<EditorRole?> _gate(String what) => requestEditorRole(
        context,
        subtitle: 'Digite o PIN Master ou o PIN de Nível 4\npara $what.',
      );

  void _show(String message, bool ok) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(appNotice(
        message,
        kind: ok ? AppNoticeKind.success : AppNoticeKind.warning,
      ));
  }

  void _close() => setState(() => _inline = null);

  void _startNaming(SafrLabel? existing) {
    _name.text = existing?.name ?? '';
    setState(() => _inline = _Naming(existing));
  }

  void _askDelete(SafrLabel label, int units) {
    if (units > 0) {
      _show(
          '"${label.name}" ainda está em $units dispositivo${units == 1 ? '' : 's'}. '
          'Troque neles antes de apagar.',
          false);
      return;
    }
    setState(() => _inline = _Deleting(label));
  }

  /// Create (null) or rename a label: the Central keeps the table, the id
  /// is chosen here (protocol §7.6 SET_LABEL).
  Future<void> _save(SafrLabel? existing) async {
    final trimmed = _name.text.trim();
    if (trimmed.isEmpty) return;
    if (safrNameTooLong(trimmed)) {
      _show(safrNameTooLongText, false);
      return;
    }
    final index = ref.read(labelIndexProvider);
    final same = index
        .of(kind)
        .where((l) => l.id != existing?.id && l.name == trimmed)
        .isNotEmpty;
    if (same) {
      _show('Já existe "$trimmed".', false);
      return;
    }
    if (existing == null && index.of(kind).length >= safrLabelCap) {
      _show('A Central aceita até $safrLabelCap ${kind.plural.toLowerCase()}.',
          false);
      return;
    }
    final role = await _gate(existing == null
        ? 'criar ${kind.singular.toLowerCase()}'
        : 'renomear ${kind.singular.toLowerCase()}');
    if (role == null || !mounted) return;
    final id = existing?.id ?? index.nextId(kind);
    final what = kind.singular.toLowerCase();
    final confirmed = await _send(
      title: existing == null ? 'Criando $what' : 'Renomeando $what',
      item: TableSendItem(
        id: SetupKey.label(kind, id),
        title: trimmed,
        send: () async {
          final r = await ref
              .read(setupSaveProvider.notifier)
              .saveLabel(kind, id, trimmed, role);
          if (r.ok && mounted) {
            setState(() {
              _inline = null;
              // A new one opens at once, ready to receive its devices.
              if (existing == null) _open = id;
            });
          }
          return r;
        },
      ),
    );
    if (confirmed) _show('"$trimmed": confirmado pela Central.', true);
  }

  /// The sheet of every change sent to the Central: one check when it took
  /// it, two when its own list came back holding it. True = confirmed.
  Future<bool> _send({
    required String title,
    required TableSendItem item,
    String? note,
  }) async {
    setState(() => _busy = true);
    final confirmed = await showTableSendSheet(
      context,
      title: title,
      note: note ??
          'A lista fica guardada na Central. Nada é enviado aos '
              'dispositivos.',
      icon: kind == SafrLabelKind.zone
          ? Icons.grid_view_rounded
          : Icons.place_outlined,
      saves: setupSaveProvider,
      items: [item],
    );
    if (mounted) setState(() => _busy = false);
    return confirmed && mounted;
  }

  /// Puts a unit in [label] or takes it out; the other label of the unit
  /// is kept. Shown as done only when the Central's table says so.
  Future<void> _assign(TopologyNode n, SafrLabel label, bool into) async {
    if (_busy) return;
    final role = _role ??
        await _gate('mudar os dispositivos de ${kind.singular.toLowerCase()}');
    if (role == null || !mounted) return;
    _role = role;
    final isZone = kind == SafrLabelKind.zone;
    final zoneId = isZone ? (into ? label.id : 0) : (n.zoneId ?? 0);
    final addressId = isZone ? (n.addressId ?? 0) : (into ? label.id : 0);
    final confirmed = await _send(
      title:
          into ? 'Colocando em "${label.name}"' : 'Tirando de "${label.name}"',
      note: placeSendNote,
      item: TableSendItem(
        id: SetupKey.unit(SetupWhat.place, n.mac),
        title: deviceDisplayName(n),
        node: n,
        send: () => ref
            .read(setupSaveProvider.notifier)
            .place(n.mac, zoneId, addressId, role),
      ),
    );
    if (confirmed) {
      _show('${deviceDisplayName(n)}: confirmado pela Central.', true);
    }
  }

  Future<void> _delete(SafrLabel label) async {
    final role = await _gate('apagar ${kind.singular.toLowerCase()}');
    if (role == null || !mounted) return;
    final confirmed = await _send(
      title: 'Apagando ${kind.singular.toLowerCase()}',
      item: TableSendItem(
        id: SetupKey.label(kind, label.id),
        title: label.name,
        deleting: true,
        send: () async {
          final r = await ref
              .read(setupSaveProvider.notifier)
              .deleteLabel(kind, label.id, role);
          if (r.ok && mounted) setState(() => _inline = null);
          return r;
        },
      ),
    );
    if (confirmed) _show('"${label.name}": apagado da Central.', true);
  }
}

/// The name being typed, inline: a new label or a rename.
class _NameEditor extends StatelessWidget {
  const _NameEditor({
    required this.controller,
    required this.kind,
    required this.creating,
    required this.busy,
    required this.onSave,
    required this.onCancel,
  });

  final TextEditingController controller;
  final SafrLabelKind kind;
  final bool creating;
  final bool busy;
  final VoidCallback onSave;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: BoxDecoration(
        color: AppColors.secondary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.secondary.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: LabelsBody.keyNameField,
            controller: controller,
            autofocus: true,
            enabled: !busy,
            maxLength: safrLabelNameMaxLen,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: creating
                  ? (kind == SafrLabelKind.zone
                      ? 'Nome da nova zona'
                      : 'Nome do novo endereçamento')
                  : 'Novo nome',
              hintText:
                  kind == SafrLabelKind.zone ? 'ex.: Portões' : 'ex.: 1º andar',
            ),
            onSubmitted: (_) => onSave(),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton(
                onPressed: busy ? null : onCancel,
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: busy ? null : onSave,
                child: Text(busy
                    ? 'Enviando à Central…'
                    : creating
                        ? 'Criar'
                        : 'Salvar'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Apagar X?" inline, under the label's row.
class _DeleteConfirm extends StatelessWidget {
  const _DeleteConfirm({
    required this.label,
    required this.busy,
    required this.onCancel,
    required this.onDelete,
  });

  final SafrLabel label;
  final bool busy;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.35)),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        runSpacing: 4,
        children: [
          Text(
            'Apagar "${label.name}"? A Central remove o nome da sua lista.',
            style: TextStyle(color: context.textPrimary, fontSize: 13),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: busy ? null : onCancel,
                child: const Text('Cancelar'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.error),
                onPressed: busy ? null : onDelete,
                child: const Text('Apagar'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One label as a box, as the zones of Mapa: its name, its devices as
/// tiles — a tap opens the device's Vínculos — and, on a label the Central
/// holds, the ways to choose its devices, rename it and delete it. [body]
/// takes the tiles' place (the name being typed, the list to tick).
class _LabelBox extends StatelessWidget {
  const _LabelBox({
    super.key,
    required this.width,
    required this.title,
    required this.nodes,
    required this.onTile,
    this.chooseKey,
    this.choosing = false,
    this.onChoose,
    this.onRename,
    this.onDelete,
    this.canDelete = false,
    this.body,
    this.footer,
  });

  final double width;
  final String title;
  final List<TopologyNode> nodes;
  final ValueChanged<TopologyNode> onTile;
  final Key? chooseKey;
  final bool choosing;

  /// Null = not a label of the Central ("Sem zona"): nothing to change.
  final VoidCallback? onChoose;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;
  final bool canDelete;
  final Widget? body;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final n = nodes.length;
    // Inside the box's padding and border; two tiles a row when they fit.
    final inner = width - 26;
    final twoTiles = width >= 420;
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      decoration: BoxDecoration(
        color: context.bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.borderColor.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title.toUpperCase(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                        ),
                      ),
                      Text(
                        n == 0
                            ? 'Nenhum dispositivo'
                            : '$n dispositivo${n == 1 ? '' : 's'}',
                        style: TextStyle(
                            color: context.textSecondary, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                if (onChoose != null) ...[
                  IconButton(
                    key: chooseKey,
                    tooltip: choosing ? 'Concluir' : 'Escolher dispositivos',
                    onPressed: onChoose,
                    icon: Icon(
                      choosing ? Icons.check_rounded : Icons.checklist_rounded,
                      size: 22,
                      color: AppColors.secondary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Renomear',
                    onPressed: onRename,
                    icon: Icon(Icons.edit_rounded,
                        size: 20, color: context.textSecondary),
                  ),
                  IconButton(
                    tooltip: 'Apagar',
                    onPressed: onDelete,
                    icon: Icon(Icons.delete_outline_rounded,
                        size: 20,
                        color: canDelete
                            ? AppColors.error
                            : context.textSecondary.withValues(alpha: 0.5)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          if (body != null)
            body!
          else if (nodes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'Toque em "Escolher dispositivos" para marcar os daqui.',
                style: TextStyle(color: context.textSecondary, fontSize: 13),
              ),
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final node in nodes)
                  SizedBox(
                    width: twoTiles ? (inner - 6) / 2 - 0.5 : inner,
                    child: _DeviceTile(node: node, onTap: () => onTile(node)),
                  ),
              ],
            ),
          if (footer != null) footer!,
        ],
      ),
    );
  }
}

/// A device of a box: its 3D model with the live LED, its name and state.
/// A tap opens its Vínculos.
class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.node, required this.onTap});

  final TopologyNode node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Vínculos de ${deviceDisplayName(node)}',
      child: Material(
        key: LabelsBody.tileKey(node.mac),
        color: context.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: context.borderColor.withValues(alpha: 0.6)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                children: [
                  DeviceModelAvatar(node: node, size: 34),
                  const SizedBox(width: 8),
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
                              color: context.textPrimary, fontSize: 13),
                        ),
                        Text(
                          deviceStateLabel(node),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.link_rounded,
                      size: 18, color: context.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Every unit in the open label's box, each with a tick: the ones in
/// it first, then the ones with none, then the ones in another.
class _AssignList extends StatelessWidget {
  const _AssignList({
    required this.kind,
    required this.label,
    required this.labels,
    required this.nodes,
    required this.enabled,
    required this.onToggle,
  });

  final SafrLabelKind kind;
  final SafrLabel label;
  final List<SafrLabel> labels;
  final List<TopologyNode> nodes;
  final bool enabled;
  final void Function(TopologyNode node, bool into) onToggle;

  int _idOf(TopologyNode n) =>
      (kind == SafrLabelKind.zone ? n.zoneId : n.addressId) ?? 0;

  @override
  Widget build(BuildContext context) {
    int rank(TopologyNode n) {
      final id = _idOf(n);
      return id == label.id ? 0 : (id == 0 ? 1 : 2);
    }

    final sorted = [...nodes]..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        if (r != 0) return r;
        return deviceDisplayName(a)
            .toLowerCase()
            .compareTo(deviceDisplayName(b).toLowerCase());
      });
    if (sorted.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Nenhum dispositivo na rede ainda.',
            style: TextStyle(color: context.textSecondary, fontSize: 13),
          ),
        ),
      );
    }
    return Column(
      children: [
        for (final n in sorted)
          _AssignRow(
            key: ValueKey('assign-${label.id}-${n.mac}'),
            node: n,
            inLabel: _idOf(n) == label.id,
            note: switch (_idOf(n)) {
              // still here on the Central, though removed: untick to let go
              final id when id == label.id => n.retired ? 'removido' : null,
              0 =>
                kind == SafrLabelKind.zone ? 'sem zona' : 'sem endereçamento',
              final id =>
                'em ${labels.where((l) => l.id == id).map((l) => l.name).firstOrNull ?? '$id'}',
            },
            onChanged: enabled ? (v) => onToggle(n, v) : null,
          ),
      ],
    );
  }
}

class _AssignRow extends StatelessWidget {
  const _AssignRow({
    super.key,
    required this.node,
    required this.inLabel,
    required this.note,
    required this.onChanged,
  });

  final TopologyNode node;
  final bool inLabel;
  final String? note;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: inLabel
          ? AppColors.secondary.withValues(alpha: 0.08)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onChanged == null ? null : () => onChanged!(!inLabel),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: Checkbox(
                    value: inLabel,
                    activeColor: AppColors.secondary,
                    onChanged: onChanged == null
                        ? null
                        : (v) => onChanged!(v ?? false),
                  ),
                ),
                DeviceModelAvatar(node: node, size: 44),
                const SizedBox(width: 12),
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
                          color: context.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        deviceStateLabel(node),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: context.textSecondary, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                if (note != null) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Text(
                      note!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                          color: context.textSecondary, fontSize: 12.5),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.kind});
  final SafrLabelKind kind;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          Icon(
            kind == SafrLabelKind.zone
                ? Icons.account_tree_outlined
                : Icons.place_outlined,
            size: 40,
            color: context.textSecondary.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 12),
          Text(
            kind == SafrLabelKind.zone
                ? 'Nenhuma zona ainda'
                : 'Nenhum endereçamento ainda',
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'A lista vem da Central; crie o primeiro acima.',
            style: TextStyle(color: context.textSecondary, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.trouble.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.trouble),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: TextStyle(color: context.textPrimary, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
