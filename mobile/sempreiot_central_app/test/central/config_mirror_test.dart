import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
import 'package:sempreiot_central_app/features/access/application/central_access_provider.dart';
import 'package:sempreiot_central_app/features/access/application/user_access_provider.dart';
import 'package:sempreiot_central_app/features/access/domain/entities/access_level.dart';
import 'package:sempreiot_central_app/features/access/domain/entities/access_relation.dart';
import 'package:sempreiot_central_app/features/access/domain/entities/saved_central.dart';
import 'package:sempreiot_central_app/features/central/application/cause_rules_provider.dart';
import 'package:sempreiot_central_app/features/central/application/central_mirror_codec.dart';
import 'package:sempreiot_central_app/features/central/application/central_mirror_config.dart';
import 'package:sempreiot_central_app/features/central/application/central_mirror_publisher.dart';
import 'package:sempreiot_central_app/features/central/application/central_mirror_viewer.dart';
import 'package:sempreiot_central_app/features/central/application/credentials_admin_provider.dart';
import 'package:sempreiot_central_app/features/central/application/device_labels_provider.dart';
import 'package:sempreiot_central_app/features/central/application/remote_config.dart';
import 'package:sempreiot_central_app/features/central/application/root_election_provider.dart';
import 'package:sempreiot_central_app/features/central/application/rules_view_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_downlink_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_traffic_provider.dart';
import 'package:sempreiot_central_app/features/central/application/sensor_limits_provider.dart';
import 'package:sempreiot_central_app/features/central/application/setup_save_provider.dart';
import 'package:sempreiot_central_app/features/central/application/topology_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/limits/sensor_limits.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/cause_rules.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/rule_runs.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';
import 'package:sempreiot_central_app/features/central/presentation/screens/labels_screen.dart';
import 'package:sempreiot_central_app/features/central/presentation/screens/system_config_help_screen.dart';
import 'package:sempreiot_central_app/features/central/presentation/screens/system_config_screen.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/actions_tab.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/editor_gate.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_flow.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_machine.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_views.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rules_tab.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/sensor_limits_tab.dart';

import 'fake_mqtt_repo.dart';

