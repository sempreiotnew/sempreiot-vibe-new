import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../../../shared/widgets/app_notice.dart';
import '../../application/central_mirror_viewer.dart';
import '../../application/config_access_provider.dart';
import '../../application/credentials_admin_provider.dart';
import '../../application/device_labels_provider.dart';
import '../../application/sensor_limits_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/limits/sensor_limits.dart';
import '../../domain/readings/temp_reading.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import 'device_avatar.dart';
import 'device_temp_widgets.dart';
import 'editor_gate.dart';
import 'limit_send_sheet.dart';
import 'sensor_limit_widgets.dart';

/// Who unlocked editing on "Automação" (Nível 4 / Master),
/// for as long as the screen is open. Viewing needs nothing.
final configEditorRoleProvider =
    StateProvider.autoDispose<EditorRole?>((_) => null);

/// What the editor shows: a zone's default, a unit, or the units with no
/// zone.
class _Pick {
  const _Pick.zone(int this.zoneId) : mac = null;
  const _Pick.unit(String this.mac) : zoneId = null;

  final int? zoneId;
  final String? mac;

  @override
  bool operator ==(Object other) =>
      other is _Pick && other.zoneId == zoneId && other.mac == mac;

  @override
  int get hashCode => Object.hash(zoneId, mac);
}

/// "Limites dos sensores" (phase 4 brief §9.4, protocol §15): per zone a
/// default, per unit an override; temperature and humidity minimum and
/// maximum with −/+ and on/off; the locked fire row; "Salvar na Central".
/// What is shown as saved is the Central's table, never what was typed; the
/// status line follows the Central and then the units.
class SensorLimitsTab extends ConsumerStatefulWidget {
  const SensorLimitsTab({super.key});

  static const keySave = ValueKey('limits-save');
  static const keyUnzonedToggle = ValueKey('limits-unzoned-toggle');
  static ValueKey<String> zoneToggleKey(int id) =>
      ValueKey('limits-zone-toggle-$id');
  static ValueKey<String> zoneReadingKey(String mac) =>
      ValueKey('limits-zone-reading-$mac');
  static const keyBack = ValueKey('limits-back');
  static const keyEditor = ValueKey('limits-editor');
  static ValueKey<String> zoneKey(int id) => ValueKey('limits-zone-$id');
  static ValueKey<String> unitKey(String mac) => ValueKey('limits-unit-$mac');

  /// Two panes from this width; one column under it.
  static const twoPaneWidth = 720.0;

  @override
  ConsumerState<SensorLimitsTab> createState() => _SensorLimitsTabState();
}

class _SensorLimitsTabState extends ConsumerState<SensorLimitsTab> {
  /// What was typed and not yet held by the Central, per entry. A unit's
  /// draft is also how "limites próprios" starts before it is saved. Kept
  /// here so the list marks them while the editor is closed.
  final _drafts = <LimitTarget, SafrLimitValues>{};

  @override
  Widget build(BuildContext context) {
    final zones = ref.watch(labelIndexProvider).of(SafrLabelKind.zone);
    final nodes = [
      for (final n in ref.watch(topologyProvider))
        if (n.layer != 0 && !n.retired) n,
    ];
    final table = ref.watch(limitTableProvider);
    // The list only: a zone or a unit opens on its own screen, with its
    // limits first and its readings and chart under them (2026-12-02).
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: _WherePane(
            zones: zones,
            nodes: nodes,
            table: table,
            drafts: _drafts,
            pick: null,
            onPick: _open,
          ),
        ),
      ),
    );
  }

  Future<void> _open(_Pick pick) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _LimitEditorPage(pick: pick, drafts: _drafts),
    ));
    if (mounted) setState(() {}); // the drafts it left
  }
}

/// The limits that apply to [node] now, on their own screen — the way in
/// from the unit's menu (2026-12-03): its own entry when it has one, else
/// its zone's default when the Central holds one, else the unit itself
/// (nothing applies yet; limits of its own can be given there).
Route<void> limitEditorRouteFor(TopologyNode node, LimitTable table) {
  final zoneId = node.zoneId ?? 0;
  final byZone = !table.units.containsKey(node.mac) &&
      zoneId != 0 &&
      table.zones.containsKey(zoneId);
  // What is typed there and not saved lives with the screen.
  final drafts = <LimitTarget, SafrLimitValues>{};
  return MaterialPageRoute<void>(
    builder: (_) => _LimitEditorPage(
      pick: byZone ? _Pick.zone(zoneId) : _Pick.unit(node.mac),
      drafts: drafts,
    ),
  );
}

