import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/cause_rules.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_encoder.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_identity.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_parser.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_frame.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';

import 'safr_v316_heat_humidity_test.dart' show heartbeat;

/// SAFR 3.18 (protocol §14.3–§14.12, §7.3 OUT_STATE, §7.6): the RULE record
/// and its tables, the ACTION record and its table, RULE_EVENT, the ARGS of
/// the six commands and the heartbeat's new byte. The 68-byte vector is the
/// one the firmware's host test asserts — they must match byte for byte.
void main() {
  Uint8List hex(String s) {
    final clean = s.replaceAll(RegExp(r'\s'), '');
    return Uint8List.fromList([
      for (var i = 0; i < clean.length; i += 2)
        int.parse(clean.substring(i, i + 2), radix: 16),
    ]);
  }

  String toHex(List<int> b) =>
      b.map((v) => v.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

  /// RULE_ID 4, ENABLED, LIMIT mask 0x01 in zone 3 → action 16 WHILE, two
  /// effects (zone 3; unit …:01), two conditions (18:00→08:00 every day;
  /// unit …:02 temperature above 30.0 °C).
  const vectorRule = SafrRule(
    id: 4,
    causeEvent: SafrRuleCause.limit,
    causeMask: 0x01,
    cause: SafrSelector.zone(3),
    actionId: 16,
    duration: SafrRuleDuration.whileCause,
    effects: [SafrSelector.zone(3), SafrSelector.unit('AA:BB:CC:DD:EE:01')],
    conditions: [
      SafrTimeCondition(fromMin: 18 * 60, toMin: 8 * 60),
      SafrReadingCondition(
          mac: 'AA:BB:CC:DD:EE:02', humidity: false, above: true, value: 300),
    ],
  );
  const vectorHex = '0004 01 02 01 02000300000000 0010 02 0000 02 '
      '02000300000000 01AABBCCDDEE01 00000000000000 00000000000000 02 '
      '01043801E07F00000000 02AABBCCDDEE0211012C 00';

  const fire = SafrRule(
    id: 1,
    causeEvent: SafrRuleCause.fire,
    cause: SafrSelector.everywhere(),
    actionId: safrActionEvacuateId,
    effects: [SafrSelector.everywhere()],
  );

  group('RULE record', () {
    test('the cross-check vector, byte for byte', () {
      final bytes = vectorRule.build();
      expect(bytes.length, safrRuleRecordLen);
      expect(toHex(bytes), toHex(hex(vectorHex)));
      expect(vectorRule.problem, isNull);
    });

    test('round trip', () {
      expect(SafrRule.parse(hex(vectorHex)), vectorRule);
      for (final r in [
        fire,
        fire.copyWith(enabled: false),
        fire.copyWith(
            id: 0xFFFE,
            cause: const SafrSelector.unit('5A:46:52:00:00:0A'),
            actionId: 2,
            duration: SafrRuleDuration.timed,
            seconds: 3600,
            effects: const [
              SafrSelector.zone(1),
              SafrSelector.zone(2),
              SafrSelector.unit('5A:46:52:00:00:0B'),
              SafrSelector.everywhere(),
            ]),
        vectorRule.copyWith(conditions: const [
          SafrReadingCondition(
              mac: 'AA:BB:CC:DD:EE:02',
              humidity: true,
              above: false,
              value: 40),
          SafrReadingCondition(
              mac: 'AA:BB:CC:DD:EE:02',
              humidity: false,
              above: false,
              value: -55),
        ]),
      ]) {
        final back = SafrRule.parse(r.build());
        expect(back, r);
        expect(back!.build(), r.build());
      }
      // A negative temperature keeps its sign.
      final cold = SafrRule.parse(vectorRule.copyWith(conditions: const [
        SafrReadingCondition(
            mac: 'AA:BB:CC:DD:EE:02',
            humidity: false,
            above: false,
            value: -55),
      ]).build())!;
      expect((cold.conditions.single as SafrReadingCondition).value, -55);
    });

    test('a shape the board could not send is not a rule', () {
      final ok = hex(vectorHex);
      Uint8List withByte(int at, int v) => Uint8List.fromList(ok)..[at] = v;
      expect(SafrRule.parse(ok.sublist(0, 67)), isNull);
      expect(SafrRule.parse(withByte(3, 3)), isNull); // BUTTON: reserved
      expect(SafrRule.parse(withByte(5, 9)), isNull); // selector kind
      expect(SafrRule.parse(withByte(14, 3)), isNull); // duration
      expect(SafrRule.parse(withByte(17, 5)), isNull); // effect count
      expect(SafrRule.parse(withByte(46, 3)), isNull); // condition count
      expect(SafrRule.parse(withByte(47, 7)), isNull); // condition type
      expect(SafrRule.parse(withByte(8, 1)), isNull); // zone padding
    });

    test('what the board refuses, the tablet refuses first (§14.3)', () {
      expect(fire.problem, isNull);
      expect(fire.copyWith(id: 0).problem, isNotNull);
      // FIRE: no WHILE, no condition, no mask.
      expect(fire.copyWith(duration: SafrRuleDuration.whileCause).problem,
          isNotNull);
      expect(
          fire.copyWith(conditions: const [
            SafrTimeCondition(fromMin: 0, toMin: 60)
          ]).problem,
          isNotNull);
      expect(fire.copyWith(causeMask: 1).problem, isNotNull);
      // LIMIT: a mask, and never the evacuation.
      expect(vectorRule.copyWith(causeMask: 0).problem, isNotNull);
      expect(vectorRule.copyWith(causeMask: 0x10).problem, isNotNull);
      expect(vectorRule.copyWith(actionId: safrActionEvacuateId).problem,
          isNotNull);
      expect(vectorRule.copyWith(actionId: safrActionAlertId).problem, isNull);
      // TIMED 1–3600; otherwise 0.
      expect(
          fire.copyWith(duration: SafrRuleDuration.timed, seconds: 0).problem,
          isNotNull);
      expect(
          fire
              .copyWith(duration: SafrRuleDuration.timed, seconds: 3601)
              .problem,
          isNotNull);
      expect(
          fire.copyWith(duration: SafrRuleDuration.timed, seconds: 30).problem,
          isNull);
      expect(fire.copyWith(seconds: 5).problem, isNotNull);
      // 1–4 effects.
      expect(fire.copyWith(effects: const []).problem, isNotNull);
      expect(
          fire.copyWith(effects: [
            for (var z = 1; z <= 5; z++) SafrSelector.zone(z)
          ]).problem,
          isNotNull);
      // Conditions: FROM ≠ TO, DAYS ≠ 0, minutes of the day.
      SafrRule cond(SafrCondition c) => vectorRule.copyWith(conditions: [c]);
      expect(cond(const SafrTimeCondition(fromMin: 60, toMin: 60)).problem,
          isNotNull);
      expect(
          cond(const SafrTimeCondition(fromMin: 60, toMin: 90, days: 0))
              .problem,
          isNotNull);
      expect(cond(const SafrTimeCondition(fromMin: 1440, toMin: 90)).problem,
          isNotNull);
      expect(cond(const SafrTimeCondition(fromMin: 1439, toMin: 0)).problem,
          isNull);
      // DAYS bit 7 must be 0; a zone selector's ZONE_ID must not be.
      expect(
          cond(const SafrTimeCondition(fromMin: 60, toMin: 90, days: 0x81))
              .problem,
          isNotNull);
      expect(
          fire.copyWith(cause: const SafrSelector.zone(0)).problem, isNotNull);
      expect(fire.copyWith(effects: const [SafrSelector.zone(0)]).problem,
          isNotNull);
      // More than four effects cannot be written at all.
      expect(
          () => fire.copyWith(effects: [
                for (var z = 1; z <= 5; z++) SafrSelector.zone(z)
              ]).build(),
          throwsArgumentError);
    });

    test('changing the cause takes out what the new one does not allow', () {
      final asFire = ruleWithCause(vectorRule, SafrRuleCause.fire);
      expect(asFire.causeMask, 0);
      expect(asFire.conditions, isEmpty);
      expect(asFire.duration, SafrRuleDuration.asAction);
      expect(asFire.problem, isNull);
      final asLimit = ruleWithCause(fire, SafrRuleCause.limit);
      expect(asLimit.causeMask, safrRuleMaskAny);
      expect(asLimit.actionId, safrActionAlertId);
      expect(asLimit.problem, isNull);
      expect(ruleWithDuration(fire, SafrRuleDuration.timed).seconds, 60);
      expect(
          ruleWithDuration(
                  fire.copyWith(duration: SafrRuleDuration.timed, seconds: 300),
                  SafrRuleDuration.asAction)
              .seconds,
          0);
    });
  });

  group('RULE_TABLE', () {
    test('pages round trip; an empty table is one page of nothing', () {
      final page = SafrRuleTablePayload.build(
          page: 1,
          pageCount: 2,
          total: 3,
          rev: 0x0102,
          rules: [fire, vectorRule]);
      expect(page.length, 7 + 2 * 68);
      final p = SafrRuleTablePayload.parse(page)!;
      expect((p.page, p.pageCount, p.total, p.rev), (1, 2, 3, 0x0102));
      expect(p.rules, [fire, vectorRule]);
      expect(p.isLastPage, isFalse);

      final empty = SafrRuleTablePayload.parse(SafrRuleTablePayload.build(
          page: 1, pageCount: 1, total: 0, rev: 9, rules: const []))!;
      expect(empty.rules, isEmpty);
      expect(empty.isLastPage, isTrue);

      // Short, or more than two records: not a page.
      expect(
          SafrRuleTablePayload.parse(page.sublist(0, page.length - 1)), isNull);
      expect(SafrRuleTablePayload.parse(Uint8List.fromList(page)..[6] = 3),
          isNull);
      expect(
          () => SafrRuleTablePayload.build(
              page: 1,
              pageCount: 1,
              total: 3,
              rev: 1,
              rules: [fire, fire, fire]),
          throwsArgumentError);
    });

    test('decoded from a frame as MSG_TYPE 0x17', () {
      final enc = SafrEncoder(srcMac: safrMacToBytes('7C:4F:AD:AE:85:90'));
      final frame = enc.encode(
        msgType: SafrMsgType.ruleTable,
        payload: SafrRuleTablePayload.build(
            page: 1, pageCount: 1, total: 1, rev: 2, rules: [vectorRule]),
      );
      expect(frame[4], 0x17);
      final parsed = parseSafr(frame,
          key: SafrIdentity.dev.key,
          expectedSystemId: SafrIdentity.dev.systemId);
      expect(parsed, isA<SafrWireResult>());
      final payload = (parsed as SafrWireResult).frame.payload;
      expect(payload, isA<SafrRuleTablePayload>());
      expect((payload as SafrRuleTablePayload).rules.single, vectorRule);
    });
  });

  group('ACTION and ACTION_TABLE', () {
    const srv = SafrAction(
        id: 16, mode: 2, durationS: 120, name: 'Aviso sala de servidores');
    const beep = SafrAction(id: 17, mode: 3, durationS: 10, name: 'Bipe');

    test('record layout and round trip', () {
      expect(
          toHex(beep.build()), '0011010300 0A 04 42697065'.replaceAll(' ', ''));
      expect(SafrAction.parse(srv.build()), srv);
      expect(SafrAction.parse(beep.build()), beep);
      // UTF-8 name.
      const accents = SafrAction(id: 18, mode: 2, name: 'Atenção — térreo');
      expect(SafrAction.parse(accents.build()), accents);
      // Short, or bytes left over.
      expect(SafrAction.parse(beep.build().sublist(0, 9)), isNull);
      expect(
          SafrAction.parse(Uint8List.fromList([...beep.build(), 0])), isNull);
    });

    test('what the board refuses (§14.11)', () {
      expect(srv.problem, isNull);
      expect(const SafrAction(id: 15, mode: 2, name: 'x').problem, isNotNull);
      expect(const SafrAction(id: 16, mode: 1, name: 'x').problem, isNotNull);
      expect(const SafrAction(id: 16, mode: 2, name: '').problem, isNotNull);
      expect(const SafrAction(id: 16, mode: 2, kind: 2, name: 'x').problem,
          isNotNull);
      expect(
          const SafrAction(id: 16, mode: 2, durationS: 3601, name: 'x').problem,
          isNotNull);
      expect(SafrAction(id: 16, mode: 2, name: 'é' * 17).problem, isNotNull);
      expect(SafrAction(id: 16, mode: 2, name: 'é' * 16).problem, isNull);
      // The editor never lets a name pass 32 bytes, nor cuts a letter.
      expect(clampActionName('é' * 20), 'é' * 16);
      expect(clampActionName('a' * 40).length, 32);
    });

    test('table pages (MSG_TYPE 0x1B); the built-ins are never in it', () {
      final page = SafrActionTablePayload.build(
          page: 1, pageCount: 1, total: 2, rev: 5, actions: const [srv, beep]);
      final p = SafrActionTablePayload.parse(page)!;
      expect((p.total, p.rev), (2, 5));
      expect(p.actions, [srv, beep]);
      expect(
          SafrActionTablePayload.parse(SafrActionTablePayload.build(
                  page: 1, pageCount: 1, total: 0, rev: 1, actions: const []))!
              .actions,
          isEmpty);
      expect(SafrActionTablePayload.parse(page.sublist(0, page.length - 2)),
          isNull);
      expect(SafrMsgType.actionTable.wire, 0x1B);

      // The tablet's view: built-ins first, as constants.
      const table = ActionTable(rev: 5, actions: [srv, beep]);
      expect(table.all.map((a) => a.id), [1, 2, 16, 17]);
      expect(table.spec(1)!.name, 'Tocar evacuação');
      expect(table.spec(2)!.name, 'Alerta contínuo');
      expect(table.spec(1)!.mode, SafrSoundMode.evacuate);
      expect(table.spec(3), isNull);
      expect(table.nextId(), 18);
      expect(const ActionTable(rev: 0).nextId(), 16);
    });
  });

  group('RULE_EVENT (0x1C)', () {
    test('round trip and layout', () {
      const e = SafrRuleEventPayload(
        ruleId: 3,
        what: SafrRuleEventWhat.fired,
        causeMac: 'AA:BB:CC:DD:EE:02',
        eventCodeRaw: 0x0F,
        actionId: 2,
        mode: 2,
        seconds: 120,
        units: ['AA:BB:CC:DD:EE:01', 'AA:BB:CC:DD:EE:03'],
      );
      final bytes = e.build();
      expect(
          toHex(bytes),
          '0003 01 AABBCCDDEE02 0F 0002 02 0078 02 AABBCCDDEE01 AABBCCDDEE03'
              .replaceAll(' ', ''));
      final back = SafrRuleEventPayload.parse(bytes)!;
      expect(back.ruleId, 3);
      expect(back.what, SafrRuleEventWhat.fired);
      expect(back.eventCode, SafrEventCode.tempHigh);
      expect(back.units, e.units);
      expect(back.seconds, 120);
      // Truncated list, unknown WHAT, more than 16.
      expect(SafrRuleEventPayload.parse(bytes.sublist(0, bytes.length - 1)),
          isNull);
      expect(SafrRuleEventPayload.parse(Uint8List.fromList(bytes)..[2] = 9),
          isNull);
      expect(SafrRuleEventPayload.parse(Uint8List.fromList(bytes)..[15] = 17),
          isNull);
      expect(SafrMsgType.ruleEvent.wire, 0x1C);
    });
  });

  group('commands (§7.6)', () {
    test('codes and ARGS', () {
      expect(SafrCommand.sound.wire, 0x06);
      expect(SafrCommand.setRule.wire, 0x23);
      expect(SafrCommand.delRule.wire, 0x24);
      expect(SafrCommand.getRules.wire, 0x25);
      expect(SafrCommand.setAction.wire, 0x2A);
      expect(SafrCommand.delAction.wire, 0x2B);
      expect(SafrCommand.getActions.wire, 0x2C);
      for (final c in [
        SafrCommand.setRule,
        SafrCommand.delRule,
        SafrCommand.getRules,
        SafrCommand.setAction,
        SafrCommand.delAction,
        SafrCommand.getActions,
      ]) {
        expect(c.isBoardOnly, isTrue);
      }
      expect(SafrCommand.sound.isBoardOnly, isFalse);

      expect(SafrSetRuleArgs.build(vectorRule), hex(vectorHex));
      expect(SafrSetRuleArgs.parse(hex(vectorHex)), vectorRule);
      expect(SafrIdArgs.build(0x0104), [0x01, 0x04]);
      expect(SafrIdArgs.parse(Uint8List.fromList([0x01, 0x04])), 0x0104);
      expect(SafrGetPageArgs.build(), [0]);
      expect(SafrSoundArgs.build(mode: 2, durationS: 120), [2, 0, 120]);
      expect(SafrSoundArgs.parse(Uint8List.fromList([1, 0, 0])),
          (mode: 1, durationS: 0));
    });
  });

  group('HEARTBEAT OUT_STATE (§7.3)', () {
    test('read only when the byte is there', () {
      final old = SafrHeartbeatPayload.parse(heartbeat(24))!;
      expect(old.outState, isNull);
      expect(old.limitWarnings, isNull);
      expect(old.sounderMode, isNull);

      SafrHeartbeatPayload hb(int out) => SafrHeartbeatPayload.parse(
          Uint8List.fromList([...heartbeat(24), out]))!;
      expect(hb(0x00).limitWarnings, 0);
      expect(hb(0x00).sounderMode, 0);
      // TEMP_HIGH + HUMIDITY_LOW, sounder in alert.
      final both = hb(0x29);
      expect(both.limitWarnings, safrLimitWarnTempHigh | safrLimitWarnHumLow);
      expect(both.sounderMode, SafrSoundMode.alert.wire);
      expect(hb(0x10).sounderMode, SafrSoundMode.evacuate.wire);
      expect(hb(0x30).sounderMode, SafrSoundMode.chirp.wire);
      // The humidity before it is still read.
      expect(both.humidityPct, 56);
    });

    test('who has a sounder (§14.6 item 3)', () {
      expect(SafrCaps.hasSounder(SafrCaps.sounder, null), isTrue);
      expect(SafrCaps.hasSounder(SafrCaps.temperature, 0x0201), isFalse);
      expect(SafrCaps.hasSounder(null, 0x0201), isTrue);
      expect(SafrCaps.hasSounder(null, 0x02FF), isTrue);
      expect(SafrCaps.hasSounder(null, 0x0101), isFalse);
      expect(SafrCaps.hasSounder(null, null), isFalse);
    });
  });
}
