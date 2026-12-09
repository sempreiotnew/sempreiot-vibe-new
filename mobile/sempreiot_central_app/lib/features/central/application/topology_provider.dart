import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/safr/safr_product.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'board_signal_provider.dart';
import 'central_mirror_viewer.dart';
import 'device_labels_provider.dart';
import 'device_readings_provider.dart';
import 'ota_rollout_controller.dart';
import 'ota_rollout_report.dart';
import 'serial_link_provider.dart';
import 'supervision_provider.dart';

/// One node of the mesh graph shown in the Rede Mesh screen.
class TopologyNode {
  const TopologyNode({
    required this.mac,
    required this.role,
    required this.layer,
    required this.parentMac,
    required this.rssi,
    required this.batteryPct,
    required this.online,
    required this.lastSeenAt,
    required this.alarmLatched,
    this.alarmLatchedAt,
    this.name,
    this.zone,
    this.address,
    this.zoneId,
    this.addressId,
    this.boardState,
    this.boardFlags = 0,
    this.parentCandidates = const [],
    this.productCode,
    this.hwRev,
    this.fwVersion,
    this.updating = false,
    this.heard = true,
    this.awaitingSignal = false,
    this.dlHeard,
    this.boardRssi,
    this.suggestedRoot = false,
    this.tempTenths,
    this.humidityPct,
    this.readingAt,
    this.tempRising = false,
    this.alarmCode,
    this.alarmTempTenths,
    this.sensorWet = false,
    this.caps,
    this.limitWarnings = 0,
    this.sounderMode,
  });

  /// v3.18 (protocol §7.3 OUT_STATE bits 4–6): what the unit's sounder is
  /// doing, in its own last heartbeat — the SOUND MODE (0 silent · 1
  /// evacuate · 2 alert · 3 chirp). Null = it does not say. "Tocando" on
  /// any screen comes from this and from nothing else.
  final int? sounderMode;

  /// It has a sounder (§14.6 item 3): CAPS bit 3, or — CAPS not stated —
  /// its product is the siren or the bench devkit.
  bool get hasSounder => SafrCaps.hasSounder(caps, productCode);

  /// Its sounder is ringing an alarm sound right now (evacuate or alert —
  /// never the test chirp), by its own word and only while it is heard.
  /// What blinks its LED red fast (`SIOT_LED_RED_SOUND_BLINK`).
  bool get ringing => online && (sounderMode == 1 || sounderMode == 2);

  /// What it is playing right now, by its own word and only while it is
  /// heard: "evacuação" / "alerta" / "bipe". Null = silent, not known, or
  /// not heard.
  String? get soundingWord => online && sounderMode != null && sounderMode != 0
      ? switch (sounderMode) {
          1 => 'evacuação',
          2 => 'alerta',
          3 => 'bipe',
          _ => null,
        }
      : null;

  /// v3.17 CAPS (protocol §7.11): what the unit can do; null = not stated.
  final int? caps;

  /// v3.17 (§15.6): the user's limits it says are crossed right now —
  /// `safrLimitWarn*` bits. A warning, never an alarm.
  final int limitWarnings;

  /// It has a temperature or humidity sensor: it can take limits (§15.4).
  bool get takesLimits => SafrCaps.takesLimits(caps);

  /// The board is still sending it its limits (DEVICE_TABLE flag, §7.12).
  bool get pendingLimits => boardFlags & SafrDeviceFlags.pendingLimits != 0;

  /// The unit's last reading (protocol §7.3 / §7.1, v3.16): temperature in
  /// °C × 10, humidity in whole %, and when the frame that carried them
  /// arrived at the central. Null = the unit never sent one.
  final int? tempTenths;
  final int? humidityPct;
  final DateTime? readingAt;

  /// The central's own stored points show ≥ 4.0 °C within 60 s (phase 5
  /// brief §4.6): the amber "subindo" pill. Not an alarm — the unit
  /// decides those.
  final bool tempRising;

