import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
import 'package:sempreiot_central_app/features/central/application/safr_ingest_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_encoder.dart';
import 'package:sempreiot_central_app/features/central/application/central_mirror_codec.dart';
import 'package:sempreiot_central_app/features/central/application/device_led_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_traffic_provider.dart';
import 'package:sempreiot_central_app/features/central/application/topology_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/led/led_language.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_frame.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';

/// The on-screen LED must follow the firmware (siot_ui_led.c): same colours,
/// same durations, same queue.
void main() {
  const boardMac = 'BB:00:00:00:00:00';
  const rootMac = 'AA:00:00:00:00:01';
  const childMac = 'AA:00:00:00:00:02';
  const leafMac = 'CC:00:00:00:00:03';

  late DateTime now;
  late List<TopologyNode> nodes;
  late DeviceLedEngine engine;
  late StreamController<SafrTrafficTick> traffic;

  TopologyNode node(String mac, SafrNodeRole role, int layer,
          {bool online = true,
          bool alarm = false,
          bool heard = true,
          bool updating = false}) =>
      TopologyNode(
        mac: mac,
        role: role,
        layer: layer,
        parentMac: null,
        rssi: -60,
        batteryPct: null,
        online: online,
        lastSeenAt: DateTime.now().toUtc(),
        alarmLatched: alarm,
        heard: heard,
        updating: updating,
      );

  TopologyNode find(String mac) => nodes.firstWhere((n) => n.mac == mac);
  LedColor? at(String mac, int ms) {
    now = DateTime(2026, 1, 1).add(Duration(milliseconds: ms));
    return engine.look(find(mac)).color;
  }

  void tickAt(int ms, SafrTrafficTick t) {
    now = DateTime(2026, 1, 1).add(Duration(milliseconds: ms));
    engine.onTick(t);
  }

  SafrTrafficTick up(String mac, SafrMsgType type,
          {SafrEventCode? code, bool reading = false}) =>
      SafrTrafficTick(
        mac: mac,
        direction: SafrTrafficDirection.uplink,
        severity: 0,
        msgType: type,
        eventCode: code,
        reading: reading,
      );

  SafrTrafficTick ackDown(String mac) => SafrTrafficTick(
        mac: mac,
        direction: SafrTrafficDirection.downlink,
        severity: 0,
        ack: true,
        msgType: SafrMsgType.ack,
      );

  setUp(() {
    now = DateTime(2026, 1, 1);
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(rootMac, SafrNodeRole.root, 1),
      node(childMac, SafrNodeRole.node, 2),
      node(leafMac, SafrNodeRole.leaf, 3),
    ];
    traffic = StreamController<SafrTrafficTick>.broadcast();
    engine = DeviceLedEngine(
      traffic: traffic.stream,
      nodes: () => nodes,
      clock: () => now,
    );
  });

  tearDown(() {
    engine.dispose();
    traffic.close();
  });

  group('measurement sent: magenta fade 1 s', () {
    double duty(String mac, int ms) {
      now = DateTime(2026, 1, 1).add(Duration(milliseconds: ms));
      return engine.look(find(mac)).intensity;
    }

    test('a HEARTBEAT with a reading: blue tick, then the fade', () {
      tickAt(0, up(childMac, SafrMsgType.heartbeat, reading: true));
      expect(at(childMac, 50), LedColor.blue);
      // 100 ms tick, then 1000 ms of magenta: up to full at the middle.
      expect(at(childMac, 110), LedColor.magenta);
      expect(duty(childMac, 110), closeTo(0.1, 1e-9));
      expect(duty(childMac, 100 + 475), 1.0);
      expect(duty(childMac, 100 + 525), 1.0);
      expect(duty(childMac, 100 + 975), closeTo(0.1, 1e-9));
      expect(at(childMac, 100 + 975), LedColor.magenta);
      expect(at(childMac, 1150), isNull);
    });

    test('no reading in the HEARTBEAT: the tick alone', () {
      tickAt(0, up(childMac, SafrMsgType.heartbeat));
      expect(at(childMac, 50), LedColor.blue);
      expect(at(childMac, 150), isNull);
      expect(at(childMac, 600), isNull);
    });

    test('the board relaying it shows its tick only', () {
      tickAt(0, up(childMac, SafrMsgType.heartbeat, reading: true));
      expect(at(boardMac, 50), LedColor.blue);
      expect(at(boardMac, 600), isNull);
    });

    test('a battery unit does not fade: blue, cyan, dark', () {
      tickAt(0, up(leafMac, SafrMsgType.heartbeat, reading: true));
      expect(at(leafMac, 250), LedColor.blue);
      expect(at(leafMac, 750), LedColor.cyan);
      expect(at(leafMac, 1100), isNull);
    });

    test('the phones get it: the mirror carries "has a measurement"', () {
      final t0 = DateTime(2026, 1, 1);
      final sent = encodeMirrorFrames(seq: 1, t0: t0, ticks: [
        (offsetMs: 0, tick: up(childMac, SafrMsgType.heartbeat, reading: true)),
        (offsetMs: 5, tick: up(rootMac, SafrMsgType.heartbeat)),
      ]);
      final ticks = decodeMirrorFrames(sent)!.ticks;
      expect(ticks[0].tick.reading, isTrue);
      expect(ticks[1].tick.reading, isFalse);
      // A tick without a measurement is the nine elements it always was.
      expect(((jsonDecode(sent) as Map)['ticks'] as List)[1], hasLength(9));
    });

    test('an EVENT never fades, whatever it carries', () {
      tickAt(0, up(childMac, SafrMsgType.event, reading: true));
      expect(at(childMac, 250), LedColor.blue);
      expect(at(childMac, 600), isNull);
    });
  });

  test('a HEARTBEAT is a 100 ms blue tick on the unit and on the board', () {
    tickAt(0, up(childMac, SafrMsgType.heartbeat));
    expect(at(childMac, 50), LedColor.blue);
    expect(at(childMac, 150), isNull);
    expect(at(boardMac, 50), LedColor.blue);
    expect(at(boardMac, 150), isNull);
  });

  test('ticks fold: two heartbeats inside 100 ms light one pulse', () {
    tickAt(0, up(childMac, SafrMsgType.heartbeat));
    tickAt(40, up(childMac, SafrMsgType.heartbeat));
    expect(at(childMac, 90), LedColor.blue);
    expect(at(childMac, 110), isNull);
  });

  test('an EVENT is blue 500 ms, then the tablet ACK queues cyan 500 ms', () {
    tickAt(0, up(childMac, SafrMsgType.event));
    tickAt(20, ackDown(childMac));
    expect(at(childMac, 400), LedColor.blue);
    expect(at(childMac, 700), LedColor.cyan);
    expect(at(childMac, 1100), isNull);
  });

  test(
      'a COMMAND: the board relays it down (blue 500 ms on the board), the '
      'unit\'s own ACK of it is blue 500 ms on the unit and the board', () {
    // safr_downlink_provider: one downlink tick per transmission …
    tickAt(
        0,
        const SafrTrafficTick(
          mac: childMac,
          direction: SafrTrafficDirection.downlink,
          severity: 0,
          msgType: SafrMsgType.command,
        ));
    expect(at(boardMac, 300), LedColor.blue);
    expect(at(childMac, 300), isNull, reason: 'receiving lights nothing');
    // … and the unit's ACK (siot_netcore.c "ACK every time" → on_tx: ACK is
    // a message, 500 ms), relayed up by the board.
    tickAt(
        1000,
        const SafrTrafficTick(
          mac: childMac,
          direction: SafrTrafficDirection.uplink,
          severity: 0,
          ack: true,
          msgType: SafrMsgType.ack,
        ));
    expect(at(childMac, 1400), LedColor.blue);
    expect(at(childMac, 1600), isNull);
    expect(at(boardMac, 1400), LedColor.blue);
  });

  test('a leaf stays dark for the other frames of a wake', () {
    tickAt(0, up(leafMac, SafrMsgType.nameAnnounce));
    tickAt(10, up(leafMac, SafrMsgType.event, code: SafrEventCode.smokeAlarm));
    expect(at(leafMac, 50), isNull);
    expect(at(leafMac, 300), isNull);
  });

  // 2026-11-25: a wake shows what a press shows (siot_leafcore.c
  // `heartbeat_led`).
  test('leaf heartbeat: blue 500 (it left), cyan 500 (the parent answered)',
      () {
    tickAt(0, up(leafMac, SafrMsgType.heartbeat));
    expect(at(leafMac, 50), LedColor.blue);
    expect(at(leafMac, 450), LedColor.blue);
    expect(at(leafMac, 550), LedColor.cyan);
    expect(at(leafMac, 950), LedColor.cyan);
    expect(at(leafMac, 1100), isNull);
  });

  test('leaf walk test: blue 100, blue 500, cyan when the ACK is in time', () {
    tickAt(0, up(leafMac, SafrMsgType.event, code: SafrEventCode.manualTest));
    tickAt(50, ackDown(leafMac));
    expect(at(leafMac, 50), LedColor.blue); // "heard you"
    expect(at(leafMac, 300), LedColor.blue); // the MANUAL_TEST left
    expect(at(leafMac, 800), LedColor.cyan); // central confirmed
    expect(at(leafMac, 1200), isNull);
  });

  test('leaf walk test: no cyan when the ACK is later than 3 s', () {
    tickAt(0, up(leafMac, SafrMsgType.event, code: SafrEventCode.manualTest));
    tickAt(3100, ackDown(leafMac));
    expect(at(leafMac, 3200), isNull);
  });

  test('IDENTIFY blinks blue 1 s and keeps traffic pulses out', () {
    now = DateTime(2026, 1, 1);
    engine.identify(childMac, 3);
    tickAt(100, up(childMac, SafrMsgType.heartbeat));
    expect(at(childMac, 200), LedColor.blue);
    expect(at(childMac, 700), isNull); // off half
    expect(at(childMac, 1200), LedColor.blue);
    expect(at(childMac, 3100), isNull); // done, no queued tick
  });

  test('root: 250 ms green flash every 5 s, 4.5 s after a pulse ends', () {
    expect(at(rootMac, 100), LedColor.green);
    expect(at(rootMac, 400), isNull);
    expect(at(rootMac, 5100), LedColor.green);
    tickAt(6000, up(rootMac, SafrMsgType.event));
    expect(at(rootMac, 6400), LedColor.blue); // the role colour is off
    expect(at(rootMac, 10400), isNull);
    expect(at(rootMac, 11050), LedColor.green); // 6500 + 4500
  });

  test('board: magenta slow flash; child node: dark', () {
    expect(at(boardMac, 100), LedColor.magenta);
    expect(at(childMac, 100), isNull);
  });

  SafrTrafficTick alarmUp(String mac) => SafrTrafficTick(
        mac: mac,
        direction: SafrTrafficDirection.uplink,
        severity: 3,
        msgType: SafrMsgType.event,
        eventCode: SafrEventCode.smokeAlarm,
      );

  test('in alarm the red BLINKS 500 ms on / 500 ms off, never solid', () {
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true),
    ];
    tickAt(0, alarmUp(childMac));
    expect(at(childMac, 400), LedColor.blue); // the ALARM leaving
    // transient_done: the base resumes in its dark half.
    expect(at(childMac, 600), isNull);
    expect(at(childMac, 999), isNull);
    expect(at(childMac, 1000), LedColor.red);
    expect(at(childMac, 1499), LedColor.red);
    expect(at(childMac, 1500), isNull);
    expect(at(childMac, 2000), LedColor.red);
    expect(engine.animating(find(childMac)), isTrue); // redrawn every frame
  });

  test('red follows the device: on while its ALARM re-announces arrive', () {
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true),
    ];
    tickAt(0, alarmUp(childMac));
    expect(at(childMac, 1000), LedColor.red); // after the blue 500 ms
    tickAt(60000, alarmUp(childMac)); // re-announce (ALARM_RETX_MS)
    expect(at(childMac, 120000), LedColor.red);
  });

  test('device normalised (re-announces stopped): LED off, latch/badge kept',
      () {
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true),
    ];
    tickAt(0, alarmUp(childMac));
    expect(at(childMac, 69000), LedColor.red);
    expect(at(childMac, 71000), isNull);
    expect(find(childMac).alarmLatched, isTrue); // the ALARME label stays
  });

  test('Rearmar confirmed (latch cleared): LED off at once', () {
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true),
    ];
    tickAt(0, alarmUp(childMac));
    expect(at(childMac, 1000), LedColor.red);
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2),
    ];
    expect(at(childMac, 1100), isNull);
  });

  test('the ALARM frame arrives before the latch is written: still red', () {
    // The bug: the LED was redrawn between the frame and the DB write,
    // read "not latched" as "reset" and dropped the alarm for 60 s.
    tickAt(100000, alarmUp(childMac)); // not latched yet
    expect(at(childMac, 100010), LedColor.blue);
    expect(at(childMac, 101000),
        LedColor.red); // redraw in the gap: red, like the unit
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true),
    ];
    expect(at(childMac, 101100), LedColor.red); // latch written
  });

  test('latched before the app listened: red until one re-announce period', () {
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true),
    ];
    expect(at(childMac, 0), LedColor.red);
    expect(at(childMac, 69000), LedColor.red);
    expect(at(childMac, 71000), isNull); // no re-announce came: normalised
  });

  SafrTrafficTick heartbeat(String mac, int uptimeS) => SafrTrafficTick(
        mac: mac,
        direction: SafrTrafficDirection.uplink,
        severity: 0,
        msgType: SafrMsgType.heartbeat,
        uptimeS: uptimeS,
      );

  // Protocol 3.14 (2026-11-23): a unit keeps its alarm across a restart —
  // it comes back blinking red and re-announces as soon as it has a path.
  test('the unit restarts in alarm: its LED goes on blinking red', () {
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true),
    ];
    tickAt(0, alarmUp(childMac));
    tickAt(15000, heartbeat(childMac, 600));
    expect(at(childMac, 16000), LedColor.red);
    tickAt(20000, heartbeat(childMac, 3)); // booted at ~17 s, after the alarm
    expect(engine.inAlarm(find(childMac)), isTrue);
    expect(at(childMac, 21000), LedColor.red);
    expect(find(childMac).alarmLatched, isTrue);
    tickAt(25000, alarmUp(childMac)); // its re-announce, back on a path
    expect(at(childMac, 26000), LedColor.red);
    expect(at(childMac, 85000), LedColor.red); // a period from that one
  });

  test(
      'a unit that lost its power lost its alarm: the red stops with '
      'its re-announces', () {
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true),
    ];
    tickAt(0, alarmUp(childMac));
    tickAt(20000, heartbeat(childMac, 3));
    expect(at(childMac, 21000), LedColor.red);
    // No ALARM frame for a whole period (and its grace): not in alarm.
    expect(at(childMac, 71000), isNull);
    expect(engine.inAlarm(find(childMac)), isFalse);
  });

  test(
      'latched at app start, then the unit restarts: still red for a '
      'period', () {
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true),
    ];
    expect(at(childMac, 0), LedColor.red);
    tickAt(10000, heartbeat(childMac, 4));
    expect(at(childMac, 11000), LedColor.red);
  });

  test('a leaf never shows the alarm red (its firmware has none)', () {
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(leafMac, SafrNodeRole.leaf, 3, alarm: true),
    ];
    tickAt(0, alarmUp(leafMac));
    expect(at(leafMac, 1000), isNull);
    // The red rings are the tablet's drawing, not its LED: it gets them.
    expect(engine.inAlarm(find(leafMac)), isTrue);
  });

  test('the red rings follow the same alarm as the red blink', () {
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true),
    ];
    expect(engine.inAlarm(find(boardMac)), isFalse);
    tickAt(0, alarmUp(childMac));
    now = DateTime(2026, 1, 1, 0, 0, 1);
    expect(engine.inAlarm(find(childMac)), isTrue);
    now = DateTime(2026, 1, 1, 0, 1, 11); // 71 s: no re-announce came
    expect(engine.inAlarm(find(childMac)), isFalse);
    // Without communication: no rings, as no LED.
    tickAt(80000, alarmUp(childMac));
    nodes = [
      node(boardMac, SafrNodeRole.root, 0),
      node(childMac, SafrNodeRole.node, 2, alarm: true, online: false),
    ];
    expect(engine.inAlarm(find(childMac)), isFalse);
  });

  test('an offline unit shows no LED (the app keeps its red look)', () {
    nodes = [node(rootMac, SafrNodeRole.root, 1, online: false)];
    tickAt(0, up(rootMac, SafrMsgType.event));
    expect(at(rootMac, 100), isNull);
    expect(engine.animating(find(rootMac)), isFalse);
  });

  test('the queue holds 8 pulses behind the lit one, the rest are dropped', () {
    for (var i = 0; i < 12; i++) {
      tickAt(0, up(childMac, SafrMsgType.event));
    }
    expect(at(childMac, 9 * 500 - 10), LedColor.blue); // 1 lit + 8 queued
    expect(at(childMac, 9 * 500 + 10), isNull);
  });

  // ── Firmware push (protocol §13.3) ────────────────────────────────────────
  //
  // The board ACKs every chunk once it is written, and every frame the board
  // puts on a link is one pulse (siot_coordinator.c `tx_sink` →
  // SIOT_EVT_SAFR_TX → siot_ui_led.c `on_tx`): an ACK is a message, blue
  // 500 ms, behind whatever is lit, 8 in the queue. The chunks themselves
  // light nothing: the board relays none of them.

  group('firmware push', () {
    test('the board\'s ACK of a chunk: blue 500 ms on the board, once', () {
      tickAt(1000, up(boardMac, SafrMsgType.ack));
      expect(at(boardMac, 1050), LedColor.blue);
      expect(at(boardMac, 1450), LedColor.blue);
      expect(at(boardMac, 1550), isNull);
    });

    test('the board\'s ACK lights the board only', () {
      tickAt(1000, up(boardMac, SafrMsgType.ack));
      expect(at(rootMac, 1050), isNot(LedColor.blue));
      expect(at(childMac, 1050), isNull);
      expect(at(leafMac, 1050), isNull);
    });

    test('ten chunks a second: blue without a gap, 8 pulses in the queue', () {
      // 6 s of a push, one ACK every 100 ms, from t = 1 s: the magenta
      // flash of the board never gets a turn.
      for (var i = 0; i < 60; i++) {
        final ms = 1000 + i * 100;
        tickAt(ms, up(boardMac, SafrMsgType.ack));
        expect(at(boardMac, ms + 50), LedColor.blue, reason: 'at $ms ms');
      }
      // The queue was full (1 lit + 8 behind it) when the last ACK came:
      // blue for what it holds, then dark.
      expect(at(boardMac, 6900 + 3000), LedColor.blue);
      expect(at(boardMac, 6900 + 9 * 500 + 10), isNull);
    });

    test('after the last ACK the queue plays out: at most 9 pulses', () {
      // More ACKs at once than the queue holds.
      for (var i = 0; i < 20; i++) {
        tickAt(1000, up(boardMac, SafrMsgType.ack));
      }
      expect(at(boardMac, 1000 + 9 * 500 - 10), LedColor.blue);
      expect(at(boardMac, 1000 + 9 * 500 + 10), isNull);
    });

    test('OTA_PUSH_RESULT is background traffic: a 100 ms tick', () {
      tickAt(1000, up(boardMac, SafrMsgType.otaPushResult));
      expect(at(boardMac, 1050), LedColor.blue);
      expect(at(boardMac, 1150), isNull);
    });

    test('an ACK frame of the board, from the wire to its LED', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final ticks = <SafrTrafficTick>[];
      final ingest = SafrIngestService(
        db: db,
        onTraffic: (mac, severity, parentMac, msgType, eventCode, uptimeS,
            bootCtr, _, reading) {
          final tick = SafrTrafficTick(
            mac: mac,
            direction: SafrTrafficDirection.uplink,
            severity: severity,
            parentMac: parentMac,
            msgType: msgType,
            eventCode: eventCode,
            uptimeS: uptimeS,
            reading: reading,
          );
          ticks.add(tick);
          engine.onTick(tick);
        },
      );
      final board = SafrEncoder(srcMac: safrMacToBytes(boardMac), bootCtr: 3);

      now = DateTime(2026, 1, 1, 0, 0, 1);
      // The board's answer to OTA_PUSH_CHUNK under MSG_ID 41.
      await ingest.handleFrame(
        board.encode(
          msgType: SafrMsgType.ack,
          payload: SafrAckPayload.build(ackedMsgId: 41),
          dstMac: safrCentralMacBytes,
        ),
        deviceId: 't',
      );

      expect(ticks, hasLength(1));
      expect(ticks.single.mac, boardMac);
      expect(ticks.single.msgType, SafrMsgType.ack);
      expect(ticks.single.direction, SafrTrafficDirection.uplink);
      expect(at(boardMac, 1050), LedColor.blue);
      expect(at(boardMac, 1450), LedColor.blue);
      expect(at(boardMac, 1550), isNull);
    });
  });

  // ── Firmware rollout (protocol §13.4, §13.6) ──────────────────────────────
  //
  // A unit that is being updated lights nothing of its own. Its LED does
  // what it does for every frame it transmits (siot_netcore.c `tx_sink` →
  // SIOT_EVT_SAFR_TX → siot_ui_led.c `on_tx`): OTA_STATUS and OTA_RESULT are
  // not in `is_message`, so each is a blue 100 ms tick, folded; its ACK of
  // the board's OTA_OFFER is an ACK, blue 500 ms. The tablet's ACK of its
  // OTA_RESULT is addressed to it: cyan 500 ms (siot_netcore.c `on_ack` →
  // SIOT_EVT_ACK_RECEIVED). The ring and the caption on the map are not the
  // LED.

  group('firmware rollout', () {
    test(
        'OTA_STATUS is background traffic: a 100 ms tick on the unit and on '
        'the board that relays it', () {
      tickAt(1000, up(childMac, SafrMsgType.otaStatus));
      expect(at(childMac, 1050), LedColor.blue);
      expect(at(childMac, 1150), isNull);
      expect(at(boardMac, 1050), LedColor.blue);
      expect(at(boardMac, 1150), isNull);
    });

    test('the statuses of a download fold like every tick', () {
      tickAt(1000, up(childMac, SafrMsgType.otaStatus));
      tickAt(1040, up(childMac, SafrMsgType.otaStatus));
      expect(at(childMac, 1090), LedColor.blue);
      expect(at(childMac, 1110), isNull);
    });

    test('one status every 10 %: a tick each, dark in between', () {
      for (var i = 0; i <= 10; i++) {
        final ms = 1000 + i * 3000;
        tickAt(ms, up(childMac, SafrMsgType.otaStatus));
        expect(at(childMac, ms + 50), LedColor.blue, reason: '${i * 10} %');
        expect(at(childMac, ms + 150), isNull, reason: '${i * 10} %');
      }
    });

    test('OTA_RESULT is a 100 ms tick; the tablet\'s ACK of it is cyan 500 ms',
        () {
      tickAt(1000, up(childMac, SafrMsgType.otaResult));
      tickAt(1030, ackDown(childMac));
      expect(at(childMac, 1050), LedColor.blue);
      expect(at(childMac, 1150), LedColor.cyan);
      expect(at(childMac, 1550), LedColor.cyan);
      expect(at(childMac, 1650), isNull);
    });

    test('that ACK goes down through the board: blue 500 ms there', () {
      tickAt(1000, up(childMac, SafrMsgType.otaResult));
      tickAt(1030, ackDown(childMac));
      expect(at(boardMac, 1050), LedColor.blue); // the relay up, a tick
      expect(at(boardMac, 1150), LedColor.blue); // the ACK down, a message
      expect(at(boardMac, 1550), LedColor.blue);
      expect(at(boardMac, 1650), isNull);
    });

    test('an OTA_RESULT nobody acknowledged: no cyan', () {
      tickAt(1000, up(childMac, SafrMsgType.otaResult));
      expect(at(childMac, 1050), LedColor.blue);
      expect(at(childMac, 1150), isNull);
      expect(at(childMac, 1600), isNull);
    });

    test('the unit\'s ACK of the board\'s offer is a message: blue 500 ms', () {
      tickAt(1000, up(childMac, SafrMsgType.ack));
      expect(at(childMac, 1050), LedColor.blue);
      expect(at(childMac, 1450), LedColor.blue);
      expect(at(childMac, 1550), isNull);
    });

    test('OTA_ROLLOUT is the board\'s own frame: a tick on the board only', () {
      tickAt(1000, up(boardMac, SafrMsgType.otaRollout));
      expect(at(boardMac, 1050), LedColor.blue);
      expect(at(boardMac, 1150), isNull);
      expect(at(childMac, 1050), isNull);
      expect(at(rootMac, 1050), isNot(LedColor.blue));
    });

    test('the root keeps its green flash while it downloads', () {
      tickAt(6000, up(rootMac, SafrMsgType.otaStatus));
      expect(at(rootMac, 6050), LedColor.blue);
      expect(at(rootMac, 6150), isNull);
      // 4.5 s after the pulse ended, as after every pulse.
      expect(at(rootMac, 6100 + 4500 + 50), LedColor.green);
    });

    test(
        'a unit that restarts into its new firmware is silent: its LED is '
        'dark on screen, whatever it is supervised as', () {
      nodes = [
        node(boardMac, SafrNodeRole.root, 0),
        node(rootMac, SafrNodeRole.root, 1, heard: false, updating: true),
        node(childMac, SafrNodeRole.node, 2, heard: false, updating: true),
      ];
      // Online for the supervision, and no green flash, no pulse.
      expect(find(rootMac).online, isTrue);
      expect(at(rootMac, 100), isNull);
      expect(engine.animating(find(rootMac)), isFalse);
      expect(at(childMac, 100), isNull);
      // The board is not the one restarting.
      expect(at(boardMac, 100), LedColor.magenta);
    });

    test('it is back: the first frame it sends lights it again', () {
      nodes = [
        node(boardMac, SafrNodeRole.root, 0),
        node(childMac, SafrNodeRole.node, 2, heard: false, updating: true),
      ];
      expect(at(childMac, 100), isNull);
      nodes = [
        node(boardMac, SafrNodeRole.root, 0),
        node(childMac, SafrNodeRole.node, 2, updating: true),
      ];
      tickAt(1000, up(childMac, SafrMsgType.otaStatus)); // self-test
      expect(at(childMac, 1050), LedColor.blue);
      expect(at(childMac, 1150), isNull);
    });

    test('an OTA_RESULT of a unit, from the wire to its LED', () async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final ticks = <SafrTrafficTick>[];
      final toAck = <SafrWireFrame>[];
      final ingest = SafrIngestService(
        db: db,
        onAckRequired: (f) async => toAck.add(f),
        onTraffic: (mac, severity, parentMac, msgType, eventCode, uptimeS,
            bootCtr, _, reading) {
          final tick = SafrTrafficTick(
            mac: mac,
            direction: SafrTrafficDirection.uplink,
            severity: severity,
            parentMac: parentMac,
            msgType: msgType,
            eventCode: eventCode,
            uptimeS: uptimeS,
            reading: reading,
          );
          ticks.add(tick);
          engine.onTick(tick);
        },
      );
      final unit = SafrEncoder(srcMac: safrMacToBytes(childMac), bootCtr: 8);

      now = DateTime(2026, 1, 1, 0, 0, 1);
      await ingest.handleFrame(
        unit.encode(
          msgType: SafrMsgType.otaResult,
          payload:
              const SafrOtaResultPayload(ok: true, version: '0.2.0').build(),
          ackRequired: true,
        ),
        deviceId: 't',
      );

      expect(ticks.single.mac, childMac);
      expect(ticks.single.msgType, SafrMsgType.otaResult);
      expect(ticks.single.severity, 0);
      expect(toAck.single.srcMac, childMac, reason: 'the tablet ACKs it');
      expect(at(childMac, 1050), LedColor.blue);
      expect(at(childMac, 1150), isNull);
    });
  });
}
