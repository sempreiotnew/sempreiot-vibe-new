import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/led/led_language.dart';
import '../domain/safr/safr_v2_frame.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'central_mirror_viewer.dart';
import 'safr_traffic_provider.dart';
import 'topology_provider.dart';

/// Every unit's LED, replayed on the tablet from what crosses the wire —
/// the same rules as the firmware (siot_ui_led.c, siot_netcore.c,
/// siot_coordinator.c, siot_leafcore.c):
///
///  * a node pulses blue when IT transmits: 100 ms for background frames
///    (folded), 500 ms for EVENT / ACK / COMMAND / TIME_SYNC; it does not
///    pulse when it relays someone else's frame;
///  * the board pulses for its own frames AND for every frame it relays,
///    up to the tablet or down into the mesh;
///  * a COMMAND of the tablet: the board pulses as it relays it down; the
///    unit's own ACK of it (siot_netcore.c ACKs every command, and the
///    board relays that ACK up — safr_downlink_provider `deliveries`) is a
///    message the unit transmits: blue 500 ms on the unit and on the board;
///  * cyan 500 ms when the tablet ACKs the unit's EVENT — or the
///    OTA_RESULT of its firmware update (protocol §13.4): the node lights
///    cyan for every ACK addressed to it (siot_netcore.c `on_ack`);
///  * a firmware update lights nothing of its own: OTA_STATUS is a
///    background frame and so is OTA_RESULT (blue 100 ms, folded):
///    `is_message` of siot_ui_led.c names neither;
///  * a leaf lights for the walk test — a button press, or the one it runs
///    by itself right after provisioning (spec §12.8): blue 100 ms
///    ("heard you"), blue 500 ms (the MANUAL_TEST left), cyan if the
///    central's ACK comes within 3 s. Its red blink (no ACK reached it) is
///    not shown: the tablet cannot know its ACK was lost on the way down;
///  * and (2026-11-25) for each wake's HEARTBEAT, as on a press: blue
///    500 ms (it left), cyan 500 ms (its parent answered and has a path to
///    the central — the parent's word, siot_leafcore.c `heartbeat_led`;
///    the tablet's own ACK of a heartbeat travels the map back to the unit
///    but its parent drops it, spec §12.5). A heartbeat
///    that reached the tablet went through a parent with a path, so both
///    are drawn from it. The red blink of a wake nobody answered, or whose
///    parent has no path, is not shown: that heartbeat never arrives. The
///    other frames of a wake (outbox events, the name) light nothing;
///  * IDENTIFY: blue blink 1 s for N s, no pulses meanwhile;
///  * base: node in alarm red blink (500 ms on / 500 ms off; red solid
///    until 2026-11-11), root (level 1) green flash, board magenta flash,
///    children and leaves off. "In alarm" is the DEVICE's state, not the
///    app's latch (the ALARME badge): red while its ALARM re-announces keep
///    arriving (every 60 s, siot_netcore.c), gone when a RESET clears the
///    latch or the re-announces stop. **A restart does not end it**
///    (protocol 3.14, 2026-11-23): the unit keeps its alarm across a
///    restart, comes back blinking red and re-announces as soon as it has
///    a path — so its HEARTBEAT after a boot changes nothing here (until
///    3.14 the alarm was RAM only and that heartbeat cleared the red; the
///    screen then went dark on a unit still blinking). A unit that lost
///    its power lost its alarm too: its re-announces stop, and so does
///    the red, one period later.
///    A unit whose sounder is ringing (protocol 3.21 §14.13, 2026-12-08)
///    blinks red FAST, 200 ms on / 200 ms off (`SIOT_LED_RED_SOUND_BLINK`),
///    and that wins over the alarm blink: the unit's own word, HEARTBEAT
///    OUT_STATE bits 4–6 ([TopologyNode.ringing]) — evacuate or alert,
///    never the test chirp, never a battery unit (it has no sounder).
///    The same "in alarm" ([inAlarm]) spreads the red rings from the unit
///    on the Rede map and on its Dispositivos card — a drawing of the
///    tablet, not a LED: a battery unit gets the rings too, though its
///    firmware lights no alarm LED yet.
///
/// What never crosses the wire is not shown here: survey, button hold,
/// setup, and the white "finding the network" of an offline unit (offline
/// keeps the app's red look). The one place that knows a unit is in setup
/// is the provisioning wizard, on its network: it draws the white blink and
/// the white breathe itself (`ledSetupLook`, `SetupDevicePreview`). Not shown
/// either: the magenta fade of 1 s every 15 s, "the sensor is measuring"
/// (firmware `SIOT_EVT_SENSOR_READING`, 2026-12-07) — the unit does it by
/// its own clock, network or not, and no frame says when. Pulses reach the screen after the frame's trip
/// through the mesh and the USB — same order and duration, a little late.
///
/// On a user's phone viewing a central (central mirror,
/// docs/cloud/central-mirror.md) this same engine runs on the ticks the
/// central publishes: same rules, same colours, later still by the trip
/// through the cloud. The IDENTIFY blink is mirrored too: it starts on the
/// UNIT's own ACK (device_command_provider `onConfirmed`; never on the
/// board's, which only says the board relayed it — a unit that just died
/// blinked on the screen alone, fixed 2026-10-15), which is not a tick, so
/// the tablet's engine announces it on [identifies] and the mirror carries
/// it to the phones — whether the command came from the tablet's menu or
/// from a phone. A phone that opens
/// a central mid-alarm shows the unit red from the latch, as the tablet
/// does after a restart.
class DeviceLedEngine extends ChangeNotifier {
  DeviceLedEngine({
    required Stream<SafrTrafficTick> traffic,
    required List<TopologyNode> Function() nodes,
    DateTime Function()? clock,
  })  : _nodes = nodes,
        _clock = clock ?? DateTime.now {
    _startedAt = _clock();
    _sub = traffic.listen(onTick);
  }

