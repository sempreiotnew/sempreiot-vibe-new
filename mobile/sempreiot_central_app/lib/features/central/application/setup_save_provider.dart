import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/labels/zone_in_use.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'cause_rules_provider.dart';
import 'central_mirror_viewer.dart';
import 'config_link.dart';
import 'credentials_admin_provider.dart';
import 'device_labels_provider.dart';
import 'safr_downlink_provider.dart';
import 'sensor_limits_provider.dart';
import 'topology_provider.dart';

// The installation as the Central keeps it — zones, endereçamentos, each
// unit's name, its zone and endereçamento, whether it is retired, its
// record — changed from the tablet and followed like the rules: the ACK,
// then the Central's own DEVICE_TABLE / LABEL_TABLE holding the change.
// The tablet never writes the change into its copy by itself: it would be
// confirming its own word.

/// What of the installation a save is about.
enum SetupWhat {
  /// A zone's or an endereçamento's name.
  label,

  /// A unit's name.
  name,

  /// A unit's (zone id, endereçamento id).
  place,

  /// Whether a unit is retired.
  retired,

  /// The unit's record on the Central: only ever deleted.
  record,
}

@immutable
class SetupKey {
  const SetupKey.label(SafrLabelKind this.kind, int this.id)
      : what = SetupWhat.label,
        mac = null;
  const SetupKey.unit(this.what, String this.mac)
      : kind = null,
        id = null;

  final SetupWhat what;
  final SafrLabelKind? kind;
  final int? id;
  final String? mac;

  @override
  bool operator ==(Object other) =>
      other is SetupKey &&
      other.what == what &&
      other.kind == kind &&
      other.id == id &&
      other.mac == mac;

  @override
  int get hashCode => Object.hash(what, kind, id, mac);
}

/// The saves of this session. A value is a `String` (a name), an
/// `(int, int)` (zone, endereçamento) or a `bool` (retired); null = deleted.
class SetupSaveController extends TableSaveController<SetupKey, Object> {
  /// The saves a table arrived for since the Central took them.
  final _fresh = <SetupKey>{};

  /// How long a unit told to erase itself has to do it, before the Central
  /// is told to forget it: it answers, waits about 300 ms and restarts.
  static const eraseTime = Duration(seconds: 3);

  SafrDownlink get _link => ref.read(safrDownlinkProvider);

  /// What a phone may change too ("Automação"); the rest is the tablet's.
  ConfigLink get _config => ref.read(configLinkProvider);

  Future<LifecycleResult> saveLabel(
          SafrLabelKind kind, int id, String name, EditorRole role,
          {String? actor}) =>
      _save(SetupKey.label(kind, id), name, role,
          () => _config.setLabel(kind, id, name),
          actor: actor);

  Future<LifecycleResult> deleteLabel(
          SafrLabelKind kind, int id, EditorRole role,
          {String? actor}) =>
      _save(SetupKey.label(kind, id), null, role, () async {
        final r = await _config.deleteLabel(kind, id);
        // The label table comes by itself; the retired units that still
        // carried it are let go on the Central too: its device table.
        if (r.ok) await askTable();
        return r;
      }, actor: actor);

  Future<LifecycleResult> rename(String mac, String name, EditorRole role) =>
      _save(SetupKey.unit(SetupWhat.name, mac), name, role,
          () => _link.sendSetDevice(mac, name));

  Future<LifecycleResult> place(
          String mac, int zoneId, int addressId, EditorRole role,
          {String? actor}) =>
      _save(SetupKey.unit(SetupWhat.place, mac), (zoneId, addressId), role,
          () => _config.place(mac, zoneId, addressId),
          actor: actor);

  Future<LifecycleResult> retire(String mac, EditorRole role) => _save(
      SetupKey.unit(SetupWhat.retired, mac),
      true,
      role,
      () => _link.sendRetireDevice(mac));

  Future<LifecycleResult> unretire(String mac, EditorRole role) => _save(
      SetupKey.unit(SetupWhat.retired, mac),
      false,
      role,
      () => _link.sendUnretireDevice(mac));

  /// Tells the unit to erase itself when the Central next hears it; the
  /// Central holds it retired from now on.
  Future<LifecycleResult> eraseWhenHeard(String mac, EditorRole role) => _save(
      SetupKey.unit(SetupWhat.retired, mac),
      true,
      role,
      () => _link.sendDecommission(mac));

