import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/safr/safr_encoder.dart';
import '../domain/safr/safr_identity.dart';
import 'central_installation_provider.dart';
import 'ota_rollout_events_provider.dart';
import '../domain/safr/safr_v2_frame.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'safr_ingest_provider.dart' show setupChannelProvider;
import 'safr_traffic_provider.dart';
import 'serial_link_provider.dart';
import 'serial_provider.dart';
import 'supervision_provider.dart';

/// Central → root downlink (docs/safr/protocol-safr-v3.md §7.5–7.9, §9):
/// - ACKs uplink frames that carry F_ACK_REQ (called by the ingest pipeline);
/// - sends TIME_SYNC on link-up and hourly so device timestamps become real;
/// - sends LINK_CHECK every 30 s — downlink path supervision (§9.3,
///   UL 864 integrity / EN 54-25 both-directions verification);
/// - requests the root's event journal on link-up (§7.8 — EN 54-25
///   "no alarm lost") and paginates until the root answers EMPTY;
/// - sends COMMANDs with pending-ACK tracking: 3 attempts / 2 s backoff, then
///   a TROUBLE "comando sem confirmação" event;
/// - RESET (§7.1.4): the ONLY path that clears the alarm latch, and only
///   after the root confirms;
/// - carries the frames of a firmware push (§13.3) through the same
///   pending-ACK tracking, with the timeouts the push asks for and, for a
///   chunk, its raw bytes right behind the frame;
/// - asks for the rollout table and steers a rollout (§13.6): GET_ROLLOUT
///   like GET_DEVICE_TABLE, OTA_CONTROL tracked like every command.
class SafrDownlink {
  SafrDownlink(this._ref);

  static const _retryBackoff = Duration(seconds: 2);
  static const _retryMax = 3;
  static const _linkCheckPeriod = Duration(seconds: 30);
  static const _jrnSeqMetaKey = 'safr_jrn_seq';

  final Ref _ref;
  SafrEncoder _encoder = SafrEncoder();
  final _pending = <int, _PendingTx>{};
  Timer? _hourlySync;
  Timer? _linkCheck;
  bool _linkCheckFailing = false;
  bool _journalDraining = false;
  int _jrnHighWater = 0;
  bool _disposed = false;

  /// COMMANDs sent to a unit — or to all, broadcast — by MSG_ID: the units'
  /// own ACKs are still to come. The board ACKs a COMMAND before relaying
  /// it (protocol §7.5), each unit ACKs it again when it arrives
  /// (siot_netcore.c, "ACK every time"), and the board relays those ACKs up
  /// like every uplink frame. For a broadcast the first ACK is the board's
  /// (it answers before relaying); every later one is a unit's.
  ///
  /// Since v3.6 (protocol §9.1) the board's ACK does not end the retries of
  /// a command into the mesh: every hop down is one broadcast with no
  /// retry, so the tablet keeps retransmitting (same MSG_ID, fresh
  /// MSG_CTR, [_retryMax] transmissions [_retryBackoff] apart) until the
  /// unit's own ACK — for a broadcast, until every online powered unit
  /// ACKed. The board and the nodes relay the duplicates onward. A battery
  /// unit's command waits in its parent's mailbox (§12.5): not retried.
  final _awaitingUnit = <int, _AwaitingUnit>{};

  /// How long a unit's ACK may come after the command left: seconds for a
  /// mains unit; for a broadcast, a battery detector's comes on its next
  /// wake — up to 60 s (protocol §12.2) plus the mesh — so its window is
  /// the tracker's (DeviceCommandTracker.broadcastWindow) with a margin.
  static const _unitAckWindow = Duration(seconds: 15);
  static const _broadcastAckWindow = Duration(seconds: 130);

  final _deliveries = StreamController<String>.broadcast();

  /// The MAC of every unit that confirmed a COMMAND of this tablet itself
  /// (its own ACK, not the board's): the command reached it.
  Stream<String> get deliveries => _deliveries.stream;

  /// Re-keys the encoder for the imported installation. A fresh BOOT_CTR
  /// keeps CCM nonces unique across the switch (spec §9.1); MSG_ID restarts,
  /// which is fine because nothing is pending before the link is up.
  void setIdentity(SafrIdentity id) {
    _encoder = SafrEncoder(systemId: id.systemId, key: id.key);
  }

  void start() {
    setIdentity(_ref.read(safrIdentityProvider));
    _ref.listen<SafrIdentity>(safrIdentityProvider, (_, next) {
      setIdentity(next);
    });
    _ref.listen<SerialLinkStatus>(serialLinkProvider, (prev, next) {
      if (next == SerialLinkStatus.connected &&
          prev != SerialLinkStatus.connected) {
        _onLinkUp();
      }
      // The board went silent behind an open port (spec §9.3): one trouble
      // for the site, restored when its frames come back.
      if (next == SerialLinkStatus.stalled) {
        _insertSyntheticEvent(
          severity: 1,
          kind: 'board_silent',
          description:
              'Placa sem resposta há ${serialLinkSilence.inSeconds} s — '
              'instalação sem supervisão',
        );
      } else if (prev == SerialLinkStatus.stalled &&
          next == SerialLinkStatus.connected) {
        _insertSyntheticEvent(
          severity: 0,
          kind: 'board_restored',
          description: 'Placa voltou a responder',
        );
      }
    });
    _hourlySync = Timer.periodic(const Duration(hours: 1), (_) {
      if (_connected) sendTimeSync();
    });
    _linkCheck = Timer.periodic(_linkCheckPeriod, (_) {
      if (_connected) _sendLinkCheck();
    });
  }

