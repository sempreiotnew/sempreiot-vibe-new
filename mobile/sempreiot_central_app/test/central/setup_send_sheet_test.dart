import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/database/app_database.dart';
import 'package:sempreiot_central_app/features/central/application/cause_rules_provider.dart';
import 'package:sempreiot_central_app/features/central/application/credentials_admin_provider.dart';
import 'package:sempreiot_central_app/features/central/application/device_labels_provider.dart';
import 'package:sempreiot_central_app/features/central/application/ota_push_report.dart';
import 'package:sempreiot_central_app/features/central/application/ota_push_state.dart';
import 'package:sempreiot_central_app/features/central/application/safr_downlink_provider.dart';
import 'package:sempreiot_central_app/features/central/application/safr_traffic_provider.dart';
import 'package:sempreiot_central_app/features/central/application/sensor_limits_provider.dart';
import 'package:sempreiot_central_app/features/central/application/setup_save_provider.dart';
import 'package:sempreiot_central_app/features/central/application/topology_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/limits/sensor_limits.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/cause_rules.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/table_send_sheet.dart';

/// Zones, endereçamentos, names, places, retiring and removing: the same
/// sheet as the rules, confirmed only by the Central's own table.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  const a = '5A:46:52:00:00:01';

  TopologyNode unit({
    String name = 'Hall',
    int zone = 0,
    SafrDeviceState? state = SafrDeviceState.online,
  }) =>
      TopologyNode(
        mac: a,
        role: SafrNodeRole.node,
        layer: 2,
        parentMac: null,
        rssi: -60,
        batteryPct: null,
        online: true,
        lastSeenAt: DateTime.now().toUtc(),
        alarmLatched: false,
        name: name,
        zoneId: zone,
        boardState: state,
      );

  late StateProvider<List<TopologyNode>> nodes;
  late StateProvider<LabelIndex> labels;
  late _FakeLink link;
  late ProviderContainer container;

  SetupSaveController saves() => container.read(setupSaveProvider.notifier);

  /// Opens the sheet over an empty screen with [items].
  Future<void> open(WidgetTester tester, List<TableSendItem> Function() items,
      {Size size = const Size(1280, 800)}) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    nodes = StateProvider((_) => [unit()]);
    labels = StateProvider((_) => const LabelIndex({(1, 1): 'Térreo'}));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        topologyProvider.overrideWith((ref) => ref.watch(nodes)),
        labelIndexProvider.overrideWith((ref) => ref.watch(labels)),
        ruleTableProvider.overrideWith((ref) => const RuleTable(rev: 1)),
        limitTableProvider.overrideWith((ref) => const LimitTable(rev: 1)),
        safrDownlinkProvider.overrideWith((ref) => link = _FakeLink(ref)),
        safrTrafficProvider.overrideWithValue(SafrTrafficBus()),
        otaPushViewProvider.overrideWithValue(const OtaPushState()),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(builder: (context) {
            return TextButton(
              onPressed: () => showTableSendSheet(context,
                  title: 'Enviando',
                  note: placeSendNote,
                  saves: setupSaveProvider,
                  items: items()),
              child: const Text('abrir'),
            );
          }),
        ),
      ),
    ));
    container =
        ProviderScope.containerOf(tester.element(find.byType(TextButton)));
    container.read(safrDownlinkProvider);
    await tester.tap(find.text('abrir'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  String row(WidgetTester tester, SetupKey key) =>
      tester.widget<Text>(find.byKey(TableSendSheet.itemTextKey(key))).data!;

  Future<void> gone(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.byType(TableSendSheet), findsNothing);
  }

  const accepted = 'a Central aceitou · conferindo a tabela';
  const place = SetupKey.unit(SetupWhat.place, a);

  testWidgets(
      'a zone change: one check on the ACK, the table asked for, two checks '
      'only when it holds the change', (tester) async {
    await open(
        tester,
        () => [
              TableSendItem(
                  id: place,
                  title: 'Hall',
                  node: unit(),
                  send: () => saves().place(a, 1, 0, EditorRole.admin)),
            ]);
    expect(link.sent, ['place 1 0']);
    expect(row(tester, place), accepted);
    expect(link.tablesAsked, 0);
    await tester.pump(const Duration(milliseconds: 350));
    expect(link.tablesAsked, 1);
    // A table that does not hold it confirms nothing.
    saves().deviceTableArrived();
    await tester.pump(const Duration(milliseconds: 50));
    expect(row(tester, place), accepted);
    container.read(nodes.notifier).state = [unit(zone: 1)];
    await tester.pump();
    await gone(tester);
  });

  testWidgets(
      'the same value again is confirmed by the Central\'s table, never by '
      'this tablet\'s copy', (tester) async {
    const key = SetupKey.unit(SetupWhat.name, a);
    await open(
        tester,
        () => [
              TableSendItem(
                  id: key,
                  title: 'Hall',
                  send: () => saves().rename(a, 'Hall', EditorRole.admin)),
            ]);
    expect(row(tester, key), accepted);
    saves().deviceTableArrived();
    await tester.pump();
    await gone(tester);
  });

  testWidgets('no table at all: said, with "Tentar de novo"', (tester) async {
    await open(
        tester,
        () => [
              TableSendItem(
                  id: place,
                  title: 'Hall',
                  send: () => saves().place(a, 1, 0, EditorRole.admin)),
            ]);
    await tester.pump(const Duration(milliseconds: 350));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 5));
    }
    await tester.pump(const Duration(milliseconds: 50));
    expect(link.tablesAsked, 3);
    expect(row(tester, place), contains('não devolveu a tabela'));
    expect(find.byKey(TableSendSheet.keyRetry), findsOneWidget);
  });

  testWidgets('a zone in use: the Central refuses, the row says why',
      (tester) async {
    const key = SetupKey.label(SafrLabelKind.zone, 1);
    await open(
        tester,
        () => [
              TableSendItem(
                  id: key,
                  title: 'Térreo',
                  deleting: true,
                  send: () {
                    link.answer =
                        const LifecycleResult(false, SafrAckDetail.inUse);
                    container.read(nodes.notifier).state = [unit(zone: 1)];
                    return saves()
                        .deleteLabel(SafrLabelKind.zone, 1, EditorRole.admin);
                  }),
            ],
        size: const Size(640, 360));
    expect(row(tester, key), 'a Central recusou: ainda está em 1 dispositivo');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'several at once: a refusal does not stop the others, no answer does',
      (tester) async {
    List<TableSendItem> items() => [
          for (final id in [1, 2, 3])
            TableSendItem(
                id: SetupKey.label(SafrLabelKind.zone, id),
                title: 'Zona $id',
                send: () {
                  link.answer = switch (id) {
                    1 => const LifecycleResult(false, SafrAckDetail.tableFull),
                    _ => const LifecycleResult(false, null),
                  };
                  return saves().saveLabel(
                      SafrLabelKind.zone, id, 'Zona $id', EditorRole.admin);
                }),
        ];
    await open(tester, items);
    expect(link.sent, ['label 1', 'label 2']);
    expect(row(tester, const SetupKey.label(SafrLabelKind.zone, 1)),
        contains('recusou'));
    expect(row(tester, const SetupKey.label(SafrLabelKind.zone, 2)),
        contains('não respondeu'));
    expect(
        row(tester, const SetupKey.label(SafrLabelKind.zone, 3)), 'aguardando');
  });

  testWidgets('removing: retire, then forget; gone from the Central\'s table',
      (tester) async {
    const key = SetupKey.unit(SetupWhat.record, a);
    await open(
        tester,
        () => [
              TableSendItem(
                  id: key,
                  title: 'Hall',
                  deleting: true,
                  node: unit(),
                  send: () => saves().remove(a, EditorRole.admin)),
            ]);
    await tester.pump(const Duration(milliseconds: 50));
    expect(link.sent, ['retire', 'forget']);
    expect(row(tester, key), accepted);
    container.read(nodes.notifier).state = const [];
    await tester.pump();
    expect(row(tester, key), accepted);
    saves().deviceTableArrived();
    await tester.pump();
    await gone(tester);
  });

  test('a name is measured in bytes', () {
    expect(safrNameTooLong('a' * 32), isFalse);
    expect(safrNameTooLong('ã' * 17), isTrue);
  });
}

class _FakeLink extends SafrDownlink {
  _FakeLink(super.ref);

  final sent = <String>[];
  int tablesAsked = 0;
  var answer = const LifecycleResult(true, SafrAckDetail.none);

  Future<LifecycleResult> _say(String what) async {
    sent.add(what);
    return answer;
  }

  @override
  Future<void> sendGetDeviceTable({int page = 0}) async => tablesAsked++;
  @override
  Future<LifecycleResult> sendSetDevice(String mac, String name) =>
      _say('name $name');
  @override
  Future<LifecycleResult> sendSetDeviceIds(
          String mac, int zoneId, int addressId) =>
      _say('place $zoneId $addressId');
  @override
  Future<LifecycleResult> sendSetLabel(
          SafrLabelKind kind, int id, String name) =>
      _say('label $id');
  @override
  Future<LifecycleResult> sendDelLabel(SafrLabelKind kind, int id) =>
      _say('del label $id');
  @override
  Future<LifecycleResult> sendRetireDevice(String mac) => _say('retire');
  @override
  Future<LifecycleResult> sendForgetDevice(String mac) => _say('forget');
}
