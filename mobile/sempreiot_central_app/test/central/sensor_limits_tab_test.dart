import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
import 'package:sempreiot_central_app/features/central/application/cause_rules_provider.dart';
import 'package:sempreiot_central_app/features/central/application/central_mirror_viewer.dart';
import 'package:sempreiot_central_app/features/central/application/credentials_admin_provider.dart';
import 'package:sempreiot_central_app/features/central/application/device_labels_provider.dart';
import 'package:sempreiot_central_app/features/central/application/ota_push_report.dart';
import 'package:sempreiot_central_app/features/central/application/ota_push_state.dart';
import 'package:sempreiot_central_app/features/central/application/safr_downlink_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_traffic_provider.dart';
import 'package:sempreiot_central_app/features/central/application/sensor_limits_provider.dart';
import 'package:sempreiot_central_app/features/central/application/serial_link_provider.dart';
import 'package:sempreiot_central_app/features/central/application/topology_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/limits/sensor_limits.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/cause_rules.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';
import 'package:sempreiot_central_app/features/central/presentation/screens/system_config_screen.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/device_menu.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/limit_send_sheet.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/sensor_limit_widgets.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/sensor_limits_tab.dart';

/// "Automação" → "Limites dos sensores" (phase 4 brief §9.4,
/// protocol §15): laid out in both orientations at phone and tablet sizes,
/// "Salvar na Central" sends SET_LIMIT, and the status line follows what
/// came back — never ahead of it.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const board = '7C:4F:AD:AE:85:90';
  const rack = '5A:46:52:00:00:0A';
  const siren = '5A:46:52:00:00:0B';
  const loose = '5A:46:52:00:00:0C';

  TopologyNode node(String mac, String name,
          {int? caps, int zone = 1, int flags = 0x01, int layer = 2}) =>
      TopologyNode(
        mac: mac,
        role: SafrNodeRole.node,
        layer: layer,
        parentMac: board,
        rssi: -60,
        batteryPct: null,
        online: true,
        lastSeenAt: DateTime.now().toUtc(),
        alarmLatched: false,
        name: name,
        zoneId: zone,
        boardState: SafrDeviceState.online,
        boardFlags: flags,
        caps: caps,
        tempTenths:
            caps == null || caps & SafrCaps.temperature == 0 ? null : 251,
        humidityPct: caps == null || caps & SafrCaps.humidity == 0 ? null : 64,
        readingAt: DateTime.now().toUtc(),
        limitWarnings: mac == rack ? 0x05 : 0,
        productCode: 0x02FF,
      );

  final mesh = [
    node(rack, 'Detector — rack 2',
        caps: SafrCaps.temperature | SafrCaps.humidity),
    node(siren, 'Sirene — corredor', caps: SafrCaps.sounder),
    node(loose, 'Detector — depósito', caps: SafrCaps.temperature, zone: 0),
  ];

  const sizes = <String, Size>{
    'tablet landscape': Size(1280, 800),
    'tablet portrait': Size(800, 1280),
    'phone portrait': Size(360, 640),
    'phone landscape': Size(640, 360),
  };

  late StateProvider<LimitTable> table;
  late StateProvider<List<TopologyNode>> topo;
  late _FakeDownlink link;

  Future<void> pump(WidgetTester tester, Size size,
      {int tab = SystemConfigScreen.tabLimits,
      Widget? home,
      List<TopologyNode>? nodes,
      bool phone = false}) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    table = StateProvider<LimitTable>((_) => const LimitTable(rev: 1));
    topo = StateProvider<List<TopologyNode>>((_) => nodes ?? mesh);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          topologyProvider.overrideWith((ref) => ref.watch(topo)),
          labelIndexProvider.overrideWithValue(const LabelIndex({
            (1, 1): 'Sala de servidores',
            (1, 2): 'Zona A — Térreo',
          })),
          limitTableProvider.overrideWith((ref) => ref.watch(table)),
          // The tabs between this one and Zonas are built on the way there:
          // their tables are not this test's (no database stream left open).
          ruleTableProvider.overrideWith((ref) => const RuleTable(rev: 1)),
          actionTableProvider.overrideWith((ref) => const ActionTable(rev: 1)),
          serialLinkProvider.overrideWith((ref) => _ConnectedLink()),
          safrDownlinkProvider.overrideWith((ref) => link = _FakeDownlink(ref)),
          safrTrafficProvider.overrideWithValue(SafrTrafficBus()),
          otaPushViewProvider.overrideWithValue(const OtaPushState()),
          // Editing already unlocked: the PIN screen has its own tests.
          configEditorRoleProvider.overrideWith((ref) => EditorRole.admin),
          // A user's phone looking at a central.
          if (phone) mirrorViewOnlyProvider.overrideWithValue(true),
        ],
        child: MaterialApp(home: home ?? SystemConfigScreen(initialTab: tab)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (home != null) return;
    // This test's fake downlink.
    ProviderScope.containerOf(tester.element(find.byType(SystemConfigScreen)))
        .read(safrDownlinkProvider);
  }

  /// Ends a test that left a unit's chart open: its database stream closes
  /// on a timer, which must run before the test's own checks.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  }

  Future<void> reveal(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// A zone or a unit opens on its own screen.
  Future<void> open(WidgetTester tester, Finder f) async {
    await reveal(tester, f);
    await tester.tap(f);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> back(WidgetTester tester) async {
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  for (final s in sizes.entries) {
    testWidgets('laid out without overflow — ${s.key}', (tester) async {
      await pump(tester, s.value);
      expect(tester.takeException(), isNull);
      expect(find.text('Automação'), findsOneWidget);
      expect(find.text('Sala de servidores'), findsWidgets);
      // The tab is the list only: no editor until a zone or a unit is open.
      expect(find.byKey(SensorLimitsTab.keySave), findsNothing);
      await open(tester, find.byKey(SensorLimitsTab.zoneKey(1)));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('fixo pela norma'), findsOneWidget);
      expect(find.byKey(SensorLimitsTab.keySave), findsOneWidget);
      // Salvar stands above the readings: beside the limits.
      expect(
          tester.getTopLeft(find.byKey(SensorLimitsTab.keySave)).dy,
          lessThan(tester
              .getTopLeft(find.byKey(SensorLimitsTab.zoneReadingKey(rack)))
              .dy));

      // The zone shows each of its units that measure, never one chart.
      expect(find.byKey(SensorLimitsTab.zoneReadingKey(rack)), findsOneWidget);
      expect(find.byKey(SensorLimitsTab.zoneReadingKey(siren)), findsNothing);
      expect(find.textContaining('Leituras de '), findsNothing);

      // A unit that takes limits, and one that does not.
      await back(tester);
      await open(tester, find.byKey(SensorLimitsTab.unitKey(rack)));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Usa o padrão de Sala de servidores'),
          findsOneWidget);
      // No extra step: its fields are there to change at once.
      expect(find.byKey(SensorLimitsTab.keyBack), findsNothing);

      await back(tester);
      await open(tester, find.byKey(SensorLimitsTab.unitKey(siren)));
      expect(find.textContaining('não recebe limites'), findsWidgets);
      expect(tester.takeException(), isNull);
      await back(tester);

      // The Zonas tab lays out too.
      // Four tabs scroll on a phone: bring the first one back into view.
      await reveal(tester, find.text('Zonas').first);
      await tester.tap(find.text('Zonas').first);
      // Zonas draws the devices' models, which never stop moving: fixed
      // waits, not "until nothing moves".
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.text('Nova zona'), findsOneWidget);

      // "Escolher dispositivos" lists every device with its tick, in the
      // zone's own box.
      expect(find.byType(Checkbox), findsNothing);
      // The counters stand above the list: on a phone on its side the first
      // zone is built, but below the fold.
      final pick = find.byTooltip('Escolher dispositivos', skipOffstage: false);
      await reveal(tester, pick.first);
      await tester.tap(pick.first);
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.byType(Checkbox), findsWidgets);
    });
  }

  testWidgets('Salvar sends SET_LIMIT; the status follows what came back',
      (tester) async {
    await pump(tester, const Size(1280, 800));
    await open(tester, find.byKey(SensorLimitsTab.zoneKey(1)));
    final save = find.byKey(SensorLimitsTab.keySave);
    // Nothing typed: nothing to save.
    expect(tester.widget<ButtonStyleButton>(save).onPressed, isNull);

    await tester.tap(find.byType(Switch).first); // temperature on
    await tester.pump();
    await reveal(tester, save);
    await tester.tap(save);
    await tester.pump(const Duration(milliseconds: 20));
    expect(link.sent, [
      SafrLimit.zone(1, const SafrLimitValues.off().copyWith(tempOn: true))
    ]);
    String status() =>
        tester.widget<Text>(find.byKey(LimitStatusLine.keyText)).data!;
    expect(status(), 'Enviando à Central…');

    // The Central's table holds it: confirmed by the Central, and the one
    // detector of the zone is still to take it.
    final container = ProviderScope.containerOf(tester.element(save));
    container.read(table.notifier).state = LimitTable(
      rev: 2,
      zones: {1: link.sent.single.values},
    );
    await tester.pump(const Duration(milliseconds: 20));
    expect(
        status(), 'Confirmado pela Central · enviando aos detectores (0 de 1)');
    expect(tester.widget<ButtonStyleButton>(save).onPressed, isNull);
    // Never the green check before the units said so.
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    // The Central never raised that detector's "waiting" flag: it holds
    // these limits already — the line does not wait for ever.
    await tester.pump(LimitSaveController.unitsSettle);
    await tester.pump(const Duration(milliseconds: 50));
    expect(status(), startsWith('Confirmado pela Central e pelo detector'));
  });

  group('the sheet that follows a save', () {
    const waiting = 0x21; // PENDING_LIMITS raised by the Central
    const leafMac = '5A:46:52:00:00:0D';
    TopologyNode leaf({required bool pending}) => TopologyNode(
          mac: leafMac,
          role: SafrNodeRole.leaf,
          layer: 3,
          parentMac: rack,
          rssi: -60,
          batteryPct: 90,
          online: true,
          lastSeenAt: DateTime.now().toUtc(),
          alarmLatched: false,
          name: 'Detector — porta',
          zoneId: 1,
          boardState: SafrDeviceState.online,
          boardFlags: pending ? waiting : 0x01,
          caps: SafrCaps.temperature | SafrCaps.humidity,
          productCode: 0x02FF,
        );
    List<TopologyNode> zone({required bool rackPending, bool? leafPending}) => [
          node(rack, 'Detector — rack 2',
              caps: SafrCaps.temperature | SafrCaps.humidity,
              flags: rackPending ? waiting : 0x01),
          ...mesh.skip(1),
          if (leafPending != null) leaf(pending: leafPending),
        ];

    Future<ProviderContainer> saveZone(WidgetTester tester) async {
      await open(tester, find.byKey(SensorLimitsTab.zoneKey(1)));
      final save = find.byKey(SensorLimitsTab.keySave);
      final container = ProviderScope.containerOf(tester.element(save));
      await tester.tap(find.byType(Switch).first);
      await tester.pump();
      await reveal(tester, save);
      await tester.tap(save);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      return container;
    }

    Future<void> tableBack(WidgetTester tester, ProviderContainer c) async {
      c.read(table.notifier).state = LimitTable(
        rev: (c.read(table).rev ?? 0) + 1,
        zones: {1: link.sent.last.values},
      );
      await tester.pump(const Duration(milliseconds: 20));
    }

    void confirms(ProviderContainer c, String mac, List<TopologyNode> now) {
      c.read(topo.notifier).state = now;
      c.read(limitSaveProvider.notifier).pendingLimitsChanged(mac, false);
    }

    IconData mark(WidgetTester tester, String mac) => tester
        .widget<Icon>(find.descendant(
            of: find.byKey(LimitSendSheet.unitKey(mac)),
            matching: find.byWidgetPredicate((w) =>
                w is Icon &&
                (w.icon == Icons.schedule_rounded ||
                    w.icon == Icons.done_rounded ||
                    w.icon == Icons.done_all_rounded ||
                    w.icon == Icons.error_rounded))))
        .icon!;
    String headline(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(LimitSendSheet.keyStatus)).data!;

    testWidgets(
        'one check when the Central sends, two when the unit confirms; '
        'all confirmed: it closes and says so', (tester) async {
      await pump(tester, const Size(1280, 800), nodes: zone(rackPending: true));
      final c = await saveZone(tester);
      // Only the unit that takes limits is listed — never the siren.
      expect(find.byKey(LimitSendSheet.unitKey(rack)), findsOneWidget);
      expect(find.byKey(LimitSendSheet.unitKey(siren)), findsNothing);
      expect(headline(tester), 'Enviando à Central…');
      expect(mark(tester, rack), Icons.schedule_rounded);

      await tableBack(tester, c);
      expect(mark(tester, rack), Icons.done_rounded);
      expect(headline(tester), contains('0 de 1 dispositivo confirmou'));
      // Its flag is still raised: nothing is assumed after the settle time.
      await tester.pump(LimitSaveController.unitsSettle);
      await tester.pump(const Duration(milliseconds: 20));
      expect(mark(tester, rack), Icons.done_rounded);
      expect(find.byKey(LimitSendSheet.keyRetry), findsNothing);

      confirms(c, rack, zone(rackPending: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LimitSendSheet), findsNothing);
      expect(find.text('Limites confirmados pela Central e pelo dispositivo.'),
          findsOneWidget);
    });

    String row(WidgetTester tester, String mac) =>
        tester.widget<Text>(find.byKey(LimitSendSheet.unitTextKey(mac))).data!;
    Future<void> wait(WidgetTester tester, Duration d) async {
      await tester.pump(d);
      await tester.pump(const Duration(milliseconds: 20));
    }

    testWidgets(
        'no confirmation: the tablet tries again by itself and says which '
        'attempt; all of them unanswered: timed out, with "Tentar de novo"',
        (tester) async {
      await pump(tester, const Size(1280, 800), nodes: zone(rackPending: true));
      final c = await saveZone(tester);
      await tableBack(tester, c);
      expect(row(tester, rack), contains('tentativa 1 de 4'));
      expect(row(tester, rack), contains('nova tentativa em 10 s'));
      expect(link.sent, hasLength(1));

      await wait(tester, const Duration(seconds: 4));
      expect(row(tester, rack), contains('nova tentativa em 6 s'));
      expect(link.sent, hasLength(1));

      // Every 10 s the same save goes again, by itself.
      await wait(tester, const Duration(seconds: 6));
      expect(link.sent, hasLength(2));
      expect(link.sent.last, link.sent.first);
      expect(row(tester, rack), contains('tentativa 2 de 4'));
      await wait(tester, limitMainsAttemptEvery);
      expect(row(tester, rack), contains('tentativa 3 de 4'));
      await wait(tester, limitMainsAttemptEvery);
      expect(link.sent, hasLength(4));
      expect(row(tester, rack), contains('tentativa 4 de 4'));
      expect(mark(tester, rack), Icons.done_rounded);
      expect(find.byKey(LimitSendSheet.keyRetry), findsNothing);

      // The fourth went unanswered too: timed out, nothing more is sent.
      await wait(tester, limitMainsAttemptEvery);
      expect(mark(tester, rack), Icons.error_rounded);
      expect(row(tester, rack), contains('tempo esgotado'));
      expect(headline(tester), contains('1 dispositivo não confirmou'));
      await wait(tester, const Duration(seconds: 30));
      expect(link.sent, hasLength(4));

      // "Tentar de novo": the attempts start over, the first one now.
      await tester.tap(find.byKey(LimitSendSheet.keyRetry));
      await tester.pump(const Duration(milliseconds: 20));
      expect(link.sent, hasLength(5));
      expect(row(tester, rack), contains('tentativa 1 de 4'));
      expect(mark(tester, rack), Icons.done_rounded);
      expect(find.byKey(LimitSendSheet.keyRetry), findsNothing);

      confirms(c, rack, zone(rackPending: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LimitSendSheet), findsNothing);
      expect(find.text('Limites confirmados pela Central e pelo dispositivo.'),
          findsOneWidget);
    });

    testWidgets('a unit that confirms is not tried again', (tester) async {
      await pump(tester, const Size(1280, 800),
          nodes: zone(rackPending: true, leafPending: true));
      final c = await saveZone(tester);
      await tableBack(tester, c);
      confirms(c, rack, zone(rackPending: false, leafPending: true));
      await wait(tester, const Duration(seconds: 35));
      // The mains unit answered: no 10 s attempts for it.
      expect(link.sent, hasLength(1));
      expect(mark(tester, rack), Icons.done_all_rounded);
      // The attempt for the battery unit makes the Central send to the
      // mains unit again: it keeps its two checks all the same.
      c.read(topo.notifier).state = zone(rackPending: true, leafPending: true);
      c.read(limitSaveProvider.notifier).pendingLimitsChanged(rack, true);
      await tester.pump(const Duration(milliseconds: 20));
      expect(mark(tester, rack), Icons.done_all_rounded);
    });

    testWidgets('a battery unit: one attempt per wake, three wakes',
        (tester) async {
      await pump(tester, const Size(1280, 800),
          nodes: zone(rackPending: true, leafPending: true));
      final c = await saveZone(tester);
      await tableBack(tester, c);
      expect(headline(tester), contains('Dispositivo Bateria'));
      confirms(c, rack, zone(rackPending: false, leafPending: true));
      await tester.pump(const Duration(milliseconds: 20));
      expect(row(tester, leafMac), contains('tentativa 1 de 3'));
      expect(row(tester, leafMac), contains('aguardando acordar'));

      await wait(tester, limitBatteryAttemptEvery);
      expect(link.sent, hasLength(2));
      expect(row(tester, leafMac), contains('tentativa 2 de 3'));
      await wait(tester, limitBatteryAttemptEvery);
      expect(link.sent, hasLength(3));
      expect(row(tester, leafMac), contains('tentativa 3 de 3'));
      expect(mark(tester, leafMac), Icons.done_rounded);
      expect(find.byKey(LimitSendSheet.keyRetry), findsNothing);

      await wait(tester, limitBatteryAttemptEvery);
      expect(mark(tester, leafMac), Icons.error_rounded);
      expect(find.byKey(LimitSendSheet.keyRetry), findsOneWidget);
      expect(link.sent, hasLength(3));
      // It woke late and took them: confirmed all the same, and it closes.
      confirms(c, leafMac, zone(rackPending: false, leafPending: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LimitSendSheet), findsNothing);
      expect(
          find.text('Limites confirmados pela Central e pelos 2 dispositivos.'),
          findsOneWidget);
    });

    testWidgets('closed by hand: nothing stops, the status line goes on',
        (tester) async {
      await pump(tester, const Size(1280, 800), nodes: zone(rackPending: true));
      final c = await saveZone(tester);
      await tableBack(tester, c);
      await tester.tap(find.byTooltip('Fechar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LimitSendSheet), findsNothing);
      String status() =>
          tester.widget<Text>(find.byKey(LimitStatusLine.keyText)).data!;
      expect(status(), contains('enviando aos detectores (0 de 1)'));
      confirms(c, rack, zone(rackPending: false));
      await tester.pump(const Duration(milliseconds: 20));
      expect(status(), startsWith('Confirmado pela Central e pelo detector'));
    });

    Future<void> openStatus(WidgetTester tester) async {
      await reveal(tester, find.byType(LimitStatusLine));
      await tester.tap(find.byType(LimitStatusLine));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    String central(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(LimitSendSheet.keyCentralText)).data!;

    testWidgets('the Central has its row: it confirms first', (tester) async {
      await pump(tester, const Size(1280, 800), nodes: zone(rackPending: true));
      final c = await saveZone(tester);
      expect(central(tester), isNot(contains('confirmou')));
      await tableBack(tester, c);
      expect(central(tester), 'a Central confirmou');
    });

    testWidgets(
        'the status line opens the sheet: a save of now is followed on, and '
        'closes it; confirmed already, it stays to be read', (tester) async {
      await pump(tester, const Size(1280, 800), nodes: zone(rackPending: true));
      final c = await saveZone(tester);
      await tableBack(tester, c);
      await tester.tap(find.byTooltip('Fechar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await openStatus(tester);
      expect(central(tester), 'a Central confirmou');
      expect(mark(tester, rack), Icons.done_rounded);
      confirms(c, rack, zone(rackPending: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(LimitSendSheet), findsNothing);

      await openStatus(tester);
      expect(mark(tester, rack), Icons.done_all_rounded);
      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(LimitSendSheet), findsOneWidget);
    });

    testWidgets('no save of this session: what the devices say, nothing sent',
        (tester) async {
      await pump(tester, const Size(1280, 800),
          nodes: zone(rackPending: false, leafPending: true));
      await open(tester, find.byKey(SensorLimitsTab.zoneKey(1)));
      final c = ProviderScope.containerOf(
          tester.element(find.byKey(SensorLimitsTab.keySave)));
      c.read(table.notifier).state = LimitTable(rev: 2, zones: {
        1: const SafrLimitValues.off().copyWith(tempOn: true),
      });
      await tester.pump(const Duration(milliseconds: 20));
      await openStatus(tester);
      expect(mark(tester, rack), Icons.done_all_rounded);
      expect(mark(tester, leafMac), Icons.done_rounded);
      await wait(tester, const Duration(minutes: 5));
      expect(link.sent, isEmpty);
      expect(mark(tester, leafMac), Icons.done_rounded);
      expect(find.byKey(LimitSendSheet.keyRetry), findsNothing);
    });

    for (final s in sizes.entries) {
      testWidgets('laid out without overflow — ${s.key}', (tester) async {
        await pump(tester, s.value,
            nodes: zone(rackPending: true, leafPending: true));
        final c = await saveZone(tester);
        expect(tester.takeException(), isNull);
        await tableBack(tester, c);
        // While the attempts run (the longest row text), and timed out.
        await tester.pump(const Duration(seconds: 3));
        expect(tester.takeException(), isNull);
        await tester.pump(limitBatteryAttemptEvery * limitBatteryAttempts);
        await tester.pump(const Duration(milliseconds: 20));
        expect(tester.takeException(), isNull);
        expect(find.byKey(LimitSendSheet.keyRetry), findsOneWidget);
      });
    }
  });

  testWidgets(
      'the table never comes back: asked again, then said — Salvar free',
      (tester) async {
    await pump(tester, const Size(1280, 800));
    await open(tester, find.byKey(SensorLimitsTab.zoneKey(1)));
    final save = find.byKey(SensorLimitsTab.keySave);
    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    await tester.tap(save);
    await tester.pump(const Duration(milliseconds: 20));
    String status() =>
        tester.widget<Text>(find.byKey(LimitStatusLine.keyText)).data!;
    expect(status(), 'Enviando à Central…');
    for (var i = 0; i < LimitSaveController.tableAsks; i++) {
      await tester.pump(LimitSaveController.tableAskEvery);
    }
    expect(link.asked, LimitSaveController.tableAsks);
    expect(status(), 'Enviando à Central…');
    await tester.pump(LimitSaveController.tableAskEvery);
    await tester.pump(const Duration(milliseconds: 20));
    expect(status(), contains('não devolveu a tabela'));
    expect(tester.widget<ButtonStyleButton>(save).onPressed, isNotNull);
  });

  testWidgets('a zone lists its units; a tap opens that unit', (tester) async {
    await pump(tester, const Size(1280, 800));
    await open(tester, find.byKey(SensorLimitsTab.zoneKey(1)));
    final row = find.byKey(SensorLimitsTab.zoneReadingKey(rack));
    await reveal(tester, row);
    await tester.tap(row);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Usa o padrão de Sala de servidores'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('a unit gets its own limits only through Salvar', (tester) async {
    await pump(tester, const Size(1280, 800));
    await tester.tap(find.byKey(SensorLimitsTab.zoneToggleKey(1)));
    await tester.pump(const Duration(milliseconds: 20));
    await open(tester, find.byKey(SensorLimitsTab.unitKey(rack)));
    // Changing a value is what gives the unit its own limits.
    await tester.tap(find.byType(Switch).first);
    await tester.pump(const Duration(milliseconds: 20));
    expect(link.sent, isEmpty);
    expect(find.byKey(SensorLimitsTab.keyBack), findsOneWidget);
    expect(find.textContaining('Limites próprios'), findsOneWidget);
    // Back before saving: only the draft goes.
    await tester.tap(find.byKey(SensorLimitsTab.keyBack));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.byKey(SensorLimitsTab.keyBack), findsNothing);
    expect(find.textContaining('Usa o padrão de'), findsOneWidget);
    expect(link.deleted, isEmpty);
    await close(tester);
  });

  group('the unit\'s menu: "Limites dos sensores"', () {
    const button = ValueKey('device-menu-limits');
    // A screen with one thing to tap: it opens the menu of [mac].
    Widget opener(String mac) => Scaffold(
          body: Center(
            child: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showDeviceMenuFor(context, ref, mac),
                child: const Text('abrir'),
              ),
            ),
          ),
        );
    Future<void> menu(WidgetTester tester) async {
      await tester.tap(find.text('abrir'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> limits(WidgetTester tester) async {
      await tester.scrollUntilVisible(find.byKey(button), 60,
          scrollable: find.byType(Scrollable).last);
      await tester.tap(find.byKey(button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    void hold(WidgetTester tester, LimitTable t) =>
        ProviderScope.containerOf(tester.element(find.text('abrir')))
            .read(table.notifier)
            .state = t;

    const warm = SafrLimitValues(
        tempOn: true, tMinTenths: 180, tMaxTenths: 300, hMin: 20, hMax: 70);

    for (final s in sizes.entries) {
      testWidgets('the zone\'s default is what applies: it opens — ${s.key}',
          (tester) async {
        await pump(tester, s.value, home: opener(rack));
        hold(tester, const LimitTable(rev: 2, zones: {1: warm}));
        await menu(tester);
        expect(tester.takeException(), isNull);
        await limits(tester);
        expect(tester.takeException(), isNull);
        expect(find.byKey(SensorLimitsTab.keyEditor), findsOneWidget);
        expect(find.text('Sala de servidores'), findsWidgets);
        expect(find.textContaining('Padrão da zona'), findsOneWidget);
        await close(tester);
      });
    }

    testWidgets('limits of its own are what applies: the unit opens',
        (tester) async {
      await pump(tester, const Size(800, 1280), home: opener(rack));
      hold(tester,
          const LimitTable(rev: 2, zones: {1: warm}, units: {rack: warm}));
      await menu(tester);
      await limits(tester);
      expect(find.textContaining('Limites próprios'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('nothing applies yet: the unit opens, to give it limits',
        (tester) async {
      await pump(tester, const Size(800, 1280), home: opener(rack));
      await menu(tester);
      await limits(tester);
      expect(find.textContaining('Usa o padrão de Sala de servidores'),
          findsOneWidget);
      await close(tester);
    });

    testWidgets(
        'not for a unit that takes no limits; on a phone, once the central '
        'sent its table', (tester) async {
      await pump(tester, const Size(800, 1280), home: opener(siren));
      await menu(tester);
      expect(find.text('Abrir dispositivo'), findsOneWidget);
      expect(find.byKey(button), findsNothing);
      await close(tester);

      await pump(tester, const Size(800, 1280),
          home: opener(rack), phone: true);
      hold(tester, const LimitTable.unknown());
      await menu(tester);
      expect(find.text('Abrir dispositivo'), findsOneWidget);
      expect(find.byKey(button), findsNothing);
      hold(tester, const LimitTable(rev: 2, zones: {1: warm}));
      await tester.pump();
      expect(find.byKey(button), findsOneWidget);
      await close(tester);
    });
  });
}

class _ConnectedLink extends StateNotifier<SerialLinkStatus>
    implements SerialLinkNotifier {
  _ConnectedLink() : super(SerialLinkStatus.connected);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDownlink extends SafrDownlink {
  _FakeDownlink(super.ref);

  final sent = <SafrLimit>[];
  final deleted = <String?>[];

  @override
  Future<LifecycleResult> sendSetLimit(SafrLimit limit) async {
    sent.add(limit);
    return const LifecycleResult(true, SafrAckDetail.none);
  }

  @override
  Future<LifecycleResult> sendDelLimit({int? zoneId, String? mac}) async {
    deleted.add(mac);
    return const LifecycleResult(true, SafrAckDetail.none);
  }

  @override
  Future<void> sendGetLimits({int page = 0}) async => asked++;
  int asked = 0;
}