  bool get _connected =>
      _ref.read(serialLinkProvider) == SerialLinkStatus.connected;

  Future<void> _onLinkUp() async {
    await sendTimeSync();
    await requestJournalBackfill();
    await sendGetInstallation();
    await sendGetDeviceTable();
    // v3.17 (§15.3): the limit table, after the device table — whose
    // format-3 request also brings the label tables (§7.12), so the zones
    // are known when the limits arrive. An older board stays silent.
    await sendGetLimits();
    // v3.18 (§14.11, §14.4): the user actions, then the rules that name
    // them. A board that does not know them stays silent, and the tabs say
    // the Central needs the new firmware.
    await sendGetActions();
    await sendGetRules();
    // Whoever asks the board something once the link is up does it now:
    // the rollout controller sends GET_ROLLOUT (§13.6).
    if (!_disposed) _ref.read(linkUpSequenceProvider.notifier).state++;
  }

  /// v3.2 (spec §7.6 0x18): asks the board for its device table; the pages
  /// come back as DEVICE_TABLE frames routed by ingest. No ACK expected.
  /// v3.8: always asks for format 2 (product fields, label ids, link; the
  /// board then also sends its label tables); an older board answers in
  /// the layout it knows. v3.17: format 3 — the same plus each unit's CAPS
  /// (COUNT bit 5); a board that does not know it answers format 2.
  Future<void> sendGetDeviceTable({int page = 0}) async {
    final frame = _encoder.encode(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(
          cmd: SafrCommand.getDeviceTable,
          args: SafrGetDeviceTableArgs.build(page: page)),
      dstMac: safrBroadcastMacBytes,
    );
    await _write(frame);
  }

  /// v3.17 (spec §15.3, §7.6 0x29): asks the board for its limit table;
  /// the pages come back as LIMIT_TABLE frames routed by ingest. No ACK.
  Future<void> sendGetLimits({int page = 0}) async {
    final frame = _encoder.encode(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(
          cmd: SafrCommand.getLimits,
          args: SafrGetLimitsArgs.build(page: page)),
      dstMac: safrBroadcastMacBytes,
    );
    await _write(frame);
  }

  /// v3.18 (spec §14.4, §7.6 0x25): asks the board for its rule table; the
  /// pages come back as RULE_TABLE frames routed by ingest. No ACK.
  Future<void> sendGetRules({int page = 0}) async {
    final frame = _encoder.encode(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(
          cmd: SafrCommand.getRules, args: SafrGetPageArgs.build(page: page)),
      dstMac: safrBroadcastMacBytes,
    );
    await _write(frame);
  }

  /// v3.18 (spec §14.11, §7.6 0x2C): asks the board for its user actions;
  /// the pages come back as ACTION_TABLE frames. No ACK.
  Future<void> sendGetActions({int page = 0}) async {
    final frame = _encoder.encode(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(
          cmd: SafrCommand.getActions, args: SafrGetPageArgs.build(page: page)),
      dstMac: safrBroadcastMacBytes,
    );
    await _write(frame);
  }

  // ── v3.2 lifecycle commands (spec §7.6, lifecycle §5) ─────────────

  /// Result of a lifecycle command: `ok` from the board's ACK, `detail`
  /// explains a refusal, null detail = no ACK at all (timeout).
  Future<LifecycleResult> _lifecycle({
    required SafrCommand cmd,
    required Uint8List args,
    required Uint8List dstMac,
    required String description,
    String? targetMac,
  }) async {
    final ack = await _sendTrackedAck(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(cmd: cmd, args: args),
      dstMac: dstMac,
      description: description,
      targetMac: targetMac,
    );
    if (ack == null) return const LifecycleResult(false, null);
    return LifecycleResult(ack.status == SafrAckStatus.ok, ack.detail);
  }

  Future<LifecycleResult> sendSetDevice(String mac, String name) => _lifecycle(
        cmd: SafrCommand.setDevice,
        args: SafrSetDeviceArgs(mac: mac, name: name).build(),
        dstMac: safrMacToBytes(mac),
        description: 'renomear dispositivo',
        targetMac: mac,
      );

  // ── v3.8 labels (spec §14.1 / §14.2) — board-only, never relayed ──

  /// A unit's zone and endereçamento (0 = none). Board-only: nothing goes
  /// into the mesh, no detector wakes for it.
  Future<LifecycleResult> sendSetDeviceIds(
          String mac, int zoneId, int addressId) =>
      _lifecycle(
        cmd: SafrCommand.setDeviceIds,
        args: SafrSetDeviceIdsArgs.build(
            mac: mac, zoneId: zoneId, addressId: addressId),
        dstMac: safrBroadcastMacBytes,
        description: 'zona e endereçamento do dispositivo',
        targetMac: mac,
      );

