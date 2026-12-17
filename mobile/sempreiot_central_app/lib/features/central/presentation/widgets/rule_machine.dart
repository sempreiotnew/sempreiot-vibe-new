import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../../../shared/widgets/app_notice.dart';
import '../../../../shared/widgets/wheel_stop.dart';
import '../../application/cause_rules_provider.dart';
import '../../application/rules_view_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/led/led_language.dart';
import '../../domain/rules/cause_rules.dart';
import '../../domain/rules/rule_runs.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import 'device_avatar.dart';
import 'device_command_widgets.dart' show alarmRingColor;
import 'rule_flow_motion.dart' show RuleFlowStatus, ruleDemoColor;
import 'rule_machine_layout.dart';
import 'rule_machine_painter.dart';

// "Fluxo 3D" (2026-12-16): the rules of "Fluxo de Regras" drawn as machines
// — the devices that trigger a rule on trays, the rule as two gears with a
// window per condition, the action as a button, the devices it reaches on
// trays — one under the other on one canvas. On trial beside the first
// canvas (`rule_flow.dart`), which it does not touch: either one can be
// taken away alone.
//
// Dumb widgets over the rows the providers built, so a phone viewing a
// central over MQTT shows the same as the Central.
//
// What moves is either the demonstration — every rule in sight, in a colour
// no LED and no alarm uses; nothing is sent — or the rules the Central said
// it ran, never both. Red is only ever the device's own: its LED, its
// picture in alarm, and the words of what it or the Central said.
//
// The one exception, asked by the product owner (2026-12-16): a TAPPED
// device plays the rule it was tapped in once, and for that run who triggers and who sounds
// are drawn in the alarm they would be in, as Rede draws a real one
// ([DeviceAlarmSimulation]), each under the word "Simulação". Never while
// anything real goes on, never for a device that is not heard.

/// Who stands on one tray.
class _Side {
  _Side({
    required this.id,
    required this.title,
    required this.all,
    required this.shown,
  });

  /// "c3" (who triggers, zone 3) · "c+" (the other zones) · "e0" (the
  /// rule's first output).
  final String id;
  final String title;
  final List<TopologyNode> all;
  final List<TopologyNode> shown;

  int get more => all.length - shown.length;
  TraySlots get slots => (devices: shown.length, more: more > 0);
}

/// One word about a device of a running rule, and what it means.
class _Tag {
  const _Tag(this.text, this.color, this.meaning);

  final String text;
  final Color color;
  final String meaning;
}

/// One rule on the canvas, ready to draw.
class _Lane {
  _Lane({
    required this.row,
    required this.causes,
    required this.outs,
    required this.layout,
    required this.run,
    required this.live,
    required this.top,
  });

  final RuleRow row;
  final List<_Side> causes;
  final List<_Side> outs;
  final MachineLayout layout;
  final MachineRun run;
  final LiveRule? live;

  /// Where it begins on the canvas.
  final double top;

  Rect get bounds => Offset(_margin, top) & layout.size;
}

const _margin = 14.0;
const _laneGap = 16.0;

/// The device that was tapped, and the rule it was tapped in: only that one
/// plays, also when the device is in others.
class _Hero {
  const _Hero(this.mac, this.name, this.rule,
      {required this.triggers, required this.from});

  final String mac;
  final String name;
  final int rule;

  /// It triggers the rule; else it is a siren the rule makes sound.
  final bool triggers;
  final double from;
}

class RuleMachineCanvas extends StatefulWidget {
  const RuleMachineCanvas({
    super.key,
    required this.rows,
    required this.nodes,
    required this.units,
    required this.zones,
    required this.onPick,
    required this.onFullScreen,
    required this.paused,
    required this.onPaused,
    this.live = const RuleLiveView(),
    this.linkDown = false,
    this.onTouch,
    this.fullScreen = false,
    this.maxHeight = 560,
  });

  final List<RuleRow> rows;
  final List<TopologyNode> nodes;
  final List<RuleUnit> units;
  final List<SafrLabel> zones;

  /// A rule's machine was tapped.
  final ValueChanged<int> onPick;

  /// Opens the canvas alone on the whole screen, or — when [fullScreen] —
  /// leaves it.
  final VoidCallback onFullScreen;

  /// The demonstration stands still. What is real never does.
  final bool paused;
  final ValueChanged<bool> onPaused;
  final RuleLiveView live;

  /// The Central is not connected: nothing real can arrive.
  final bool linkDown;

  /// A finger went down on the canvas (true) / the last one left (false).
  final ValueChanged<bool>? onTouch;
  final bool fullScreen;
  final double maxHeight;

  static const keySearch = ValueKey('rule-machine-search');
  static const keyZoomIn = ValueKey('rule-machine-zoom-in');
  static const keyZoomOut = ValueKey('rule-machine-zoom-out');
  static const keyFit = ValueKey('rule-machine-fit');
  static const keyFullScreen = ValueKey('rule-machine-full-screen');
  static ValueKey<String> ruleKey(int id) => ValueKey('rule-machine-rule-$id');
  static ValueKey<String> stateKey(int id) =>
      ValueKey('rule-machine-state-$id');
  static ValueKey<String> causeKey(int id, String mac) =>
      ValueKey('rule-machine-$id-cause-$mac');
  static ValueKey<String> outputKey(int id, String mac) =>
      ValueKey('rule-machine-$id-output-$mac');

  /// The "+N" of a tray: [side] as in "c3" / "e0".
  static ValueKey<String> moreKey(int id, String side) =>
      ValueKey('rule-machine-$id-more-$side');

  /// Devices drawn per tray; the others are behind "+N".
  static const trayCap = 3;

  /// Trays on the side that triggers; more zones share the last one.
  static const zoneCap = 4;
  static const minScale = 0.25;
  static const maxScale = 3.0;

  @override
  State<RuleMachineCanvas> createState() => RuleMachineCanvasState();
}

class RuleMachineCanvasState extends State<RuleMachineCanvas> {
  final _transform = TransformationController();
  final _search = TextEditingController();

  /// What the last fit was made for; a pan or a zoom is kept otherwise.
  Object? _fitFor;
  Size _viewport = Size.zero;
  Size _content = Size.zero;
  int _fingers = 0;
  List<_Lane> _lanes = const [];

  /// The same rule keeps the same layout, so what stands still is not
  /// painted again with every message of the network.
  final _layouts = <String, MachineLayout>{};

  // ── What moves ──

  /// A timer, not a ticker: a ticker asks for a frame at every refresh of the
  /// screen, and each one draws the whole canvas, moved or not.
  Timer? _steps;
  int _stepped = 0;

  /// How long a step lasts. Longer on a slow device (see [watchFrames]).
  int _stepMs = _quick;
  static const _quick = 33, _calm = 50, _slow = 100;

  /// Seconds of movement so far.
  double _now = 0;

  /// One clock per rule: only the rule that moves is drawn again.
  final _clocks = <int, MachineClock>{};
  MachineClock clockOf(int ruleId) => _clocks[ruleId] ??= MachineClock();

  /// The demonstration: the rules on show and since when. Every rule in
  /// sight plays, over and over; one out of sight costs nothing.
  final _shows = <int, double>{};

  /// When a rule may play again, and how often it has.
  final _nextAt = <int, double>{};
  final _turns = <int, int>{};
  int? _lastShown;

  /// The tapped device runs alone, once; then the rules go on as before.
  _Hero? _hero;

  /// The last one tapped keeps its place on the tray, out of "+N".
  String? _front;

  @visibleForTesting
  String? get hero => _hero?.mac;

