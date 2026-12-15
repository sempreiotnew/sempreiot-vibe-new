import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/limits/sensor_limits.dart';
import '../domain/readings/temp_reading.dart';
import '../domain/rules/cause_rules.dart';
import '../domain/safr/safr_parser.dart';
import '../domain/safr/safr_product.dart';
import '../domain/safr/safr_v2_frame.dart';
import '../domain/safr/safr_v2_payloads.dart';
import '../domain/safr/safr_identity.dart';
import 'central_installation_provider.dart';
import 'ota_board_events_provider.dart';
import 'ota_rollout_events_provider.dart';
import 'board_sync_provider.dart';
import 'sensor_limits_provider.dart';
import 'setup_save_provider.dart';
import 'safr_downlink_provider.dart';
import 'safr_traffic_provider.dart';
import 'serial_link_provider.dart';
import 'serial_provider.dart';

/// Compliance posture (docs/safr/protocol-safr-v3.md §4.1 — UL 864 / EN 54-25):
/// plaintext frames never update device state. Flip only on a debug bench.
const kSafrAllowPlaintext =
    bool.fromEnvironment('SAFR_ALLOW_PLAINTEXT', defaultValue: false);

/// This installation's SYSTEM_ID (spec §3.1). Development value until
/// provisioning assigns per-installation identities.
const kSafrSystemId = safrDevSystemId;

/// Parse-on-ingest pipeline (docs/safr/protocol-safr-v3.md §10): every serial frame
/// is stored raw in SerialPackets (forensics), then decoded once into the
/// trusted MeshDevices registry + the humanized DeviceEvents feed.
/// Unauthenticated frames NEVER update device state — they only produce
/// diagnostic feed rows. Accepted ALARMs latch (§7.1.4) until operator RESET.
/// Silence after which the replay guard forgets a unit's last counters
/// (the board's `SAFR_REPLAY_FORGET_MS` says the same).
const replayForget = Duration(minutes: 10);

class SafrIngestService {
  SafrIngestService({
    required this.db,
    this.identity,
    this.onValidFrame,
    this.onInvalidFrame,
    this.onAckRequired,
    this.onAckReceived,
    this.onJournalData,
    this.onTraffic,
    this.onForeignSystem,
    this.setupIdentity,
    this.onCode,
    this.onOtaBoardEvent,
    this.onOtaRolloutEvent,
    this.onDeviceTableSynced,
    this.onLabelTableSynced,
    this.onPendingLimitsChanged,
  });

  /// v3.17 (spec §15.4): a unit's PENDING_LIMITS flag changed in the
  /// board's DEVICE_TABLE — every change, in the order the pages came. The
  /// limit save follows it to tell "enviando aos detectores" from
  /// "confirmado pelos detectores" without ever skipping a step.
  final void Function(String mac, bool pending)? onPendingLimitsChanged;

  /// The board's DEVICE_TABLE arrived complete (its last page): every MAC
  /// it lists. Ends a "Sincronizar com a placa" (board_sync_provider).
  final void Function(Set<String> listed)? onDeviceTableSynced;

  /// The board's LABEL_TABLE of one kind arrived complete and is stored.
  final void Function(SafrLabelKind kind)? onLabelTableSynced;

  final AppDatabase db;

  /// Resolves the (SYSTEM_ID, SAFR_PSK) to authenticate with, per frame, so
  /// an installation imported while running takes effect immediately.
  /// Null = the bench default [SafrIdentity.dev].
  final SafrIdentity Function()? identity;
  final void Function()? onValidFrame;
  final void Function()? onInvalidFrame;
  final Future<void> Function(SafrWireFrame frame)? onAckRequired;

  /// [srcMac]: who confirms — the board, or the unit a COMMAND was for.
  final void Function(SafrAckPayload ack, String srcMac)? onAckReceived;

  /// Journal replay bookkeeping (spec §7.9) — the downlink service persists
  /// the JRN_SEQ high-water mark and paginates with further EVENT_LOG_REQs.
  final void Function(SafrEventLogDataPayload log)? onJournalData;
  final void Function(
      String mac,
      int severity,
      String? parentMac,
      SafrMsgType msgType,
      SafrEventCode? eventCode,
      int? uptimeS,
      int bootCtr,
      int? boardRssi)? onTraffic;

  /// A frame whose header SYSTEM_ID is not ours (spec §3.1 "neighbouring
  /// system"). Null = ours again (a valid frame arrived). Feeds the
  /// "A placa pertence a outra instalação" banner (lifecycle §7).
  final void Function(int? foreignSystemId)? onForeignSystem;

  /// Setup channel (spec §3.1 v3.2): while the tablet talks to the board
  /// under SYSTEM_ID 0x0000 with the sticker-derived key, frames that fail
  /// the installation key are re-parsed with this identity. Null = closed.
  final SafrIdentity? Function()? setupIdentity;

  /// CODE (spec §7.13) received on the setup channel.
  final void Function(SafrInstallationCode code)? onCode;

  /// Firmware push (spec §13.3): every OTA_PUSH_RESULT, every
  /// NAME_ANNOUNCE of a unit of the board family (the version it runs) and
  /// every HEARTBEAT of the board itself (LAYER 0: it is up).
  final void Function(OtaBoardEvent event)? onOtaBoardEvent;

  /// Rollout (spec §13.4, §13.6): every OTA_ROLLOUT page of the board and
  /// every OTA_STATUS / OTA_RESULT of a unit — once each: a replay or a
  /// retransmission of one already handled is ACKed and not handed over.
  final void Function(OtaRolloutEvent event)? onOtaRolloutEvent;

  /// Recent (SRC_MAC, MSG_ID) pairs → dedupes fast retransmissions of
  /// non-EVENT frames (same MSG_ID, fresh MSG_CTR — spec §9.1). EVENTs are
  /// deduped exactly, by (SRC_MAC, DEV_SEQ), against the database.
  final _recentMsgIds = <String, DateTime>{};

