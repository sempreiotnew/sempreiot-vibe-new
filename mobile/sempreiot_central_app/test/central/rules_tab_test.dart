import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
import 'package:sempreiot_central_app/features/central/application/cause_rules_provider.dart';
import 'package:sempreiot_central_app/features/central/application/central_mirror_codec.dart';
import 'package:sempreiot_central_app/features/central/application/credentials_admin_provider.dart';
import 'package:sempreiot_central_app/features/central/application/device_labels_provider.dart';
import 'package:sempreiot_central_app/features/central/application/ota_push_report.dart';
import 'package:sempreiot_central_app/features/central/application/ota_push_state.dart';
import 'package:sempreiot_central_app/features/central/application/rule_live_provider.dart';
import 'package:sempreiot_central_app/features/central/application/rules_view_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_downlink_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_traffic_provider.dart';
import 'package:sempreiot_central_app/features/central/application/sensor_limits_provider.dart';
import 'package:sempreiot_central_app/features/central/application/serial_link_provider.dart';
import 'package:sempreiot_central_app/features/central/application/topology_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/limits/sensor_limits.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/cause_rules.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/rule_runs.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';
import 'package:sempreiot_central_app/features/central/presentation/screens/events_screen.dart';
import 'package:sempreiot_central_app/features/central/presentation/screens/labels_screen.dart';
import 'package:sempreiot_central_app/features/central/presentation/screens/system_config_help_screen.dart';
import 'package:sempreiot_central_app/features/central/presentation/screens/system_config_screen.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/actions_tab.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/editor_gate.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/network_3d/device_model_sprites.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_editor.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_flow.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_flow_motion.dart';
import 'package:sempreiot_central_app/features/central/domain/led/led_language.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/device_avatar.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_machine_layout.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_machine_painter.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_machine.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_views.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rule_widgets.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/rules_tab.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/sensor_limits_tab.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/table_send_sheet.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/vinculos_sheet.dart';