/// One zone's default or one unit's limits, on its own screen: the limits
/// and "Salvar na Central" first, the readings and the chart under them.
class _LimitEditorPage extends ConsumerStatefulWidget {
  const _LimitEditorPage({required this.pick, required this.drafts});

  final _Pick pick;

  /// The tab's drafts, shared.
  final Map<LimitTarget, SafrLimitValues> drafts;

  @override
  ConsumerState<_LimitEditorPage> createState() => _LimitEditorPageState();
}

class _LimitEditorPageState extends ConsumerState<_LimitEditorPage> {
  late _Pick _pick = widget.pick;
  Map<LimitTarget, SafrLimitValues> get _drafts => widget.drafts;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final zones = ref.watch(labelIndexProvider).of(SafrLabelKind.zone);
    final nodes = [
      for (final n in ref.watch(topologyProvider))
        if (n.layer != 0 && !n.retired) n,
    ];
    final table = ref.watch(limitTableProvider);
    // Opened on its own (from a unit's menu), nothing else holds who
    // unlocked editing: kept for as long as this screen is open.
    ref.listen(configEditorRoleProvider, (_, __) {});
    final pick = _pick;
    // Its zone was deleted or its unit removed while this was open.
    final there =
        (pick.zoneId != null && zones.any((z) => z.id == pick.zoneId)) ||
            (pick.mac != null && nodes.any((n) => n.mac == pick.mac));
    return Scaffold(
      appBar: AppBar(title: const Text('Limites dos sensores')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: there
                  ? _editorFor(pick, zones, nodes, table)
                  : const _NothingYet(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _editorFor(_Pick pick, List<SafrLabel> zones, List<TopologyNode> nodes,
      LimitTable table) {
    // The cable — or, on a user's phone, the central and the account's
    // level; an account that only looks has nothing to type either.
    final blocked = ref.watch(configEditBlockProvider);
    final linkUp = blocked == null;
    final editable = ref.watch(configRoleBlockProvider) == null;
    final blockedText = ref.watch(mirrorViewOnlyProvider)
        ? blocked
        : linkUp
            ? null
            : 'Conecte a Central (cabo USB) para salvar.';
    String zoneName(int? id) =>
        zones.where((z) => z.id == id).map((z) => z.name).firstOrNull ??
        'zona $id';

    if (pick.zoneId != null) {
      final target = LimitTarget.zone(pick.zoneId!);
      final stored = table.of(target);
      final reached = ref.watch(limitUnitsProvider(target));
      final someOwn = nodes.any(
          (n) => n.zoneId == pick.zoneId && table.units.containsKey(n.mac));
      return _Editor(
        key: SensorLimitsTab.keyEditor,
        title: zoneName(pick.zoneId),
        subtitle: reached.isEmpty
            ? 'Padrão da zona · nenhum detector desta zona recebe limites'
            : 'Padrão da zona · vale para ${reached.length} '
                '${reached.length == 1 ? 'detector' : 'detectores'}'
                '${someOwn ? ' (menos os que têm limites próprios)' : ''}',
        target: target,
        values: _drafts[target] ?? stored ?? const SafrLimitValues.off(),
        editable: editable,
        dirty: _isDirty(target, stored),
        blocked: blockedText,
        busy: _busy,
        status: ref.watch(limitStatusProvider(target)),
        chartNode: null,
        zoneUnits: [
          for (final n in nodes)
            if (n.zoneId == pick.zoneId && n.takesLimits) n,
        ],
        ownUnits: table.units.keys.toSet(),
        onOpenUnit: (mac) => setState(() => _pick = _Pick.unit(mac)),
        onChanged: (v) => setState(() => _drafts[target] = v),
        onSave: () => _save(target),
        onStatus: () => _openStatus(target),
      );
    }

    final node = nodes.firstWhere((n) => n.mac == pick.mac);
    final target = LimitTarget.unit(node.mac);
    final own = table.of(target);
    final draft = _drafts[target];
    final zoneId = node.zoneId ?? 0;
    final zoneDefault = zoneId == 0 ? null : table.zones[zoneId];
    final hasOwn = own != null || draft != null;
    final title = deviceDisplayName(node);
    if (!node.takesLimits) {
      return _NoCapsNote(title: title, neverSaid: node.caps == null);
    }
    return _Editor(
      key: SensorLimitsTab.keyEditor,
      title: title,
      subtitle: hasOwn
          ? (zoneId == 0
              ? 'Limites próprios · sem zona'
              : 'Limites próprios · substituem o padrão de ${zoneName(zoneId)}')
          : (zoneId == 0
              ? 'Sem zona · sem limites · mude um valor para dar limites '
                  'só a este dispositivo'
              : 'Usa o padrão de ${zoneName(zoneId)} · mude um valor para '
                  'dar limites só a este dispositivo'),
      target: target,
      values: draft ?? own ?? zoneDefault ?? const SafrLimitValues.off(),
      editable: editable,
      dirty: _isDirty(target, own),
      blocked: blockedText,
      busy: _busy,
      status: ref.watch(limitStatusProvider(target)),
      chartNode: node,
      hasTemp: node.caps! & SafrCaps.temperature != 0,
      hasHumidity: node.caps! & SafrCaps.humidity != 0,
      action: hasOwn
          ? _HeaderAction(
              key: SensorLimitsTab.keyBack,
              text: zoneId == 0
                  ? 'Remover limites próprios'
                  : 'Voltar ao padrão da zona',
              primary: false,
              onTap: linkUp || own == null ? () => _backToZone(target) : null,
            )
          : null,
      onChanged: (v) => setState(() => _drafts[target] = v),
      onSave: () => _save(target),
      onStatus: () => _openStatus(target),
    );
  }

  /// Something typed that the Central does not hold. A zone with no entry
  /// and nothing switched on is not a change.
  bool _isDirty(LimitTarget t, SafrLimitValues? stored) {
    final d = _drafts[t];
    if (d == null) return false;
    if (stored == null) return !t.isZone || !d.isOff;
    return d != stored;
  }

  Future<EditorRole?> _role() async {
    final held = ref.read(configEditorRoleProvider);
    if (held != null) return held;
    final role = await requestEditorRole(
      context,
      subtitle: 'Digite o PIN Master ou o PIN de Nível 4\n'
          'para alterar os limites dos sensores.',
    );
    if (role != null && mounted) {
      ref.read(configEditorRoleProvider.notifier).state = role;
    }
    return role;
  }

  void _notice(String text, AppNoticeKind kind) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(appNotice(text, kind: kind));
  }

  Future<void> _save(LimitTarget target) async {
    final values = _drafts[target];
    if (values == null) return;
    if (!values.isValid) {
      _notice('Valores fora do permitido.', AppNoticeKind.warning);
      return;
    }
    final role = await _role();
    if (role == null || !mounted) return;
    await _sendAndFollow(
      target,
      () => ref.read(limitSaveProvider.notifier).save(target, values, role),
    );
  }

  /// What the confirmation sheet is titled: the zone's or the device's name.
  String _targetTitle(LimitTarget target) {
    if (target.isZone) {
      return ref
              .read(labelIndexProvider)
              .of(SafrLabelKind.zone)
              .where((z) => z.id == target.zoneId)
              .map((z) => z.name)
              .firstOrNull ??
          'zona ${target.zoneId}';
    }
    final node = ref
        .read(topologyProvider)
        .where((n) => n.mac == target.mac)
        .firstOrNull;
    return node == null ? target.mac! : deviceDisplayName(node);
  }

  /// Sends, and shows the sheet with every device the save reaches: one
  /// check when the Central is sending it the limits, two when the device
  /// confirmed. All confirmed: the sheet closes and the notice says so.
  /// A failure is said in the sheet, with "Tentar de novo".
  Future<void> _sendAndFollow(
      LimitTarget target, Future<Object?> Function() send) async {
    setState(() => _busy = true);
    // Not awaited here: the sheet shows the sending itself.
    final sending = send().whenComplete(() {
      if (mounted) setState(() => _busy = false);
    });
    await _follow(target, onRetry: () async {
      await send();
    });
    await sending;
  }

  /// The status line: the same sheet, where the save stands now. A save of
  /// this session goes on being followed; with none it only shows what the
  /// Central and the devices say.
  Future<void> _openStatus(LimitTarget target) => _follow(
        target,
        onRetry: () async {
          final save = ref.read(limitSaveProvider)[target];
          if (save == null) return;
          final role = await _role();
          if (role == null || !mounted) return;
          final saves = ref.read(limitSaveProvider.notifier);
          final values = save.values;
          await (values == null
              ? saves.remove(target, role)
              : saves.save(target, values, role));
        },
      );

  Future<void> _follow(LimitTarget target,
      {required Future<void> Function() onRetry}) async {
    final allConfirmed = await showLimitSendSheet(
      context,
      target: target,
      title: _targetTitle(target),
      onRetry: onRetry,
      onResend: () async {
        final r = await ref.read(limitSaveProvider.notifier).resend(target);
        return r?.ok ?? true;
      },
    );
    if (!allConfirmed || !mounted) return;
    final n = ref
        .read(limitUnitsProvider(target))
        .where((u) => u.boardState != null)
        .length;
    _notice(
      n == 0
          ? 'Limites confirmados pela Central.'
          : n == 1
              ? 'Limites confirmados pela Central e pelo dispositivo.'
              : 'Limites confirmados pela Central e pelos $n dispositivos.',
      AppNoticeKind.success,
    );
  }

  /// "Voltar ao padrão da zona": an own entry the Central holds is deleted
  /// there (DEL_LIMIT); one only typed here is dropped.
  Future<void> _backToZone(LimitTarget target) async {
    final held = ref.read(limitTableProvider).of(target) != null;
    if (!held) {
      setState(() => _drafts.remove(target));
      return;
    }
    final role = await _role();
    if (role == null || !mounted) return;
    setState(() => _drafts.remove(target));
    await _sendAndFollow(
      target,
      () => ref.read(limitSaveProvider.notifier).remove(target, role),
    );
  }
}

/// "Onde": the zones with their summary, each with its devices in a
/// drop-down that starts closed (the picked zone's opens); "Sem zona" last,
/// closed too — it can be a long list.
class _WherePane extends StatefulWidget {
  const _WherePane({
    required this.zones,
    required this.nodes,
    required this.table,
    required this.drafts,
    required this.pick,
    required this.onPick,
  });

  final List<SafrLabel> zones;
  final List<TopologyNode> nodes;
  final LimitTable table;
  final Map<LimitTarget, SafrLimitValues> drafts;
  final _Pick? pick;
  final ValueChanged<_Pick> onPick;

  @override
  State<_WherePane> createState() => _WherePaneState();
}

class _WherePaneState extends State<_WherePane> {
  /// Open drop-downs: zone ids, and 0 for "Sem zona".
  final _open = <int>{};

  @override
  void initState() {
    super.initState();
    final p = widget.pick;
    if (p?.zoneId != null) _open.add(p!.zoneId!);
    if (p?.mac != null) {
      for (final n in widget.nodes) {
        if (n.mac == p!.mac) _open.add(n.zoneId ?? 0);
      }
    }
  }

  void _toggle(int id) => setState(() {
        if (!_open.remove(id)) _open.add(id);
      });

  @override
  Widget build(BuildContext context) {
    final zones = widget.zones;
    final nodes = widget.nodes;
    final table = widget.table;
    final picked = widget.pick;
    final unzoned = [
      for (final n in nodes)
        if ((n.zoneId ?? 0) == 0) n
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Onde',
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Toque numa zona para o padrão dela. Abra a seta para escolher '
            'um dispositivo e dar limites só a ele.',
            style: TextStyle(
                color: context.textSecondary, fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 12),
          if (zones.isEmpty && unzoned.isEmpty)
            Text(
              'Nenhuma zona ainda. Crie as zonas na aba Zonas.',
              style: TextStyle(color: context.textSecondary, fontSize: 13),
            ),
          for (final z in zones) ...[
            _ScopeTile(
              key: SensorLimitsTab.zoneKey(z.id),
              toggleKey: SensorLimitsTab.zoneToggleKey(z.id),
              title: z.name,
              subtitle: limitSummary(table.zones[z.id]),
              count: nodes.where((n) => n.zoneId == z.id).length,
              open: _open.contains(z.id),
              active: table.zones[z.id]?.isOff == false,
              selected: picked?.zoneId == z.id,
              onTap: () {
                setState(() => _open.add(z.id));
                widget.onPick(_Pick.zone(z.id));
              },
              onToggle: () => _toggle(z.id),
            ),
            if (_open.contains(z.id))
              _UnitList(
                units: [
                  for (final n in nodes)
                    if (n.zoneId == z.id) n
                ],
                table: table,
                drafts: widget.drafts,
                pickedMac: picked?.mac,
                onPick: widget.onPick,
              ),
            const SizedBox(height: 6),
          ],
          if (unzoned.isNotEmpty) ...[
            _ScopeTile(
              toggleKey: SensorLimitsTab.keyUnzonedToggle,
              title: 'Sem zona',
              subtitle: 'sem padrão · cada um só com limites próprios',
              count: unzoned.length,
              open: _open.contains(0),
              active: false,
              selected: false,
              onTap: () => _toggle(0),
              onToggle: () => _toggle(0),
            ),
            if (_open.contains(0))
              _UnitList(
                units: unzoned,
                table: table,
                drafts: widget.drafts,
                pickedMac: picked?.mac,
                onPick: widget.onPick,
              ),
          ],
        ],
      ),
    );
  }
}

