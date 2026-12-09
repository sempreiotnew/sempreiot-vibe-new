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
/// it and two when the device itself acknowledged (protocol §15.4).
///
/// It does not wait in silence: a device that has not acknowledged is sent
/// its limits again by the tablet itself, and its row says which attempt it
/// is on and when the next one is — a mains device every 10 s, four times;
/// a battery device once per wake (it only listens when it wakes, every
/// 60 s, §15.7), three times. Only when every attempt went unanswered is the
/// device shown as "tempo esgotado", with "Tentar de novo", which starts the
/// attempts over.
///
/// Every mark is something that came back — the Central's table, a unit's
/// PENDING_LIMITS flag clearing — never a guess. Closing the sheet stops the
/// tablet's attempts, not the Central: it keeps sending (once a minute) and
/// the status line of the screen keeps saying where it stands.
///
/// Returns true when it closed by itself because everything was confirmed.
Future<bool> showLimitSendSheet(
  BuildContext context, {
  required LimitTarget target,
  required String title,
  required Future<void> Function() onRetry,
  required Future<bool> Function() onResend,
}) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => LimitSendSheet(
        target: target, title: title, onRetry: onRetry, onResend: onResend),
  );
  return done ?? false;
}

class LimitSendSheet extends ConsumerStatefulWidget {
  const LimitSendSheet({
    super.key,
    required this.target,
    required this.title,
    required this.onRetry,
    required this.onResend,
  });

  final LimitTarget target;

  /// What was saved: the zone's or the device's name.
  final String title;

  /// The whole save again, when the Central itself did not confirm it.
  final Future<void> Function() onRetry;

  /// One attempt more for the devices: the same save to the Central, which
  /// then sends every device of it its limits at once. False = the Central
  /// did not take it.
  final Future<bool> Function() onResend;

  static const keyStatus = ValueKey('limit-send-status');
  static const keyRetry = ValueKey('limit-send-retry');
  static Key unitKey(String mac) => ValueKey('limit-send-unit-$mac');
  static Key unitTextKey(String mac) => ValueKey('limit-send-unit-text-$mac');

  @override
  ConsumerState<LimitSendSheet> createState() => _LimitSendSheetState();
}

class _LimitSendSheetState extends ConsumerState<LimitSendSheet> {
  /// The attempts run from the Central's table of the save (or from
  /// "Tentar de novo"): one tick a second.
  Timer? _ticker;
  bool _started = false;
  int _elapsed = 0;

  /// Devices seen acknowledging this save. An attempt more makes the
  /// Central send to all of them again; one that already answered holds
  /// these same limits and keeps its two checks.
  final _confirmed = <String>{};

  /// The Central did not take an attempt (cable, link).
  bool _resendFailed = false;
  bool _busy = false;
  bool _closed = false;

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _start() {
    _started = true;
    _elapsed = 0;
    _resendFailed = false;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  List<TopologyNode> _units() => [
        // Only units the Central lists carry a flag that means something.
        for (final n in ref.read(limitUnitsProvider(widget.target)))
          if (n.boardState != null) n
      ];

  bool get _resends =>
      !(ref.read(limitSaveProvider)[widget.target]?.deleting ?? true);

  LimitUnitProgress _progress(TopologyNode n) => limitUnitProgress(
        started: _started,
        confirmed: _confirmed.contains(n.mac),
        battery: n.isLeaf,
        elapsedS: _elapsed,
        resends: _resends,
      );

  /// The Central's table holds the save: the attempts start, and the units
  /// seen acknowledging it are kept. Read on every build and on every tick,
  /// so a unit that just answered is never sent another attempt.
  bool _absorb() {
    final target = widget.target;
    final save = ref.read(limitSaveProvider)[target];
    final held = save != null &&
        save.centralAt != null &&
        ref.read(limitTableProvider).holds(target, save.values);
    if (!held) return false;
    if (!_started) _start();
    for (final n in _units()) {
      if (save.done.contains(n.mac) && !n.pendingLimits) _confirmed.add(n.mac);
    }
    return true;
  }

  void _tick() {
    if (!mounted) return;
    _elapsed++;
    _absorb();
    final waiting = [
      for (final n in _units())
        if (_progress(n).state == LimitUnitSend.sent) n
    ];
    if (waiting.isEmpty) {
      // Confirmed or timed out, all of them: nothing left to count.
      _ticker?.cancel();
    } else if (_resends &&
        waiting.any(
            (n) => limitAttemptDue(battery: n.isLeaf, elapsedS: _elapsed))) {
      _attempt();
    }
    setState(() {});
  }

  /// One attempt more for the devices still waiting.
  Future<void> _attempt() async {
    final ok = await widget.onResend();
    if (!mounted || ok) return;
    _ticker?.cancel();
    setState(() => _resendFailed = true);
  }

  void _closeDone() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(true);
  }