  Future<void> handleFrame(Uint8List bytes, {required String deviceId}) async {
    final packetId = await db.into(db.serialPackets).insert(
          SerialPacketsCompanion.insert(
            receivedAt: DateTime.now().toUtc(),
            deviceId: deviceId,
            rawBytes: bytes,
            byteLength: bytes.length,
            hexPreview: _hexPreview(bytes),
          ),
        );

    final id = identity?.call() ?? SafrIdentity.dev;
    final result = parseSafr(bytes, key: id.key, expectedSystemId: id.systemId);
    if (result is! SafrWireResult) return; // v1/invalid: raw log only
    final frame = result.frame;
    final now = DateTime.now().toUtc();

    if (frame.error != null) {
      if (frame.error == SafrWireError.foreignSystem && frame.systemId == 0) {
        final setup = setupIdentity?.call();
        if (setup != null && await _handleSetupChannel(bytes, setup)) return;
      }
      onInvalidFrame?.call();
      if (frame.error == SafrWireError.foreignSystem) {
        onForeignSystem?.call(frame.systemId);
      }
      await _insertDiagnostic(frame, packetId, now);
      return;
    }

    // Spec §4.1: plaintext is a bench-debug facility. In production posture
    // it is logged and dropped — no state update, no ACK.
    if (!frame.isEncrypted && !kSafrAllowPlaintext) {
      onInvalidFrame?.call();
      await _insertDiagnostic(frame, packetId, now,
          overrideKind: 'plaintext_rejected');
      return;
    }

    onValidFrame?.call();
    onForeignSystem?.call(null);

    final severity = frame.payload is SafrEventPayload
        ? (frame.payload as SafrEventPayload).eventType.severity
        : 0;
    final framedParent = switch (frame.payload) {
      SafrHeartbeatPayload p => p.parentMac,
      SafrTopologyPayload p => p.parentMac,
      _ => null,
    };
    onTraffic?.call(
      frame.srcMac,
      severity,
      framedParent,
      frame.msgType,
      frame.payload is SafrEventPayload
          ? (frame.payload as SafrEventPayload).eventCode
          : null,
      frame.payload is SafrHeartbeatPayload
          ? (frame.payload as SafrHeartbeatPayload).uptimeS
          : null,
      frame.bootCtr,
      frame.payload is SafrHeartbeatPayload
          ? (frame.payload as SafrHeartbeatPayload).boardRssi
          : null,
    );

    if (frame.msgType == SafrMsgType.ack && frame.payload is SafrAckPayload) {
      // Only an ACK addressed to the tablet confirms a frame of the tablet.
      // A unit's ACK of a command of the board (OTA_OFFER, spec §13.4) is
      // relayed up like every uplink frame and carries a MSG_ID of the
      // board's own sequence: it must never confirm the tablet's frame that
      // happens to have the same number.
      if (frame.dstMac == safrCentralMac || frame.isDstBroadcast) {
        onAckReceived?.call(frame.payload as SafrAckPayload, frame.srcMac);
      }
      return;
    }

    if (frame.msgType == SafrMsgType.eventLogData &&
        frame.payload is SafrEventLogDataPayload) {
      await _handleJournalData(
          frame, frame.payload as SafrEventLogDataPayload, packetId, now);
      return;
    }

    if (frame.msgType == SafrMsgType.installation &&
        frame.payload is SafrInstallationPayload) {
      await _handleInstallation(frame.payload as SafrInstallationPayload, now);
    }

    if (frame.msgType == SafrMsgType.deviceTable &&
        frame.payload is SafrDeviceTablePayload) {
      await _handleDeviceTable(frame.payload as SafrDeviceTablePayload, now);
      return; // the board's own reply: not a device to register
    }

    // v3.8 (spec §14.2): the board's zone / endereçamento tables, a kind
    // per page set — its own reply, like the device table.
    if (frame.msgType == SafrMsgType.labelTable &&
        frame.payload is SafrLabelTablePayload) {
      await _handleLabelTable(frame.payload as SafrLabelTablePayload);
      return;
    }

    // v3.17 (spec §15.3): the board's limit table, every page after a
    // SET_LIMIT / DEL_LIMIT / GET_LIMITS — its own reply.
    if (frame.msgType == SafrMsgType.limitTable &&
        frame.payload is SafrLimitTablePayload) {
      await _handleLimitTable(frame.payload as SafrLimitTablePayload, now);
      return;
    }

    // v3.18 (spec §14.4, §14.11): the board's rule and action tables, every
    // page after a SET / DEL / GET — its own reply.
    if (frame.msgType == SafrMsgType.ruleTable &&
        frame.payload is SafrRuleTablePayload) {
      await _handleRuleTable(frame.payload as SafrRuleTablePayload, now);
      return;
    }
    if (frame.msgType == SafrMsgType.actionTable &&
        frame.payload is SafrActionTablePayload) {
      await _handleActionTable(frame.payload as SafrActionTablePayload, now);
      return;
    }

    // v3.18 (spec §14.12): what the board did with a rule — one line of the
    // event history. Its own report: not a device to register.
    if (frame.msgType == SafrMsgType.ruleEvent &&
        frame.payload is SafrRuleEventPayload) {
      await _insertRuleEvent(
          frame, frame.payload as SafrRuleEventPayload, packetId, now);
      return;
    }

    // Firmware push (spec §13.3): the board's report goes to the push in
    // the order it arrived. Like an ACK above, it is handed over with no
    // wait but the raw log every frame has, so a RESULT the board sent
    // ahead of an ACK is known when that ACK is handled.
    if (frame.msgType == SafrMsgType.otaPushResult &&
        frame.payload is SafrOtaPushResultPayload) {
      onOtaBoardEvent?.call(OtaPushResultEvent(
        srcMac: frame.srcMac,
        bootCtr: frame.bootCtr,
        result: frame.payload as SafrOtaPushResultPayload,
      ));
      if (frame.ackRequired) await onAckRequired?.call(frame);
      return; // the board's own report: not a device to register
    }

    // Rollout (spec §13.6): the board's table, page by page. Its own
    // report, handed over in the order it arrived.
    if (frame.msgType == SafrMsgType.otaRollout &&
        frame.payload is SafrOtaRolloutPayload) {
      onOtaRolloutEvent
          ?.call(OtaRolloutPageEvent(frame.payload as SafrOtaRolloutPayload));
      if (frame.ackRequired) await onAckRequired?.call(frame);
      return; // the board's own report: not a device to register
    }

    final trusted = await _updateTrustedState(frame, packetId, now);
    final accepted = trusted.eventId;

    // A unit's update progress and result (spec §13.4), relayed by the
    // board: after the unit's row was refreshed (it was heard).
    if (trusted.fresh) {
      switch (frame.payload) {
        case SafrOtaStatusPayload status
            when frame.msgType == SafrMsgType.otaStatus:
          onOtaRolloutEvent
              ?.call(OtaUnitStatusEvent(mac: frame.srcMac, status: status));
        case SafrOtaResultPayload result
            when frame.msgType == SafrMsgType.otaResult:
          onOtaRolloutEvent
              ?.call(OtaUnitResultEvent(mac: frame.srcMac, result: result));
        default:
          break;
      }
    }

    // A unit that was without a path says what happened (spec §7.17): one
    // line in its history. Its retries carry the same MSG_ID; one that
    // comes a minute later is recognised by what it says.
    final outage = frame.payload;
    if (trusted.fresh &&
        frame.msgType == SafrMsgType.outageReport &&
        outage is SafrOutageReportPayload) {
      await _insertOutage(frame, outage, packetId, now);
    }

    final heartbeat = frame.payload;
    if (heartbeat is SafrHeartbeatPayload && heartbeat.layer == 0) {
      onOtaBoardEvent?.call(BoardHeartbeatEvent(
        srcMac: frame.srcMac,
        bootCtr: frame.bootCtr,
      ));
    }

    // The board says what it runs (spec §7.11): after the row was updated,
    // so whoever hears this reads the new version there too.
    final announce = frame.payload;
    if (frame.msgType == SafrMsgType.nameAnnounce &&
        announce is SafrNameAnnouncePayload &&
        _knownFw(announce.fwVersion) != null &&
        SafrProductFamily.ofCode(announce.productCode ?? 0) ==
            SafrProductFamily.board) {
      onOtaBoardEvent?.call(BoardAnnounceEvent(
        srcMac: frame.srcMac,
        bootCtr: frame.bootCtr,
        fwVersion: announce.fwVersion!,
      ));
    }

    // Spec §9.1: process once, ACK every time (even duplicates/replays).
    // A HEARTBEAT too (spec §7.5, the user's, 2026-11-25 — as before
    // 2026-10-03): only a battery leaf's asks for an ACK, and the tablet
    // answers it so the Rede map shows the confirmation going back to the
    // unit. Its parent's ACK is still the one the leaf acts on (the parent
    // drops the tablet's: siot_leafmgr.c forwards only ACKs that close an
    // EVENT in custody). Cost, accepted: a frame down the cable and one
    // copy through every node of the mesh, per leaf, per minute.
    if (frame.ackRequired) {
      await onAckRequired?.call(frame);
      if (accepted != null) {
        await (db.update(db.deviceEvents)..where((t) => t.id.equals(accepted)))
            .write(DeviceEventsCompanion(ackedAt: Value(now)));
      }
    }
  }

