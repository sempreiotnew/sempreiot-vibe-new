import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/app_database.dart' show safrBroadcastMac;
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/signal_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../../../core/utils/relative_time.dart';
import '../../application/central_mirror_viewer.dart';
import '../../application/device_command_provider.dart';
import '../../application/device_sound_provider.dart';
import '../../application/device_update_controller.dart';
import '../../application/device_update_source.dart';
import '../../application/root_election_provider.dart';
import '../../application/sensor_limits_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/readings/reading_status.dart';
import '../../domain/readings/temp_reading.dart';
import '../screens/device_readings_screen.dart';
import '../screens/device_settings_screen.dart';
import 'device_avatar.dart';
import '../../application/system_test_provider.dart';
import 'device_command_widgets.dart';
import 'reading_status_icon.dart';
import 'system_test_sheets.dart';
import 'ota_rede_widgets.dart' show firmwareTagText;
import 'sensor_limits_tab.dart' show limitEditorRouteFor;
import '../../../../shared/widgets/app_notice.dart';

/// Screen rect of the widget that owns [context] — the anchor the device
/// popover points at. Accounts for any pan/zoom transform above it.
Rect deviceAnchorOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// The popover a tap on a unit opens (Rede): the unit's 3D model
/// with its live LED, its state and role, the facts an installer glances at
/// (signal, last frame, parent, level, battery, firmware), the commands and
/// "Abrir dispositivo". It points at the unit and stays on screen in either
/// orientation (below, above or beside it, scrolling when short).
///
/// A command closes it: the answer is drawn on the map itself — the packet
/// going down, a check on the CENTRAL when the board takes it, two on the
/// unit when the unit confirms (device_command_provider.dart).
///
/// On a user's phone viewing a central (the mirror) there are the facts,
/// Dispositivo, Identificar, Testar and Reiniciar — asked to the central,
/// which sends them. Testar and Reiniciar are an Administrador's
/// (central-mirror.md §4.10, §4.11): everyone else sees them disabled, and
/// why. Nothing else is commanded from a phone.
Future<void> showDeviceMenu({
  required BuildContext context,
  required WidgetRef ref,
  required TopologyNode node,
  required Rect anchor,
}) async {
  final navigator = Navigator.of(context);
  final action = await showGeneralDialog<_DeviceAction>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Fechar',
    barrierColor: Colors.black.withValues(alpha: 0.18),
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (_, __, ___) => _DevicePopoverRoute(
      mac: node.mac,
      initial: node,
      anchor: anchor,
    ),
    transitionBuilder: (_, animation, __, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    ),
  );
  if (action == null) return;

  switch (action) {
    case _OpenDevice():
      navigator.push(MaterialPageRoute(
        builder: (_) => DeviceSettingsScreen(mac: node.mac),
      ));
    case _OpenReadings():
      navigator.push(MaterialPageRoute(
        builder: (_) => DeviceReadingsScreen(mac: node.mac),
      ));
    case _OpenLimits():
      // The unit as it is now: its zone may have changed while this was open.
      final now = ref
              .read(topologyProvider)
              .where((n) => n.mac == node.mac)
              .firstOrNull ??
          node;
      navigator.push(limitEditorRouteFor(now, ref.read(limitTableProvider)));
    case _RunCommand(:final kind):
      // The map tells what happens; the popover is gone so it can be seen.
      ref.read(deviceCommandProvider.notifier).run(
            node.mac,
            kind,
            waitsForWake: node.sleeping,
          );
  }
}

/// Opens the menu of the unit [mac] beside the widget of [context] — a
/// device named outside the map (Principal's "needs attention", a line of
/// Eventos). False when this screen does not know the unit: nothing opens.
bool showDeviceMenuFor(BuildContext context, WidgetRef ref, String mac) {
  final node =
      ref.read(topologyProvider).where((n) => n.mac == mac).firstOrNull;
  final box = context.findRenderObject();
  if (node == null || box is! RenderBox || !box.hasSize) return false;
  showDeviceMenu(
    context: context,
    ref: ref,
    node: node,
    anchor: box.localToGlobal(Offset.zero) & box.size,
  );
  return true;
}

sealed class _DeviceAction {
  const _DeviceAction();
}

class _OpenDevice extends _DeviceAction {
  const _OpenDevice();
}

/// The TEMPERATURA E UMIDADE tile: the unit's readings and their chart.
class _OpenReadings extends _DeviceAction {
  const _OpenReadings();
}

/// "Limites dos sensores": the limits that apply to the unit, to see and
/// to change.
class _OpenLimits extends _DeviceAction {
  const _OpenLimits();
}

class _RunCommand extends _DeviceAction {
  const _RunCommand(this.kind);
  final DeviceCommandKind kind;
}

// ── Placement ──────────────────────────────────────────────────────────────

enum _Side { below, above, right, left }

/// Where the card went, for the pointer drawn towards the unit.
class _Placement {
  const _Placement(this.card, this.side, this.target);
  final Rect card;
  final _Side side;
  final Offset target;
}

/// Puts the card below the unit when it fits, else above, else beside it
/// (landscape: little height, plenty of width), else where there is the
/// most room — always inside the safe area with a margin.
class _PopoverLayout extends SingleChildLayoutDelegate {
  _PopoverLayout({
    required this.anchor,
    required this.padding,
    required this.placement,
    this.width = defaultWidth,
  });

  final Rect anchor;
  final EdgeInsets padding;
  final ValueNotifier<_Placement?> placement;

  /// The card's width when the screen allows it.
  final double width;

  static const margin = 12.0;
  static const gap = 14.0;
  static const defaultWidth = 340.0;

  /// A short, wide screen (a phone on its side): two columns, facts beside
  /// the commands, so nothing waits below the fold.
  static const wideWidth = 620.0;
  static const shortHeight = 460.0;

  static bool isWide(Rect area) =>
      area.height < shortHeight && area.width >= wideWidth;

