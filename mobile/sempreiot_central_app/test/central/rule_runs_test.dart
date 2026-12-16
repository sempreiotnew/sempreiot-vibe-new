import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/rule_runs.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
import 'package:sempreiot_central_app/features/central/application/rule_live_provider.dart';
import 'package:sempreiot_central_app/features/central/application/topology_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_frame.dart';

/// "Ao vivo" of Fluxo de Regras: a rule runs on screen only from the
/// Central's own report, and stops when what came back says it is over.
void main() {
  const a = 'A', b = 'B', s1 = 'S1', s2 = 'S2';
  final t0 = DateTime(2026, 12, 15, 14);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  var id = 0;
  setUp(() => id = 0);
  RuleRun run(int s, SafrRuleEventWhat what,
          {int rule = 1,
          String cause = a,
          SafrEventCode code = SafrEventCode.smokeAlarm,
          int seconds = 0,
          List<String> units = const [s1, s2]}) =>
      RuleRun(
          id: ++id,
          at: at(s),
          ruleId: rule,
          what: what,
          causeMac: cause,
          code: code,
          seconds: seconds,
          units: what == SafrRuleEventWhat.fired ? units : const []);

  List<LiveRule> live(int s, List<RuleRun> runs,
          {Map<String, RunUnit> units = const {},
          Set<int> whileCause = const {}}) =>
      liveRules(runs: runs, units: units, whileCause: whileCause, now: at(s));

  const fired = SafrRuleEventWhat.fired;
  const hot = SafrEventCode.tempHigh;

  test('a fire rule holds while the alarm it answered is held', () {
    final r = [run(0, fired)];
    final held = {
      a: RunUnit(alarmAt: at(0), alarmCode: SafrEventCode.smokeAlarm)
    };
    expect(live(5, r, units: held).single.fresh, isTrue);
    expect(live(3600, r, units: held).single.fresh, isFalse);
    // Rearmed: over, once it was seen.
    expect(live(19, r), hasLength(1));
    expect(live(21, r), isEmpty);
  });

  test('an old report is not taken for a new alarm', () {
    final r = [run(0, fired)];
    final again = {
      a: RunUnit(alarmAt: at(900), alarmCode: SafrEventCode.smokeAlarm)
    };
    expect(live(905, r, units: again), isEmpty);
    // Nor is the siren's own alarm the fire.
    final siren = {
      a: RunUnit(alarmAt: at(0), alarmCode: SafrEventCode.sounderOn)
    };
    expect(live(905, [run(0, fired, units: [])], units: siren), isEmpty);
  });

  test('until the rearme: while a siren rings or is held', () {
    final r = [run(0, fired, code: hot)];
    expect(
        live(300, r, units: {s1: const RunUnit(ringing: true)}), hasLength(1));
    expect(
        live(300, r, units: {
          s2: RunUnit(alarmAt: at(1), alarmCode: SafrEventCode.sounderOn)
        }),
        hasLength(1));
    expect(live(300, r, units: {s1: const RunUnit()}), isEmpty);
  });

  test('por um tempo: over with its time, whatever rings later', () {
    final r = [run(0, fired, code: hot, seconds: 60)];
    final rings = {s1: const RunUnit(ringing: true)};
    expect(live(50, r, units: rings), hasLength(1));
    expect(live(80, r, units: rings), isEmpty);
  });

  test('enquanto durar: as long as the warning, not the lease', () {
    final r = [run(0, fired, code: hot, seconds: 120)];
    final units = {
      a: const RunUnit(limitWarnings: safrLimitWarnTempHigh),
      s1: const RunUnit(ringing: true),
    };
    expect(live(7200, r, units: units, whileCause: {1}), hasLength(1));
    expect(
        live(7200, r,
            units: {s1: const RunUnit(ringing: true)}, whileCause: {1}),
        isEmpty);
    // The Central said it ended: shown for a moment, then gone.
    r.add(run(7200, SafrRuleEventWhat.ended, code: hot));
    expect(live(7205, r, units: units, whileCause: {1}).single.what,
        SafrRuleEventWhat.ended);
    expect(live(7230, r, units: units, whileCause: {1}), isEmpty);
  });

  test('a siren counts for the last rule that was sent to it', () {
    final r = [
      run(0, fired, rule: 1, code: hot, units: [s1]),
      run(100, fired, rule: 2, code: hot, units: [s1]),
    ];
    expect(
        live(200, r, units: {s1: const RunUnit(ringing: true)})
            .map((l) => l.ruleId),
        [2]);
  });

  test('two causes of one rule are one; what fired goes first', () {
    final r = [
      run(0, fired, cause: a, units: [s1]),
      run(2, fired, cause: b, units: [s2]),
      run(3, SafrRuleEventWhat.noOutput, rule: 2),
      run(4, SafrRuleEventWhat.conditionFalse, rule: 1, cause: a),
    ];
    final l = live(6, r);
    expect(l.map((e) => e.ruleId), [1, 2]);
    expect(l.first.what, fired);
    expect(l.first.causes, {a, b});
    expect(l.first.units, {s1, s2});
  });

  test('unreadable details are no run', () {
    expect(RuleRun.fromDetail(1, t0, '{}'), isNull);
    expect(RuleRun.fromDetail(1, t0, 'x'), isNull);
  });

  test('from the event history to the canvas', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final c = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      topologyProvider.overrideWithValue(const []),
    ]);
    addTearDown(c.dispose);
    final sub = c.listen(ruleLiveProvider, (_, __) {});
    expect(sub.read().idle, isTrue);
    await db.into(db.deviceEvents).insert(DeviceEventsCompanion.insert(
          receivedAt: DateTime.now(),
          deviceMac: safrCentralMac,
          msgType: SafrMsgType.ruleEvent.wire,
          severity: 0,
          detailJson: jsonEncode({
            'kind': 'rule_event',
            'rule_id': 3,
            'what': 1,
            'cause_mac': a,
            'event_code': SafrEventCode.smokeAlarm.wire,
            'action_id': 1,
            'mode': 1,
            'seconds': 0,
            'units': [s1],
          }),
        ));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final rule = sub.read().rules.single;
    expect((rule.ruleId, rule.causes.single, rule.units.single), (3, a, s1));
    expect(rule.fresh, isTrue);
  });
}
