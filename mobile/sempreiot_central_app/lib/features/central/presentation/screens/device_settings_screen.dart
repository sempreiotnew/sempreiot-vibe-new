import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/signal_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../../../core/utils/relative_time.dart';
import '../../application/central_mirror_viewer.dart';
import '../../application/credentials_admin_provider.dart';
import '../../application/device_labels_provider.dart';
import '../../application/safr_downlink_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import '../widgets/device_avatar.dart';
import '../../domain/readings/temp_reading.dart';
import '../widgets/device_detail_widgets.dart';
import '../widgets/device_temp_widgets.dart';
import '../widgets/editor_gate.dart';
import '../../../../shared/widgets/app_notice.dart';

/// Dispositivo — everything the tablet knows about one device (identity,
/// place in the mesh, state on the board) and its management: rename,
/// retire, decommission, forget (installation-lifecycle-v1.md §5,
/// PIN Master / Nível 4). Live: follows the device registry by MAC.
class DeviceSettingsScreen extends ConsumerStatefulWidget {
  const DeviceSettingsScreen({super.key, required this.mac});

  final String mac;

  static const keySounding = ValueKey('device-sounding');

  @override
  ConsumerState<DeviceSettingsScreen> createState() =>
      _DeviceSettingsScreenState();
}

class _DeviceSettingsScreenState extends ConsumerState<DeviceSettingsScreen> {
  /// Content column cap: readable on a landscape tablet, full width on phones.
  static const _maxWidth = 720.0;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(topologyProvider);
    TopologyNode? node;
    for (final n in all) {
      if (n.mac == widget.mac) {
        node = n;
        break;
      }
    }

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        backgroundColor: context.bgColor,
        elevation: 0,
        iconTheme: IconThemeData(color: context.textPrimary),
        title: Text(
          'Dispositivo',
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
      body: SafeArea(
        top: false,
        child: node == null
            ? _Gone(mac: widget.mac)
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _maxWidth),
                  child: _content(context, node, all),
                ),
              ),
      ),
    );
  }

  Widget _content(
      BuildContext context, TopologyNode node, List<TopologyNode> all) {
    String nameOf(String mac) {
      for (final n in all) {
        if (n.mac == mac) {
          return n.layer == 0 ? 'Central ($mac)' : deviceDisplayName(n);
        }
      }
      return mac;
    }

    // A user's phone viewing a central: the facts, nothing to edit.
    final viewOnly = ref.watch(mirrorViewOnlyProvider);
    final canManage = !viewOnly && (node.layer > 0 || node.boardState != null);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
      children: [
        _Hero(node: node, onRename: viewOnly ? null : () => _rename(node)),
        const SizedBox(height: 24),
        const InfoSectionHeader('IDENTIFICAÇÃO'),
        const SizedBox(height: 10),
        InfoCard(children: [
          _Fact(
            icon: Icons.label_rounded,
            label: 'Nome',
            value: node.name ?? '',
            trailing: viewOnly ? null : _EditButton(onTap: () => _rename(node)),
          ),
          const InfoRowDivider(),
          // Its type (2026-10-29): how the unit lives on the network —
          // never read from the product code.
          _Fact(
            icon: deviceFamilyIcon(node.family),
            label: 'Tipo',
            value: node.family.title,
          ),
          const InfoRowDivider(),
          _Fact(
            icon: Icons.account_tree_outlined,
            label: 'Zona',
            value: node.zone ?? '',
            trailing: viewOnly ? null : _EditButton(onTap: () => _assign(node)),
          ),
          const InfoRowDivider(),
          _Fact(
            icon: Icons.place_rounded,
            label: 'Endereçamento',
            value: node.address ?? '',
            trailing: viewOnly ? null : _EditButton(onTap: () => _assign(node)),
          ),
          const InfoRowDivider(),
          _Fact(
            icon: Icons.qr_code_2_rounded,
            label: 'MAC',
            value: node.mac,
            mono: true,
            trailing: _CopyButton(label: 'MAC', value: node.mac),
          ),
          const InfoRowDivider(),
          _Fact(
            icon: Icons.inventory_2_outlined,
            label: 'Produto',
            value: node.productLabel.isEmpty
                ? 'não informado ainda (chega com o anúncio da unidade)'
                : node.productLabel,
            valueColor:
                node.productLabel.isEmpty ? context.textSecondary : null,
          ),
          if ((node.hwRev ?? 0) > 0) ...[
            const InfoRowDivider(),
            _Fact(
              icon: Icons.memory_rounded,
              label: 'Revisão de hardware',
              value: '${node.hwRev}',
            ),
          ],
          const InfoRowDivider(),
          _Fact(
            icon: Icons.system_update_alt_rounded,
            label: 'Firmware',
            value: node.firmwareLabel,
            mono: node.firmwareLabel.isNotEmpty,
          ),
        ]),
        const SizedBox(height: 24),
        const InfoSectionHeader('REDE'),
        const SizedBox(height: 10),
        InfoCard(children: [
          _Fact(
              icon: Icons.category_rounded,
              label: 'Papel',
              value: deviceRoleLabel(node)),
          const InfoRowDivider(),
          _Fact(
              icon: Icons.layers_rounded,
              label: 'Camada',
              value: 'L${node.layer}'),
          if (node.parentMac != null) ...[
            const InfoRowDivider(),
            _Fact(
              icon: Icons.account_tree_outlined,
              label: 'Pai',
              value: nameOf(node.parentMac!),
            ),
          ],
          if (node.rssi != null) ...[
            const InfoRowDivider(),
            _Fact(
              icon: Icons.network_cell_rounded,
              label: node.sleeping ? 'Sinal (último despertar)' : 'Sinal',
              value: '${node.rssi} dBm',
              valueColor: signalColor(node.rssi),
            ),
          ],
          // How it hears the central's board (BOARD_RSSI, protocol §7.3):
          // what its link would be as the root. Mains units below the root
          // that say it; the root's own link is the row above.
          if (!node.isLeaf && node.layer >= 2 && node.boardRssi != null) ...[
            const InfoRowDivider(),
            _Fact(
              icon: Icons.router_outlined,
              label: 'Sinal até a central',
              value: '${node.boardRssi} dBm',
              valueColor: signalColor(node.boardRssi),
            ),
          ],
          // v3.6 DL_HEARD (protocol §7.3): the unit's own count of the
          // board's heartbeats in the last 2 min. A reading, never a flag.
          if (!node.isLeaf) ...[
            const InfoRowDivider(),
            _Fact(
              icon: Icons.favorite_rounded,
              label: 'Batimentos da placa',
              value: _heartbeatsText(node),
            ),
          ],
          if (node.isLeaf) ...[
            const InfoRowDivider(),
            _Fact(
              icon: Icons.device_hub_rounded,
              label: 'Pais ao alcance',
              value: node.parentCandidates.isEmpty
                  ? 'nenhum informado ainda'
                  : node.parentCandidates
                      .map((c) => '${nameOf(c.mac)}  ${c.rssi} dBm')
                      .join('\n'),
              valueColor: node.singleParent ? AppColors.warning : null,
            ),
          ],
          if (node.batteryPct != null) ...[
            const InfoRowDivider(),
            _Fact(
                icon: Icons.battery_std_rounded,
                label: 'Bateria',
                value: '${node.batteryPct}%'),
          ],
        ]),
        if (node.isLeaf && node.online && node.singleParent) ...[
          const SizedBox(height: 10),
          const _Notice(
              'Só um pai ao alcance — instale um dispositivo AC mais perto.'),
        ],
        // Temperature and humidity (phase 5): for every user, nothing
        // behind a PIN; absent for a unit that never sent a reading.
        if (node.tempTenths != null && node.readingAt != null) ...[
          const SizedBox(height: 24),
          DeviceTempSection(node: node),
        ],
        // Its sounder, by the unit's own word (HEARTBEAT OUT_STATE,
        // protocol §7.3) — never from a rule the tablet thinks fired.
        if (SounderPill.of(node, key: DeviceSettingsScreen.keySounding)
            case final pill?) ...[
          const SizedBox(height: 16),
          Align(alignment: Alignment.centerLeft, child: pill),
        ],
        const SizedBox(height: 24),
        const InfoSectionHeader('ESTADO'),
        const SizedBox(height: 10),
        InfoCard(children: [
          _Fact(
            icon: Icons.monitor_heart_outlined,
            label: 'Estado',
            value: _stateDetail(node),
            valueColor: !node.online ? AppColors.error : null,
          ),
          const InfoRowDivider(),
          _Fact(
            icon: Icons.schedule_rounded,
            label: 'Última comunicação',
            value: relativeTime(node.lastSeenAt),
          ),
          if (node.alarmLatched) ...[
            const InfoRowDivider(),
            _Fact(
              icon: Icons.local_fire_department_rounded,
              label: 'Alarme retido',
              // A heat alarm says why, with the reading that fired it; a
              // siren's says it was told to sound.
              value: [
                if (node.alarmCode != null)
                  alarmCauseWords(node.alarmCode!, node.alarmTempTenths),
                node.alarmLatchedAt != null
                    ? 'desde ${relativeTime(node.alarmLatchedAt!)}'
                    : 'sim',
              ].whereType<String>().join(' · '),
              valueColor: AppColors.error,
            ),
          ],
          if (node.sensorWet) ...[
            const InfoRowDivider(),
            const _Fact(
              icon: Icons.water_drop_outlined,
              label: 'Sensor',
              value: '$sensorWetWords — as leituras desta unidade não são '
                  'confiáveis até secar',
              valueColor: AppColors.warning,
            ),
          ],
          if (node.boardState != null) ...[
            const InfoRowDivider(),
            _Fact(
              icon: Icons.developer_board_rounded,
              label: 'Na placa',
              value: switch (node.boardState!) {
                SafrDeviceState.expected => 'esperado (nunca ouvido)',
                SafrDeviceState.online => 'online',
                SafrDeviceState.missing => 'sem comunicação',
                SafrDeviceState.retired => node.heardWhileRetired
                    ? 'aposentado — mas transmitindo'
                    : 'aposentado',
                _ => '?',
              },
              valueColor: node.retired ? AppColors.trouble : null,
            ),
          ],
          if (node.pendingRename) ...[
            const InfoRowDivider(),
            const _Fact(
              icon: Icons.pending_outlined,
              label: 'Pendente',
              value: 'novo nome/zona: aplica quando o dispositivo falar',
              valueColor: AppColors.warning,
            ),
          ],
          if (node.pendingDecommission) ...[
            const InfoRowDivider(),
            const _Fact(
              icon: Icons.pending_outlined,
              label: 'Pendente',
              value: 'apagar da placa: aplica quando o dispositivo falar',
              valueColor: AppColors.warning,
            ),
          ],
        ]),
        if (canManage) ...[
          const SizedBox(height: 24),
          const InfoSectionHeader('GERENCIAR — PIN MASTER / NÍVEL 4'),
          const SizedBox(height: 10),
          InfoCard(children: [
            InfoActionRow(
              label: 'Nome',
              hint: 'Renomeia na placa e no dispositivo',
              icon: Icons.edit_rounded,
              onTap: () => _rename(node),
            ),
            const InfoRowDivider(),
            InfoActionRow(
              label: 'Zona e endereçamento',
              hint: 'Só na placa: nada vai para o dispositivo',
              icon: Icons.account_tree_outlined,
              onTap: () => _assign(node),
            ),
            const InfoRowDivider(),
            if (!node.retired)
              InfoActionRow(
                label: 'Aposentar',
                hint: 'A placa passa a ignorar este dispositivo',
                icon: Icons.person_off_outlined,
                onTap: () => _retire(node),
              )
            else
              InfoActionRow(
                label: 'Reativar',
                hint: 'Volta a aceitar este dispositivo',
                icon: Icons.person_add_alt_1_outlined,
                onTap: () => _unretire(node),
              ),
            if (node.retired) ...[
              const InfoRowDivider(),
              InfoActionRow(
                label: 'Esquecer',
                hint: 'Remove o registro aposentado da placa',
                icon: Icons.playlist_remove_rounded,
                onTap: () => _forget(node),
              ),
            ],
            const InfoRowDivider(),
            InfoActionRow(
              label: 'Apagar da placa',
              hint: 'Apaga a unidade e a remove da instalação (digite o '
                  'nome para confirmar)',
              icon: Icons.delete_forever_outlined,
              destructive: true,
              onTap: () => _decommission(node),
            ),
          ]),
        ],
      ],
    );
  }

  /// "ouviu 6 de 8 · 2 perdidos nos últimos 2 min": the unit's own count
  /// of the board's heartbeats (protocol §7.3 DL_HEARD).
  String _heartbeatsText(TopologyNode node) {
    final heard = node.dlHeard;
    if (heard == null) return 'a unidade ainda não contou';
    final lost = TopologyNode.dlHeardExpected - heard;
    return 'ouviu $heard de ${TopologyNode.dlHeardExpected} · $lost '
        '${lost == 1 ? 'perdido' : 'perdidos'} nos últimos 2 min';
  }

  String _stateDetail(TopologyNode node) {
    if (node.online && node.sleeping) {
      final next = node.nextWakeInSeconds;
      return 'Dormindo · próximo despertar '
          '${next != null ? 'em ~$next s' : 'a qualquer momento'}';
    }
    if (!node.online) {
      return '${deviceStateLabel(node)} (${relativeTime(node.lastSeenAt)})';
    }
    return deviceStateLabel(node);
  }

  // ── Management (lifecycle §5) ──────────────────────────────────────────────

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

  Future<void> _rename(TopologyNode node) async {
    // Lifecycle §5 H: SET_DEVICE to the board (which relays to the unit and
    // keeps it pending while the unit is away). Without a v3.2 board the row
    // is edited on this tablet only.
    final role = await _gate('renomear este dispositivo');
    if (role == null || !mounted) return;
    final nameCtrl = TextEditingController(text: node.name ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: dialogContext.surfaceColor,
        title: const Text('Nome'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          maxLength: 32,
          decoration: InputDecoration(
            labelText: 'Nome',
            hintText: 'ex.: Sala de máquinas',
            helperText: node.mac,
          ),
          onSubmitted: (_) => Navigator.pop(dialogContext, true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    final db = ref.read(appDatabaseProvider);
    final result =
        await ref.read(safrDownlinkProvider).sendSetDevice(node.mac, name);
    await (db.update(db.meshDevices)..where((t) => t.mac.equals(node.mac)))
        .write(MeshDevicesCompanion(name: Value(name)));
    await db.addAudit(
        role.auditName,
        result.ok ? 'device_rename' : 'device_rename_local',
        {'mac': node.mac, 'name': name, 'board_ok': result.ok});
    _show(
        result.ok
            ? 'Nome enviado à placa.'
            : 'Salvo só neste tablet — ${result.message}',
        result.ok);
  }

  /// Protocol §14.1: the unit's zone and endereçamento are ids in the
  /// board's table (SET_DEVICE_IDS, board-only) — nothing reaches the
  /// unit, no detector wakes. The names come from the board's label tables.
  Future<void> _assign(TopologyNode node) async {
    final role = await _gate('definir zona e endereçamento');
    if (role == null || !mounted) return;
    final labels = ref.read(labelIndexProvider);
    final zones = labels.of(SafrLabelKind.zone);
    final addresses = labels.of(SafrLabelKind.address);
    var zoneId = node.zoneId ?? 0;
    var addressId = node.addressId ?? 0;
    if (!zones.any((l) => l.id == zoneId)) zoneId = 0;
    if (!addresses.any((l) => l.id == addressId)) addressId = 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setState) => AlertDialog(
          backgroundColor: dialogContext.surfaceColor,
          title: const Text('Zona e endereçamento'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _LabelPicker(
                  label: 'Zona',
                  none: 'Sem zona',
                  options: zones,
                  value: zoneId,
                  onChanged: (v) => setState(() => zoneId = v),
                ),
                const SizedBox(height: 12),
                _LabelPicker(
                  label: 'Endereçamento',
                  none: 'Sem endereçamento',
                  options: addresses,
                  value: addressId,
                  onChanged: (v) => setState(() => addressId = v),
                ),
                if (zones.isEmpty || addresses.isEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'As listas são criadas no menu: Zonas e Endereçamentos.',
                    style: TextStyle(
                        color: dialogContext.textSecondary, fontSize: 12.5),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final db = ref.read(appDatabaseProvider);
    final result = await ref
        .read(safrDownlinkProvider)
        .sendSetDeviceIds(node.mac, zoneId, addressId);
    if (result.ok) {
      await (db.update(db.meshDevices)..where((t) => t.mac.equals(node.mac)))
          .write(MeshDevicesCompanion(
              zoneId: Value(zoneId), addressId: Value(addressId)));
    }
    await db.addAudit(role.auditName, 'device_labels', {
      'mac': node.mac,
      'zone_id': zoneId,
      'address_id': addressId,
      'board_ok': result.ok,
    });
    _show(result.ok ? 'Confirmado pela placa.' : result.message, result.ok);
  }

  Future<void> _retire(TopologyNode node) async {
    final role = await _gate('aposentar este dispositivo');
    if (role == null) return;
    final r = await ref.read(safrDownlinkProvider).sendRetireDevice(node.mac);
    await ref.read(appDatabaseProvider).addAudit(
        role.auditName, 'device_retire', {'mac': node.mac, 'ok': r.ok});
    if (r.ok) ref.read(safrDownlinkProvider).sendGetDeviceTable();
    _show(r.message, r.ok);
  }

  Future<void> _unretire(TopologyNode node) async {
    final role = await _gate('reativar este dispositivo');
    if (role == null) return;
    final r = await ref.read(safrDownlinkProvider).sendUnretireDevice(node.mac);
    await ref.read(appDatabaseProvider).addAudit(
        role.auditName, 'device_unretire', {'mac': node.mac, 'ok': r.ok});
    if (r.ok) ref.read(safrDownlinkProvider).sendGetDeviceTable();
    _show(r.message, r.ok);
  }

  Future<void> _forget(TopologyNode node) async {
    final role = await _gate('esquecer este dispositivo');
    if (role == null) return;
    final r = await ref.read(safrDownlinkProvider).sendForgetDevice(node.mac);
    await ref.read(appDatabaseProvider).addAudit(
        role.auditName, 'device_forget', {'mac': node.mac, 'ok': r.ok});
    if (r.ok) {
      final db = ref.read(appDatabaseProvider);
      await (db.delete(db.meshDevices)..where((t) => t.mac.equals(node.mac)))
          .go();
      if (mounted) Navigator.pop(context);
      return;
    }
    _show(r.message, r.ok);
  }

  /// "Apagar da placa" (lifecycle §5 G, reworked 2026-10-29). A unit the
  /// board hears is told to erase itself (`DECOMMISSION`: it resets to setup
  /// mode) and, once the board has it retired, is removed from the
  /// installation ([_removeFromInstallation]). A unit that is not talking —
  /// no signal, or a battery unit that may already have been reset by hand
  /// and will never wake again — gets the choice: wait for it (the board
  /// erases it when it speaks) or remove it now. Removing deletes the
  /// board's record and this tablet's row; the mirror publishes the map
  /// without it, so every connected phone drops it too.
  Future<void> _decommission(TopologyNode node) async {
    final role = await _gate('apagar este dispositivo da placa');
    if (role == null || !mounted) return;
    final expected = deviceDisplayName(node);
    final ctrl = TextEditingController();
    // A mains unit the board hears right now can be erased on the spot. A
    // battery unit is only reached on its next wake, if it ever wakes; a
    // silent unit maybe never.
    final reachableNow = node.online && !node.isLeaf;
    final choice = await showDialog<_EraseChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.surfaceColor,
        title: const Text('Apagar da placa?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                reachableNow
                    ? 'O dispositivo apaga a própria configuração, volta ao '
                        'modo de instalação (LED branco piscando) e sai '
                        'desta instalação: a placa esquece o registro e as '
                        'centrais e telefones conectados deixam de mostrá-lo.'
                    : node.isLeaf && node.online
                        ? 'Dispositivo a bateria: a placa só o alcança quando '
                            'ele acordar (até 60 s). Se ele ainda está '
                            'instalado, "Apagar ao acordar". Se já foi '
                            'apagado à mão (reset de fábrica) ou retirado, '
                            'ele nunca mais acorda nesta rede: "Remover '
                            'agora" apaga o registro da placa e desta '
                            'central, e os telefones conectados deixam de '
                            'mostrá-lo.'
                        : 'Este dispositivo não fala com a rede '
                            '(${relativeTime(node.lastSeenAt)}). Se ele ainda '
                            'está instalado, "Apagar quando falar": a placa '
                            'o apaga assim que ele voltar. Se já foi apagado '
                            'à mão (reset de fábrica) ou retirado, "Remover '
                            'agora" apaga o registro da placa e desta '
                            'central, e os telefones conectados deixam de '
                            'mostrá-lo.',
                style: TextStyle(color: ctx.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 10),
              Text(
                'Para confirmar, digite exatamente: $expected',
                style: TextStyle(color: ctx.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(controller: ctrl, autofocus: true),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, _EraseChoice.cancel),
              child: const Text('Cancelar')),
          if (reachableNow)
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () => Navigator.pop(
                  ctx,
                  ctrl.text.trim() == expected
                      ? _EraseChoice.eraseNow
                      : _EraseChoice.wrongName),
              child: const Text('Apagar'),
            )
          else ...[
            OutlinedButton(
              onPressed: () => Navigator.pop(
                  ctx,
                  ctrl.text.trim() == expected
                      ? _EraseChoice.eraseWhenHeard
                      : _EraseChoice.wrongName),
              child: Text(node.isLeaf && node.online
                  ? 'Apagar ao acordar'
                  : 'Apagar quando falar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () => Navigator.pop(
                  ctx,
                  ctrl.text.trim() == expected
                      ? _EraseChoice.removeNow
                      : _EraseChoice.wrongName),
              child: const Text('Remover agora'),
            ),
          ],
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case null || _EraseChoice.cancel:
        return;
      case _EraseChoice.wrongName:
        _show('Nome não confere. Nada foi feito.', false);
        return;
      case _EraseChoice.removeNow:
        await _removeFromInstallation(node, role);
        return;
      case _EraseChoice.eraseNow || _EraseChoice.eraseWhenHeard:
        break;
    }
    final downlink = ref.read(safrDownlinkProvider);
    final r = await downlink.sendDecommission(node.mac);
    await ref.read(appDatabaseProvider).addAudit(
        role.auditName, 'device_decommission', {'mac': node.mac, 'ok': r.ok});
    if (!r.ok) {
      _show(r.message, false);
      return;
    }
    if (choice == _EraseChoice.eraseWhenHeard) {
      downlink.sendGetDeviceTable();
      _show(
          node.isLeaf
              ? 'Enviado. A placa apaga o dispositivo no próximo despertar; '
                  'depois, "Esquecer" remove o registro.'
              : 'Enviado. A placa apaga o dispositivo quando ele voltar a '
                  'falar; depois, "Esquecer" remove o registro.',
          true);
      return;
    }
    // The unit erases itself ~300 ms after the relayed command and reboots;
    // the board already holds it retired. Then it leaves the installation.
    // If the command never reached it, it keeps the code and comes back as
    // a newly discovered unit — visible, so the operator tries again.
    _show('Enviado. O dispositivo apaga a configuração e sai da instalação…',
        true);
    await Future<void>.delayed(const Duration(seconds: 3));
    if (!mounted) return;
    await _removeFromInstallation(node, role, retireFirst: false);
  }

  /// Removes [node] from the installation: retires it on the board (unless
  /// [retireFirst] is false because it already is), deletes its record
  /// there (`FORGET_DEVICE`) and this tablet's row. A row the board never
  /// held (tablet-only) is just dropped here. The mirror publishes the map
  /// on the row's disappearance: the connected phones drop it too.
  Future<void> _removeFromInstallation(TopologyNode node, EditorRole role,
      {bool retireFirst = true}) async {
    final downlink = ref.read(safrDownlinkProvider);
    final db = ref.read(appDatabaseProvider);
    var boardOk = node.boardState == null;
    if (!boardOk) {
      if (retireFirst && !node.retired) {
        final retire = await downlink.sendRetireDevice(node.mac);
        if (!retire.ok) {
          _show(
              'A placa não aposentou o dispositivo: ${retire.message}', false);
          return;
        }
      }
      final forget = await downlink.sendForgetDevice(node.mac);
      boardOk = forget.ok;
      if (!boardOk) {
        _show('A placa não removeu o registro: ${forget.message}', false);
        return;
      }
    }
    await db.addAudit(role.auditName, 'device_remove',
        {'mac': node.mac, 'board': node.boardState != null});
    await (db.delete(db.meshDevices)..where((t) => t.mac.equals(node.mac)))
        .go();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(appNotice(
        '${deviceDisplayName(node)} removido da instalação.',
        kind: AppNoticeKind.success,
      ));
    Navigator.pop(context);
  }
}

/// What the operator chose on "Apagar da placa?".
enum _EraseChoice {
  cancel,
  wrongName,

  /// A mains unit the board hears: erase it now, then remove it.
  eraseNow,

  /// Not reachable now: the board erases it when it speaks (pending).
  eraseWhenHeard,

  /// It will never speak again (reset by hand, taken away): remove the
  /// record from the board and this central now.
  removeNow,
}

// ── Pieces ───────────────────────────────────────────────────────────────────

/// One label table as a dropdown; 0 = none.
class _LabelPicker extends StatelessWidget {
  const _LabelPicker({
    required this.label,
    required this.none,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String none;
  final List<SafrLabel> options;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<int>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        DropdownMenuItem(value: 0, child: Text(none)),
        for (final l in options)
          DropdownMenuItem(value: l.id, child: Text(l.name)),
      ],
      onChanged: (v) => onChanged(v ?? 0),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.node, required this.onRename});

  final TopologyNode node;

  /// Null = view only: no edit button.
  final VoidCallback? onRename;

  @override
  Widget build(BuildContext context) {
    final hasName = node.name?.isNotEmpty == true;
    final stateColor = !node.online || node.alarmLatched
        ? AppColors.error
        : node.sleeping
            ? context.textSecondary
            : AppColors.success;

    return Row(
      children: [
        Padding(
          padding: const EdgeInsets.all(6),
          child: Opacity(
            opacity: node.stale ? deviceStaleOpacity : 1,
            // Its product's 3D model when it has one — drag to turn it —
            // the circle otherwise.
            child: DeviceModelAvatar(node: node, size: 72, interactive: true),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                deviceDisplayName(node),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  fontFamily: hasName ? null : 'monospace',
                ),
              ),
              if (node.zone != null || node.address != null)
                Text(
                  [node.address, node.zone].whereType<String>().join(' · '),
                  style: TextStyle(color: context.textSecondary, fontSize: 13),
                ),
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: stateColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: stateColor.withValues(alpha: 0.4), width: 0.7),
                ),
                child: Text(
                  node.alarmLatched ? 'Em alarme' : deviceStateLabel(node),
                  style: TextStyle(
                    color: stateColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (onRename != null)
          IconButton(
            tooltip: 'Nome e zona',
            onPressed: onRename,
            icon: Icon(Icons.edit_rounded, color: context.textSecondary),
          ),
      ],
    );
  }
}

/// A labelled fact; unlike InfoReadRow it wraps and takes a value colour.
class _Fact extends StatelessWidget {
  const _Fact({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.mono = false,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final bool mono;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final empty = value.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: context.borderColor.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: context.textSecondary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: context.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  empty ? '—' : value,
                  style: TextStyle(
                    color: empty
                        ? context.textSecondary.withValues(alpha: 0.4)
                        : valueColor ?? context.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    fontFamily: mono ? 'monospace' : null,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing! else const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class _EditButton extends StatelessWidget {
  const _EditButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Editar',
        onPressed: onTap,
        icon: Icon(Icons.edit_outlined,
            size: 17, color: context.textSecondary.withValues(alpha: 0.7)),
      );
}

class _CopyButton extends StatelessWidget {
  const _CopyButton({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Copiar',
        onPressed: () {
          Clipboard.setData(ClipboardData(text: value));
          ScaffoldMessenger.of(context).showSnackBar(
              appNotice('$label copiado.', kind: AppNoticeKind.copied));
        },
        icon: Icon(Icons.copy_rounded,
            size: 16, color: context.textSecondary.withValues(alpha: 0.7)),
      );
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: AppColors.warning.withValues(alpha: 0.45), width: 0.7),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded,
              size: 17, color: AppColors.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: AppColors.warning,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The device left the registry (forgotten, or the map was re-synced).
class _Gone extends StatelessWidget {
  const _Gone({required this.mac});
  final String mac;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.device_unknown_rounded,
                size: 48, color: context.textSecondary.withValues(alpha: 0.5)),
            const SizedBox(height: 12),
            Text(
              'Dispositivo não está mais na rede',
              style: TextStyle(
                color: context.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              mac,
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 12,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