  /// Journal replay (spec §7.9 — EN 54-25 "no alarm lost"): the inner event
  /// goes through the same acceptance rules as a live one — DEV_SEQ dedupe,
  /// latching — flagged as historic in the feed.
  Future<void> _handleJournalData(
    SafrWireFrame frame,
    SafrEventLogDataPayload log,
    int packetId,
    DateTime now,
  ) async {
    onJournalData?.call(log);
    final event = log.event;
    if (log.isEmpty || event == null) return;

    await db.transaction(() async {
      final existing = await (db.select(db.meshDevices)
            ..where((t) => t.mac.equals(log.origSrcMac)))
          .getSingleOrNull();
      if (await _isDuplicateEvent(log.origSrcMac, event.devSeq)) return;
      await _upsertDeviceFromEvent(log.origSrcMac, existing, event, now);
      await _insertEvent(
        srcMac: log.origSrcMac,
        msgId: frame.msgId,
        hops: frame.hops,
        p: event,
        packetId: packetId,
        now: now,
        historic: true,
        jrnSeq: log.jrnSeq,
      );
    });
  }

  /// `eventId`: the inserted DeviceEvents id when an EVENT row was created.
  /// `fresh`: the frame is neither a replay nor a retransmission of one
  /// already handled.
  Future<({int? eventId, bool fresh})> _updateTrustedState(
    SafrWireFrame frame,
    int packetId,
    DateTime now,
  ) async {
    return db.transaction(() async {
      final existing = await (db.select(db.meshDevices)
            ..where((t) => t.mac.equals(frame.srcMac)))
          .getSingleOrNull();

      // Replay detection (spec §4): equal-or-older counters from the same
      // boot are replays — never let them touch trusted state. A unit silent
      // for [replayForget] is a new life whatever its counters say
      // (2026-10-29, lifecycle §5 L): a reflashed unit restarted counting
      // and its first frames were dropped against its previous life.
      if (existing != null &&
          now.difference(existing.lastSeenAt) < replayForget &&
          frame.bootCtr == existing.lastBootCtr &&
          frame.msgCtr <= existing.lastMsgCtr) {
        return (eventId: null, fresh: false);
      }

      final event = frame.msgType == SafrMsgType.event &&
              frame.payload is SafrEventPayload
          ? frame.payload as SafrEventPayload
          : null;

      // Duplicate suppression (spec §9.1): EVENTs dedupe exactly by
      // (SRC_MAC, DEV_SEQ) — this absorbs the 60 s F_RETX re-announcements
      // (NFPA 72) without double-alarming; other types by MSG_ID window.
      bool isDuplicate;
      if (event != null && event.devSeq != null) {
        isDuplicate = await _isDuplicateEvent(frame.srcMac, event.devSeq);
      } else {
        // BOOT_CTR is part of the identity: a retransmission comes from
        // the same boot; a unit that restarted (into a new firmware, §13.4)
        // counts its MSG_IDs from the start again.
        final dedupeKey = '${frame.srcMac}#${frame.bootCtr}#${frame.msgId}';
        _recentMsgIds.removeWhere(
            (_, at) => now.difference(at) > const Duration(seconds: 30));
        isDuplicate = _recentMsgIds.containsKey(dedupeKey);
        _recentMsgIds[dedupeKey] = now;
      }

      await _upsertDevice(frame, existing, now, duplicate: isDuplicate);
      if (isDuplicate) return (eventId: null, fresh: false);

      // The reading this frame carries (protocol §7.3 / §7.1, v3.16): one
      // point of the unit's temperature history, at the time it arrived.
      // Only a frame handled for the first time; a journal replay is not a
      // point (its reading is not of now).
      await _storeReading(frame, now);

      if (event != null) {
        final id = await _insertEvent(
          srcMac: frame.srcMac,
          msgId: frame.msgId,
          hops: frame.hops,
          p: event,
          packetId: packetId,
          now: now,
          retx: frame.isRetx,
          // The unit as it was before this frame: its zone and whether it
          // had confirmed its limits are what the event was judged under.
          limit: await _limitStampFor(frame.srcMac, existing, event),
        );
        return (eventId: id, fresh: true);
      }
      return (eventId: null, fresh: true);
    });
  }

  Future<void> _storeReading(SafrWireFrame frame, DateTime now) async {
    final (int? temp, int? humidity) = switch (frame.payload) {
      SafrHeartbeatPayload p => (p.tempTenths, p.humidityPct),
      SafrEventPayload p => (p.tempTenths, p.humidityPct),
      _ => (null, null),
    };
    if (temp == null) return;
    await db.addReading(
      mac: frame.srcMac,
      at: now,
      tempTenths: temp,
      humidityPct: humidity,
    );
  }

  /// What an accepted EVENT says of the unit beyond the latch: why the
  /// alarm is held (the newest ALARM's code and reading) and whether its
  /// sensor is wet — SENSOR_WET until the RESTORE that carries FAULT_CODE 6
  /// (protocol §7.1.4: a TROUBLE is cleared by the matching RESTORE).
  ///
  /// v3.17 (§15.6): the user's limits — a bit set by the ALERT of a limit
  /// code, cleared by the EVENT of type OK with the same code. Never
  /// latched, never touched by a RESET.
  /// v3.21 (§14.13): EVENT OK with the code SOUNDER_ON — a siren whose
  /// sound was not "até o rearme" went silent: its alarm is over.
  static bool _sounderAlarmEnded(SafrEventPayload p) =>
      p.eventType == SafrEventType.okRestore &&
      p.eventCode == SafrEventCode.sounderOn;

  static ({int? alarmCode, int? alarmTemp, int sensorWet, int limitWarnings})
      _eventState(
    SafrEventPayload p, {
    required int? alarmCode,
    required int? alarmTemp,
    required int sensorWet,
    required int limitWarnings,
  }) {
    if (p.eventType == SafrEventType.alarm) {
      alarmCode = p.eventCodeRaw;
      alarmTemp = p.tempTenths;
    }
    if (p.eventType == SafrEventType.trouble &&
        p.eventCode == SafrEventCode.sensorWet) {
      sensorWet = 1;
    } else if (p.eventType == SafrEventType.okRestore &&
        p.faultCode == safrFaultCodeSensorWet) {
      sensorWet = 0;
    }
    final bit = p.eventCode.limitBit;
    if (bit != 0) {
      if (p.eventType == SafrEventType.alert) {
        limitWarnings |= bit;
      } else if (p.eventType == SafrEventType.okRestore) {
        limitWarnings &= ~bit;
      }
    }
    return (
      alarmCode: alarmCode,
      alarmTemp: alarmTemp,
      sensorWet: sensorWet,
      limitWarnings: limitWarnings,
    );
  }

  Future<bool> _isDuplicateEvent(String mac, int? devSeq) async {
    if (devSeq == null || devSeq == 0) return false;
    final row = await (db.select(db.deviceEvents)
          ..where((t) => t.deviceMac.equals(mac) & t.devSeq.equals(devSeq))
          ..limit(1))
        .getSingleOrNull();
    return row != null;
  }

