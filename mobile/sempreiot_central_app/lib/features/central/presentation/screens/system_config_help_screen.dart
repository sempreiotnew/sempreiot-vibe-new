import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/central_mirror_viewer.dart';
import '../../application/config_access_provider.dart';
import '../../application/credentials_admin_provider.dart';
import '../../application/serial_link_provider.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import '../widgets/sensor_limits_tab.dart';

/// The "?" of "Automação": what used to be tags and notes on
/// the screen itself — whether the Central answers on the cable, who
/// unlocked editing, that the internet is never needed, the safety floor
/// and how to read each view of "O que acontece". Read only.
class SystemConfigHelpScreen extends ConsumerWidget {
  const SystemConfigHelpScreen({super.key});

  static const keyLink = ValueKey('config-help-link');
  static const keyRole = ValueKey('config-help-role');
  static const keyFloor = ValueKey('config-help-floor');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = ref.watch(serialLinkProvider);
    final role = ref.watch(configEditorRoleProvider);
    final (linkText, linkColor) = switch (link) {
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
    // A user's phone viewing a central: the same screen, its own facts.
    final remote = ref.watch(mirrorViewOnlyProvider);
    final linkDown = ref.watch(configLinkDownProvider);
    final readOnly = ref.watch(configRoleBlockProvider);
    final level = ref.watch(viewedCentralLevelProvider);
    return Scaffold(
      backgroundColor: context.bgColor,
      appBar: AppBar(
        backgroundColor: context.surfaceColor,
        elevation: 0,
        iconTheme: IconThemeData(color: context.textPrimary),
        title: Text(
          'Sobre a automação',
          style: TextStyle(
            color: context.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Heading('Agora'),
                  if (remote) ...[
                    _Item(
                      key: keyLink,
                      icon: Icons.cloud_outlined,
                      color: linkDown == null
                          ? AppColors.success
                          : AppColors.error,
                      title: linkDown == null
                          ? 'Ao vivo pela internet'
                          : 'Só leitura agora',
                      text: linkDown ??
                          'O que se salva aqui vai para a Central, que faz a '
                              'alteração na placa e devolve a tabela. Com a '
                              'Central sem internet, dá para ver, mas não '
                              'para mudar: nada fica na fila.',
                    ),
                    _Item(
                      key: keyRole,
                      icon: readOnly == null
                          ? Icons.lock_open_rounded
                          : Icons.lock_outline_rounded,
                      color: readOnly == null
                          ? AppColors.secondary
                          : context.textSecondary,
                      title: readOnly == null
                          ? 'Edição liberada · ${level!.label}'
                          : 'Só leitura'
                              '${level == null ? '' : ' · ${level.label}'}',
                      text: 'Ver é para todos com acesso a esta Central. '
                          'Mudar é do Administrador e do Master. Cada '
                          'alteração fica registrada na Central com o seu '
                          'nome.',
                    ),
                  ],
                  if (!remote)
                    _Item(
                      key: keyLink,
                      icon: Icons.usb_rounded,
                      color: linkColor,
                      title: linkText,
                      text: 'Tudo o que se salva aqui vai para a Central pelo '
                          'cabo USB. Sem a Central conectada, dá para ver, mas '
                          'não para mudar.',
                    ),
                  if (!remote)
                    _Item(
                      key: keyRole,
                      icon: role == null
                          ? Icons.lock_outline_rounded
                          : Icons.lock_open_rounded,
                      color: role == null
                          ? context.textSecondary
                          : AppColors.secondary,
                      title: role == null
                          ? 'Edição bloqueada'
                          : 'Edição liberada · ${role.label}',
                      text: 'Ver é livre. Mudar pede o PIN do Master ou do '
                          'Nível 4.',
                    ),
                  const _Heading('Como funciona'),
                  _Item(
                    icon: Icons.wifi_off_rounded,
                    color: context.textSecondary,
                    title: 'Funciona sem internet',
                    text: 'Zonas, regras, ações e limites ficam guardados na '
                        'Central, que os executa sozinha. A internet só serve '
                        'para ver e mudar de longe.',
                  ),
                  const _Item(
                    key: keyFloor,
                    icon: Icons.shield_outlined,
                    color: AppColors.info,
                    title: 'Piso de segurança',
                    text: 'Sem nenhuma regra de incêndio ligada, a Central '
                        'toca todas as sirenes em qualquer alarme de '
                        'incêndio. Com regras de incêndio, são elas que '
                        'escolhem quem toca — um alarme que nenhuma regra '
                        'cobre não toca nada. Com a Central desligada, nada '
                        'toca ainda: o próximo passo do firmware acrescenta '
                        'isso.',
                  ),
                  _Item(
                    icon: Icons.inventory_2_outlined,
                    color: context.textSecondary,
                    title: 'Até $safrRuleCap regras',
                    text: 'É o que a Central guarda. Uma regra só vale '
                        'depois de confirmada pela Central.',
                  ),
                  const _Heading('O que acontece: como ler'),
                  _Item(
                    icon: Icons.notes_rounded,
                    color: context.textSecondary,
                    title: 'Frases',
                    text: 'Cada regra escrita como uma frase. É aqui que se '
                        'cria, edita, testa sem som e apaga uma regra.',
                  ),
                  _Item(
                    icon: Icons.account_tree_outlined,
                    color: context.textSecondary,
                    title: 'Fluxo de Regras',
                    text: 'Todas as regras desenhadas: quem dispara → a '
                        'regra → a ação → quem toca. Toque em uma regra para '
                        'abri-la. Em "Demonstração" o movimento só mostra '
                        'como cada regra funciona: nada é enviado. Quando '
                        'algo acontece de verdade, muda sozinho para "Ao '
                        'vivo" e mostra o que a Central e os dispositivos '
                        'informaram.',
                  ),
                  _Item(
                    icon: Icons.settings_rounded,
                    color: context.textSecondary,
                    title: 'Fluxo 3D',
                    text: 'As mesmas regras como máquinas, em avaliação ao '
                        'lado do Fluxo de Regras. Toque na máquina para abrir '
                        'a regra e em "+N" para ver todos os dispositivos '
                        'daquele grupo. Na demonstração, as regras na tela '
                        'se movem juntas e nada é enviado. Toque em um '
                        'dispositivo para ver o que ele causaria: o alarme '
                        'aparece com a palavra "Simulação". Sem essa '
                        'palavra, vermelho é só o que um dispositivo ou a '
                        'Central informou de verdade.',
                  ),
                  _Item(
                    icon: Icons.map_outlined,
                    color: context.textSecondary,
                    title: 'Mapa',
                    text: 'Os dispositivos por zona. Toque em um para ver '
                        'quem ele dispara ou por quem é acionado.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
        child: Text(
          text.toUpperCase(),
          style: TextStyle(
            color: context.textSecondary,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
      );
}

class _Item extends StatelessWidget {
  const _Item({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.surfaceColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.borderColor.withValues(alpha: 0.6)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 24, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: context.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    text,
                    style: TextStyle(
                      color: context.textSecondary,
                      fontSize: 14,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}