/// "Automação" on a user's phone (docs/cloud/central-mirror.md §4.8): the
/// tables as the central's board confirmed them, changed only by an
/// Administrador or the Master, always by the central itself — and never
/// shown as done before its table came back.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  const central = 'us-east-1:central';
  const me = 'us-east-1:user'; // FakeMqttRepo's identity
  const board = 'BB:00:00:00:00:00';
  const detector = 'AA:00:00:00:00:01';
  const siren = 'AA:00:00:00:00:02';
  final t0 = DateTime.utc(2026, 12, 16, 12);

  TopologyNode node(String mac, String? name,
          {int layer = 1,
          int zone = 0,
          int address = 0,
          int? caps,
          int product = 0x02FF,
          int? sounder,
          int warnings = 0,
          SafrEventCode? alarm}) =>
      TopologyNode(
        mac: mac,
        role: layer == 0 ? SafrNodeRole.root : SafrNodeRole.node,
        layer: layer,
        parentMac: layer == 0 ? null : board,
        rssi: -60,
        batteryPct: null,
        online: true,
        lastSeenAt: DateTime.now().toUtc(),
        alarmLatched: alarm != null,
        alarmCode: alarm,
        name: name,
        zoneId: zone,
        addressId: address,
        boardState: SafrDeviceState.online,
        caps: caps,
        productCode: product,
        sounderMode: sounder,
        limitWarnings: warnings,
      );

  final units = [
    node(board, null, layer: 0),
    node(detector, 'Detector rack',
        zone: 1,
        caps: SafrCaps.smoke | SafrCaps.temperature | SafrCaps.humidity,
        warnings: safrLimitWarnTempHigh),
    node(siren, 'Sirene corredor',
        zone: 1, address: 4, caps: SafrCaps.sounder, sounder: 2),
  ];
  const rule = SafrRule(
    id: 3,
    causeEvent: SafrRuleCause.fire,
    cause: SafrSelector.zone(1),
    actionId: safrActionEvacuateId,
    effects: [SafrSelector.zone(1)],
  );
  const action =
      SafrAction(id: 16, mode: 2, durationS: 120, name: 'Aviso térreo');
  const warm = SafrLimitValues(
      tempOn: true, tMinTenths: -50, tMaxTenths: 300, hMin: 20, hMax: 70);
  const names = LabelIndex({
    (1, 1): 'Térreo',
    (1, 2): 'Câmara fria',
    (2, 4): 'Recepção',
  });
  final run = RuleRun(
      id: 9,
      at: t0,
      ruleId: 3,
      what: SafrRuleEventWhat.fired,
      causeMac: detector,
      code: SafrEventCode.smokeAlarm,
      seconds: 60,
      units: const [siren]);
  final config = MirrorConfig(
    labels: names,
    rules: RuleTable(rev: 7, at: t0, rules: const [rule]),
    actions: ActionTable(rev: 2, at: t0, actions: const [action]),
    limits: LimitTable(
        rev: 5, at: t0, zones: const {1: warm}, units: const {detector: warm}),
    runs: [run],
  );

  group('codec', () {
    test('the tables round trip; nothing of one is lost', () {
      final back = decodeMirrorConfig(encodeMirrorConfig(config))!;
      expect(back.labels.of(SafrLabelKind.zone).map((l) => (l.id, l.name)),
          [(1, 'Térreo'), (2, 'Câmara fria')]);
      expect(back.labels.name(SafrLabelKind.address, 4), 'Recepção');
      expect(back.rules.rev, 7);
      expect(back.rules.at, t0);
      expect(back.rules.rules, [rule]);
      expect(back.actions.actions, [action]);
      expect(back.limits.zones, {1: warm});
      expect(back.limits.units, {detector: warm});
      final r = back.runs.single;
      expect((r.id, r.ruleId, r.what, r.causeMac, r.code, r.seconds),
          (9, 3, run.what, detector, run.code, 60));
      expect(r.at, t0);
      expect(r.units, [siren]);
    });

    test('a table the board never sent stays unknown, never empty', () {
      final back =
          decodeMirrorConfig(encodeMirrorConfig(const MirrorConfig()))!;
      expect(back.rules.known, isFalse);
      expect(back.actions.known, isFalse);
      expect(back.limits.known, isFalse);
    });

    test('it rides the snapshots\' topic: neither is read as the other', () {
      expect(decodeMirrorState(encodeMirrorConfig(config)), isNull,
          reason: 'an older phone ignores it');
      expect(
          decodeMirrorConfig(encodeMirrorState(
              seq: 1, at: t0, link: 'connected', nodes: units)),
          isNull);
    });

    test('full tables stay far under the 128 KB an AWS message may have', () {
      final full = MirrorConfig(
        labels: LabelIndex({
          for (var k = 1; k <= 2; k++)
            for (var i = 1; i <= safrLabelCap; i++)
              (k, i): 'Um nome de trinta e dois bytes $i',
        }),
        rules: RuleTable(rev: 1, rules: [
          for (var i = 1; i <= safrRuleCap; i++)
            SafrRule(
                id: i,
                causeEvent: SafrRuleCause.fire,
                cause: const SafrSelector.zone(1),
                actionId: 1,
                effects: const [SafrSelector.everywhere()]),
        ]),
        limits: LimitTable(rev: 1, units: {
          for (var i = 0; i < 250; i++)
            'AA:00:00:00:00:${i.toRadixString(16).padLeft(2, '0').toUpperCase()}':
                warm,
        }),
      );
      expect(utf8.encode(encodeMirrorConfig(full)).length, lessThan(32 * 1024));
    });

    test('the snapshot carries what the rules need of a unit', () {
      final back = decodeMirrorState(encodeMirrorState(
              seq: 1, at: t0, link: 'connected', nodes: units))!
          .nodes;
      expect((back[1].zoneId, back[1].caps, back[1].limitWarnings),
          (1, units[1].caps, safrLimitWarnTempHigh));
      expect((back[2].addressId, back[2].ringing), (4, true));
    });

    test('every change round trips, with what it replaces', () {
      ConfigChange back(ConfigChange c) => decodeMirrorConfigCommand(
              encodeMirrorConfigCommand(id: 'x', change: c, name: 'Ana'))!
          .change;
      final set = back(RuleChange(3, rule.copyWith(enabled: false), was: rule))
          as RuleChange;
      expect((set.id, set.value, set.was),
          (3, rule.copyWith(enabled: false), rule));
      final del = back(const RuleChange(3, null, was: rule)) as RuleChange;
      expect((del.id, del.value, del.was), (3, null, rule));
      final act = back(const ActionChange(16, action)) as ActionChange;
      expect((act.id, act.value, act.was), (16, action, null));
      for (final t in const [LimitTarget.zone(1), LimitTarget.unit(detector)]) {
        final l =
            back(LimitChange(t, warm, was: warm, again: true)) as LimitChange;
        expect((l.target, l.value, l.was, l.again), (t, warm, warm, true));
        final d = back(LimitChange(t, null, was: warm)) as LimitChange;
        expect((d.target, d.value, d.was), (t, null, warm));
      }
      final label =
          back(const LabelChange(SafrLabelKind.zone, 2, 'Novo', was: 'Velho'))
              as LabelChange;
      expect((label.kind, label.id, label.value, label.was),
          (SafrLabelKind.zone, 2, 'Novo', 'Velho'));
      final place =
          back(const PlaceChange(siren, (2, 4), was: (1, 4))) as PlaceChange;
      expect((place.mac, place.value, place.was), (siren, (2, 4), (1, 4)));
    });

    test('malformed is nothing; a test or an update is never a change', () {
      for (final bad in [
        'x',
        '{"v":1,"id":"a","type":"rule_set","ref":3}',
        '{"v":1,"id":"a","type":"rule_set","ref":3,"value":"AAAA"}',
        '{"v":1,"id":"a","type":"unit_place","ref":"AA"}',
        '{"v":1,"id":"a","type":"label_set","kind":1,"ref":1}',
        // The record of another rule under this one's number.
        jsonEncode({
          'v': 1,
          'id': 'a',
          'type': 'rule_set',
          'ref': 4,
          'value': base64Encode(rule.build()),
        }),
        encodeMirrorTestStart(id: 't'),
        encodeMirrorOtaCancel(id: 'o'),
      ]) {
        expect(decodeMirrorConfigCommand(bad), isNull, reason: bad);
      }
      final ok =
          encodeMirrorConfigCommand(id: 'x', change: const RuleChange(3, null));
      expect(decodeMirrorRemoteTest(ok), isNull);
      expect(decodeMirrorRemoteOta(ok), isNull);
    });
  });

  group('the central\'s mirror', () {
    late List<String> sent;
    late DateTime now;
    late MirrorConfig held;
    late CentralMirrorPublisher publisher;
    setUp(() {
      sent = [];
      now = t0;
      held = config;
      publisher = CentralMirrorPublisher(
        identityId: () => central,
        publish: (topic, payload, {retain = false, qos = 1}) {
          if (topic == mirrorStateTopic(central) &&
              decodeMirrorConfig(payload) != null) {
            expect(retain, isFalse);
            sent.add(payload);
          }
          return true;
        },
        nodes: () => const [],
        link: () => 'connected',
        config: () => held,
        clock: () => now,
      );
    });
    void seconds(int n) {
      for (var i = 0; i < n; i++) {
        now = now.add(const Duration(seconds: 1));
        publisher.pump();
      }
    }

    test('only while watched, on a hello, then only when they change', () {
      seconds(3);
      expect(sent, isEmpty, reason: 'nobody is watching');
      publisher.onCommand(encodeMirrorWatch(hello: true, sub: 'ana'));
      seconds(5);
      expect(sent, hasLength(1));
      // The board sent the same table again: new objects, the same text.
      held = decodeMirrorConfig(encodeMirrorConfig(config))!;
      seconds(5);
      expect(sent, hasLength(1));
      held = MirrorConfig(labels: names, rules: config.rules);
      seconds(5);
      expect(sent, hasLength(2));
      publisher.onCommand(encodeMirrorWatch(hello: true, sub: 'bia'));
      seconds(2);
      expect(sent, hasLength(3), reason: 'a second phone gets its picture');
    });
  });

  // ── The tablet's side ─────────────────────────────────────────────────────

  late AppDatabase db;
  late ProviderContainer tablet;
  late _Board link;
  late StateProvider<RuleTable> rules;
  late StateProvider<LimitTable> limits;
  late StateProvider<LabelIndex> labels;
  late StateProvider<List<TopologyNode>> nodes;
  late StateProvider<bool> linkUp;

  AccessRelation user(String identityId, AccessLevel level) => AccessRelation(
        centralIdentityId: central,
        userSubId: 'sub-$identityId',
        userIdentityId: identityId,
        status: 'ACCEPTED',
        level: level,
        requestId: 'r',
        requestedAt: t0,
        resolvedAt: t0,
        updatedAt: t0,
      );

  void startTablet({AccessLevel level = AccessLevel.level4}) {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    rules = StateProvider((_) => config.rules);
    limits = StateProvider((_) => config.limits);
    labels = StateProvider((_) => names);
    nodes = StateProvider((_) => units);
    linkUp = StateProvider((_) => true);
    tablet = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      topologyProvider.overrideWith((ref) => ref.watch(nodes)),
      boardLinkUpProvider.overrideWith((ref) => ref.watch(linkUp)),
      labelIndexProvider.overrideWith((ref) => ref.watch(labels)),
      ruleTableProvider.overrideWith((ref) => ref.watch(rules)),
      actionTableProvider.overrideWithValue(config.actions),
      limitTableProvider.overrideWith((ref) => ref.watch(limits)),
      safrTrafficProvider.overrideWithValue(SafrTrafficBus()),
      safrDownlinkProvider.overrideWith((ref) => link = _Board(ref)),
      centralAccessRelationsProvider
          .overrideWith((ref) => _Relations(ref, [user(me, level)])),
    ]);
    tablet.read(safrDownlinkProvider);
  }

  Future<void> stopTablet() async {
    tablet.dispose();
    await db.close();
  }

  group('the central\'s checks', () {
    setUp(startTablet);
    tearDown(stopTablet);

    Future<MirrorConfigAnswer> ask(ConfigChange c, {String who = me}) => tablet
        .read(remoteConfigProvider)
        .handle(who, MirrorConfigCommand(id: 'c', change: c, name: 'Ana'));
    Future<List<(String, String)>> audit() async =>
        [for (final e in await db.recentAudit()) (e.actor, e.action)];

    test('an Administrador: the tablet\'s own command, audited by name',
        () async {
      final off = rule.copyWith(enabled: false);
      expect((await ask(RuleChange(3, off, was: rule))).ok, isTrue);
      expect((await ask(const ActionChange(16, null, was: action))).ok, isTrue);
      expect(
          (await ask(const LimitChange(LimitTarget.zone(1), null, was: warm)))
              .ok,
          isTrue);
      expect(
          (await ask(const LabelChange(SafrLabelKind.zone, 5, 'Garagem'))).ok,
          isTrue);
      expect((await ask(const PlaceChange(siren, (2, 4), was: (1, 4)))).ok,
          isTrue);
      expect(link.sent, [
        ('rule', off),
        ('del_action', 16),
        ('del_limit', 1),
        ('label', 'Garagem'),
        ('place', (siren, 2, 4)),
      ]);
      expect((await audit()).toSet(), {
        ('remote:Ana', 'rule_set'),
        ('remote:Ana', 'action_delete'),
        ('remote:Ana', 'limit_delete'),
        ('remote:Ana', 'label_create'),
        ('remote:Ana', 'device_labels'),
      });
    });

    test('anyone below is refused, whatever the phone thinks it may do',
        () async {
      await stopTablet();
      startTablet(level: AccessLevel.level3);
      for (final who in [me, 'us-east-1:nobody']) {
        final a = await ask(const RuleChange(3, null, was: rule), who: who);
        expect(
            (a.ok, a.silent, a.words), (false, false, RemoteConfig.notAdmin));
      }
      expect(link.sent, isEmpty);
      expect(await audit(), [
        ('remote:Ana', 'config_remote_refused'),
        ('remote:Ana', 'config_remote_refused'),
      ]);
    });

    test('refused, never queued: no board, a fire alarm on', () async {
      tablet.read(linkUp.notifier).state = false;
      const change = RuleChange(3, null, was: rule);
      expect((await ask(change)).words, RemoteConfig.noLink);
      tablet.read(linkUp.notifier).state = true;
      tablet.read(nodes.notifier).state = [
        units[0],
        node(detector, 'Detector rack',
            zone: 1, alarm: SafrEventCode.smokeAlarm),
        units[2],
      ];
      expect((await ask(change)).words, RemoteConfig.fireLock);
      // Limits do not lock on the tablet either.
      expect(
          (await ask(const LimitChange(LimitTarget.zone(1), null, was: warm)))
              .ok,
          isTrue);
      expect(link.sent, [('del_limit', 1)]);
    });

    test('changed there meanwhile: refused, never overwritten', () async {
      final mine = rule.copyWith(enabled: false);
      final theirs = rule.copyWith(actionId: safrActionAlertId);
      tablet.read(rules.notifier).state =
          RuleTable(rev: 8, at: t0, rules: [theirs]);
      expect((await ask(RuleChange(3, mine, was: rule))).words,
          RemoteConfig.changedMeanwhile);
      // Two phones choosing the same new number.
      expect((await ask(RuleChange(3, mine))).words,
          RemoteConfig.changedMeanwhile);
      expect(
          (await ask(const LabelChange(SafrLabelKind.zone, 1, 'Subsolo',
                  was: 'Outro')))
              .words,
          RemoteConfig.changedMeanwhile);
      expect(link.sent, isEmpty);
      // A save sent twice is not a conflict.
      tablet.read(rules.notifier).state =
          RuleTable(rev: 9, at: t0, rules: [mine]);
      expect((await ask(RuleChange(3, mine, was: rule))).ok, isTrue);
    });

    test('what the board would not take is not sent', () async {
      for (final bad in [
        RuleChange(3, rule.copyWith(effects: const []), was: rule),
        const ActionChange(2, SafrAction(id: 2, mode: 2, name: 'x')),
        const LimitChange(
            LimitTarget.zone(1),
            SafrLimitValues(
                tempOn: true,
                tMinTenths: 300,
                tMaxTenths: 300,
                hMin: 20,
                hMax: 70),
            was: warm),
        const LabelChange(SafrLabelKind.zone, 5, 'Térreo'),
        const PlaceChange(siren, (9, 4), was: (1, 4)),
        const PlaceChange('AA:00:00:00:00:77', (1, 0), was: (0, 0)),
      ]) {
        final a = await ask(bad);
        expect((a.ok, a.silent), (false, false), reason: '$bad');
        expect(a.words, isNotEmpty);
      }
      expect(link.sent, isEmpty);
    });

    test('the board\'s refusal and its silence are told apart', () async {
      const change = RuleChange(3, null, was: rule);
      link.answer = const LifecycleResult(false, SafrAckDetail.unknownId);
      final refused = await ask(change);
      expect((refused.silent, refused.words),
          (false, 'uma zona ou ação que a Central não tem'));
      link.answer = const LifecycleResult(false, null);
      expect((await ask(change)).silent, isTrue);
    });
  });

  // ── Phone and tablet, through a broker ────────────────────────────────────

  late FakeMqttRepo repo;
  late CentralMirrorViewer viewer;

  /// The phone's providers as centralMirrorProvider wires them.
  ProviderContainer phone(AccessLevel? level, {AppDatabase? own}) {
    repo = FakeMqttRepo();
    final bus = SafrTrafficBus();
    viewer = CentralMirrorViewer(centralId: central, repo: repo, traffic: bus);
    final c = ProviderContainer(overrides: [
      if (own != null) appDatabaseProvider.overrideWithValue(own),
      centralMirrorProvider.overrideWith((ref) => viewer),
      safrTrafficProvider.overrideWithValue(bus),
      savedCentralsProvider.overrideWith((ref) => _Saved(ref, [
            SavedCentral(
              subId: 'sub',
              identityId: central,
              name: 'Bloco A',
              status: 'ACCEPTED',
              level: level,
              addedAt: DateTime(2026),
            ),
          ])),
    ]);
    c.read(viewedCentralProvider.notifier).state = central;
    viewer.onConnected();
    viewer.setCentralOnline(true);
    return c;
  }

  void deliverState({String link = 'connected', List<TopologyNode>? nodes}) =>
      repo.deliver(
          mirrorStateTopic(central),
          encodeMirrorState(
              seq: 1, at: DateTime.now(), link: link, nodes: nodes ?? units));
  void deliverConfig(MirrorConfig c) =>
      repo.deliver(mirrorStateTopic(central), encodeMirrorConfig(c));

  test(
      'phone → cloud → tablet → board and back: confirmed only by the table '
      'that returned', () async {
    startTablet();
    addTearDown(stopTablet);
    final c = phone(AccessLevel.level4);
    addTearDown(c.dispose);
    var now = DateTime.now().toUtc();
    final publisher = CentralMirrorPublisher(
      identityId: () => central,
      publish: (topic, payload, {retain = false, qos = 1}) {
        repo.deliver(topic, payload);
        return true;
      },
      nodes: () => tablet.read(topologyProvider),
      link: () => 'connected',
      config: () => MirrorConfig(
        labels: tablet.read(labelIndexProvider),
        rules: tablet.read(ruleTableProvider),
        actions: tablet.read(actionTableProvider),
        limits: tablet.read(limitTableProvider),
      ),
      remoteConfig: (who, command) =>
          tablet.read(remoteConfigProvider).handle(who, command),
      clock: () => now,
    );
    var read = 0;
    Future<void> turn() async {
      for (var i = 0; i < 4; i++) {
        // The broker: what the phone published reaches the central.
        while (read < repo.published.length) {
          final m = repo.published[read++];
          final who = mirrorCommandUser(central, m.topic);
          who == null
              ? publisher.onCommand(m.payload)
              : publisher.onUserCommand(who, m.payload);
        }
        await pumpEventQueue();
        now = now.add(const Duration(seconds: 1));
        publisher.pump();
        await pumpEventQueue();
      }
    }

    await turn();
    expect(c.read(ruleTableProvider).rules, [rule]);
    expect(c.read(labelIndexProvider).name(SafrLabelKind.zone, 1), 'Térreo');
    expect(c.read(limitTableProvider).zones, {1: warm});
    expect(c.read(viewedEditorRoleProvider), EditorRole.admin);

    // The rule, switched off on the phone.
    c.listen(ruleSaveProvider, (_, __) {});
    final off = rule.copyWith(enabled: false);
    final saving =
        c.read(ruleSaveProvider.notifier).save(off, EditorRole.admin);
    await turn();
    expect((await saving).ok, isTrue);
    expect(link.sent, [('rule', off)]);
    var save = c.read(ruleSaveProvider)[3]!;
    expect((save.ack, save.centralAt), (TableAck.ok, null),
        reason: 'taken, not confirmed: the table still says the old rule');
    expect(c.read(ruleTableProvider).rules, [rule]);

    // The board's table comes back to the tablet.
    tablet.read(rules.notifier).state = RuleTable(rev: 8, at: t0, rules: [off]);
    await turn();
    expect(c.read(ruleTableProvider).rules, [off]);
    save = c.read(ruleSaveProvider)[3]!;
    expect(save.centralAt, isNotNull);

    // A unit's zone, confirmed by the snapshot.
    c.listen(setupSaveProvider, (_, __) {});
    final placing =
        c.read(setupSaveProvider.notifier).place(siren, 2, 4, EditorRole.admin);
    await turn();
    expect((await placing).ok, isTrue);
    expect(link.sent.last, ('place', (siren, 2, 4)));
    const key = SetupKey.unit(SetupWhat.place, siren);
    expect(c.read(setupSaveProvider)[key]!.centralAt, isNull);
    tablet.read(nodes.notifier).state = [
      units[0],
      units[1],
      node(siren, 'Sirene corredor',
          zone: 2, address: 4, caps: SafrCaps.sounder),
    ];
    publisher.onMapChanged();
    await turn();
    expect(c.read(setupSaveProvider)[key]!.centralAt, isNotNull);

    // A refusal arrives in the central's words.
    tablet.read(linkUp.notifier).state = false;
    final refused =
        c.read(ruleSaveProvider.notifier).remove(3, EditorRole.admin);
    await turn();
    expect((await refused).ok, isFalse);
    save = c.read(ruleSaveProvider)[3]!;
    expect((save.ack, save.refusal), (TableAck.refused, RemoteConfig.noLink));

    // The phone touched nothing of its own.
    expect(c.exists(appDatabaseProvider), isFalse);
    expect(c.exists(safrDownlinkProvider), isFalse);
  });

  testWidgets('a central that never answers: said so, nothing confirmed',
      (tester) async {
    final c = phone(AccessLevel.master);
    addTearDown(c.dispose);
    deliverState();
    deliverConfig(config);
    await tester.pump();
    c.listen(ruleSaveProvider, (_, __) {});
    final saving = c
        .read(ruleSaveProvider.notifier)
        .save(rule.copyWith(enabled: false), EditorRole.master);
    await tester.pump(CentralMirrorViewer.otaAnswerTimeout);
    expect((await saving).isSilent, isTrue);
    final save = c.read(ruleSaveProvider)[3]!;
    expect(save.ack, TableAck.noAnswer);
    expect(save.refusal, contains('não respondeu'));
    c.dispose();
    await tester.pump(const Duration(seconds: 2));
  });

  test('the central is left in the middle of a save: nothing is written here',
      () async {
    // Back in no central, the phone's own (empty) tables are read again.
    final own = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(own.close);
    final c = phone(AccessLevel.master, own: own);
    addTearDown(c.dispose);
    deliverState();
    deliverConfig(config);
    await pumpEventQueue();
    c.listen(ruleSaveProvider, (_, __) {});
    c.listen(limitSaveProvider, (_, __) {});
    final saves = [
      c.read(ruleSaveProvider.notifier).remove(3, EditorRole.master),
      c
          .read(limitSaveProvider.notifier)
          .remove(const LimitTarget.zone(1), EditorRole.master),
    ];
    await pumpEventQueue();
    final ids = [
      for (final m in repo.published)
        if (decodeMirrorConfigCommand(m.payload) case final cmd?) cmd.id
    ];
    expect(ids, hasLength(2));
    c.read(viewedCentralProvider.notifier).state = null;
    repo.deliver(
        mirrorFramesTopic(central),
        encodeMirrorFrames(seq: 1, t0: t0, ticks: const [], events: [
          for (final id in ids)
            (
              kind: MirrorEventKind.configAnswer,
              mac: id,
              arg: MirrorOtaAnswer.started,
              text: null,
            )
        ]));
    for (final s in saves) {
      expect((await s).ok, isTrue);
    }
    await pumpEventQueue();
    expect(await own.recentAudit(), isEmpty);
  });

  // ── The screens on a phone ────────────────────────────────────────────────

  const sizes = {
    'phone upright': Size(390, 844),
    'phone on its side': Size(844, 390),
    'web': Size(1280, 800),
  };

  Future<ProviderContainer> open(
      WidgetTester tester, Size size, AccessLevel? level,
      {int tab = SystemConfigScreen.tabRules,
      bool tables = true,
      Widget? home}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = phone(level);
    deliverState();
    if (tables) deliverConfig(config);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: home ?? SystemConfigScreen(initialTab: tab)),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    return c;
  }

  Future<void> close(WidgetTester tester, ProviderContainer c) async {
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(const Duration(seconds: 30));
  }

  List<MirrorConfigCommand> asked() => [
        for (final m in repo.published)
          if (m.topic == mirrorUserCommandTopic(central, me))
            decodeMirrorConfigCommand(m.payload)!,
      ];

  for (final s in sizes.entries) {
    testWidgets('a Visualizador sees the rules and changes nothing — ${s.key}',
        (tester) async {
      final c = await open(tester, s.value, AccessLevel.level1);
      expect(tester.takeException(), isNull);
      expect(find.byKey(RuleCard.cardKey(3)), findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(RulesTab.keyBlocked),
              matching: find.textContaining('"Visualizador"')),
          findsOneWidget);
      final sw = tester.widget<Switch>(find.byKey(RuleCard.switchKey(3)));
      expect(sw.onChanged, isNull);

      tester
          .widget<InkWell>(find.descendant(
              of: find.byKey(RulesTab.viewKey(RulesView.fluxo)),
              matching: find.byType(InkWell)))
          .onTap!();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(RuleFlowCanvas.ruleKey(3)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, c);
    });

    testWidgets(
        'Fluxo 3D on a user\'s screen: the rules, then what really ran — '
        '${s.key}', (tester) async {
      final c = await open(tester, s.value, AccessLevel.level1);
      tester
          .widget<InkWell>(find.descendant(
              of: find.byKey(RulesTab.viewKey(RulesView.fluxo3d)),
              matching: find.byType(InkWell)))
          .onTap!();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(RuleMachineCanvas.ruleKey(3)), findsOneWidget);
      expect(
          find.byKey(RuleMachineCanvas.causeKey(3, detector)), findsOneWidget);
      expect(find.byKey(RuleMachineCanvas.outputKey(3, siren)), findsOneWidget);

      // The central reports, over MQTT, that the rule ran.
      deliverConfig(MirrorConfig(
        labels: config.labels,
        rules: config.rules,
        actions: config.actions,
        limits: config.limits,
        runs: [
          RuleRun(
              id: 10,
              at: DateTime.now(),
              ruleId: 3,
              what: SafrRuleEventWhat.fired,
              causeMac: detector,
              code: SafrEventCode.smokeAlarm,
              units: const [siren]),
        ],
      ));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('AO VIVO'), findsOneWidget);
      expect(find.text('Disparou'), findsOneWidget);
      // The siren said for itself that it sounds (its state, mirrored).
      expect(find.text('Tocando'), findsOneWidget);

      // Seeing the rule is for everyone; nothing was asked of the central.
      tester.widget<InkWell>(find.byKey(RuleMachineCanvas.ruleKey(3))).onTap!();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Voltar ao fluxo'), findsOneWidget);
      expect(asked(), isEmpty);
      expect(tester.takeException(), isNull);
      await close(tester, c);
    });

    testWidgets('a Visualizador sees the other tabs too — ${s.key}',
        (tester) async {
      for (final tab in [
        SystemConfigScreen.tabZones,
        SystemConfigScreen.tabActions,
        SystemConfigScreen.tabLimits,
      ]) {
        final c = await open(tester, s.value, AccessLevel.level1, tab: tab);
        expect(tester.takeException(), isNull, reason: 'tab $tab');
        if (tab == SystemConfigScreen.tabZones) {
          expect(
              tester
                  .widget<OutlinedButton>(
                      find.byKey(LabelsBody.keyNew, skipOffstage: false))
                  .onPressed,
              isNull);
        }
        expect(c.exists(appDatabaseProvider), isFalse,
            reason: 'nothing of the phone\'s own is read (tab $tab)');
        await close(tester, c);
      }
    });

    testWidgets(
        'an Administrador: the switch asks the central, no PIN — '
        '${s.key}', (tester) async {
      final c = await open(tester, s.value, AccessLevel.level4);
      expect(find.byKey(RulesTab.keyBlocked), findsNothing);
      await tester.ensureVisible(find.byKey(RuleCard.switchKey(3)));
      await tester.pump();
      await tester.tap(find.byKey(RuleCard.switchKey(3)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(EditorGate), findsNothing);
      final command = asked().single;
      final change = command.change as RuleChange;
      expect((change.value, change.was), (rule.copyWith(enabled: false), rule));
      expect(tester.takeException(), isNull);

      // The central refuses: its words, on the sheet.
      repo.deliver(
          mirrorFramesTopic(central),
          encodeMirrorFrames(
              seq: 1,
              t0: DateTime.now(),
              ticks: const [],
              events: [
                (
                  kind: MirrorEventKind.configAnswer,
                  mac: command.id,
                  arg: MirrorOtaAnswer.refused,
                  text: RemoteConfig.changedMeanwhile,
                )
              ]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining(RemoteConfig.changedMeanwhile), findsWidgets);
      expect(find.textContaining('cabo USB'), findsNothing);
      expect(tester.takeException(), isNull);
      await close(tester, c);
    });

    testWidgets('the "?" on a phone says the phone\'s own facts — ${s.key}',
        (tester) async {
      final c = await open(tester, s.value, AccessLevel.level4,
          home: const SystemConfigHelpScreen());
      expect(tester.takeException(), isNull);
      expect(find.text('Ao vivo pela internet'), findsOneWidget);
      expect(find.text('Edição liberada · Administrador'), findsOneWidget);
      expect(find.textContaining('PIN'), findsNothing);
      await close(tester, c);
    });
  }

  testWidgets('the limits: a viewer\'s fields are still, an admin\'s save goes',
      (tester) async {
    for (final level in [AccessLevel.level2, AccessLevel.level4]) {
      final c = await open(tester, const Size(1280, 800), level,
          tab: SystemConfigScreen.tabLimits);
      await tester.tap(find.byKey(SensorLimitsTab.zoneKey(1)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      final toggle = tester.widget<Switch>(find.byType(Switch).first);
      if (level == AccessLevel.level2) {
        expect(toggle.onChanged, isNull);
        expect(find.textContaining('"Operador"'), findsOneWidget);
      } else {
        toggle.onChanged!(false);
        await tester.pump();
        await tester.tap(find.byKey(SensorLimitsTab.keySave));
        await tester.pump(const Duration(milliseconds: 100));
        final change = asked().single.change as LimitChange;
        expect(change.target, const LimitTarget.zone(1));
        expect(change.value, warm.copyWith(tempOn: false));
        expect(change.was, warm);
        repo.deliver(
            mirrorFramesTopic(central),
            encodeMirrorFrames(
                seq: 1,
                t0: DateTime.now(),
                ticks: const [],
                events: [
                  (
                    kind: MirrorEventKind.configAnswer,
                    mac: asked().single.id,
                    arg: MirrorOtaAnswer.refused,
                    text: RemoteConfig.noLink,
                  )
                ]));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.textContaining(RemoteConfig.noLink), findsWidgets);
      }
      expect(c.exists(appDatabaseProvider), isFalse);
      await close(tester, c);
    }
  });

  testWidgets('not live: the tables stay to be read, nothing can be changed',
      (tester) async {
    final c = await open(tester, const Size(390, 844), AccessLevel.master);
    viewer.setCentralOnline(false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(RuleCard.cardKey(3)), findsOneWidget);
    expect(c.read(configEditBlockProvider), contains('sem conexão'));
    expect(tester.widget<Switch>(find.byKey(RuleCard.switchKey(3))).onChanged,
        isNull);
    viewer.setCentralOnline(true);
    deliverState(link: 'disconnected');
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.read(configEditBlockProvider), contains('sem a placa'));
    await close(tester, c);
  });

  testWidgets('an older central sends no tables: said, never an empty list',
      (tester) async {
    final c = await open(tester, const Size(390, 844), AccessLevel.level4,
        tab: SystemConfigScreen.tabZones, tables: false);
    expect(find.textContaining('Carregando a automação'), findsOneWidget);
    expect(find.byType(LabelsBody), findsNothing);
    expect(find.byType(ActionsTab), findsNothing);
    await tester.pump(const Duration(seconds: 9));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(configNeedsAppText), findsOneWidget);
    deliverConfig(config);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(LabelsBody), findsOneWidget);
    await close(tester, c);
  });

  test('a frame of a unit loses nothing of what the rules read', () async {
    final c = phone(AccessLevel.level4);
    addTearDown(c.dispose);
    deliverState();
    await pumpEventQueue();
    repo.deliver(
        mirrorFramesTopic(central),
        encodeMirrorFrames(seq: 1, t0: t0, ticks: [
          (
            offsetMs: 0,
            tick: const SafrTrafficTick(
              mac: detector,
              direction: SafrTrafficDirection.uplink,
              severity: 0,
            )
          ),
        ]));
    await pumpEventQueue();
    final n = viewer.state.nodes.firstWhere((n) => n.mac == detector);
    expect((n.caps, n.limitWarnings, n.zoneId),
        (units[1].caps, safrLimitWarnTempHigh, 1));
  });
}