  /// Create (a new id) or rename (a known id) a label. The board answers
  /// with the kind's LABEL_TABLE pages, which ingest mirrors.
  Future<LifecycleResult> sendSetLabel(
          SafrLabelKind kind, int id, String name) =>
      _lifecycle(
        cmd: SafrCommand.setLabel,
        args: SafrSetLabelArgs.build(kind: kind, id: id, name: name),
        dstMac: safrBroadcastMacBytes,
        description: '${kind.singular.toLowerCase()} "$name"',
      );

  /// Delete a label; refused (`inUse`) while a unit still carries it.
  Future<LifecycleResult> sendDelLabel(SafrLabelKind kind, int id) =>
      _lifecycle(
        cmd: SafrCommand.delLabel,
        args: SafrDelLabelArgs.build(kind: kind, id: id),
        dstMac: safrBroadcastMacBytes,
        description: 'apagar ${kind.singular.toLowerCase()}',
      );

  // ── v3.17 sensor limits (spec §15.3) — board-only, never relayed ──

  /// Create or replace the limits of one zone or one unit. The board ACKs,
  /// answers with every LIMIT_TABLE page — the confirmation — and then
  /// sends each affected unit its effective limits (§15.4).
  Future<LifecycleResult> sendSetLimit(SafrLimit limit) => _lifecycle(
        cmd: SafrCommand.setLimit,
        args: SafrSetLimitArgs.build(limit),
        dstMac: safrBroadcastMacBytes,
        description: 'limites de temperatura e umidade',
        targetMac: limit.mac,
      );

  /// Delete a unit's own limits (it follows its zone again) or a zone's.
  Future<LifecycleResult> sendDelLimit({int? zoneId, String? mac}) =>
      _lifecycle(
        cmd: SafrCommand.delLimit,
        args: zoneId != null
            ? SafrDelLimitArgs.zone(zoneId)
            : SafrDelLimitArgs.unit(mac!),
        dstMac: safrBroadcastMacBytes,
        description: 'apagar limites próprios',
        targetMac: mac,
      );

  // ── v3.18 rules and actions (spec §14.3, §14.11) — board-only ─────

  /// Create or replace a rule. The board ACKs and answers with every
  /// RULE_TABLE page — the confirmation.
  Future<LifecycleResult> sendSetRule(SafrRule rule) => _lifecycle(
        cmd: SafrCommand.setRule,
        args: SafrSetRuleArgs.build(rule),
        dstMac: safrBroadcastMacBytes,
        description: 'regra de causa e efeito',
      );

  /// Delete a rule; the same RULE_TABLE follow-up.
  Future<LifecycleResult> sendDelRule(int ruleId) => _lifecycle(
        cmd: SafrCommand.delRule,
        args: SafrIdArgs.build(ruleId),
        dstMac: safrBroadcastMacBytes,
        description: 'apagar regra',
      );

  /// Create or replace a user action; answered with every ACTION_TABLE
  /// page.
  Future<LifecycleResult> sendSetAction(SafrAction action) => _lifecycle(
        cmd: SafrCommand.setAction,
        args: SafrSetActionArgs.build(action),
        dstMac: safrBroadcastMacBytes,
        description: 'ação "${action.name}"',
      );

  /// Delete a user action; refused (`inUse`) while a rule names it.
  Future<LifecycleResult> sendDelAction(int actionId) => _lifecycle(
        cmd: SafrCommand.delAction,
        args: SafrIdArgs.build(actionId),
        dstMac: safrBroadcastMacBytes,
        description: 'apagar ação',
      );

  Future<LifecycleResult> sendRetireDevice(String mac) => _lifecycle(
        cmd: SafrCommand.retireDevice,
        args: SafrMacArgs.build(mac),
        dstMac: safrBroadcastMacBytes,
        description: 'aposentar dispositivo',
        targetMac: mac,
      );

  Future<LifecycleResult> sendUnretireDevice(String mac) => _lifecycle(
        cmd: SafrCommand.unretireDevice,
        args: SafrMacArgs.build(mac),
        dstMac: safrBroadcastMacBytes,
        description: 'reativar dispositivo',
        targetMac: mac,
      );

  Future<LifecycleResult> sendReplaceDevice(String oldMac, String newMac) =>
      _lifecycle(
        cmd: SafrCommand.replaceDevice,
        args: SafrReplaceDeviceArgs.build(oldMac: oldMac, newMac: newMac),
        dstMac: safrBroadcastMacBytes,
        description: 'substituir dispositivo',
        targetMac: oldMac,
      );

  /// Remote factory reset: DST must be the unit itself (never broadcast).
  Future<LifecycleResult> sendDecommission(String mac) => _lifecycle(
        cmd: SafrCommand.decommission,
        args: SafrMacArgs.build(mac),
        dstMac: safrMacToBytes(mac),
        description: 'apagar dispositivo da placa',
        targetMac: mac,
      );

  Future<LifecycleResult> sendForgetDevice(String mac) => _lifecycle(
        cmd: SafrCommand.forgetDevice,
        args: SafrMacArgs.build(mac),
        dstMac: safrBroadcastMacBytes,
        description: 'esquecer dispositivo',
        targetMac: mac,
      );

  // ── Setup channel (spec §3.1 v3.2, lifecycle §4.1 / §5 B) ─────────