  Rect _area(Size size) => Rect.fromLTRB(
        padding.left + margin,
        padding.top + margin,
        size.width - padding.right - margin,
        size.height - padding.bottom - margin,
      );

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final area = _area(constraints.biggest);
    final room = [
      anchor.top - gap - area.top,
      area.bottom - anchor.bottom - gap,
      area.height,
    ].reduce(math.max);
    return BoxConstraints(
      maxWidth: isWide(area) ? wideWidth : math.min(width, area.width),
      minWidth: isWide(area) ? wideWidth : math.min(width, area.width),
      maxHeight: math.max(160.0, room),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final area = _area(size);
    final below = area.bottom - anchor.bottom - gap;
    final above = anchor.top - gap - area.top;
    final right = area.right - anchor.right - gap;
    final left = anchor.left - gap - area.left;

    bool fits(_Side s) => switch (s) {
          _Side.below => below >= child.height,
          _Side.above => above >= child.height,
          _Side.right => right >= child.width,
          _Side.left => left >= child.width,
        };
    // Once placed, the card keeps its side while it still fits: a fact that
    // changes under it must never make it jump to the other side.
    final kept = placement.value?.side;
    _Side side;
    if (kept != null && fits(kept)) {
      side = kept;
    } else if (below >= child.height) {
      side = _Side.below;
    } else if (above >= child.height) {
      side = _Side.above;
    } else if (math.max(right, left) >= child.width) {
      side = right >= left ? _Side.right : _Side.left;
    } else {
      side = below >= above ? _Side.below : _Side.above;
    }

    double clampX(double x) =>
        x.clamp(area.left, math.max(area.left, area.right - child.width));
    double clampY(double y) =>
        y.clamp(area.top, math.max(area.top, area.bottom - child.height));

    final Offset at;
    final Offset target;
    switch (side) {
      case _Side.below:
        at = Offset(clampX(anchor.center.dx - child.width / 2),
            clampY(anchor.bottom + gap));
        target = Offset(anchor.center.dx, anchor.bottom);
      case _Side.above:
        at = Offset(clampX(anchor.center.dx - child.width / 2),
            clampY(anchor.top - gap - child.height));
        target = Offset(anchor.center.dx, anchor.top);
      case _Side.right:
        at = Offset(
            anchor.right + gap, clampY(anchor.center.dy - child.height / 2));
        target = Offset(anchor.right, anchor.center.dy);
      case _Side.left:
        at = Offset(anchor.left - gap - child.width,
            clampY(anchor.center.dy - child.height / 2));
        target = Offset(anchor.left, anchor.center.dy);
    }
    placement.value = _Placement(at & child, side, target);
    return at;
  }

  @override
  bool shouldRelayout(_PopoverLayout old) =>
      old.anchor != anchor || old.padding != padding;
}

/// The little pointer from the card's edge towards the unit.
class _PointerPainter extends CustomPainter {
  _PointerPainter(this.placement, this.color, this.border)
      : super(repaint: placement);
  final ValueNotifier<_Placement?> placement;
  final Color color;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final p = placement.value;
    if (p == null) return;
    const half = 9.0;
    const depth = 9.0;
    final r = p.card;
    final path = Path();
    switch (p.side) {
      case _Side.below:
        final x = p.target.dx.clamp(r.left + 24, r.right - 24);
        path
          ..moveTo(x - half, r.top + 1)
          ..lineTo(x, r.top - depth)
          ..lineTo(x + half, r.top + 1);
      case _Side.above:
        final x = p.target.dx.clamp(r.left + 24, r.right - 24);
        path
          ..moveTo(x - half, r.bottom - 1)
          ..lineTo(x, r.bottom + depth)
          ..lineTo(x + half, r.bottom - 1);
      case _Side.right:
        final y = p.target.dy.clamp(r.top + 24, r.bottom - 24);
        path
          ..moveTo(r.left + 1, y - half)
          ..lineTo(r.left - depth, y)
          ..lineTo(r.left + 1, y + half);
      case _Side.left:
        final y = p.target.dy.clamp(r.top + 24, r.bottom - 24);
        path
          ..moveTo(r.right - 1, y - half)
          ..lineTo(r.right + depth, y)
          ..lineTo(r.right - 1, y + half);
    }
    canvas
      ..drawPath(path, Paint()..color = color)
      ..drawPath(
        path,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
  }

  @override
  bool shouldRepaint(_PointerPainter old) =>
      old.color != color || old.border != border;
}

class _DevicePopoverRoute extends StatefulWidget {
  const _DevicePopoverRoute({
    required this.mac,
    required this.initial,
    required this.anchor,
  });
  final String mac;
  final TopologyNode initial;
  final Rect anchor;

  @override
  State<_DevicePopoverRoute> createState() => _DevicePopoverRouteState();
}

class _DevicePopoverRouteState extends State<_DevicePopoverRoute>
    with SingleTickerProviderStateMixin {
  final _placement = ValueNotifier<_Placement?>(null);
  late final _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..forward();

  @override
  void dispose() {
    _placement.dispose();
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = context.surfaceColor;
    final border = AppColors.secondary.withValues(alpha: 0.35);
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _PointerPainter(_placement, card, border),
            ),
          ),
        ),
        CustomSingleChildLayout(
          delegate: _PopoverLayout(
            anchor: widget.anchor,
            padding: MediaQuery.paddingOf(context),
            placement: _placement,
          ),
          child: AnimatedBuilder(
            animation: _enter,
            builder: (_, child) {
              final t = Curves.easeOutCubic.transform(_enter.value);
              final side = _placement.value?.side ?? _Side.below;
              final slide = switch (side) {
                _Side.below => const Offset(0, -10),
                _Side.above => const Offset(0, 10),
                _Side.right => const Offset(-10, 0),
                _Side.left => const Offset(10, 0),
              };
              return Transform.translate(
                offset: slide * (1 - t),
                child: Transform.scale(
                  scale: 0.96 + 0.04 * t,
                  child: child,
                ),
              );
            },
            child: _DevicePopover(mac: widget.mac, initial: widget.initial),
          ),
        ),
      ],
    );
  }
}

// ── The card ───────────────────────────────────────────────────────────────

