import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/sensor_limits_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/limits/sensor_limits.dart';
import 'device_avatar.dart';

/// The sheet that follows a "Salvar na Central" of sensor limits: every
/// device the save reaches, drawn as on Rede (its model with its live LED),
/// with one check when the Central holds the limits and is sending them to
/// it and two when the device itself acknowledged (protocol §15.4). A
/// battery device takes them when it wakes, every 60 s (§15.7), so the sheet
/// waits for it; a device that does not acknowledge in its time
/// ([limitUnitTimeoutMains] / [limitUnitTimeoutBattery]) is said so, with
/// "Tentar de novo".
///
/// Every mark is something that came back — the Central's table, a unit's
/// PENDING_LIMITS flag clearing — never a guess. Closing the sheet stops
/// nothing: the Central keeps sending and the status line of the screen
/// keeps saying where it stands.
///
/// Returns true when it closed by itself because everything was confirmed.
Future<bool> showLimitSendSheet(
  BuildContext context, {
  required LimitTarget target,
  required String title,
  required Future<void> Function() onRetry,
}) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) =>
        LimitSendSheet(target: target, title: title, onRetry: onRetry),
  );
  return done ?? false;
}

class LimitSendSheet extends ConsumerStatefulWidget {
  const LimitSendSheet({
    super.key,
    required this.target,
    required this.title,
    required this.onRetry,
  });

  final LimitTarget target;

  /// What was saved: the zone's or the device's name.
  final String title;

  /// Sends the same save again (the Central then sends every unit its
  /// limits again at once).
  final Future<void> Function() onRetry;

  static const keyStatus = ValueKey('limit-send-status');
  static const keyRetry = ValueKey('limit-send-retry');
  static Key unitKey(String mac) => ValueKey('limit-send-unit-$mac');

  @override
  ConsumerState<LimitSendSheet> createState() => _LimitSendSheetState();
}

class _LimitSendSheetState extends ConsumerState<LimitSendSheet> {
  /// The units' time, counted from the Central's table of this save (a
  /// retry is a new save: counted again).
  DateTime? _timedFrom;
  Timer? _mainsTimer;
  Timer? _batteryTimer;
  bool _mainsOut = false;
  bool _batteryOut = false;
  bool _retrying = false;
  bool _closed = false;

  @override
  void dispose() {
    _mainsTimer?.cancel();
    _batteryTimer?.cancel();
    super.dispose();
  }