class _ScopeTile extends StatelessWidget {
  const _ScopeTile({
    super.key,
    required this.toggleKey,
    required this.title,
    required this.subtitle,
    required this.count,
    required this.open,
    required this.active,
    required this.selected,
    required this.onTap,
    required this.onToggle,
  });

  final Key toggleKey;
  final String title;
  final String subtitle;

  /// How many devices its drop-down holds.
  final int count;
  final bool open;
  final bool active;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.secondary.withValues(alpha: 0.10)
          : context.bgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? AppColors.secondary : context.borderColor,
          width: selected ? 2 : 0.8,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: active
                              ? context.textPrimary
                              : context.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  key: toggleKey,
                  onPressed: onToggle,
                  style: TextButton.styleFrom(
                    foregroundColor: context.textSecondary,
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  iconAlignment: IconAlignment.end,
                  icon: Icon(
                    open
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 22,
                  ),
                  label: Text(
                    '$count',
                    semanticsLabel:
                        '$count ${count == 1 ? 'dispositivo' : 'dispositivos'}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The units of the open zone: the ones that take limits first, each
/// "limites próprios" / "padrão"; the others greyed — they cannot.
class _UnitList extends StatelessWidget {
  const _UnitList({
    required this.units,
    required this.table,
    required this.drafts,
    required this.pickedMac,
    required this.onPick,
  });

  final List<TopologyNode> units;
  final LimitTable table;
  final Map<LimitTarget, SafrLimitValues> drafts;
  final String? pickedMac;
  final ValueChanged<_Pick> onPick;

  @override
  Widget build(BuildContext context) {
    final sorted = [...units]..sort((a, b) {
        if (a.takesLimits != b.takesLimits) return a.takesLimits ? -1 : 1;
        return deviceDisplayName(a)
            .toLowerCase()
            .compareTo(deviceDisplayName(b).toLowerCase());
      });
    if (sorted.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 0, 2),
        child: Text(
          'Nenhum dispositivo nesta zona.',
          style: TextStyle(color: context.textSecondary, fontSize: 12.5),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(left: 14, top: 4),
      child: Column(
        children: [
          for (final n in sorted)
            _UnitRow(
              key: SensorLimitsTab.unitKey(n.mac),
              node: n,
              own: table.units.containsKey(n.mac) ||
                  drafts.containsKey(LimitTarget.unit(n.mac)),
              selected: pickedMac == n.mac,
              onTap: () => onPick(_Pick.unit(n.mac)),
            ),
        ],
      ),
    );
  }
}

class _UnitRow extends StatelessWidget {
  const _UnitRow({
    super.key,
    required this.node,
    required this.own,
    required this.selected,
    required this.onTap,
  });

  final TopologyNode node;
  final bool own;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final takes = node.takesLimits;
    final tag = !takes
        ? 'não recebe limites'
        : own
            ? 'limites próprios'
            : 'segue a zona · toque para limites próprios';
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected
            ? AppColors.secondary.withValues(alpha: 0.10)
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: selected ? AppColors.secondary : Colors.transparent,
            width: 2,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Opacity(
                opacity: takes ? 1 : 0.55,
                child: Row(
                  children: [
                    DeviceModelAvatar(node: node, size: 44),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            deviceDisplayName(node),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: context.textPrimary, fontSize: 14),
                          ),
                          Text(
                            tag,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: own && takes
                                  ? AppColors.secondary
                                  : context.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One unit of the zone being edited: the model with its LED, its name,
/// what it measures now and its active limit warnings.
class _ZoneUnitReading extends StatelessWidget {
  const _ZoneUnitReading({
    super.key,
    required this.node,
    required this.own,
    required this.onTap,
  });

  final TopologyNode node;
  final bool own;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final caps = node.caps ?? 0;
    final readings = [
      if (caps & SafrCaps.temperature != 0 && node.tempTenths != null)
        tempText(node.tempTenths!),
      if (caps & SafrCaps.humidity != 0 && node.humidityPct != null)
        humidityText(node.humidityPct!),
    ];
    final warnings = limitWarningList(node.limitWarnings);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: context.textSecondary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Row(
                children: [
                  DeviceModelAvatar(node: node, size: 44),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          deviceDisplayName(node),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: context.textPrimary, fontSize: 14.5),
                        ),
                        Text(
                          own ? 'limites próprios' : 'segue a zona',
                          style: TextStyle(
                            color: own
                                ? AppColors.secondary
                                : context.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        if (warnings.isNotEmpty ||
                            node.soundingWord != null) ...[
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              for (final w in warnings)
                                LimitWarningPill(w, compact: true),
                              // Its sounder, by its own word (§7.3).
                              if (SounderPill.of(node, compact: true)
                                  case final pill?)
                                pill,
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    readings.isEmpty ? 'sem leitura' : readings.join(' · '),
                    style: TextStyle(
                      color: readings.isEmpty
                          ? context.textSecondary
                          : context.textPrimary,
                      fontSize: readings.isEmpty ? 13 : 15.5,
                      fontWeight:
                          readings.isEmpty ? FontWeight.w400 : FontWeight.w600,
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      color: context.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderAction {
  const _HeaderAction({
    required this.key,
    required this.text,
    required this.primary,
    required this.onTap,
  });
  final Key key;
  final String text;
  final bool primary;
  final VoidCallback? onTap;
}

/// The editor of one entry.
class _Editor extends StatelessWidget {
  const _Editor({
    super.key,
    required this.title,
    required this.subtitle,
    required this.target,
    required this.values,
    required this.editable,
    required this.dirty,
    required this.blocked,
    required this.busy,
    required this.status,
    required this.chartNode,
    required this.onChanged,
    required this.onSave,
    required this.onStatus,
    this.hasTemp = true,
    this.hasHumidity = true,
    this.action,
    this.zoneUnits,
    this.ownUnits = const {},
    this.onOpenUnit,
  });

  /// A zone: its units that measure, one row each (never one unit's chart
  /// standing for the zone). Null for a unit, which draws its own chart.
  final List<TopologyNode>? zoneUnits;
  final Set<String> ownUnits;
  final ValueChanged<String>? onOpenUnit;

  final String title;
  final String subtitle;
  final LimitTarget target;
  final SafrLimitValues values;

  /// False: a unit that follows its zone — its values are shown, greyed.
  final bool editable;
  final bool dirty;

  /// Why nothing can be saved now; null = it can.
  final String? blocked;
  final bool busy;
  final LimitSaveStatus? status;
  final TopologyNode? chartNode;
  final ValueChanged<SafrLimitValues> onChanged;
  final VoidCallback onSave;

  /// The status line: the sending sheet, as it stands.
  final VoidCallback onStatus;

  /// The unit has the sensor (a zone: always true).
  final bool hasTemp;
  final bool hasHumidity;
  final _HeaderAction? action;

  @override
  Widget build(BuildContext context) {
    final sending = status?.phase == LimitSavePhase.sending;
    final canSave = editable && dirty && blocked == null && !busy && !sending;

    final temp = _tempCard();
    final hum = _humCard();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: context.textPrimary,
                      fontSize: 21,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style:
                        TextStyle(color: context.textSecondary, fontSize: 14),
                  ),
                ],
              ),
            ),
            if (action case final a?)
              a.primary
                  ? OutlinedButton(
                      key: a.key,
                      onPressed: a.onTap,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.secondary,
                        side: const BorderSide(color: AppColors.secondary),
                        minimumSize: const Size(0, 44),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(a.text),
                    )
                  : OutlinedButton(
                      key: a.key,
                      onPressed: busy ? null : a.onTap,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.textPrimary,
                        side: BorderSide(color: context.borderColor),
                        minimumSize: const Size(0, 44),
                        shape: const StadiumBorder(),
                      ),
                      child: Text(a.text),
                    ),
          ],
        ),
        const SizedBox(height: 14),
        Opacity(
          opacity: editable ? 1 : 0.55,
          child: LayoutBuilder(builder: (context, c) {
            if (c.maxWidth >= 560) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: temp),
                  const SizedBox(width: 14),
                  Expanded(child: hum),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [temp, const SizedBox(height: 12), hum],
            );
          }),
        ),
        // Salvar stays beside the limits: nothing to scroll past.
        const SizedBox(height: 16),
        Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            if (status case final s?)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: LimitStatusLine(status: s, onTap: onStatus),
              ),
            FilledButton.icon(
              key: SensorLimitsTab.keySave,
              onPressed: canSave ? onSave : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.secondary,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 48),
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 22),
              ),
              icon: const Icon(Icons.save_alt_rounded, size: 20),
              label: const Text('Salvar na Central'),
            ),
          ],
        ),
        if (blocked case final why?) ...[
          const SizedBox(height: 10),
          Text(
            why,
            style: const TextStyle(color: AppColors.trouble, fontSize: 13),
          ),
        ],
        const SizedBox(height: 14),
        const FireRuleNotice(),
        if (zoneUnits case final units? when units.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Leituras agora, por dispositivo · toque em um para ver o '
            'gráfico e os limites dele',
            style: TextStyle(color: context.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          for (final n in units)
            _ZoneUnitReading(
              key: SensorLimitsTab.zoneReadingKey(n.mac),
              node: n,
              own: ownUnits.contains(n.mac),
              onTap: () => onOpenUnit?.call(n.mac),
            ),
        ],
        if (chartNode case final n?) ...[
          const SizedBox(height: 16),
          Text(
            'Leituras de ${deviceDisplayName(n)} · as linhas tracejadas são '
            'os limites que a Central confirmou',
            style: TextStyle(color: context.textSecondary, fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          DeviceTempSection(node: n),
        ],
        const SizedBox(height: 12),
        Text(
          'Passou do limite: aviso "Temperatura alta / baixa" ou "Umidade '
          'alta / baixa" — não é incêndio, não precisa de rearme e some '
          'sozinho quando a leitura volta ao normal.',
          style: TextStyle(
              color: context.textSecondary, fontSize: 12.5, height: 1.4),
        ),
      ],
    );
  }

  Widget _tempCard() {
    final v = values;
    final on = v.tempOn && hasTemp;
    final live = editable && on;
    VoidCallback? step(bool ok, SafrLimitValues Function() next) =>
        live && ok ? () => onChanged(next()) : null;
    return LimitPairCard(
      title: 'Temperatura',
      on: on,
      onToggle: editable && hasTemp
          ? (x) => onChanged((x ? v.normalised() : v).copyWith(tempOn: x))
          : null,
      min: LimitStepper(
        label: 'Mínimo',
        value: '${limitTempText(v.tMinTenths)} °C',
        minusLabel: 'Diminuir mínimo de temperatura',
        plusLabel: 'Aumentar mínimo de temperatura',
        onMinus: step(v.canLowerTempMin, () => v.stepTempMin(-1)),
        onPlus: step(v.canRaiseTempMin, () => v.stepTempMin(1)),
      ),
      max: LimitStepper(
        label: 'Máximo',
        value: '${limitTempText(v.tMaxTenths)} °C',
        minusLabel: 'Diminuir máximo de temperatura',
        plusLabel: 'Aumentar máximo de temperatura',
        onMinus: step(v.canLowerTempMax, () => v.stepTempMax(-1)),
        onPlus: step(v.canRaiseTempMax, () => v.stepTempMax(1)),
      ),
      hint: !hasTemp
          ? 'Este detector não mede temperatura.'
          : on
              ? 'Máximo até 55 °C: acima disso o alarme de incêndio já atua.'
              : 'Desligado: só o alarme de incêndio vale.',
      hintWarns: on && v.tMaxTenths >= safrLimitTempHiTenths,
    );
  }

  Widget _humCard() {
    final v = values;
    final on = v.humOn && hasHumidity;
    final live = editable && on;
    VoidCallback? step(bool ok, SafrLimitValues Function() next) =>
        live && ok ? () => onChanged(next()) : null;
    return LimitPairCard(
      title: 'Umidade',
      on: on,
      onToggle: editable && hasHumidity
          ? (x) => onChanged((x ? v.normalised() : v).copyWith(humOn: x))
          : null,
      min: LimitStepper(
        label: 'Mínimo',
        value: '${v.hMin} %',
        minusLabel: 'Diminuir mínimo de umidade',
        plusLabel: 'Aumentar mínimo de umidade',
        onMinus: step(v.canLowerHumMin, () => v.stepHumMin(-1)),
        onPlus: step(v.canRaiseHumMin, () => v.stepHumMin(1)),
      ),
      max: LimitStepper(
        label: 'Máximo',
        value: '${v.hMax} %',
        minusLabel: 'Diminuir máximo de umidade',
        plusLabel: 'Aumentar máximo de umidade',
        onMinus: step(v.canLowerHumMax, () => v.stepHumMax(-1)),
        onPlus: step(v.canRaiseHumMax, () => v.stepHumMax(1)),
      ),
      hint: !hasHumidity
          ? 'Este detector não mede umidade.'
          : on
              ? 'Máximo até 95 %: acima disso o detector já avisa '
                  '"Sensor molhado".'
              : 'Desligado: sem aviso de umidade.',
      hintWarns: on && v.hMax >= safrLimitHumHi,
    );
  }
}