  /// When the engine started listening: an alarm latched before that had
  /// its ALARM frames go by unseen (app restart).
  late final DateTime _startedAt;

  final List<TopologyNode> Function() _nodes;
  final DateTime Function() _clock;
  late final StreamSubscription<SafrTrafficTick> _sub;

  final _leds = <String, LedTimeline>{};

  /// Leaf MAC → until when its walk test waits for the central's ACK.
  final _walkTestUntil = <String, DateTime>{};

  /// Node MAC → when its last ALARM frame (first or re-announce) arrived.
  final _alarmSeenAt = <String, DateTime>{};

  /// Nodes whose latch this engine has seen set: a later "not latched" is
  /// a confirmed RESET. Needed because the ALARM frame reaches the engine
  /// BEFORE the ingest writes the latch — "not latched yet" must not be
  /// read as "reset".
  final _latchSeen = <String>{};

  /// Redraws when an alarm times out (no re-announce): whoever listens
  /// (the LED dot, the red rings) stops then, not at the next frame of
  /// traffic.
  final _alarmExpiry = <String, Timer>{};

  LedTimeline _led(String mac) =>
      _leds.putIfAbsent(mac, () => LedTimeline(_clock()));

  /// `is_message` of siot_ui_led.c: EVENT, ACK, COMMAND, TIME_SYNC. Every
  /// other type — the firmware update's OTA_STATUS, OTA_RESULT, OTA_ROLLOUT
  /// and OTA_PUSH_RESULT too — is background traffic.
  static bool _isMessage(SafrMsgType? t) =>
      t == SafrMsgType.event ||
      t == SafrMsgType.ack ||
      t == SafrMsgType.command ||
      t == SafrMsgType.timeSync;

  /// One transmission → one pulse (siot_ui_led.c `on_tx`).
  void _tx(String mac, SafrMsgType? type, DateTime now) {
    if (_isMessage(type)) {
      _led(mac).pulse(LedColor.blue, ledMsgMs, now);
    } else {
      _led(mac).pulse(LedColor.blue, ledTickMs, now, fold: true);
    }
  }

  @visibleForTesting
  void onTick(SafrTrafficTick tick) {
    final now = _clock();
    final nodes = _nodes();
    TopologyNode? origin;
    String? boardMac;
    for (final n in nodes) {
      if (n.mac == tick.mac) origin = n;
      if (n.layer == 0) boardMac ??= n.mac;
    }
    final isLeaf = origin?.isLeaf ?? false;

    if (tick.direction == SafrTrafficDirection.uplink &&
        tick.msgType == SafrMsgType.event) {
      if (tick.severity == SafrEventType.alarm.severity) {
        _alarmSeenAt[tick.mac] = now;
        _alarmExpiry[tick.mac]?.cancel();
        _alarmExpiry[tick.mac] = Timer(
          const Duration(milliseconds: alarmRetxMs + alarmRetxGraceMs + 50),
          notifyListeners,
        );
      } else if (tick.eventCode == SafrEventCode.restore) {
        _alarmSeenAt.remove(tick.mac);
      }
    }

    if (tick.direction == SafrTrafficDirection.uplink) {
      if (isLeaf) {
        // §12.8: the walk test and each wake's heartbeat light a leaf.
        if (tick.msgType == SafrMsgType.event &&
            tick.eventCode == SafrEventCode.manualTest) {
          _led(tick.mac)
            ..pulse(LedColor.blue, ledTickMs, now)
            ..pulse(LedColor.blue, ledMsgMs, now);
          _walkTestUntil[tick.mac] =
              now.add(const Duration(milliseconds: leafWalkTestAckMs));
        } else if (tick.msgType == SafrMsgType.heartbeat) {
          // It left (blue) and its parent, which has a path — the frame is
          // here — answered (cyan).
          _led(tick.mac)
            ..pulse(LedColor.blue, ledMsgMs, now)
            ..pulse(LedColor.cyan, ledMsgMs, now);
        }
      } else {
        _tx(tick.mac, tick.msgType, now);
      }
      // The board relays every uplink frame to the tablet (its own ones
      // were already counted as the origin's).
      if (boardMac != null && boardMac != tick.mac) {
        _tx(boardMac, tick.msgType, now);
      }
    } else {
      // Tablet → mesh: the board relays it down.
      if (boardMac != null) _tx(boardMac, tick.msgType, now);
      if (tick.ack) {
        if (!isLeaf) {
          _led(tick.mac).pulse(LedColor.cyan, ledMsgMs, now);
        } else {
          final until = _walkTestUntil.remove(tick.mac);
          if (until != null && until.isAfter(now)) {
            _led(tick.mac).pulse(LedColor.cyan, ledMsgMs, now);
          }
        }
      }
    }
    notifyListeners();
  }

