import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
import 'package:sempreiot_central_app/features/central/application/credentials_admin_provider.dart';
import 'package:sempreiot_central_app/features/central/application/panel_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_downlink_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_ingest_provider.dart';
import 'package:sempreiot_central_app/features/central/application/sensor_limits_provider.dart';
import 'package:sempreiot_central_app/features/central/application/topology_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/limits/sensor_limits.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_encoder.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_frame.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';

import '../safr/safr_v316_heat_humidity_test.dart' show event, heartbeat;

/// Sensor limits on the tablet (protocol §15, v3.17): the board's
/// LIMIT_TABLE mirrored, CAPS and PENDING_LIMITS from DEVICE_TABLE format 3,
/// the four limit warnings set and cleared by the unit's own events, the
/// editor's rules, and a save's status — never a confirmation that did not
/// come back.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const board = '7C:4F:AD:AE:85:90';
  const unit = '5A:46:52:00:00:02';
  const other = '5A:46:52:00:00:03';

  const warm = SafrLimitValues(
      tempOn: true, tMinTenths: 180, tMaxTenths: 300, hMin: 20, hMax: 70);

  group('ingest', () {
    late AppDatabase db;
    late SafrIngestService ingest;
    late SafrEncoder boardEnc;
    late SafrEncoder unitEnc;
    final flags = <(String, bool)>[];

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      flags.clear();
      ingest = SafrIngestService(
        db: db,
        onPendingLimitsChanged: (mac, p) => flags.add((mac, p)),
      );
      boardEnc = SafrEncoder(srcMac: safrMacToBytes(board), bootCtr: 3);
      unitEnc = SafrEncoder(srcMac: safrMacToBytes(unit), bootCtr: 10);
    });
    tearDown(() => db.close());

    Future<void> feed(Uint8List f) => ingest.handleFrame(f, deviceId: 't');

    Uint8List limitPage(int page, int pages, int rev, List<SafrLimit> l,
            {int? total}) =>
        boardEnc.encode(
          msgType: SafrMsgType.limitTable,
          payload: SafrLimitTablePayload.build(
              page: page,
              pageCount: pages,
              total: total ?? l.length,
              rev: rev,
              limits: l),
        );

    Uint8List table(List<SafrDeviceTableEntry> entries, {bool caps = true}) =>
        boardEnc.encode(
          msgType: SafrMsgType.deviceTable,
          payload: SafrDeviceTablePayload.build(
            page: 1,
            pageCount: 1,
            total: entries.length,
            productFields: true,
            labelFields: true,
            capsFields: caps,
            entries: entries,
          ),
        );

    SafrDeviceTableEntry entry(String mac, {int flags = 1, int? caps}) =>
        SafrDeviceTableEntry(
          mac: mac,
          role: SafrNodeRole.node,
          state: SafrDeviceState.online,
          flags: flags,
          lastSeenAgeS: 1,
          name: 'Sala',
          productCode: 0x02FF,
          zoneId: 1,
          caps: caps,
        );

    test('LIMIT_TABLE pages replace the copy whole, with the REV', () async {
      await feed(limitPage(1, 2, 4, const [SafrLimit.zone(1, warm)], total: 2));
      // Not the last page yet: nothing changed.
      expect(await db.select(db.sensorLimits).get(), isEmpty);
      await feed(
          limitPage(2, 2, 4, const [SafrLimit.unit(unit, warm)], total: 2));
      var rows = await db.select(db.sensorLimits).get();
      expect({for (final r in rows) (r.scope, r.ref)}, {(1, '1'), (2, unit)});
      expect(rows.first.tMaxTenths, 300);
      expect(jsonDecode((await db.getMeta(limitTableMetaKey))!)['rev'], 4);

      // The board dropped the unit's entry: the copy follows exactly.
      await feed(limitPage(1, 1, 5, const [SafrLimit.zone(1, warm)]));
      rows = await db.select(db.sensorLimits).get();
      expect(rows.map((r) => r.ref), ['1']);
      expect(jsonDecode((await db.getMeta(limitTableMetaKey))!)['rev'], 5);

      // Empty table: one page of nothing.
      await feed(limitPage(1, 1, 6, const []));
      expect(await db.select(db.sensorLimits).get(), isEmpty);

      // The provider reads it as the board holds it.
      await feed(limitPage(1, 1, 7, const [SafrLimit.zone(1, warm)]));
      final c = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)]);
      addTearDown(c.dispose);
      final sub = c.listen(limitTableProvider, (_, __) {});
      addTearDown(sub.close);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final t = c.read(limitTableProvider);
      expect(t.rev, 7);
      expect(t.zones[1], warm);
      expect(t.effective(unit, 1), warm);
      expect(t.effective(unit, 2), isNull);
    });

    test('format 3: CAPS stored; PENDING_LIMITS changes reported in order',
        () async {
      await feed(table([entry(unit, caps: 6)]));
      var d = await db.select(db.meshDevices).getSingle();
      expect(d.caps, 6);
      expect(flags, isEmpty);

      await feed(table([entry(unit, flags: 0x21, caps: 6)]));
      await feed(table([entry(unit, flags: 0x21, caps: 6)])); // no change
      await feed(table([entry(unit, flags: 0x01, caps: 6)]));
      expect(flags, [(unit, true), (unit, false)]);

      // An older board answers format 2: the CAPS known stay.
      await feed(table([entry(unit)], caps: false));
      d = await db.select(db.meshDevices).getSingle();
      expect(d.caps, 6);
    });

    test('NAME_ANNOUNCE CAPS is the unit\'s own word', () async {
      await feed(unitEnc.encode(
        msgType: SafrMsgType.nameAnnounce,
        payload: SafrNameAnnouncePayload.build(
          name: 'Sala',
          zone: '',
          role: SafrNodeRole.node,
          productCode: 0x02FF,
          fwVersion: '0.9.0',
          caps: SafrCaps.temperature,
        ),
      ));
      expect((await db.select(db.meshDevices).getSingle()).caps, 2);
    });

    test(
        'warnings: set by the ALERT, cleared by the OK of the same code, '
        'never an alarm', () async {
      Future<void> ev(int type, int code, int seq,
              {int temp = 0x7FFF, int hum = 0xFF, bool retx = false}) =>
          feed(unitEnc.encode(
            msgType: SafrMsgType.event,
            payload: event(
                type: type, code: code, temp: temp, humidity: hum, devSeq: seq),
            ackRequired: true,
            retx: retx,
          ));
      await ev(0x02, 0x0F, 1, temp: 312);
      await ev(0x02, 0x11, 2, hum: 74);
      var d = await db.select(db.meshDevices).getSingle();
      expect(d.limitWarnings, safrLimitWarnTempHigh | safrLimitWarnHumHigh);
      expect(d.alarmLatched, 0);

      await ev(0x01, 0x0F, 3, temp: 290);
      d = await db.select(db.meshDevices).getSingle();
      expect(d.limitWarnings, safrLimitWarnHumHigh);
      // A late copy of the first ALERT brings nothing back.
      await ev(0x02, 0x0F, 1, temp: 312, retx: true);
      expect((await db.select(db.meshDevices).getSingle()).limitWarnings,
          safrLimitWarnHumHigh);

      final feedRows = await db.select(db.deviceEvents).get();
      expect(feedRows.map((e) => e.severity), [2, 2, 0]);
      final words = [
        for (final r in feedRows) panelEventOf(r, (_) => 'Sala')!.text,
      ];
      expect(words, [
        'Sala — temperatura alta — 31,2 °C',
        'Sala — umidade alta — 74 %',
        'Sala — temperatura normal de novo — 29,0 °C',
      ]);
    });

    test('a mains unit that restarted holds no warning any more', () async {
      await feed(unitEnc.encode(
          msgType: SafrMsgType.heartbeat, payload: heartbeat(24)));
      await feed(unitEnc.encode(
        msgType: SafrMsgType.event,
        payload: event(type: 0x02, code: 0x10, temp: 120, devSeq: 4),
        ackRequired: true,
      ));
      expect((await db.select(db.meshDevices).getSingle()).limitWarnings,
          safrLimitWarnTempLow);
      final reborn = SafrEncoder(srcMac: safrMacToBytes(unit), bootCtr: 11);
      await feed(reborn.encode(
          msgType: SafrMsgType.heartbeat, payload: heartbeat(24)));
      expect((await db.select(db.meshDevices).getSingle()).limitWarnings, 0);
    });
  });

  group('the attempts of a save', () {
    LimitUnitProgress at(int s,
            {bool battery = false,
            bool confirmed = false,
            bool resends = true}) =>
        limitUnitProgress(
            started: true,
            confirmed: confirmed,
            battery: battery,
            elapsedS: s,
            resends: resends);

    test('a mains unit: four attempts, 10 s each, then timed out', () {
      expect(
          limitUnitProgress(
                  started: false, confirmed: false, battery: false, elapsedS: 0)
              .state,
          LimitUnitSend.waiting);
      expect((at(0).state, at(0).attempt, at(0).secondsLeft),
          (LimitUnitSend.sent, 1, 10));
      expect((at(9).attempt, at(9).secondsLeft), (1, 1));
      expect((at(10).attempt, at(10).secondsLeft), (2, 10));
      expect((at(39).attempt, at(39).lastAttempt), (4, true));
      expect(at(40).state, LimitUnitSend.failed);
      expect(at(500, confirmed: true).state, LimitUnitSend.confirmed);
      expect([
        for (var s = 0; s <= 60; s++)
          if (limitAttemptDue(battery: false, elapsedS: s)) s
      ], [
        10,
        20,
        30
      ]);
    });

    test('a battery unit: three attempts, one per wake', () {
      expect(at(64, battery: true).attempt, 1);
      expect(at(65, battery: true).attempt, 2);
      expect(at(194, battery: true).state, LimitUnitSend.sent);
      expect(at(195, battery: true).state, LimitUnitSend.failed);
      expect([
        for (var s = 0; s <= 300; s++)
          if (limitAttemptDue(battery: true, elapsedS: s)) s
      ], [
        65,
        130
      ]);
    });

    test('a delete cannot be sent again: one attempt, the long wait', () {
      expect(at(89, resends: false).state, LimitUnitSend.sent);
      expect(at(89, resends: false).attempts, 1);
      expect(at(90, resends: false).state, LimitUnitSend.failed);
      expect(at(149, battery: true, resends: false).state, LimitUnitSend.sent);
      expect(
          at(150, battery: true, resends: false).state, LimitUnitSend.failed);
    });
  });

  group('editor rules (§15.2)', () {
    test('steps stay inside the range and the distance of each pair', () {
      var v = warm;
      expect(v.stepTempMax(1).tMaxTenths, 310);
      // Inside the pair's distance nothing else moves.
      expect(v.stepTempMin(1).tMaxTenths, v.tMaxTenths);
      expect(v.stepTempMax(-1).tMinTenths, v.tMinTenths);
      // A value that reaches the other pushes it, 2 °C apart.
      var p = v.stepTempMin(20);
      expect((p.tMinTenths, p.tMaxTenths),
          (v.tMinTenths + 200, v.tMinTenths + 220));
      p = v.stepTempMax(-20);
      expect((p.tMinTenths, p.tMaxTenths),
          (v.tMaxTenths - 220, v.tMaxTenths - 200));
      // Pushing stops where the range ends, never past it.
      p = v.stepTempMin(1000);
      expect((p.tMinTenths, p.tMaxTenths), (530, 550));
      expect(p.canRaiseTempMin, isFalse);
      p = v.stepTempMax(-1000);
      expect((p.tMinTenths, p.tMaxTenths), (-200, -180));
      expect(p.canLowerTempMax, isFalse);
      expect(p.copyWith(tempOn: true).isValid, isTrue);
      expect(v.stepTempMax(100).tMaxTenths, 550);
      expect(v.stepTempMin(-100).tMinTenths, -200);
      v = v.copyWith(humOn: true);
      var h = v.stepHumMin(100); // carries the maximum, 10 % apart
      expect((h.hMin, h.hMax), (85, 95));
      expect(h.canRaiseHumMin, isFalse);
      h = v.stepHumMax(-100); // carries the minimum
      expect((h.hMin, h.hMax), (5, 15));
      expect(h.canLowerHumMax, isFalse);
      expect(h.isValid, isTrue);
      // One tap past the wall: both move by one.
      expect(
          v.stepHumMin(v.hMax - safrLimitHumGap - v.hMin + 1).hMax, v.hMax + 1);
      expect(v.stepHumMax(100).hMax, 95);
      expect(v.stepHumMin(-100).hMin, 5);
      expect(v.canRaiseTempMax, isTrue);
      expect(v.stepTempMax(100).canRaiseTempMax, isFalse);
      // A stored switched-off pair out of range comes back inside on.
      const odd =
          SafrLimitValues(tMinTenths: 600, tMaxTenths: -300, hMin: 99, hMax: 1);
      final n = odd.normalised().copyWith(tempOn: true, humOn: true);
      expect(n.isValid, isTrue);
    });

    test('summary words', () {
      expect(limitSummary(null), 'sem limites, só incêndio');
      expect(limitSummary(warm), '18–30 °C');
      expect(limitSummary(warm.copyWith(humOn: true, tMinTenths: -15)),
          '-1,5–30 °C · 20–70 %');
    });
  });

  group('a save and what came back', () {
    late AppDatabase db;
    late ProviderContainer c;
    late _FakeDownlink link;
    final nodes = StateProvider<List<TopologyNode>>((_) => const []);

    TopologyNode node(String mac,
            {int flags = 0, int caps = 6, int zone = 1}) =>
        TopologyNode(
          mac: mac,
          role: SafrNodeRole.node,
          layer: 2,
          parentMac: board,
          rssi: -60,
          batteryPct: null,
          online: true,
          lastSeenAt: DateTime.now().toUtc(),
          alarmLatched: false,
          zoneId: zone,
          boardState: SafrDeviceState.online,
          boardFlags: flags,
          caps: caps,
        );

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        topologyProvider.overrideWith((ref) => ref.watch(nodes)),
        safrDownlinkProvider.overrideWith((ref) => link = _FakeDownlink(ref)),
      ]);
      c.read(nodes.notifier).state = [node(unit), node(other, caps: 1)];
      c.listen(limitStatusProvider(const LimitTarget.zone(1)), (_, __) {});
      c.listen(limitSaveProvider, (_, __) {});
      c.read(safrDownlinkProvider); // this test's fake
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 60));

    LimitSaveStatus status() =>
        c.read(limitStatusProvider(const LimitTarget.zone(1)))!;

    Future<void> boardHolds(List<SafrLimit> l, int rev) async {
      await db.replaceSensorLimits(
        rev,
        [
          for (final x in l)
            SensorLimitsCompanion.insert(
              scope: x.scope.wire,
              ref: x.zoneId != null ? '${x.zoneId}' : x.mac!,
              flags: x.values.flags,
              tMinTenths: x.values.tMinTenths,
              tMaxTenths: x.values.tMaxTenths,
              hMin: x.values.hMin,
              hMax: x.values.hMax,
            ),
        ],
        DateTime.now().toUtc(),
      );
      await settle();
    }

    test('sending → Central → units → done, each from what came back',
        () async {
      final sent = c
          .read(limitSaveProvider.notifier)
          .save(const LimitTarget.zone(1), warm, EditorRole.admin);
      await settle();
      expect(status().phase, LimitSavePhase.sending);
      expect(status().text(), 'Enviando à Central…');
      final r = await sent;
      expect(r.ok, isTrue);
      expect(link.sent.single, const SafrLimit.zone(1, warm));
      // ACKed, no table yet: still sending.
      expect(status().phase, LimitSavePhase.sending);

      // A table that does not hold it (an older value) is not a confirmation.
      await boardHolds([SafrLimit.zone(1, warm.copyWith(tMaxTenths: 320))], 3);
      expect(status().phase, LimitSavePhase.sending);

      await boardHolds(const [SafrLimit.zone(1, warm)], 4);
      // Only the unit with a sensor is reached; its flag not seen yet.
      expect(status().phase, LimitSavePhase.units);
      expect(status().unitsTotal, 1);
      expect(status().unitsDone, 0);
      expect(status().text(),
          'Confirmado pela Central · enviando aos detectores (0 de 1)');

      // A clear never preceded by a set says nothing.
      c.read(limitSaveProvider.notifier).pendingLimitsChanged(unit, false);
      expect(status().unitsDone, 0);

      // The board sets the flag, then the unit ACKs and it clears.
      c.read(limitSaveProvider.notifier).pendingLimitsChanged(unit, true);
      c.read(nodes.notifier).state = [
        node(unit, flags: 0x21),
        node(other, caps: 1)
      ];
      await settle();
      expect(status().phase, LimitSavePhase.units);
      c.read(limitSaveProvider.notifier).pendingLimitsChanged(unit, false);
      c.read(nodes.notifier).state = [
        node(unit, flags: 0x01),
        node(other, caps: 1)
      ];
      await settle();
      expect(status().phase, LimitSavePhase.done);
      expect(status().text(),
          startsWith('Confirmado pela Central e pelo detector'));
    });

    test('refused and unanswered say so', () async {
      link.answer = const LifecycleResult(false, SafrAckDetail.badArgs);
      await c
          .read(limitSaveProvider.notifier)
          .save(const LimitTarget.zone(1), warm, EditorRole.master);
      await settle();
      expect(status().phase, LimitSavePhase.refused);
      expect(status().text(), contains('recusou'));
      link.answer = const LifecycleResult(false, null);
      await c
          .read(limitSaveProvider.notifier)
          .save(const LimitTarget.zone(1), warm, EditorRole.master);
      await settle();
      expect(status().phase, LimitSavePhase.noAnswer);
    });

    test('with no save: the table and the flags alone', () async {
      expect(c.read(limitStatusProvider(const LimitTarget.zone(1))), isNull);
      await boardHolds(const [SafrLimit.zone(1, warm)], 1);
      expect(status().phase, LimitSavePhase.done);
      c.read(nodes.notifier).state = [
        node(unit, flags: 0x21),
        node(other, caps: 1)
      ];
      await settle();
      expect(status().phase, LimitSavePhase.units);
      expect(status().text(), contains('(0 de 1)'));
    });
  });
}

class _FakeDownlink extends SafrDownlink {
  _FakeDownlink(super.ref);

  final sent = <SafrLimit>[];
  LifecycleResult answer = const LifecycleResult(true, SafrAckDetail.none);

  @override
  Future<LifecycleResult> sendSetLimit(SafrLimit limit) async {
    sent.add(limit);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return answer;
  }

  @override
  Future<LifecycleResult> sendDelLimit({int? zoneId, String? mac}) async =>
      answer;

  @override
  Future<void> sendGetLimits({int page = 0}) async {}
}