  /// Runs [body] with the setup-channel identity open: frames from the
  /// board under SYSTEM_ID 0x0000 are then accepted by ingest.
  Future<T> _withSetupChannel<T>(
      Uint8List setupKey, Future<T> Function(SafrEncoder enc) body) async {
    final identity = SafrIdentity(systemId: 0, key: setupKey);
    _ref.read(setupChannelProvider.notifier).state = identity;
    final enc = SafrEncoder(systemId: 0, key: setupKey);
    try {
      return await body(enc);
    } finally {
      _ref.read(setupChannelProvider.notifier).state = null;
    }
  }

  /// Case B: writes [code] into a board in SETUP. The board ACKs then reboots.
  Future<LifecycleResult> sendSetInstallation(
      Uint8List setupKey, SafrInstallationCode code, String boardMac) {
    return _withSetupChannel(setupKey, (enc) async {
      final ack = await _sendTrackedAck(
        msgType: SafrMsgType.command,
        payload: SafrCommandPayload.build(
            cmd: SafrCommand.setInstallation, args: code.build()),
        dstMac: safrMacToBytes(boardMac),
        description: 'gravar instalação na placa',
        encoder: enc,
      );
      if (ack == null) return const LifecycleResult(false, null);
      return LifecycleResult(ack.status == SafrAckStatus.ok, ack.detail);
    });
  }

  Completer<SafrInstallationCode>? _codeWaiter;

  /// Called by ingest for a CODE frame on the setup channel.
  void handleCode(SafrInstallationCode code) {
    final w = _codeWaiter;
    if (w != null && !w.isCompleted) w.complete(code);
  }

  /// "Ler código da placa": proves the board sticker and pulls the code over
  /// USB (lifecycle §4.1). Null on timeout (wrong pop, board in setup, or
  /// firmware without v3.2).
  Future<SafrInstallationCode?> sendGetCode(Uint8List setupKey) {
    return _withSetupChannel(setupKey, (enc) async {
      final waiter = _codeWaiter = Completer<SafrInstallationCode>();
      for (var attempt = 0; attempt < _retryMax; attempt++) {
        final frame = enc.encode(
          msgType: SafrMsgType.command,
          payload: SafrCommandPayload.build(cmd: SafrCommand.getCode),
          dstMac: safrBroadcastMacBytes,
        );
        await _write(frame);
        try {
          return await waiter.future.timeout(_retryBackoff);
        } on TimeoutException {
          continue;
        }
      }
      _codeWaiter = null;
      return null;
    });
  }

  /// v3.1 (spec §7.6): asks the board for its installation identity and
  /// enrolled device list over the serial link. The board's INSTALLATION
  /// reply is routed by the ingest pipeline, not here.
  Future<void> sendGetInstallation() {
    return _sendTracked(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(cmd: SafrCommand.getInstallation),
      dstMac: safrBroadcastMacBytes,
      description: 'consulta de instalação',
      notifyOnFail: false, // best-effort — the app still works without it
    ).then((_) {});
  }

  /// [raw]: bytes that follow the frame on the wire as they are (§13.3).
  Future<bool> _write(Uint8List frame, [Uint8List? raw]) {
    final serial = _ref.read(serialProvider.notifier);
    return raw == null
        ? serial.write(frame)
        : serial.writeFrameWithData(frame, raw);
  }

  /// ACKs a validated uplink frame — spec §9.1: process once, ACK every time.
  Future<void> sendAck(SafrWireFrame source) async {
    final frame = _encoder.encode(
      msgType: SafrMsgType.ack,
      payload: SafrAckPayload.build(ackedMsgId: source.msgId),
      dstMac: safrMacToBytes(source.srcMac),
    );
    await _write(frame);
    // The cyan packet going down = the unit's cyan LED: the tablet's ACK for
    // an EVENT it sent, or for the OTA_RESULT of its update (§13.4 — the
    // node posts SIOT_EVT_ACK_RECEIVED for every ACK addressed to it,
    // siot_netcore.c `on_ack`). A battery unit's HEARTBEAT too (the user's,
    // 2026-11-25, as before 2026-09-28): the ACK the tablet sends for it
    // travels the map back to the unit, whose LED turns cyan on that wake —
    // on its parent's answer (siot_leafcore.c `heartbeat_led`); the parent
    // drops the tablet's own ACK at the last hop (spec §12.5).
    if (source.msgType == SafrMsgType.event ||
        source.msgType == SafrMsgType.otaResult ||
        source.msgType == SafrMsgType.heartbeat) {
      _ref.read(safrTrafficProvider).emit(SafrTrafficTick(
            mac: source.srcMac,
            direction: SafrTrafficDirection.downlink,
            severity: 0,
            ack: true,
            msgType: SafrMsgType.ack,
          ));
    }
  }

