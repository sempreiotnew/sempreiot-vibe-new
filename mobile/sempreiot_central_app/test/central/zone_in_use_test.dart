import 'package:flutter_test/flutter_test.dart';
import 'package:sempreiot_central_app/features/central/domain/labels/zone_in_use.dart';
import 'package:sempreiot_central_app/features/central/domain/limits/sensor_limits.dart';
import 'package:sempreiot_central_app/features/central/domain/rules/cause_rules.dart';
import 'package:sempreiot_central_app/features/central/domain/safr/safr_v2_payloads.dart';

/// DEL_LABEL refused "in use" (protocol §7.6, DETAIL 0x08): one code on the
/// wire, three reasons — the tablet says which.
void main() {
  const limit = SafrLimitValues(
      tempOn: true, tMinTenths: 100, tMaxTenths: 250, hMin: 20, hMax: 70);
  SafrRule rule({SafrSelector? cause, List<SafrSelector> effects = const []}) =>
      SafrRule(
        id: 1,
        causeEvent: SafrRuleCause.limit,
        cause: cause ?? const SafrSelector.everywhere(),
        actionId: safrActionAlertId,
        effects: effects,
      );
  String words({
    LimitTable limits = const LimitTable(rev: 1),
    RuleTable rules = const RuleTable(rev: 1),
    int units = 0,
  }) =>
      zoneInUseWords(
          zoneId: 7,
          zoneName: 'Portões',
          limits: limits,
          rules: rules,
          unitsShown: units);

  test('the zone still has limits', () {
    final w = words(limits: const LimitTable(rev: 1, zones: {7: limit}));
    expect(w, contains('limites de sensor'));
    expect(w, isNot(contains('regra')));
    // switched off: an entry that limits nothing is not a reason
    const off = SafrLimitValues(
        tMinTenths: 100, tMaxTenths: 250, hMin: 20, hMax: 70);
    expect(words(limits: const LimitTable(rev: 1, zones: {7: off})),
        isNot(contains('limites de sensor')));
  });

  test('a rule names it, as cause or as output', () {
    expect(
        words(
            rules: RuleTable(
                rev: 1, rules: [rule(cause: const SafrSelector.zone(7))])),
        contains('uma regra ainda usa esta zona'));
    expect(
        words(
            rules: RuleTable(rev: 1, rules: [
          rule(effects: const [SafrSelector.zone(7)])
        ])),
        contains('uma regra ainda usa esta zona'));
    // another zone's rule is not this zone's
    expect(
        words(
            rules: RuleTable(
                rev: 1, rules: [rule(cause: const SafrSelector.zone(8))])),
        contains('não mostra'));
  });

  test('units, and every reason at once', () {
    expect(words(units: 1), contains('ainda está em 1 dispositivo.'));
    final all = words(
        limits: const LimitTable(rev: 1, zones: {7: limit}),
        rules:
            RuleTable(rev: 1, rules: [rule(cause: const SafrSelector.zone(7))]),
        units: 2);
    expect(all, contains('limites de sensor'));
    expect(all, contains('regra'));
    expect(all, contains('2 dispositivos'));
  });

  test(
      'nothing this tablet knows of: the Central holds a unit it does not show',
      () {
    final w = words();
    expect(w, contains('não mostra'));
    expect(w, contains('Sincronizar com a placa'));
  });
}
