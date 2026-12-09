import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
import 'package:sempreiot_central_app/features/central/application/cause_rules_provider.dart';
import 'package:sempreiot_central_app/features/central/application/credentials_admin_provider.dart';
import 'package:sempreiot_central_app/features/central/application/panel_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_downlink_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_ingest_provider.dart';
import 'package:sempreiot_central_app/features/central/application/topology_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/cause_rules.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_encoder.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_frame.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';

import '../safr/safr_v316_heat_humidity_test.dart' show event, heartbeat;

/// Rules, actions and the sounder on the tablet (protocol §14, §7.3, v3.18):
/// the Central's RULE_TABLE and ACTION_TABLE mirrored, a unit's OUT_STATE
/// as the truth for its warnings and its sounder, a RULE_EVENT as a line of
/// the event history, which units a rule reaches, and a save's status —
/// never a confirmation that did not come back.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const board = '7C:4F:AD:AE:85:90';
  const unit = '5A:46:52:00:00:02';
  const siren = '5A:46:52:00:00:03';

  const fire = SafrRule(
    id: 1,
    causeEvent: SafrRuleCause.fire,
    cause: SafrSelector.zone(1),
    actionId: safrActionEvacuateId,
    effects: [SafrSelector.zone(1)],
  );
  const limit = SafrRule(
    id: 4,
    causeEvent: SafrRuleCause.limit,
    causeMask: safrLimitWarnTempHigh,
    cause: SafrSelector.unit(unit),
    actionId: 16,
    duration: SafrRuleDuration.whileCause,
    effects: [SafrSelector.everywhere()],
    conditions: [SafrTimeCondition(fromMin: 1080, toMin: 480)],
  );
  const late = SafrRule(
    id: 9,
    causeEvent: SafrRuleCause.fire,
    cause: SafrSelector.everywhere(),
    actionId: safrActionAlertId,
    effects: [SafrSelector.unit(siren)],
  );
  const srv = SafrAction(
      id: 16, mode: 2, durationS: 120, name: 'Aviso sala de servidores');

  group('ingest', () {
    late AppDatabase db;
    late SafrIngestService ingest;
    late SafrEncoder boardEnc;
    late SafrEncoder unitEnc;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      ingest = SafrIngestService(db: db);
      boardEnc = SafrEncoder(srcMac: safrMacToBytes(board), bootCtr: 3);
      unitEnc = SafrEncoder(srcMac: safrMacToBytes(unit), bootCtr: 10);
    });
    tearDown(() => db.close());

    Future<void> feed(Uint8List f) => ingest.handleFrame(f, deviceId: 't');

    Uint8List rulePage(int page, int pages, int rev, List<SafrRule> rules,
            {int? total}) =>
        boardEnc.encode(
          msgType: SafrMsgType.ruleTable,
          payload: SafrRuleTablePayload.build(
              page: page,
              pageCount: pages,
              total: total ?? rules.length,
              rev: rev,
              rules: rules),
        );

    Uint8List actionPage(int rev, List<SafrAction> actions) => boardEnc.encode(
          msgType: SafrMsgType.actionTable,
          payload: SafrActionTablePayload.build(
              page: 1,
              pageCount: 1,
              total: actions.length,
              rev: rev,
              actions: actions),
        );

    Future<ProviderContainer> container() async {
      final c = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)]);
      addTearDown(c.dispose);
      addTearDown(c.listen(ruleTableProvider, (_, __) {}).close);
      addTearDown(c.listen(actionTableProvider, (_, __) {}).close);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return c;
    }

    test('before the Central answers, the tables are unknown — not empty',
        () async {
      final c = await container();
      expect(c.read(ruleTableProvider).known, isFalse);
      expect(c.read(actionTableProvider).known, isFalse);
    });

    test('RULE_TABLE pages replace the copy whole, with the REV', () async {
      await feed(rulePage(1, 2, 7, const [fire, limit], total: 3));
      // Not the last page yet: nothing changed.
      expect(await db.select(db.causeRules).get(), isEmpty);
      expect(await db.getMeta(ruleTableMetaKey), isNull);
      await feed(rulePage(2, 2, 7, const [late], total: 3));
      final rows = await db.select(db.causeRules).get();
      expect(rows.map((r) => r.ruleId), [1, 4, 9]);
      expect(rows[1].record, limit.build());
      expect(jsonDecode((await db.getMeta(ruleTableMetaKey))!)['rev'], 7);

      final c = await container();
      var t = c.read(ruleTableProvider);
      expect(t.rev, 7);
      expect(t.rules, const [fire, limit, late]);
      expect(t.hasEnabledFireRule, isTrue);
      expect(t.nextId(), 10);

      // The Central dropped two rules: the copy follows exactly.
      await feed(rulePage(1, 1, 8, const [limit]));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      t = c.read(ruleTableProvider);
      expect(t.rules, const [limit]);
      expect(t.hasEnabledFireRule, isFalse);

      // An empty table is one page of nothing — known, and empty.
      await feed(rulePage(1, 1, 9, const []));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      t = c.read(ruleTableProvider);
      expect(t.known, isTrue);
      expect(t.rules, isEmpty);
      expect(t.nextId(), 1);
    });

    test('ACTION_TABLE pages replace the copy whole, with the REV', () async {
      await feed(actionPage(2, const [srv]));
      final c = await container();
      var t = c.read(actionTableProvider);
      expect(t.rev, 2);
      expect(t.actions, const [srv]);
      expect(t.spec(16)!.name, 'Aviso sala de servidores');
      await feed(actionPage(3, const []));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      t = c.read(actionTableProvider);
      expect(t.known, isTrue);
      expect(t.actions, isEmpty);
      // The built-in actions are there whatever the table says.
      expect(t.all.map((a) => a.id), [1, 2]);
    });

    test(
        'OUT_STATE is the truth: a lost ALERT appears, a lost OK goes, the '
        'sounder is the unit\'s word', () async {
      Future<void> hb(int length, [int? out]) => feed(unitEnc.encode(
            msgType: SafrMsgType.heartbeat,
            payload: out == null
                ? heartbeat(length)
                : Uint8List.fromList([...heartbeat(24), out]),
          ));
      Future<MeshDevice> row() => db.select(db.meshDevices).getSingle();

      // The ALERT arrived; its OK was lost on the way.
      await feed(unitEnc.encode(
        msgType: SafrMsgType.event,
        payload: event(type: 0x02, code: 0x0F, temp: 312, devSeq: 1),
        ackRequired: true,
      ));
      expect((await row()).limitWarnings, safrLimitWarnTempHigh);
      expect((await row()).sounderMode, isNull);

      // A heartbeat without the byte says nothing about either half.
      await hb(24);
      expect((await row()).limitWarnings, safrLimitWarnTempHigh);
      expect((await row()).sounderMode, isNull);

      // With the byte, clear: the warning goes though no OK ever came.
      await hb(25, 0x00);
      expect((await row()).limitWarnings, 0);
      expect((await row()).sounderMode, 0);

      // A warning whose ALERT was lost appears; the sounder plays alert.
      await hb(25, 0x24);
      expect((await row()).limitWarnings, safrLimitWarnHumHigh);
      expect((await row()).sounderMode, SafrSoundMode.alert.wire);

      // The unit goes back to older firmware: its sounder is not known
      // any more, and nothing is shown for it.
      await hb(24);
      expect((await row()).limitWarnings, safrLimitWarnHumHigh);
      expect((await row()).sounderMode, isNull);
    });

    test(
        'a siren\'s own alarm ends with its sound (v3.21) — by its "ended" '
        'or by its heartbeat; any other alarm only by the RESET', () async {
      Future<void> hb(int out) => feed(unitEnc.encode(
            msgType: SafrMsgType.heartbeat,
            payload: Uint8List.fromList([...heartbeat(24), out]),
          ));
      Future<void> ev(int type, int code, int devSeq) => feed(unitEnc.encode(
            msgType: SafrMsgType.event,
            payload: event(type: type, code: code, temp: 250, devSeq: devSeq),
            ackRequired: true,
          ));
      Future<MeshDevice> row() => db.select(db.meshDevices).getSingle();

      // Told to sound for a time: in alarm while it rings.
      await ev(0x03, 0x13, 1);
      await hb(0xA0); // alert playing, in its sounder's alarm
      expect((await row()).alarmLatched, 1);
      expect((await row()).alarmCode, 0x13);
      // The sound is over: EVENT OK SOUNDER_ON lets the alarm go.
      await ev(0x01, 0x13, 2);
      expect((await row()).alarmLatched, 0);
      expect((await row()).alarmCode, isNull);
      expect((await row()).alarmLatchedAt, isNull);

      // Again, and this time the "ended" is lost: the heartbeat says it.
      await ev(0x03, 0x13, 3);
      await hb(0xA0);
      expect((await row()).alarmLatched, 1);
      await hb(0x00); // silent, no longer in that alarm
      expect((await row()).alarmLatched, 0);

      // "Até o rearme", silenced: silent and still in its alarm — kept.
      await ev(0x03, 0x13, 4);
      await hb(0x80);
      expect((await row()).alarmLatched, 1);
      // A heartbeat without the byte (older firmware) says nothing.
      await feed(unitEnc.encode(
          msgType: SafrMsgType.heartbeat, payload: heartbeat(24)));
      expect((await row()).alarmLatched, 1);
      await db.clearAlarmLatch();

      // A fire alarm is never let go by either: only the RESET.
      await ev(0x03, 0x02, 5);
      await hb(0x00);
      expect((await row()).alarmLatched, 1);
      await ev(0x01, 0x13, 6);
      expect((await row()).alarmLatched, 1);
      expect((await row()).alarmCode, 0x02);
    });

    test('a RULE_EVENT becomes a line of the event history', () async {
      await feed(rulePage(1, 2, 7, const [fire, limit], total: 3));
      await feed(rulePage(2, 2, 7, const [late], total: 3));
      await feed(actionPage(2, const [srv]));
      // The cause unit, by its name.
      await feed(unitEnc.encode(
        msgType: SafrMsgType.nameAnnounce,
        payload: SafrNameAnnouncePayload.build(
          name: 'Rack 2',
          zone: '',
          role: SafrNodeRole.node,
          productCode: 0x02FF,
          fwVersion: '0.9.0',
        ),
      ));

      Future<void> ruleEvent(SafrRuleEventPayload p) => feed(
          boardEnc.encode(msgType: SafrMsgType.ruleEvent, payload: p.build()));
      Future<List<String>> lines() async {
        final rows = await (db.select(db.deviceEvents)
              ..where((t) => t.msgType.equals(SafrMsgType.ruleEvent.wire)))
            .get();
        return [
          for (final r in rows) panelEventOf(r, (mac) => mac)!.text,
        ];
      }

      // RULE_ID 4 is the second of the list: "Regra 2".
      await ruleEvent(const SafrRuleEventPayload(
        ruleId: 4,
        what: SafrRuleEventWhat.fired,
        causeMac: unit,
        eventCodeRaw: 0x0F,
        actionId: 16,
        mode: 2,
        seconds: 120,
        units: [siren, board],
      ));
      await ruleEvent(const SafrRuleEventPayload(
        ruleId: 4,
        what: SafrRuleEventWhat.ended,
        causeMac: unit,
        eventCodeRaw: 0x0F,
        actionId: 16,
        units: [siren],
      ));
      await ruleEvent(const SafrRuleEventPayload(
        ruleId: 4,
        what: SafrRuleEventWhat.conditionFalse,
        causeMac: unit,
        eventCodeRaw: 0x0F,
        actionId: 16,
      ));
      await ruleEvent(const SafrRuleEventPayload(
        ruleId: 9,
        what: SafrRuleEventWhat.noOutput,
        causeMac: unit,
        eventCodeRaw: 0x01,
        actionId: 2,
      ));
      // The floor, and a rule the tablet does not hold.
      await ruleEvent(const SafrRuleEventPayload(
        ruleId: 0,
        what: SafrRuleEventWhat.fired,
        causeMac: unit,
        eventCodeRaw: 0x02,
        actionId: 1,
        mode: 1,
        units: [siren],
      ));
      await ruleEvent(const SafrRuleEventPayload(
        ruleId: 77,
        what: SafrRuleEventWhat.fired,
        causeMac: '5A:46:52:00:00:99',
        eventCodeRaw: 0x01,
        actionId: 40,
        mode: 2,
        units: [siren],
      ));

      // COUNT 0: fired, and no siren was this rule's to send to.
      await ruleEvent(const SafrRuleEventPayload(
        ruleId: 9,
        what: SafrRuleEventWhat.fired,
        causeMac: unit,
        eventCodeRaw: 0x01,
        actionId: 2,
        mode: 2,
      ));
      // The floor with no sounder at all.
      await ruleEvent(const SafrRuleEventPayload(
        ruleId: 0,
        what: SafrRuleEventWhat.noOutput,
        causeMac: unit,
        eventCodeRaw: 0x01,
        actionId: 1,
      ));

      expect(await lines(), [
        'Regra 2 disparou: Temperatura alta em Rack 2 → Aviso sala de '
            'servidores em 2 sirenes',
        'Regra 2 terminou: Temperatura alta em Rack 2 → 1 sirene liberada',
        'Regra 2 não disparou: condição não atendida (Temperatura alta em '
            'Rack 2)',
        'Regra 3 não disparou: nenhuma saída encontrada (Alarme de fumaça em '
            'Rack 2)',
        'Piso de segurança disparou: Alarme de calor em Rack 2 → Tocar '
            'evacuação em 1 sirene',
        'Regra (id 77) disparou: Alarme de fumaça em 5A:46:52:00:00:99 → '
            'ação 40 em 1 sirene',
        'Regra 3 disparou: Alarme de fumaça em Rack 2 → Alerta contínuo, sem '
            'enviar a nenhuma sirene (já acionadas por outra regra ou até o '
            'rearme)',
        'Piso de segurança não disparou: nenhuma saída encontrada (Alarme de '
            'fumaça em Rack 2)',
      ]);
      // "No output" is a trouble to look at; the rest is news. Never an
      // alarm, and never a device row for the Central.
      final rows = await (db.select(db.deviceEvents)
            ..where((t) => t.msgType.equals(SafrMsgType.ruleEvent.wire)))
          .get();
      expect(rows.map((r) => r.severity), [0, 0, 0, 1, 0, 0, 0, 1]);
      expect(rows.every((r) => r.deviceMac == safrCentralMac), isTrue);
      expect((await db.select(db.meshDevices).get()).map((d) => d.mac), [unit]);
    });
  });

  group('which units a rule reaches (§14.6)', () {
    const units = [
      RuleUnit(mac: 'A', name: 'Detector A', zoneId: 1, measuresTemp: true),
      RuleUnit(mac: 'B', name: 'Sirene B', zoneId: 1, hasSounder: true),
      RuleUnit(mac: 'C', name: 'Sirene C', zoneId: 2, hasSounder: true),
      RuleUnit(mac: 'D', name: 'Sirene D', hasSounder: true),
      RuleUnit(
          mac: 'E',
          name: 'Sirene E',
          zoneId: 2,
          hasSounder: true,
          retired: true),
      RuleUnit(
          mac: 'F',
          name: 'Sirene F',
          zoneId: 2,
          hasSounder: true,
          battery: true),
    ];
    List<String> out(SafrRule r) =>
        [for (final u in ruleOutputs(r, units)) u.mac];

    test('only sounders, never a retired one, each once', () {
      expect(out(fire), ['B']);
      expect(out(fire.copyWith(effects: const [SafrSelector.everywhere()])),
          ['B', 'C', 'D', 'F']);
      expect(
          out(fire.copyWith(effects: const [
            SafrSelector.zone(2),
            SafrSelector.unit('C'),
            SafrSelector.unit('A'), // no sounder
            SafrSelector.unit('E'), // retired
          ])),
          ['C', 'F']);
      // A unit with no zone matches no zone.
      expect(
          out(fire.copyWith(effects: const [SafrSelector.zone(0)])), isEmpty);
      // "Enquanto durar": mains-powered outputs only.
      expect(out(limit), ['B', 'C', 'D']);
    });

    test('who a cause comes from', () {
      expect(ruleCauseHits(fire, units[0]), isTrue);
      expect(ruleCauseHits(fire, units[2]), isFalse); // another zone
      expect(ruleCauseHits(fire, units[3]), isFalse); // no zone
      expect(
          ruleCauseHits(
              fire.copyWith(cause: const SafrSelector.everywhere()), units[3]),
          isTrue);
      // A limit comes only from a unit that measures.
      final anyLimit = limit.copyWith(cause: const SafrSelector.everywhere());
      expect(ruleCauseHits(anyLimit, units[0]), isTrue);
      expect(ruleCauseHits(anyLimit, units[1]), isFalse);
    });

    test('a rule naming something that is gone is a fault, not hidden', () {
      const actions = ActionTable(rev: 1, actions: [srv]);
      List<String> faults(SafrRule r) =>
          ruleFaults(r, units: units, zoneIds: {1, 2}, actions: actions);
      expect(faults(fire), isEmpty);
      expect(faults(fire.copyWith(cause: const SafrSelector.zone(9))),
          ['A zona da causa foi apagada.']);
      expect(faults(fire.copyWith(cause: const SafrSelector.unit('Z'))),
          ['O dispositivo da causa não está mais na instalação.']);
      expect(
          faults(fire.copyWith(effects: const [
            SafrSelector.zone(9),
            SafrSelector.unit('E'),
            SafrSelector.unit('A'),
          ])),
          [
            'Uma zona de saída foi apagada.',
            'Uma saída (E) não está mais na instalação.',
            'Detector A não tem sirene.',
          ]);
      expect(faults(fire.copyWith(actionId: 30)),
          ['A ação desta regra foi apagada.']);
      expect(
          faults(limit.copyWith(
              cause: const SafrSelector.unit('A'),
              conditions: const [
                SafrReadingCondition(
                    mac: 'Z', humidity: false, above: true, value: 300)
              ])),
          ['O sensor de uma condição não está mais na instalação.']);
    });

    test('templates', () {
      expect(templateGeneral(5).problem, isNull);
      expect(templateGeneral(5).effects, const [SafrSelector.everywhere()]);
      // One rule per zone that has a sounder still in service.
      final perZone = templatePerZone(3, [1, 2, 7], units);
      expect(perZone.map((r) => r.id), [3, 4]);
      expect(perZone.map((r) => r.cause.zoneId), [1, 2]);
      expect(perZone.every((r) => r.isValid && r.isFire), isTrue);
    });

    test('words', () {
      String? zone(int id) => {1: 'Zona A', 2: 'Sala de servidores'}[id];
      String? name(String mac) => {'A': 'Detector A', 'B': 'Sirene B'}[mac];
      expect(ruleCauseLabel(fire), 'Alarme de incêndio');
      expect(ruleCauseLabel(limit), 'Temperatura alta');
      expect(ruleCauseLabel(limit.copyWith(causeMask: safrRuleMaskAny)),
          'Fora do limite');
      expect(
          selectorWhere(fire.cause, zoneName: zone, unitName: name), 'Zona A');
      expect(
          selectorWhere(const SafrSelector.zone(9),
              zoneName: zone, unitName: name),
          'zona 9 (apagada)');
      expect(
          selectorOutput(const SafrSelector.zone(2),
              zoneName: zone, unitName: name),
          'Sirenes de Sala de servidores');
      expect(conditionLabel(limit.conditions.single, unitName: name),
          'entre 18:00 e 08:00');
      expect(
          conditionLabel(
              const SafrTimeCondition(
                  fromMin: 480, toMin: 1080, days: SafrTimeCondition.weekdays),
              unitName: name),
          'entre 08:00 e 18:00, seg–sex');
      expect(
          conditionLabel(
              const SafrReadingCondition(
                  mac: 'A', humidity: false, above: true, value: 300),
              unitName: name),
          'Detector A acima de 30 °C');
      // The rule's first choice is the action's own time.
      final own = actionSpecOf(srv);
      expect(ruleDurationLabel(fire, actionEvacuate), 'até o rearme');
      expect(ruleAsActionLabel(actionEvacuate), 'Até o rearme');
      expect(ruleAsActionLabel(own), 'O tempo da ação (2 min)');
      expect(ruleDurationLabel(fire.copyWith(actionId: 16), own), 'por 2 min');
      expect(ruleDurationLabel(limit, own), 'enquanto durar');
      expect(
          ruleDurationLabel(
              fire.copyWith(duration: SafrRuleDuration.timed, seconds: 30),
              own),
          'por 30 s');
      expect(own.summary, 'Alerta contínuo · 2 min');
      expect(actionEvacuate.summary, 'Evacuação · até o RESET');
    });
  });

  group('"tocando" is the unit\'s own word', () {
    TopologyNode node(
            {int? mode, bool online = true, int? caps, int? product}) =>
        TopologyNode(
          mac: siren,
          role: SafrNodeRole.node,
          layer: 2,
          parentMac: board,
          rssi: -60,
          batteryPct: null,
          online: online,
          lastSeenAt: DateTime.utc(2026, 12, 1),
          alarmLatched: false,
          caps: caps,
          productCode: product,
          sounderMode: mode,
        );

    test('from OUT_STATE only, and only while the unit is heard', () {
      expect(node().soundingWord, isNull); // its heartbeat does not say
      expect(node(mode: 0).soundingWord, isNull);
      expect(node(mode: 1).soundingWord, 'evacuação');
      expect(node(mode: 2).soundingWord, 'alerta');
      expect(node(mode: 3).soundingWord, 'bipe');
      expect(node(mode: 7).soundingWord, isNull);
      expect(node(mode: 1, online: false).soundingWord, isNull);
      // An alarm held on the panel says nothing about the sounder.
      expect(node().alarmLatched, isFalse);
    });

    test('who has a sounder: CAPS bit 3, or the product when CAPS is silent',
        () {
      expect(node(caps: SafrCaps.sounder).hasSounder, isTrue);
      expect(node(caps: SafrCaps.smoke, product: 0x0201).hasSounder, isFalse);
      expect(node(product: 0x0201).hasSounder, isTrue);
      expect(node(product: 0x02FF).hasSounder, isTrue);
      expect(node(product: 0x0101).hasSounder, isFalse);
      // As the rules see it.
      expect(ruleUnitOf(node(product: 0x0201)).canAlarm, isFalse);
      expect(ruleUnitOf(node(product: 0x02FF)).canAlarm, isTrue);
      expect(ruleUnitOf(node(caps: SafrCaps.sounder)).canAlarm, isFalse);
      expect(
          ruleUnitOf(node(caps: SafrCaps.sounder | SafrCaps.temperature))
              .measures,
          isTrue);
    });
  });

  group('a save and what came back', () {
    test('status: draft → sending → confirmed only by the table', () {
      TableSyncStatus? s(
              {SafrRule? held, SafrRule? draft, TableSave<SafrRule>? save}) =>
          tableSyncStatus<SafrRule>(
              held: held,
              draft: draft,
              save: save,
              off: held?.enabled == false);
      expect(s(), isNull);
      expect(s(draft: fire)!.phase, TableSyncPhase.draft);
      expect(s(held: fire)!.text, 'Confirmado pela Central');
      expect(s(held: fire.copyWith(enabled: false))!.text,
          'Desligada · confirmada pela Central');
      const sending = TableSave<SafrRule>(id: 1, value: fire);
      expect(s(draft: fire, save: sending)!.text, 'Enviando à Central…');
      // The ACK alone confirms nothing.
      expect(s(draft: fire, save: sending.copyWith(ack: TableAck.ok))!.phase,
          TableSyncPhase.sending);
      expect(
          s(
            draft: fire,
            save: sending.copyWith(ack: TableAck.refused, refusal: 'x'),
          )!
              .text,
          'A Central recusou: x.');
      expect(
          s(draft: fire, save: sending.copyWith(ack: TableAck.noAnswer))!
              .failed,
          isTrue);
      expect(
          s(
            held: fire,
            save: sending.copyWith(
                ack: TableAck.ok, centralAt: DateTime.utc(2026, 12, 1, 12)),
          )!
              .phase,
          TableSyncPhase.confirmed);
      // Typed again after the save: a draft once more.
      expect(
          s(
            held: fire,
            draft: fire.copyWith(actionId: 2),
            save: sending.copyWith(
                ack: TableAck.ok, centralAt: DateTime.utc(2026, 12, 1, 12)),
          )!
              .phase,
          TableSyncPhase.draft);
    });

    test('the controller confirms a rule only when its table holds it',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final table = StateProvider<RuleTable>((_) => const RuleTable(rev: 1));
      late _FakeDownlink link;
      final c = ProviderContainer(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        ruleTableProvider.overrideWith((ref) => ref.watch(table)),
        safrDownlinkProvider.overrideWith((ref) => link = _FakeDownlink(ref)),
      ]);
      addTearDown(c.dispose);
      addTearDown(c.listen(ruleSaveProvider, (_, __) {}).close);

      final r =
          await c.read(ruleSaveProvider.notifier).save(fire, EditorRole.admin);
      expect(r.ok, isTrue);
      expect(link.rules, [fire]);
      var save = c.read(ruleSaveProvider)[1]!;
      expect(save.ack, TableAck.ok);
      expect(save.centralAt, isNull);

      c.read(table.notifier).state = const RuleTable(rev: 2, rules: [fire]);
      await Future<void>.delayed(Duration.zero);
      save = c.read(ruleSaveProvider)[1]!;
      expect(save.centralAt, isNotNull);

      // Refused: said, and the table never confirms it.
      link.answer = const LifecycleResult(false, SafrAckDetail.unknownId);
      await c.read(ruleSaveProvider.notifier).save(limit, EditorRole.admin);
      save = c.read(ruleSaveProvider)[4]!;
      expect(save.ack, TableAck.refused);
      expect(save.refusal, 'uma zona ou ação que a Central não tem');

      // Delete: confirmed when the table no longer holds it.
      link.answer = const LifecycleResult(true, SafrAckDetail.none);
      await c.read(ruleSaveProvider.notifier).remove(1, EditorRole.admin);
      expect(link.deletedRules, [1]);
      expect(c.read(ruleSaveProvider)[1]!.centralAt, isNull);
      c.read(table.notifier).state = const RuleTable(rev: 3);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(ruleSaveProvider)[1]!.centralAt, isNotNull);

      // Every change left an audit row.
      final audit = await db.recentAudit();
      expect(audit.map((a) => a.action).toSet(), {'rule_set', 'rule_delete'});
      expect(audit.every((a) => a.actor == EditorRole.admin.auditName), isTrue);
    });
  });
}

class _FakeDownlink extends SafrDownlink {
  _FakeDownlink(super.ref);

  final rules = <SafrRule>[];
  final deletedRules = <int>[];
  var answer = const LifecycleResult(true, SafrAckDetail.none);

  @override
  Future<LifecycleResult> sendSetRule(SafrRule rule) async {
    rules.add(rule);
    return answer;
  }

  @override
  Future<LifecycleResult> sendDelRule(int ruleId) async {
    deletedRules.add(ruleId);
    return answer;
  }

  @override
  Future<void> sendGetRules({int page = 0}) async {}
}