  /// An ACK addressed to the tablet; [srcMac] = who confirms (the board, or
  /// the unit a COMMAND was for — see [deliveries]).
  void handleAck(SafrAckPayload ack, {String? srcMac}) {
    final awaiting = _awaitingUnit[ack.ackedMsgId];
    String? unit;
    if (awaiting != null && srcMac != null && ack.status == SafrAckStatus.ok) {
      if (awaiting.mac == safrBroadcastMac) {
        if (!awaiting.boardAcked) {
          awaiting.boardAcked = true;
        } else if (srcMac != awaiting.boardMac) {
          // A unit's own ACK. (The board ACKs the unit-addressed retries
          // of a broadcast too: not a unit, not a delivery.)
          unit = srcMac;
          awaiting.expected.remove(srcMac);
        }
      } else if (srcMac == awaiting.mac) {
        _awaitingUnit.remove(ack.ackedMsgId);
        unit = srcMac;
      }
    }
    if (unit != null) {
      if (!_deliveries.isClosed) _deliveries.add(unit);
      // The unit put a frame on the mesh (blue 500 ms on its LED, and the
      // board's as it relays it — siot_ui_led.c `on_tx`): it travels up.
      _ref.read(safrTrafficProvider).emit(SafrTrafficTick(
            mac: unit,
            direction: SafrTrafficDirection.uplink,
            severity: 0,
            ack: true,
            msgType: SafrMsgType.ack,
          ));
    }
    final pending = _pending[ack.ackedMsgId];
    if (pending == null) return;
    // The first ACK (the board's, for a mesh command) answers the caller.
    if (!pending.completer.isCompleted) pending.completer.complete(ack);
    // The retries go on while a unit the command was for has not confirmed
    // (v3.6): a unit-addressed command until its ACK, a broadcast until the
    // last expected unit's. A refusal, or nothing to wait for, ends them.
    final stillWaiting = ack.status == SafrAckStatus.ok &&
        awaiting != null &&
        awaiting.retryUntilUnit &&
        (awaiting.mac == safrBroadcastMac
            ? awaiting.expected.isNotEmpty
            : _awaitingUnit.containsKey(ack.ackedMsgId));
    if (stillWaiting) return;
    _pending.remove(ack.ackedMsgId);
    pending.retryTimer?.cancel();
  }

  /// Who a COMMAND into the mesh must still be confirmed by (v3.6): the
  /// powered unit it is addressed to, or — broadcast — every online powered
  /// unit of the registry (the board, layer 0, ACKs before relaying and is
  /// not waited for). Battery units get it from the mailbox on their next
  /// wake (§12.5), so nothing waits for them here.
  _AwaitingUnit _awaitingFor(String targetMac, DateTime now) {
    final units = _ref.read(supervisionProvider);
    if (targetMac == safrBroadcastMac) {
      final expected = <String>{
        for (final s in units)
          if (s.online &&
              s.device.layer >= 1 &&
              s.device.role != SafrNodeRole.leaf.wire)
            s.device.mac,
      };
      return _AwaitingUnit(
        mac: targetMac,
        until: now.add(_broadcastAckWindow),
        retryUntilUnit: expected.isNotEmpty,
        expected: expected,
        boardMac:
            units.where((s) => s.device.layer == 0).firstOrNull?.device.mac,
      );
    }
    final known = units.where((s) => s.device.mac == targetMac).firstOrNull;
    final leaf = known?.device.role == SafrNodeRole.leaf.wire;
    return _AwaitingUnit(
      mac: targetMac,
      until: now.add(_unitAckWindow),
      retryUntilUnit: !leaf,
    );
  }

  Future<void> sendTimeSync() async {
    final payload = SafrTimeSyncPayload.build(
      utcNow: DateTime.now().toUtc(),
      tzOffset: DateTime.now().timeZoneOffset,
    );
    await _sendTracked(
      msgType: SafrMsgType.timeSync,
      payload: payload,
      dstMac: safrBroadcastMacBytes,
      description: 'sincronização de horário',
    );
  }

  /// Sends a COMMAND to a device (or broadcast). Completes true when the
  /// root ACKs, false on timeout/error.
  Future<bool> sendCommand(
    String dstMac,
    SafrCommand cmd, {
    List<int> args = const [],
  }) {
    return _sendTracked(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(cmd: cmd, args: args),
      dstMac: safrMacToBytes(dstMac),
      description: 'comando ${cmd.name}',
      targetMac: dstMac,
    );
  }

  /// Operator alarm reset (spec §7.1.4 — UL 864/NFPA 72) to one device.
  /// True when the root ACKed it. The central's latch is cleared when the
  /// UNIT itself confirms ([confirmReset], on its own ACK): until then the
  /// alarm stays held, and the operator can try again.
  ///
  /// A unit the registry says is out of communication cannot confirm (it
  /// may be the one the fire took): for it the root's ACK clears the latch,
  /// or its alarm could never be reset. So does a system-wide reset
  /// ([safrBroadcastMac]).
  Future<bool> sendReset(String dstMac) async {
    final ok = await sendCommand(dstMac, SafrCommand.reset);
    if (ok && (dstMac == safrBroadcastMac || !_isOnline(dstMac))) {
      await _ref.read(appDatabaseProvider).clearAlarmLatch(mac: dstMac);
    }
    return ok;
  }

  /// The unit confirmed an operator RESET: its latch is cleared.
  Future<void> confirmReset(String mac) =>
      _ref.read(appDatabaseProvider).clearAlarmLatch(mac: mac);

  bool _isOnline(String mac) => _ref
      .read(supervisionProvider)
      .any((s) => s.device.mac == mac && s.online);

  // ── Firmware push (§13.3) ──────────────────────────────────────