  Future<void> _upsertDevice(
    SafrWireFrame frame,
    MeshDevice? existing,
    DateTime now, {
    bool duplicate = false,
  }) async {
    final payload = frame.payload;
    var role = existing?.role ?? SafrNodeRole.unknown.wire;
    var layer = existing?.layer ?? frame.hops;
    String? parentMac = existing?.parentMac;
    int? rssi = existing?.lastRssi;
    int? battery = existing?.batteryPct;
    DateTime? lastHb = existing?.lastHeartbeatAt;
    var lastDevSeq = existing?.lastDevSeq ?? 0;
    var alarmLatched = existing?.alarmLatched ?? 0;
    var alarmLatchedAt = existing?.alarmLatchedAt;
    var parentCandidates = existing?.parentCandidates;
    var dlHeard = existing?.dlHeard;
    var alarmCode = existing?.alarmCode;
    var alarmTemp = existing?.alarmTempTenths;
    var sensorWet = existing?.sensorWet ?? 0;
    var limitWarnings = existing?.limitWarnings ?? 0;
    var sounderMode = existing?.sounderMode;
    var caps = existing?.caps;
    // v3.17 (§15.5): a mains unit keeps its limit states in RAM — once it
    // restarted it starts "inside" and will never send the OK of a warning
    // it held before. A battery unit wakes as a new boot every minute and
    // keeps them in RTC memory: its BOOT_CTR says nothing here. (An EVENT
    // that is the new boot's first frame still sets its own bit below.)
    if (existing != null &&
        existing.lastBootCtr != 0 &&
        frame.bootCtr != existing.lastBootCtr &&
        existing.role != SafrNodeRole.leaf.wire) {
      limitWarnings = 0;
    }

    switch (payload) {
      case SafrHeartbeatPayload p:
        layer = p.layer;
        parentMac = p.parentMac;
        rssi = p.rssiToParent ?? rssi;
        // What this heartbeat says, nothing older: a mains unit sends no
        // battery (0xFF) and must not keep one from a battery life of the
        // same MAC (2026-10-29).
        battery = p.batteryPct;
        lastHb = now;
        // v3.6 DL_HEARD: what this heartbeat says, nothing older — a
        // 20-byte heartbeat or a restarted window (0xFF) clears it.
        dlHeard = p.dlHeard;
        // v3.18 OUT_STATE (§7.3): when the byte is there it is the truth
        // for both halves — a warning whose ALERT was lost appears, one
        // whose OK was lost goes, and the sounder is what the unit says.
        // A heartbeat without it says nothing about the warnings (they
        // stay as the events left them) and nothing about the sounder
        // (older firmware, or a battery unit: not known).
        if (!duplicate) {
          if (p.outState != null) limitWarnings = p.limitWarnings!;
          sounderMode = p.sounderMode;
          // v3.21 (§14.13): a siren's own alarm ("Sirene acionada") that
          // was not "até o rearme" ends with its sound. The unit says so
          // with EVENT OK SOUNDER_ON; were that one lost, its heartbeat
          // says the same — it is no longer in that alarm (bit 7 clear).
          // Only that alarm: any other is let go by the RESET alone.
          if (p.sounderAlarm == false &&
              alarmLatched == 1 &&
              alarmCode == SafrEventCode.sounderOn.wire) {
            alarmLatched = 0;
            alarmLatchedAt = null;
            alarmCode = null;
            alarmTemp = null;
          }
        }
        // The role from THIS frame, every time (2026-10-29): a battery leaf
        // asks its parent for an ACK on every heartbeat (spec §4 F_ACK_REQ,
        // §12.2); a mains unit never does. Then the layer: the board (0) and
        // the mesh root (1) are "root", layer 2+ relays. The old rule "once a
        // leaf, always a leaf" kept a unit reflashed as a mains product drawn
        // as a battery one for ever; units are swapped and reflashed often,
        // so nothing about a MAC's past may outlive what it sends now.
        role = frame.ackRequired
            ? SafrNodeRole.leaf.wire
            : (p.layer <= 1 ? SafrNodeRole.root.wire : SafrNodeRole.node.wire);
        // A unit that is not a leaf has no parent candidates (spec §12.7).
        if (role != SafrNodeRole.leaf.wire) parentCandidates = null;
      case SafrTopologyPayload p:
        role = p.role.wire;
        layer = p.layer;
        parentMac = p.parentMac;
        rssi = p.rssiToParent ?? rssi;
        if (p.role == SafrNodeRole.leaf) {
          // Spec §12.7: a leaf's "children" are the parents it heard.
          parentCandidates = jsonEncode([
            for (final c in p.children) {'mac': c.mac, 'rssi': c.rssi},
          ]);
        }
      case SafrEventPayload p:
        battery = p.batteryPct ?? battery;
        if (p.devSeq != null && p.devSeq! > lastDevSeq) {
          lastDevSeq = p.devSeq!;
        }
        // Alarm latch (spec §7.1.4 — UL 864/NFPA 72): set on ALARM, cleared
        // only by clearAlarmLatch() after an operator RESET. RESTORE events
        // deliberately do NOT touch it.
        final latches = p.eventType == SafrEventType.alarm && alarmLatched == 0;
        if (latches) {
          alarmLatched = 1;
          alarmLatchedAt = now;
        }
        // A re-announcement or a retry says nothing new: it must not bring
        // back a cause a newer alarm replaced, nor a trouble already cleared.
        if (latches || !duplicate) {
          final s = _eventState(p,
              alarmCode: alarmCode,
              alarmTemp: alarmTemp,
              sensorWet: sensorWet,
              limitWarnings: limitWarnings);
          alarmCode = s.alarmCode;
          alarmTemp = s.alarmTemp;
          sensorWet = s.sensorWet;
          limitWarnings = s.limitWarnings;
        }
        // v3.21 (§14.13): the siren says its own alarm is over — the one
        // exception to "only a RESET clears a latch", and only for the
        // alarm its sounder raised.
        if (!duplicate &&
            _sounderAlarmEnded(p) &&
            alarmCode == SafrEventCode.sounderOn.wire) {
          alarmLatched = 0;
          alarmLatchedAt = null;
          alarmCode = null;
          alarmTemp = null;
        }
      default:
        break;
    }

    // v3.1 (spec §7.11): the operator-chosen name, announced once by the
    // device itself — always wins over whatever INSTALLATION guessed. (The
    // zone slot of that frame is reserved since v3.8: ignored.)
    var name = existing?.name;
    var registryState = existing?.registryState;
    // v3.5 product identity: kept across every frame that does not carry it.
    var productCode = existing?.productCode;
    var hwRev = existing?.hwRev;
    var fwVersion = existing?.fwVersion;
    if (payload case SafrNameAnnouncePayload p) {
      name = p.name;
      // v3.2 trailing ROLE byte: a leaf says so on its very first frame.
      if (p.role != SafrNodeRole.unknown) role = p.role.wire;
      // v3.5 extension: the unit's own word, as said (2026-10-29). A unit
      // that carries the fields and says PRODUCT 0 is not in the catalogue
      // NOW (reflashed as a devkit, say) and the old product must not stay.
      // Only an announce without the fields (older firmware) leaves the
      // known values alone.
      if (p.hasProductFields) {
        productCode = _knownProduct(p.productCode);
        hwRev = _knownHwRev(p.hwRev);
        fwVersion = _knownFw(p.fwVersion) ?? fwVersion;
      }
      // v3.17 CAPS: the unit's own word when it says it; an announce
      // without it (older firmware) leaves what the board's table said.
      if (p.caps != null) caps = p.caps;
    }
    // Spec §13.4: an OTA_RESULT's VERSION is what the unit runs NOW — the
    // new image, or the old one after a rollback. A leaf says its name only
    // once per installation, so without this the tablet kept showing the
    // version it had before the update.
    if (payload case SafrOtaResultPayload p) {
      fwVersion = _knownFw(p.version) ?? fwVersion;
    }
    // Hearing directly from a device (any frame) means it's live — supersedes
    // the 'enrolled' marker INSTALLATION may have set before this ever arrived.
    if (registryState == 'enrolled') registryState = null;

    await db.into(db.meshDevices).insertOnConflictUpdate(
          MeshDevicesCompanion(
            mac: Value(frame.srcMac),
            role: Value(role),
            layer: Value(layer),
            parentMac: Value(parentMac),
            lastRssi: Value(rssi),
            batteryPct: Value(battery),
            firstSeenAt: Value(existing?.firstSeenAt ?? now),
            lastSeenAt: Value(now),
            lastHeartbeatAt: Value(lastHb),
            lastBootCtr: Value(frame.bootCtr),
            lastMsgCtr: Value(frame.msgCtr),
            // Owned by the supervision provider: it flips this flag and
            // emits the missing/restored events on the state edges.
            supervisionState: Value(existing?.supervisionState ?? 0),
            name: Value(name),
            registryState: Value(registryState),
            lastDevSeq: Value(lastDevSeq),
            alarmLatched: Value(alarmLatched),
            alarmLatchedAt: Value(alarmLatchedAt),
            parentCandidates: Value(parentCandidates),
            productCode: Value(productCode),
            hwRev: Value(hwRev),
            fwVersion: Value(fwVersion),
            dlHeard: Value(dlHeard),
            alarmCode: Value(alarmCode),
            alarmTempTenths: Value(alarmTemp),
            sensorWet: Value(sensorWet),
            caps: Value(caps),
            limitWarnings: Value(limitWarnings),
            sounderMode: Value(sounderMode),
          ),
        );
  }