class _NothingYet extends StatelessWidget {
  const _NothingYet();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Column(
          children: [
            Icon(Icons.thermostat_auto_rounded,
                size: 40, color: context.textSecondary.withValues(alpha: 0.5)),
            const SizedBox(height: 12),
            Text(
              'Nenhuma zona e nenhum dispositivo ainda.',
              textAlign: TextAlign.center,
              style: TextStyle(color: context.textSecondary, fontSize: 14),
            ),
            const SizedBox(height: 16),
            const FireRuleNotice(),
          ],
        ),
      );
}

/// A unit that states no temperature or humidity sensor (CAPS, protocol
/// §7.11): the Central never sends it limits (§15.4).
class _NoCapsNote extends StatelessWidget {
  const _NoCapsNote({required this.title, required this.neverSaid});
  final String title;

  /// The unit never stated what it has (firmware before v3.17), as opposed
  /// to stating it has no such sensor.
  final bool neverSaid;

  @override
  Widget build(BuildContext context) => Column(
        key: SensorLimitsTab.keyEditor,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 21,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            neverSaid
                ? 'Este dispositivo ainda não disse à Central se tem sensor '
                    'de temperatura ou umidade. Isso vem com o firmware '
                    'novo: atualize o dispositivo e os limites aparecem '
                    'aqui.'
                : 'Este dispositivo não tem sensor de temperatura nem de '
                    'umidade: não recebe limites.',
            style: TextStyle(
                color: context.textSecondary, fontSize: 14, height: 1.4),
          ),
          const SizedBox(height: 16),
          const FireRuleNotice(),
        ],
      );
}
