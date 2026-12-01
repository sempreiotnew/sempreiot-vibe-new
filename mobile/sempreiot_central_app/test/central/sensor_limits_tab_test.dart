import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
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
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';
import 'package:sempreiot_central_app/features/central/presentation/screens/system_config_screen.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/sensor_limit_widgets.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/sensor_limits_tab.dart';

/// "Configuração do sistema" → "Limites dos sensores" (phase 4 brief §9.4,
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
  late _FakeDownlink link;

  Future<void> pump(WidgetTester tester, Size size, {int tab = 1}) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    table = StateProvider<LimitTable>((_) => const LimitTable(rev: 1));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          topologyProvider.overrideWithValue(mesh),
          labelIndexProvider.overrideWithValue(const LabelIndex({
            (1, 1): 'Sala de servidores',
            (1, 2): 'Zona A — Térreo',
          })),
          limitTableProvider.overrideWith((ref) => ref.watch(table)),
          serialLinkProvider.overrideWith((ref) => _ConnectedLink()),
          safrDownlinkProvider.overrideWith((ref) => link = _FakeDownlink(ref)),
          safrTrafficProvider.overrideWithValue(SafrTrafficBus()),
          otaPushViewProvider.overrideWithValue(const OtaPushState()),
          // Editing already unlocked: the PIN screen has its own tests.
          configEditorRoleProvider.overrideWith((ref) => EditorRole.admin),
        ],
        child: MaterialApp(home: SystemConfigScreen(initialTab: tab)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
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

  for (final s in sizes.entries) {
    testWidgets('laid out without overflow — ${s.key}', (tester) async {
      await pump(tester, s.value);
      expect(tester.takeException(), isNull);
      expect(find.text('Configuração do sistema'), findsOneWidget);
      expect(find.text('Central conectada (USB)'), findsOneWidget);
      expect(find.text('Sala de servidores'), findsWidgets);
      expect(find.textContaining('fixo pela norma'), findsOneWidget);
      expect(find.byKey(SensorLimitsTab.keySave), findsOneWidget);

      // The zone shows each of its units that measure, never one chart.
      expect(find.byKey(SensorLimitsTab.zoneReadingKey(rack)), findsOneWidget);
      expect(find.byKey(SensorLimitsTab.zoneReadingKey(siren)), findsNothing);
      expect(find.textContaining('Leituras de '), findsNothing);

      // A unit that takes limits, and one that does not.
      await reveal(tester, find.byKey(SensorLimitsTab.unitKey(rack)));
      await tester.tap(find.byKey(SensorLimitsTab.unitKey(rack)));
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Usa o padrão de Sala de servidores'),
          findsOneWidget);
      // No extra step: its fields are there to change at once.
      expect(find.byKey(SensorLimitsTab.keyBack), findsNothing);

      await reveal(tester, find.byKey(SensorLimitsTab.unitKey(siren)));
      await tester.tap(find.byKey(SensorLimitsTab.unitKey(siren)));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('não recebe limites'), findsWidgets);
      expect(tester.takeException(), isNull);

      // The Zonas tab lays out too.
      await tester.tap(find.text('Zonas').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.text('Nova zona'), findsOneWidget);

      // A zone opens in place: every device with its tick, on this screen.
      expect(find.byType(Checkbox), findsNothing);
      await reveal(tester, find.textContaining('toque para escolher').first);
      await tester.tap(find.textContaining('toque para escolher').first);
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.byType(Checkbox), findsWidgets);
    });
  }

  testWidgets('Salvar sends SET_LIMIT; the status follows what came back',
      (tester) async {
    await pump(tester, const Size(1280, 800));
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
    final container =
        ProviderScope.containerOf(tester.element(find.byType(SensorLimitsTab)));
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
  });

  testWidgets('a zone lists its units; a tap opens that unit', (tester) async {
    await pump(tester, const Size(1280, 800));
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
    await tester.tap(find.byKey(SensorLimitsTab.unitKey(rack)));
    await tester.pump(const Duration(milliseconds: 20));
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
  Future<void> sendGetLimits({int page = 0}) async {}
}