/// The board: takes what it is told, as [answer] says.
class _Board extends SafrDownlink {
  _Board(super.ref);
  final sent = <(String, Object)>[];
  var answer = const LifecycleResult(true, SafrAckDetail.none);

  Future<LifecycleResult> _take(String what, Object value) async {
    sent.add((what, value));
    return answer;
  }

  @override
  Future<LifecycleResult> sendSetRule(SafrRule rule) => _take('rule', rule);
  @override
  Future<LifecycleResult> sendDelRule(int ruleId) => _take('del_rule', ruleId);
  @override
  Future<LifecycleResult> sendSetAction(SafrAction action) =>
      _take('action', action);
  @override
  Future<LifecycleResult> sendDelAction(int actionId) =>
      _take('del_action', actionId);
  @override
  Future<LifecycleResult> sendSetLimit(SafrLimit limit) =>
      _take('limit', limit);
  @override
  Future<LifecycleResult> sendDelLimit({int? zoneId, String? mac}) =>
      _take('del_limit', zoneId ?? mac!);
  @override
  Future<LifecycleResult> sendSetLabel(
          SafrLabelKind kind, int id, String name) =>
      _take('label', name);
  @override
  Future<LifecycleResult> sendDelLabel(SafrLabelKind kind, int id) =>
      _take('del_label', id);
  @override
  Future<LifecycleResult> sendSetDeviceIds(
          String mac, int zoneId, int addressId) =>
      _take('place', (mac, zoneId, addressId));

  @override
  Future<void> sendGetRules({int page = 0}) async {}
  @override
  Future<void> sendGetActions({int page = 0}) async {}
  @override
  Future<void> sendGetLimits({int page = 0}) async {}
  @override
  Future<void> sendGetDeviceTable({int page = 0}) async {}
}

/// The central's list of users, read and complete.
class _Relations extends CentralAccessRelationsNotifier {
  _Relations(super.ref, List<AccessRelation> relations) {
    state = relations;
  }
}

/// The user's saved centrals, without the backend.
class _Saved extends SavedCentralsNotifier {
  _Saved(super.ref, List<SavedCentral> centrals) {
    state = centrals;
  }
}
