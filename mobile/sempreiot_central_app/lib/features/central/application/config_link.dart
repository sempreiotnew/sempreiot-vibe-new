import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/limits/sensor_limits.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'cause_rules_provider.dart';
import 'central_mirror_config.dart';
import 'central_mirror_viewer.dart';
import 'device_labels_provider.dart';
import 'safr_downlink_provider.dart';
import 'sensor_limits_provider.dart';
import 'topology_provider.dart';

/// The way a change of "Automação" goes to the Central: down the cable on
/// the tablet, through the cloud to the tablet on a user's phone. The
/// answer is the board's ACK (or why there is none); the confirmation is
/// always the Central's own table coming back, on both.
abstract interface class ConfigLink {
  Future<LifecycleResult> setRule(SafrRule rule);
  Future<LifecycleResult> deleteRule(int id);
  Future<LifecycleResult> setAction(SafrAction action);
  Future<LifecycleResult> deleteAction(int id);

  /// [again]: one attempt more of a save already made.
  Future<LifecycleResult> setLimit(LimitTarget target, SafrLimitValues values,
      {bool again = false});
  Future<LifecycleResult> deleteLimit(LimitTarget target);
  Future<LifecycleResult> setLabel(SafrLabelKind kind, int id, String name);
  Future<LifecycleResult> deleteLabel(SafrLabelKind kind, int id);
  Future<LifecycleResult> place(String mac, int zoneId, int addressId);

  /// The tables again, when the one that confirms a change did not come.
  Future<void> askRules();
  Future<void> askActions();
  Future<void> askLimits();
  Future<void> askDevices();
}

/// The tablet: SAFR commands to the board.
class CableConfigLink implements ConfigLink {
  CableConfigLink(this._ref);
  final Ref _ref;

  SafrDownlink get _link => _ref.read(safrDownlinkProvider);

  @override
  Future<LifecycleResult> setRule(SafrRule rule) => _link.sendSetRule(rule);
  @override
  Future<LifecycleResult> deleteRule(int id) => _link.sendDelRule(id);
  @override
  Future<LifecycleResult> setAction(SafrAction action) =>
      _link.sendSetAction(action);
  @override
  Future<LifecycleResult> deleteAction(int id) => _link.sendDelAction(id);
  @override
  Future<LifecycleResult> setLimit(LimitTarget target, SafrLimitValues values,
          {bool again = false}) =>
      _link.sendSetLimit(target.limit(values));
  @override
  Future<LifecycleResult> deleteLimit(LimitTarget target) =>
      _link.sendDelLimit(zoneId: target.zoneId, mac: target.mac);
  @override
  Future<LifecycleResult> setLabel(SafrLabelKind kind, int id, String name) =>
      _link.sendSetLabel(kind, id, name);
  @override
  Future<LifecycleResult> deleteLabel(SafrLabelKind kind, int id) =>
      _link.sendDelLabel(kind, id);
  @override
  Future<LifecycleResult> place(String mac, int zoneId, int addressId) =>
      _link.sendSetDeviceIds(mac, zoneId, addressId);

  @override
  Future<void> askRules() => _link.sendGetRules();
  @override
  Future<void> askActions() => _link.sendGetActions();
  @override
  Future<void> askLimits() => _link.sendGetLimits();
  @override
  Future<void> askDevices() => _link.sendGetDeviceTable();
}

/// A user's phone: the change on this account's own command topic; the
/// central checks who asks, makes the change and answers
/// (docs/cloud/central-mirror.md §4.8).
class MirrorConfigLink implements ConfigLink {
  MirrorConfigLink(this._ref);
  final Ref _ref;

  Future<LifecycleResult> _send(ConfigChange change) async {
    final a =
        await _ref.read(centralMirrorProvider.notifier).sendConfig(change);
    if (a.ok) return const LifecycleResult(true, SafrAckDetail.none);
    return a.silent
        ? LifecycleResult.silent(a.words!)
        : LifecycleResult.refused(a.words!);
  }

  @override
  Future<LifecycleResult> setRule(SafrRule rule) =>
      _send(RuleChange(rule.id, rule,
          was: _ref.read(ruleTableProvider).byId(rule.id)));
  @override
  Future<LifecycleResult> deleteRule(int id) =>
      _send(RuleChange(id, null, was: _ref.read(ruleTableProvider).byId(id)));
  @override
  Future<LifecycleResult> setAction(SafrAction action) =>
      _send(ActionChange(action.id, action,
          was: _ref.read(actionTableProvider).user(action.id)));
  @override
  Future<LifecycleResult> deleteAction(int id) => _send(
      ActionChange(id, null, was: _ref.read(actionTableProvider).user(id)));
  @override
  Future<LifecycleResult> setLimit(LimitTarget target, SafrLimitValues values,
          {bool again = false}) =>
      _send(LimitChange(target, values,
          was: _ref.read(limitTableProvider).of(target), again: again));
  @override
  Future<LifecycleResult> deleteLimit(LimitTarget target) => _send(
      LimitChange(target, null, was: _ref.read(limitTableProvider).of(target)));
  @override
  Future<LifecycleResult> setLabel(SafrLabelKind kind, int id, String name) =>
      _send(LabelChange(kind, id, name,
          was: _ref.read(labelIndexProvider).name(kind, id)));
  @override
  Future<LifecycleResult> deleteLabel(SafrLabelKind kind, int id) =>
      _send(LabelChange(kind, id, null,
          was: _ref.read(labelIndexProvider).name(kind, id)));
  @override
  Future<LifecycleResult> place(String mac, int zoneId, int addressId) {
    final n =
        _ref.read(topologyProvider).where((n) => n.mac == mac).firstOrNull;
    return _send(PlaceChange(mac, (zoneId, addressId),
        was: (n?.zoneId ?? 0, n?.addressId ?? 0)));
  }

  // The central asks its board by itself; the phone asks the central for
  // what it holds now, all in one.
  Future<void> _ask() async =>
      _ref.read(centralMirrorProvider.notifier).askAgain();

  @override
  Future<void> askRules() => _ask();
  @override
  Future<void> askActions() => _ask();
  @override
  Future<void> askLimits() => _ask();
  @override
  Future<void> askDevices() => _ask();
}

final configLinkProvider = Provider<ConfigLink>((ref) =>
    ref.watch(viewedCentralProvider) == null
        ? CableConfigLink(ref)
        : MirrorConfigLink(ref));
