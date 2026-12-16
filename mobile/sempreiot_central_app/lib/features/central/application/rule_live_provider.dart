import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/rules/rule_runs.dart';
import '../domain/safr/safr_v2_frame.dart';
import '../domain/safr/safr_v2_payloads.dart';
import 'cause_rules_provider.dart';
import 'central_mirror_viewer.dart';
import 'rules_view_provider.dart';

/// The Central's last reports of what it did with a rule (RULE_EVENT),
/// live, from the event history.
final ruleRunsProvider = StreamProvider.autoDispose<List<RuleRun>>((ref) {
  if (ref.watch(viewedCentralProvider) != null) {
    // A phone viewing a central: the reports that came with its tables.
    return Stream.value(
        ref.watch(centralMirrorProvider.select((v) => v.config?.runs)) ??
            const []);
  }
  return watchRuleRuns(ref.watch(appDatabaseProvider));
});

/// The last reports in the history, newest first, live.
Stream<List<RuleRun>> watchRuleRuns(AppDatabase db) =>
    (db.select(db.deviceEvents)
          ..where((t) =>
              t.deviceMac.equals(safrCentralMac) &
              t.msgType.equals(SafrMsgType.ruleEvent.wire))
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(50))
        .watch()
        .map((rows) => [
              for (final r in rows)
                if (RuleRun.fromDetail(r.id, r.receivedAt, r.detailJson)
                    case final run?)
                  run,
            ]);

/// What is really running now ("Ao vivo" of Fluxo de Regras).
final ruleLiveProvider = Provider.autoDispose<RuleLiveView>((ref) {
  final nodes = ref.watch(ruleNodesProvider).where((n) => !n.retired);
  final rules = liveRules(
    runs: ref.watch(ruleRunsProvider).valueOrNull ?? const [],
    units: {
      for (final n in nodes)
        n.mac: RunUnit(
          alarmAt: n.alarmLatched ? n.alarmLatchedAt : null,
          alarmCode: n.alarmCode,
          limitWarnings: n.limitWarnings,
          ringing: n.ringing,
        ),
    },
    whileCause: {
      for (final r in ref.watch(ruleTableProvider).rules)
        if (r.duration == SafrRuleDuration.whileCause) r.id,
    },
    now: DateTime.now(),
  );
  if (rules.isNotEmpty) {
    // A report also leaves the canvas by its age alone.
    final timer = Timer(const Duration(seconds: 5), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return RuleLiveView(
    rules: rules,
    fire: ref.watch(fireAlarmActiveProvider),
    ringing: nodes.any((n) => n.ringing),
  );
});

/// The demonstration of "Fluxo de Regras" is paused: the canvas's own
/// switch, kept while the app is open.
final ruleFlowPausedProvider = StateProvider<bool>((ref) => false);
