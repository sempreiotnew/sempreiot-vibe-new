import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../../../shared/widgets/encrypted_share_dialog.dart';
import '../../../../shared/widgets/passphrase_dialog.dart';
import '../../../access/presentation/screens/qr_scanner_screen.dart';
import '../../../installation/domain/entities/installation.dart';
import '../../../installation/domain/services/installation_generator.dart';
import '../../../provisioning/domain/entities/device_qr_payload.dart';
import '../../../provisioning/domain/services/provisioning_crypto.dart';
import '../../application/central_installation_provider.dart';
import '../../application/credentials_admin_provider.dart';
import '../../application/device_labels_provider.dart';
import '../../application/safr_downlink_provider.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import '../../application/setup_save_provider.dart';
import '../../application/topology_provider.dart';
import '../widgets/device_detail_widgets.dart';
import '../widgets/editor_gate.dart';
import '../widgets/table_send_sheet.dart';
import 'devices_screen.dart';
import '../../../../shared/widgets/app_notice.dart';

/// CENTRAL mode: which installation this tablet belongs to. The code reaches
/// the tablet from an installer's encrypted share (QR or pasted text,
/// lifecycle §2) — or from the board itself over the board link (GET_CODE,
/// lifecycle §4.1). Gated by the Master / Nível 4 PIN (lifecycle §7).
class CentralInstallationScreen extends ConsumerStatefulWidget {
  const CentralInstallationScreen({super.key});

  @override
  ConsumerState<CentralInstallationScreen> createState() =>
      _CentralInstallationScreenState();
}