class _DevicePopover extends ConsumerWidget {
  const _DevicePopover({required this.mac, required this.initial});
  final String mac;
  final TopologyNode initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Live: the facts move while the popover is open (a frame arrives, the
    // unit falls asleep, the root changes).
    final all = ref.watch(topologyProvider);
    final node = all.where((n) => n.mac == mac).firstOrNull ?? initial;
    final election = ref.watch(rootElectionProvider);
    final viewOnly = ref.watch(mirrorViewOnlyProvider);
    // A phone: only an Administrador of this central tests a unit, as for
    // "Testar tudo". The central checks it again on its side.
    final canTest = !viewOnly || ref.watch(mirrorCanUpdateProvider);
    final command = ref.watch(deviceCommandProvider)[mac];
    // Reiniciar waits while the system test or an update runs: both need
    // every unit where it is. The central checks it again for a phone.
    final restartWhyNot = ref.watch(deviceUpdateRunProvider)?.running == true
        ? 'atualização em andamento'
        : ref.watch(systemTestsViewProvider).running != null
            ? 'teste em andamento'
            : null;
    final silenced =
        !viewOnly && ref.watch(deviceSoundProvider).contains(node.mac);
    final isRoot = node.online && election.isRoot(node.mac);
    final isCandidate =
        election.electing && election.candidates.contains(node.mac);

    return Material(
      type: MaterialType.transparency,
      child: Container(
        decoration: BoxDecoration(
          color: context.surfaceColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: AppColors.secondary.withValues(alpha: 0.35),
          ),
          boxShadow: [
            BoxShadow(
              color:
                  Colors.black.withValues(alpha: context.isDark ? 0.5 : 0.16),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: AppColors.secondary.withValues(alpha: 0.10),
              blurRadius: 24,
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(builder: (context, c) {
          final header = _Header(
            node: node,
            isRoot: isRoot,
            isCandidate: isCandidate,
          );
          final facts = _Facts(
            node: node,
            onReadings: () => Navigator.of(context).pop(const _OpenReadings()),
          );
          final commands = _Commands(
            node: node,
            viewOnly: viewOnly,
            canTest: canTest,
            restartWhyNot: restartWhyNot,
            silenced: silenced,
            command: command,
          );
          // The limits its readings are judged by (2026-12-03), for a unit
          // that takes limits; on a phone once the central sent its tables
          // (central-mirror.md §4.8).
          final Widget open = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _OpenButton(
                onTap: () => Navigator.of(context).pop(const _OpenDevice()),
              ),
              if (node.takesLimits &&
                  (!viewOnly || ref.watch(limitTableProvider).known)) ...[
                const SizedBox(height: 8),
                _LimitsButton(
                  onTap: () => Navigator.of(context).pop(const _OpenLimits()),
                ),
              ],
            ],
          );
          // A phone on its side: the same blocks in two columns.
          // (The card's border takes a pixel each side: compare with room.)
          if (c.maxWidth >= _PopoverLayout.wideWidth - 40) {
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: facts),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              commands,
                              const SizedBox(height: 10),
                              open,
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                  child: facts,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                  child: commands,
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                  child: open,
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

/// State colour of a unit, as the map and the Dispositivos list use it.
Color _stateColor(BuildContext context, TopologyNode node) {
  if (!node.online || node.alarmLatched) return AppColors.error;
  if (node.updating) return AppColors.secondary;
  if (node.sleeping) return context.textSecondary;
  return AppColors.success;
}

class _Header extends StatelessWidget {
  const _Header({
    required this.node,
    required this.isRoot,
    required this.isCandidate,
  });
  final TopologyNode node;
  final bool isRoot;
  final bool isCandidate;

  static const statusKey = ValueKey('device-menu-reading-status');

  @override
  Widget build(BuildContext context) {
    final hasName = node.name?.isNotEmpty == true;
    final state = _stateColor(context, node);
    // What its readings are against the user's limits (2026-12-09): one
    // label each, under the unit, across the card. None for the central
    // or for a unit with no sensor.
    final status =
        node.layer > 0 ? readingStatusOfNode(node) : const ReadingStatus();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.primary.withValues(alpha: context.isDark ? 0.55 : 0.10),
            state.withValues(alpha: context.isDark ? 0.10 : 0.06),
          ],
        ),
        border: Border(
          bottom: BorderSide(
            color: context.borderColor.withValues(alpha: 0.5),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The model on a soft glow in the state's colour.
              Container(
                width: 68,
                height: 68,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      state.withValues(alpha: 0.28),
                      state.withValues(alpha: 0.0),
                    ],
                  ),
                ),
                child: DeviceModelAvatar(
                  node: node,
                  isRoot: isRoot,
                  isCandidate: isCandidate,
                  size: 56,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text(
                      deviceDisplayName(node),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: hasName ? 16 : 13,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        fontFamily: hasName ? null : 'monospace',
                      ),
                    ),
                    const SizedBox(height: 3),
                    if (node.productLabel.isNotEmpty)
                      Text(
                        // Non-breaking hyphens: the model code never splits.
                        node.productLabel.replaceAll('-', '\u2011'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    if (hasName)
                      Text(
                        node.mac,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.textSecondary.withValues(alpha: 0.8),
                          fontSize: 10,
                          fontFamily: 'monospace',
                          letterSpacing: -0.2,
                        ),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _Chip(
                          label: node.alarmLatched
                              ? 'Em alarme'
                              : deviceStateLabel(node),
                          color: state,
                          dot: true,
                        ),
                        if (isRoot)
                          const _Chip(label: 'ROOT', color: AppColors.success)
                        else if (isCandidate)
                          const _Chip(
                              label: 'CANDIDATO', color: AppColors.warning),
                        if (node.layer > 0)
                          _Chip(
                            label: 'Nível ${node.layer}',
                            color: context.textSecondary,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Fechar',
                visualDensity: VisualDensity.compact,
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded,
                    size: 20, color: context.textSecondary),
              ),
            ],
          ),
          if (!status.isEmpty)
            Padding(
              key: _Header.statusKey,
              padding: const EdgeInsets.only(top: 10, right: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final kind in ReadingKind.values)
                    if (status.of(kind) != null)
                      ReadingStatusLabel(
                        kind: kind,
                        level: status.of(kind)!,
                        muted: !node.online,
                      ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.color, this.dot = false});
  final String label;
  final Color color;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 4),
                ],
              ),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Facts ──────────────────────────────────────────────────────────────────

class _Facts extends StatelessWidget {
  const _Facts({required this.node, required this.onReadings});
  final TopologyNode node;

  /// A tap on the TEMPERATURA E UMIDADE tile.
  final VoidCallback onReadings;

  @override
  Widget build(BuildContext context) {
    final wake = node.nextWakeInSeconds;
    final tiles = <Widget>[
      // Where it is and which group it fires with (protocol §14.1): the
      // names behind the board's ids, set on the Dispositivo screen.
      _FactTile(
        icon: Icons.place_rounded,
        label: 'ENDEREÇAMENTO',
        value: node.address ?? '—',
        valueColor: node.address == null ? context.textSecondary : null,
      ),
      _FactTile(
        icon: Icons.account_tree_outlined,
        label: 'ZONA',
        value: node.zone ?? '—',
        valueColor: node.zone == null ? context.textSecondary : null,
      ),
      _SignalTile(rssi: node.rssi, sleeping: node.sleeping),
      _FactTile(
        icon: Icons.schedule_rounded,
        label: 'ÚLTIMO SINAL',
        value: relativeTime(node.lastSeenAt),
        sub: !node.isLeaf
            ? null
            : node.sleeping
                ? (wake == null
                    ? 'acorda a qualquer momento'
                    : 'acorda em $wake s')
                : 'acordado agora',
      ),
      // What it is (2026-10-29): its type — how it lives, never read from
      // the product code. Its product is in the header, under the name.
      // The parent, the firmware and (2026-11-19) the signal up to the
      // central and the parents in reach are on the Dispositivo screen.
      _FactTile(
        icon: deviceFamilyIcon(node.family),
        label: 'TIPO',
        value: node.family.title,
      ),
      if (node.batteryPct != null)
        _FactTile(
          icon: Icons.battery_std_rounded,
          label: 'BATERIA',
          value: '${node.batteryPct}%',
          valueColor: node.batteryPct! < 20 ? AppColors.warning : null,
        ),
    ];
    return LayoutBuilder(builder: (context, c) {
      const gap = 8.0;
      final w = (c.maxWidth - gap) / 2;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final t in tiles) SizedBox(width: w, child: t),
          // A unit that measures: both readings in one tile, the full
          // width, and a tap opens them with the last hour's chart. Never
          // drawn for a unit that sent no reading.
          if (node.tempTenths != null)
            SizedBox(
              width: c.maxWidth,
              child: _ReadingsTile(node: node, onTap: onReadings),
            ),
        ],
      );
    });
  }
}