  /// Takes the unit out of the installation: [erase] tells the unit itself
  /// to erase its setup first; else it is retired when it is not yet. Then
  /// the Central forgets it, and this tablet with it.
  Future<LifecycleResult> remove(String mac, EditorRole role,
          {bool erase = false}) =>
      _save(SetupKey.unit(SetupWhat.record, mac), null, role, () async {
        if (erase) {
          final r = await _link.sendDecommission(mac);
          if (!r.ok) return r;
          await Future<void>.delayed(eraseTime);
        } else if (_unit(mac)?.retired != true) {
          final r = await _link.sendRetireDevice(mac);
          if (!r.ok) return r;
        }
        final r = await _link.sendForgetDevice(mac);
        if (r.ok) {
          // Were the Central still to list it, its table brings it back.
          final db = ref.read(appDatabaseProvider);
          await (db.delete(db.meshDevices)..where((t) => t.mac.equals(mac)))
              .go();
        }
        return r;
      });

  Future<LifecycleResult> _save(SetupKey key, Object? value, EditorRole role,
      Future<LifecycleResult> Function() by,
      {String? actor}) {
    _fresh.remove(key);
    return send(key, value, role, by, actor: actor);
  }

  /// The Central's device table arrived complete and is stored.
  void deviceTableArrived() => _arrived((k) => k.mac != null);

  /// The Central's label table of [kind] arrived complete and is stored.
  void labelTableArrived(SafrLabelKind kind) => _arrived((k) => k.kind == kind);

  void _arrived(bool Function(SetupKey) covers) {
    for (final e in state.entries) {
      // One that came before the ACK may be from before the change.
      final s = e.value;
      if (s.ack != TableAck.waiting && s.centralAt == null && covers(e.key)) {
        _fresh.add(e.key);
      }
    }
    tableChanged();
  }

  TopologyNode? _unit(String mac) =>
      ref.read(topologyProvider).where((n) => n.mac == mac).firstOrNull;

  @override
  bool fresh(SetupKey id) =>
      // On a phone every table is the central's word, sent because it
      // changed: there is no arrival of the same one to wait for.
      ref.read(viewedCentralProvider) != null || _fresh.contains(id);

  @override
  Object? held(SetupKey id) {
    if (id.what == SetupWhat.label) {
      return ref.read(labelIndexProvider).name(id.kind!, id.id);
    }
    final n = _unit(id.mac!);
    if (n == null) return null;
    return switch (id.what) {
      SetupWhat.name => n.name,
      SetupWhat.place => (n.zoneId ?? 0, n.addressId ?? 0),
      SetupWhat.retired => n.retired,
      _ => n.boardState,
    };
  }

  @override
  void listenTable(void Function() onChange) {
    ref.listen<LabelIndex>(labelIndexProvider, (_, __) => onChange());
    ref.listen<List<TopologyNode>>(topologyProvider, (_, __) => onChange());
  }

  /// One request brings both: the device table, then the label tables. It
  /// does not come by itself after a change to a unit: asked for at once,
  /// and once for changes sent one right after the other.
  @override
  Future<void> askTable() => _config.askDevices();

  @override
  Duration get firstAsk => const Duration(milliseconds: 300);

  @override
  String refusalWords(SetupKey id, Object? value, SafrAckDetail d) {
    if (id.kind == SafrLabelKind.zone && d == SafrAckDetail.inUse) {
      // One code for three reasons: the tablet holds the same tables.
      return zoneInUseWords(
        zoneId: id.id!,
        zoneName: ref.read(labelIndexProvider).name(id.kind!, id.id) ?? '',
        limits: ref.read(limitTableProvider),
        rules: ref.read(ruleTableProvider),
        unitsShown: ref
            .read(topologyProvider)
            .where((n) => !n.retired && n.zoneId == id.id)
            .length,
      );
    }
    return switch (d) {
      SafrAckDetail.unknownMac => 'ela não conhece este dispositivo',
      SafrAckDetail.tableFull => 'a lista dela está cheia',
      SafrAckDetail.refused => 'o comando não vale para este dispositivo',
      SafrAckDetail.unknownId => 'uma zona ou endereçamento que ela não tem',
      _ => d.label,
    };
  }

  @override
  (String, Map<String, Object?>) auditOf(
      SetupKey id, Object? value, Object? before) {
    if (id.kind case final kind?) {
      return (
        value == null
            ? 'label_delete'
            : before == null
                ? 'label_create'
                : 'label_rename',
        {'kind': kind.name, 'id': id.id, 'name': value ?? before},
      );
    }
    final mac = {'mac': id.mac};
    return switch (value) {
      final String name => ('device_rename', {...mac, 'name': name}),
      (final int zone, final int address) => (
          'device_labels',
          {...mac, 'zone_id': zone, 'address_id': address}
        ),
      true => ('device_retire', mac),
      false => ('device_unretire', mac),
      _ => ('device_remove', mac),
    };
  }
}

final setupSaveProvider =
    NotifierProvider<SetupSaveController, Map<SetupKey, TableSave<Object>>>(
        SetupSaveController.new);
