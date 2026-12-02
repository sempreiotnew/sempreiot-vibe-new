import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/cause_rules_provider.dart';
import '../../application/credentials_admin_provider.dart';
import '../../application/device_labels_provider.dart';
import '../../application/safr_downlink_provider.dart';
import '../../application/sensor_limits_provider.dart';
import '../../application/serial_link_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/labels/zone_in_use.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import '../widgets/device_avatar.dart';
import '../widgets/editor_gate.dart';
import '../../../../shared/widgets/app_notice.dart';

/// Zonas / Endereçamentos — the board's label table of one kind (protocol
/// §14.1 / §14.2) on a screen of its own: [LabelsBody] under an app bar.
/// The Zonas tab of "Configuração do sistema" carries the same body.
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
  const LabelsBody({super.key, required this.kind});

  final SafrLabelKind kind;

  static const keyNew = ValueKey('labels-new');
  static const keyNameField = ValueKey('labels-name-field');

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
  static const _maxWidth = 720.0;

  SafrLabelKind get kind => widget.kind;

  _Inline? _inline;
  bool _busy = false;

  /// The label whose devices are listed under its row, to tick and untick.
  int? _open;

  /// Who unlocked the ticking, asked once while this screen stays open.
  EditorRole? _role;

  /// Units whose change is on its way to the Central.
  final _moving = <String>{};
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
    final linkUp = ref.watch(serialLinkProvider) == SerialLinkStatus.connected;
    final counts = <int, int>{};
    for (final n in nodes) {
      // A removed unit holds no label in place: the Central lets it go when
      // the label is deleted (it is still listed under it, to be unticked).
      if (n.retired) continue;
      final id = kind == SafrLabelKind.zone ? n.zoneId : n.addressId;
      if (id != null && id != 0) counts[id] = (counts[id] ?? 0) + 1;
    }
    final inline = _inline;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Text(
              kind == SafrLabelKind.zone
                  ? 'Uma zona é um grupo de dispositivos acionado em '
                      'conjunto. A Central guarda a lista. Toque numa zona '
                      'para marcar os dispositivos dela; cada dispositivo '
                      'fica em uma zona só.'
                  : 'Um endereçamento diz onde o dispositivo está '
                      '(ex.: 1º andar). A Central guarda a lista. Toque num '
                      'endereçamento para marcar os dispositivos dele.',
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            ),
            if (!linkUp) ...[
              const SizedBox(height: 12),
              const _Notice(
                icon: Icons.usb_off_rounded,
                text: 'Sem a Central na USB a lista não pode ser alterada.',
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
              Container(
                decoration: BoxDecoration(
                  color: context.surfaceColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: context.borderColor.withValues(alpha: 0.6),
                    width: 0.5,
                  ),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < labels.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 0.5,
                          thickness: 0.5,
                          indent: 16,
                          endIndent: 16,
                          color: context.borderColor.withValues(alpha: 0.5),
                        ),
                      if (inline is _Naming && inline.label?.id == labels[i].id)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: _NameEditor(
                            controller: _name,
                            kind: kind,
                            creating: false,
                            busy: _busy,
                            onSave: () => _save(labels[i]),
                            onCancel: _close,
                          ),
                        )
                      else
                        _LabelRow(
                          label: labels[i],
                          units: counts[labels[i].id] ?? 0,
                          open: _open == labels[i].id,
                          onOpen: () => setState(() => _open =
                              _open == labels[i].id ? null : labels[i].id),
                          onRename: linkUp && !_busy
                              ? () => _startNaming(labels[i])
                              : null,
                          onDelete: linkUp && !_busy
                              ? () => _askDelete(
                                  labels[i], counts[labels[i].id] ?? 0)
                              : null,
                        ),
                      if (_open == labels[i].id)
                        _AssignList(
                          kind: kind,
                          label: labels[i],
                          labels: labels,
                          // A removed unit is offered only where it still
                          // is: what the Central holds is what is shown.
                          nodes: [
                            for (final n in nodes)
                              if (n.layer != 0 &&
                                  (!n.retired ||
                                      (kind == SafrLabelKind.zone
                                              ? n.zoneId
                                              : n.addressId) ==
                                          labels[i].id))
                                n
                          ],
                          moving: _moving,
                          enabled: linkUp,
                          onToggle: (n, into) => _assign(n, labels[i], into),
                        ),
                      if (inline is _Deleting &&
                          inline.label.id == labels[i].id)
                        _DeleteConfirm(
                          label: labels[i],
                          busy: _busy,
                          onCancel: _close,
                          onDelete: () => _delete(labels[i]),
                        ),
                    ],
                  ],
                ),
              ),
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
    setState(() => _busy = true);
    final id = existing?.id ?? index.nextId(kind);
    final r =
        await ref.read(safrDownlinkProvider).sendSetLabel(kind, id, trimmed);
    await ref.read(appDatabaseProvider).addAudit(
      role.auditName,
      existing == null ? 'label_create' : 'label_rename',
      {'kind': kind.name, 'id': id, 'name': trimmed, 'ok': r.ok},
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) {
        _inline = null;
        // A new one opens at once, ready to receive its devices.
        if (existing == null) _open = id;
      }
    });
    _show(r.ok ? 'Confirmado pela Central.' : _centralWords(r.message), r.ok);
  }

  /// Puts a unit in [label] or takes it out; the other label of the unit
  /// is kept. Shown as done only when the Central confirms.
  Future<void> _assign(TopologyNode n, SafrLabel label, bool into) async {
    if (_moving.contains(n.mac)) return;
    final role = _role ??
        await _gate('mudar os dispositivos de ${kind.singular.toLowerCase()}');
    if (role == null || !mounted) return;
    _role = role;
    final isZone = kind == SafrLabelKind.zone;
    final zoneId = isZone ? (into ? label.id : 0) : (n.zoneId ?? 0);
    final addressId = isZone ? (n.addressId ?? 0) : (into ? label.id : 0);
    setState(() => _moving.add(n.mac));
    final db = ref.read(appDatabaseProvider);
    final r = await ref
        .read(safrDownlinkProvider)
        .sendSetDeviceIds(n.mac, zoneId, addressId);
    if (r.ok) {
      await (db.update(db.meshDevices)..where((t) => t.mac.equals(n.mac)))
          .write(MeshDevicesCompanion(
              zoneId: Value(zoneId), addressId: Value(addressId)));
    }
    await db.addAudit(role.auditName, 'device_labels', {
      'mac': n.mac,
      'zone_id': zoneId,
      'address_id': addressId,
      'board_ok': r.ok,
    });
    if (!mounted) return;
    setState(() => _moving.remove(n.mac));
    if (!r.ok) _show(_centralWords(r.message), false);
  }

  Future<void> _delete(SafrLabel label) async {
    final role = await _gate('apagar ${kind.singular.toLowerCase()}');
    if (role == null || !mounted) return;
    setState(() => _busy = true);
    final r = await ref.read(safrDownlinkProvider).sendDelLabel(kind, label.id);
    await ref.read(appDatabaseProvider).addAudit(
      role.auditName,
      'label_delete',
      {'kind': kind.name, 'id': label.id, 'name': label.name, 'ok': r.ok},
    );
    if (r.ok) {
      // The removed units that still carried it carry none from now on, as
      // on the Central.
      final db = ref.read(appDatabaseProvider);
      if (kind == SafrLabelKind.zone) {
        await (db.update(db.meshDevices)
              ..where((t) => t.zoneId.equals(label.id)))
            .write(const MeshDevicesCompanion(zoneId: Value(0)));
      } else {
        await (db.update(db.meshDevices)
              ..where((t) => t.addressId.equals(label.id)))
            .write(const MeshDevicesCompanion(addressId: Value(0)));
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) _inline = null;
    });
    _show(r.ok ? 'Confirmado pela Central.' : _refusal(label, r), r.ok);
  }

  /// Why the Central said no. "In use" is one code for three reasons on a
  /// zone: the tablet holds the same tables and says which.
  String _refusal(SafrLabel label, LifecycleResult r) {
    if (kind != SafrLabelKind.zone || r.detail != SafrAckDetail.inUse) {
      return _centralWords(r.message);
    }
    return zoneInUseWords(
      zoneId: label.id,
      zoneName: label.name,
      limits: ref.read(limitTableProvider),
      rules: ref.read(ruleTableProvider),
      unitsShown: ref
          .read(topologyProvider)
          .where((n) => !n.retired && n.zoneId == label.id)
          .length,
    );
  }
}