  Future<void> _retry({required bool wholeSave}) async {
    if (_busy) return;
    setState(() => _busy = true);
    if (wholeSave) {
      // The Central never confirmed: the save itself again; the attempts
      // start when its table comes back.
      _ticker?.cancel();
      _started = false;
      _resendFailed = false;
      await widget.onRetry();
    } else {
      _start();
      await _attempt();
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final save = ref.watch(limitSaveProvider)[target];
    ref.watch(limitTableProvider);
    final status = ref.watch(limitStatusProvider(target));
    final units = [
      for (final n in ref.watch(limitUnitsProvider(target)))
        if (n.boardState != null) n
    ];

    final held = _absorb();
    final rows = [for (final n in units) (n, _progress(n))];

    final centralFailed = (status?.failed ?? false) && !held;
    final failed = rows.where((r) => r.$2.state == LimitUnitSend.failed).length;
    final confirmed =
        rows.where((r) => r.$2.state == LimitUnitSend.confirmed).length;
    final battery = rows.any((r) => r.$1.isLeaf);

    // Everything confirmed: the sheet's work is over.
    if (_started && confirmed == rows.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeDone());
    }

    final String headline;
    var bad = false;
    if (centralFailed) {
      headline = status!.text(deleting: save?.deleting ?? false);
      bad = true;
    } else if (!_started) {
      headline = 'Enviando à Central…';
    } else if (_resendFailed) {
      headline = 'A Central não respondeu à nova tentativa. '
          'Verifique o cabo USB e toque em Tentar de novo.';
      bad = true;
    } else if (failed > 0) {
      final who = failed == 1
          ? '1 dispositivo não confirmou'
          : '$failed dispositivos não confirmaram';
      headline = _resends
          ? '$who depois de todas as tentativas. Toque em Tentar de novo.'
          : '$who. A Central continua enviando, uma vez por minuto.';
      bad = true;
    } else if (rows.isEmpty) {
      headline = 'Confirmado pela Central.';
    } else {
      headline = 'Confirmado pela Central · $confirmed de ${rows.length} '
          '${rows.length == 1 ? 'dispositivo confirmou' : 'dispositivos confirmaram'}'
          '${battery ? '\nDispositivo Bateria recebe ao acordar, a cada 60 s.' : ''}';
    }
    final headlineColor = bad ? AppColors.error : context.textSecondary;
    // A delete cannot be sent again: no button for its devices.
    final offerRetry =
        centralFailed || _resendFailed || (failed > 0 && _resends);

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
                  if (!_started && !centralFailed) ...[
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
                  progress: rows[i].$2,
                  resends: _resends,
                  paused: _resendFailed,
                ),
              ),
            ),
            if (offerRetry)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    key: LimitSendSheet.keyRetry,
                    onPressed:
                        _busy ? null : () => _retry(wholeSave: centralFailed),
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

/// What a unit's row says: which attempt it is on and what it waits for.
String limitUnitSendText(LimitUnitProgress p,
    {required bool battery, bool resends = true, bool paused = false}) {
  switch (p.state) {
    case LimitUnitSend.waiting:
      return 'aguardando a Central';
    case LimitUnitSend.confirmed:
      return 'confirmado pelo dispositivo';
    case LimitUnitSend.failed:
      return 'tempo esgotado · não confirmou';
    case LimitUnitSend.sent:
      if (!resends) {
        return battery
            ? 'enviado · Dispositivo Bateria, confirma ao acordar (até 60 s)'
            : 'enviado · aguardando a confirmação';
      }
      final attempt = 'tentativa ${p.attempt} de ${p.attempts}';
      if (paused) return 'enviado · $attempt';
      if (battery) {
        return '$attempt · aguardando acordar · ${p.secondsLeft} s';
      }
      return p.lastAttempt
          ? '$attempt · aguardando a confirmação · ${p.secondsLeft} s'
          : '$attempt · sem confirmação, nova tentativa em ${p.secondsLeft} s';
  }
}

class _UnitSendRow extends StatelessWidget {
  const _UnitSendRow({
    super.key,
    required this.node,
    required this.progress,
    required this.resends,
    required this.paused,
  });

  final TopologyNode node;
  final LimitUnitProgress progress;
  final bool resends;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final state = progress.state;
    final text = limitUnitSendText(progress,
        battery: node.isLeaf, resends: resends, paused: paused);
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
                    key: LimitSendSheet.unitTextKey(node.mac),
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
