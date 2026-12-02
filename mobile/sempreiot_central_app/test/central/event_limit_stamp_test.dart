import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
import 'package:sempreiot_central_app/features/central/application/panel_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_ingest_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/limits/sensor_limits.dart';
import 'package:sempreiot_central_app/features/central/domain/readings/temp_reading.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/cause_rules.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_encoder.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_frame.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';

import '../safr/safr_v316_heat_humidity_test.dart' show event;

/// The reading and the limit on the lines of Eventos (2026-12-03): a limit
/// event keeps the limit it was judged against — the unit's own or its
/// zone's — as it was, whatever the limits become later; a rule's line says
/// the reading and the limit of the unit's own event; and a line never
/// shows a limit the tablet cannot vouch for.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const board = '7C:4F:AD:AE:85:90';
  const unit = '5A:46:52:00:00:02';
  const siren = '5A:46:52:00:00:03';

  const zoneLimits = SafrLimitValues(
      tempOn: true,
      tMinTenths: 180,
      tMaxTenths: 300,
      humOn: true,
      hMin: 30,
      hMax: 70);
  const ownLimits = SafrLimitValues(
      tempOn: true, tMinTenths: 100, tMaxTenths: 350, hMin: 20, hMax: 80);

  group('which limit a line keeps', () {
    LimitStamp? stamp(
      SafrEventCode code, {
      bool cleared = false,
      int? temp,
      int? humidity,
      SafrLimitValues? own,
      SafrLimitValues? zone = zoneLimits,
      bool pending = false,
    }) =>
        limitStampOf(
          code: code,
          cleared: cleared,
          tempTenths: temp,
          humidityPct: humidity,
          own: own,
          zone: zone,
          zoneName: 'Câmara fria',
          pending: pending,
        );

    test('the zone\'s default, with the zone\'s name', () {
      expect(stamp(SafrEventCode.tempHigh, temp: 312),
          const LimitStamp(own: false, zoneName: 'Câmara fria', value: 300));
      expect(stamp(SafrEventCode.tempLow, temp: 171),
          const LimitStamp(own: false, zoneName: 'Câmara fria', value: 180));
      expect(stamp(SafrEventCode.humidityHigh, humidity: 74),
          const LimitStamp(own: false, zoneName: 'Câmara fria', value: 70));
      expect(stamp(SafrEventCode.humidityLow, humidity: 28),
          const LimitStamp(own: false, zoneName: 'Câmara fria', value: 30));
    });

    test('the unit\'s own entry wins over its zone\'s, whole', () {
      expect(stamp(SafrEventCode.tempHigh, temp: 361, own: ownLimits),
          const LimitStamp(own: true, value: 350));
      // Its own entry has the humidity switched off: the zone's humidity
      // limit is not the unit's.
      expect(stamp(SafrEventCode.humidityLow, humidity: 12, own: ownLimits),
          isNull);
    });

    test('the end of a warning: inside the limit by its margin', () {
      expect(stamp(SafrEventCode.tempHigh, cleared: true, temp: 289),
          const LimitStamp(own: false, zoneName: 'Câmara fria', value: 300));
      expect(
          stamp(SafrEventCode.tempHigh, cleared: true, temp: 290), isNotNull);
      expect(stamp(SafrEventCode.tempLow, cleared: true, temp: 190), isNotNull);
      expect(stamp(SafrEventCode.humidityHigh, cleared: true, humidity: 67),
          isNotNull);
      expect(stamp(SafrEventCode.humidityLow, cleared: true, humidity: 33),
          isNotNull);
    });

    test('a reading that rounds to the limit still agrees with it', () {
      // 30.04 °C is over 30.0 and travels as 30.0.
      expect(stamp(SafrEventCode.tempHigh, temp: 300), isNotNull);
      expect(stamp(SafrEventCode.humidityLow, humidity: 30), isNotNull);
    });

    test('no limit is kept when the tablet cannot vouch for it', () {
      // The unit has not confirmed the limits it was last sent.
      expect(stamp(SafrEventCode.tempHigh, temp: 312, pending: true), isNull);
      // The table changed on the way: "alta" under the limit it now holds.
      expect(stamp(SafrEventCode.tempHigh, temp: 312, own: ownLimits), isNull);
      // "Normal de novo" that is not inside the limit by its margin.
      expect(stamp(SafrEventCode.tempHigh, cleared: true, temp: 295), isNull);
      // No entry at all, no reading, a code that is not a limit.
      expect(stamp(SafrEventCode.tempHigh, temp: 312, zone: null), isNull);
      expect(stamp(SafrEventCode.tempHigh), isNull);
      expect(stamp(SafrEventCode.smokeAlarm, temp: 312), isNull);
      // The pair is switched off.
      expect(
          stamp(SafrEventCode.tempHigh,
              temp: 312,
              zone: const SafrLimitValues(
                  tMinTenths: 180, tMaxTenths: 300, hMin: 30, hMax: 70)),
          isNull);
    });

    test('kept as JSON and read back; an old row has none', () {
      const zone = LimitStamp(own: false, zoneName: 'Câmara fria', value: 300);
      const own = LimitStamp(own: true, value: -55);
      expect(LimitStamp.fromJson(jsonDecode(jsonEncode(zone.toJson()))), zone);
      expect(LimitStamp.fromJson(jsonDecode(jsonEncode(own.toJson()))), own);
      expect(LimitStamp.fromJson(null), isNull);
      expect(LimitStamp.fromJson(const {'value': 3}), isNull);
    });
  });

  group('the words', () {
    const zone = LimitStamp(own: false, zoneName: 'Câmara fria', value: 300);
    const own = LimitStamp(own: true, value: 300);

    test('a limit event: the reading, then whose limit and its value', () {
      expect(
          limitEventWords(SafrEventCode.tempHigh,
              cleared: false, tempTenths: 312, limit: own),
          'Temperatura alta — 31,2 °C (limite próprio: máx. 30,0 °C)');
      expect(
          limitEventWords(SafrEventCode.tempHigh,
              cleared: true, tempTenths: 289, limit: zone),
          'Temperatura normal de novo — 28,9 °C '
          '(limite da zona Câmara fria: máx. 30,0 °C)');
      expect(
          limitEventWords(SafrEventCode.tempLow,
              cleared: false,
              tempTenths: -61,
              limit: const LimitStamp(own: true, value: -50)),
          'Temperatura baixa — -6,1 °C (limite próprio: mín. -5,0 °C)');
      expect(
          limitEventWords(SafrEventCode.humidityLow,
              cleared: false,
              humidityPct: 28,
              limit: const LimitStamp(own: false, value: 30)),
          'Umidade baixa — 28 % (limite da zona: mín. 30 %)');
      // A line that kept no limit reads as before.
      expect(
          limitEventWords(SafrEventCode.humidityHigh,
              cleared: true, humidityPct: 64),
          'Umidade normal de novo — 64 %');
      expect(limitEventWords(SafrEventCode.tempHigh, cleared: false),
          'Temperatura alta');
    });

    test('a rule\'s line: the reading behind its cause', () {
      const fired = SafrRuleEventPayload(
        ruleId: 4,
        what: SafrRuleEventWhat.fired,
        causeMac: unit,
        eventCodeRaw: 0x12,
        actionId: 2,
        mode: 2,
        units: [siren, board],
      );
      String words(SafrRuleEventPayload p, String? reading) => ruleEventWords(
            event: p,
            ruleNumber: 2,
            causeUnit: 'Sensor',
            actionName: 'Alerta contínuo',
            causeReading: reading,
          );
      final low = ruleCauseReadingWords(SafrEventCode.humidityLow,
          ended: false,
          humidityPct: 28,
          limit:
              const LimitStamp(own: false, zoneName: 'Câmara fria', value: 30));
      expect(low, '28 %, limite da zona Câmara fria: mín. 30 %');
      expect(
          words(fired, low),
          'Regra 2 disparou: Umidade baixa em Sensor (28 %, limite da zona '
          'Câmara fria: mín. 30 %) → Alerta contínuo em 2 sirenes');
      // The reading alone, when its line kept no limit.
      expect(
          words(
              fired,
              ruleCauseReadingWords(SafrEventCode.humidityLow,
                  ended: false, humidityPct: 28)),
          'Regra 2 disparou: Umidade baixa em Sensor (28 %) → Alerta contínuo '
          'em 2 sirenes');
      // The end says the reading it ended at.
      expect(
          words(
              const SafrRuleEventPayload(
                ruleId: 4,
                what: SafrRuleEventWhat.ended,
                causeMac: unit,
                eventCodeRaw: 0x12,
                actionId: 2,
                units: [siren],
              ),
              ruleCauseReadingWords(SafrEventCode.humidityLow,
                  ended: true,
                  humidityPct: 34,
                  limit: const LimitStamp(own: true, value: 30))),
          'Regra 2 terminou: Umidade baixa em Sensor (agora 34 %, limite '
          'próprio: mín. 30 %) → 1 sirene liberada');
      // Nothing to say: as before.
      expect(words(fired, null),
          'Regra 2 disparou: Umidade baixa em Sensor → Alerta contínuo em 2 sirenes');
      expect(ruleCauseReadingWords(SafrEventCode.humidityLow, ended: false),
          isNull);
      expect(
          ruleCauseReadingWords(SafrEventCode.smokeAlarm,
              ended: false, tempTenths: 300),
          isNull);
    });
  });

  group('ingest', () {
    late AppDatabase db;
    late SafrIngestService ingest;
    late SafrEncoder boardEnc;
    late SafrEncoder unitEnc;
    var devSeq = 0;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      ingest = SafrIngestService(db: db);
      boardEnc = SafrEncoder(srcMac: safrMacToBytes(board), bootCtr: 3);
      unitEnc = SafrEncoder(srcMac: safrMacToBytes(unit), bootCtr: 10);
      devSeq = 0;
    });
    tearDown(() => db.close());

    Future<void> feed(Uint8List f) => ingest.handleFrame(f, deviceId: 't');

    Future<void> limits(int rev, List<SafrLimit> l) => feed(boardEnc.encode(
          msgType: SafrMsgType.limitTable,
          payload: SafrLimitTablePayload.build(
              page: 1, pageCount: 1, total: l.length, rev: rev, limits: l),
        ));

    /// The unit in the board's table: zone 1, [pending] = PENDING_LIMITS.
    Future<void> registry({bool pending = false, int zoneId = 1}) =>
        feed(boardEnc.encode(
          msgType: SafrMsgType.deviceTable,
          payload: SafrDeviceTablePayload.build(
            page: 1,
            pageCount: 1,
            total: 1,
            productFields: true,
            labelFields: true,
            capsFields: true,
            entries: [
              SafrDeviceTableEntry(
                mac: unit,
                role: SafrNodeRole.node,
                state: SafrDeviceState.online,
                flags: pending ? 0x21 : 0x01,
                lastSeenAgeS: 1,
                name: 'Sensor',
                productCode: 0x02FF,
                zoneId: zoneId,
                caps: SafrCaps.temperature | SafrCaps.humidity,
              ),
            ],
          ),
        ));

    Future<void> zoneNames(int rev, String name) => feed(boardEnc.encode(
          msgType: SafrMsgType.labelTable,
          payload: SafrLabelTablePayload.build(
            kind: SafrLabelKind.zone,
            page: 1,
            pageCount: 1,
            total: 1,
            rev: rev,
            labels: [SafrLabel(id: 1, name: name)],
          ),
        ));

    Future<void> unitEvent(int type, int code, {int? temp, int? humidity}) =>
        feed(unitEnc.encode(
          msgType: SafrMsgType.event,
          payload: event(
            type: type,
            code: code,
            temp: temp ?? 0x7FFF,
            humidity: humidity ?? 0xFF,
            devSeq: ++devSeq,
          ),
          ackRequired: true,
        ));

    Future<void> ruleEvent(SafrRuleEventPayload p) => feed(
        boardEnc.encode(msgType: SafrMsgType.ruleEvent, payload: p.build()));

    Future<List<MirrorLine>> lines() async {
      final rows = await (db.select(db.deviceEvents)
            ..where((t) => t.msgType
                .isIn([SafrMsgType.event.wire, SafrMsgType.ruleEvent.wire])))
          .get();
      return [
        for (final r in rows)
          if (panelEventOf(r, (mac) => 'Sensor') case final e?)
            (text: e.text, ruleId: e.ruleId),
      ];
    }

    Future<void> start() async {
      await zoneNames(1, 'Câmara fria');
      await registry();
      await limits(4, const [SafrLimit.zone(1, zoneLimits)]);
    }

    test(
        'a limit event keeps the zone\'s limit — and still says it after the '
        'limits, the zone\'s name and the unit\'s own entry change', () async {
      await start();
      await unitEvent(0x02, 0x0F, temp: 312);
      const high = 'Sensor — temperatura alta — 31,2 °C '
          '(limite da zona Câmara fria: máx. 30,0 °C)';
      expect((await lines()).single.text, high);

      // Everything changes right after: the zone is renamed, its limit is
      // raised and the unit gets limits of its own.
      await zoneNames(2, 'Depósito');
      await limits(5, const [
        SafrLimit.zone(
            1,
            SafrLimitValues(
                tempOn: true,
                tMinTenths: 180,
                tMaxTenths: 400,
                hMin: 30,
                hMax: 70)),
        SafrLimit.unit(unit, ownLimits),
      ]);
      // The unit took them (PENDING_LIMITS clear) and says it is normal.
      await registry();
      await unitEvent(0x01, 0x0F, temp: 289);
      expect((await lines()).map((l) => l.text), [
        high,
        'Sensor — temperatura normal de novo — 28,9 °C '
            '(limite próprio: máx. 35,0 °C)',
      ]);
    });

    test('a unit that has not confirmed its limits: the reading alone',
        () async {
      await start();
      await registry(pending: true);
      await unitEvent(0x02, 0x0F, temp: 312);
      expect(
          (await lines()).single.text, 'Sensor — temperatura alta — 31,2 °C');
    });

    test('the table changed while the event was on its way: no limit',
        () async {
      await start();
      // The unit judged 31.2 °C against 30; the tablet already holds 35.
      await limits(5, const [SafrLimit.unit(unit, ownLimits)]);
      await unitEvent(0x02, 0x0F, temp: 312);
      expect(
          (await lines()).single.text, 'Sensor — temperatura alta — 31,2 °C');
    });

    test('a unit with no zone and no entry of its own: the reading alone',
        () async {
      await start();
      await registry(zoneId: 0);
      await unitEvent(0x02, 0x12, humidity: 28);
      expect((await lines()).single.text, 'Sensor — umidade baixa — 28 %');
    });

    test(
        'a rule\'s line says the reading and the limit of the unit\'s own '
        'event, and leads to its rule', () async {
      await start();
      const fired = SafrRuleEventPayload(
        ruleId: 4,
        what: SafrRuleEventWhat.fired,
        causeMac: unit,
        eventCodeRaw: 0x12,
        actionId: safrActionAlertId,
        mode: 2,
        units: [siren, board],
      );
      const ended = SafrRuleEventPayload(
        ruleId: 4,
        what: SafrRuleEventWhat.ended,
        causeMac: unit,
        eventCodeRaw: 0x12,
        actionId: safrActionAlertId,
        units: [siren],
      );
      // The board hands the unit's EVENT over first, then judges the rules.
      await unitEvent(0x02, 0x12, humidity: 28);
      await ruleEvent(fired);
      await unitEvent(0x01, 0x12, humidity: 34);
      await ruleEvent(ended);
      final all = await lines();
      expect(all[1].ruleId, 4);
      expect(
          all[1].text,
          startsWith('Regra (id 4) disparou: Umidade baixa em '
              'Sensor (28 %, limite da zona Câmara fria: mín. 30 %) → '));
      expect(all[3].ruleId, 4);
      expect(
          all[3].text,
          startsWith('Regra (id 4) terminou: Umidade baixa em '
              'Sensor (agora 34 %, limite da zona Câmara fria: mín. 30 %) → '));
      // A unit's own line leads to no rule.
      expect(all[0].ruleId, isNull);
    });

    test('a rule whose cause\'s event the tablet did not get says no number',
        () async {
      await start();
      const fired = SafrRuleEventPayload(
        ruleId: 4,
        what: SafrRuleEventWhat.fired,
        causeMac: unit,
        eventCodeRaw: 0x12,
        actionId: safrActionAlertId,
        mode: 2,
        units: [siren],
      );
      // No EVENT at all (the board knew from the unit's OUT_STATE).
      await ruleEvent(fired);
      expect((await lines()).single.text,
          startsWith('Regra (id 4) disparou: Umidade baixa em Sensor → '));

      // The newest event of that code is its end: not this firing's reading.
      await unitEvent(0x02, 0x12, humidity: 28);
      await unitEvent(0x01, 0x12, humidity: 34);
      await ruleEvent(fired);
      expect((await lines()).last.text,
          startsWith('Regra (id 4) disparou: Umidade baixa em Sensor → '));

      // Another code's reading is not this cause's either.
      await unitEvent(0x02, 0x0F, temp: 312);
      await ruleEvent(fired);
      expect((await lines()).last.text,
          startsWith('Regra (id 4) disparou: Umidade baixa em Sensor → '));
    });

    test('an event too old to be the cause is not used', () async {
      await start();
      await unitEvent(0x02, 0x12, humidity: 28);
      final row = await db.select(db.deviceEvents).getSingle();
      await (db.update(db.deviceEvents)..where((t) => t.id.equals(row.id)))
          .write(DeviceEventsCompanion(
              receivedAt: Value(row.receivedAt
                  .subtract(SafrIngestService.ruleCauseWindow * 2))));
      await ruleEvent(const SafrRuleEventPayload(
        ruleId: 4,
        what: SafrRuleEventWhat.fired,
        causeMac: unit,
        eventCodeRaw: 0x12,
        actionId: safrActionAlertId,
        mode: 2,
        units: [siren],
      ));
      expect((await lines()).last.text,
          startsWith('Regra (id 4) disparou: Umidade baixa em Sensor → '));
    });
  });
}

typedef MirrorLine = ({String text, int? ruleId});