  // v3.5 product fields: what counts as "the frame says something".
  static int? _knownProduct(int? code) =>
      code == null || code == safrProductUnknown ? null : code;
  static int? _knownHwRev(int? rev) => rev == null || rev == 0 ? null : rev;
  static String? _knownFw(String? fw) => fw == null || fw.isEmpty ? null : fw;

  /// Registry update for a journal-replayed event: the frame counters belong
  /// to the root, so only event-derived fields (battery, DEV_SEQ, latch) are
  /// touched — never the replay-protection counters of the origin device.
  Future<void> _upsertDeviceFromEvent(
    String mac,
    MeshDevice? existing,
    SafrEventPayload p,
    DateTime now,
  ) async {
    var lastDevSeq = existing?.lastDevSeq ?? 0;
    if (p.devSeq != null && p.devSeq! > lastDevSeq) lastDevSeq = p.devSeq!;
    var alarmLatched = existing?.alarmLatched ?? 0;
    var alarmLatchedAt = existing?.alarmLatchedAt;
    if (p.eventType == SafrEventType.alarm && alarmLatched == 0) {
      alarmLatched = 1;
      alarmLatchedAt = now;
    }
    // A replayed limit warning is of then, not of now (§15.6): the unit's
    // warnings are left as the live frames set them.
    var s = _eventState(p,
        alarmCode: existing?.alarmCode,
        alarmTemp: existing?.alarmTempTenths,
        sensorWet: existing?.sensorWet ?? 0,
        limitWarnings: existing?.limitWarnings ?? 0);
    if (_sounderAlarmEnded(p) && s.alarmCode == SafrEventCode.sounderOn.wire) {
      alarmLatched = 0;
      alarmLatchedAt = null;
      s = (
        alarmCode: null,
        alarmTemp: null,
        sensorWet: s.sensorWet,
        limitWarnings: s.limitWarnings,
      );
    }

    await db.into(db.meshDevices).insertOnConflictUpdate(
          MeshDevicesCompanion(
            mac: Value(mac),
            role: Value(existing?.role ?? SafrNodeRole.unknown.wire),
            layer: Value(existing?.layer ?? 0),
            parentMac: Value(existing?.parentMac),
            lastRssi: Value(existing?.lastRssi),
            batteryPct: Value(p.batteryPct ?? existing?.batteryPct),
            firstSeenAt: Value(existing?.firstSeenAt ?? now),
            lastSeenAt: Value(existing?.lastSeenAt ?? now),
            lastHeartbeatAt: Value(existing?.lastHeartbeatAt),
            lastBootCtr: Value(existing?.lastBootCtr ?? 0),
            lastMsgCtr: Value(existing?.lastMsgCtr ?? 0),
            supervisionState: Value(existing?.supervisionState ?? 0),
            name: Value(existing?.name),
            registryState: Value(existing?.registryState),
            lastDevSeq: Value(lastDevSeq),
            alarmLatched: Value(alarmLatched),
            alarmLatchedAt: Value(alarmLatchedAt),
            productCode: Value(existing?.productCode),
            hwRev: Value(existing?.hwRev),
            fwVersion: Value(existing?.fwVersion),
            alarmCode: Value(s.alarmCode),
            alarmTempTenths: Value(s.alarmTemp),
            sensorWet: Value(s.sensorWet),
            caps: Value(existing?.caps),
            limitWarnings: Value(existing?.limitWarnings ?? 0),
          ),
        );
  }

  /// Reply to GET_INSTALLATION (spec §7.6/§7.10, v3.1): seeds a registry row
  /// for every enrolled device not yet heard from directly, so the app can
  /// show its name/zone before its first live frame arrives. Never touches a
  /// device that has already reported itself (registryState == null there).
  Future<void> _handleInstallation(
    SafrInstallationPayload installation,
    DateTime now,
  ) async {
    for (final device in installation.enrolled) {
      final existing = await (db.select(db.meshDevices)
            ..where((t) => t.mac.equals(device.mac)))
          .getSingleOrNull();
      if (existing != null && existing.registryState != 'enrolled') {
        continue; // already known live — don't downgrade or overwrite it
      }
      await db.into(db.meshDevices).insertOnConflictUpdate(
            MeshDevicesCompanion(
              mac: Value(device.mac),
              role: Value(existing?.role ?? SafrNodeRole.unknown.wire),
              layer: Value(existing?.layer ?? 0),
              parentMac: Value(existing?.parentMac),
              lastRssi: Value(existing?.lastRssi),
              batteryPct: Value(existing?.batteryPct),
              firstSeenAt: Value(existing?.firstSeenAt ?? now),
              lastSeenAt: Value(existing?.lastSeenAt ?? now),
              lastHeartbeatAt: Value(existing?.lastHeartbeatAt),
              lastBootCtr: Value(existing?.lastBootCtr ?? 0),
              lastMsgCtr: Value(existing?.lastMsgCtr ?? 0),
              supervisionState: Value(existing?.supervisionState ?? 0),
              name: Value(existing?.name ?? device.name),
              registryState: const Value('enrolled'),
              lastDevSeq: Value(existing?.lastDevSeq ?? 0),
              alarmLatched: Value(existing?.alarmLatched ?? 0),
              alarmLatchedAt: Value(existing?.alarmLatchedAt),
              productCode: Value(existing?.productCode),
              hwRev: Value(existing?.hwRev),
              fwVersion: Value(existing?.fwVersion),
              caps: Value(existing?.caps),
              limitWarnings: Value(existing?.limitWarnings ?? 0),
            ),
          );
    }
  }