  /// One firmware-update frame (OTA_PUSH_BEGIN / CHUNK / END), tracked like
  /// every F_ACK_REQ frame: up to [attempts] transmissions, [ackTimeout]
  /// apart, then `ack == null`. [raw] follows the frame on the wire in every
  /// transmission. [msgId]: send again under the MSG_ID of a transmission
  /// that was never answered (§9.1: same MSG_ID, fresh MSG_CTR).
  ///
  /// `ack == null` also when the port is closed. A failure raises no
  /// TROUBLE: the push reports it on its own screen.
  Future<SafrTxResult> sendOta({
    required SafrMsgType msgType,
    required Uint8List payload,
    required Duration ackTimeout,
    required String description,
    Uint8List? raw,
    int attempts = 1,
    int? msgId,
  }) {
    return _sendTrackedTx(
      msgType: msgType,
      payload: payload,
      dstMac: safrBroadcastMacBytes,
      description: description,
      notifyOnFail: false,
      raw: raw,
      backoff: ackTimeout,
      maxAttempts: attempts,
      msgId: msgId,
    );
  }

  /// OTA_BAUD (COMMAND 0x1A): asks the board to move the link to [baud].
  /// The board ACKs at the current speed and then switches; the caller
  /// switches the port after the ACK. Null = never confirmed.
  Future<SafrAckPayload?> sendOtaBaud(
    int baud, {
    Duration ackTimeout = _retryBackoff,
    int attempts = _retryMax,
  }) async {
    final tx = await _sendTrackedTx(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(
          cmd: SafrCommand.otaBaud, args: SafrOtaBaudArgs.build(baud)),
      dstMac: safrBroadcastMacBytes,
      description: 'velocidade do enlace',
      notifyOnFail: false,
      backoff: ackTimeout,
      maxAttempts: attempts,
    );
    return tx.ack;
  }

  // ── Rollout (§13.6) ────────────────────────────────────────────

  /// GET_ROLLOUT (COMMAND 0x1C): asks the board for its rollout table; the
  /// pages come back as OTA_ROLLOUT frames routed by ingest, one header per
  /// family that has something. No ACK expected. False = no port.
  Future<bool> sendGetRollout({int page = 0}) {
    final frame = _encoder.encode(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(
          cmd: SafrCommand.getRollout,
          args: SafrGetRolloutArgs.build(page: page)),
      dstMac: safrBroadcastMacBytes,
    );
    return _write(frame);
  }

  /// OTA_CONTROL (COMMAND 0x1D): start / pause / resume / abort. Tracked
  /// like every F_ACK_REQ frame; an ACK ERROR carries the §13.7 REASON in
  /// its DETAIL. Null = never confirmed, or no port. A failure raises no
  /// TROUBLE: the rollout reports it on its own screen.
  Future<SafrAckPayload?> sendOtaControl(
    SafrOtaControlArgs args, {
    Duration ackTimeout = _retryBackoff,
    int attempts = _retryMax,
  }) async {
    final tx = await _sendTrackedTx(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(
          cmd: SafrCommand.otaControl, args: args.build()),
      dstMac: safrBroadcastMacBytes,
      description: 'envio do firmware aos dispositivos',
      notifyOnFail: false,
      backoff: ackTimeout,
      maxAttempts: attempts,
    );
    return tx.ack;
  }

  // ── Downlink supervision (§9.3) ────────────────────────────────

  Future<void> _sendLinkCheck() async {
    final ok = await _sendTracked(
      msgType: SafrMsgType.command,
      payload: SafrCommandPayload.build(cmd: SafrCommand.linkCheck),
      dstMac: safrBroadcastMacBytes,
      description: 'verificação de enlace',
      notifyOnFail: false, // edge-triggered trouble below, not one per miss
    );
    if (!ok && !_linkCheckFailing && _connected) {
      _linkCheckFailing = true;
      await _insertSyntheticEvent(
        severity: 1,
        kind: 'link_check_failed',
        description: 'Enlace de descida sem confirmação (LINK_CHECK) — §9.3',
      );
    } else if (ok && _linkCheckFailing) {
      _linkCheckFailing = false;
      await _insertSyntheticEvent(
        severity: 0,
        kind: 'link_check_restored',
        description: 'Enlace de descida restabelecido',
      );
    }
  }

  // ── Journal backfill (§7.8/§7.9) ───────────────────────────────

  /// Asks the root for every journaled event the central hasn't seen.
  /// EVENT_LOG_REQ carries no F_ACK_REQ — the EVENT_LOG_DATA stream is the
  /// confirmation; ingest routes each entry to [handleJournalData].
  Future<void> requestJournalBackfill() async {
    final db = _ref.read(appDatabaseProvider);
    _jrnHighWater = int.tryParse(await db.getMeta(_jrnSeqMetaKey) ?? '') ?? 0;
    _journalDraining = true;
    await _sendJournalReq(_jrnHighWater);
  }

  Future<void> _sendJournalReq(int since) async {
    final frame = _encoder.encode(
      msgType: SafrMsgType.eventLogReq,
      payload: SafrEventLogReqPayload.build(sinceJrnSeq: since),
    );
    await _write(frame);
  }