  void _closeDone() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(true);
  }

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    await widget.onRetry();
    if (mounted) setState(() => _retrying = false);
  }

  void _time(DateTime? sentAt) {
    if (sentAt == _timedFrom) return;
    _timedFrom = sentAt;
    _mainsTimer?.cancel();
    _batteryTimer?.cancel();
    _mainsOut = false;
    _batteryOut = false;
    if (sentAt == null) return;
    _mainsTimer = Timer(limitUnitTimeoutMains, () {
      if (mounted) setState(() => _mainsOut = true);
    });
    _batteryTimer = Timer(limitUnitTimeoutBattery, () {
      if (mounted) setState(() => _batteryOut = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final save = ref.watch(limitSaveProvider)[target];
    final table = ref.watch(limitTableProvider);
    final status = ref.watch(limitStatusProvider(target));
    // Only units the Central lists carry a flag that means something.
    final units = [
      for (final n in ref.watch(limitUnitsProvider(target)))
        if (n.boardState != null) n
    ];

    // Everything confirmed: the sheet's work is over.
    ref.listen<LimitSaveStatus?>(limitStatusProvider(target), (_, next) {
      if (next?.phase == LimitSavePhase.done) _closeDone();
    });

    final held = save != null &&
        save.centralAt != null &&
        table.holds(target, save.values);
    _time(held ? save.centralAt : null);
    final rows = [
      for (final n in units)
        (
          n,
          limitUnitSend(
            sent: held,
            confirmed: held && save.done.contains(n.mac) && !n.pendingLimits,
            timedOut: n.isLeaf ? _batteryOut : _mainsOut,
          ),
        ),
    ];

    final centralFailed = status?.failed ?? false;
    final unitsFailed = rows.any((r) => r.$2 == LimitUnitSend.failed);
    final confirmed = rows.where((r) => r.$2 == LimitUnitSend.confirmed).length;
    final battery = rows.any((r) => r.$1.isLeaf);

    final String headline;
    final Color headlineColor;
    if (centralFailed) {
      headline = status!.text(deleting: save?.deleting ?? false);
      headlineColor = AppColors.error;
    } else if (!held) {
      headline = 'Enviando à Central…';
      headlineColor = context.textSecondary;
    } else if (unitsFailed) {
      final n = rows.where((r) => r.$2 == LimitUnitSend.failed).length;
      headline = n == 1
          ? '1 dispositivo não confirmou. A Central continua tentando; '
              'toque em Tentar de novo para enviar já.'
          : '$n dispositivos não confirmaram. A Central continua tentando; '
              'toque em Tentar de novo para enviar já.';
      headlineColor = AppColors.error;
    } else if (rows.isEmpty) {
      headline = 'Confirmado pela Central.';
      headlineColor = context.textSecondary;
    } else {
      headline = 'Confirmado pela Central · $confirmed de ${rows.length} '
          '${rows.length == 1 ? 'dispositivo confirmou' : 'dispositivos confirmaram'}'
          '${battery ? '\nDispositivo Bateria recebe ao acordar, a cada 60 s.' : ''}';
      headlineColor = context.textSecondary;
    }

    // A sheet in landscape has little height: capped, and it scrolls.
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: context.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border.all(color: context.borderColor.withValues(alpha: 0.6)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: context.borderColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Enviando os limites · ${widget.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: Icon(Icons.close_rounded,
                        size: 20, color: context.textSecondary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Row(
                children: [
                  if (!held && !centralFailed) ...[
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Text(
                      headline,
                      key: LimitSendSheet.keyStatus,
                      style: TextStyle(color: headlineColor, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                itemCount: rows.length,
                itemBuilder: (context, i) => _UnitSendRow(
                  key: LimitSendSheet.unitKey(rows[i].$1.mac),
                  node: rows[i].$1,
                  state: rows[i].$2,
                ),
              ),
            ),
            if (centralFailed || unitsFailed)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    key: LimitSendSheet.keyRetry,
                    onPressed: _retrying ? null : _retry,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Tentar de novo'),
                  ),
                ),
              )
            else
              const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }
}

/// The mark of a unit: nothing yet, one check, two checks, or the error.
IconData limitUnitSendIcon(LimitUnitSend s) => switch (s) {
      LimitUnitSend.waiting => Icons.schedule_rounded,
      LimitUnitSend.sent => Icons.done_rounded,
      LimitUnitSend.confirmed => Icons.done_all_rounded,
      LimitUnitSend.failed => Icons.error_rounded,
    };

class _UnitSendRow extends StatelessWidget {
  const _UnitSendRow({super.key, required this.node, required this.state});

  final TopologyNode node;
  final LimitUnitSend state;

  @override
  Widget build(BuildContext context) {
    final battery = node.isLeaf;
    final text = switch (state) {
      LimitUnitSend.waiting => 'aguardando a Central',
      LimitUnitSend.sent => battery
          ? 'enviado · Dispositivo Bateria, confirma ao acordar (até 60 s)'
          : 'enviado · aguardando a confirmação',
      LimitUnitSend.confirmed => 'confirmado pelo dispositivo',
      LimitUnitSend.failed => 'não confirmou',
    };
    // Cyan is the one "confirmed" colour, as on the device's LED.
    final color = switch (state) {
      LimitUnitSend.waiting || LimitUnitSend.sent => context.textSecondary,
      LimitUnitSend.confirmed => AppColors.ledCyan,
      LimitUnitSend.failed => AppColors.error,
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                    style: TextStyle(color: context.textPrimary, fontSize: 14),
                  ),
                  Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: state == LimitUnitSend.failed
                          ? AppColors.error
                          : context.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(limitUnitSendIcon(state),
                size: 22, color: color, semanticLabel: text),
          ],
        ),
      ),
    );
  }
}