/// TEMPERATURA E UMIDADE: the last reading of both, in one tile that opens
/// [DeviceReadingsScreen]. Red in a heat alarm, faded when the unit is not
/// heard — the same reading of the state as the Dispositivos pill.
class _ReadingsTile extends StatelessWidget {
  const _ReadingsTile({required this.node, required this.onTap});
  final TopologyNode node;
  final VoidCallback onTap;

  static const tileKey = ValueKey('device-menu-readings');
  static const thermometerKey = ValueKey('device-menu-thermometer');
  static const dropKey = ValueKey('device-menu-humidity-drop');

  @override
  Widget build(BuildContext context) {
    final offline = !node.online;
    final muted = context.textSecondary.withValues(alpha: 0.7);
    // The icons say where each reading stands against the user's limits
    // (reading_status_icon.dart): colour and fill. Red only in a heat
    // alarm; grey and still when the unit is not heard.
    final status = readingStatusOfNode(node);
    final tempLevel = status.temperature ?? ReadingLevel.ok;
    final humLevel = status.humidity;
    Color valueColor(ReadingKind kind, ReadingLevel? level) =>
        level == null || level == ReadingLevel.ok
            ? context.textPrimary
            : readingLevelColor(context, kind, level);
    final tempColor = offline
        ? muted
        : node.heatAlarm
            ? AppColors.error
            : valueColor(ReadingKind.temperature, tempLevel);
    final otherColor =
        offline ? muted : valueColor(ReadingKind.humidity, humLevel);
    final humidity =
        node.humidityPct == null ? '—' : humidityText(node.humidityPct!);
    const valueStyle = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Semantics(
      button: true,
      label: 'Temperatura ${tempText(node.tempTenths!)}, umidade $humidity. '
          'Abrir o gráfico',
      excludeSemantics: true,
      child: Material(
        key: tileKey,
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: _TileFrame(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.sensors_rounded,
                              size: 12, color: context.textSecondary),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'TEMPERATURA E UMIDADE',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.textSecondary,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          ReadingStatusIcon(
                            key: thermometerKey,
                            kind: ReadingKind.temperature,
                            level: tempLevel,
                            // 18: the tile's height is fixed, and this is
                            // what its line holds.
                            size: 18,
                            muted: offline,
                            alarm: node.heatAlarm,
                          ),
                          const SizedBox(width: 2),
                          Flexible(
                            child: Text(
                              tempText(node.tempTenths!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: valueStyle.copyWith(color: tempColor),
                            ),
                          ),
                          const SizedBox(width: 14),
                          if (humLevel == null)
                            Icon(Icons.water_drop_outlined,
                                key: dropKey, size: 16, color: muted)
                          else
                            ReadingStatusIcon(
                              key: dropKey,
                              kind: ReadingKind.humidity,
                              level: humLevel,
                              size: 18,
                              muted: offline,
                            ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              humidity,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: valueStyle.copyWith(color: otherColor),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        offline && node.readingAt != null
                            ? 'última leitura ${relativeTime(node.readingAt!)}'
                            : 'ver o gráfico da última hora',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: context.textSecondary, fontSize: 9.5),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded,
                    size: 20, color: context.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TileFrame extends StatelessWidget {
  const _TileFrame({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Fixed height: a line that appears (the next wake, a warning) must not
    // make the card grow under the operator's finger.
    return Container(
      height: 66,
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      decoration: BoxDecoration(
        color: context.bgColor.withValues(alpha: context.isDark ? 0.55 : 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.borderColor.withValues(alpha: 0.5)),
      ),
      child: child,
    );
  }
}

class _FactTile extends StatelessWidget {
  const _FactTile({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
    this.sub,
  });
  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    return _TileFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 12, color: context.textSecondary),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.textSecondary,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: valueColor ?? context.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (sub != null)
            Text(
              sub!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: context.textSecondary, fontSize: 9.5),
            ),
        ],
      ),
    );
  }
}