class _CentralInstallationScreenState
    extends ConsumerState<CentralInstallationScreen> {
  EditorRole? _role;

  Future<void> _audit(String action, Map<String, Object?> detail) =>
      ref.read(appDatabaseProvider).addAudit(
            _role?.auditName ?? 'system',
            action,
            detail,
          );

  Future<void> _import(String raw, {String? passphrase}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final parsed = await ref
          .read(centralInstallationProvider.notifier)
          .import(raw, passphrase: passphrase);
      await _audit('installation_import', {
        'system_id': parsed.installation.systemId,
        'name': parsed.installation.displayName,
        'legacy_plaintext': parsed.legacyPlaintext,
      });
      messenger.showSnackBar(appNotice(
        parsed.legacyPlaintext
            ? 'Instalação "${parsed.installation.displayName}" vinculada a '
                'partir de um backup antigo SEM senha. Peça ao instalador '
                'para usar "Compartilhar" na versão atual do app.'
            : 'Instalação "${parsed.installation.displayName}" vinculada.',
        kind: parsed.legacyPlaintext
            ? AppNoticeKind.warning
            : AppNoticeKind.success,
        duration: Duration(seconds: parsed.legacyPlaintext ? 8 : 4),
      ));
    } on PassphraseRequired {
      if (!mounted) return;
      final passphrase = await showPassphraseDialog(
        context,
        title: 'Senha da instalação',
        message: 'Digite a senha que o instalador definiu ao compartilhar.',
        actionLabel: 'Vincular',
      );
      if (!mounted || passphrase == null) return;
      await _import(raw, passphrase: passphrase);
    } on FormatException catch (e) {
      messenger.showSnackBar(appNotice(e.message, kind: AppNoticeKind.error));
    }
  }

  Future<void> _scan() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const QrScannerScreen(
          hint: 'Aponte para o QR "Compartilhar" do app do instalador',
        ),
      ),
    );
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    await _import(scanned);
  }

  Future<void> _paste() async {
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.surfaceColor,
        title: const Text('Colar código da instalação'),
        content: TextField(
          controller: controller,
          maxLines: 8,
          autofocus: true,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          decoration: const InputDecoration(
            hintText: '{"v":2,"kdf":"pbkdf2-sha256",...}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Vincular'),
          ),
        ],
      ),
    );
    if (!mounted || raw == null || raw.trim().isEmpty) return;
    await _import(raw);
  }

  Future<void> _share(Installation installation) async {
    final passphrase = await showPassphraseDialog(
      context,
      title: 'Compartilhar instalação',
      message: 'Defina uma senha e diga-a ao instalador. O QR só abre com ela.',
      confirm: true,
      actionLabel: 'Gerar QR',
    );
    if (!mounted || passphrase == null) return;
    final envelope = ref
        .read(centralInstallationProvider.notifier)
        .exportEncrypted(passphrase);
    await _audit('installation_share', {'system_id': installation.systemId});
    if (!mounted) return;
    await showEncryptedShareDialog(
      context,
      title: 'Compartilhar "${installation.displayName}"',
      envelope: envelope,
    );
  }

  /// The board sticker: scanned when this tablet has a camera, else typed.
  Future<DeviceQrPayload?> _askBoardSticker(String why) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: ctx.surfaceColor,
        title: const Text('Etiqueta da placa'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Text(why,
                style: TextStyle(color: ctx.textSecondary, fontSize: 13)),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'scan'),
            child: const Text('Escanear a etiqueta (câmera)'),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'type'),
            child: const Text('Digitar id e pop da etiqueta'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return null;
    if (choice == 'scan') {
      final raw = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          builder: (_) =>
              const QrScannerScreen(hint: 'Aponte para a etiqueta da PLACA'),
        ),
      );
      if (raw == null) return null;
      final parsed = DeviceQrPayload.tryParse(raw);
      if (parsed == null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(appNotice(
          'Isto não é uma etiqueta de dispositivo.',
          kind: AppNoticeKind.error,
        ));
      }
      return parsed;
    }
    final idCtrl = TextEditingController();
    final popCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.surfaceColor,
        title: const Text('Etiqueta da placa'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: idCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: 'id', hintText: 'ex.: dev-1a2b3c4d'),
            ),
            TextField(
              controller: popCtrl,
              decoration: const InputDecoration(
                  labelText: 'pop', hintText: '16+ caracteres'),
              onSubmitted: (_) => Navigator.pop(ctx, true),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continuar')),
        ],
      ),
    );
    if (ok != true) return null;
    final id = idCtrl.text.trim();
    final pop = popCtrl.text.trim();
    if (id.isEmpty || pop.length < 8) return null;
    return DeviceQrPayload(id: id, mac: '', pop: pop);
  }

  /// Lifecycle §4.1: pull the code from the board over the board link, no camera needed.
  Future<void> _readCodeFromBoard() async {
    final sticker = await _askBoardSticker(
        'A placa só entrega o código a quem prova ter a etiqueta dela. '
        'Digite (ou escaneie) o id e o pop impressos na placa.');
    if (sticker == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final key =
        ProvisioningCrypto.deriveSetupKey(id: sticker.id, pop: sticker.pop);
    messenger.showSnackBar(appNotice('Pedindo o código à placa…'));
    final code = await ref.read(safrDownlinkProvider).sendGetCode(key);
    if (!mounted) return;
    if (code == null) {
      messenger.showSnackBar(appNotice(
        'A placa não respondeu. Confira o cabo da placa, o pop da etiqueta '
        'e se a placa já foi configurada (LED magenta).',
        kind: AppNoticeKind.error,
        duration: const Duration(seconds: 8),
      ));
      return;
    }
    final installation = Installation(
      localId: InstallationGenerator.newLocalId(),
      displayName:
          code.name.isNotEmpty ? code.name : 'Instalação ${code.systemId}',
      systemId: code.systemId,
      netSsid: code.netSsid,
      netPsk: code.netPsk,
      safrPskHex:
          code.safrPsk.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      channel: code.channel,
      meshId: code.meshId,
      addresses: const [],
      createdAt: DateTime.now().toUtc(),
    );
    await ref.read(centralInstallationProvider.notifier).adopt(installation);
    await _audit('installation_from_board',
        {'system_id': code.systemId, 'name': code.name});
    messenger.showSnackBar(appNotice(
      'Código lido da placa: "${installation.displayName}" vinculada.',
      kind: AppNoticeKind.success,
    ));
  }

  /// Lifecycle §5 B (Case B): this central creates the code. Nothing goes
  /// over the cable: the code is stored here, the QR is shown at once, and
  /// the installer's phone provisions the board like any other unit from
  /// that QR (sticker → setup network → /provision). The previous
  /// installation's units are forgotten by the adopt.
  Future<void> _create() async {
    final nameCtrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.surfaceColor,
        title: const Text('Criar instalação'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              maxLength: 32,
              decoration:
                  const InputDecoration(labelText: 'Nome da instalação'),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
            const SizedBox(height: 8),
            Text(
              'Esta central gera o código da instalação e mostra o QR. '
              'Com ele, o app do instalador configura a placa e cada '
              'dispositivo. Os dispositivos da instalação anterior são '
              'apagados desta central.',
              style: TextStyle(color: ctx.textSecondary, fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, nameCtrl.text),
              child: const Text('Criar')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final installation =
        InstallationGenerator.generate(displayName: name.trim());
    await ref.read(centralInstallationProvider.notifier).adopt(installation);
    await _audit('installation_create_case_b', {
      'system_id': installation.systemId,
      'name': installation.displayName,
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(appNotice(
      '"${installation.displayName}" criada. Defina uma senha '
      'para o QR e escaneie-o no app do instalador.',
      kind: AppNoticeKind.success,
      duration: const Duration(seconds: 6),
    ));
    await _share(installation);
  }

  void _openDevices() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (ctx) => Scaffold(
        backgroundColor: ctx.bgColor,
        appBar: AppBar(
          backgroundColor: ctx.barColor,
          foregroundColor: ctx.textPrimary,
          elevation: 0,
          title: const Text('Dispositivos da instalação',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ),
        body: const SafeArea(child: DevicesScreen()),
      ),
    ));
  }

  /// Lifecycle §5 J: after a board swap, push everything this tablet knows
  /// — the zone / endereçamento tables first (protocol §14.1: the board
  /// refuses an id it does not hold), then every name, then every unit's
  /// ids.
  Future<void> _resendNames() async {
    final role = _role;
    if (role == null) return;
    final labels = ref.read(labelIndexProvider);
    final saves = ref.read(setupSaveProvider.notifier);
    // Taken before anything is sent: each answer of the Central replaces
    // this tablet's lists with its own, still incomplete.
    final items = <TableSendItem>[
      for (final kind in SafrLabelKind.values)
        for (final l in labels.of(kind))
          TableSendItem(
            id: SetupKey.label(kind, l.id),
            title: '${kind.singular}: ${l.name}',
            icon: kind == SafrLabelKind.zone
                ? Icons.grid_view_rounded
                : Icons.place_outlined,
            send: () => saves.saveLabel(kind, l.id, l.name, role),
          ),
    ];
    int known(SafrLabelKind kind, int? id) =>
        labels.name(kind, id) == null ? 0 : id!;
    for (final n in ref.read(topologyProvider)) {
      final name = n.name;
      if (n.layer == 0 || name == null || name.isEmpty) continue;
      items.add(TableSendItem(
        id: SetupKey.unit(SetupWhat.name, n.mac),
        title: 'Nome: $name',
        node: n,
        send: () => saves.rename(n.mac, name, role),
      ));
      // An id the Central does not hold would be refused.
      final zoneId = known(SafrLabelKind.zone, n.zoneId);
      final addressId = known(SafrLabelKind.address, n.addressId);
      if (zoneId == 0 && addressId == 0) continue;
      items.add(TableSendItem(
        id: SetupKey.unit(SetupWhat.place, n.mac),
        title: 'Zona e endereçamento: $name',
        node: n,
        send: () => saves.place(n.mac, zoneId, addressId, role),
      ));
    }
    if (items.isEmpty) {
      showAppNotice(context, 'Esta central ainda não conhece nenhum nome.',
          kind: AppNoticeKind.info);
      return;
    }
    final confirmed = await showTableSendSheet(
      context,
      title: 'Reenviando nomes, zonas e endereçamentos',
      note: 'Tudo fica guardado na Central, que envia a cada dispositivo o '
          'nome dele.',
      saves: setupSaveProvider,
      items: items,
    );
    await _audit('installation_resend_names',
        {'sent': items.length, 'confirmed': confirmed});
    if (!mounted || !confirmed) return;
    showAppNotice(context, 'Tudo confirmado pela Central.',
        kind: AppNoticeKind.success);
  }

  Future<void> _clear(Installation installation) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.surfaceColor,
        title: const Text('Desvincular instalação?'),
        content: const Text(
            'A central volta à identidade de bancada e deixa de aceitar os '
            'quadros desta instalação até vincular de novo. Todos os '
            'dispositivos, zonas, endereçamentos e eventos desta instalação '
            'são apagados desta central.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Desvincular'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(centralInstallationProvider.notifier).clear();
      await _audit('installation_unlink', {'system_id': installation.systemId});
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_role == null) {
      return Scaffold(
        backgroundColor: context.bgColor,
        appBar: AppBar(
          backgroundColor: context.barColor,
          foregroundColor: context.textPrimary,
          elevation: 0,
          title: const Text('Instalação',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ),
        body: EditorGate(
          subtitle: 'Digite o PIN Master ou o PIN de Nível 4\n'
              'para ver ou alterar a instalação desta central.',
          onUnlocked: (r) => setState(() => _role = r),
        ),
      );
    }

    final async = ref.watch(centralInstallationProvider);
    final installation = async.valueOrNull;

    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        backgroundColor: context.barColor,
        foregroundColor: context.textPrimary,
        elevation: 0,
        title: const Text('Instalação',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ),
      body: async.isLoading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (installation == null)
                        _EmptyCard()
                      else
                        _InstallationCard(installation: installation),
                      if (installation != null) ...[
                        const SizedBox(height: 24),
                        const InfoSectionHeader('DISPOSITIVOS'),
                        const SizedBox(height: 10),
                        InfoCard(children: [
                          const _DevicesSummary(),
                          const InfoRowDivider(),
                          InfoActionRow(
                            label: 'Ver dispositivos',
                            hint: 'Todos os dispositivos desta instalação',
                            icon: Icons.devices_rounded,
                            onTap: _openDevices,
                          ),
                          const InfoRowDivider(),
                          InfoActionRow(
                            label: 'Reenviar nomes à placa',
                            hint: 'Depois de trocar a placa: nomes, zonas e '
                                'endereçamentos que esta central conhece',
                            icon: Icons.send_rounded,
                            onTap: _resendNames,
                          ),
                        ]),
                        const SizedBox(height: 24),
                        const InfoSectionHeader('COMPARTILHAR'),
                        const SizedBox(height: 10),
                        InfoCard(children: [
                          InfoActionRow(
                            label: 'Compartilhar com um instalador',
                            hint: 'QR protegido por uma senha que você define',
                            icon: Icons.share_rounded,
                            onTap: () => _share(installation),
                          ),
                        ]),
                      ],
                      const SizedBox(height: 24),
                      InfoSectionHeader(installation == null
                          ? 'VINCULAR UMA INSTALAÇÃO'
                          : 'TROCAR DE INSTALAÇÃO'),
                      const SizedBox(height: 10),
                      InfoCard(children: [
                        InfoActionRow(
                          label: 'Escanear QR do instalador',
                          hint: 'O QR "Compartilhar" do app do instalador',
                          icon: Icons.qr_code_scanner_rounded,
                          onTap: _scan,
                        ),
                        const InfoRowDivider(),
                        InfoActionRow(
                          label: 'Colar código compartilhado',
                          hint: 'O texto "Compartilhar" do app do instalador',
                          icon: Icons.content_paste_rounded,
                          onTap: _paste,
                        ),
                        const InfoRowDivider(),
                        InfoActionRow(
                          label: 'Ler código da placa',
                          hint: 'Placa já configurada: pede o id e o pop '
                              'da etiqueta dela',
                          icon: Icons.developer_board_rounded,
                          onTap: _readCodeFromBoard,
                        ),
                        const InfoRowDivider(),
                        InfoActionRow(
                          label: 'Criar instalação nesta central',
                          hint: 'Esta central gera o código e mostra o QR; '
                              'o app do instalador configura a placa e os '
                              'dispositivos com ele',
                          icon: Icons.add_circle_outline_rounded,
                          onTap: _create,
                        ),
                      ]),
                      if (installation != null) ...[
                        const SizedBox(height: 24),
                        InfoCard(children: [
                          InfoActionRow(
                            label: 'Desvincular',
                            hint: 'Volta à identidade de bancada e apaga os '
                                'dispositivos desta instalação',
                            icon: Icons.link_off_rounded,
                            destructive: true,
                            onTap: () => _clear(installation),
                          ),
                        ]),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// How many units the board knows for this installation, by state.
class _DevicesSummary extends ConsumerWidget {
  const _DevicesSummary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final units = ref.watch(topologyProvider).where((n) => n.layer > 0);
    final retired = units.where((n) => n.retired).length;
    final active = units.where((n) => !n.retired);
    final online = active.where((n) => n.online).length;
    final silent = active.length - online;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Wrap(
        spacing: 20,
        runSpacing: 10,
        children: [
          _Count(
              value: active.length,
              label: 'ativos',
              color: context.textPrimary),
          _Count(value: online, label: 'online', color: AppColors.success),
          _Count(
              value: silent,
              label: 'sem comunicação',
              color: silent > 0 ? AppColors.warning : context.textSecondary),
          if (retired > 0)
            _Count(
                value: retired,
                label: 'aposentados',
                color: context.textSecondary),
        ],
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({required this.value, required this.label, required this.color});
  final int value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text.rich(TextSpan(children: [
      TextSpan(
          text: '$value ',
          style: TextStyle(
              color: color, fontSize: 18, fontWeight: FontWeight.w700)),
      TextSpan(
          text: label,
          style: TextStyle(color: context.textSecondary, fontSize: 12.5)),
    ]));
  }
}

class _EmptyCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Nenhuma instalação vinculada. A central está usando a '
              'identidade de bancada e vai rejeitar os quadros da placa '
              'provisionada. Se a placa já foi configurada, toque em '
              '"Ler código da placa" e digite o pop da etiqueta dela. Se a '
              'instalação ainda não existe, "Criar instalação nesta central" '
              'e configure a placa pelo app do instalador com o QR.',
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _InstallationCard extends StatelessWidget {
  const _InstallationCard({required this.installation});
  final Installation installation;

  @override
  Widget build(BuildContext context) {
    final systemIdHex =
        '0x${installation.systemId.toRadixString(16).padLeft(4, '0').toUpperCase()}';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.hub_rounded, color: AppColors.secondary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  installation.displayName,
                  style: TextStyle(
                    color: context.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _Row(label: 'SYSTEM_ID', value: systemIdHex),
          _Row(label: 'NET_SSID', value: installation.netSsid),
          _Row(label: 'CHANNEL', value: '${installation.channel}'),
          _Row(label: 'MESH_ID', value: '${installation.meshId}'),
          const _Row(label: 'CHAVE SAFR', value: 'presente (16 bytes)'),
          _Row(
              label: 'ENDEREÇAMENTOS',
              value: '${installation.addresses.length}'),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(color: context.textSecondary, fontSize: 13)),
          Text(value,
              style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 13,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