  /// Called by ingest for every EVENT_LOG_DATA. Tracks the JRN_SEQ
  /// high-water mark and paginates until the root reports EMPTY.
  void handleJournalData(SafrEventLogDataPayload log) {
    final db = _ref.read(appDatabaseProvider);

    if (log.isEmpty) {
      // Root's top is lower than ours ⇒ its journal was reset (spec §8):
      // adopt the lower mark so the next backfill starts from there.
      if (log.jrnSeq < _jrnHighWater) {
        _jrnHighWater = log.jrnSeq;
        db.setMeta(_jrnSeqMetaKey, '$_jrnHighWater');
      }
      _journalDraining = false;
      return;
    }

    if (log.jrnSeq > _jrnHighWater) {
      _jrnHighWater = log.jrnSeq;
      db.setMeta(_jrnSeqMetaKey, '$_jrnHighWater');
    }
    if (log.isLast && _journalDraining) {
      // Batch done, maybe more remain — ask again; the EMPTY reply ends it.
      _sendJournalReq(_jrnHighWater);
    }
  }

  // ── Tracked send with fast retries (§9.1) ──────────────────────

  Future<bool> _sendTracked({
    required SafrMsgType msgType,
    required Uint8List payload,
    required Uint8List dstMac,
    required String description,
    String? targetMac,
    bool notifyOnFail = true,
  }) async {
    final ack = await _sendTrackedAck(
      msgType: msgType,
      payload: payload,
      dstMac: dstMac,
      description: description,
      targetMac: targetMac,
      notifyOnFail: notifyOnFail,
    );
    return ack != null && ack.status == SafrAckStatus.ok;
  }

  /// Like [_sendTracked] but hands back the ACK itself (status + v3.2
  /// DETAIL), or null when the root never confirmed. [encoder] overrides the
  /// installation encoder for the setup channel.
  Future<SafrAckPayload?> _sendTrackedAck({
    required SafrMsgType msgType,
    required Uint8List payload,
    required Uint8List dstMac,
    required String description,
    String? targetMac,
    bool notifyOnFail = true,
    SafrEncoder? encoder,
  }) async {
    final tx = await _sendTrackedTx(
      msgType: msgType,
      payload: payload,
      dstMac: dstMac,
      description: description,
      targetMac: targetMac,
      notifyOnFail: notifyOnFail,
      encoder: encoder,
    );
    return tx.ack;
  }

  /// The one tracked send (§9.1): [maxAttempts] transmissions [backoff]
  /// apart under one MSG_ID, each with a fresh MSG_CTR.
  Future<SafrTxResult> _sendTrackedTx({
    required SafrMsgType msgType,
    required Uint8List payload,
    required Uint8List dstMac,
    required String description,
    String? targetMac,
    bool notifyOnFail = true,
    SafrEncoder? encoder,
    Uint8List? raw,
    Duration backoff = _retryBackoff,
    int maxAttempts = _retryMax,
    int? msgId,
  }) async {
    final enc = encoder ?? _encoder;
    final frame = enc.encode(
      msgType: msgType,
      payload: payload,
      dstMac: dstMac,
      ackRequired: true,
      msgId: msgId,
    );
    final id = msgId ?? enc.lastMsgId;

    // An answer that comes now belongs to this transmission.
    _giveUp(id, notify: false);
    final pending = _PendingTx(
      msgType: msgType,
      payload: payload,
      dstMac: dstMac,
      description: description,
      targetMac: targetMac,
      notifyOnFail: notifyOnFail,
      encoder: enc,
      raw: raw,
      backoff: backoff,
      maxAttempts: maxAttempts,
    );
    _pending[id] = pending;
    _scheduleRetry(id);
    final now = DateTime.now();
    _awaitingUnit.removeWhere((_, a) => a.until.isBefore(now));
    if (msgType == SafrMsgType.command && targetMac != null) {
      _awaitingUnit[id] = _awaitingFor(targetMac, now);
    }

    final sent = await _write(frame, raw);
    _emitTick(targetMac);
    if (!sent) {
      _giveUp(id, notify: false);
      return (ack: null, msgId: id);
    }
    return (ack: await pending.completer.future, msgId: id);
  }

  void _scheduleRetry(int msgId) {
    final pending = _pending[msgId];
    if (pending == null) return;
    pending.retryTimer = Timer(pending.backoff, () async {
      final p = _pending[msgId];
      if (p == null || !identical(p, pending)) return;
      if (p.attempts >= p.maxAttempts) {
        // Nobody confirmed at all: say so. The board confirmed and a unit
        // did not: the command tracker shows "sem resposta" on that unit.
        _giveUp(msgId, notify: p.notifyOnFail && !p.completer.isCompleted);
        return;
      }
      p.attempts++;
      // A broadcast the board already took is retried only to the units
      // still missing, each addressed by its MAC (2026-10-28): a unit that
      // confirmed is not sent the command again, and the map shows the
      // retry going where it goes. Before the board's ACK, or for a unit's
      // own command, the frame is resent as it was.
      final awaiting = _awaitingUnit[msgId];
      final targets = awaiting != null &&
              awaiting.mac == safrBroadcastMac &&
              awaiting.boardAcked &&
              awaiting.expected.isNotEmpty
          ? awaiting.expected.toList()
          : <String?>[p.targetMac];
      for (final target in targets) {
        // Same MSG_ID (receiver dedupes), fresh MSG_CTR (nonce never reused).
        final frame = p.encoder.encode(
          msgType: p.msgType,
          payload: p.payload,
          dstMac: target == null || target == p.targetMac
              ? p.dstMac
              : safrMacToBytes(target),
          ackRequired: true,
          msgId: msgId,
        );
        await _write(frame, p.raw);
        _emitTick(target);
      }
      _scheduleRetry(msgId);
    });
  }