  /// Why the alarm is held: the EVENT_CODE of the newest ALARM of this
  /// latch and the TEMP it carried. Null = not known (no alarm, an older
  /// central).
  final SafrEventCode? alarmCode;
  final int? alarmTempTenths;

  /// The unit said SENSOR_WET and has not said it cleared (protocol
  /// §7.1.2 0x0E).
  final bool sensorWet;

  /// Held in a heat alarm — fixed temperature or rate of rise.
  bool get heatAlarm => alarmLatched && (alarmCode?.isHeat ?? false);

  /// How this mains unit hears the central's board, dBm (protocol §7.3
  /// BOARD_RSSI, v3.11): what its link would be if it were the root. Null =
  /// not reported (a battery unit, older firmware) or not heard from there.
  final int? boardRssi;

  /// The central suggests this unit as the root (root_advisor_provider).
  /// Set only on the snapshot the central publishes: a phone reads the
  /// suggestion from it, the tablet from its own advisor.
  final bool suggestedRoot;

  final String mac;
  final SafrNodeRole role;
  final int layer;
  final String? parentMac;
  final int? rssi;
  final int? batteryPct;
  final bool online;
  final DateTime lastSeenAt;

  /// It is being updated (protocol §13.4): its row of the rollout is
  /// offered / downloading / verifying / rebooting / in self-test, for less
  /// than 300 s. It then reads "Atualizando", never "Sem comunicação", and
  /// stays [online] while it restarts.
  final bool updating;

  /// Heard within its supervision time — the rule without the exception
  /// above. False with [online] true: silent because it is restarting into
  /// its new firmware. Nothing of what it does then crosses the wire, so
  /// its LED on screen is dark.
  final bool heard;

  /// Known only from the board's table (or INSTALLATION): this tablet has
  /// not heard a frame of it yet, so its level and parent are unknown and
  /// it is not drawn in the tree — [layer] is then -1. The Rede strip
  /// counts it as "aguardando o primeiro sinal"; its first frame places it.
  final bool awaitingSignal;

  /// Alarm held on the panel (SAFR v3 §7.1.4) until the operator RESET.
  final bool alarmLatched;
  final DateTime? alarmLatchedAt;
  final String? name;

  /// The unit's zone and endereçamento (protocol §14.1): the names the
  /// board's label tables give the ids; null = none or not reported.
  final String? zone;
  final String? address;
  final int? zoneId;
  final int? addressId;

  /// The board's own view of this MAC (spec §7.12 DEVICE_TABLE), null until
  /// the first table sync.
  final SafrDeviceState? boardState;
  final int boardFlags;

  /// A battery leaf's parents in reach at its last bind (spec §12.7), with
  /// the link RSSI (the weaker direction). Empty for nodes.
  final List<({String mac, int rssi})> parentCandidates;

  /// v3.5 product identity as the unit (or the board's table) reported it;
  /// null = never reported (firmware older than v3.5).
  final int? productCode;
  final int? hwRev;
  final String? fwVersion;

  /// v3.6 DL_HEARD (protocol §7.3): board heartbeats this node heard in the
  /// last 120 s, of [dlHeardExpected]; null = not reported (leaf, older
  /// firmware, or not 120 s on this link yet).
  final int? dlHeard;

  static const dlHeardExpected = SafrHeartbeatPayload.dlHeardExpected;

  /// Catalogue entry (or unknown-product placeholder); null = not reported.
  SafrProduct? get product => SafrProduct.fromCode(productCode);

  /// The "Produto" fact: "Sirene · SIOT-SIREN-01", or '' when not reported.
  String get productLabel => product?.display ?? '';

  /// The "Firmware" fact: the version, or '' when not reported.
  String get firmwareLabel => fwVersion ?? '';

  bool get retired => boardState == SafrDeviceState.retired;
  bool get expected => boardState == SafrDeviceState.expected;
  bool get pendingRename => boardFlags & SafrDeviceFlags.pendingRename != 0;
  bool get pendingDecommission =>
      boardFlags & SafrDeviceFlags.pendingDecommission != 0;
  bool get heardWhileRetired =>
      boardFlags & SafrDeviceFlags.heardWhileRetired != 0;