  final _identifies = StreamController<({String mac, int seconds})>.broadcast();

  /// Every IDENTIFY blink this engine started, for the central mirror.
  Stream<({String mac, int seconds})> get identifies => _identifies.stream;

  /// An IDENTIFY was confirmed by the unit itself: it is blinking now.
  void identify(String mac, int seconds) {
    _led(mac).identify(seconds, _clock());
    if (!_identifies.isClosed) _identifies.add((mac: mac, seconds: seconds));
    notifyListeners();
  }

  /// The device is in alarm right now, as far as the wire tells: an ALARM
  /// frame within one re-announce period, and the latch not yet cleared by
  /// a confirmed RESET.
  bool _inAlarm(TopologyNode node) {
    const windowMs = alarmRetxMs + alarmRetxGraceMs;
    final now = _clock();
    if (node.alarmLatched) {
      _latchSeen.add(node.mac);
    } else if (_latchSeen.remove(node.mac)) {
      _alarmSeenAt.remove(node.mac); // latch cleared = RESET confirmed
      return false;
    }
    final seen = _alarmSeenAt[node.mac];
    if (seen == null) {
      // Latched before this engine was listening: its next re-announce is
      // at most one period away, so assume the unit is still red till then.
      return node.alarmLatched &&
          now.difference(_startedAt).inMilliseconds <= windowMs;
    }
    if (now.difference(seen).inMilliseconds > windowMs) {
      _alarmSeenAt.remove(node.mac);
      return false;
    }
    return true;
  }

  /// [node] is in alarm right now and can be seen: what blinks its LED red
  /// and spreads the red rings from it. Never the board (it has no alarm
  /// of its own), never a unit without communication.
  bool inAlarm(TopologyNode node) =>
      node.layer != 0 && node.online && node.heard && _inAlarm(node);

  LedBase baseOf(TopologyNode node) {
    if (node.layer == 0) return LedBase.magentaFlash;
    if (node.isLeaf) return LedBase.off; // no alarm LED on a leaf yet
    // `pattern_for_state`: the sounder ringing wins over the alarm blink.
    // The unit's own word (HEARTBEAT OUT_STATE, sent at once when it
    // changes): never guessed from a rule or from a SOUND seen passing.
    if (node.ringing) return LedBase.redFastBlink;
    if (_inAlarm(node)) return LedBase.redBlink;
    return node.layer == 1 ? LedBase.greenFlash : LedBase.off;
  }

  /// What [node]'s LED shows right now; dark for an offline unit, and for
  /// one that is silent while it restarts into a new firmware (what its LED
  /// does then never crosses the wire).
  LedLook look(TopologyNode node) {
    if (!node.online || !node.heard) return LedLook.dark;
    return _led(node.mac).look(baseOf(node), _clock());
  }

  /// True when [node]'s LED changes over time right now, so the screen has
  /// to redraw every frame (a pulse queued, IDENTIFY, a slow flash, the
  /// alarm's red blink).
  bool animating(TopologyNode node) {
    if (!node.online || !node.heard) return false;
    final base = baseOf(node);
    if (base != LedBase.off) return true;
    return _leds[node.mac]?.busy(_clock()) ?? false;
  }

  @override
  void dispose() {
    for (final t in _alarmExpiry.values) {
      t.cancel();
    }
    _sub.cancel();
    _identifies.close();
    super.dispose();
  }
}

/// Started with the main screen in CENTRAL mode (not when the first device
/// circle is drawn), so no frame goes by unseen.
final deviceLedProvider = ChangeNotifierProvider<DeviceLedEngine>((ref) {
  // A new engine for each central a user opens: pulses and alarm memory of
  // one central never show on another.
  ref.watch(viewedCentralProvider);
  return DeviceLedEngine(
    traffic: ref.watch(safrTrafficProvider).stream,
    nodes: () => ref.read(topologyProvider),
  );
});