  /// Setup channel (spec §3.1): only ACK and CODE are accepted there.
  Future<bool> _handleSetupChannel(Uint8List bytes, SafrIdentity setup) async {
    final result = parseSafr(bytes, key: setup.key, expectedSystemId: 0);
    if (result is! SafrWireResult) return false;
    final frame = result.frame;
    if (frame.error != null || !frame.isEncrypted) return false;
    if (frame.msgType == SafrMsgType.ack && frame.payload is SafrAckPayload) {
      onAckReceived?.call(frame.payload as SafrAckPayload, frame.srcMac);
      return true;
    }
    if (frame.msgType == SafrMsgType.code && frame.payload is SafrCodePayload) {
      onCode?.call((frame.payload as SafrCodePayload).code);
      return true;
    }
    return false;
  }

  /// v3.2 DEVICE_TABLE (spec §7.12, lifecycle §3): mirror the board's table
  /// into the registry. Rows the board lists get its state/flags/name/zone
  /// (the board's annotation wins over what this tablet guessed) and, from
  /// v3.5, product / hardware revision / firmware version; after the
  /// last page, rows the board no longer lists and that were only ever
  /// board-sourced are pruned.
  final _tableSeen = <String>{};

  Future<void> _handleDeviceTable(
      SafrDeviceTablePayload page, DateTime now) async {
    if (page.page == 1) _tableSeen.clear();
    for (final e in page.entries) {
      _tableSeen.add(e.mac);
      final existing = await (db.select(db.meshDevices)
            ..where((t) => t.mac.equals(e.mac)))
          .getSingleOrNull();
      final live = existing != null && existing.registryState != 'enrolled';
      final wasPending =
          (existing?.boardFlags ?? 0) & SafrDeviceFlags.pendingLimits != 0;
      await db.into(db.meshDevices).insertOnConflictUpdate(
            MeshDevicesCompanion(
              mac: Value(e.mac),
              role: Value(e.role == SafrNodeRole.unknown
                  ? (existing?.role ?? SafrNodeRole.unknown.wire)
                  : e.role.wire),
              layer: Value(existing?.layer ?? 0),
              parentMac: Value(existing?.parentMac),
              lastRssi: Value(existing?.lastRssi),
              batteryPct: Value(existing?.batteryPct),
              firstSeenAt: Value(existing?.firstSeenAt ?? now),
              lastSeenAt: Value(existing?.lastSeenAt ??
                  (e.lastSeenAgeS == null
                      ? now
                      : now.subtract(Duration(seconds: e.lastSeenAgeS!)))),
              lastHeartbeatAt: Value(existing?.lastHeartbeatAt),
              lastBootCtr: Value(existing?.lastBootCtr ?? 0),
              lastMsgCtr: Value(existing?.lastMsgCtr ?? 0),
              supervisionState: Value(existing?.supervisionState ?? 0),
              name: Value(e.name.isNotEmpty ? e.name : existing?.name),
              registryState: Value(live ? null : 'enrolled'),
              lastDevSeq: Value(existing?.lastDevSeq ?? 0),
              alarmLatched: Value(existing?.alarmLatched ?? 0),
              alarmLatchedAt: Value(existing?.alarmLatchedAt),
              boardState: Value(e.state.wire),
              boardFlags: Value(e.flags),
              tableSyncedAt: Value(now),
              // v3.5: only what the board actually knows; a v3.2 page (or
              // a 0 / empty field) leaves the stored values alone.
              productCode:
                  Value(_knownProduct(e.productCode) ?? existing?.productCode),
              hwRev: Value(_knownHwRev(e.hwRev) ?? existing?.hwRev),
              fwVersion: Value(_knownFw(e.fwVersion) ?? existing?.fwVersion),
              // v3.8 (format 2): the board's ids are the truth; an older
              // page leaves what this tablet holds.
              zoneId: Value(page.hasLabelFields ? e.zoneId : existing?.zoneId),
              addressId: Value(
                  page.hasLabelFields ? e.addressId : existing?.addressId),
              linkKind: Value(
                  page.hasLabelFields ? e.linkKind : existing?.linkKind ?? 0),
              // v3.17 (format 3): the board's CAPS; 0 there is "not
              // stated" — what the unit itself announced stays. An older
              // page leaves what this tablet holds.
              caps: Value(
                  page.hasCapsFields && e.caps != 0 ? e.caps : existing?.caps),
              limitWarnings: Value(existing?.limitWarnings ?? 0),
            ),
          );
      if (e.pendingLimits != wasPending) {
        onPendingLimitsChanged?.call(e.mac, e.pendingLimits);
      }
    }
    if (page.isLastPage) {
      final listed = Set.of(_tableSeen);
      await db.pruneUnlistedBoardRows(listed);
      _tableSeen.clear();
      onDeviceTableSynced?.call(listed);
    }
  }

  /// LABEL_TABLE pages of one kind, gathered until the last; the tablet's
  /// copy then becomes exactly the board's table (spec §14.2).
  final _labelPages = <SafrLabelKind, Map<int, String>>{};

  Future<void> _handleLabelTable(SafrLabelTablePayload page) async {
    final gathered = page.page == 1
        ? (_labelPages[page.kind] = <int, String>{})
        : (_labelPages[page.kind] ??= <int, String>{});
    for (final l in page.labels) {
      gathered[l.id] = l.name;
    }
    if (page.isLastPage) {
      _labelPages.remove(page.kind);
      await db.replaceLabels(page.kind.wire, gathered);
      onLabelTableSynced?.call(page.kind);
    }
  }

  /// LIMIT_TABLE pages, gathered until the last; the tablet's copy then
  /// becomes exactly the board's table, with its REV (spec §15.3).
  final _limitPages = <SafrLimit>[];

  Future<void> _handleLimitTable(
      SafrLimitTablePayload page, DateTime now) async {
    if (page.page <= 1) _limitPages.clear();
    _limitPages.addAll(page.limits);
    if (!page.isLastPage) return;
    final rows = [
      for (final l in _limitPages)
        SensorLimitsCompanion.insert(
          scope: l.scope.wire,
          ref: l.scope == SafrLimitScope.zone ? '${l.zoneId}' : l.mac!,
          flags: l.values.flags,
          tMinTenths: l.values.tMinTenths,
          tMaxTenths: l.values.tMaxTenths,
          hMin: l.values.hMin,
          hMax: l.values.hMax,
        ),
    ];
    _limitPages.clear();
    await db.replaceSensorLimits(page.rev, rows, now);
  }

  /// RULE_TABLE pages, gathered until the last; the tablet's copy then
  /// becomes exactly the board's table, with its REV (spec §14.4).
  final _rulePages = <SafrRule>[];

  Future<void> _handleRuleTable(SafrRuleTablePayload page, DateTime now) async {
    if (page.page <= 1) _rulePages.clear();
    _rulePages.addAll(page.rules);
    if (!page.isLastPage) return;
    final rows = [
      for (final r in _rulePages)
        CauseRulesCompanion.insert(ruleId: Value(r.id), record: r.build()),
    ];
    _rulePages.clear();
    await db.replaceCauseRules(page.rev, rows, now);
  }

  /// ACTION_TABLE pages, the same way (spec §14.11).
  final _actionPages = <SafrAction>[];

  Future<void> _handleActionTable(
      SafrActionTablePayload page, DateTime now) async {
    if (page.page <= 1) _actionPages.clear();
    _actionPages.addAll(page.actions);
    if (!page.isLastPage) return;
    final rows = [
      for (final a in _actionPages)
        RuleActionsCompanion.insert(
          actionId: Value(a.id),
          kind: a.kind,
          mode: a.mode,
          durationS: a.durationS,
          name: a.name,
        ),
    ];
    _actionPages.clear();
    await db.replaceRuleActions(page.rev, rows, now);
  }