  bool get isLeaf => role == SafrNodeRole.leaf;

  /// Its type — Central / Dispositivo AC / Dispositivo Bateria — from how
  /// it lives on the network (the board at layer 0, a leaf by its role,
  /// everything else mains), never from the product code: a product may run
  /// as the other type (a push-button station on batteries, 2026-10-29).
  SafrProductFamily get family => layer == 0
      ? SafrProductFamily.board
      : isLeaf
          ? SafrProductFamily.leaf
          : SafrProductFamily.node;

  /// A leaf is awake for the moments after a frame (a press, a wake) and the
  /// whole time an alarm is latched — it stays up until the RESET (§12.6).
  bool get awake =>
      isLeaf &&
      online &&
      (alarmLatched ||
          DateTime.now().toUtc().difference(lastSeenAt).inSeconds <
              leafAwakeWindow.inSeconds);

  /// Leaves sleep between wakes: online, not awake — the normal state of a
  /// healthy detector (spec §12.2, 60 s cadence).
  bool get sleeping => isLeaf && online && !awake;

  /// Seconds until the leaf's next timer wake (spec §12.2), or null when it is
  /// awake / not a leaf / already late (it then reads as "a qualquer momento").
  int? get nextWakeInSeconds {
    if (!sleeping) return null;
    final since = DateTime.now().toUtc().difference(lastSeenAt).inSeconds;
    final left = leafHeartbeatInterval.inSeconds - since;
    return left > 0 ? left : null;
  }

  /// Walk-test flag (spec §12.7): fewer than two parents in reach.
  bool get singleParent => isLeaf && parentCandidates.length < 2;

  /// Unheard for a long time (beyond the offline threshold). The node stays
  /// on the map, dimmed, until the operator clears the registry by hand.
  bool get stale =>
      !online &&
      DateTime.now().toUtc().difference(lastSeenAt) > topologyStaleAfter;
}

/// Silence after which an offline device is drawn dimmed on the map.
const topologyStaleAfter = Duration(minutes: 10);

/// Battery leaf timing (protocol §12.2 / §12.8): fixed 60 s cadence; a frame
/// within the last 3 s means it is still up (walk test, verdict).
const leafHeartbeatInterval = Duration(seconds: 60);
const leafAwakeWindow = Duration(seconds: 3);

/// "zona #3" for an id whose name this tablet does not hold yet; null for
/// none (0 / never reported).
String? _labelIdText(String kind, int? id) =>
    id == null || id == 0 ? null : '$kind #$id';

List<({String mac, int rssi})> _decodeCandidates(String? json) {
  if (json == null || json.isEmpty) return const [];
  try {
    final list = jsonDecode(json);
    if (list is! List) return const [];
    return [
      for (final e in list)
        if (e is Map && e['mac'] is String && e['rssi'] is int)
          (mac: e['mac'] as String, rssi: e['rssi'] as int),
    ];
  } catch (_) {
    return const [];
  }
}

