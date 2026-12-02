import '../limits/sensor_limits.dart';
import '../rules/cause_rules.dart';

/// Why the Central refuses to delete a zone (protocol §7.6 DEL_LABEL,
/// `DETAIL 0x08` in use), in the installer's words. The Central answers
/// with one code for three reasons; the tablet holds the same tables and
/// says which one it is:
///
/// - the zone still has sensor limits (§15.3),
/// - a rule names it as its cause or as an output (§14.3),
/// - a unit is still in it — and when this tablet lists none, the Central
///   holds one this tablet does not show (a unit it was told of and never
///   heard): "Sincronizar com a Central" on Rede brings it.
///
/// A removed unit never holds a zone in place (the Central lets it go when
/// the zone is deleted).
String zoneInUseWords({
  required int zoneId,
  required String zoneName,
  required LimitTable limits,
  required RuleTable rules,
  required int unitsShown,
}) {
  final reasons = <String>[
    // An entry with both pairs off limits nothing and holds nothing.
    if (limits.zones[zoneId]?.isOff == false)
      'ainda tem limites de sensor (Configuração do sistema › Limites)',
    if (rules.rules.any((r) =>
        (r.cause.isZone && r.cause.zoneId == zoneId) ||
        r.effects.any((e) => e.isZone && e.zoneId == zoneId)))
      'uma regra ainda usa esta zona (Configuração do sistema › O que acontece)',
    if (unitsShown > 0)
      'ainda está em $unitsShown dispositivo${unitsShown == 1 ? '' : 's'}',
  ];
  if (reasons.isEmpty) {
    return 'A Central ainda tem um dispositivo em "$zoneName" que este '
        'tablet não mostra. Em Rede, toque em "Sincronizar com a placa" e '
        'tire-o da zona.';
  }
  return 'A Central não apagou "$zoneName": ${reasons.join('; ')}.';
}
