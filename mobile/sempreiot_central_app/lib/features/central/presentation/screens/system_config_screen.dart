import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/credentials_admin_provider.dart';
import '../../application/serial_link_provider.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import '../widgets/sensor_limit_widgets.dart';
import '../widgets/sensor_limits_tab.dart';
import 'labels_screen.dart';

/// "Configuração do sistema" (phase 4 brief §9.4): what the Central keeps
/// and runs — Zonas and Limites dos sensores (the rules and Ações tabs come
/// with their slices). Everything goes to the Central over the USB cable;
/// the internet is never needed. Viewing is open; changing asks for the
/// Master or Nível 4 PIN. No dialog: inline panels and full screens only.
class SystemConfigScreen extends ConsumerWidget {
  const SystemConfigScreen({super.key, this.initialTab = 0});

  /// 0 Zonas · 1 Limites dos sensores.
  final int initialTab;

  static const keyLinkChip = ValueKey('config-link-chip');

  /// The chips go beside the title from this width; under it otherwise.
  static const _chipsInBarWidth = 960.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    return DefaultTabController(
      length: 2,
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
                'Configuração do sistema',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                'Zonas e limites · guardados na Central',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: context.textSecondary, fontSize: 12.5),
              ),
            ],
          ),
          actions: [
            if (width >= _chipsInBarWidth)
              const Padding(
                padding: EdgeInsets.only(right: 16),
                child: Center(child: _HeaderChips()),
              ),
          ],
          bottom: TabBar(
            labelColor: context.textPrimary,
            unselectedLabelColor: context.textSecondary,
            indicatorColor: AppColors.secondary,
            indicatorWeight: 3,
            labelStyle:
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
            tabs: const [
              Tab(text: 'Zonas'),
              Tab(text: 'Limites dos sensores'),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              if (width < _chipsInBarWidth)
                Container(
                  width: double.infinity,
                  color: context.bgColor,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: const SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: _HeaderChips(),
                  ),
                ),
              const Expanded(
                child: TabBarView(
                  children: [
                    LabelsBody(kind: SafrLabelKind.zone),
                    SensorLimitsTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Whether the Central answers on the cable, that the internet is not
/// needed, and who unlocked editing.
class _HeaderChips extends ConsumerWidget {
  const _HeaderChips();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref.watch(serialLinkProvider);
    final role = ref.watch(configEditorRoleProvider);
    final (text, color) = switch (link) {
      SerialLinkStatus.connected => (
          'Central conectada (USB)',
          AppColors.success
        ),
      SerialLinkStatus.connecting => (
          'Conectando à Central…',
          AppColors.warning
        ),
      SerialLinkStatus.stalled => ('Central sem resposta', AppColors.trouble),
      SerialLinkStatus.disconnected || SerialLinkStatus.error => (
          'Central desconectada',
          AppColors.error
        ),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConfigChip(
          key: SystemConfigScreen.keyLinkChip,
          text: text,
          color: color,
          dot: true,
        ),
        const SizedBox(width: 8),
        ConfigChip(
          text: 'Funciona sem internet',
          color: context.textSecondary,
          icon: Icons.wifi_off_rounded,
        ),
        if (role != null) ...[
          const SizedBox(width: 8),
          ConfigChip(
            text: 'Edição liberada · ${role.label}',
            color: AppColors.secondary,
            icon: Icons.lock_open_rounded,
          ),
        ],
      ],
    );
  }
}