/// Graph derived from the trusted device registry + supervision status.
/// Role falls back to a topology heuristic when the device never reported
/// its own role: layer 0 = root, devices with children = relay, rest = leaf.
///
/// Gated by the serial link: with the USB down NOTHING is reachable, so every
/// device is offline — a leaf must never read as "sleeping" behind a dead
/// cable.
///
/// Every registered device stays on the map, however long it has been silent
/// (it is only dimmed once `stale`); it leaves the map when forgotten, or
/// on a "Sincronizar com a placa" that finds it out of the board's table and
/// silent (board_sync_provider.dart).
///
/// USER mode with a central open: the units come from that central's mirror
/// (central_mirror_viewer.dart), and nothing of this device's registry,
/// serial port or rollout is touched.
final topologyProvider = Provider<List<TopologyNode>>((ref) {
  if (ref.watch(viewedCentralProvider) != null) {
    return ref.watch(mirrorTopologyProvider);
  }
  final supervision = ref.watch(supervisionProvider);
  final linkUp = ref.watch(serialLinkProvider) == SerialLinkStatus.connected;
  // The rollout moves faster than the supervision rule runs: who is being
  // updated is read from it, the grace from the clock.
  final updatingUnits = ref.watch(otaUpdatingUnitsProvider);
  final grace = ref.watch(otaRolloutTimingsProvider).updatingGrace;
  final labels = ref.watch(labelIndexProvider);
  final boardSignal = ref.watch(boardSignalProvider);
  final readings = ref.watch(latestReadingsProvider).valueOrNull ?? const {};
  final now = DateTime.now();

  final parents =
      supervision.map((s) => s.device.parentMac).whereType<String>().toSet();

  return [
    for (final s in supervision)
      TopologyNode(
        mac: s.device.mac,
        role: _resolveRole(
            s.device.role,
            s.device.registryState == 'enrolled' ? -1 : s.device.layer,
            s.device.mac,
            parents),
        // Never heard: its level is unknown — and 0 would make it the board.
        layer: s.device.registryState == 'enrolled' ? -1 : s.device.layer,
        awaitingSignal: s.device.registryState == 'enrolled',
        parentMac: s.device.parentMac,
        rssi: s.device.lastRssi,
        batteryPct: s.device.batteryPct,
        online: linkUp && s.online,
        lastSeenAt: s.device.lastSeenAt,
        alarmLatched: s.device.alarmLatched == 1,
        alarmLatchedAt: s.device.alarmLatchedAt,
        name: s.device.name,
        // The name behind the board's id; the id itself while the label
        // table has not reached this tablet yet (never "—" for a unit that
        // has one).
        zone: labels.name(SafrLabelKind.zone, s.device.zoneId) ??
            _labelIdText('zona', s.device.zoneId),
        address: labels.name(SafrLabelKind.address, s.device.addressId) ??
            _labelIdText('endereçamento', s.device.addressId),
        zoneId: s.device.zoneId,
        addressId: s.device.addressId,
        boardState: s.device.boardState == null
            ? null
            : SafrDeviceState.fromWire(s.device.boardState!),
        boardFlags: s.device.boardFlags,
        parentCandidates: _decodeCandidates(s.device.parentCandidates),
        productCode: s.device.productCode,
        hwRev: s.device.hwRev,
        fwVersion: s.device.fwVersion,
        updating: linkUp && updatingUnits.updatingAt(s.device.mac, now, grace),
        heard: linkUp && s.heard,
        dlHeard: s.device.dlHeard,
        boardRssi: boardSignal[s.device.mac],
        tempTenths: readings[s.device.mac]?.tempTenths,
        humidityPct: readings[s.device.mac]?.humidityPct,
        readingAt: readings[s.device.mac]?.at,
        tempRising: readings[s.device.mac]?.rising ?? false,
        alarmCode: s.device.alarmLatched == 1 && s.device.alarmCode != null
            ? SafrEventCode.fromWire(s.device.alarmCode!)
            : null,
        alarmTempTenths:
            s.device.alarmLatched == 1 ? s.device.alarmTempTenths : null,
        sensorWet: s.device.sensorWet == 1,
        caps: s.device.caps,
        limitWarnings: s.device.limitWarnings,
        sounderMode: s.device.sounderMode,
      ),
  ]..sort((a, b) {
      final byLayer = a.layer.compareTo(b.layer);
      return byLayer != 0 ? byLayer : a.mac.compareTo(b.mac);
    });
});

SafrNodeRole _resolveRole(
  int roleWire,
  int layer,
  String mac,
  Set<String> parents,
) {
  final known = SafrNodeRole.fromWire(roleWire);
  if (known != SafrNodeRole.unknown) return known;
  if (layer == 0) return SafrNodeRole.root;
  if (parents.contains(mac)) return SafrNodeRole.node;
  return SafrNodeRole.leaf;
}