  /// RULE_EVENT (spec §14.12): one row of the event history, in the words
  /// of that moment — the rule's number in the list, the cause unit's name
  /// and the action's name as the tablet holds them now, and for a limit
  /// rule the reading and the limit of the unit's own EVENT. A rule that did
  /// not fire because no output was found is a trouble; the rest is news.
  Future<void> _insertRuleEvent(
    SafrWireFrame frame,
    SafrRuleEventPayload p,
    int packetId,
    DateTime now,
  ) async {
    final ruleIds = await (db.selectOnly(db.causeRules)
          ..addColumns([db.causeRules.ruleId])
          ..orderBy([OrderingTerm.asc(db.causeRules.ruleId)]))
        .map((r) => r.read(db.causeRules.ruleId)!)
        .get();
    final index = ruleIds.indexOf(p.ruleId);
    final unit = await (db.select(db.meshDevices)
          ..where((t) => t.mac.equals(p.causeMac)))
        .getSingleOrNull();
    String? action;
    for (final b in builtinActions) {
      if (b.id == p.actionId) action = b.name;
    }
    action ??= (await (db.select(db.ruleActions)
              ..where((t) => t.actionId.equals(p.actionId)))
            .getSingleOrNull())
        ?.name;
    final reading = await _ruleCauseReading(p, now);
    final words = ruleEventWords(
      event: p,
      ruleNumber: index < 0 ? null : index + 1,
      causeUnit: unit?.name?.isNotEmpty == true ? unit!.name! : p.causeMac,
      actionName: action,
      causeReading: reading == null
          ? null
          : ruleCauseReadingWords(
              p.eventCode,
              ended: p.what == SafrRuleEventWhat.ended,
              tempTenths: reading.tempTenths,
              humidityPct: reading.humidityPct,
              limit: reading.limit,
            ),
    );
    await db.into(db.deviceEvents).insert(DeviceEventsCompanion.insert(
          receivedAt: now,
          // The Central did it: the line is the Central's.
          deviceMac: safrCentralMac,
          msgType: SafrMsgType.ruleEvent.wire,
          // Not an EVENT of a unit: its cause's code is in the details,
          // never in the column the unit events are read by.
          severity: p.what == SafrRuleEventWhat.noOutput ? 1 : 0,
          packetId: Value(packetId),
          detailJson: jsonEncode({
            'kind': 'rule_event',
            'description': words,
            'msg_id': frame.msgId,
            'rule_id': p.ruleId,
            'what': p.what.wire,
            'cause_mac': p.causeMac,
            'event_code': p.eventCodeRaw,
            'action_id': p.actionId,
            'mode': p.mode,
            'seconds': p.seconds,
            'units': p.units,
            // The cause's reading and limit, as its own EVENT kept them.
            if (reading?.tempTenths != null) 'temp_tenths': reading!.tempTenths,
            if (reading?.humidityPct != null)
              'humidity_pct': reading!.humidityPct,
            if (reading?.limit != null) 'limit': reading!.limit!.toJson(),
          }),
        ));
  }

  /// The limit a live limit EVENT (§15.5) was judged against, to keep with
  /// its line (2026-12-03): the unit's own entry, else its zone's, as the
  /// tablet holds the Central's table at this moment. Null when that cannot
  /// be said for sure (`limitStampOf`) — the line then has its reading
  /// alone. Never for a journal replay: its limits were those of then.
  Future<LimitStamp?> _limitStampFor(
    String mac,
    MeshDevice? unit,
    SafrEventPayload p,
  ) async {
    if (!p.eventCode.isLimit) return null;
    SafrLimitValues? valuesOf(SensorLimit? r) => r == null
        ? null
        : SafrLimitValues(
            tempOn: r.flags & safrLimitFlagTemp != 0,
            tMinTenths: r.tMinTenths,
            tMaxTenths: r.tMaxTenths,
            humOn: r.flags & safrLimitFlagHum != 0,
            hMin: r.hMin,
            hMax: r.hMax,
          );
    Future<SensorLimit?> entry(SafrLimitScope scope, String ref) =>
        (db.select(db.sensorLimits)
              ..where((t) => t.scope.equals(scope.wire) & t.ref.equals(ref)))
            .getSingleOrNull();
    final zoneId = unit?.zoneId ?? 0;
    final own = valuesOf(await entry(SafrLimitScope.unit, mac));
    final zone = own != null || zoneId == 0
        ? null
        : valuesOf(await entry(SafrLimitScope.zone, '$zoneId'));
    final zoneName = zone == null
        ? null
        : (await (db.select(db.deviceLabels)
                  ..where((t) =>
                      t.kind.equals(SafrLabelKind.zone.wire) &
                      t.labelId.equals(zoneId)))
                .getSingleOrNull())
            ?.name;
    return limitStampOf(
      code: p.eventCode,
      cleared: p.eventType == SafrEventType.okRestore,
      tempTenths: p.tempTenths,
      humidityPct: p.humidityPct,
      own: own,
      zone: zone,
      zoneName: zoneName,
      pending: (unit?.boardFlags ?? 0) & SafrDeviceFlags.pendingLimits != 0,
    );
  }

  /// How long before a RULE_EVENT the unit's own EVENT may have arrived and
  /// still be its cause: the board hands the EVENT to the tablet first and
  /// judges the rules right after (§14.6), so they are seconds apart.
  static const ruleCauseWindow = Duration(minutes: 2);

  /// The reading behind a limit rule that fired or ended, and the limit it
  /// was judged against: those of the cause unit's own EVENT of that code —
  /// the newest one, when it is of the kind the rule speaks of (the warning
  /// for "disparou", its OK for "terminou") and arrived within
  /// [ruleCauseWindow]. Null otherwise (the EVENT was lost and the board
  /// knew from the unit's OUT_STATE; a fire cause): the line then says no
  /// number, never one of another moment.
  Future<({int? tempTenths, int? humidityPct, LimitStamp? limit})?>
      _ruleCauseReading(SafrRuleEventPayload p, DateTime now) async {
    if (!p.eventCode.isLimit) return null;
    final ended = p.what == SafrRuleEventWhat.ended;
    if (!ended && p.what != SafrRuleEventWhat.fired) return null;
    final row = await (db.select(db.deviceEvents)
          ..where((t) =>
              t.deviceMac.equals(p.causeMac) &
              t.msgType.equals(SafrMsgType.event.wire) &
              t.eventCode.equals(p.eventCodeRaw))
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(1))
        .getSingleOrNull();
    if (row == null ||
        (row.eventType == SafrEventType.okRestore.wire) != ended ||
        now.difference(row.receivedAt) > ruleCauseWindow) {
      return null;
    }
    try {
      final detail = jsonDecode(row.detailJson);
      if (detail is! Map || detail['historic'] == true) return null;
      return (
        tempTenths: (detail['temp_tenths'] as num?)?.toInt(),
        humidityPct: (detail['humidity_pct'] as num?)?.toInt(),
        limit: LimitStamp.fromJson(detail['limit']),
      );
    } catch (_) {
      return null;
    }
  }

