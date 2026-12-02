import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
import 'package:sempreiot_central_app/features/central/domain/system_test/system_test_run.dart';

const _unitA = '5A:46:52:00:00:02';

/// Drift migrations that must not lose what a tablet in the field holds.
void main() {
  // The same file is opened twice on purpose, one after the other.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('schema v9 -> v10 adds the three columns and keeps the rows', () async {
    final dir = await Directory.systemTemp.createTemp('siot_migr_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sempreiot.sqlite');

    // A database as schema v10 creates it, then taken back to v9.
    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh.into(fresh.meshDevices).insert(MeshDevicesCompanion.insert(
          mac: _unitA,
          firstSeenAt: DateTime.utc(2026, 9, 1),
          lastSeenAt: DateTime.utc(2026, 9, 2),
        ));
    await fresh.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file, setup: (raw) {
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN product_code');
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN hw_rev');
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN fw_version');
      raw.execute('PRAGMA user_version = 9');
    }));
    addTearDown(upgraded.close);

    final r = await (upgraded.select(upgraded.meshDevices)
          ..where((t) => t.mac.equals(_unitA)))
        .getSingle();
    expect(r.lastSeenAt.toUtc(), DateTime.utc(2026, 9, 2));
    expect(r.productCode, isNull);
    expect(r.hwRev, isNull);
    expect(r.fwVersion, isNull);

    await (upgraded.update(upgraded.meshDevices)
          ..where((t) => t.mac.equals(_unitA)))
        .write(const MeshDevicesCompanion(
      productCode: Value(0x0301),
      hwRev: Value(1),
      fwVersion: Value('0.1.0'),
    ));
    final cols = await upgraded
        .customSelect('PRAGMA table_info(mesh_devices)')
        .map((row) => '${row.read<String>('name')}:'
            '${row.read<String>('type')}:${row.read<int>('notnull')}')
        .get();
    expect(
        cols,
        containsAll([
          'product_code:INTEGER:0',
          'hw_rev:INTEGER:0',
          'fw_version:TEXT:0'
        ]));
    final version = await upgraded
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 19);
  });

  test('schema v10 -> v11 adds the firmware update history, rows kept',
      () async {
    final dir = await Directory.systemTemp.createTemp('siot_migr_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sempreiot.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh.into(fresh.meshDevices).insert(MeshDevicesCompanion.insert(
          mac: _unitA,
          firstSeenAt: DateTime.utc(2026, 9, 1),
          lastSeenAt: DateTime.utc(2026, 9, 2),
        ));
    await fresh.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file, setup: (raw) {
      raw.execute('DROP TABLE ota_runs');
      raw.execute('DROP TABLE ota_run_units');
      raw.execute('PRAGMA user_version = 10');
    }));
    addTearDown(upgraded.close);

    expect(await upgraded.select(upgraded.meshDevices).get(), hasLength(1));
    await upgraded.into(upgraded.otaRuns).insert(OtaRunsCompanion.insert(
          runId: '0011223344556677',
          startedAt: DateTime.utc(2026, 10, 2, 15),
          startedBy: 'admin',
          allPhases: true,
          target: '0.2.6',
          families: 'board,node',
        ));
    await upgraded
        .into(upgraded.otaRunUnits)
        .insert(OtaRunUnitsCompanion.insert(
          runId: '0011223344556677',
          unitKey: _unitA,
          family: 'node',
          versionBefore: '2.2.5',
          versionAfter: '0.2.6',
          state: 'done',
          attempts: 1,
          reasonRaw: 0,
          updatedAt: DateTime.utc(2026, 10, 2, 15, 3),
        ));
    expect(await upgraded.select(upgraded.otaRunUnits).get(), hasLength(1));
    final version = await upgraded
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 19);
  });

  test('schema v11 -> v12 adds where the image came from, rows kept', () async {
    final dir = await Directory.systemTemp.createTemp('siot_migr_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sempreiot.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh.into(fresh.otaRuns).insert(OtaRunsCompanion.insert(
          runId: '0011223344556677',
          startedAt: DateTime.utc(2026, 10, 2, 15),
          startedBy: 'admin',
          allPhases: true,
          target: '0.2.6',
          families: 'board,node',
        ));
    await fresh.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file, setup: (raw) {
      raw.execute('ALTER TABLE ota_runs DROP COLUMN source');
      raw.execute('ALTER TABLE ota_runs DROP COLUMN published_by');
      raw.execute('PRAGMA user_version = 11');
    }));
    addTearDown(upgraded.close);

    final old = await upgraded.select(upgraded.otaRuns).getSingle();
    expect(old.startedBy, 'admin');
    expect(old.source, 'manual'); // a run from before was a manual one
    expect(old.publishedBy, isNull);
    await upgraded.into(upgraded.otaRuns).insert(OtaRunsCompanion.insert(
          runId: '8899aabbccddeeff',
          startedAt: DateTime.utc(2026, 10, 5, 15),
          startedBy: 'remote:Talles',
          allPhases: false,
          target: '0.3.4',
          families: 'node',
          source: const Value('internet'),
          publishedBy: const Value('tallesaugusto · MacBook-Pro · 4706fbb'),
        ));
    expect(await upgraded.select(upgraded.otaRuns).get(), hasLength(2));
    final version = await upgraded
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 19);
  });

  test('schema v12 -> v13 adds the system tests, rows kept', () async {
    final dir = await Directory.systemTemp.createTemp('siot_migr_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sempreiot.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh.into(fresh.otaRuns).insert(OtaRunsCompanion.insert(
          runId: '0011223344556677',
          startedAt: DateTime.utc(2026, 10, 2, 15),
          startedBy: 'admin',
          allPhases: true,
          target: '0.2.6',
          families: 'board,node',
        ));
    await fresh.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file, setup: (raw) {
      raw.execute('DROP TABLE system_tests');
      raw.execute('PRAGMA user_version = 12');
    }));
    addTearDown(upgraded.close);

    expect(await upgraded.select(upgraded.otaRuns).get(), hasLength(1));
    final run = SystemTestRun(
      id: 'abc',
      startedAt: DateTime.utc(2026, 10, 14, 15),
      verdict: SystemTestVerdict.running,
      units: const [
        SystemTestUnit(mac: _unitA, outcome: SystemTestOutcome.pending),
      ],
    );
    await upgraded.saveSystemTest(run);
    // Rewritten as it moves: still one row.
    await upgraded.saveSystemTest(run.copyWith(
      verdict: SystemTestVerdict.passed,
      endedAt: DateTime.utc(2026, 10, 14, 15, 1),
    ));
    final back = await upgraded.recentSystemTests();
    expect(back.single.id, 'abc');
    expect(back.single.verdict, SystemTestVerdict.passed);
    expect(back.single.units.single.mac, _unitA);
    final version = await upgraded
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 19);
  });

  test('schema v13 -> v14 adds the downlink count column, rows kept', () async {
    final dir = await Directory.systemTemp.createTemp('siot_migr_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sempreiot.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh.into(fresh.meshDevices).insert(MeshDevicesCompanion.insert(
          mac: _unitA,
          firstSeenAt: DateTime.utc(2026, 10, 1),
          lastSeenAt: DateTime.utc(2026, 10, 2),
        ));
    await fresh.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file, setup: (raw) {
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN dl_heard');
      raw.execute('PRAGMA user_version = 13');
    }));
    addTearDown(upgraded.close);

    final r = await (upgraded.select(upgraded.meshDevices)
          ..where((t) => t.mac.equals(_unitA)))
        .getSingle();
    expect(r.dlHeard, isNull);
    final version = await upgraded
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 19);
  });

  test('schema v14 -> v15 adds the label ids and tables, drops the zone string',
      () async {
    final dir = await Directory.systemTemp.createTemp('siot_migr_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sempreiot.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh.into(fresh.meshDevices).insert(MeshDevicesCompanion.insert(
          mac: _unitA,
          firstSeenAt: DateTime.utc(2026, 10, 1),
          lastSeenAt: DateTime.utc(2026, 10, 2),
          name: const Value('Sirene 1'),
        ));
    await fresh.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file, setup: (raw) {
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN zone_id');
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN address_id');
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN link_kind');
      raw.execute('ALTER TABLE mesh_devices ADD COLUMN zone TEXT');
      raw.execute("UPDATE mesh_devices SET zone = 'Térreo'");
      raw.execute('DROP TABLE device_labels');
      raw.execute('PRAGMA user_version = 14');
    }));
    addTearDown(upgraded.close);

    final r = await (upgraded.select(upgraded.meshDevices)
          ..where((t) => t.mac.equals(_unitA)))
        .getSingle();
    expect(r.name, 'Sirene 1');
    expect(r.zoneId, isNull);
    expect(r.addressId, isNull);
    expect(r.linkKind, 0);
    expect(await upgraded.select(upgraded.deviceLabels).get(), isEmpty);
    final columns = await upgraded
        .customSelect('PRAGMA table_info(mesh_devices)')
        .map((row) => row.read<String>('name'))
        .get();
    expect(columns, isNot(contains('zone')));
    final version = await upgraded
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 19);
  });

  test('schema v15 -> v16 drops the degraded-link flag, rows kept', () async {
    final dir = await Directory.systemTemp.createTemp('siot_migr_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sempreiot.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh.into(fresh.meshDevices).insert(MeshDevicesCompanion.insert(
          mac: _unitA,
          firstSeenAt: DateTime.utc(2026, 10, 1),
          lastSeenAt: DateTime.utc(2026, 10, 2),
          dlHeard: const Value(5),
        ));
    await fresh.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file, setup: (raw) {
      raw.execute('ALTER TABLE mesh_devices '
          'ADD COLUMN link_degraded INTEGER NOT NULL DEFAULT 0');
      raw.execute('UPDATE mesh_devices SET link_degraded = 1');
      raw.execute('PRAGMA user_version = 15');
    }));
    addTearDown(upgraded.close);

    final r = await (upgraded.select(upgraded.meshDevices)
          ..where((t) => t.mac.equals(_unitA)))
        .getSingle();
    expect(r.dlHeard, 5);
    final columns = await upgraded
        .customSelect('PRAGMA table_info(mesh_devices)')
        .map((row) => row.read<String>('name'))
        .get();
    expect(columns, isNot(contains('link_degraded')));
    final version = await upgraded
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 19);
  });

  test(
      'schema v16 -> v17 adds the readings table and the alarm cause, '
      'rows kept', () async {
    final dir = await Directory.systemTemp.createTemp('siot_migr_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sempreiot.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh.into(fresh.meshDevices).insert(MeshDevicesCompanion.insert(
          mac: _unitA,
          firstSeenAt: DateTime.utc(2026, 11, 1),
          lastSeenAt: DateTime.utc(2026, 11, 2),
          alarmLatched: const Value(1),
        ));
    await fresh.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file, setup: (raw) {
      raw.execute('DROP INDEX idx_dev_readings_mac_at');
      raw.execute('DROP TABLE device_readings');
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN alarm_code');
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN alarm_temp_tenths');
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN sensor_wet');
      raw.execute('PRAGMA user_version = 16');
    }));
    addTearDown(upgraded.close);

    final r = await (upgraded.select(upgraded.meshDevices)
          ..where((t) => t.mac.equals(_unitA)))
        .getSingle();
    expect(r.alarmLatched, 1);
    expect(r.alarmCode, isNull);
    expect(r.alarmTempTenths, isNull);
    expect(r.sensorWet, 0);

    await upgraded.addReading(
        mac: _unitA, at: DateTime.utc(2026, 11, 26, 12), tempTenths: 245);
    expect(await upgraded.select(upgraded.deviceReadings).get(), hasLength(1));
    final indexes = await upgraded
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
        .map((row) => row.read<String>('name'))
        .get();
    expect(indexes, contains('idx_dev_readings_mac_at'));
    final version = await upgraded
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 19);
  });

  test(
      'schema v17 -> v18 adds the limit table, CAPS and the limit warnings, '
      'rows kept', () async {
    final dir = await Directory.systemTemp.createTemp('siot_migr_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sempreiot.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh.into(fresh.meshDevices).insert(MeshDevicesCompanion.insert(
          mac: _unitA,
          firstSeenAt: DateTime.utc(2026, 11, 1),
          lastSeenAt: DateTime.utc(2026, 11, 2),
          sensorWet: const Value(1),
        ));
    await fresh.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file, setup: (raw) {
      raw.execute('DROP TABLE sensor_limits');
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN caps');
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN limit_warnings');
      raw.execute('PRAGMA user_version = 17');
    }));
    addTearDown(upgraded.close);

    final r = await (upgraded.select(upgraded.meshDevices)
          ..where((t) => t.mac.equals(_unitA)))
        .getSingle();
    expect(r.sensorWet, 1);
    expect(r.caps, isNull);
    expect(r.limitWarnings, 0);

    await upgraded.replaceSensorLimits(
      3,
      [
        SensorLimitsCompanion.insert(
            scope: 1,
            ref: '2',
            flags: 1,
            tMinTenths: 180,
            tMaxTenths: 300,
            hMin: 20,
            hMax: 70),
      ],
      DateTime.utc(2026, 11, 30),
    );
    expect(await upgraded.select(upgraded.sensorLimits).get(), hasLength(1));
    final version = await upgraded
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 19);
  });
  test(
      'schema v18 -> v19 adds the rule and action tables and the sounder '
      'state, rows kept', () async {
    final dir = await Directory.systemTemp.createTemp('siot_migr_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sempreiot.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh.into(fresh.meshDevices).insert(MeshDevicesCompanion.insert(
          mac: _unitA,
          firstSeenAt: DateTime.utc(2026, 11, 1),
          lastSeenAt: DateTime.utc(2026, 11, 2),
          limitWarnings: const Value(5),
        ));
    await fresh.close();

    final upgraded = AppDatabase.forTesting(NativeDatabase(file, setup: (raw) {
      raw.execute('DROP TABLE cause_rules');
      raw.execute('DROP TABLE rule_actions');
      raw.execute('ALTER TABLE mesh_devices DROP COLUMN sounder_mode');
      raw.execute('PRAGMA user_version = 18');
    }));
    addTearDown(upgraded.close);

    final r = await (upgraded.select(upgraded.meshDevices)
          ..where((t) => t.mac.equals(_unitA)))
        .getSingle();
    expect(r.limitWarnings, 5);
    expect(r.sounderMode, isNull);

    await upgraded.replaceCauseRules(
      2,
      [
        CauseRulesCompanion.insert(
            ruleId: const Value(4), record: Uint8List(68)),
      ],
      DateTime.utc(2026, 12, 1),
    );
    await upgraded.replaceRuleActions(
      1,
      [
        RuleActionsCompanion.insert(
            actionId: const Value(16),
            kind: 1,
            mode: 2,
            durationS: 120,
            name: 'Aviso'),
      ],
      DateTime.utc(2026, 12, 1),
    );
    expect(await upgraded.select(upgraded.causeRules).get(), hasLength(1));
    expect(await upgraded.select(upgraded.ruleActions).get(), hasLength(1));
    expect(await upgraded.watchTableRev(ruleTableMetaKey).first, 2);
    // Leaving the installation takes the two tables with it.
    await upgraded.forgetInstallationUnits();
    expect(await upgraded.select(upgraded.causeRules).get(), isEmpty);
    expect(await upgraded.select(upgraded.ruleActions).get(), isEmpty);
    expect(await upgraded.getMeta(ruleTableMetaKey), isNull);
    expect(await upgraded.getMeta(actionTableMetaKey), isNull);
    final version = await upgraded
        .customSelect('PRAGMA user_version')
        .map((row) => row.read<int>('user_version'))
        .getSingle();
    expect(version, 19);
  });
}