/// The installer's word for the board is "Central".
String _centralWords(String s) => s
    .replaceAll('pela placa', 'pela Central')
    .replaceAll('A placa', 'A Central');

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

class _LabelRow extends StatelessWidget {
  const _LabelRow({
    required this.label,
    required this.units,
    required this.open,
    required this.onOpen,
    required this.onRename,
    required this.onDelete,
  });

  final SafrLabel label;
  final int units;
  final bool open;
  final VoidCallback onOpen;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onOpen,
      contentPadding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
      leading: Icon(
        open ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
        color: context.textSecondary,
      ),
      horizontalTitleGap: 4,
      title: Text(
        label.name,
        style: TextStyle(
          color: context.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        units == 0
            ? 'Nenhum dispositivo · toque para escolher'
            : '$units dispositivo${units == 1 ? '' : 's'} · '
                'toque para ${open ? 'fechar' : 'escolher'}',
        style: TextStyle(color: context.textSecondary, fontSize: 12.5),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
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
                color: units == 0
                    ? AppColors.error
                    : context.textSecondary.withValues(alpha: 0.5)),
          ),
        ],
      ),
    );
  }
}

/// Every unit under the open label's row, each with a tick: the ones in
/// it first, then the ones with none, then the ones in another.
class _AssignList extends StatelessWidget {
  const _AssignList({
    required this.kind,
    required this.label,
    required this.labels,
    required this.nodes,
    required this.moving,
    required this.enabled,
    required this.onToggle,
  });

  final SafrLabelKind kind;
  final SafrLabel label;
  final List<SafrLabel> labels;
  final List<TopologyNode> nodes;
  final Set<String> moving;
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
        padding: const EdgeInsets.fromLTRB(44, 0, 16, 14),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Nenhum dispositivo na rede ainda.',
            style: TextStyle(color: context.textSecondary, fontSize: 13),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Column(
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
              busy: moving.contains(n.mac),
              onChanged: enabled && !moving.contains(n.mac)
                  ? (v) => onToggle(n, v)
                  : null,
            ),
        ],
      ),
    );
  }
}

class _AssignRow extends StatelessWidget {
  const _AssignRow({
    super.key,
    required this.node,
    required this.inLabel,
    required this.note,
    required this.busy,
    required this.onChanged,
  });

  final TopologyNode node;
  final bool inLabel;
  final String? note;
  final bool busy;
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
                  child: busy
                      ? const Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : Checkbox(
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
