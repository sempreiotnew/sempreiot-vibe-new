import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../access/application/user_access_provider.dart';
import '../../access/domain/entities/access_level.dart';
import 'central_mirror_viewer.dart';
import 'credentials_admin_provider.dart';
import 'serial_link_provider.dart';

// Who may change "Automação", and why not right now. On the tablet: anyone
// with the Master or Nível 4 PIN, with the cable in. On a user's phone
// viewing a central: only who was granted Administrador or Master there —
// the account's level stands for the PIN — and only while the central is
// on line, because it is the central that makes the change. The central
// checks the level again on its side, from who AWS says asked.

/// The level this account was granted on the central being viewed; null =
/// no central open, or no accepted access to it.
final viewedCentralLevelProvider = Provider<AccessLevel?>((ref) {
  final id = ref.watch(viewedCentralProvider);
  if (id == null) return null;
  for (final c in ref.watch(savedCentralsProvider)) {
    if (c.identityId == id) return c.status == 'ACCEPTED' ? c.level : null;
  }
  return null;
});

/// The same level as an editor's role; null = it only looks.
final viewedEditorRoleProvider =
    Provider<EditorRole?>((ref) => switch (ref.watch(
          viewedCentralLevelProvider,
        )) {
          AccessLevel.master => EditorRole.master,
          AccessLevel.level4 => EditorRole.admin,
          _ => null,
        });

/// The Central cannot be reached: said where a table would be loading or
/// changed. Null while it can.
final configLinkDownProvider = Provider.autoDispose<String?>((ref) {
  if (ref.watch(viewedCentralProvider) == null) {
    return ref.watch(serialLinkProvider) == SerialLinkStatus.connected
        ? null
        : 'Central desconectada: só leitura. Conecte o cabo USB para '
            'alterar.';
  }
  final (connected, online, seen, up) = ref.watch(centralMirrorProvider.select(
      (v) => (v.connected, v.centralOnline, v.snapshotAt != null, v.linkUp)));
  if (!connected) {
    return 'Sem conexão com a nuvem: só leitura.';
  }
  if (!online) {
    return 'Central sem conexão com a internet: só leitura. Quem faz as '
        'alterações é ela.';
  }
  if (!seen) return 'Conectando à Central…';
  if (!up) {
    return 'A Central está sem a placa (cabo USB): só leitura.';
  }
  return null;
});

/// This account only looks; null = it may change. Always null on the
/// tablet, where the PIN decides.
final configRoleBlockProvider = Provider.autoDispose<String?>((ref) {
  if (ref.watch(viewedCentralProvider) == null ||
      ref.watch(viewedEditorRoleProvider) != null) {
    return null;
  }
  final level = ref.watch(viewedCentralLevelProvider);
  return 'Só leitura: seu acesso a esta Central é '
      '${level == null ? 'de visualização' : '"${level.label}"'}. Só um '
      'Administrador ou o Master altera a automação.';
});

/// Why nothing here can be changed right now — the link, then the level;
/// null = it can.
final configEditBlockProvider = Provider.autoDispose<String?>((ref) =>
    ref.watch(configLinkDownProvider) ?? ref.watch(configRoleBlockProvider));