/// Signal: the dBm in the product's one colour scale and four bars. The
/// downlink loss behind the dBm is the BATIMENTOS tile beside it.
class _SignalTile extends StatelessWidget {
  const _SignalTile({required this.rssi, required this.sleeping});
  final int? rssi;
  final bool sleeping;

  @override
  Widget build(BuildContext context) {
    final tier = signalTier(rssi);
    final color = sleeping ? context.textSecondary : signalColor(rssi);
    final bars = switch (tier) {
      SignalTier.good => 4,
      SignalTier.weak => 2,
      SignalTier.poor => 1,
      SignalTier.unknown => 0,
    };
    final word = switch (tier) {
      SignalTier.good => 'bom',
      SignalTier.weak => 'fraco',
      SignalTier.poor => 'ruim',
      SignalTier.unknown => 'sem leitura',
    };
    return _TileFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.network_cell_rounded,
                  size: 12, color: context.textSecondary),
              const SizedBox(width: 5),
              Text(
                'SINAL',
                style: TextStyle(
                  color: context.textSecondary,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  rssi == null ? '—' : '$rssi dBm',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: rssi == null ? context.textSecondary : color,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              for (var i = 0; i < 4; i++)
                Container(
                  width: 3.5,
                  height: 4.0 + i * 3,
                  margin: const EdgeInsets.only(right: 2, bottom: 2),
                  decoration: BoxDecoration(
                    color: i < bars
                        ? color
                        : context.borderColor.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
            ],
          ),
          Text(
            sleeping ? '$word · no último despertar' : word,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: context.textSecondary, fontSize: 9.5),
          ),
        ],
      ),
    );
  }
}

// ── Commands ───────────────────────────────────────────────────────────────

class _Commands extends StatelessWidget {
  const _Commands({
    required this.node,
    required this.viewOnly,
    required this.canTest,
    required this.restartWhyNot,
    required this.silenced,
    required this.command,
  });
  final TopologyNode node;
  final bool viewOnly;

  /// The tablet, or a phone whose user is an Administrador of the central.
  final bool canTest;

  /// Why Reiniciar is not offered now (a test or an update runs); null =
  /// nothing in the way.
  final String? restartWhyNot;
  final bool silenced;
  final DeviceCommandStatus? command;

  @override
  Widget build(BuildContext context) {
    final online = node.online;
    final busy = command?.inFlight == true;
    void run(DeviceCommandKind k) => Navigator.of(context).pop(_RunCommand(k));

    final buttons = <Widget>[
      if (!node.isLeaf)
        _CommandButton(
          icon: Icons.lightbulb_outline_rounded,
          label: 'Identificar',
          hint: 'LED azul piscando $identifyBlinkSeconds s',
          enabled: online && !busy,
          onTap: () => run(DeviceCommandKind.identify),
        ),
      if (!node.isLeaf)
        _CommandButton(
          icon: Icons.fact_check_outlined,
          label: 'Testar',
          hint: canTest ? 'gera um evento de teste' : 'só para Administrador',
          enabled: canTest && online && !busy,
          onTap: () => run(DeviceCommandKind.test),
        ),
      if (!viewOnly)
        _CommandButton(
          icon: silenced
              ? Icons.notifications_off_outlined
              : Icons.notifications_active_outlined,
          label: silenced ? 'Ligar som' : 'Silenciar',
          hint: silenced ? 'som silenciado agora' : 'som ligado agora',
          accent: silenced ? AppColors.warning : null,
          enabled: online && !busy,
          onTap: () => run(silenced
              ? DeviceCommandKind.soundOn
              : DeviceCommandKind.soundOff),
        ),
      // The unit's own confirmation clears the latch; for a unit out of
      // communication the board's does, so this stays available even while
      // the unit itself is unreachable.
      if (!viewOnly && node.alarmLatched)
        _CommandButton(
          icon: Icons.restart_alt_rounded,
          label: 'Rearmar',
          hint: 'limpa o alarme retido',
          accent: AppColors.error,
          enabled: !busy,
          onTap: () => run(DeviceCommandKind.reset),
        ),
      // Every unit, mains or battery (protocol §7.6 RESTART): a plain
      // restart, nothing erased. Two taps — the first one arms it.
      _RestartButton(
        key: const ValueKey('cmd-restart'),
        enabled: canTest && online && !busy && restartWhyNot == null,
        hint: !canTest
            ? 'só para Administrador'
            : restartWhyNot ??
                (node.isLeaf ? 'no próximo despertar' : 'não apaga nada'),
        onConfirmed: () => run(DeviceCommandKind.restart),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // One fixed line: the status comes and goes without the card
        // changing height.
        SizedBox(
          height: 18,
          child: Row(
            children: [
              Text(
                'COMANDOS',
                style: TextStyle(
                  color: context.textSecondary,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
              const Spacer(),
              if (command != null) CommandTicks(status: command!, size: 15),
            ],
          ),
        ),
        const SizedBox(height: 6),
        if (!online && !node.alarmLatched)
          const _Notice(
            icon: Icons.link_off_rounded,
            text: 'Sem comunicação — os comandos voltam quando a unidade '
                'for ouvida de novo.',
          )
        else if (node.isLeaf && buttons.isNotEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: _Notice(
              icon: Icons.bedtime_outlined,
              text: 'Detector a bateria: o comando fica com o pai e é '
                  'entregue no próximo despertar.',
            ),
          ),
        if (online || node.alarmLatched)
          LayoutBuilder(builder: (context, c) {
            const gap = 8.0;
            final w = (c.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final b in buttons) SizedBox(width: w, child: b),
              ],
            );
          }),
      ],
    );
  }
}