/// "Automação" → "O que acontece" and "Ações" (phase 4 brief
/// §9.4, §9.13; protocol §14): laid out in both orientations at phone and
/// tablet sizes with a realistic installation, "Salvar na Central" sends
/// SET_RULE / SET_ACTION and the status follows what came back — never
/// ahead of it —, the switch sends at once, an action in use cannot be
/// deleted, and "Testar sem som" sends IDENTIFY and nothing else.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const board = '7C:4F:AD:AE:85:90';
  String mac(int n) =>
      '5A:46:52:00:00:${n.toRadixString(16).padLeft(2, '0').toUpperCase()}';

  const detector = SafrCaps.smoke | SafrCaps.temperature | SafrCaps.humidity;
  TopologyNode node(int n, String name,
          {required int? caps,
          int zone = 0,
          int product = 0x02FF,
          int? sounder,
          int warnings = 0,
          SafrEventCode? alarm,
          bool retired = false}) =>
      TopologyNode(
        mac: mac(n),
        role: SafrNodeRole.node,
        layer: 2,
        parentMac: board,
        rssi: -60,
        batteryPct: null,
        online: true,
        lastSeenAt: DateTime.now().toUtc(),
        alarmLatched: alarm != null,
        alarmCode: alarm,
        name: name,
        zoneId: zone,
        boardState: retired ? SafrDeviceState.retired : SafrDeviceState.online,
        boardFlags: 0x01,
        caps: caps,
        productCode: product,
        sounderMode: sounder,
        limitWarnings: warnings,
      );

  // Three zones, three detectors, seven sirens (one sounding, one with a
  // long name, one with no zone) and a retired siren.
  final mesh = [
    node(1, 'Detector — recepção', caps: detector, zone: 1),
    node(2, 'Detector — rack 2',
        caps: detector, zone: 3, warnings: safrLimitWarnTempHigh),
    node(3, 'Detector — garagem', caps: detector),
    node(4, 'Sirene — corredor térreo',
        caps: SafrCaps.sounder, zone: 1, product: 0x0201),
    node(5, 'Sirene — portaria',
        caps: SafrCaps.sounder, zone: 1, product: 0x0201),
    node(6, 'Sirene — 1º andar',
        caps: SafrCaps.sounder, zone: 2, product: 0x0201),
    node(7, 'Sirene — sala de servidores, ao lado do nobreak do rack',
        caps: SafrCaps.sounder, zone: 3, product: 0x0201, sounder: 2),
    node(8, 'Sirene — garagem', caps: SafrCaps.sounder, product: 0x0201),
    node(9, 'Sirene — escada',
        caps: SafrCaps.sounder, zone: 2, product: 0x0201),
    node(10, 'Sirene — depósito',
        caps: SafrCaps.sounder, zone: 2, product: 0x0201),
    node(11, 'Sirene — antiga',
        caps: SafrCaps.sounder, zone: 1, product: 0x0201, retired: true),
  ];

  const srv = SafrAction(
      id: 16, mode: 2, durationS: 120, name: 'Aviso sala de servidores');
  const beep =
      SafrAction(id: 17, mode: 3, durationS: 10, name: 'Bipe de teste');

  SafrRule fireZone(int id, int zone, {bool enabled = true}) => SafrRule(
        id: id,
        enabled: enabled,
        causeEvent: SafrRuleCause.fire,
        cause: SafrSelector.zone(zone),
        actionId: safrActionEvacuateId,
        effects: [SafrSelector.zone(zone)],
      );
  final conditioned = SafrRule(
    id: 4,
    causeEvent: SafrRuleCause.limit,
    causeMask: safrRuleMaskAny,
    cause: const SafrSelector.zone(3),
    actionId: 16,
    duration: SafrRuleDuration.whileCause,
    effects: const [SafrSelector.zone(3)],
    conditions: [
      const SafrTimeCondition(fromMin: 1080, toMin: 480),
      SafrReadingCondition(
          mac: mac(2), humidity: false, above: true, value: 300),
    ],
  );
  final direct = SafrRule(
    id: 5,
    causeEvent: SafrRuleCause.fire,
    cause: SafrSelector.unit(mac(3)),
    actionId: safrActionEvacuateId,
    effects: [SafrSelector.unit(mac(8))],
  );
  // Names a zone that was deleted and a retired siren: a fault to show.
  final faulty = SafrRule(
    id: 6,
    causeEvent: SafrRuleCause.fire,
    cause: const SafrSelector.zone(9),
    actionId: safrActionAlertId,
    effects: [SafrSelector.unit(mac(11))],
  );
  final rules = [
    fireZone(1, 1),
    fireZone(2, 2),
    fireZone(3, 3, enabled: false),
    conditioned,
    direct,
    faulty,
  ];

  const sizes = <String, Size>{
    'tablet landscape': Size(1280, 800),
    'tablet portrait': Size(800, 1280),
    'phone portrait': Size(360, 640),
    'phone landscape': Size(640, 360),
  };

  late StateProvider<RuleTable> ruleTable;
  late StateProvider<ActionTable> actionTable;
  late _FakeDownlink link;
  late AppDatabase db;

  Future<void> pump(
    WidgetTester tester,
    Size size, {
    int tab = SystemConfigScreen.tabRules,
    RuleTable? rulesHeld,
    ActionTable? actionsHeld,
    SerialLinkStatus linkStatus = SerialLinkStatus.connected,
    bool realTables = false,
    List<TopologyNode>? nodes,
    int? ruleId,
    Widget? home,
    RuleLiveView? live,
    bool dark = false,
  }) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    ruleTable = StateProvider<RuleTable>(
        (_) => rulesHeld ?? RuleTable(rev: 3, rules: rules));
    actionTable = StateProvider<ActionTable>(
        (_) => actionsHeld ?? const ActionTable(rev: 2, actions: [srv, beep]));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          topologyProvider.overrideWithValue(nodes ?? mesh),
          labelIndexProvider.overrideWithValue(const LabelIndex({
            (1, 1): 'Zona A — Térreo',
            (1, 2): 'Zona B — 1º andar',
            (1, 3): 'Sala de servidores',
          })),
          if (!realTables) ...[
            ruleTableProvider.overrideWith((ref) => ref.watch(ruleTable)),
            actionTableProvider.overrideWith((ref) => ref.watch(actionTable)),
          ],
          // The event history has its own test (rule_runs_test.dart).
          ruleRunsProvider.overrideWith((ref) => Stream.value(const [])),
          if (live != null) ruleLiveProvider.overrideWith((ref) => live),
          limitTableProvider.overrideWith((ref) => const LimitTable(rev: 1)),
          serialLinkProvider.overrideWith((ref) => _Link(linkStatus)),
          safrDownlinkProvider.overrideWith((ref) => link = _FakeDownlink(ref)),
          safrTrafficProvider.overrideWithValue(SafrTrafficBus()),
          otaPushViewProvider.overrideWithValue(const OtaPushState()),
          // Editing already unlocked: the PIN screen has its own tests.
          configEditorRoleProvider.overrideWith((ref) => EditorRole.admin),
        ],
        child: MaterialApp(
          theme: dark ? ThemeData.dark() : null,
          home: home ??
              SystemConfigScreen(initialTab: tab, initialRuleId: ruleId),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (home == null) container(tester).read(safrDownlinkProvider);
  }

  Future<void> reveal(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await reveal(tester, f);
    await tester.tap(f);
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Presses the button at (or inside) [f] without scrolling to it: what
  /// `ensureVisible` does to the pager of the tabs, or a row that is
  /// outside the canvas's window until it is panned.
  Future<void> press(WidgetTester tester, Finder f) async {
    final ink = find.descendant(
        of: f,
        matching: find.byType(InkWell, skipOffstage: false),
        matchRoot: true,
        skipOffstage: false);
    tester.widget<InkWell>(ink.first).onTap!();
    await tester.pump(const Duration(milliseconds: 100));
  }

  String text(WidgetTester tester, Key key) =>
      tester.widget<Text>(find.byKey(key)).data!;

  /// A tap that opens the sending sheet, which sends on its first frame.
  Future<void> tapSend(WidgetTester tester, Finder f) async {
    await tap(tester, f);
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Zonas asks who is changing it: the PIN screen, answered.
  Future<void> unlock(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    tester
        .widget<EditorGate>(find.byType(EditorGate))
        .onUnlocked(EditorRole.admin);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  /// The sheet closed by itself: everything was confirmed.
  Future<void> sheetGone(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TableSendSheet), findsNothing);
  }

  for (final s in sizes.entries) {
    testWidgets('the counters are at the top of Zonas — ${s.key}',
        (tester) async {
      await pump(tester, s.value, tab: SystemConfigScreen.tabZones);
      expect(tester.takeException(), isNull);
      expect(find.text('Regras · 5 ligadas'), findsOneWidget);
      expect(find.byKey(RuleFlowStats.keyAlarms), findsOneWidget);
      expect(find.byKey(RulesTab.viewKey(RulesView.fluxo)), findsNothing);
    });

    testWidgets('Back from a rule opened on the canvas — ${s.key}',
        (tester) async {
      await pump(tester, s.value,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const SystemConfigScreen(
                    initialTab: SystemConfigScreen.tabRules),
              )),
              child: const Text('abrir'),
            ),
          ));
      Future<void> settle() async {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump(const Duration(milliseconds: 600));
      }

      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await settle();
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.text('abrir'));
      await settle();

      // Opened on the canvas of the tab: the system's Back returns to it.
      await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo)));
      await press(tester, find.byKey(RuleFlowCanvas.ruleKey(2)));
      expect(find.byType(RuleFlowCanvas), findsNothing);
      expect(find.byType(RuleEditor), findsOneWidget);
      await back();
      expect(find.byType(RuleFlowCanvas), findsOneWidget);
      expect(find.byType(RuleFlowFullScreen), findsNothing);

      // So does the app bar's arrow.
      await press(tester, find.byKey(RuleFlowCanvas.ruleKey(2)));
      await tester.tap(find.byType(BackButtonIcon));
      await settle();
      expect(find.byType(RuleFlowCanvas), findsOneWidget);

      // Opened in full screen: back in full screen.
      await press(tester, find.byKey(RuleFlowCanvas.keyFullScreen));
      await settle();
      final screen = find.byType(RuleFlowFullScreen);
      await press(
          tester,
          find.descendant(
              of: screen, matching: find.byKey(RuleFlowCanvas.ruleKey(3))));
      await settle();
      expect(screen, findsNothing);
      if (s.value.width < RulesTab.twoPaneWidth) {
        await tap(tester, find.text('Voltar ao fluxo'));
        await settle();
      } else {
        await back();
      }
      expect(screen, findsOneWidget);
      await back();
      expect(screen, findsNothing);
      expect(find.byType(RuleFlowCanvas), findsOneWidget);

      // Another view picked after it: Back leaves, as always.
      await press(tester, find.byKey(RuleFlowCanvas.ruleKey(2)));
      if (s.value.width >= RulesTab.twoPaneWidth) {
        await press(tester, find.byKey(RulesTab.viewKey(RulesView.mapa)));
        await back();
        expect(find.byType(SystemConfigScreen), findsNothing);
      }
    });

    testWidgets('a tap anywhere on a rule opens it — ${s.key}', (tester) async {
      await pump(tester, s.value);
      int? picked() => container(tester).read(ruleSelectionProvider);
      final card = find.byKey(RuleCard.cardKey(2));
      await reveal(tester, card);
      // Its status line, far from the sentence.
      await tester.ensureVisible(find.byKey(RuleCard.testKey(2)));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(tester.getRect(card).bottomLeft + const Offset(8, -6));
      await tester.pump(const Duration(milliseconds: 50));
      expect(picked(), 2);
      expect(find.byType(RuleEditor), findsOneWidget);
    });
  }

  // A browser sends the trackpad as wheel events, with a little sideways in
  // every one (2026-12-16: the screen trembled on the web).
  Future<void> wheel(WidgetTester tester, Offset at, Offset delta,
      {PointerDeviceKind kind = PointerDeviceKind.trackpad}) async {
    final pointer = TestPointer(77, kind)..hover(at);
    await tester.sendEventToBinding(pointer.scroll(delta));
    await tester.pump(const Duration(milliseconds: 16));
  }

  ScrollPosition pager(WidgetTester tester) => tester
      .state<ScrollableState>(find
          .descendant(
              of: find.byType(TabBarView), matching: find.byType(Scrollable))
          .first)
      .position;

  for (final tab in [0, 1, 2, 3]) {
    testWidgets('a trackpad never moves the tabs sideways — tab $tab',
        (tester) async {
      await pump(tester, const Size(1280, 800), tab: tab);
      final at = pager(tester).pixels;
      final middle = tester.getCenter(find.byType(TabBarView));
      for (final d in const [
        Offset(6, 0),
        Offset(-5, 0),
        Offset(4, 30),
        // Past the end of the page: nothing left to scroll downwards.
        Offset(3, 9000),
        Offset(7, 40),
        Offset(-9, -9000),
        Offset(-8, -40),
      ]) {
        await wheel(tester, middle, d);
        expect(pager(tester).pixels, at, reason: '$d');
      }
      // A finger still swipes from tab to tab.
      if (tab == 0) {
        await tester.drag(find.byType(TabBarView), const Offset(-900, 0));
        await tester.pump(const Duration(milliseconds: 16));
        expect(pager(tester).pixels, isNot(at));
        await tester.pump(const Duration(seconds: 1));
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final kind in [PointerDeviceKind.trackpad, PointerDeviceKind.mouse]) {
    testWidgets('${kind.name} over the canvas moves the canvas alone',
        (tester) async {
      await pump(tester, const Size(640, 360));
      await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo)));
      final page = find.byWidgetPredicate((w) =>
          w is SingleChildScrollView && w.scrollDirection == Axis.vertical);
      final position = tester
          .state<ScrollableState>(find
              .descendant(of: page, matching: find.byType(Scrollable))
              .first)
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      final canvas = find.byType(InteractiveViewer);
      final transform =
          tester.widget<InteractiveViewer>(canvas).transformationController!;
      await tester.ensureVisible(canvas);
      await tester.pump(const Duration(milliseconds: 50));
      position.jumpTo(position.maxScrollExtent / 2);
      await tester.pump();
      final from = position.pixels;
      final before = transform.value.clone();
      await wheel(
          tester,
          tester.getRect(canvas).intersect(tester.getRect(page)).center,
          const Offset(2, 25),
          kind: kind);
      expect(transform.value, isNot(before));
      expect(position.pixels, from);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('wide: a click on a rule opens the editor beside the list',
      (tester) async {
    await pump(tester, const Size(1280, 800));
    expect(find.byType(RuleEditor), findsNothing);
    final list = tester.getSize(find.byKey(RuleCard.cardKey(1))).width;
    // The first rule too: it is not "already open".
    await tester.tap(find.byKey(RuleCard.cardKey(1)),
        kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.widget<RuleEditor>(find.byType(RuleEditor)).row.id, 1);
    expect(
        tester.getSize(find.byKey(RuleCard.cardKey(1))).width, lessThan(list));
    await tap(tester, find.byKey(RuleCard.cardKey(2)));
    expect(tester.widget<RuleEditor>(find.byType(RuleEditor)).row.id, 2);
    await tap(tester, find.byKey(RulesTab.keyBack));
    expect(find.byType(RuleEditor), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a greyed switch or "Testar sem som" opens nothing',
      (tester) async {
    await pump(tester, const Size(800, 1280),
        linkStatus: SerialLinkStatus.disconnected);
    await tap(tester, find.byKey(RuleCard.switchKey(2)));
    await tap(tester, find.byKey(RuleCard.testKey(2)));
    expect(container(tester).read(ruleSelectionProvider), isNull);
    expect(find.byType(RuleEditor), findsNothing);
  });

  testWidgets(
      'Fluxo de Regras: every rule on the canvas, "+N" opens, the search, '
      'the zoom, a tap opens the rule', (tester) async {
    await pump(tester, const Size(1280, 800),
        rulesHeld:
            RuleTable(rev: 3, rules: [fireZone(1, 1), templateGeneral(2)]));
    await tester.tap(find.byKey(RulesTab.viewKey(RulesView.fluxo)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    // The canvas has the whole tab: no editor beside it.
    expect(find.byType(RuleEditor), findsNothing);
    // Both rules are drawn.
    expect(find.byKey(RuleFlowCanvas.ruleKey(1)), findsOneWidget);
    expect(find.byKey(RuleFlowCanvas.ruleKey(2)), findsOneWidget);
    // Rule 1: zone A's detector triggers, zone A's two sirens act.
    expect(find.byKey(RuleFlowCanvas.causeKey(1, mac(1))), findsOneWidget);
    expect(find.byKey(RuleFlowCanvas.causeKey(1, mac(4))), findsNothing);
    expect(find.byKey(RuleFlowCanvas.outputKey(1, mac(4))), findsOneWidget);
    expect(find.byKey(RuleFlowCanvas.outputKey(1, mac(5))), findsOneWidget);
    expect(find.byKey(RuleFlowCanvas.outputKey(1, mac(6))), findsNothing);
    expect(find.byKey(RuleFlowCanvas.foldKey(1, 'e0')), findsNothing);

    // Rule 2, every siren: four are drawn, "+3 dispositivos" opens the rest.
    expect(find.byKey(RuleFlowCanvas.outputKey(2, mac(4))), findsOneWidget);
    expect(find.byKey(RuleFlowCanvas.outputKey(2, mac(10))), findsNothing);
    expect(find.text('+3 dispositivos'), findsOneWidget);
    // Never the retired siren.
    expect(find.byKey(RuleFlowCanvas.outputKey(2, mac(11))), findsNothing);
    final fold = find.byKey(RuleFlowCanvas.foldKey(2, 'e0'));
    await press(tester, fold);
    expect(tester.takeException(), isNull);
    expect(find.byKey(RuleFlowCanvas.outputKey(2, mac(10))), findsOneWidget);
    expect(find.text('mostrar menos'), findsOneWidget);
    await press(tester, fold);
    expect(find.byKey(RuleFlowCanvas.outputKey(2, mac(10))), findsNothing);

    // A search lists everybody, so a match is never behind "+N".
    await tester.enterText(find.byKey(RuleFlowCanvas.keySearch), 'depósito');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(RuleFlowCanvas.outputKey(2, mac(10))), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byKey(RuleFlowCanvas.keySearch), '');
    await tester.pump(const Duration(milliseconds: 100));

    // The zoom: the buttons change the number; "Ajustar" brings it back.
    String zoom() => text(tester, RuleFlowCanvas.keyZoomText);
    final fitted = zoom();
    await tester.tap(find.byKey(RuleFlowCanvas.keyZoomIn));
    await tester.pump();
    expect(zoom(), isNot(fitted));
    await tester.tap(find.byKey(RuleFlowCanvas.keyZoomOut));
    await tester.tap(find.byKey(RuleFlowCanvas.keyZoomOut));
    await tester.pump();
    expect(zoom(), isNot(fitted));
    await tester.tap(find.byKey(RuleFlowCanvas.keyFit));
    await tester.pump();
    expect(zoom(), fitted);

    // A tap on a rule opens it where rules are edited: Frases.
    await press(tester, find.byKey(RuleFlowCanvas.ruleKey(2)));
    expect(container(tester).read(ruleSelectionProvider), 2);
    expect(find.byType(RuleFlowCanvas), findsNothing);
    expect(find.byType(RuleEditor), findsOneWidget);
    expect(find.byKey(RuleCard.cardKey(2)), findsOneWidget);
  });

  for (final s in sizes.entries) {
    testWidgets(
        'Zonas: a box per zone; a tap on a device opens its Vínculos '
        '— ${s.key}', (tester) async {
      await pump(tester, s.value, tab: SystemConfigScreen.tabZones);
      expect(tester.takeException(), isNull);
      // A box per zone, and one for who has none.
      for (final id in [1, 2, 3]) {
        expect(find.byKey(LabelsBody.boxKey(id), skipOffstage: false),
            findsOneWidget);
      }
      expect(find.byKey(LabelsBody.keyNoLabel, skipOffstage: false),
          findsOneWidget);
      Finder inBox(Key box, String m) => find.descendant(
          of: find.byKey(box, skipOffstage: false),
          matching: find.byKey(LabelsBody.tileKey(m), skipOffstage: false),
          skipOffstage: false);
      expect(inBox(LabelsBody.boxKey(1), mac(1)), findsOneWidget);
      expect(inBox(LabelsBody.boxKey(1), mac(4)), findsOneWidget);
      expect(inBox(LabelsBody.boxKey(2), mac(6)), findsOneWidget);
      expect(inBox(LabelsBody.keyNoLabel, mac(3)), findsOneWidget);
      // The retired siren is in no box.
      expect(find.byKey(LabelsBody.tileKey(mac(11)), skipOffstage: false),
          findsNothing);

      // The detector of zone A: it triggers zone A's two sirens (rule 1).
      await press(
          tester, find.byKey(LabelsBody.tileKey(mac(1)), skipOffstage: false));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.byType(VinculosSheet), findsOneWidget);
      expect(text(tester, VinculosSheet.keyTitle), 'Detector — recepção');
      expect(find.byKey(VinculosSheet.triggersKey(mac(4))), findsOneWidget);
      expect(find.byKey(VinculosSheet.triggersKey(mac(5))), findsOneWidget);
      expect(find.byKey(VinculosSheet.triggersKey(mac(6))), findsNothing);
      expect(find.text('Evacuação · Regra 1'), findsNWidgets(2));
      // A detector has no sounder: nobody triggers it, and it is not said.
      expect(find.textContaining('É ACIONADO POR'), findsNothing);
      await press(tester, find.byKey(VinculosSheet.keyClose));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(VinculosSheet), findsNothing);

      // A siren of zone A: triggered by that detector.
      await press(
          tester, find.byKey(LabelsBody.tileKey(mac(4)), skipOffstage: false));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.byKey(VinculosSheet.triggeredByKey(mac(1))), findsOneWidget);
      expect(find.text('Incêndio · Regra 1'), findsOneWidget);
      await press(tester, find.byKey(VinculosSheet.keyClose));
      await tester.pump(const Duration(milliseconds: 500));

      // "Escolher dispositivos": the box lists every device, to tick.
      await press(
          tester, find.byKey(LabelsBody.chooseKey(1), skipOffstage: false));
      expect(tester.takeException(), isNull);
      expect(find.byKey(ValueKey('assign-1-${mac(6)}'), skipOffstage: false),
          findsOneWidget);
      expect(inBox(LabelsBody.boxKey(1), mac(1)), findsNothing);
    });
  }

  for (final s in sizes.entries) {
    testWidgets('Fluxo de Regras em tela cheia — ${s.key}', (tester) async {
      await pump(tester, s.value);
      await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo)));
      // Every rule has its title over its line.
      for (final r in rules) {
        expect(find.byKey(RuleFlowCanvas.titleKey(r.id)), findsOneWidget);
      }
      await press(tester, find.byKey(RuleFlowCanvas.keyFullScreen));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      final screen = find.byType(RuleFlowFullScreen);
      expect(screen, findsOneWidget);
      Finder inScreen(Finder f) => find.descendant(of: screen, matching: f);
      // The canvas has the whole screen, under its own bar.
      final canvas = tester.getRect(inScreen(find.byType(InteractiveViewer)));
      expect(canvas.width, s.value.width);
      expect(canvas.bottom, s.value.height);
      for (final r in rules) {
        expect(
            inScreen(find.byKey(RuleFlowCanvas.ruleKey(r.id))), findsOneWidget);
      }
      // Its button leaves.
      await press(tester, inScreen(find.byKey(RuleFlowCanvas.keyFullScreen)));
      await tester.pump(const Duration(milliseconds: 500));
      expect(screen, findsNothing);
      expect(find.byType(RuleFlowCanvas), findsOneWidget);

      // A rule tapped in full screen opens in Frases.
      await press(tester, find.byKey(RuleFlowCanvas.keyFullScreen));
      await tester.pump(const Duration(milliseconds: 500));
      await press(tester, inScreen(find.byKey(RuleFlowCanvas.ruleKey(2))));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(screen, findsNothing);
      expect(container(tester).read(ruleSelectionProvider), 2);
      expect(find.byType(RuleEditor), findsOneWidget);
    });
  }

  for (final s in sizes.entries) {
    testWidgets('the "?" holds what the header used to say — ${s.key}',
        (tester) async {
      await pump(tester, s.value);
      // No tag on the screen itself.
      expect(find.text('Central conectada (USB)'), findsNothing);
      expect(find.text('Funciona sem internet'), findsNothing);
      await tester.tap(find.byKey(SystemConfigScreen.keyHelp));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.byType(SystemConfigHelpScreen), findsOneWidget);
      expect(find.text('Central conectada (USB)'), findsOneWidget);
      expect(find.text('Funciona sem internet'), findsOneWidget);
      expect(find.byKey(SystemConfigHelpScreen.keyLink), findsOneWidget);
      expect(find.byKey(SystemConfigHelpScreen.keyRole), findsOneWidget);
      expect(find.byKey(SystemConfigHelpScreen.keyFloor), findsOneWidget);
      expect(find.textContaining('nada toca ainda'), findsOneWidget);
      // Scrolled to its end: nothing overflows.
      await tester.drag(
          find.descendant(
              of: find.byType(SystemConfigHelpScreen),
              matching: find.byType(SingleChildScrollView)),
          const Offset(0, -3000));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    });
  }

  // Pictures to look at: RULES_PNG_DIR=/some/dir.
  final pngDir = Platform.environment['RULES_PNG_DIR'];
  Future<void> realFont(WidgetTester tester) async {
    // A real font, so the picture reads (tests draw text as boxes).
    final f = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/'
        'artifacts/material_fonts/Roboto-Regular.ttf');
    if (!f.existsSync()) return;
    await tester.runAsync(() async {
      final bytes = await f.readAsBytes();
      await (FontLoader('Roboto')
            ..addFont(Future.value(ByteData.view(bytes.buffer))))
          .load();
      final icons = File('${f.parent.path}/MaterialIcons-Regular.otf');
      if (icons.existsSync()) {
        final bytes = await icons.readAsBytes();
        await (FontLoader('MaterialIcons')
              ..addFont(Future.value(ByteData.view(bytes.buffer))))
            .load();
      }
      // The 3D models, as the app has them once loaded.
      rootBundle.clear();
      DeviceModelSprites.resetCache();
      for (final code in [0x0201, 0x0202, 0x0301]) {
        await DeviceModelSprites.load(deviceModelFor(code, isLeaf: false)!);
      }
    });
  }

  Future<void> shoot(WidgetTester tester, String name) =>
      tester.runAsync(() async {
        // The whole screen, sheets and pushed routes included.
        final view = tester.binding.renderViews.first;
        final image = await (view.debugLayer! as OffsetLayer)
            .toImage(Offset.zero & view.size, pixelRatio: 1.5);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$pngDir/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
      });

  for (final s in sizes.entries) {
    testWidgets('PNG: Zonas e Vínculos — ${s.key}', skip: pngDir == null,
        (tester) async {
      await realFont(tester);
      await pump(tester, s.value, tab: SystemConfigScreen.tabZones);
      await tester.pump(const Duration(milliseconds: 300));
      final size = s.key.replaceAll(' ', '_');
      await shoot(tester, 'zonas_$size');
      await press(
          tester, find.byKey(LabelsBody.tileKey(mac(4)), skipOffstage: false));
      await tester.pump(const Duration(milliseconds: 500));
      await shoot(tester, 'vinculos_$size');
    });
  }

  for (final s in sizes.entries) {
    testWidgets(
        'a drag on the canvas moves the canvas: the page and the tabs hold '
        'still — ${s.key}', (tester) async {
      await pump(tester, s.value);
      await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo)));
      await tester.pump(const Duration(milliseconds: 300));
      final viewer = find.byType(InteractiveViewer);
      // Bring the canvas into the window, as a user scrolling to it.
      await tester.ensureVisible(viewer);
      await tester.pump(const Duration(milliseconds: 300));
      final window = tester.getRect(viewer);
      final at = Offset(window.center.dx,
          window.center.dy.clamp(window.top + 10, s.value.height - 30));
      Matrix4 matrix() => tester
          .widget<InteractiveViewer>(viewer)
          .transformationController!
          .value
          .clone();

      for (final by in const [Offset(0, -120), Offset(-160, 0)]) {
        final top = tester.getTopLeft(viewer);
        final before = matrix();
        final g = await tester.startGesture(at);
        await tester.pump(const Duration(milliseconds: 20));
        expect(container(tester).read(ruleCanvasTouchProvider), isTrue);
        for (var i = 0; i < 8; i++) {
          await g.moveBy(by / 8);
          await tester.pump(const Duration(milliseconds: 16));
        }
        // The canvas moved under the finger; where it sits did not.
        expect(tester.getTopLeft(viewer), top, reason: 'page moved by $by');
        expect(matrix(), isNot(before), reason: 'canvas did not pan by $by');
        await g.up();
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
        expect(container(tester).read(ruleCanvasTouchProvider), isFalse);
        // Still on "O que acontece".
        expect(find.byType(RuleFlowCanvas), findsOneWidget);
        expect(tester.getTopLeft(viewer), top);
      }
    });
  }

  for (final s in sizes.entries) {
    testWidgets('Fluxo de Regras em árvore — ${s.key}', (tester) async {
      await pump(tester, s.value);
      await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo)));
      expect(find.byTooltip('Ver em árvore'), findsOneWidget);
      Rect box(Finder f) => tester.getRect(f);

      // The switch turns every rule from top to bottom: who triggers is
      // over the rule, who acts is under it.
      await press(tester, find.byKey(RuleFlowCanvas.keyView));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Ver em fluxo'), findsOneWidget);
      for (final r in rules) {
        expect(find.byKey(RuleFlowCanvas.titleKey(r.id)), findsOneWidget);
        expect(find.byKey(RuleFlowCanvas.ruleKey(r.id)), findsOneWidget);
      }
      final rule = box(find.byKey(RuleFlowCanvas.ruleKey(1)));
      final cause = box(find.byKey(RuleFlowCanvas.causeKey(1, mac(1))));
      final output = box(find.byKey(RuleFlowCanvas.outputKey(1, mac(4))));
      expect(cause.bottom, lessThan(rule.top));
      expect(output.top, greaterThan(rule.bottom));

      // Full screen opens in the same picture, and its switch is the same.
      await press(tester, find.byKey(RuleFlowCanvas.keyFullScreen));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      final screen = find.byType(RuleFlowFullScreen);
      Finder inScreen(Finder f) => find.descendant(of: screen, matching: f);
      expect(inScreen(find.byTooltip('Ver em fluxo')), findsOneWidget);
      await press(tester, inScreen(find.byKey(RuleFlowCanvas.keyView)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      final flatRule = box(inScreen(find.byKey(RuleFlowCanvas.ruleKey(1))));
      final flatCause =
          box(inScreen(find.byKey(RuleFlowCanvas.causeKey(1, mac(1)))));
      expect(flatCause.right, lessThan(flatRule.left));

      // A rule tapped in the tree opens in Frases, as in the flow.
      await press(tester, inScreen(find.byKey(RuleFlowCanvas.keyView)));
      await tester.pump(const Duration(milliseconds: 300));
      await press(tester, inScreen(find.byKey(RuleFlowCanvas.ruleKey(2))));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(container(tester).read(ruleSelectionProvider), 2);
      expect(find.byType(RuleEditor), findsOneWidget);
    });
  }

  // Nothing rings and nothing is in alarm: the demonstration may play.
  List<TopologyNode> quiet() => [
        for (final n in mesh)
          n.mac == mac(7)
              ? node(7, n.name!,
                  caps: SafrCaps.sounder, zone: 3, product: 0x0201)
              : n,
      ];

  LiveRule ran(int rule, SafrRuleEventWhat what,
          {Set<String>? causes, Set<String> units = const {}}) =>
      LiveRule(
        ruleId: rule,
        runId: 7,
        at: DateTime(2026, 12, 15, 14, 32, 5),
        fresh: true,
        what: what,
        code: SafrEventCode.smokeAlarm,
        causes: causes ?? {mac(1)},
        units: units,
        capped: false,
      );

  RuleFlowMotionPainter motion(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((c) => c.painter)
      .whereType<RuleFlowMotionPainter>()
      .last;

  Future<void> play(WidgetTester tester, double seconds) async {
    for (var i = 0; i < seconds * 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets(
      'Demonstração: runs only what the Central holds and can fire, pauses, '
      'sends nothing', (tester) async {
    await pump(tester, const Size(1280, 800), nodes: quiet());
    await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo)));
    expect(text(tester, RuleFlowStatus.keyTag), 'DEMONSTRAÇÃO');
    // Rule 2 has no detector in its zone, 3 is off, 6 names what is gone.
    expect(motion(tester).demo, {1, 4, 5});
    expect(motion(tester).live, isEmpty);
    expect(motion(tester).lanes.value.map((l) => l.ruleId),
        [for (final r in rules) r.id]);
    final t = motion(tester).clock.value;
    await play(tester, 1);
    expect(motion(tester).clock.value, greaterThan(t + 0.5));

    await tester.tap(find.byKey(RuleFlowStatus.keyButton));
    await tester.pump(const Duration(milliseconds: 100));
    expect(motion(tester).demo, isEmpty);
    expect(find.text('Continuar'), findsOneWidget);
    final held = motion(tester).clock.value;
    await play(tester, 0.5);
    expect(motion(tester).clock.value, held);
    expect([...link.rules, ...link.actions, ...link.identified], isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a siren that rings with no rule reported: no demonstration',
      (tester) async {
    await pump(tester, const Size(1280, 800));
    await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo)));
    expect(text(tester, RuleFlowStatus.keyTag), 'AO VIVO');
    expect(text(tester, RuleFlowStatus.keyText),
        'Há sirene tocando, mas nenhuma regra foi informada pela Central.');
    expect(motion(tester).demo, isEmpty);
  });

  for (final s in sizes.entries) {
    for (final tree in [false, true]) {
      testWidgets('Ao vivo ${tree ? 'em árvore ' : ''}— ${s.key}',
          (tester) async {
        if (pngDir != null) await realFont(tester);
        final nodes = [
          for (final n in quiet())
            n.mac == mac(1)
                ? node(1, n.name!,
                    caps: detector, zone: 1, alarm: SafrEventCode.smokeAlarm)
                : n.mac == mac(4)
                    ? node(4, n.name!,
                        caps: SafrCaps.sounder,
                        zone: 1,
                        product: 0x0201,
                        sounder: 1,
                        alarm: SafrEventCode.sounderOn)
                    : n,
        ];
        await pump(tester, s.value,
            nodes: nodes,
            live: RuleLiveView(fire: true, ringing: true, rules: [
              ran(1, SafrRuleEventWhat.fired, units: {mac(4), mac(5)}),
            ]));
        container(tester).read(ruleFlowTreeProvider.notifier).state = tree;
        await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo)));
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        expect(text(tester, RuleFlowStatus.keyTag), 'AO VIVO');
        expect(
            text(tester, RuleFlowStatus.keyText),
            'Regra 1 disparou às 14:32:05 · Detector — recepção · '
            'enviada a 2 sirenes, 1 tocando');
        // Only the rule that ran moves; each siren says its own state.
        expect(motion(tester).demo, isEmpty);
        expect(motion(tester).live.keys, [1]);
        Finder by(Key k, String t) =>
            find.descendant(of: find.byKey(k), matching: find.text(t));
        expect(
            by(RuleFlowCanvas.causeKey(1, mac(1)), 'Alarme'), findsOneWidget);
        expect(
            by(RuleFlowCanvas.outputKey(1, mac(4)), 'Tocando'), findsOneWidget);
        expect(
            by(RuleFlowCanvas.outputKey(1, mac(5)), 'Enviado'), findsOneWidget);
        expect(by(RuleFlowCanvas.ruleKey(1), 'Disparou'), findsOneWidget);
        // The lines begin and end at the boxes they join.
        final lane = motion(tester).lanes.value.first;
        expect(lane.vertical, tree);
        final out = lane.outputs.single;
        expect(
            lane
                .causeLeg(
                    lane.causes.single, lane.causes.single.devices[mac(1)]!)
                .last,
            tree ? lane.rule.topCenter : lane.rule.centerLeft);
        expect(out.devices.keys, [mac(4), mac(5)]);

        final name =
            'vivo_${tree ? 'arvore_' : ''}${s.key.replaceAll(' ', '_')}';
        await play(tester, 1.0);
        if (pngDir != null) await shoot(tester, '${name}_1');
        await play(tester, 2.6);
        if (pngDir != null) await shoot(tester, '${name}_2');
        await play(tester, 2);
        if (pngDir != null) await shoot(tester, '${name}_3');

        // Full screen says the same.
        await press(tester, find.byKey(RuleFlowCanvas.keyFullScreen));
        await tester.pump(const Duration(milliseconds: 500));
        await play(tester, 6);
        expect(
            find.descendant(
                of: find.byType(RuleFlowFullScreen),
                matching: find.text('AO VIVO')),
            findsOneWidget);
        if (pngDir != null) await shoot(tester, '${name}_cheia');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Ao vivo: a rule that did not fire sends nothing on the canvas',
      (tester) async {
    await pump(tester, const Size(1280, 800),
        nodes: quiet(),
        live: RuleLiveView(rules: [ran(1, SafrRuleEventWhat.conditionFalse)]));
    await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo)));
    expect(
        text(tester, RuleFlowStatus.keyText), contains('Regra 1 não disparou'));
    expect(find.text('Condição falsa'), findsOneWidget);
    expect(motion(tester).live[1]!.fired, isFalse);
    expect(find.text('Enviado'), findsNothing);
    expect(find.text('Sem envio'), findsNothing);
  });

  // ── Fluxo 3D ──

  Future<void> openMachines(WidgetTester tester) async {
    await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo3d)));
    await tester.pump(const Duration(milliseconds: 50));
  }

  RuleMachineCanvasState machines(WidgetTester tester) =>
      tester.state<RuleMachineCanvasState>(find.byType(RuleMachineCanvas).last);

  // "Evacuação geral" over every zone, and a mixed Zona A with a call point
  // and more devices than a tray draws.
  List<TopologyNode> crowded() => [
        ...quiet(),
        node(21, 'Detector — copa', caps: detector, zone: 1),
        node(22, 'Detector — escada', caps: detector, zone: 1),
        node(23, 'Detector — arquivo', caps: detector, zone: 1),
        node(24, 'Botoeira — saída', caps: null, zone: 1, product: 0x0202),
        node(25, 'Detector — sala 11', caps: detector, zone: 2),
        node(26, 'Detector — sala 12', caps: detector, zone: 2),
      ];
  final everywhere = SafrRule(
    id: 7,
    causeEvent: SafrRuleCause.fire,
    cause: const SafrSelector.everywhere(),
    actionId: safrActionAlertId,
    effects: const [SafrSelector.zone(1), SafrSelector.zone(2)],
  );
  RuleTable crowdedRules() => RuleTable(rev: 4, rules: [...rules, everywhere]);

  testWidgets(
      'Fluxo 3D: every rule in sight plays, over and over, and sends '
      'nothing', (tester) async {
    await pump(tester, const Size(1280, 2600), nodes: quiet());
    await openMachines(tester);
    expect(text(tester, RuleFlowStatus.keyTag), 'DEMONSTRAÇÃO');
    expect(find.text('Ver acontecer'), findsNothing);
    await play(tester, 4);
    // Rule 2 has no detector, 3 is off, 6 names what is gone.
    expect(machines(tester).showing, {1, 4, 5});
    final turn = machines(tester).clockOf(1).turn;
    await play(tester, 14);
    expect(machines(tester).showing, {1, 4, 5});
    expect(machines(tester).clockOf(1).turn, greaterThan(turn));

    await tester.tap(find.byKey(RuleFlowStatus.keyButton));
    await play(tester, 3);
    expect(machines(tester).showing, isEmpty);
    for (final r in rules) {
      expect(machines(tester).clockOf(r.id).age, lessThan(0));
    }
    await tester.tap(find.byKey(RuleFlowStatus.keyButton));
    await play(tester, 4);
    expect(machines(tester).showing, {1, 4, 5});
    expect([...link.rules, ...link.actions, ...link.identified], isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Fluxo 3D: a rule out of sight does not move', (tester) async {
    await pump(tester, const Size(1280, 800), nodes: quiet());
    await openMachines(tester);
    await play(tester, 4);
    expect(machines(tester).showing, {1});
    expect(machines(tester).clockOf(5).age, lessThan(0));
  });

  testWidgets(
      'Fluxo 3D: on a slow device fewer play together, and all '
      'get their turn', (tester) async {
    await pump(tester, const Size(1280, 2600), nodes: quiet());
    await openMachines(tester);
    await play(tester, 4);
    List<ui.FrameTiming> frames(int ms) => [
          for (var i = 0; i < 60; i++)
            ui.FrameTiming(
              vsyncStart: 0,
              buildStart: 0,
              buildFinish: 2000,
              rasterStart: 2000,
              rasterFinish: 2000 + ms * 1000,
              rasterFinishWallTime: 2000 + ms * 1000,
            ),
        ];
    machines(tester).watchFrames(frames(5));
    expect(machines(tester).showing, hasLength(3));
    // Fewer steps a second first, then fewer rules.
    machines(tester).watchFrames(frames(40));
    expect(machines(tester).showing, hasLength(3));
    machines(tester).watchFrames(frames(40));
    expect(machines(tester).showing, hasLength(1));
    final seen = <int>{};
    for (var i = 0; i < 45; i++) {
      await play(tester, 1);
      expect(machines(tester).showing.length, lessThan(2));
      seen.addAll(machines(tester).showing);
    }
    expect(seen, {1, 4, 5});
  });

  testWidgets('Fluxo 3D: still for who asked for less movement',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pump(tester, const Size(1280, 800), nodes: quiet());
    await openMachines(tester);
    await play(tester, 3);
    expect(machines(tester).showing, isEmpty);
    expect(find.byKey(RuleFlowStatus.keyButton), findsNothing);
  });

  // ── Fluxo 3D: a tapped device ──

  Finder cell(Key key) =>
      find.descendant(of: find.byKey(key), matching: find.byType(InkWell));
  Future<void> tapDevice(WidgetTester tester, Key key) async {
    tester.widget<InkWell>(cell(key)).onTap!();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// The alarm drawn on a device that is not real; null = its own picture.
  DeviceAlarmSimulation? simulated(WidgetTester tester, Key key) => tester
      .widget<DeviceModelAvatar>(find.descendant(
          of: find.byKey(key), matching: find.byType(DeviceModelAvatar)))
      .simulation;

  testWidgets(
      'Fluxo 3D: a tapped device plays the rule it was tapped in, once, '
      'in alarm', (tester) async {
    await pump(tester, const Size(1280, 2600), nodes: quiet());
    await openMachines(tester);
    await play(tester, 3);
    final detectorKey = RuleMachineCanvas.causeKey(1, mac(1));
    final sirenKey = RuleMachineCanvas.outputKey(1, mac(4));
    expect(simulated(tester, sirenKey), isNull);

    await tapDevice(tester, detectorKey);
    final m = machines(tester);
    expect(m.hero, mac(1));
    expect(m.showing, isEmpty);
    expect(text(tester, RuleFlowStatus.keyText), startsWith('Simulação: '));
    expect(text(tester, RuleFlowStatus.keyTag), 'DEMONSTRAÇÃO');
    await play(tester, 2);
    // A mains unit in alarm: the slow red blink, never a sound.
    final leds = <LedColor?>{};
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      final s = simulated(tester, detectorKey)!;
      expect(s.sounding, isFalse);
      leds.add(s.led);
    }
    expect(leds, {LedColor.red, null});
    expect(simulated(tester, sirenKey), isNull, reason: 'not reached yet');
    await play(tester, 4);
    expect(simulated(tester, sirenKey)!.sounding, isTrue);
    expect(find.text('Simulação'), findsWidgets);
    // The others neither move nor look in alarm.
    expect(m.clockOf(5).age, lessThan(0));

    // Once; then every rule goes on, with nothing left of the alarm.
    await play(tester, 8);
    expect(m.hero, isNull);
    expect(simulated(tester, sirenKey), isNull);
    expect(simulated(tester, detectorKey), isNull);
    expect(find.text('Simulação'), findsNothing);
    await play(tester, 3);
    expect(m.showing, {1, 4, 5});
    expect([...link.rules, ...link.actions, ...link.identified], isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Fluxo 3D: only the rule tapped in, never the others',
      (tester) async {
    // Detector 1 triggers rule 1 (Zona A) and rule 7 (anywhere).
    await pump(tester, const Size(1280, 3800),
        nodes: crowded(), rulesHeld: crowdedRules());
    await openMachines(tester);
    await tapDevice(tester, RuleMachineCanvas.causeKey(7, mac(1)));
    for (var i = 0; i < 100; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(machines(tester).clockOf(7).age, greaterThanOrEqualTo(0));
      for (final r in rules) {
        expect(machines(tester).clockOf(r.id).age, lessThan(0));
      }
      expect(simulated(tester, RuleMachineCanvas.causeKey(1, mac(1))), isNull);
    }
    expect(text(tester, RuleFlowStatus.keyText), contains('dispara a regra 7'));

    // The same device in the other rule: that one instead, from its start.
    await tapDevice(tester, RuleMachineCanvas.causeKey(1, mac(1)));
    await play(tester, 2);
    expect(machines(tester).clockOf(1).age, greaterThan(1));
    expect(machines(tester).clockOf(7).age, lessThan(0));
    expect(simulated(tester, RuleMachineCanvas.causeKey(7, mac(1))), isNull);

    // In a rule that is off, nothing starts: said why.
    await tester.tap(find.text('Parar'));
    await tester.pump(const Duration(milliseconds: 50));
    await tapDevice(tester, RuleMachineCanvas.causeKey(3, mac(2)));
    expect(machines(tester).hero, isNull);
    expect(find.textContaining('está desligada'), findsOneWidget);
    await play(tester, 6);
  });

  testWidgets('Fluxo 3D: a tapped siren, "Parar", and while paused',
      (tester) async {
    await pump(tester, const Size(1280, 2600), nodes: quiet());
    await openMachines(tester);
    final sirenKey = RuleMachineCanvas.outputKey(1, mac(4));
    await tapDevice(tester, sirenKey);
    expect(text(tester, RuleFlowStatus.keyText), contains(' toca na regra 1'));
    await play(tester, 8);
    expect(simulated(tester, sirenKey)!.sounding, isTrue);
    await tester.tap(find.text('Parar'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(machines(tester).hero, isNull);
    expect(simulated(tester, sirenKey), isNull);

    await tester.tap(find.text('Pausar'));
    await tester.pump(const Duration(milliseconds: 50));
    await tapDevice(tester, sirenKey);
    await play(tester, 8);
    expect(simulated(tester, sirenKey), isNotNull);
    await play(tester, 9);
    expect(machines(tester).hero, isNull);
    expect(machines(tester).showing, isEmpty, reason: 'still paused');
    expect(machines(tester).clockOf(1).age, lessThan(0));
  });

  testWidgets(
      'Fluxo 3D: no simulation over what is real, offline or on a '
      'battery LED', (tester) async {
    // Rule 1 once more, with its detector on batteries and a siren offline.
    final nodes = [
      for (final n in quiet())
        n.mac == mac(1)
            ? TopologyNode(
                mac: n.mac,
                role: SafrNodeRole.leaf,
                layer: 2,
                parentMac: n.parentMac,
                rssi: -60,
                batteryPct: 90,
                online: true,
                lastSeenAt: DateTime.now().toUtc(),
                alarmLatched: false,
                name: n.name,
                caps: n.caps,
                zoneId: n.zoneId)
            : n.mac == mac(5)
                ? TopologyNode(
                    mac: n.mac,
                    role: n.role,
                    layer: n.layer,
                    parentMac: n.parentMac,
                    rssi: -60,
                    batteryPct: null,
                    online: false,
                    lastSeenAt: n.lastSeenAt,
                    alarmLatched: false,
                    name: n.name,
                    caps: n.caps,
                    productCode: n.productCode,
                    zoneId: n.zoneId)
                : n,
    ];
    await pump(tester, const Size(1280, 2600), nodes: nodes);
    await openMachines(tester);
    final detectorKey = RuleMachineCanvas.causeKey(1, mac(1));
    await tapDevice(tester, detectorKey);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(simulated(tester, detectorKey)?.led, isNull);
    }
    expect(simulated(tester, detectorKey), isNotNull);
    await play(tester, 5);
    expect(
        simulated(tester, RuleMachineCanvas.outputKey(1, mac(4))), isNotNull);
    expect(simulated(tester, RuleMachineCanvas.outputKey(1, mac(5))), isNull);
  });

  test('a simulated siren follows its action and its duration', () {
    MachineSimulation sim(SafrSoundMode mode, double until) =>
        MachineSimulation(
            alarms: const {},
            sirens: const {(0, 0)},
            mode: mode,
            causeUntil: 9,
            soundUntil: until);
    final evacuate = sim(SafrSoundMode.evacuate, MachineTime.end);
    // Temporal-3: 0.5 on · 0.5 off, three times, then off to the 4th second.
    expect([
      for (var s = 0.25; s < 8; s += 0.5) evacuate.beats(s)
    ], [
      for (var k = 0; k < 2; k++) ...[
        true, false, true, false, true, false, false, false, //
      ],
    ]);
    expect(sim(SafrSoundMode.alert, 11).beats(3.7), isTrue);
    expect(sim(SafrSoundMode.chirp, 11).rings, isFalse);
    expect(sim(SafrSoundMode.silent, 11).sounds((0, 0), 8), isFalse);
    expect(sim(SafrSoundMode.alert, 9.4).sounds((0, 0), 9.5), isFalse);
    expect(evacuate.sounds((0, 1), 8), isFalse, reason: 'not heard');
    // Held back, never jumping.
    expect(MachineTime.heroAge(5), 5);
    expect(MachineTime.heroAge(MachineTime.heroEnd),
        closeTo(MachineTime.end, 1e-9));
    var last = 0.0;
    for (var s = 0.0; s <= MachineTime.heroEnd; s += 0.05) {
      final age = MachineTime.heroAge(s);
      expect(age, inInclusiveRange(last, last + 0.0501));
      last = age;
    }
  });

  testWidgets('Fluxo 3D: each rule says its own state', (tester) async {
    await pump(tester, const Size(1280, 800), nodes: quiet());
    await openMachines(tester);
    String state(int id) => tester
        .widget<Text>(find.descendant(
            of: find.byKey(RuleMachineCanvas.stateKey(id)),
            matching: find.byType(Text)))
        .data!;
    expect(state(1), 'Ligada');
    expect(state(3), 'Desligada');
    expect(state(6), 'Com falha');
    expect(find.text('A zona da causa foi apagada.'), findsOneWidget);
    expect(find.text('Nenhuma sirene'), findsOneWidget);
    container(tester).read(ruleDraftsProvider.notifier).state = {
      1: rules.first.copyWith(enabled: false),
    };
    await tester.pump(const Duration(milliseconds: 50));
    expect(state(1), 'Não enviada');
  });

  for (final s in sizes.entries) {
    testWidgets('Fluxo 3D: several devices, zones and outputs — ${s.key}',
        (tester) async {
      await pump(tester, s.value, nodes: crowded(), rulesHeld: crowdedRules());
      await openMachines(tester);
      expect(tester.takeException(), isNull);
      // Zona A: one of each product, the others behind "+2".
      expect(
          find.byKey(RuleMachineCanvas.causeKey(1, mac(24))), findsOneWidget);
      final more = find.byKey(RuleMachineCanvas.moreKey(1, 'c1'));
      expect(
          find.descendant(of: more, matching: find.text('+2')), findsOneWidget);
      expect(find.text('4 detectores e 1 botoeira'), findsWidgets);
      // Anywhere: a tray per zone (three and "Sem zona"), two outputs.
      for (final side in [1, 25, 2, 3]) {
        expect(find.byKey(RuleMachineCanvas.causeKey(7, mac(side))),
            findsOneWidget);
      }
      for (final out in [4, 6]) {
        expect(find.byKey(RuleMachineCanvas.outputKey(7, mac(out))),
            findsOneWidget);
      }
      // A search brings who it names out of "+N".
      await tester.enterText(
          find.byKey(RuleMachineCanvas.keySearch), 'arquivo');
      await tester.pump(const Duration(milliseconds: 50));
      expect(
          find.byKey(RuleMachineCanvas.causeKey(1, mac(23))), findsOneWidget);
      await tester.enterText(find.byKey(RuleMachineCanvas.keySearch), '');
      await tester.pump(const Duration(milliseconds: 50));

      // "+2": the devices of that tray, by name, and of no other.
      await press(tester, more);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      Finder listed(String text) => find.descendant(
          of: find.byType(BottomSheet), matching: find.text(text));
      expect(listed('Zona A — Térreo'), findsOneWidget);
      expect(listed('Regra 1 · 4 detectores e 1 botoeira'), findsOneWidget);
      expect(listed('Detector — recepção'), findsOneWidget);
      expect(
          tester
              .widget<ListView>(find.descendant(
                  of: find.byType(BottomSheet),
                  matching: find.byType(ListView)))
              .semanticChildCount,
          5);
      expect(listed('Detector — sala 11'), findsNothing);
      expect(
          find.descendant(
              of: find.byType(BottomSheet),
              matching: find.textContaining('Sirene')),
          findsNothing);
      // One of them tapped: the list closes, it comes onto the tray and
      // plays.
      tester
          .widget<InkWell>(find.ancestor(
              of: listed('Detector — arquivo'), matching: find.byType(InkWell)))
          .onTap!();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(BottomSheet), findsNothing);
      expect(machines(tester).hero, mac(23));
      expect(
          find.byKey(RuleMachineCanvas.causeKey(1, mac(23))), findsOneWidget);
      await play(tester, 8);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Fluxo 3D: Back from a rule returns to it — ${s.key}',
        (tester) async {
      await pump(tester, s.value, nodes: quiet());
      await openMachines(tester);
      await press(tester, find.byKey(RuleMachineCanvas.ruleKey(2)));
      expect(find.byType(RuleMachineCanvas), findsNothing);
      expect(find.text('Voltar ao fluxo'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(RuleMachineCanvas), findsOneWidget);
      expect(find.byType(RuleFlowCanvas), findsNothing);

      // And from full screen, to full screen.
      tester
          .widget<IconButton>(find.byKey(RuleMachineCanvas.keyFullScreen))
          .onPressed!();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
          find.descendant(
              of: find.byType(RuleFlowFullScreen),
              matching: find.byType(RuleMachineCanvas)),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Fluxo 3D ao vivo — ${s.key}', (tester) async {
      if (pngDir != null) await realFont(tester);
      final nodes = [
        for (final n in crowded())
          n.mac == mac(23)
              ? node(23, n.name!,
                  caps: detector, zone: 1, alarm: SafrEventCode.smokeAlarm)
              : n.mac == mac(4)
                  ? node(4, n.name!,
                      caps: SafrCaps.sounder,
                      zone: 1,
                      product: 0x0201,
                      sounder: 1,
                      alarm: SafrEventCode.sounderOn)
                  : n,
      ];
      await pump(tester, s.value,
          nodes: nodes,
          live: RuleLiveView(fire: true, ringing: true, rules: [
            ran(1, SafrRuleEventWhat.fired,
                causes: {mac(23)}, units: {mac(4), mac(5)}),
          ]));
      await openMachines(tester);
      expect(text(tester, RuleFlowStatus.keyTag), 'AO VIVO');
      // Who triggered it is never behind "+N".
      expect(
          find.byKey(RuleMachineCanvas.causeKey(1, mac(23))), findsOneWidget);
      expect(find.text('Alarme'), findsOneWidget);
      expect(find.text(' · Detector — arquivo'), findsOneWidget);
      expect(find.text('Tocando'), findsOneWidget);
      expect(find.text('Enviado'), findsOneWidget);
      expect(find.text('Disparou'), findsOneWidget);
      // Nothing is simulated over what is real.
      expect(
          tester
              .widget<InkWell>(cell(RuleMachineCanvas.outputKey(1, mac(4))))
              .onTap,
          isNull);
      // Only that rule moves, and it stays as it ended.
      await play(tester, 9);
      final m = machines(tester);
      expect(m.clockOf(1).age, greaterThan(7));
      expect(m.clockOf(5).age, lessThan(0));
      expect(tester.takeException(), isNull);
      if (pngDir != null) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 400)));
        await play(tester, 0.5);
        await shoot(tester, '3d_vivo_${s.key.replaceAll(' ', '_')}');
      }
    });

    testWidgets('PNG: Fluxo 3D — ${s.key}', skip: pngDir == null,
        (tester) async {
      await realFont(tester);
      await pump(tester, s.value,
          nodes: crowded(),
          rulesHeld: crowdedRules(),
          dark: s.key.startsWith('phone'));
      await openMachines(tester);
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 600)));
      await play(tester, 2);
      final size = s.key.replaceAll(' ', '_');
      await shoot(tester, '3d_$size');
      await play(tester, 2);
      await shoot(tester, '3d_${size}_gears');
      await tapDevice(tester, RuleMachineCanvas.causeKey(1, mac(1)));
      await play(tester, 8.4);
      await shoot(tester, '3d_${size}_tocado');
      tester
          .widget<IconButton>(find.byKey(RuleMachineCanvas.keyFullScreen))
          .onPressed!();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 500));
      final viewer = find.descendant(
          of: find.byType(RuleFlowFullScreen),
          matching: find.byType(InteractiveViewer));
      await play(tester, 1);
      // Down to the last rule: several zones and outputs.
      final t =
          tester.widget<InteractiveViewer>(viewer).transformationController!;
      final lane =
          tester.getRect(find.byKey(const ValueKey('rule-machine-7')).last);
      t.value = Matrix4.translationValues(
              0, tester.getRect(viewer).top - lane.top + 10, 0)
          .multiplied(t.value);
      await play(tester, 8.2);
      await shoot(tester, '3d_cheia_$size');
    });
  }

  for (final s in sizes.entries) {
    testWidgets('PNG: Fluxo de Regras — ${s.key}', skip: pngDir == null,
        (tester) async {
      await realFont(tester);
      await pump(tester, s.value, nodes: quiet());
      await tester.tap(find.byKey(RulesTab.viewKey(RulesView.fluxo)));
      await tester.pump(const Duration(milliseconds: 300));
      await play(tester, 3.4); // the fit, and packets on their way
      final size = s.key.replaceAll(' ', '_');
      await shoot(tester, 'fluxo_$size');
      await press(tester, find.byKey(RuleFlowCanvas.keyFullScreen));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 100)); // the fit
      await shoot(tester, 'fluxo_cheia_$size');
      await press(tester, find.byKey(RuleFlowCanvas.keyView).last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100)); // the fit
      await shoot(tester, 'arvore_cheia_$size');
    });
  }

  for (final s in sizes.entries) {
    testWidgets('both tabs laid out without overflow — ${s.key}',
        (tester) async {
      await pump(tester, s.value);
      final wide = s.value.width >= RulesTab.twoPaneWidth;
      expect(tester.takeException(), isNull);
      expect(find.text('Automação'), findsOneWidget);
      // The four tabs, in the mockup's order.
      expect(
          tester.widgetList<Tab>(find.byType(Tab)).map((t) => t.text).toList(),
          ['Zonas', 'O que acontece', 'Ações', 'Limites dos sensores']);

      // Frases: every rule as a sentence, with what this step really does.
      for (final r in rules) {
        expect(find.byKey(RuleCard.cardKey(r.id)), findsOneWidget);
      }
      expect(find.text('entre 18:00 e 08:00'), findsOneWidget);
      expect(find.text('Detector — rack 2 acima de 30 °C'), findsOneWidget);
      expect(find.text('enquanto durar'), findsOneWidget);
      expect(find.text('vínculo direto'), findsOneWidget);
      // A rule that names what is gone is shown as a fault, never hidden.
      expect(find.text('A zona da causa foi apagada.'), findsOneWidget);
      expect(text(tester, RuleCard.statusKey(1)), 'Confirmado pela Central');
      expect(text(tester, RuleCard.statusKey(3)),
          'Desligada · confirmada pela Central');
      expect(find.textContaining('Exportar'), findsNothing);

      // The editor: beside the list when wide, in its place when narrow.
      if (!wide) {
        expect(find.byType(RuleEditor), findsNothing);
        await tap(tester, find.text('entre 18:00 e 08:00'));
        expect(find.byKey(RulesTab.keyBack), findsOneWidget);
      } else {
        await tap(tester, find.text('entre 18:00 e 08:00'));
      }
      expect(tester.takeException(), isNull);
      expect(find.byType(RuleEditor), findsOneWidget);
      expect(find.text('Regra 4'), findsOneWidget);
      expect(find.text('Botão de emergência — em breve'), findsOneWidget);
      expect(
          find.text('Confirmação por 2 detectores · em breve'), findsNothing);
      expect(find.text('POR QUANTO TEMPO'), findsOneWidget);
      expect(find.text('O tempo da ação (2 min)'), findsOneWidget);
      // Evacuation is for fire only: not offered to a limit rule.
      await reveal(tester, find.byKey(RuleEditor.actionKey(1)));
      expect(find.text('só para incêndio'), findsOneWidget);
      await reveal(tester, find.byKey(RuleEditor.keySave));
      expect(tester.takeException(), isNull);
      if (!wide) {
        await tap(tester, find.text('Voltar às regras'));
        expect(find.byType(RuleEditor), findsNothing);
      }

      // Mapa: a detector lights what it triggers.
      await tap(tester, find.byKey(RulesTab.viewKey(RulesView.mapa)));
      expect(tester.takeException(), isNull);
      await tap(tester, find.byKey(RuleMap.tileKey(mac(3))));
      expect(text(tester, RuleMap.keyTitle), 'Detector — garagem');
      expect(find.textContaining('Aciona 1 sirene'), findsOneWidget);
      expect(find.text('aciona: Evacuação · R5'), findsOneWidget);
      await tap(tester, find.byKey(RuleMap.tileKey(mac(4))));
      expect(
          find.textContaining('É acionada por 1 dispositivo'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Vínculos'), findsNothing);

      // Fluxo de Regras: every rule on the canvas.
      await press(tester, find.byKey(RulesTab.viewKey(RulesView.fluxo)));
      expect(tester.takeException(), isNull);
      for (final r in rules) {
        expect(find.byKey(RuleFlowCanvas.ruleKey(r.id)), findsOneWidget);
      }
      // The canvas alone: no counters, templates, notes or footer.
      expect(find.byType(RuleFlowStats), findsNothing);
      expect(find.byKey(RulesTab.keyTemplateGeneral), findsNothing);
      expect(find.textContaining('a Central guarda até'), findsNothing);
      expect(find.byType(RuleEditor), findsNothing);

      // Ações.
      await tester.tap(find.text('Ações').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.text('DO SISTEMA'), findsOneWidget);
      expect(find.text('CRIADAS POR VOCÊ'), findsOneWidget);
      expect(find.byKey(ActionsTab.itemKey(1)), findsOneWidget);
      expect(find.byKey(ActionsTab.itemKey(17)), findsOneWidget);
      if (s.value.width < ActionsTab.twoPaneWidth) {
        await tap(tester, find.byKey(ActionsTab.itemKey(16)));
        expect(find.byKey(ActionsTab.keyBack), findsOneWidget);
      }
      expect(find.byKey(ActionsTab.keyName), findsOneWidget);
      expect(find.text('Regra 4 · Fora do limite · Sala de servidores'),
          findsOneWidget);
      await reveal(tester, find.byKey(ActionsTab.keyDelete));
      expect(tester.takeException(), isNull);
      // A built-in action is locked.
      if (s.value.width < ActionsTab.twoPaneWidth) {
        await tap(tester, find.text('Voltar às ações'));
      }
      await tap(tester, find.byKey(ActionsTab.itemKey(1)));
      expect(find.textContaining('definido pela norma'), findsOneWidget);
      expect(find.byKey(ActionsTab.keySave), findsNothing);
      expect(find.byKey(ActionsTab.keyDelete), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  group('from a line of Eventos to its rule', () {
    // "Regra 5 disparou…": what the Central did with RULE_ID 5.
    MirrorPanelEvent line(int ruleId) => MirrorPanelEvent(
          at: DateTime.now().toUtc(),
          severity: 0,
          text: 'Regra disparou: Umidade baixa em Detector — rack 2 (28 %, '
              'limite da zona Sala de servidores: mín. 30 %) → Alerta '
              'contínuo em 2 sirenes',
          kind: PanelEventKind.info,
          ruleId: ruleId,
        );
    Widget eventos(int ruleId, {required bool wide}) => Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [EventRow(event: line(ruleId), wide: wide)],
          ),
        );
    int editing(WidgetTester tester) =>
        tester.widget<RuleEditor>(find.byType(RuleEditor)).row.id;

    for (final s in sizes.entries) {
      testWidgets('a tap opens that rule in the editor — ${s.key}',
          (tester) async {
        final wide = s.value.width >= 700;
        await pump(tester, s.value, home: eventos(5, wide: wide));
        expect(tester.takeException(), isNull);
        // The whole line, never cut, and the way on.
        expect(find.textContaining('mín. 30 %'), findsOneWidget);
        expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
        await tester.tap(find.byType(EventRow));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull);
        expect(find.byType(SystemConfigScreen), findsOneWidget);
        // "O que acontece", with rule 5 — not the first of the list.
        expect(find.byType(RuleEditor), findsOneWidget);
        expect(editing(tester), 5);
        // Another rule picked there takes its place, as always.
        if (s.value.width < RulesTab.twoPaneWidth) {
          expect(find.byKey(RulesTab.keyBack), findsOneWidget);
          await tap(tester, find.text('Voltar às regras'));
          expect(find.byType(RuleEditor), findsNothing);
        }
        await tap(tester, find.byKey(RuleCard.cardKey(2)));
        expect(editing(tester), 2);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a rule the Central no longer holds opens nothing',
        (tester) async {
      await pump(tester, const Size(800, 1280), home: eventos(77, wide: true));
      await tester.tap(find.byType(EventRow));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(SystemConfigScreen), findsNothing);
      expect(find.text('Esta regra não está mais na Central.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('the floor has no rule to open: the rules, with the floor',
        (tester) async {
      await pump(tester, const Size(360, 640), home: eventos(0, wide: false));
      await tester.tap(find.byType(EventRow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(SystemConfigScreen), findsOneWidget);
      expect(find.byType(RulesTab), findsOneWidget);
      // Narrow: the list, no rule opened in its place.
      expect(find.byType(RuleEditor), findsNothing);
    });

    testWidgets('asked for a rule that is gone: the list, never another rule',
        (tester) async {
      await pump(tester, const Size(360, 640), ruleId: 77);
      expect(find.byType(RuleEditor), findsNothing);
      expect(find.byKey(RuleCard.cardKey(1)), findsOneWidget);
    });

    testWidgets('a line that is not a rule\'s has no way on', (tester) async {
      await pump(
        tester,
        const Size(800, 1280),
        home: Scaffold(
          body: EventRow(
            event: MirrorPanelEvent(
              at: DateTime.now().toUtc(),
              severity: 0,
              text: 'A raiz da rede mudou',
              kind: PanelEventKind.info,
            ),
            wide: true,
          ),
        ),
      );
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
      await tester.tap(find.byType(EventRow));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(SystemConfigScreen), findsNothing);
    });
  });

  testWidgets('a Central that never sent its tables needs the new firmware',
      (tester) async {
    await pump(tester, const Size(1280, 800),
        rulesHeld: const RuleTable.unknown(),
        actionsHeld: const ActionTable.unknown());
    // Loading first — a ring, no warning — and the firmware note only
    // when the Central has stayed silent.
    expect(find.byKey(RulesTab.keyUnknown), findsOneWidget);
    expect(find.text('Carregando as regras da Central…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('precisa do firmware novo'), findsNothing);
    await tester.pump(RuleTableLoading.patience);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('precisa do firmware novo'), findsOneWidget);
    expect(find.byKey(RulesTab.keyAdd), findsNothing);
    await tester.tap(find.text('Ações').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(ActionsTab.keyUnknown), findsOneWidget);
    expect(find.text('Carregando as ações da Central…'), findsOneWidget);
    expect(find.byKey(ActionsTab.keyAdd), findsNothing);
  });

  testWidgets(
      'an older Central that sends nothing for GET_RULES: the note, from the '
      'real providers and an empty database', (tester) async {
    await pump(tester, const Size(1280, 800), realTables: true);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(RulesTab.keyUnknown), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(RuleTableLoading.patience);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('precisa do firmware novo'), findsOneWidget);
    expect(find.byKey(RulesTab.keyAdd), findsNothing);
    expect(find.byType(RuleCard), findsNothing);
    // The database streams close on a timer: unmount first.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('a fire alarm locks the rules; a sounding siren does not',
      (tester) async {
    // A siren told to sound is in alarm ("Sirene acionada"): no lock.
    await pump(tester, const Size(1280, 800),
        nodes: [
          ...mesh.skip(1),
          node(4, 'Sirene — corredor térreo',
              caps: SafrCaps.sounder,
              zone: 1,
              product: 0x0201,
              alarm: SafrEventCode.sounderOn),
        ]..removeWhere((n) => n.mac == mac(4) && !n.alarmLatched));
    expect(find.byKey(RulesTab.keyBlocked), findsNothing);
    expect(tester.widget<Switch>(find.byKey(RuleCard.switchKey(1))).onChanged,
        isNotNull);
    // A warning is raised (rack 2) and a limit rule exists: said, not locked.
    expect(find.byKey(RulesTab.keyWarningNow), findsOneWidget);
    expect(find.textContaining('passa a valer já, também para esse aviso'),
        findsOneWidget);

    // A detector in fire alarm: read-only, with the reason.
    await pump(tester, const Size(1280, 800), nodes: [
      node(1, 'Detector — recepção',
          caps: detector, zone: 1, alarm: SafrEventCode.smokeAlarm),
      ...mesh.skip(1),
    ]);
    expect(find.byKey(RulesTab.keyBlocked), findsOneWidget);
    expect(find.textContaining('Há alarme de incêndio ativo'), findsWidgets);
    expect(find.byKey(RulesTab.keyWarningNow), findsNothing);
    expect(tester.widget<Switch>(find.byKey(RuleCard.switchKey(1))).onChanged,
        isNull);
    expect(
        tester.widget<ButtonStyleButton>(find.byKey(RulesTab.keyAdd)).onPressed,
        isNull);
    expect(link.rules, isEmpty);
  });

  testWidgets('link down: read-only, with the reason', (tester) async {
    await pump(tester, const Size(1280, 800),
        linkStatus: SerialLinkStatus.disconnected);
    expect(
        find.textContaining('Central desconectada: só leitura'), findsWidgets);
    expect(tester.widget<Switch>(find.byKey(RuleCard.switchKey(1))).onChanged,
        isNull);
    expect(
        tester
            .widget<ButtonStyleButton>(find.byKey(RuleCard.testKey(1)))
            .onPressed,
        isNull);
    expect(
        tester.widget<ButtonStyleButton>(find.byKey(RulesTab.keyAdd)).onPressed,
        isNull);
    expect(link.rules, isEmpty);
  });

  testWidgets('Salvar sends SET_RULE; the status follows what came back',
      (tester) async {
    await pump(tester, const Size(1280, 800));
    await tap(tester, find.byKey(RuleCard.cardKey(1)));
    // Rule 1 is in the editor. Nothing typed: nothing to save.
    final save = find.byKey(RuleEditor.keySave);
    expect(tester.widget<ButtonStyleButton>(save).onPressed, isNull);

    // Add "Todas as sirenes" to its outputs.
    await tap(tester,
        find.byKey(RuleEditor.effectKey(const SafrSelector.everywhere())));
    expect(text(tester, RuleCard.statusKey(1)),
        'Alterada · ainda não está na Central');
    expect(link.rules, isEmpty);

    await tapSend(tester, save);
    final sent = rules[0].copyWith(
        effects: const [SafrSelector.zone(1), SafrSelector.everywhere()]);
    expect(link.rules, [sent]);
    // ACKed by the Central, and still not shown as confirmed.
    expect(text(tester, RuleCard.statusKey(1)), 'Enviando à Central…');
    expect(text(tester, RuleEditor.keyStatus), 'Enviando à Central…');
    // The sheet of the limits' saves: one check, the table still owed.
    expect(find.text('Enviando a regra'), findsOneWidget);
    expect(text(tester, TableSendSheet.keyStatus),
        'A Central aceitou · conferindo a tabela…');
    expect(text(tester, TableSendSheet.itemTextKey(1)),
        'a Central aceitou · conferindo a tabela');
    expect(find.byIcon(Icons.done_rounded), findsOneWidget);

    // The Central's table comes back holding it: two checks, and the sheet
    // closes by itself.
    container(tester).read(ruleTable.notifier).state =
        RuleTable(rev: 4, rules: [sent, ...rules.skip(1)]);
    await tester.pump(const Duration(milliseconds: 50));
    expect(text(tester, TableSendSheet.itemTextKey(1)), 'a Central confirmou');
    await sheetGone(tester);
    expect(find.text('Regra confirmada pela Central.'), findsOneWidget);
    expect(
        text(tester, RuleCard.statusKey(1)),
        matches(RegExp(
            r'^Confirmado pela Central em \d\d/\d\d/\d{4} às \d\d:\d\d$')));
    expect(tester.widget<ButtonStyleButton>(save).onPressed, isNull);
    final audit = await tester.runAsync(() => db.recentAudit());
    expect(audit!.single.action, 'rule_set');
    await tester.pump(const Duration(seconds: 5)); // the notice goes
  });

  testWidgets(
      'a fire rule whose sirens stop by themselves: the red alert, the tick '
      'and Salvar twice', (tester) async {
    await pump(tester, const Size(1280, 800));
    await tap(tester, find.byKey(RuleCard.cardKey(1)));
    final save = find.byKey(RuleEditor.keySave);
    VoidCallback? onSave() => tester.widget<ButtonStyleButton>(save).onPressed;
    String label() => tester
        .widget<Text>(find.descendant(of: save, matching: find.byType(Text)))
        .data!;
    // Rule 1 is a fire rule, "Até o rearme": no alert.
    expect(find.byKey(RuleEditor.keyFireAlert), findsNothing);

    await tap(tester, find.byKey(RuleEditor.keyDurationTimed));
    expect(find.byKey(RuleEditor.keyFireAlert), findsOneWidget);
    expect(find.textContaining('as sirenes param sozinhas depois de'),
        findsOneWidget);
    // Changed and valid, and still not to be saved: the tick first.
    expect(onSave(), isNull);

    await tap(tester, find.byKey(RuleEditor.keyFireAck));
    expect(onSave(), isNotNull);
    expect(label(), 'Salvar na Central');
    // First tap: nothing is sent, the button asks again, in red.
    await tap(tester, save);
    expect(link.rules, isEmpty);
    expect(label(), 'Confirmar: salvar mesmo assim');
    // Second tap: sent.
    await tap(tester, save);
    expect(link.rules, hasLength(1));
    expect(link.rules.single.duration, SafrRuleDuration.timed);
  });

  for (final s in sizes.entries) {
    testWidgets('that alert is laid out without overflow — ${s.key}',
        (tester) async {
      await pump(tester, s.value);
      if (find.byType(RuleEditor).evaluate().isEmpty) {
        await tap(tester, find.byKey(RuleCard.cardKey(1)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tap(tester, find.byKey(RuleEditor.keyDurationTimed));
      expect(find.byKey(RuleEditor.keyFireAlert), findsOneWidget);
      await tap(tester, find.byKey(RuleEditor.keyFireAck));
      await tap(tester, find.byKey(RuleEditor.keySave));
      expect(find.text('Confirmar: salvar mesmo assim'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('that alert: a change of the rule asks for both again',
      (tester) async {
    await pump(tester, const Size(1280, 800));
    await tap(tester, find.byKey(RuleCard.cardKey(1)));
    final save = find.byKey(RuleEditor.keySave);
    VoidCallback? onSave() => tester.widget<ButtonStyleButton>(save).onPressed;
    await tap(tester, find.byKey(RuleEditor.keyDurationTimed));
    await tap(tester, find.byKey(RuleEditor.keyFireAck));
    await tap(tester, save); // armed
    // The rule changes: neither confirmation is kept.
    await tap(tester,
        find.byKey(RuleEditor.effectKey(const SafrSelector.everywhere())));
    expect(find.byKey(RuleEditor.keyFireAlert), findsOneWidget);
    expect(onSave(), isNull);
    expect(link.rules, isEmpty);
  });

  testWidgets('a refusal is said, and nothing is shown as confirmed',
      (tester) async {
    await pump(tester, const Size(1280, 800));
    await tap(tester, find.byKey(RuleCard.cardKey(1)));
    await tap(tester,
        find.byKey(RuleEditor.effectKey(const SafrSelector.everywhere())));
    link.answer = const LifecycleResult(false, SafrAckDetail.tableFull);
    await tapSend(tester, find.byKey(RuleEditor.keySave));
    expect(text(tester, RuleCard.statusKey(1)),
        'A Central recusou: a Central não guarda mais nenhuma.');
    // Said in the sheet, which stays open and offers another try.
    expect(text(tester, TableSendSheet.keyStatus),
        'A Central recusou: a Central não guarda mais nenhuma.');
    expect(find.byIcon(Icons.error_rounded), findsOneWidget);
    link.answer = const LifecycleResult(true, SafrAckDetail.none);
    await tester.pump(const Duration(milliseconds: 400)); // the sheet is up
    await tapSend(tester, find.byKey(TableSendSheet.keyRetry));
    expect(link.rules.length, 2);
    expect(text(tester, TableSendSheet.itemTextKey(1)),
        'a Central aceitou · conferindo a tabela');
  });

  testWidgets('the switch sends at once, only the switch', (tester) async {
    await pump(tester, const Size(1280, 800));
    await tapSend(tester, find.byKey(RuleCard.switchKey(3)));
    expect(link.rules, [rules[2].copyWith(enabled: true)]);
    expect(text(tester, RuleCard.statusKey(3)), 'Enviando à Central…');
    expect(find.text('Ligando a regra'), findsOneWidget);
    container(tester).read(ruleTable.notifier).state =
        RuleTable(rev: 4, rules: [
      for (final r in rules) r.id == 3 ? r.copyWith(enabled: true) : r,
    ]);
    await tester.pump(const Duration(milliseconds: 50));
    expect(text(tester, RuleCard.statusKey(3)),
        startsWith('Confirmado pela Central'));
    expect(
        tester.widget<Switch>(find.byKey(RuleCard.switchKey(3))).value, isTrue);
    await sheetGone(tester);
    expect(find.text('Regra ligada: confirmado pela Central.'), findsOneWidget);
  });

  for (final s in sizes.entries) {
    testWidgets(
        'Zonas: ticking a device and naming a zone open the sheet — ${s.key}',
        (tester) async {
      await pump(tester, s.value, tab: SystemConfigScreen.tabZones);
      tester
          .widget<IconButton>(
              find.byKey(LabelsBody.chooseKey(1), skipOffstage: false))
          .onPressed!();
      await tester.pump(const Duration(milliseconds: 100));
      await press(tester,
          find.byKey(ValueKey('assign-1-${mac(3)}'), skipOffstage: false));
      await unlock(tester);
      expect(link.places, [(mac(3), 1, 0)]);
      expect(find.text('Colocando em "Zona A — Térreo"'), findsOneWidget);
      expect(text(tester, TableSendSheet.keyStatus),
          'A Central aceitou · conferindo a tabela…');
      expect(tester.takeException(), isNull);
      // Closed by hand: the screen goes on.
      await tester.tap(find.descendant(
          of: find.byType(TableSendSheet), matching: find.byTooltip('Fechar')));
      await sheetGone(tester);

      tester
          .widget<OutlinedButton>(
              find.byKey(LabelsBody.keyNew, skipOffstage: false))
          .onPressed!();
      await tester.pump(const Duration(milliseconds: 100));
      final field = tester.widget<TextField>(
          find.byKey(LabelsBody.keyNameField, skipOffstage: false));
      field.controller!.text = 'Portões';
      field.onSubmitted!('Portões');
      await unlock(tester);
      expect(link.labels, [(SafrLabelKind.zone, 4, 'Portões')]);
      expect(find.text('Criando zona'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // The table never comes: let the asking end.
      await tester.pump(const Duration(seconds: 20));
    });
  }

  testWidgets('Nova regra: the tablet chooses the id; fire offers no SE',
      (tester) async {
    await pump(tester, const Size(1280, 800));
    await tap(tester, find.byKey(RulesTab.keyAdd));
    expect(find.text('Regra 7'), findsOneWidget);
    expect(find.byKey(RuleCard.cardKey(7)), findsOneWidget);
    expect(find.text('escolha uma saída'), findsOneWidget);
    // Fire: no condition, no "enquanto durar".
    expect(find.byKey(RuleEditor.keyAddCondition), findsNothing);
    expect(
        find.textContaining('nenhuma condição pode impedir'), findsOneWidget);
    await tap(tester, find.byKey(RuleEditor.keyDurationWhile));
    expect(find.text('enquanto durar'), findsOneWidget); // only rule 4's
    // No output yet: it cannot be saved.
    expect(
        tester
            .widget<ButtonStyleButton>(find.byKey(RuleEditor.keySave))
            .onPressed,
        isNull);

    // A limit cause: evacuation leaves, conditions are offered.
    await tap(tester, find.byKey(RuleEditor.keyCauseLimit));
    await tap(tester, find.byKey(RuleEditor.keyAddCondition));
    expect(
        find.text('Confirmação por 2 detectores · em breve'), findsOneWidget);
    await tap(tester, find.byKey(RuleEditor.keyAddTime));
    await tap(tester, find.byKey(RuleEditor.keyDurationWhile));
    await tap(
        tester, find.byKey(RuleEditor.effectKey(SafrSelector.unit(mac(7)))));
    await tap(tester, find.byKey(RuleEditor.keySave));
    expect(
        link.rules.single,
        SafrRule(
          id: 7,
          causeEvent: SafrRuleCause.limit,
          causeMask: safrRuleMaskAny,
          cause: const SafrSelector.everywhere(),
          actionId: safrActionAlertId,
          duration: SafrRuleDuration.whileCause,
          effects: [SafrSelector.unit(mac(7))],
          conditions: const [SafrTimeCondition(fromMin: 1080, toMin: 480)],
        ));
    // The record the board gets is one it takes.
    expect(link.rules.single.problem, isNull);
    container(tester).read(ruleTable.notifier).state =
        RuleTable(rev: 4, rules: [...rules, link.rules.single]);
    await tester.pump(const Duration(milliseconds: 50));
    expect(text(tester, RuleCard.statusKey(7)),
        startsWith('Confirmado pela Central'));
  });

  testWidgets('"Um dispositivo…" for a limit offers only units that measure',
      (tester) async {
    await pump(tester, const Size(1280, 800));
    await tap(tester, find.text('entre 18:00 e 08:00')); // rule 4, a limit
    await tap(tester, find.byKey(RuleEditor.keyWhereUnit));
    final editor = find.byType(RuleEditor);
    expect(
        find.descendant(of: editor, matching: find.text('Detector — garagem')),
        findsWidgets);
    expect(find.textContaining('Só aparecem os dispositivos que medem'),
        findsOneWidget);
    // No siren in the pick list of the cause (they are under ENTÃO only).
    final rule = container(tester).read(ruleDraftsProvider)[4]!;
    expect(rule.cause, SafrSelector.unit(mac(1)));
  });

  testWidgets('templates add drafts; nothing is sent until Salvar',
      (tester) async {
    await pump(tester, const Size(1280, 800),
        rulesHeld: const RuleTable(rev: 1));
    expect(find.textContaining('Nenhuma regra ainda'), findsOneWidget);
    await tap(tester, find.byKey(RulesTab.keyTemplateZones));
    // One fire rule per zone that has a siren.
    expect(find.byType(RuleCard), findsNWidgets(3));
    expect(link.rules, isEmpty);
    await tapSend(tester, find.byKey(RulesTab.keySaveAll));
    await tester.pump(const Duration(milliseconds: 50));
    expect(link.rules, [fireZone(1, 1), fireZone(2, 2), fireZone(3, 3)]);
    // One sheet for the three, a row each.
    expect(find.text('Enviando 3 regras'), findsOneWidget);
    expect(text(tester, TableSendSheet.keyStatus),
        'A Central aceitou · conferindo a tabela… · 0 de 3');
    container(tester).read(ruleTable.notifier).state =
        RuleTable(rev: 2, rules: link.rules);
    await sheetGone(tester);
    expect(find.text('3 regras confirmadas pela Central.'), findsOneWidget);
    expect(find.byKey(RulesTab.keySaveAll), findsNothing);
    await tester.pump(const Duration(seconds: 5)); // the notice goes

    await tap(tester, find.byKey(RulesTab.keyTemplateGeneral));
    expect(find.byKey(RuleCard.cardKey(4)), findsOneWidget);
    expect(find.text('Todas as sirenes'), findsWidgets);
  });

  testWidgets('"Testar sem som" sends IDENTIFY to the outputs, nothing else',
      (tester) async {
    await pump(tester, const Size(1280, 800));
    await tap(tester, find.byKey(RuleCard.testKey(1)));
    // Zone 1's sirens — never the retired one, never a detector.
    expect(link.identified, [mac(4), mac(5)]);
    expect(link.rules, isEmpty);
    expect(find.textContaining('Teste: 2 sirenes piscando, sem som'),
        findsWidgets);
    await tester.pump(const Duration(seconds: dryRunSeconds + 1));
    expect(find.textContaining('Teste:'), findsNothing);
  });

  testWidgets('Apagar regra asks twice, then sends DEL_RULE', (tester) async {
    await pump(tester, const Size(1280, 800));
    await tap(tester, find.byKey(RuleCard.cardKey(1)));
    await tap(tester, find.byKey(RuleEditor.keyDelete));
    expect(link.deletedRules, isEmpty);
    expect(find.textContaining('Toque de novo para apagar'), findsOneWidget);
    await tap(tester, find.byKey(RuleEditor.keyDelete));
    expect(link.deletedRules, [1]);
    container(tester).read(ruleTable.notifier).state =
        RuleTable(rev: 4, rules: rules.skip(1).toList());
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(RuleCard.cardKey(1)), findsNothing);
  });

  group('Ações', () {
    testWidgets('Salvar sends SET_ACTION; the status follows what came back',
        (tester) async {
      await pump(tester, const Size(1280, 800),
          tab: SystemConfigScreen.tabActions);
      // The first of the user's is in the editor.
      expect(text(tester, ActionsTab.keyStatus), 'Confirmado pela Central');
      final save = find.byKey(ActionsTab.keySave);
      expect(tester.widget<ButtonStyleButton>(save).onPressed, isNull);
      // Evacuation is never offered to a user action.
      await tap(
          tester, find.byKey(ActionsTab.soundKey(SafrSoundMode.evacuate)));
      expect(tester.widget<ButtonStyleButton>(save).onPressed, isNull);

      await tap(tester, find.byKey(ActionsTab.durationKey(300)));
      expect(text(tester, ActionsTab.keyStatus),
          'Alterada · ainda não está na Central');
      await tapSend(tester, save);
      expect(link.actions, [srv.copyWith(durationS: 300)]);
      expect(text(tester, ActionsTab.keyStatus), 'Enviando à Central…');
      expect(find.text('Enviando a ação'), findsOneWidget);
      container(tester).read(actionTable.notifier).state =
          ActionTable(rev: 3, actions: [link.actions.single, beep]);
      await sheetGone(tester);
      expect(find.text('Ação confirmada pela Central.'), findsOneWidget);
      expect(text(tester, ActionsTab.keyStatus),
          startsWith('Confirmado pela Central em '));
      await tester.pump(const Duration(seconds: 5)); // the notice goes
    });

    testWidgets('an action in use cannot be deleted; an unused one can',
        (tester) async {
      await pump(tester, const Size(1280, 800),
          tab: SystemConfigScreen.tabActions);
      // 16 is named by rule 4.
      expect(
          tester
              .widget<ButtonStyleButton>(find.byKey(ActionsTab.keyDelete))
              .onPressed,
          isNull);
      expect(text(tester, ActionsTab.keyDeleteHint),
          startsWith('Em uso por 1 regra na Central'));
      expect(link.deletedActions, isEmpty);

      await tap(tester, find.byKey(ActionsTab.itemKey(17)));
      expect(find.text('Nenhuma regra ainda.'), findsOneWidget);
      await tap(tester, find.byKey(ActionsTab.keyDelete));
      expect(link.deletedActions, [17]);
      container(tester).read(actionTable.notifier).state =
          const ActionTable(rev: 3, actions: [srv]);
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(ActionsTab.itemKey(17)), findsNothing);
    });

    testWidgets('Nova ação: the tablet chooses the id (≥ 16); name ≤ 32 bytes',
        (tester) async {
      await pump(tester, const Size(1280, 800),
          tab: SystemConfigScreen.tabActions);
      await tap(tester, find.byKey(ActionsTab.keyAdd));
      expect(find.byKey(ActionsTab.itemKey(18)), findsOneWidget);
      await tester.enterText(find.byKey(ActionsTab.keyName), 'é' * 17);
      await tester.pump();
      // 34 bytes: refused by the field; the name stays as it was.
      await tester.enterText(find.byKey(ActionsTab.keyName), 'Atenção térreo');
      await tester.pump();
      await tap(tester, find.byKey(ActionsTab.soundKey(SafrSoundMode.chirp)));
      await tap(tester, find.byKey(ActionsTab.keySave));
      expect(link.actions, [
        const SafrAction(id: 18, mode: 3, durationS: 30, name: 'Atenção térreo')
      ]);
      container(tester).read(actionTable.notifier).state =
          ActionTable(rev: 3, actions: [srv, beep, link.actions.single]);
      await tester.pump(const Duration(milliseconds: 50));
    });

    testWidgets('"Testar sem som" blinks every siren; nothing sounds',
        (tester) async {
      await pump(tester, const Size(1280, 800),
          tab: SystemConfigScreen.tabActions);
      await tap(tester, find.byKey(ActionsTab.keyTest));
      expect(link.identified, [for (var n = 4; n <= 10; n++) mac(n)]);
      expect(link.actions, isEmpty);
      await tester.pump(const Duration(seconds: dryRunSeconds + 1));
    });
  });
}

ProviderContainer container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(SystemConfigScreen)));

class _Link extends StateNotifier<SerialLinkStatus>
    implements SerialLinkNotifier {
  _Link(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDownlink extends SafrDownlink {
  _FakeDownlink(super.ref);

  final rules = <SafrRule>[];
  final deletedRules = <int>[];
  final actions = <SafrAction>[];
  final deletedActions = <int>[];
  final identified = <String>[];
  final places = <(String, int, int)>[];
  final labels = <(SafrLabelKind, int, String)>[];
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

  @override
  Future<void> sendGetDeviceTable({int page = 0}) async {}

  @override
  Future<LifecycleResult> sendSetDeviceIds(
      String mac, int zoneId, int addressId) async {
    places.add((mac, zoneId, addressId));
    return answer;
  }

  @override
  Future<LifecycleResult> sendSetLabel(
      SafrLabelKind kind, int id, String name) async {
    labels.add((kind, id, name));
    return answer;
  }

  @override
  Future<LifecycleResult> sendSetAction(SafrAction action) async {
    actions.add(action);
    return answer;
  }

  @override
  Future<LifecycleResult> sendDelAction(int actionId) async {
    deletedActions.add(actionId);
    return answer;
  }

  @override
  Future<void> sendGetActions({int page = 0}) async {}

  @override
  Future<bool> sendCommand(String dstMac, SafrCommand cmd,
      {List<int> args = const []}) async {
    if (cmd == SafrCommand.identify) identified.add(dstMac);
    return true;
  }
}