  /// The rules the demonstration may show: held by the Central as drawn,
  /// switched on, with who triggers, an action and who sounds.
  Set<int> _demonstrable = const {};

  /// How many play together. Less once the device proves too slow for it
  /// (see [watchFrames]); the rules then take turns.
  int _room = 1 << 20;
  int _frames = 0;
  int _slowFrames = 0;

  /// When the steps of each report began to play, by its id.
  final _playedFrom = <int, double>{};
  int? _focused;
  bool _still = false;

  /// Not behind another screen or tab.
  bool _onTop = true;

  /// The rules the demonstration shows now.
  @visibleForTesting
  Set<int> get showing => _shows.keys.toSet();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addTimingsCallback(watchFrames);
  }

  /// Keeps the demonstration from slowing the app down. Each time a third of
  /// the last 60 frames took more than half a step to make, it asks for
  /// less: first fewer steps a second, then half as many rules together
  /// (never less than one), then fewer steps again. It stays so while this
  /// canvas is open.
  @visibleForTesting
  void watchFrames(List<FrameTiming> timings) {
    if (_shows.isEmpty && _hero == null) {
      _frames = _slowFrames = 0;
      return;
    }
    for (final t in timings) {
      final took = t.buildDuration + t.rasterDuration;
      _frames++;
      if (took.inMilliseconds * 2 > _stepMs) _slowFrames++;
    }
    if (_frames < 60) return;
    final slow = _slowFrames * 3 >= _frames;
    _frames = _slowFrames = 0;
    if (!slow) return;
    if (_stepMs == _quick) {
      _pace(_calm);
    } else if (_shows.length > 1) {
      _room = _shows.length ~/ 2;
      _shows.keys.skip(_room).toList().forEach(_stopShow);
    } else {
      _pace(_slow);
    }
  }

  void _pace(int ms) {
    if (_stepMs == ms) return;
    _stepMs = ms;
    if (_steps == null) return;
    _stop();
    _start();
  }

  void _start() {
    _stepped = 0;
    _steps = Timer.periodic(Duration(milliseconds: _stepMs), _step);
  }

  void _stop() {
    _steps?.cancel();
    _steps = null;
  }

  void _step(Timer t) {
    final steps = t.tick - _stepped;
    _stepped = t.tick;
    // Nothing is drawn while the app is away.
    if (!WidgetsBinding.instance.framesEnabled) return;
    // A long gap is not caught up with.
    _now += math.min(0.2, steps * _stepMs / 1000);
    _advance();
  }

  void _advance() {
    if (!widget.live.idle) {
      for (final lane in _lanes) {
        final live = lane.live;
        if (live == null) continue;
        final age = _now - (_playedFrom[live.runId] ?? double.negativeInfinity);
        final rings = lane.outs.any((o) => o.shown.any((n) => n.ringing));
        clockOf(live.ruleId).set(rings && age.isFinite
            ? math.max(0, age)
            : age.clamp(0.0, MachineTime.played).toDouble());
      }
      return;
    }
    final seen = _seen;
    final hero = _hero;
    if (hero != null) {
      final seconds = _now - hero.from;
      if (seconds >= MachineTime.heroEnd) return _release();
      for (final l in _lanes) {
        if (l.row.id != hero.rule) continue;
        l.bounds.overlaps(seen)
            ? clockOf(l.row.id)
                .set(MachineTime.heroAge(seconds), seconds: seconds)
            : clockOf(l.row.id).set(-1);
      }
      return;
    }
    final order = [
      for (final l in _lanes)
        if (_demonstrable.contains(l.row.id) && l.bounds.overlaps(seen))
          l.row.id,
    ];
    for (final id in _shows.keys.toList()) {
      final age = _now - _shows[id]!;
      if (age < MachineTime.end && order.contains(id)) {
        clockOf(id).set(age);
      } else {
        _stopShow(id);
      }
    }
    if (widget.paused || order.isEmpty) return;
    // From the one after the last that began, so all get their turn when
    // not all fit.
    final from = order.indexOf(_lastShown ?? -1) + 1;
    for (var i = 0; i < order.length && _shows.length < _room; i++) {
      final id = order[(from + i) % order.length];
      if (_shows.containsKey(id)) continue;
      // One after the other at first, not all in the same step.
      if (_now < (_nextAt[id] ??= _now + MachineTime.apart * (i + 1))) continue;
      _shows[id] = _now;
      _lastShown = id;
      clockOf(id).set(0, turn: _turns[id] = (_turns[id] ?? -1) + 1);
    }
  }

  /// [n] was tapped in [row]: that rule plays from it — or, a siren, until
  /// it sounds. Tapped there again, it lets go.
  void _tapped(RuleRow row, TopologyNode n, {required bool triggers}) {
    if (!widget.live.idle) return;
    final was = _hero;
    if (was != null &&
        was.mac == n.mac &&
        was.rule == row.id &&
        was.triggers == triggers) {
      return _release();
    }
    if (!_demonstrable.contains(row.id)) {
      showAppNotice(
          context,
          row.rule.enabled
              ? 'A regra ${row.number} ainda não pode ser simulada: ela '
                  'precisa estar completa e salva na Central.'
              : 'A regra ${row.number} está desligada: nada aconteceria.');
      return;
    }
    _letGo();
    _stopShows();
    setState(() {
      _front = n.mac;
      _hero = _Hero(n.mac, deviceDisplayName(n), row.id,
          triggers: triggers, from: _now);
      // Whoever's turn it is triggers the rule of a tapped siren.
      final turn = _turns[row.id] = (_turns[row.id] ?? -1) + (triggers ? 0 : 1);
      // Less movement asked for: the last step, still.
      clockOf(row.id).set(_still ? MachineTime.played : 0, turn: turn);
      _sync();
    });
  }

  void _letGo() {
    if (_hero case final hero?) clockOf(hero.rule).set(-1);
    _hero = null;
    _nextAt.clear();
  }

  void _release() {
    if (_hero == null) return;
    setState(() {
      _letGo();
      _sync();
    });
  }

  Rect get _seen => Rect.fromPoints(
        _transform.toScene(Offset.zero),
        _transform.toScene(_viewport.bottomRight(Offset.zero)),
      );

  void _stopShow(int id) {
    if (_shows.remove(id) == null) return;
    clockOf(id).set(-1);
    _nextAt[id] = _now + MachineTime.rest;
  }

  void _stopShows() => _shows.keys.toList().forEach(_stopShow);

  Set<int> _findDemonstrable() => {
        for (final r in widget.rows)
          if (r.rule.enabled &&
              !r.dirty &&
              r.action != null &&
              r.outputs.isNotEmpty &&
              widget.units.any((u) => ruleCauseHits(r.rule, u)))
            r.id,
      };

  /// New reports start to play, and the clock runs only while something
  /// moves.
  void _sync() {
    final live = widget.live;
    _demonstrable = _findDemonstrable();
    if (_hero case final hero?
        when !live.idle || !_demonstrable.contains(hero.rule)) {
      _letGo();
    }
    if (!live.idle || widget.paused || _still) _stopShows();
    for (final id in _shows.keys.toList()) {
      if (!_demonstrable.contains(id)) _stopShow(id);
    }
    for (final l in live.rules) {
      _playedFrom.putIfAbsent(
          l.runId, () => l.fresh && !_still ? _now : _now - MachineTime.played);
    }
    // What no longer runs stands still again.
    for (final e in _clocks.entries) {
      if (live.of(e.key) == null &&
          !_shows.containsKey(e.key) &&
          e.key != _hero?.rule) {
        e.value.set(-1);
      }
    }
    if (_still) {
      for (final l in live.rules) {
        clockOf(l.ruleId).set(MachineTime.played);
      }
    }
    final run = !_still &&
        _onTop &&
        (live.rules.isNotEmpty ||
            live.idle &&
                (_hero != null || !widget.paused && _demonstrable.isNotEmpty));
    if (run && _steps == null) {
      _start();
    } else if (!run) {
      _stop();
    }
  }

  void _pause() => widget.onPaused(!widget.paused);

  void _replay() => setState(() {
        for (final l in widget.live.rules) {
          _playedFrom[l.runId] = _now;
        }
      });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _onTop = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(RuleMachineCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    if (_fingers > 0) widget.onTouch?.call(false);
    WidgetsBinding.instance.removeTimingsCallback(watchFrames);
    _stop();
    for (final c in _clocks.values) {
      c.dispose();
    }
    _transform.dispose();
    _search.dispose();
    super.dispose();
  }

  void _finger(int delta) {
    final was = _fingers > 0;
    _fingers = math.max(0, _fingers + delta);
    if ((_fingers > 0) != was) widget.onTouch?.call(_fingers > 0);
  }

  // ── Who stands where ──

  String get _query => _search.text.trim().toLowerCase();

  bool _matches(TopologyNode n) =>
      _query.isEmpty || deviceDisplayName(n).toLowerCase().contains(_query);

  _Side _side(int rule, String id, String title, Iterable<RuleUnit> units,
      Map<String, TopologyNode> byMac) {
    final all = [
      for (final u in units)
        if (byMac[u.mac] case final n?) n,
    ];
    final live = widget.live.of(rule);
    // Who is running or searched for is never behind "+N"; then one of each
    // product, so a tray shows what is in it.
    final kinds = <int?>{};
    final rank = {
      for (final n in all)
        n.mac: live != null &&
                    (live.causes.contains(n.mac) ||
                        live.units.contains(n.mac)) ||
                live == null && n.mac == _front
            ? 0
            : _query.isNotEmpty && _matches(n)
                ? 1
                : kinds.add(n.productCode)
                    ? 2
                    : 3,
    };
    var shown = all;
    if (all.length > RuleMachineCanvas.trayCap) {
      final first = [
        for (var r = 0; r < 4; r++)
          for (final n in all)
            if (rank[n.mac] == r) n.mac,
      ].take(RuleMachineCanvas.trayCap).toSet();
      shown = [
        for (final n in all)
          if (first.contains(n.mac)) n,
      ];
    }
    return _Side(id: id, title: title, all: all, shown: shown);
  }

  /// Who triggers [row]: a tray per zone.
  List<_Side> _causes(RuleRow row, Map<String, TopologyNode> byMac) {
    final hits = [
      for (final u in widget.units)
        if (byMac.containsKey(u.mac) && ruleCauseHits(row.rule, u)) u,
    ];
    if (hits.isEmpty) return [_side(row.id, 'c', '', const [], byMac)];
    final ids = <int>{
      for (final z in widget.zones)
        if (hits.any((u) => u.zoneId == z.id)) z.id,
      for (final u in hits) u.zoneId,
    }.toList();
    String title(int id) =>
        widget.zones.where((z) => z.id == id).map((z) => z.name).firstOrNull ??
        'Sem zona';
    final own = ids.length <= RuleMachineCanvas.zoneCap
        ? ids
        : ids.take(RuleMachineCanvas.zoneCap - 1).toList();
    return [
      for (final id in own)
        _side(row.id, 'c$id', title(id), hits.where((u) => u.zoneId == id),
            byMac),
      if (own.length < ids.length)
        _side(row.id, 'c+', 'Mais ${ids.length - own.length} zonas',
            hits.where((u) => !own.contains(u.zoneId)), byMac),
    ];
  }

  /// Who acts: a tray per output the rule names, in the rule's order.
  List<_Side> _outs(RuleRow row, Map<String, TopologyNode> byMac) =>
      row.rule.effects.isEmpty
          ? [_side(row.id, 'e', '', const [], byMac)]
          : [
              for (var i = 0; i < row.rule.effects.length; i++)
                _side(
                  row.id,
                  'e$i',
                  i < row.effects.length ? row.effects[i] : 'saída',
                  row.outputs
                      .where((u) => selectorHolds(row.rule.effects[i], u)),
                  byMac,
                ),
            ];

  static const _callPoint = 0x0202;

  MachineRun _run(RuleRow row, List<_Side> causes, List<_Side> outs) {
    final live = widget.live.of(row.id);
    final cells = [
      for (var t = 0; t < causes.length; t++)
        for (var c = 0; c < causes[t].shown.length; c++) (t, c),
    ];
    TopologyNode at((int, int) p) => causes[p.$1].shown[p.$2];
    final hero = _hero;
    final plays = hero != null && hero.rule == row.id;
    return MachineRun(
      hero: plays && hero.triggers
          ? {
              for (final p in cells)
                if (at(p).mac == hero.mac) p,
            }
          : null,
      simulation: plays ? _simulate(row, cells, at, outs) : null,
      live: live != null,
      color: live == null ? ruleDemoColor(context) : _runColor(live),
      causes: cells,
      smokes: row.rule.isFire
          ? {
              for (final p in cells)
                if (at(p).productCode != _callPoint) p,
            }
          : const {},
      liveCauses: {
        if (live != null)
          for (final p in cells)
            if (live.causes.contains(at(p).mac)) p,
      },
      ended: live?.what == SafrRuleEventWhat.ended,
      conditionFalse: live?.what == SafrRuleEventWhat.conditionFalse,
      outs: {
        for (var i = 0; i < outs.length; i++)
          if (live == null
              ? outs[i].all.isNotEmpty
              : live.fired &&
                  outs[i].all.any((n) => live.units.contains(n.mac)))
            i,
      },
      timed: _timed(row),
      gates: row.conditions.length,
      jammed: row.faults.isNotEmpty,
    );
  }

  static bool _timed(RuleRow row) =>
      row.rule.duration == SafrRuleDuration.timed ||
      row.rule.duration == SafrRuleDuration.asAction &&
          (row.action?.durationS ?? 0) > 0;

  /// What [row] would do, by its own action and duration. A device that is
  /// not heard does nothing; one really in alarm shows its own.
  MachineSimulation _simulate(RuleRow row, List<(int, int)> cells,
      TopologyNode Function((int, int)) at, List<_Side> outs) {
    bool can(TopologyNode n) => n.online && n.heard && !n.alarmLatched;
    final whileCause = row.rule.duration == SafrRuleDuration.whileCause;
    return MachineSimulation(
      // A limit of a reading is an alert, not an alarm: no red.
      alarms: {
        if (row.rule.isFire)
          for (final p in cells)
            if (can(at(p))) p,
      },
      sirens: {
        for (var o = 0; o < outs.length; o++)
          for (var c = 0; c < outs[o].shown.length; c++)
            if (can(outs[o].shown[c])) (o, c),
      },
      mode: row.action?.mode ?? SafrSoundMode.silent,
      causeUntil: whileCause ? MachineTime.causeOver : MachineTime.end,
      soundUntil: whileCause
          ? MachineTime.soundOver
          : _timed(row)
              ? MachineTime.fade
              : MachineTime.end,
    );
  }

  MachineLayout _layout(List<_Side> causes, List<_Side> outs, bool column) {
    String key(List<_Side> sides) => [
          for (final s in sides) '${s.shown.length}${s.more > 0 ? '+' : ''}'
        ].join(',');
    return _layouts['$column|${key(causes)}|${key(outs)}'] ??= MachineLayout(
      [for (final s in causes) s.slots],
      [for (final s in outs) s.slots],
      column: column,
    );
  }

  List<_Lane> _buildLanes(bool column) {
    final byMac = {for (final n in widget.nodes) n.mac: n};
    var top = _margin;
    return [
      for (final row in widget.rows)
        () {
          final causes = _causes(row, byMac);
          final outs = _outs(row, byMac);
          final lane = _Lane(
            row: row,
            causes: causes,
            outs: outs,
            layout: _layout(causes, outs, column),
            run: _run(row, causes, outs),
            live: widget.live.of(row.id),
            top: top,
          );
          top += lane.layout.size.height + _laneGap;
          return lane;
        }(),
    ];
  }

  // ── Where the canvas looks ──

  void _place(Rect r, {required bool centred}) {
    final s = [
      widget.fullScreen && r.width < 500 ? 1.4 : 1.0,
      _viewport.width / r.width,
      if (centred) _viewport.height / r.height,
    ].reduce(math.min).clamp(RuleMachineCanvas.minScale, 1.4).toDouble();
    final free = _viewport.height - r.height * s;
    _transform.value = Matrix4.translationValues(
      _viewport.width / 2 - r.center.dx * s,
      free > 0 && (widget.fullScreen || !centred)
          ? free / 2 - r.top * s
          : -r.top * s,
      0,
    ).multiplied(Matrix4.diagonal3Values(s, s, s));
  }

  /// All the rules fitted to the canvas's width, from the top.
  void _fit() {
    if (_viewport.isEmpty || _content.isEmpty) return;
    _place(Offset.zero & _content, centred: false);
  }

  /// After a layout: to the rule that just started to run; with none any
  /// more, back to all. A finger on the canvas is never fought.
  void _settle({required bool refit}) {
    if (!mounted) return;
    final lane = _lanes.where((l) => l.live != null).fold<_Lane?>(
        null,
        (best, l) => best == null ||
                widget.live.rules.indexOf(l.live!) <
                    widget.live.rules.indexOf(best.live!)
            ? l
            : best);
    final moved = lane?.live?.runId != _focused;
    if ((!refit && !moved) || (_fingers > 0 && !refit)) return;
    _focused = lane?.live?.runId;
    if (lane == null || _viewport.isEmpty) {
      _fit();
    } else {
      _place(lane.bounds.inflate(_margin / 2), centred: !lane.layout.column);
    }
  }

  /// Zooms around the middle of the canvas.
  void _zoom(double factor) {
    final now = _transform.value.getMaxScaleOnAxis();
    final f = (now * factor)
            .clamp(RuleMachineCanvas.minScale, RuleMachineCanvas.maxScale)
            .toDouble() /
        now;
    final c = _viewport.center(Offset.zero);
    _transform.value = Matrix4.translationValues(c.dx, c.dy, 0)
        .multiplied(Matrix4.diagonal3Values(f, f, f))
        .multiplied(Matrix4.translationValues(-c.dx, -c.dy, 0))
        .multiplied(_transform.value);
  }

  // ── What is said ──

  static Color _liveColor(LiveRule l) => switch (l.what) {
        SafrRuleEventWhat.ended => AppColors.info,
        SafrRuleEventWhat.fired when !l.code.isLimit => alarmRingColor,
        SafrRuleEventWhat.fired => AppColors.trouble,
        _ => AppColors.warning,
      };

  /// The path of a real run: blue, so that red stays the devices' own word;
  /// amber when it stopped on the way.
  static Color _runColor(LiveRule l) => switch (l.what) {
        SafrRuleEventWhat.fired => const Color(0xFF1D78B5),
        SafrRuleEventWhat.ended => AppColors.info,
        _ => AppColors.warning,
      };

  static _Tag? _causeTag(LiveRule? l, TopologyNode n) {
    if (l == null ||
        l.what == SafrRuleEventWhat.ended ||
        !l.causes.contains(n.mac)) {
      return null;
    }
    return l.code.isLimit
        ? _Tag('Aviso', AppColors.trouble, ruleEventCauseWords(l.code))
        : _Tag('Alarme', AppColors.error, ruleEventCauseWords(l.code));
  }

  /// What is said over a siren of a rule that fired: its own word first,
  /// then what the Central said it did. Never that it sounds because the
  /// rule says it should.
  _Tag? _outputTag(LiveRule? l, TopologyNode n) {
    if (l == null || !l.fired) return null;
    if (n.ringing) {
      return const _Tag('Tocando', AppColors.error,
          'O dispositivo informou que está tocando');
    }
    if (l.units.contains(n.mac)) {
      return n.alarmLatched && n.alarmCode == SafrEventCode.sounderOn
          ? const _Tag('Acionada', AppColors.error,
              'Em alarme até o rearme; não está tocando agora')
          : const _Tag('Enviado', AppColors.warning,
              'A Central enviou; o dispositivo não informou que está tocando');
    }
    return l.capped
        ? _Tag('Não informado', context.textSecondary,
            'A Central informa até 16 sirenes por regra')
        : _Tag('Sem envio', context.textSecondary,
            'A Central não enviou por esta regra: já acionada antes');
  }

  (String, Color) _state(_Lane lane) {
    final row = lane.row;
    if (lane.live case final l?) {
      return (
        switch (l.what) {
          SafrRuleEventWhat.fired => 'Disparou',
          SafrRuleEventWhat.ended => 'Terminou',
          SafrRuleEventWhat.conditionFalse => 'Condição falsa',
          SafrRuleEventWhat.noOutput => 'Sem sirene',
        },
        _liveColor(l),
      );
    }
    if (_sending(row)) return ('Enviando…', AppColors.secondary);
    if (row.dirty) return ('Não enviada', AppColors.warning);
    if (row.faults.isNotEmpty) return ('Com falha', AppColors.error);
    if (!row.rule.enabled) return ('Desligada', context.textSecondary);
    return ('Ligada', AppColors.success);
  }

  static bool _sending(RuleRow row) =>
      row.status?.phase == TableSyncPhase.sending;

  Widget _status() {
    final live = widget.live;
    if (live.idle) {
      final some = _demonstrable.isNotEmpty;
      if (_hero case final hero?) {
        final number =
            widget.rows.where((r) => r.id == hero.rule).firstOrNull?.number;
        return RuleFlowStatus(
          live: false,
          color: ruleDemoColor(context),
          text: 'Simulação: ${hero.name} '
              '${hero.triggers ? 'dispara a' : 'toca na'} regra $number. '
              'Nada está sendo enviado.',
          button: 'Parar',
          buttonIcon: Icons.stop_rounded,
          onButton: _release,
        );
      }
      return RuleFlowStatus(
        live: false,
        color: ruleDemoColor(context),
        text: !some
            ? 'Nenhuma regra ligada na Central tem quem dispara e quem toca.'
            : widget.linkDown
                ? 'Mostra como cada regra funciona. Com a Central '
                    'desconectada, o que é real não aparece aqui.'
                : 'Mostra como cada regra funciona. Nada está sendo enviado.',
        button: widget.paused ? 'Continuar' : 'Pausar',
        buttonIcon:
            widget.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
        onButton: some && !_still ? _pause : null,
      );
    }
    final first = live.rules.firstOrNull;
    TopologyNode? nodeOf(String mac) =>
        widget.nodes.where((n) => n.mac == mac).firstOrNull;
    return RuleFlowStatus(
      live: true,
      color: first == null ? AppColors.error : _liveColor(first),
      text: ruleLiveWords(
        live,
        numberOf: (id) =>
            widget.rows.where((r) => r.id == id).firstOrNull?.number,
        nameOf: (mac) => switch (nodeOf(mac)) {
          final n? => deviceDisplayName(n),
          null => mac,
        },
        ringing: (mac) => nodeOf(mac)?.ringing ?? false,
      ),
      button: 'Rever',
      buttonIcon: Icons.replay_rounded,
      onButton: first == null || _still ? null : _replay,
    );
  }

  void _openList(RuleRow row, String title, String sub, _Side side) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: context.surfaceColor,
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        builder: (_) => _TrayDevices(
          title: title,
          sub: 'Regra ${row.number} · $sub',
          nodes: side.all,
          zones: {for (final z in widget.zones) z.id: z.name},
          onTap: widget.live.idle
              ? (n) => _tapped(row, n, triggers: side.id.startsWith('c'))
              : null,
        ),
      );

  double _opacityOf(_Lane lane) {
    if (lane.live != null) return 1;
    if (_lanes.any((l) => l.live != null)) return 0.35;
    if (_hero != null && _hero!.rule != lane.row.id) return 0.35;
    return 1;
  }

  // ── The canvas ──

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(widget.fullScreen ? 0 : 12),
        border: widget.fullScreen
            ? null
            : Border.all(color: context.borderColor.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: widget.fullScreen ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: _toolbar(),
          ),
          Divider(height: 1, color: context.borderColor.withValues(alpha: 0.6)),
          if (widget.rows.isNotEmpty || !widget.live.idle) _status(),
          if (widget.fullScreen) Expanded(child: _canvas()) else _canvas(),
        ],
      ),
    );
  }

  Widget _toolbar() {
    final n = widget.rows.length;
    final search = SizedBox(
      height: 40,
      child: TextField(
        key: RuleMachineCanvas.keySearch,
        controller: _search,
        onChanged: (_) => setState(() {}),
        textInputAction: TextInputAction.search,
        style: TextStyle(color: context.textPrimary, fontSize: 14),
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Buscar dispositivo…',
          hintStyle: TextStyle(color: context.textSecondary, fontSize: 14),
          prefixIcon: Icon(Icons.search_rounded,
              size: 18, color: context.textSecondary),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Limpar',
                  icon: Icon(Icons.close_rounded,
                      size: 16, color: context.textSecondary),
                  onPressed: () => setState(_search.clear),
                ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(20),
            borderSide: BorderSide(color: context.borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(20),
            borderSide:
                BorderSide(color: context.borderColor.withValues(alpha: 0.6)),
          ),
        ),
      ),
    );
    Widget button(Key key, String tip, IconData icon, VoidCallback onTap) =>
        IconButton(
          key: key,
          tooltip: tip,
          onPressed: onTap,
          icon: Icon(icon, size: 22, color: context.textPrimary),
        );
    final buttons = [
      button(RuleMachineCanvas.keyZoomOut, 'Diminuir', Icons.remove_rounded,
          () => _zoom(1 / 1.25)),
      button(RuleMachineCanvas.keyZoomIn, 'Aumentar', Icons.add_rounded,
          () => _zoom(1.25)),
      button(RuleMachineCanvas.keyFit, 'Centralizar e ajustar',
          Icons.filter_center_focus_rounded, _fit),
      if (widget.fullScreen)
        IconButton.filledTonal(
          key: RuleMachineCanvas.keyFullScreen,
          tooltip: 'Fechar',
          onPressed: widget.onFullScreen,
          style: IconButton.styleFrom(
            backgroundColor: AppColors.secondary.withValues(alpha: 0.18),
            foregroundColor: AppColors.secondary,
          ),
          icon: const Icon(Icons.close_rounded, size: 22),
        )
      else
        button(RuleMachineCanvas.keyFullScreen, 'Tela cheia',
            Icons.fullscreen_rounded, widget.onFullScreen),
    ];
    Widget title(String text) => Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        );
    final count = '$n ${n == 1 ? 'regra' : 'regras'}';
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= 760
          ? Row(
              children: [
                Expanded(
                    child: title(n == 0
                        ? 'Fluxo 3D'
                        : '$count · toque em um dispositivo para '
                            'simular')),
                const SizedBox(width: 12),
                SizedBox(width: 260, child: search),
                const SizedBox(width: 4),
                ...buttons,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                search,
                const SizedBox(height: 4),
                Row(children: [
                  Expanded(child: title(n == 0 ? 'Fluxo 3D' : count)),
                  ...buttons,
                ]),
              ],
            ),
    );
  }

  Widget _canvas() => LayoutBuilder(
        builder: (context, c) {
          // An upright phone has no width for the machine from left to
          // right: there it runs from top to bottom.
          final column = c.maxWidth < 620 &&
              MediaQuery.orientationOf(context) == Orientation.portrait;
          _lanes = _buildLanes(column);
          _content = Size(
            (column ? MachineLayout.columnWidth : MachineLayout.flowWidth) +
                _margin * 2,
            _lanes.isEmpty ? 0 : _lanes.last.bounds.bottom + _margin,
          );
          final fitted = math.min(1.0, c.maxWidth / _content.width);
          final height = widget.fullScreen
              ? c.maxHeight
              : (_content.height * fitted)
                  .clamp(220.0, math.max(220.0, widget.maxHeight))
                  .toDouble();
          _viewport = Size(c.maxWidth, height);
          final fitFor = (_viewport, _content);
          final refit = fitFor != _fitFor;
          _fitFor = fitFor;
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _settle(refit: refit));
          if (widget.rows.isEmpty) {
            return SizedBox(
              height: height,
              child: Center(
                child: Text(
                  'Nenhuma regra ainda. Crie a primeira em Frases.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: context.textSecondary, fontSize: 14),
                ),
              ),
            );
          }
          return SizedBox(
            height: height,
            child: Listener(
              onPointerDown: (_) => _finger(1),
              onPointerUp: (_) => _finger(-1),
              onPointerCancel: (_) => _finger(-1),
              // On the canvas the wheel moves the canvas alone.
              child: WheelStop(
                child: InteractiveViewer(
                  transformationController: _transform,
                  constrained: false,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  minScale: RuleMachineCanvas.minScale,
                  maxScale: RuleMachineCanvas.maxScale,
                  // The canvas has its own zoom: a large system font only
                  // grows its words as far as their places do.
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.1,
                    child: SizedBox(
                      width: _content.width,
                      height: _content.height,
                      // Beside the devices: the tapped one lets go.
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _hero == null ? null : _release,
                        child: Stack(
                          children: [
                            for (final lane in _lanes)
                              Positioned(
                                left: _margin,
                                top: lane.top,
                                width: lane.layout.size.width,
                                height: lane.layout.size.height,
                                child: _faded(lane, _laneView(lane)),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );

  /// A rule that is off has no colour; while one really runs, the
  /// others step back.
  Widget _faded(_Lane lane, Widget child) {
    final o = _opacityOf(lane);
    if (lane.live != null || lane.row.rule.enabled) {
      return Opacity(opacity: o, child: child);
    }
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final a = 0.6 * o;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix([
        r, g, b, 0, 0, //
        r, g, b, 0, 0, //
        r, g, b, 0, 0, //
        0, 0, 0, a, 0,
      ]),
      child: child,
    );
  }

  Widget _laneView(_Lane lane) {
    final row = lane.row;
    final (word, color) = _state(lane);
    return _MachineView(
      key: ValueKey('rule-machine-${row.id}'),
      lane: lane,
      clock: clockOf(row.id),
      word: word,
      wordColor: color,
      matches: _matches,
      causeTag: (n) => _causeTag(lane.live, n),
      outputTag: (n) => _outputTag(lane.live, n),
      onPick: () => widget.onPick(row.id),
      hero: _hero?.rule == row.id ? _hero!.mac : null,
      onDevice: widget.live.idle
          ? (n, triggers) => _tapped(row, n, triggers: triggers)
          : null,
      onMore: (title, sub, side) => _openList(row, title, sub, side),
    );
  }
}

/// One rule: the machine, its devices and its words.
class _MachineView extends StatelessWidget {
  const _MachineView({
    super.key,
    required this.lane,
    required this.clock,
    required this.word,
    required this.wordColor,
    required this.matches,
    required this.causeTag,
    required this.outputTag,
    required this.onPick,
    required this.hero,
    required this.onDevice,
    required this.onMore,
  });

  final _Lane lane;
  final MachineClock clock;
  final String word;
  final Color wordColor;
  final bool Function(TopologyNode) matches;
  final _Tag? Function(TopologyNode) causeTag;
  final _Tag? Function(TopologyNode) outputTag;
  final VoidCallback onPick;

  /// The tapped device, when it plays this rule.
  final String? hero;

  /// A device was tapped, where it triggers (true) or where it sounds.
  final void Function(TopologyNode n, bool triggers)? onDevice;

  /// "+N" of one tray was tapped: its words and who stands on it.
  final void Function(String title, String sub, _Side side) onMore;

  @override
  Widget build(BuildContext context) {
    final row = lane.row;
    final l = lane.layout;
    final colors = MachineColors.of(context);
    final off = row.action == null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(22),
              ),
              child: CustomPaint(
                painter: MachineStillPainter(
                  layout: l,
                  colors: colors,
                  gates: row.conditions.length,
                  cut: {
                    for (var i = 0; i < lane.outs.length; i++)
                      if (lane.outs[i].all.isEmpty) i,
                  },
                  dashed: lane.live == null && row.dirty,
                  dashColor: context.textSecondary,
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: MachineMotionPainter(
                    clock: clock, layout: l, colors: colors, run: lane.run),
              ),
            ),
          ),
        ),
        Positioned.fromRect(rect: l.head, child: _head(context)),
        for (var t = 0; t < lane.causes.length; t++)
          ..._tray(context, l.causes[t], lane.causes[t], causeTray: t),
        for (var i = 0; i < math.max(1, row.conditions.length); i++)
          Positioned.fromRect(
            rect: l.gate(i, row.conditions.length),
            child: _gate(
                context,
                i < row.conditions.length ? row.conditions[i] : 'Sem condição',
                row.conditions.length),
          ),
        Positioned.fromRect(
          rect: l.housing,
          child: Semantics(
            button: true,
            label: 'Abrir ${row.oneLine}',
            child: Tooltip(
              message: 'Abrir a regra',
              waitDuration: const Duration(milliseconds: 600),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  key: RuleMachineCanvas.ruleKey(row.id),
                  borderRadius: BorderRadius.circular(26),
                  onTap: onPick,
                ),
              ),
            ),
          ),
        ),
        Positioned.fromRect(
          rect: l.caption,
          child: _Words(
            title: _ruleWords,
            sub: _ruleSub,
            subColor: row.faults.isNotEmpty ? AppColors.error : null,
            subLines: 2,
            left: l.column,
          ),
        ),
        for (var i = 0; i < lane.outs.length; i++) ...[
          Positioned.fromRect(
            rect: l.outs[i].button.deflate(16).shift(const Offset(0, -4)),
            child: IgnorePointer(child: _cap(off)),
          ),
          Positioned.fromRect(
            rect: l.outs[i].caption,
            child: _Words(
              title: row.action?.name ?? 'ação apagada',
              titleColor: off ? AppColors.error : null,
              sub: _first(row.duration),
              left: l.column,
            ),
          ),
          ..._tray(context, l.outs[i].tray, lane.outs[i], output: i),
        ],
      ],
    );
  }

  static String _first(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
  static String _small(String s) =>
      s.isEmpty ? s : '${s[0].toLowerCase()}${s.substring(1)}';

  String get _ruleWords {
    final row = lane.row;
    final where = row.rule.cause.kind == SafrSelectorKind.everywhere
        ? _small(row.where)
        : row.where;
    final cause = row.rule.isFire ? 'há incêndio' : _small(row.cause);
    return 'Se $cause em $where';
  }

  String get _ruleSub {
    final row = lane.row;
    if (row.faults.isNotEmpty) return row.faults.first;
    if (row.status?.phase == TableSyncPhase.sending) {
      return 'Esperando a Central confirmar';
    }
    if (row.dirty) return 'Só neste aparelho. Salve na Central para valer.';
    if (!row.rule.enabled) return 'Desligada: nada acontece';
    return switch (row.conditions.length) {
      0 => lane.causes.fold<int>(0, (n, s) => n + s.all.length) > 1
          ? 'Basta um dispositivo disparar'
          : '',
      1 => 'A condição precisa valer',
      _ => 'As duas condições precisam valer',
    };
  }

  Widget _head(BuildContext context) {
    final title = Text(
      lane.row.oneLine,
      maxLines: lane.layout.column ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.textPrimary,
        fontSize: 16.5,
        fontWeight: FontWeight.w700,
        height: 1.2,
      ),
    );
    final state = Container(
      key: RuleMachineCanvas.stateKey(lane.row.id),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: wordColor.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(word,
          style: TextStyle(
              color: wordColor, fontSize: 12.5, fontWeight: FontWeight.w700)),
    );
    return lane.layout.column
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(child: title),
              const SizedBox(height: 8),
              state,
            ],
          )
        : Row(
            children: [
              Flexible(child: title),
              const SizedBox(width: 12),
              state,
            ],
          );
  }

  /// A condition in its window, over its lamp.
  Widget _gate(BuildContext context, String text, int n) => Tooltip(
        message: text,
        child: Padding(
          padding: n < 2
              ? const EdgeInsets.fromLTRB(8, 10, 8, 50)
              : const EdgeInsets.fromLTRB(9, 7, 8, 6),
          child: Align(
            alignment: n < 2 ? Alignment.center : Alignment.topLeft,
            child: Text.rich(
              TextSpan(text: _first(text)),
              maxLines: n < 2 ? 5 : 4,
              overflow: TextOverflow.ellipsis,
              textAlign: n < 2 ? TextAlign.center : TextAlign.left,
              style: TextStyle(
                color: context.textPrimary,
                fontSize: n < 2 ? 13 : 11.5,
                height: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );

  Widget _cap(bool off) => AnimatedBuilder(
        animation: clock,
        builder: (context, child) {
          final age = clock.age;
          // Pressed, and held while the rule lasts.
          final down = lane.run.outs.isEmpty
              ? 0.0
              : MachineTime.lit(age, MachineTime.atButton, live: lane.run.live);
          return Transform.translate(offset: Offset(0, 8 * down), child: child);
        },
        child: CustomPaint(
          painter: MachineCapPainter(off: off),
          child: Center(
            child: Icon(
              off
                  ? Icons.question_mark_rounded
                  : lane.row.rule.actionId == safrActionEvacuateId
                      ? Icons.campaign_rounded
                      : Icons.notifications_active_rounded,
              size: 42,
              color: const Color(0xFF4A2A00),
            ),
          ),
        ),
      );

  List<Widget> _tray(BuildContext context, MachineTray tray, _Side side,
      {int? causeTray, int? output}) {
    final cause = causeTray != null;
    return [
      for (var i = 0; i < side.shown.length; i++)
        Positioned.fromRect(
          key: cause
              ? RuleMachineCanvas.causeKey(lane.row.id, side.shown[i].mac)
              : RuleMachineCanvas.outputKey(lane.row.id, side.shown[i].mac),
          rect: tray.cells[i],
          child: _device(context, side.shown[i], i, causeTray, output),
        ),
      if (side.more > 0)
        Positioned.fromRect(
          rect: tray.more,
          child: _MoreButton(
            key: RuleMachineCanvas.moreKey(lane.row.id, side.id),
            more: side.more,
            onTap: () =>
                onMore(_sideTitle(side, cause), _sideSub(side, cause), side),
          ),
        ),
      if (side.all.isEmpty)
        Positioned.fromRect(
          rect: Rect.fromCenter(
              center: tray.plate.center + const Offset(0, -18),
              width: 190,
              height: 44),
          child: Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: MachineColors.of(context).card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.warning, width: 1.6),
            ),
            child: Text(
              cause
                  ? 'Nenhum dispositivo'
                  : lane.row.rule.effects.isEmpty
                      ? 'Escolha uma saída'
                      : 'Nenhuma sirene',
              style: TextStyle(
                color: context.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      for (var i = 0; i < side.shown.length; i++)
        if ((cause ? causeTag : outputTag)(side.shown[i]) case final tag?)
          _label(context, tray, i, tag.text, tag.color, tag.meaning,
              name: cause ? deviceDisplayName(side.shown[i]) : null)
        else if (cause && lane.live == null)
          _turnLabel(context, tray, i, side.shown[i], causeTray)
        else if (output != null && lane.run.simulation != null)
          _simulated(context, tray, i, output),
      Positioned.fromRect(
        rect: tray.caption,
        child: _Words(
          title: _sideTitle(side, cause),
          sub: _sideSub(side, cause),
          left: lane.layout.column,
        ),
      ),
    ];
  }

  /// A device: its own live picture and LED. Who triggers steps forward and
  /// the others step back; a siren the rule reaches shakes.
  Widget _device(BuildContext context, TopologyNode n, int cell, int? causeTray,
      int? output) {
    final run = lane.run;
    final still = MediaQuery.disableAnimationsOf(context);
    final simulation = run.simulation;
    final tap = onDevice;
    return AnimatedBuilder(
      animation: clock,
      builder: (context, child) {
        final age = clock.age;
        var opacity = matches(n) ? 1.0 : 0.3;
        var lift = 0.0, angle = 0.0, scale = 1.0;
        if (age >= 0 && causeTray != null && !run.ended) {
          final picked = run.picked(clock.turn);
          final on = MachineTime.lit(age, 0, live: run.live);
          if (picked.contains((causeTray, cell))) {
            lift = -5 * on;
            scale = 1 + 0.05 * on;
            // A call point is pushed.
            if (!run.live && !run.smokes.contains((causeTray, cell))) {
              final p = MachineTime.part(age, 0.35, 0.95);
              scale -= 0.12 * math.sin(math.pi * p);
            }
          } else if (picked.isNotEmpty) {
            opacity *= 1 - 0.6 * on;
          }
        }
        if (output != null) {
          // A real siren shakes by its own word; a drawn one, when the
          // demonstration gets to it.
          final since = age - MachineTime.atUnits - cell * 0.25;
          final on = run.live
              ? (n.ringing && age >= 0 ? 1.0 : 0.0)
              : since > 0 && run.outs.contains(output)
                  ? MachineTime.lit(age, MachineTime.atUnits, live: false)
                  : 0.0;
          // Short bursts with a breath between them.
          final beat = math.max(0.0, math.sin(age * 2 * math.pi / 1.3));
          angle = 0.07 * on * beat * math.sin(age * 30);
          if (simulation != null) {
            // As its own pattern sounds.
            final s = MachineSimulation.soundFor(cell, clock.seconds);
            angle = !still &&
                    simulation.sounds((output, cell), age) &&
                    simulation.beats(s)
                ? 0.07 * math.sin(s * 30)
                : 0;
            if (n.mac == hero && age >= 0) {
              final up = MachineTime.lit(age, 0, live: false);
              lift = -5 * up;
              scale = 1 + 0.05 * up;
            }
          }
        }
        return Opacity(
          opacity: opacity,
          child: Transform(
            alignment: Alignment.bottomCenter,
            transform: Matrix4.translationValues(0, lift, 0)
              ..rotateZ(angle)
              ..scaleByDouble(scale, scale, 1, 1),
            child: child,
          ),
        );
      },
      child: Tooltip(
        message: '${deviceDisplayName(n)} · ${deviceStateLabel(n)}',
        child: Semantics(
          button: tap != null,
          label: deviceDisplayName(n),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: tap == null ? null : () => tap(n, causeTray != null),
              child: LayoutBuilder(
                builder: (context, c) {
                  final real = DeviceModelAvatar(
                      node: n, size: c.maxWidth, typeIcon: false);
                  if (simulation == null) return real;
                  return AnimatedBuilder(
                    animation: clock,
                    builder: (context, _) {
                      final shown = _alarmOf(
                          simulation, n, cell, causeTray, output, still);
                      return shown == null
                          ? real
                          : DeviceModelAvatar(
                              node: n,
                              size: c.maxWidth,
                              typeIcon: false,
                              simulation: shown,
                            );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The alarm [n] would be in now; null = none. Its LED by the LED
  /// language: fast while it sounds, slow while in alarm, and none on a
  /// battery unit, whose firmware lights no alarm LED.
  DeviceAlarmSimulation? _alarmOf(MachineSimulation simulation, TopologyNode n,
      int cell, int? causeTray, int? output, bool still) {
    final age = clock.age;
    final sounds = output != null;
    if (sounds) {
      if (!simulation.rings || !simulation.sounds((output, cell), age)) {
        return null;
      }
    } else {
      final at = (causeTray!, cell);
      if (!lane.run.picked(clock.turn).contains(at) ||
          !simulation.alarm(at, age)) {
        return null;
      }
    }
    final s = still
        ? 0.06
        : sounds
            ? MachineSimulation.soundFor(cell, clock.seconds)
            : MachineSimulation.alarmFor(clock.seconds);
    return DeviceAlarmSimulation(
      seconds: s,
      sounding: sounds,
      led: ledBaseLook(
              n.isLeaf
                  ? LedBase.off
                  : sounds
                      ? LedBase.redFastBlink
                      : LedBase.redBlink,
              (s * 1000).round())
          .color,
    );
  }

  /// "Simulação" over a siren for as long as it is drawn sounding.
  Widget _simulated(
          BuildContext context, MachineTray tray, int i, int output) =>
      Positioned(
        left: tray.cells[i].left,
        width: tray.cells[i].width,
        bottom: lane.layout.size.height - tray.cells[i].top + 8,
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: clock,
            builder: (context, child) =>
                lane.run.simulation!.sounds((output, i), clock.age)
                    ? child!
                    : const SizedBox.shrink(),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _PillBox(
                    text: 'Simulação',
                    color: ruleDemoColor(context),
                    ink: context.surfaceColor),
              ),
            ),
          ),
        ),
      );

  /// The name over the device whose turn it is in the demonstration.
  Widget _turnLabel(BuildContext context, MachineTray tray, int i,
          TopologyNode n, int trayIndex) =>
      _pill(
        tray,
        i,
        AnimatedBuilder(
          animation: clock,
          builder: (context, child) {
            final run = lane.run;
            final on = clock.age < 0 ||
                    !run.picked(clock.turn).contains((trayIndex, i))
                ? 0.0
                : MachineTime.lit(clock.age, 0, live: false);
            return on == 0
                ? const SizedBox.shrink()
                : Opacity(opacity: on, child: child);
          },
          child: lane.run.simulation == null
              ? _PillBox(
                  text: deviceDisplayName(n),
                  color: context.textPrimary,
                  ink: context.surfaceColor)
              : _PillBox(
                  text: 'Simulação',
                  rest: ' · ${deviceDisplayName(n)}',
                  color: ruleDemoColor(context),
                  ink: context.surfaceColor),
        ),
      );

  Widget _label(BuildContext context, MachineTray tray, int i, String text,
      Color color, String meaning,
      {String? name}) {
    // One device that triggered has room for its name too.
    final alone = lane.run.liveCauses.length == 1 && name != null;
    final box = Tooltip(
      message: name == null ? meaning : '$name · $meaning',
      child: _PillBox(
        text: text,
        rest: alone ? ' · $name' : null,
        color: color,
        ink: color.computeLuminance() > 0.45 ? Colors.black : Colors.white,
      ),
    );
    return alone
        ? _pill(tray, i, box)
        : Positioned(
            left: tray.cells[i].left,
            width: tray.cells[i].width,
            bottom: lane.layout.size.height - tray.cells[i].top + 3,
            child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: box)),
          );
  }

  /// [child] over cell [i], never past the tray's room.
  Widget _pill(MachineTray tray, int i, Widget child) {
    final room =
        lane.layout.column ? MachineLayout.columnInner : MachineTray.trayW;
    final cell = tray.cells[i];
    final x = (cell.center.dx - tray.stage.left - room / 2) / (room / 2);
    return Positioned(
      left: tray.stage.left,
      width: room,
      bottom: lane.layout.size.height - cell.top + 8,
      child: IgnorePointer(
        ignoring: lane.live == null,
        child: _AtX(x: x, child: child),
      ),
    );
  }

  static String _count(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';

  static String _sideTitle(_Side s, bool cause) => s.all.isEmpty
      ? s.title
      : cause && s.all.length == 1
          ? deviceDisplayName(s.all.single)
          : _first(s.title);

  static String _sideSub(_Side s, bool cause) {
    if (s.all.isEmpty) return '';
    if (!cause) return sirenCount(s.all.length);
    if (s.all.length == 1) {
      // Its own last reading, never a made up one.
      final t = s.all.single.tempTenths;
      return [
        s.title,
        if (t != null) '${(t / 10).toStringAsFixed(1).replaceAll('.', ',')} °C',
      ].join(' · ');
    }
    final buttons = s.all
        .where((n) => n.productCode == RuleMachineCanvasState._callPoint)
        .length;
    final others = s.all.length - buttons;
    return [
      if (others > 0) _count(others, 'detector', 'detectores'),
      if (buttons > 0) _count(buttons, 'botoeira', 'botoeiras'),
    ].join(' e ');
  }
}

/// [child] with its middle at [x] (-1..1) of the width, pushed back inside
/// when it would stick out.
class _AtX extends StatelessWidget {
  const _AtX({required this.x, required this.child});

  final double x;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      CustomSingleChildLayout(delegate: _AtXDelegate(x), child: child);
}

class _AtXDelegate extends SingleChildLayoutDelegate {
  const _AtXDelegate(this.x);

  final double x;

  @override
  Size getSize(BoxConstraints constraints) => Size(constraints.maxWidth, 24);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: constraints.maxWidth, maxHeight: 24);

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
      (size.width * (x + 1) / 2 - child.width / 2)
          .clamp(0.0, math.max(0.0, size.width - child.width)),
      size.height - child.height);

  @override
  bool shouldRelayout(_AtXDelegate old) => old.x != x;
}

class _PillBox extends StatelessWidget {
  const _PillBox(
      {required this.text, required this.color, required this.ink, this.rest});

  final String text;
  final String? rest;
  final Color color;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(11)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                    color: ink, fontSize: 12, fontWeight: FontWeight.w700)),
            if (rest != null)
              Flexible(
                child: Text(rest!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: ink, fontSize: 12, fontWeight: FontWeight.w500)),
              ),
          ],
        ),
      );
}