/// Reiniciar, in two taps: the first arms it ("Confirmar", red) for a few
/// seconds, the second sends it. No dialog — the popover stays as it is.
class _RestartButton extends StatefulWidget {
  const _RestartButton({
    super.key,
    required this.enabled,
    required this.hint,
    required this.onConfirmed,
  });
  final bool enabled;
  final String hint;
  final VoidCallback onConfirmed;

  @override
  State<_RestartButton> createState() => _RestartButtonState();
}

class _RestartButtonState extends State<_RestartButton> {
  static const _armedFor = Duration(seconds: 4);
  bool _armed = false;
  Timer? _disarm;

  void _tap() {
    if (_armed) {
      _disarm?.cancel();
      widget.onConfirmed();
      return;
    }
    setState(() => _armed = true);
    _disarm = Timer(_armedFor, () {
      if (mounted) setState(() => _armed = false);
    });
  }

  @override
  void dispose() {
    _disarm?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final armed = _armed && widget.enabled;
    return _CommandButton(
      icon: Icons.power_settings_new_rounded,
      label: armed ? 'Confirmar' : 'Reiniciar',
      hint: armed ? 'toque de novo para reiniciar' : widget.hint,
      accent: armed ? AppColors.error : null,
      enabled: widget.enabled,
      onTap: _tap,
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: context.borderColor.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: context.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: context.textSecondary,
                fontSize: 11,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommandButton extends StatefulWidget {
  const _CommandButton({
    required this.icon,
    required this.label,
    required this.hint,
    required this.enabled,
    required this.onTap,
    this.accent,
  });
  final IconData icon;
  final String label;
  final String hint;
  final bool enabled;
  final VoidCallback onTap;
  final Color? accent;

  @override
  State<_CommandButton> createState() => _CommandButtonState();
}

class _CommandButtonState extends State<_CommandButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent ?? AppColors.secondary;
    final enabled = widget.enabled;
    final fg = enabled ? context.textPrimary : context.textSecondary;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          decoration: BoxDecoration(
            color: enabled
                ? accent.withValues(alpha: _hover ? 0.20 : 0.11)
                : context.borderColor.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: enabled
                  ? accent.withValues(alpha: _hover ? 0.75 : 0.40)
                  : context.borderColor.withValues(alpha: 0.4),
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: enabled ? widget.onTap : null,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
                child: Row(
                  children: [
                    Icon(widget.icon,
                        size: 20,
                        color: enabled
                            ? accent
                            : context.textSecondary.withValues(alpha: 0.5)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fg,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            widget.hint,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 9,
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

class _OpenButton extends StatelessWidget {
  const _OpenButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonal(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.tune_rounded, size: 18),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              'Abrir dispositivo',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, size: 18),
        ],
      ),
    );
  }
}

/// The way to the limits that apply to the unit (its own, else its
/// zone's), under "Abrir dispositivo".
class _LimitsButton extends StatelessWidget {
  const _LimitsButton({required this.onTap});
  final VoidCallback onTap;

  static const buttonKey = ValueKey('device-menu-limits');

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      key: buttonKey,
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: context.textPrimary,
        side: BorderSide(color: context.borderColor),
        minimumSize: const Size.fromHeight(44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.straighten_rounded, size: 18),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              'Limites dos sensores',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, size: 18),
        ],
      ),
    );
  }
}

// ── The Central's popover ──────────────────────────────────────────────────

/// A tap on the CENTRAL chip (Rede): the board's basics and **Teste do
/// sistema** — one TEST to every unit at once. The map tells the rest: the
/// clock under each unit until its own ACK comes back (a sleeping
/// detector's on its next wake), ✓ beside the Central when the board takes
/// it, ✓✓ with the wave when the LAST unit confirmed. Disabled while a test
/// runs. On a phone viewing the central: the basics only.
/// What the Central's popover asks for when it closes.
enum CentralMenuAction { startTest, cancelTest, history, restart }

Future<void> showCentralMenu({
  required BuildContext context,
  required WidgetRef ref,
  required TopologyNode? board,
  required Rect anchor,
}) async {
  final action = await showGeneralDialog<CentralMenuAction>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Fechar',
    barrierColor: Colors.black.withValues(alpha: 0.18),
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (_, __, ___) => _CentralPopoverRoute(
      board: board,
      anchor: anchor,
    ),
    transitionBuilder: (_, animation, __, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    ),
  );
  // A phone: the central runs it (central-mirror.md §4.9); a refusal
  // ("já há um teste em andamento", not an Administrador) is shown as the
  // central worded it. The run itself arrives as the retained record.
  final remote = ref.read(mirrorViewOnlyProvider);
  switch (action) {
    case CentralMenuAction.startTest:
      if (!remote) {
        ref.read(systemTestControllerProvider.notifier).start();
      } else {
        final refused =
            await ref.read(centralMirrorProvider.notifier).sendTestStart();
        if (refused != null && context.mounted) _say(context, refused);
      }
    case CentralMenuAction.cancelTest:
      if (!remote) {
        ref.read(systemTestControllerProvider.notifier).cancel();
      } else {
        final refused =
            await ref.read(centralMirrorProvider.notifier).sendTestCancel();
        if (refused != null && context.mounted) _say(context, refused);
      }
    case CentralMenuAction.history:
      if (context.mounted) showSystemTestHistory(context);
    case CentralMenuAction.restart:
      // The board itself (protocol §7.6 RESTART): from the tablet it goes
      // down the link; from an Administrador's phone the central sends it
      // (central-mirror.md §4.11). The ticks beside the Central tell the
      // rest: ✓✓ when the board confirmed, "voltou" when it is back.
      if (board == null) break;
      final commands = ref.read(deviceCommandProvider.notifier);
      final ok = await commands.run(board.mac, DeviceCommandKind.restart);
      if (!ok && context.mounted) {
        _say(
            context,
            ref.read(deviceCommandProvider)[board.mac]?.note ??
                'A central não confirmou o reinício.');
      }
    case null:
      break;
  }
}

