import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_frame.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';

/// SAFR v3.17 (protocol §15, §7.11, §7.12): the LIMIT record, LIMIT_TABLE,
/// the limit commands, CAPS in NAME_ANNOUNCE and DEVICE_TABLE format 3, the
/// four limit EVENT_CODEs and DETAIL 0x0A. Layouts mirror the firmware's
/// host vectors: firmware/test/host/main/test_limits.c and test_devtable.c.
void main() {
  group('LIMIT record (§15.2)', () {
    test('zone record: the firmware vector byte for byte', () {
      // test_limits.c "LIMIT record layout, zone and unit"
      const l = SafrLimit.zone(
        0x0102,
        SafrLimitValues(
            tempOn: true, tMinTenths: -15, tMaxTenths: 300, hMin: 20, hMax: 70),
      );
      expect(l.build(), [
        0x01, 0x01, 0x02, 0, 0, 0, 0, // SCOPE zone, ZONE_ID 0x0102 + 4 zeros
        0x01, // FLAGS TEMP_ON
        0xFF, 0xF1, 0x01, 0x2C, // T_MIN -1.5 °C, T_MAX 30.0 °C
        20, 70,
      ]);
      final back = SafrLimit.parse(l.build())!;
      expect(back, l);
      expect(back.values.tMinTenths, -15);
      expect(back.values.humOn, isFalse);
    });

    test('unit record carries the MAC as it is', () {
      const l = SafrLimit.unit(
        'AA:BB:CC:00:00:00',
        SafrLimitValues(
            humOn: true, tMinTenths: 0, tMaxTenths: 0, hMin: 30, hMax: 60),
      );
      final b = l.build();
      expect(b.sublist(0, 8), [2, 0xAA, 0xBB, 0xCC, 0, 0, 0, 0x02]);
      expect(SafrLimit.parse(b), l);
    });

    test('zone 0, non-zero padding, a bad scope, short: refused', () {
      final b = const SafrLimit.zone(1, SafrLimitValues.off()).build();
      final zero = Uint8List.fromList(b)..[2] = 0;
      expect(SafrLimit.parse(zero), isNull);
      final pad = Uint8List.fromList(b)..[6] = 9;
      expect(SafrLimit.parse(pad), isNull);
      final scope = Uint8List.fromList(b)..[0] = 3;
      expect(SafrLimit.parse(scope), isNull);
      expect(SafrLimit.parse(b.sublist(0, 13)), isNull);
    });

    test('ranges of §15.2 (the firmware\'s value checks)', () {
      SafrLimitValues v(
              bool t, int tmin, int tmax, bool h, int hmin, int hmax) =>
          SafrLimitValues(
              tempOn: t,
              tMinTenths: tmin,
              tMaxTenths: tmax,
              humOn: h,
              hMin: hmin,
              hMax: hmax);
      expect(v(true, 180, 300, true, 20, 70).isValid, isTrue);
      expect(v(true, -200, 550, false, 0, 0).isValid, isTrue);
      expect(v(true, 100, 551, false, 0, 0).isValid, isFalse);
      expect(v(true, -201, 300, false, 0, 0).isValid, isFalse);
      expect(v(true, 290, 300, false, 0, 0).isValid, isFalse);
      expect(v(true, 280, 300, false, 0, 0).isValid, isTrue);
      expect(v(false, 0, 0, true, 4, 70).isValid, isFalse);
      expect(v(false, 0, 0, true, 30, 96).isValid, isFalse);
      expect(v(false, 0, 0, true, 61, 70).isValid, isFalse);
      // A pair switched off is not checked.
      expect(v(false, 999, -999, false, 0, 200).isValid, isTrue);
    });
  });

  group('LIMIT_TABLE (0x1A, §15.3)', () {
    test('header PAGE ‖ PAGE_COUNT ‖ TOTAL ‖ REV ‖ COUNT; pages of 13', () {
      final zones = [
        for (var i = 0; i < 13; i++)
          SafrLimit.zone(
              i + 1,
              const SafrLimitValues(
                  tempOn: true,
                  tMinTenths: 100,
                  tMaxTenths: 300,
                  hMin: 0,
                  hMax: 0)),
      ];
      final p1 = SafrLimitTablePayload.build(
          page: 1, pageCount: 2, total: 14, rev: 7, limits: zones);
      expect(p1.sublist(0, 7), [1, 2, 0, 14, 0, 7, 13]);
      expect(p1.length, 7 + 13 * 14);
      expect(p1.length <= 202, isTrue);
      final back = SafrLimitTablePayload.parse(p1)!;
      expect(back.isLastPage, isFalse);
      expect(back.rev, 7);
      expect(back.total, 14);
      expect(back.limits, zones);
      expect(
          () => SafrLimitTablePayload.build(
              page: 1,
              pageCount: 1,
              total: 14,
              rev: 7,
              limits: [...zones, zones.first]),
          throwsArgumentError);
    });

    test('an empty table is one page of nothing', () {
      final empty = SafrLimitTablePayload.parse(
          Uint8List.fromList([1, 1, 0, 0, 0, 0, 0]))!;
      expect(empty.limits, isEmpty);
      expect(empty.total, 0);
      expect(empty.isLastPage, isTrue);
    });

    test('short page or a bad record: not taken', () {
      expect(
          SafrLimitTablePayload.parse(Uint8List.fromList([1, 1, 0])), isNull);
      final b = SafrLimitTablePayload.build(
          page: 1,
          pageCount: 1,
          total: 1,
          rev: 1,
          limits: const [SafrLimit.zone(2, SafrLimitValues.off())]);
      expect(SafrLimitTablePayload.parse(b.sublist(0, b.length - 1)), isNull);
      final bad = Uint8List.fromList(b)..[7] = 9; // SCOPE 9
      expect(SafrLimitTablePayload.parse(bad), isNull);
    });

    test('the frame parser routes MSG_TYPE 0x1A', () {
      expect(SafrMsgType.fromWire(0x1A), SafrMsgType.limitTable);
    });
  });

  group('commands (§7.6 0x09, 0x27–0x29)', () {
    test('codes and board-only', () {
      expect(SafrCommand.setLimits.wire, 0x09);
      expect(SafrCommand.setLimit.wire, 0x27);
      expect(SafrCommand.delLimit.wire, 0x28);
      expect(SafrCommand.getLimits.wire, 0x29);
      expect(SafrCommand.setLimit.isBoardOnly, isTrue);
      expect(SafrCommand.delLimit.isBoardOnly, isTrue);
      expect(SafrCommand.getLimits.isBoardOnly, isTrue);
      expect(SafrCommand.setLimits.isBoardOnly, isFalse);
    });

    test('SET_LIMIT is one record; DEL_LIMIT SCOPE ‖ REF; GET_LIMITS PAGE', () {
      const l = SafrLimit.unit(
          '5A:46:52:00:00:02',
          SafrLimitValues(
              tempOn: true,
              tMinTenths: 180,
              tMaxTenths: 280,
              hMin: 20,
              hMax: 70));
      final set = SafrCommandPayload.build(
          cmd: SafrCommand.setLimit, args: SafrSetLimitArgs.build(l));
      expect(set.sublist(0, 2), [0x27, 14]);
      expect(SafrSetLimitArgs.parse(set.sublist(2)), l);

      expect(SafrDelLimitArgs.unit('AA:BB:CC:00:00:00'),
          [2, 0xAA, 0xBB, 0xCC, 0, 0, 0]);
      expect(SafrDelLimitArgs.zone(0x0102), [1, 1, 2, 0, 0, 0, 0]);
      final del =
          SafrDelLimitArgs.parse(SafrDelLimitArgs.unit('AA:BB:CC:00:00:00'))!;
      expect(del.scope, SafrLimitScope.unit);
      expect(del.mac, 'AA:BB:CC:00:00:00');
      expect(SafrDelLimitArgs.parse(Uint8List(6)), isNull);

      expect(SafrGetLimitsArgs.build(), [0]);
      expect(SafrGetLimitsArgs.build(page: 2), [2]);
    });

    test('SET_LIMITS (board → unit): the firmware vector', () {
      // test_limits.c "SET_LIMITS ARGS"
      final a = SafrSetLimitsArgs.build(
        rev: 0x0203,
        values: const SafrLimitValues(
            tempOn: true,
            tMinTenths: 180,
            tMaxTenths: 280,
            humOn: true,
            hMin: 20,
            hMax: 70),
      );
      expect(a, [0x02, 0x03, 0x03, 0x00, 0xB4, 0x01, 0x18, 20, 70]);
      final back = SafrSetLimitsArgs.parse(a)!;
      expect(back.rev, 0x0203);
      expect(back.values.tMaxTenths, 280);
      expect(SafrSetLimitsArgs.parse(a.sublist(0, 8)), isNull);
    });
  });

  group('CAPS (§7.11) and DEVICE_TABLE format 3 (§7.12)', () {
    test('NAME_ANNOUNCE: CAPS after FW, only when both bytes are there', () {
      final full = SafrNameAnnouncePayload.build(
        name: 'Sala',
        zone: '',
        role: SafrNodeRole.node,
        productCode: 0x02FF,
        hwRev: 1,
        fwVersion: '0.9.0',
        caps: SafrCaps.temperature | SafrCaps.humidity,
      );
      expect(full.sublist(full.length - 2), [0x00, 0x06]);
      expect(SafrNameAnnouncePayload.parse(full)!.caps, 0x0006);
      // One byte only: not stated; the rest still counts.
      final cut =
          SafrNameAnnouncePayload.parse(full.sublist(0, full.length - 1))!;
      expect(cut.caps, isNull);
      expect(cut.fwVersion, '0.9.0');
      // A v3.5 announce: none.
      final old = SafrNameAnnouncePayload.build(
          name: 'Sala',
          zone: '',
          role: SafrNodeRole.node,
          productCode: 0x02FF,
          fwVersion: '0.8.0');
      expect(SafrNameAnnouncePayload.parse(old)!.caps, isNull);
    });

    test('takesLimits: a temperature or humidity bit', () {
      expect(SafrCaps.takesLimits(null), isFalse);
      expect(SafrCaps.takesLimits(0), isFalse);
      expect(SafrCaps.takesLimits(SafrCaps.sounder), isFalse);
      expect(SafrCaps.takesLimits(SafrCaps.temperature), isTrue);
      expect(SafrCaps.takesLimits(SafrCaps.humidity), isTrue);
    });

    // test_devtable.c "format 2 entry unchanged, format 3 appends CAPS"
    final want2 = [
      1, 1, 0, 1, 0x80 | 0x40 | 1,
      0x24, 0x6F, 0x28, 0x00, 0x00, 0x0A, SafrNodeRole.node.wire, 1, 0x21,
      0x00, 0x01,
      4, 0x53, 0x61, 0x6C, 0x61, 0, // "Sala", ZONE_LEN 0
      0x02, 0xFF, 1, 5, 0x30, 0x2E, 0x39, 0x2E, 0x30, // "0.9.0"
      0x00, 0x03, 0x00, 0x04, safrLinkMesh,
    ];

    test('format 2 parses as before; format 3 appends CAPS and sets bit 5', () {
      final p2 = SafrDeviceTablePayload.parse(Uint8List.fromList(want2))!;
      expect(p2.hasCapsFields, isFalse);
      expect(p2.entries.single.caps, isNull);
      expect(p2.entries.single.zoneId, 3);
      expect(p2.entries.single.pendingLimits, isTrue);

      final want3 = [...want2, 0x00, SafrCaps.temperature | SafrCaps.humidity];
      want3[4] = 0x80 | 0x40 | 0x20 | 1;
      final p3 = SafrDeviceTablePayload.parse(Uint8List.fromList(want3))!;
      expect(p3.hasCapsFields, isTrue);
      final e = p3.entries.single;
      expect(e.mac, '24:6F:28:00:00:0A');
      expect(e.caps, 0x0006);
      expect(e.flags, 0x21);
      expect(e.pendingLimits, isTrue);
      expect(e.addressId, 4);
      expect(e.fwVersion, '0.9.0');

      // The builder writes the same bytes.
      final built = SafrDeviceTablePayload.build(
        page: 1,
        pageCount: 1,
        total: 1,
        productFields: true,
        labelFields: true,
        capsFields: true,
        entries: const [
          SafrDeviceTableEntry(
            mac: '24:6F:28:00:00:0A',
            role: SafrNodeRole.node,
            state: SafrDeviceState.online,
            flags: 0x21,
            lastSeenAgeS: 1,
            name: 'Sala',
            productCode: 0x02FF,
            hwRev: 1,
            fwVersion: '0.9.0',
            zoneId: 3,
            addressId: 4,
            caps: 6,
          ),
        ],
      );
      expect(built, want3);
    });

    test('formats 0 and 1 parse exactly as today', () {
      final f1 = SafrDeviceTablePayload.build(
        page: 1,
        pageCount: 1,
        total: 1,
        productFields: true,
        entries: const [
          SafrDeviceTableEntry(
              mac: '24:6F:28:00:00:0A',
              role: SafrNodeRole.node,
              state: SafrDeviceState.online,
              flags: 1,
              lastSeenAgeS: 1,
              name: 'Sala',
              productCode: 0x02FF,
              fwVersion: '0.9.0'),
        ],
      );
      final p1 = SafrDeviceTablePayload.parse(f1)!;
      expect(p1.hasProductFields, isTrue);
      expect(p1.hasLabelFields, isFalse);
      expect(p1.hasCapsFields, isFalse);
      expect(p1.entries.single.productCode, 0x02FF);
      final f0 = SafrDeviceTablePayload.build(
        page: 1,
        pageCount: 1,
        total: 1,
        entries: const [
          SafrDeviceTableEntry(
              mac: '24:6F:28:00:00:0A',
              role: SafrNodeRole.node,
              state: SafrDeviceState.online,
              flags: 1,
              lastSeenAgeS: 1,
              name: 'Sala'),
        ],
      );
      final p0 = SafrDeviceTablePayload.parse(f0)!;
      expect(p0.hasProductFields, isFalse);
      expect(p0.entries.single.caps, isNull);
    });

    test('GET_DEVICE_TABLE asks format 3 by default', () {
      expect(SafrGetDeviceTableArgs.build(), [0, 3]);
      expect(SafrGetDeviceTableArgs.formatCaps, 3);
    });
  });

  group('EVENT_CODE 0x0F–0x12 and DETAIL 0x0A', () {
    test('codes, limit bits', () {
      expect(SafrEventCode.fromWire(0x0F), SafrEventCode.tempHigh);
      expect(SafrEventCode.fromWire(0x10), SafrEventCode.tempLow);
      expect(SafrEventCode.fromWire(0x11), SafrEventCode.humidityHigh);
      expect(SafrEventCode.fromWire(0x12), SafrEventCode.humidityLow);
      expect(SafrEventCode.tempHigh.isLimit, isTrue);
      expect(SafrEventCode.heatAlarm.isLimit, isFalse);
      expect({
        for (final c in SafrEventCode.values)
          if (c.isLimit) c.limitBit
      }, {
        1,
        2,
        4,
        8
      });
    });

    test('DETAIL 0x0A: no sensor for that limit', () {
      expect(SafrAckDetail.fromWire(0x0A), SafrAckDetail.noSensor);
      expect(SafrAckDetail.noSensor.label, contains('sensor'));
    });
  });
}
