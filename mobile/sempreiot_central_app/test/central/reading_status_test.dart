import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/core/theme/app_colors.dart';
import 'package:sempreiot_central_app/features/central/application/safr_traffic_provider.dart';
import 'package:sempreiot_central_app/features/central/application/topology_provider.dart';
import 'package:sempreiot_central_app/features/central/domain/readings/reading_status.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/device_avatar.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/device_limit_aura.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/mesh_legend.dart';
import 'package:sempreiot_central_app/features/central/presentation/widgets/reading_status_icon.dart';

/// A unit's temperature and humidity against the user's limits, drawn
/// (2026-12-09): the status from the unit's own warnings, its colours and
/// fill, and the aura around a unit over a limit (2026-12-10).
void main() {
  const unit = '5A:46:52:00:00:03';
  final seen = DateTime.utc(2026, 12, 9, 12);

  TopologyNode node({
    int? temp = 245,
    int? humidity = 50,
    int limits = 0,
    bool online = true,
    bool alarm = false,
    int layer = 2,
  }) =>
      TopologyNode(
        mac: unit,
        role: SafrNodeRole.node,
        layer: layer,
        parentMac: null,
        rssi: -60,
        batteryPct: null,
        online: online,
        lastSeenAt: seen,
        alarmLatched: alarm,
        alarmLatchedAt: alarm ? seen : null,
        tempTenths: temp,
        humidityPct: humidity,
        readingAt: temp == null ? null : seen,
        limitWarnings: limits,
      );

  group('the status', () {
    test('from the unit\'s own warnings, one per reading', () {
      ReadingStatus of(int bits) => ReadingStatus.of(
          tempTenths: 245, humidityPct: 50, limitWarnings: bits);
      expect(of(0).temperature, ReadingLevel.ok);
      expect(of(0).humidity, ReadingLevel.ok);
      expect(of(0).crossed, isFalse);
      expect(of(safrLimitWarnTempHigh).temperature, ReadingLevel.high);
      expect(of(safrLimitWarnTempLow).temperature, ReadingLevel.low);
      expect(of(safrLimitWarnHumHigh).humidity, ReadingLevel.high);
      expect(of(safrLimitWarnHumLow).humidity, ReadingLevel.low);
      final both = of(safrLimitWarnTempHigh | safrLimitWarnHumLow);
      expect(both.temperature, ReadingLevel.high);
      expect(both.humidity, ReadingLevel.low);
      expect(both.crossed, isTrue);
    });

    test('no sensor: nothing — and each reading on its own', () {
      final none = ReadingStatus.of(
          tempTenths: null, humidityPct: null, limitWarnings: 0);
      expect(none.isEmpty, isTrue);
      final tempOnly = ReadingStatus.of(
          tempTenths: 245,
          humidityPct: null,
          limitWarnings: safrLimitWarnHumHigh);
      expect(tempOnly.temperature, ReadingLevel.ok);
      expect(tempOnly.humidity, isNull);
      expect(tempOnly.crossed, isFalse);
    });

    test('the words', () {
      expect(readingStatusWords(ReadingKind.temperature, ReadingLevel.high),
          'Temperatura alta');
      expect(readingStatusWords(ReadingKind.temperature, ReadingLevel.low),
          'Temperatura baixa');
      expect(readingStatusWords(ReadingKind.humidity, ReadingLevel.ok),
          'Umidade normal');
    });

    test('the fill: full when high, half when normal, nearly empty when low',
        () {
      expect(readingFillOf(ReadingLevel.high), 1);
      expect(readingFillOf(ReadingLevel.ok), 0.5);
      expect(readingFillOf(ReadingLevel.low), lessThan(0.2));
    });
  });

  Future<void> pump(WidgetTester tester, Widget child,
      {bool reduceMotion = false}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [safrTrafficProvider.overrideWithValue(SafrTrafficBus())],
      child: MaterialApp(
        theme: ThemeData.dark(),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));
  }

  group('the pictures', () {
    test('one per reading and status, all in the bundle', () {
      final assets = {
        for (final k in ReadingKind.values)
          for (final l in ReadingLevel.values) readingIconAsset(k, l),
        readingIconAsset(ReadingKind.temperature, ReadingLevel.ok, alarm: true),
      };
      expect(assets, hasLength(7));
      for (final a in assets) {
        expect(File(a).existsSync(), isTrue, reason: a);
      }
      // a heat alarm is the thermometer's alone
      expect(
          readingIconAsset(ReadingKind.humidity, ReadingLevel.ok, alarm: true),
          readingIconAsset(ReadingKind.humidity, ReadingLevel.ok));
    });
  });

  group('the colours', () {
    testWidgets('green / blue normal, orange high, yellow low — never red',
        (tester) async {
      await pump(tester, const SizedBox());
      final ctx = tester.element(find.byType(SizedBox).first);
      Color c(ReadingKind k, ReadingLevel l) => readingLevelColor(ctx, k, l);
      expect(c(ReadingKind.temperature, ReadingLevel.ok), AppColors.success);
      expect(c(ReadingKind.humidity, ReadingLevel.ok), AppColors.info);
      for (final k in ReadingKind.values) {
        expect(c(k, ReadingLevel.high), readingHighColor);
        expect(c(k, ReadingLevel.low), readingLowColorDark);
        for (final l in ReadingLevel.values) {
          expect(c(k, l), isNot(AppColors.error));
        }
      }
    });
  });

  group('the aura around the unit', () {
    final aura = find.byKey(DeviceLimitAura.auraKey);
    double opacity(WidgetTester tester) =>
        tester.widget<FadeTransition>(aura).opacity.value;

    testWidgets('inside the limits: nothing, and no icon on the picture',
        (tester) async {
      await pump(tester, DeviceAvatar(node: node()));
      expect(aura, findsNothing);
      expect(find.byType(ReadingStatusIcon), findsNothing);
      // Nothing moves: the screen settles.
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a limit crossed: it breathes, soft — never gone, never red',
        (tester) async {
      await pump(
          tester, DeviceAvatar(node: node(limits: safrLimitWarnTempHigh)));
      expect(aura, findsOneWidget);
      final seen = <double>[];
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        seen.add(opacity(tester));
      }
      // one breath in 3.2 s: from faint to full and back
      expect(seen.reduce((a, b) => a < b ? a : b),
          closeTo(DeviceLimitAura.minOpacity, 0.05));
      expect(seen.reduce((a, b) => a > b ? a : b), closeTo(1.0, 0.05));
      expect(seen.every((o) => o >= DeviceLimitAura.minOpacity - 1e-9), isTrue);
      // around the unit, past its edge on every side
      final avatar = tester.getRect(find.byType(DeviceAvatar));
      final glow = tester.getRect(aura);
      expect(glow.center, avatar.center);
      expect(glow.width,
          closeTo(avatar.width * (1 + 2 * DeviceLimitAura.spread), 0.01));
      // Gone from the screen: it stops with it.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 4));
      expect(tester.takeException(), isNull);
    });

    Color glowColor(WidgetTester tester) => ((tester
                .widget<DecoratedBox>(find.descendant(
                    of: aura, matching: find.byType(DecoratedBox)))
                .decoration as BoxDecoration)
            .gradient as RadialGradient)
        .colors
        .first
        .withValues(alpha: 1);

    testWidgets('orange above a maximum, yellow below a minimum; orange wins',
        (tester) async {
      for (final (bits, color) in [
        (safrLimitWarnTempHigh, readingHighColor),
        (safrLimitWarnHumHigh, readingHighColor),
        (safrLimitWarnTempLow, readingLowColorDark),
        (safrLimitWarnHumLow, readingLowColorDark),
        (safrLimitWarnTempLow | safrLimitWarnHumHigh, readingHighColor),
      ]) {
        await pump(tester, DeviceAvatar(node: node(limits: bits)));
        expect(glowColor(tester), color, reason: 'bits $bits');
        expect(glowColor(tester), isNot(AppColors.error));
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('reduced motion: a still glow', (tester) async {
      await pump(
          tester, DeviceAvatar(node: node(limits: safrLimitWarnTempHigh)),
          reduceMotion: true);
      await tester.pumpAndSettle();
      expect(opacity(tester), DeviceLimitAura.stillOpacity);
    });

    testWidgets('none: no sensor, not heard, in alarm, the central',
        (tester) async {
      for (final n in [
        node(temp: null, humidity: null, limits: safrLimitWarnTempHigh),
        node(online: false, limits: safrLimitWarnTempHigh),
        node(alarm: true, limits: safrLimitWarnTempHigh),
        node(layer: 0, limits: safrLimitWarnTempHigh),
      ]) {
        expect(DeviceLimitAura.levelFor(n), isNull);
        await pump(tester, DeviceAvatar(node: n));
        expect(aura, findsNothing);
      }
    });
  });

  group('Rede\'s legend', () {
    testWidgets('counts the units over a limit, only when there are some',
        (tester) async {
      await pump(tester, MeshLegend(nodes: [node()]));
      expect(find.byKey(MeshLegend.crossedKey), findsNothing);
      await pump(
          tester, MeshLegend(nodes: [node(limits: safrLimitWarnHumLow)]));
      expect(find.text('1 fora do limite'), findsOneWidget);
    });
  });
}