/// The words under a part of the machine.
class _Words extends StatelessWidget {
  const _Words({
    required this.title,
    required this.sub,
    required this.left,
    this.titleColor,
    this.subColor,
    this.subLines = 1,
  });

  final String title;
  final String sub;
  final bool left;
  final Color? titleColor;
  final Color? subColor;
  final int subLines;

  @override
  Widget build(BuildContext context) {
    final align = left ? TextAlign.left : TextAlign.center;
    return IgnorePointer(
      child: Column(
        crossAxisAlignment:
            left ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          if (title.isNotEmpty)
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: TextStyle(
                color: titleColor ?? context.textPrimary,
                fontSize: 14.5,
                height: 1.2,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (sub.isNotEmpty)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  sub,
                  maxLines: subLines,
                  overflow: TextOverflow.ellipsis,
                  textAlign: align,
                  style: TextStyle(
                    color: subColor ?? context.textSecondary,
                    fontSize: 13,
                    height: 1.2,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "+3": the devices of the tray that have no place on the tray.
class _MoreButton extends StatelessWidget {
  const _MoreButton({super.key, required this.more, required this.onTap});

  final int more;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = MachineColors.of(context);
    final shape = BorderRadius.circular(14);
    return Tooltip(
      message: 'Ver todos os dispositivos deste grupo',
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: shape,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [c.hi, c.face],
          ),
          boxShadow: [BoxShadow(color: c.edge, offset: const Offset(0, 4))],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: shape,
            onTap: onTap,
            child: Center(
              child: Text(
                '+$more',
                style: const TextStyle(
                  color: AppColors.secondary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Every device of one tray, with its live picture and state. Only a tray
/// that holds several zones names them.
class _TrayDevices extends ConsumerWidget {
  const _TrayDevices({
    required this.title,
    required this.sub,
    required this.nodes,
    required this.zones,
    required this.onTap,
  });

  /// Plays the rule from a device; the list closes.
  final ValueChanged<TopologyNode>? onTap;

  final String title;
  final String sub;
  final List<TopologyNode> nodes;
  final Map<int, String> zones;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = {for (final n in ref.watch(ruleNodesProvider)) n.mac: n};
    final held = {for (final n in nodes) n.zoneId};
    final lines = <Object>[
      if (held.length < 2)
        ...nodes
      else
        for (final id in held) ...[
          zones[id] ?? 'Sem zona',
          ...nodes.where((n) => n.zoneId == id),
        ],
    ];
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: context.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  style: TextStyle(color: context.textSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              itemCount: lines.length,
              itemBuilder: (context, i) {
                final line = lines[i];
                if (line is! TopologyNode) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 4),
                    child: Text(
                      line as String,
                      style: TextStyle(
                        color: context.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                    ),
                  );
                }
                final n = now[line.mac] ?? line;
                final tap = onTap;
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: tap == null
                      ? null
                      : () {
                          Navigator.of(context).pop();
                          tap(n);
                        },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        DeviceModelAvatar(node: n, size: 44),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            deviceDisplayName(n),
                            style: TextStyle(
                                color: context.textPrimary, fontSize: 15),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          deviceStateLabel(n),
                          style: TextStyle(
                              color: context.textSecondary, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
