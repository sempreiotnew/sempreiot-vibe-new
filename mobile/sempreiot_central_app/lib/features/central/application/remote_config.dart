import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../access/application/central_access_provider.dart';
import '../../access/domain/entities/access_level.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'cause_rules_provider.dart';
import 'central_mirror_config.dart';
import 'credentials_admin_provider.dart';
import 'device_labels_provider.dart';
import 'root_election_provider.dart';
import 'rules_view_provider.dart';
import 'safr_downlink_provider.dart';
import 'sensor_limits_provider.dart';
import 'setup_save_provider.dart';
import 'topology_provider.dart';

/// A phone's change of "Automação", carried out on the tablet
/// (docs/cloud/central-mirror.md §4.8). The same save as the tablet's own
/// screens — the same command to the board, the same table asked back, the
/// same audit line, written as `remote:<name>` — after the checks:
///
/// 1. who asked is the Identity ID in the command's topic (AWS lets a user
///    publish only under its own), and that user must be an accepted
///    **Administrador** (or Master) of this central;
/// 2. the board must be on the link; rules and actions do not move under a
///    fire alarm (`rulesFireLockText`), as on the tablet;
/// 3. the record must be one the board would take;
/// 4. the entry must still be what that phone showed when the user saved:
///    nobody overwrites somebody else's change without seeing it.
///
/// One at a time, in the order they came. Nothing is ever queued for later:
/// a change that cannot be made now is refused, with the reason.
class RemoteConfig {
  RemoteConfig(this._ref);
  final Ref _ref;

  static const notAdmin =
      'só um Administrador ou o Master desta Central altera a automação';
  static const noLink = 'ela está sem a placa (cabo USB)';
  static const noTable = 'ela ainda não recebeu as tabelas da placa';
  static const fireLock =
      'há alarme de incêndio ativo; rearme o alarme para alterar';
  static const changedMeanwhile =
      'isto mudou na Central enquanto você editava; confira e tente de novo';

  Future<void> _last = Future.value();

  Future<MirrorConfigAnswer> handle(
      String userIdentityId, MirrorConfigCommand command) {
    final answer = _last.then((_) => _handle(userIdentityId, command));
    _last = answer.then((_) {}, onError: (_) {});
    return answer;
  }

  Future<MirrorConfigAnswer> _handle(
      String userIdentityId, MirrorConfigCommand command) async {
    final user = await _ref
        .read(centralAccessRelationsProvider.notifier)
        .adminOf(userIdentityId);
    final by = 'remote:${command.name ?? user?.userSubId ?? userIdentityId}';
    final refused = user == null ? notAdmin : _refusal(command.change);
    if (refused != null) {
      _audit(by, {
        'user': userIdentityId,
        'change': '${command.change.runtimeType}',
        'reason': refused,
      });
      return MirrorConfigAnswer.refused(refused);
    }
    final role = user!.level == AccessLevel.master
        ? EditorRole.master
        : EditorRole.admin;
    final (r, words) = await _apply(command.change, role, by);
    if (r.ok) return const MirrorConfigAnswer.taken();
    return r.isSilent
        ? const MirrorConfigAnswer.silent(MirrorConfigAnswer.boardSilent)
        : MirrorConfigAnswer.refused(
            words ?? r.detail?.label ?? 'a placa não aceitou');
  }