void _say(BuildContext context, String words) {
  ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(appNotice(words, kind: AppNoticeKind.warning));
}

class _CentralPopoverRoute extends StatefulWidget {
  const _CentralPopoverRoute({required this.board, required this.anchor});
  final TopologyNode? board;
  final Rect anchor;

  @override
  State<_CentralPopoverRoute> createState() => _CentralPopoverRouteState();
}

class _CentralPopoverRouteState extends State<_CentralPopoverRoute> {
  final _placement = ValueNotifier<_Placement?>(null);

  @override
  void dispose() {
    _placement.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = context.surfaceColor;
    final border = AppColors.secondary.withValues(alpha: 0.35);
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _PointerPainter(_placement, card, border),
            ),
          ),
        ),
        CustomSingleChildLayout(
          delegate: _PopoverLayout(
            anchor: widget.anchor,
            padding: MediaQuery.paddingOf(context),
            placement: _placement,
            // Three units per row in the test's grid.
            width: 420,
          ),
          child: _CentralPopover(board: widget.board),
        ),
      ],
    );
  }
}

class _CentralPopover extends ConsumerWidget {
  const _CentralPopover({required this.board});
  final TopologyNode? board;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewOnly = ref.watch(mirrorViewOnlyProvider);
    // A phone whose user is an Administrador of this central starts and
    // cancels the test through the central (§4.9) — one test at a time:
    // the record says whether one runs, whoever started it. Everyone else
    // sees the same button, disabled, and why.
    final canTest = !viewOnly || ref.watch(mirrorCanUpdateProvider);
    final record = ref.watch(systemTestsViewProvider).running;
    final units =
        ref.watch(topologyProvider).where((n) => n.layer > 0 && n.online);
    final sleepers = units.where((n) => n.isLeaf).length;
    final commands = ref.watch(deviceCommandProvider);
    // Only a system test: any other command to every unit is not shown
    // here as one.
    final all = commands[safrBroadcastMac];
    final test = all?.kind == DeviceCommandKind.test ? all : null;
    final running = test?.broadcastRunning == true || record != null;
    // The last test's ticks are still on the map: a new one waits for
    // them to go (a unit holding its mark would be left out of it).
    final settling = !running && testMarksUp(commands);
    final tally = test == null
        ? null
        : ref.read(deviceCommandProvider.notifier).broadcastTally;
    final linkUp = ref.watch(boardLinkUpProvider);
    final b = board;
    // Reiniciar central: the tablet, or an Administrador's phone. Not
    // while a test or an update runs, nor with a command still on its way.
    final restart = b == null ? null : commands[b.mac];
    final restartWhyNot = !canTest
        ? 'Só um Administrador desta central pode reiniciá-la.'
        : !linkUp || b == null
            ? 'A central não está ligada à placa.'
            : running
                ? 'Aguarde o fim do teste.'
                : ref.watch(deviceUpdateRunProvider)?.running == true
                    ? 'Aguarde o fim da atualização.'
                    : null;
    // Every unit, as on Dispositivos, with its outcome in the test.
    final grid = [
      for (final n in ref.watch(topologyProvider))
        if (n.layer > 0 && !n.awaitingSignal) n
    ]..sort((x, y) => deviceDisplayName(x).compareTo(deviceDisplayName(y)));