  Future<int> _insertEvent({
    required String srcMac,
    required int msgId,
    required int hops,
    required SafrEventPayload p,
    required int packetId,
    required DateTime now,
    bool retx = false,
    bool historic = false,
    int? jrnSeq,
    LimitStamp? limit,
  }) {
    return db.into(db.deviceEvents).insert(DeviceEventsCompanion.insert(
          receivedAt: now,
          deviceMac: srcMac,
          msgType: SafrMsgType.event.wire,
          eventType: Value(p.eventTypeRaw),
          eventCode: Value(p.eventCodeRaw),
          severity: p.eventType.severity,
          packetId: Value(packetId),
          devSeq: Value(p.devSeq),
          detailJson: jsonEncode({
            'msg_id': msgId,
            'hops': hops,
            'device_ts': p.timestamp.toIso8601String(),
            'battery_pct': p.batteryPct,
            'smoke_raw': p.smokeRaw,
            'temp_tenths': p.tempTenths,
            'humidity_pct': p.humidityPct,
            'ac_ok': p.acOk,
            'on_battery': p.onBattery,
            'charging': p.charging,
            'tamper': p.tamper,
            'fault_flags': p.faultFlags,
            'fault_code': p.faultCode,
            if (limit != null) 'limit': limit.toJson(),
            if (retx) 'retx': true,
            if (historic) 'historic': true,
            if (jrnSeq != null) 'jrn_seq': jrnSeq,
          }),
        ));
  }

  /// How long a repeated OUTAGE_REPORT is still the same report: the unit
  /// sends it for at most 3 × 2 s + 5 × 60 s (spec §7.17).
  static const outageRepeatWindow = Duration(minutes: 10);

  Future<void> _insertOutage(
    SafrWireFrame frame,
    SafrOutageReportPayload p,
    int packetId,
    DateTime now,
  ) async {
    final raw =
        p.build().map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final recent = await (db.select(db.deviceEvents)
          ..where((t) =>
              t.deviceMac.equals(frame.srcMac) &
              t.msgType.equals(SafrMsgType.outageReport.wire) &
              t.receivedAt.isBiggerThanValue(now.subtract(outageRepeatWindow))))
        .get();
    for (final row in recent) {
      try {
        final detail = jsonDecode(row.detailJson);
        if (detail is Map && detail['raw'] == raw) return;
      } catch (_) {
        // An unreadable row is not this report.
      }
    }
    await db.into(db.deviceEvents).insert(DeviceEventsCompanion.insert(
          receivedAt: now,
          deviceMac: frame.srcMac,
          msgType: SafrMsgType.outageReport.wire,
          // Trouble: the unit was unreachable for that long. A unit that left
          // its parent by itself for a better path is the network re-forming:
          // news, however the move ended, unless it had to restart (v3.15;
          // 2026-11-25: a reorganisation is never a PROBLEMA).
          severity: p.reorganisation ? 0 : 1,
          packetId: Value(packetId),
          detailJson: jsonEncode({
            'kind': 'outage',
            'description': p.describe(),
            'raw': raw,
            'msg_id': frame.msgId,
            'duration_s': p.duration.inSeconds,
            'cause': p.cause.wire,
            'flags': p.flags,
            'rescues': p.rescues,
            'rescues_missed': p.rescuesMissed,
            'any_rounds': p.anyRounds,
            'restarts': p.restarts,
            'end': p.end.wire,
            if (p.moveTo != null) 'move_to': p.moveTo,
            if (p.moveFrom != null) 'move_from': p.moveFrom,
            if (p.pathBefore != null) 'path_before': p.pathBefore,
            if (p.pathAfter != null) 'path_after': p.pathAfter,
          }),
        ));
  }

  Future<void> _insertDiagnostic(
    SafrWireFrame frame,
    int packetId,
    DateTime now, {
    String? overrideKind,
  }) async {
    final errorKind = overrideKind ??
        switch (frame.error!) {
          SafrWireError.authFailed => 'auth_failed',
          SafrWireError.crcFailed => 'crc_failed',
          SafrWireError.foreignSystem => 'foreign_system',
          _ => 'parse_error',
        };
    await db.into(db.deviceEvents).insert(DeviceEventsCompanion.insert(
          receivedAt: now,
          deviceMac: frame.srcMac.isEmpty ? '?' : frame.srcMac,
          msgType: frame.msgTypeRaw,
          severity: 1, // trouble: the link needs attention
          errorKind: Value(errorKind),
          packetId: Value(packetId),
          detailJson: jsonEncode({
            'error': errorKind,
            'msg_id': frame.msgId,
            'len': frame.lenField,
            if (frame.systemId != null) 'system_id': frame.systemId,
          }),
        ));
  }
}

String _hexPreview(Uint8List bytes) {
  final end = bytes.length < 32 ? bytes.length : 32;
  return bytes
      .sublist(0, end)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join(' ');
}

/// Wires the ingest pipeline to the live serial stream. Watched once at
/// central-mode startup (main.dart).
final safrIngestProvider = Provider<SafrIngestService>((ref) {
  final serial = ref.watch(serialProvider.notifier);
  final link = ref.read(serialLinkProvider.notifier);
  final downlink = ref.read(safrDownlinkProvider);
  final traffic = ref.read(safrTrafficProvider);
  final otaBus = ref.read(otaBoardBusProvider);
  final rolloutBus = ref.read(otaRolloutBusProvider);

  final service = SafrIngestService(
    db: ref.watch(appDatabaseProvider),
    identity: () => ref.read(safrIdentityProvider),
    onForeignSystem: (sid) {
      final notifier = ref.read(foreignSystemIdProvider.notifier);
      if (notifier.state != sid) notifier.state = sid;
    },
    setupIdentity: () => ref.read(setupChannelProvider),
    onCode: downlink.handleCode,
    onOtaBoardEvent: otaBus.emit,
    onOtaRolloutEvent: rolloutBus.emit,
    onValidFrame: link.reportValidFrame,
    onInvalidFrame: link.reportInvalidFrame,
    onAckRequired: downlink.sendAck,
    onAckReceived: (ack, src) => downlink.handleAck(ack, srcMac: src),
    onDeviceTableSynced: (listed) {
      ref.read(boardSyncProvider.notifier).tableArrived(listed);
      ref.read(setupSaveProvider.notifier).deviceTableArrived();
    },
    onLabelTableSynced: (kind) =>
        ref.read(setupSaveProvider.notifier).labelTableArrived(kind),
    onPendingLimitsChanged: (mac, pending) =>
        ref.read(limitSaveProvider.notifier).pendingLimitsChanged(mac, pending),
    onJournalData: downlink.handleJournalData,
    onTraffic: (mac, severity, parentMac, msgType, eventCode, uptimeS, bootCtr,
            boardRssi) =>
        traffic.emit(SafrTrafficTick(
      mac: mac,
      direction: SafrTrafficDirection.uplink,
      severity: severity,
      parentMac: parentMac,
      msgType: msgType,
      eventCode: eventCode,
      uptimeS: uptimeS,
      bootCtr: bootCtr,
      boardRssi: boardRssi,
    )),
  );

  final sub = serial.dataStream.listen((bytes) {
    service.handleFrame(bytes, deviceId: serial.connectedDeviceId ?? 'unknown');
  });
  ref.onDispose(sub.cancel);
  return service;
});

/// SYSTEM_ID seen in the header of the last frame the board sent that was
/// NOT ours (null once a frame authenticates). The tablet shows a banner:
/// the board belongs to another installation, or the wrong backup was
/// imported here (lifecycle §7).
final foreignSystemIdProvider = StateProvider<int?>((_) => null);

/// The setup-channel identity (SYSTEM_ID 0x0000, key from the board sticker)
/// while a SET_INSTALLATION / GET_CODE exchange is in flight; null otherwise.
final setupChannelProvider = StateProvider<SafrIdentity?>((_) => null);