  void _giveUp(int msgId, {required bool notify}) {
    final pending = _pending.remove(msgId);
    if (pending == null) return;
    pending.retryTimer?.cancel();
    if (!pending.completer.isCompleted) pending.completer.complete(null);
    if (!notify) return;

    debugPrint('[SAFR] downlink $msgId (${pending.description}) sem ACK');
    _insertSyntheticEvent(
      severity: 1,
      kind: 'command_unconfirmed',
      description: pending.description,
      deviceMac: pending.targetMac,
    );
  }

  Future<void> _insertSyntheticEvent({
    required int severity,
    required String kind,
    required String description,
    String? deviceMac,
  }) async {
    final db = _ref.read(appDatabaseProvider);
    await db.into(db.deviceEvents).insert(DeviceEventsCompanion.insert(
          receivedAt: DateTime.now().toUtc(),
          deviceMac: deviceMac ?? safrCentralMac,
          msgType: 0, // synthetic
          severity: severity,
          detailJson: jsonEncode({
            'synthetic': true,
            'kind': kind,
            'description': description,
          }),
        ));
  }

  void _emitTick(String? targetMac) {
    if (targetMac == null) return;
    _ref.read(safrTrafficProvider).emit(SafrTrafficTick(
          mac: targetMac,
          direction: SafrTrafficDirection.downlink,
          severity: 0,
          msgType: SafrMsgType.command,
        ));
  }

  void dispose() {
    _disposed = true;
    _deliveries.close();
    _hourlySync?.cancel();
    _linkCheck?.cancel();
    for (final p in _pending.values) {
      p.retryTimer?.cancel();
      if (!p.completer.isCompleted) p.completer.complete(null);
    }
    _pending.clear();
  }
}

/// One tracked transmission: the ACK (null = never confirmed, or no port)
/// and the MSG_ID it went under.
typedef SafrTxResult = ({SafrAckPayload? ack, int msgId});

/// Outcome of a v3.2 lifecycle command (spec §7.5 DETAIL).
class LifecycleResult {
  const LifecycleResult(this.ok, this.detail)
      : words = null,
        _refused = false;

  /// On a user's phone: the central refused the change, in its own words.
  const LifecycleResult.refused(String this.words)
      : ok = false,
        detail = null,
        _refused = true;

  /// On a user's phone: no answer, and from whom.
  const LifecycleResult.silent(String this.words)
      : ok = false,
        detail = null,
        _refused = false;

  final bool ok;

  /// What a phone was told; null on the tablet.
  final String? words;
  final bool _refused;

  /// Nobody answered — as opposed to a refusal.
  bool get isSilent => !ok && detail == null && !_refused;

  /// Null = the root never ACKed (timeout).
  final SafrAckDetail? detail;

  String get message => ok
      ? 'Confirmado pela placa.'
      : detail == null
          ? 'A placa não confirmou. Verifique o cabo USB.'
          : detail == SafrAckDetail.none
              ? 'Recusado pela placa.'
              : 'Recusado: ${detail!.label}.';
}

/// A COMMAND's units whose own ACKs are awaited (see `_awaitingUnit`).
class _AwaitingUnit {
  _AwaitingUnit({
    required this.mac,
    required this.until,
    this.retryUntilUnit = false,
    Set<String>? expected,
    this.boardMac,
  }) : expected = expected ?? <String>{};
  final String mac;
  final DateTime until;

  /// Broadcast only: the board (layer 0), whose ACKs of the unit-addressed
  /// retries are not a unit's confirmation. Null when not known yet.
  final String? boardMac;

  /// The tablet keeps retransmitting after the board's ACK until the
  /// unit's (v3.6); false for a battery unit (its parent's mailbox).
  final bool retryUntilUnit;

  /// Broadcast only: the online powered units whose ACK has not come.
  final Set<String> expected;

  /// Broadcast only: the board's ACK (the first) has come.
  bool boardAcked = false;
}

class _PendingTx {
  _PendingTx({
    required this.msgType,
    required this.payload,
    required this.dstMac,
    required this.description,
    required this.encoder,
    required this.backoff,
    required this.maxAttempts,
    this.targetMac,
    this.notifyOnFail = true,
    this.raw,
  });

  final SafrMsgType msgType;
  final Uint8List payload;
  final Uint8List dstMac;
  final String description;
  final SafrEncoder encoder;
  final String? targetMac;
  final bool notifyOnFail;

  /// Bytes that follow the frame on the wire in every transmission (§13.3).
  final Uint8List? raw;
  final Duration backoff;
  final int maxAttempts;
  final completer = Completer<SafrAckPayload?>();
  Timer? retryTimer;
  int attempts = 1;
}

final safrDownlinkProvider = Provider<SafrDownlink>((ref) {
  final downlink = SafrDownlink(ref)..start();
  ref.onDispose(downlink.dispose);
  return downlink;
});