  /// Why it is not even sent to the board; null = it is.
  String? _refusal(ConfigChange change) {
    if (!_ref.read(boardLinkUpProvider)) return noLink;
    switch (change) {
      case RuleChange(:final id, :final value, :final was):
        final table = _ref.read(ruleTableProvider);
        if (!table.known) return noTable;
        if (_ref.read(fireAlarmActiveProvider)) return fireLock;
        if (value?.problem case final problem?) return problem;
        return _moved(table.byId(id), was, value);
      case ActionChange(:final id, :final value, :final was):
        final table = _ref.read(actionTableProvider);
        if (!table.known) return noTable;
        if (_ref.read(fireAlarmActiveProvider)) return fireLock;
        if (value?.problem case final problem?) return problem;
        return _moved(table.user(id), was, value);
      case LimitChange(:final target, :final value, :final was, :final again):
        if (value != null && !value.isValid) return 'valores fora do permitido';
        final held = _ref.read(limitTableProvider).of(target);
        // One attempt more is for what the Central already holds.
        if (again) return held == value ? null : changedMeanwhile;
        return _moved(held, was, value);
      case LabelChange(:final kind, :final id, :final value, :final was):
        final index = _ref.read(labelIndexProvider);
        if (value != null) {
          if (id < 1 || id > 0xFFFF || value.trim().isEmpty) {
            return 'nome inválido';
          }
          if (safrNameTooLong(value)) return 'nome longo demais';
          if (index.of(kind).any((l) => l.id != id && l.name == value)) {
            return 'já existe "$value"';
          }
          if (index.name(kind, id) == null &&
              index.of(kind).length >= safrLabelCap) {
            return 'ela guarda até $safrLabelCap '
                '${kind.plural.toLowerCase()}';
          }
        }
        return _moved(index.name(kind, id), was, value);
      case PlaceChange(:final mac, :final value, :final was):
        final n =
            _ref.read(topologyProvider).where((n) => n.mac == mac).firstOrNull;
        if (n == null || n.layer == 0) {
          return 'ela não conhece este dispositivo';
        }
        final index = _ref.read(labelIndexProvider);
        if ((value.$1 != 0 &&
                index.name(SafrLabelKind.zone, value.$1) == null) ||
            (value.$2 != 0 &&
                index.name(SafrLabelKind.address, value.$2) == null)) {
          return 'uma zona ou endereçamento que ela não tem';
        }
        return _moved((n.zoneId ?? 0, n.addressId ?? 0), was, value);
    }
  }

  /// Another hand changed it since that phone last heard of it — unless it
  /// already is what is asked for (a save sent twice).
  static String? _moved(Object? held, Object? was, Object? value) =>
      held == was || held == value ? null : changedMeanwhile;

  /// Through the tablet's own saves: their answer, and their words for a
  /// refusal of the board.
  Future<(LifecycleResult, String?)> _apply(
      ConfigChange change, EditorRole role, String by) async {
    switch (change) {
      case RuleChange(:final id, :final value):
        final saves = _ref.read(ruleSaveProvider.notifier);
        final r = value == null
            ? await saves.remove(id, role, actor: by)
            : await saves.save(value, role, actor: by);
        return (r, _ref.read(ruleSaveProvider)[id]?.refusal);
      case ActionChange(:final id, :final value):
        final saves = _ref.read(actionSaveProvider.notifier);
        final r = value == null
            ? await saves.remove(id, role, actor: by)
            : await saves.save(value, role, actor: by);
        return (r, _ref.read(actionSaveProvider)[id]?.refusal);
      case LimitChange(:final target, :final value, :final again):
        final saves = _ref.read(limitSaveProvider.notifier);
        if (again && value != null) {
          final held = _ref.read(limitSaveProvider)[target]?.values;
          if (held == value) {
            final r = await saves.resend(target);
            if (r != null) return (r, null);
          }
        }
        final r = value == null
            ? await saves.remove(target, role, actor: by)
            : await saves.save(target, value, role, actor: by);
        return (r, _ref.read(limitSaveProvider)[target]?.refusal);
      case LabelChange(:final kind, :final id, :final value):
        final saves = _ref.read(setupSaveProvider.notifier);
        final r = value == null
            ? await saves.deleteLabel(kind, id, role, actor: by)
            : await saves.saveLabel(kind, id, value, role, actor: by);
        return (
          r,
          _ref.read(setupSaveProvider)[SetupKey.label(kind, id)]?.refusal
        );
      case PlaceChange(:final mac, :final value):
        final saves = _ref.read(setupSaveProvider.notifier);
        final r = await saves.place(mac, value.$1, value.$2, role, actor: by);
        return (
          r,
          _ref
              .read(setupSaveProvider)[SetupKey.unit(SetupWhat.place, mac)]
              ?.refusal
        );
    }
  }

  void _audit(String by, Map<String, Object?> detail) {
    _ref
        .read(appDatabaseProvider)
        .addAudit(by, 'config_remote_refused', detail)
        .catchError(
            (Object e) => debugPrint('[Automação] audit not written: $e'));
  }
}

final remoteConfigProvider = Provider<RemoteConfig>((ref) => RemoteConfig(ref));
