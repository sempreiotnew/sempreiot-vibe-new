import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/central_mirror_viewer.dart';
import '../../application/sensor_limits_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/limits/sensor_limits.dart';
import 'device_avatar.dart';
import 'send_sheet_frame.dart';
import 'table_send_sheet.dart'
    show TableSendState, tableSendIcon, tableSendText;

/// The sending sheet ([SendSheetFrame], the app's one) of the sensor limits:
/// it follows a "Salvar na Central" and opens again from the status line of
/// the screen. The Central first, then every device the limits reach, drawn
/// as on Rede (its model with its live LED), with one check when the Central holds the limits and is sending them to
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
/// Opened with no save of this session, it only shows what the Central's table
/// and the units' flags say: nothing is sent and nothing is counted. Opened
/// when everything is already confirmed, it stays until it is closed.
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
  static const keyCentral = ValueKey('limit-send-central');
  static const keyCentralText = ValueKey('limit-send-central-text');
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

  /// Nothing was left to confirm when the sheet opened: it was opened to be
  /// read, so it does not close by itself.
  bool? _doneAtOpen;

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
    if (save == null) {
      // No save of this session: where the units stand now, by their flags.
      _started = true;
      _confirmed
        ..clear()
        ..addAll([
          for (final n in _units())
            if (!n.pendingLimits) n.mac
        ]);
      return true;
    }
    final held = save.centralAt != null &&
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
    final done = _started && confirmed == rows.length;
    _doneAtOpen ??= done;
    if (done && !_doneAtOpen!) {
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
      headline = ref.watch(mirrorViewOnlyProvider)
          ? 'A Central não fez a nova tentativa. Toque em Tentar de novo.'
          : 'A Central não respondeu à nova tentativa. '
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
          '${battery && !done ? '\nDispositivo Bateria recebe ao acordar, a cada 60 s.' : ''}';
    }
    // A delete cannot be sent again: no button for its devices.
    final offerRetry =
        centralFailed || _resendFailed || (failed > 0 && _resends);

    final central = held
        ? TableSendState.confirmed
        : centralFailed
            ? TableSendState.failed
            : save?.ack == LimitAck.ok
                ? TableSendState.accepted
                : TableSendState.sending;
    final board = ref.watch(topologyProvider
        .select((nodes) => nodes.where((n) => n.layer == 0).firstOrNull));
    final deleting = save?.deleting ?? false;
    return SendSheetFrame(
      title: 'Limites dos sensores · ${widget.title}',
      headline: headline,
      statusKey: LimitSendSheet.keyStatus,
      bad: bad,
      working: !bad && !done,
      rowCount: rows.length + 1,
      rowBuilder: (context, i) {
        if (i == 0) {
          return SendRow(
            key: LimitSendSheet.keyCentral,
            node: board,
            icon: Icons.developer_board_rounded,
            title: 'Central',
            text: centralFailed
                ? 'não confirmou'
                : tableSendText(central, null, deleting: deleting),
            textKey: LimitSendSheet.keyCentralText,
            mark: tableSendIcon(central),
            confirmed: held,
            failed: centralFailed,
          );
        }
        final (node, progress) = rows[i - 1];
        return SendRow(
          key: LimitSendSheet.unitKey(node.mac),
          node: node,
          title: deviceDisplayName(node),
          text: limitUnitSendText(progress,
              battery: node.isLeaf, resends: _resends, paused: _resendFailed),
          textKey: LimitSendSheet.unitTextKey(node.mac),
          mark: limitUnitSendIcon(progress.state),
          confirmed: progress.state == LimitUnitSend.confirmed,
          failed: progress.state == LimitUnitSend.failed,
        );
      },
      note: rows.isEmpty
          ? 'Nenhum dispositivo recebe estes limites agora.'
          : null,
      retryKey: LimitSendSheet.keyRetry,
      offerRetry: offerRetry,
      onRetry: _busy ? null : () => _retry(wholeSave: centralFailed),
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