    return Material(
      type: MaterialType.transparency,
      child: Container(
        decoration: BoxDecoration(
          color: context.surfaceColor,
          borderRadius: BorderRadius.circular(20),
          border:
              Border.all(color: AppColors.secondary.withValues(alpha: 0.35)),
          boxShadow: [
            BoxShadow(
              color:
                  Colors.black.withValues(alpha: context.isDark ? 0.5 : 0.16),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.primary
                          .withValues(alpha: context.isDark ? 0.55 : 0.10),
                      AppColors.secondary.withValues(alpha: 0.06),
                    ],
                  ),
                  border: Border(
                    bottom: BorderSide(
                        color: context.borderColor.withValues(alpha: 0.5)),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [AppColors.primary, Color(0xFF2E6DA4)],
                        ),
                        border: Border.all(
                            color: AppColors.secondary.withValues(alpha: 0.7),
                            width: 1.6),
                      ),
                      child: const Icon(Icons.tablet_mac_rounded,
                          color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text(
                            'Central',
                            style: TextStyle(
                              color: context.textPrimary,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            [
                              if (b != null) b.mac,
                              if (b?.fwVersion?.isNotEmpty == true)
                                firmwareTagText(b!.fwVersion!),
                            ].join('  ·  '),
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 10.5,
                              fontFamily: 'monospace',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              _Chip(
                                label: linkUp ? 'Placa ligada' : 'Sem placa',
                                color: linkUp
                                    ? AppColors.success
                                    : AppColors.error,
                                dot: true,
                              ),
                              _Chip(
                                label: '${units.length} '
                                    '${units.length == 1 ? 'dispositivo' : 'dispositivos'}',
                                color: context.textSecondary,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fechar',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close_rounded,
                          size: 20, color: context.textSecondary),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 22,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'TESTE DO SISTEMA',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: context.textSecondary,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ),
                          if (test != null) ...[
                            CommandTicks(status: test, size: 15),
                            const SizedBox(width: 6),
                          ],
                          // The last tests and their reports — on the
                          // tablet and on a phone alike (the mirror's).
                          TextButton.icon(
                            key: const ValueKey('central-test-history'),
                            onPressed: () => Navigator.of(context)
                                .pop(CentralMenuAction.history),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 0),
                              minimumSize: const Size(0, 22),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.history_rounded, size: 15),
                            label: const Text(
                              'Últimos testes',
                              style: TextStyle(
                                  fontSize: 10.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      test != null
                          ? (tally?.text ?? 'Em andamento…')
                          : record != null
                              ? 'Em andamento${record.by != null ? ' — iniciado por ${record.by!.replaceFirst('remote:', '')}' : ' na central'}…'
                              : viewOnly && !canTest
                                  ? 'Nenhum teste em andamento. Só um '
                                      'Administrador desta central pode '
                                      'iniciar o teste; o resultado aparece '
                                      'aqui e em Últimos testes.'
                                  : 'Envia TESTAR a todos os ${units.length} '
                                      'dispositivos de uma vez. Cada um confirma '
                                      'por conta própria; os detectores a bateria '
                                      '($sleepers) no próximo despertar, em até '
                                      '1 min. Sirenes e botoeiras geram um evento '
                                      'de teste.',
                      style: TextStyle(
                        color: context.textSecondary,
                        fontSize: 11,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 10),
                    // While a test runs the same button cancels it: the
                    // units still waiting read "cancelado" and the
                    // report says so. (A phone may cancel only the test
                    // it started; the central answers otherwise.) On a
                    // phone without the right, both stay in place,
                    // disabled: the user sees what an Administrador can do.
                    if (running)
                      OutlinedButton.icon(
                        key: const ValueKey('central-test-cancel'),
                        onPressed: !canTest
                            ? null
                            : () => Navigator.of(context)
                                .pop(CentralMenuAction.cancelTest),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                          foregroundColor: AppColors.error,
                          side: BorderSide(
                              color: AppColors.error.withValues(alpha: 0.7)),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.stop_circle_outlined, size: 18),
                        label: const Text(
                          'Cancelar teste',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      )
                    else
                      FilledButton.icon(
                        key: const ValueKey('central-test-all'),
                        onPressed: !linkUp || !canTest || settling
                            ? null
                            : () => Navigator.of(context)
                                .pop(CentralMenuAction.startTest),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.fact_check_outlined, size: 18),
                        label: const Text(
                          'Testar tudo',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    if (settling && canTest) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Aguarde as confirmações do último teste saírem '
                        'do mapa.',
                        key: const ValueKey('central-test-settling'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                    if (viewOnly && !canTest) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Só um Administrador desta central pode testar.',
                        key: const ValueKey('central-test-admin-only'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                child: _CentralRestart(
                  status: restart?.kind == DeviceCommandKind.restart
                      ? restart
                      : null,
                  whyNot: restartWhyNot,
                  busy: restart?.inFlight == true,
                  onConfirmed: () =>
                      Navigator.of(context).pop(CentralMenuAction.restart),
                ),
              ),
              if (grid.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DISPOSITIVOS',
                        style: TextStyle(
                          color: context.textSecondary,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 8),
                      LayoutBuilder(builder: (context, c) {
                        const gap = 8.0;
                        final perRow = c.maxWidth >= 300 ? 3 : 2;
                        final w = (c.maxWidth - gap * (perRow - 1)) / perRow;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            for (final n in grid)
                              SizedBox(
                                width: w,
                                child: _TestUnitTile(
                                  node: n,
                                  status: test == null ||
                                          commands[n.mac]?.kind != test.kind
                                      ? null
                                      : commands[n.mac],
                                ),
                              ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One unit in the Central's grid: its model, its name and — during a
/// system test — its outcome: the clock (Pendente / Próximo despertar),
/// cyan ✓✓ Confirmado, red Sem comunicação / Sem resposta. Outside a test,
/// its state.
/// REINICIAR CENTRAL in the Central's popover: the board restarts, nothing
/// is erased. Two taps, as on a unit — the first one arms it.
class _CentralRestart extends StatefulWidget {
  const _CentralRestart({
    required this.status,
    required this.whyNot,
    required this.busy,
    required this.onConfirmed,
  });

  /// The restart on its way or just over; null = none.
  final DeviceCommandStatus? status;

  /// Why it is not offered now; null = nothing in the way.
  final String? whyNot;
  final bool busy;
  final VoidCallback onConfirmed;

  @override
  State<_CentralRestart> createState() => _CentralRestartState();
}

class _CentralRestartState extends State<_CentralRestart> {
  static const _armedFor = Duration(seconds: 4);
  bool _armed = false;
  Timer? _disarm;

  void _tap() {
    if (_armed) {
      _disarm?.cancel();
      widget.onConfirmed();
      return;
    }
    setState(() => _armed = true);
    _disarm = Timer(_armedFor, () {
      if (mounted) setState(() => _armed = false);
    });
  }

  @override
  void dispose() {
    _disarm?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.whyNot == null && !widget.busy;
    final armed = _armed && enabled;
    final status = widget.status;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 18,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'REINICIAR',
                  style: TextStyle(
                    color: context.textSecondary,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
              if (status != null) CommandTicks(status: status, size: 15),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          status != null
              ? commandStepText(status)
              : widget.whyNot ??
                  'Reinicia a central sem apagar nada. A comunicação com os '
                      'dispositivos para por alguns segundos e volta sozinha.',
          key: const ValueKey('central-restart-text'),
          style: TextStyle(
            color: context.textSecondary,
            fontSize: 11,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('central-restart'),
          onPressed: enabled ? _tap : null,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(44),
            foregroundColor: armed ? AppColors.error : null,
            side: armed
                ? BorderSide(color: AppColors.error.withValues(alpha: 0.7))
                : null,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.power_settings_new_rounded, size: 18),
          label: Text(
            armed ? 'Toque de novo para reiniciar' : 'Reiniciar central',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _TestUnitTile extends StatelessWidget {
  const _TestUnitTile({required this.node, required this.status});
  final TopologyNode node;
  final DeviceCommandStatus? status;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final color = s == null
        ? _stateColor(context, node)
        : commandStepColor(s.step) == AppColors.ledBlue
            ? context.textSecondary
            : commandStepColor(s.step);
    return Container(
      key: ValueKey('test-tile-${node.mac}'),
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
      decoration: BoxDecoration(
        color: context.bgColor.withValues(alpha: context.isDark ? 0.55 : 0.7),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: s == null
              ? context.borderColor.withValues(alpha: 0.5)
              : color.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DeviceModelAvatar(node: node, size: 44),
          const SizedBox(height: 8),
          Text(
            deviceDisplayName(node),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (s != null) ...[
                CommandTicks(status: s, size: 13),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  s == null
                      ? (node.alarmLatched
                          ? 'Em alarme'
                          : deviceStateLabel(node))
                      : commandOutcomeLabel(s),
                  key: s == null ? null : ValueKey('test-outcome-${node.mac}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
