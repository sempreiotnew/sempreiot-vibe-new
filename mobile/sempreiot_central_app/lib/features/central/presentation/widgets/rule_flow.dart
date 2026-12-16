import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../../../shared/widgets/wheel_stop.dart';
import '../../application/rules_view_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/rules/cause_rules.dart';
import '../../domain/rules/rule_runs.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import 'device_avatar.dart';
import 'device_command_widgets.dart' show alarmRingColor;
import 'rule_flow_motion.dart';

// "Fluxo de Regras": every rule drawn from left to right on one canvas, one
// under the other — the devices that trigger it (a box per zone), the rule,
// one action box per output the rule names, and the devices each one
// reaches. A tap on a rule's box opens it. Dumb widgets over the rows the
// providers built: the devices on each side are the ones the tablet resolved
// from the rule (`ruleCauseHits`, `ruleOutputs`), never a guess.
//
// Over them moves either the demonstration (how each rule the Central holds
// works; nothing is sent) or, when something real goes on, the rules the
// Central said it ran and what each device says of itself — never both
// (`rule_flow_motion.dart`).
//
// The canvas has a second picture of the same rules, from its "árvore"
// button: each rule from top to bottom — who triggers it on top, the rule,
// and under it one branch per output with the devices it reaches. Same
// boxes, same devices, same taps.

/// The devices of one box, and how many of them are drawn.
class _Group {
  const _Group({
    required this.id,
    required this.title,
    required this.all,
    required this.open,
  });

  /// "c3" (who triggers, zone 3) · "e0" (the rule's first output).
  final String id;
  final String title;
  final List<TopologyNode> all;

  /// Every device is listed (tapped open, or a search is on).
  final bool open;

  bool get folds => all.length > RuleFlowCanvas.groupCap;
  List<TopologyNode> get shown =>
      open ? all : all.take(RuleFlowCanvas.groupCap).toList();
  int get more => all.length - shown.length;

  /// Rows of the box: the devices, "+N" / "mostrar menos", or the one line
  /// of an empty box.
  int get rows => all.isEmpty ? 1 : shown.length + (folds ? 1 : 0);

  /// The box's height: border (1 px each side), padding, title, rows.
  double get height =>
      2 + _pad * 2 + _headH + rows * _tileH + (rows - 1) * _tileGap;
}

const _pad = 8.0;
const _headH = 22.0;
const _tileH = 44.0;
const _tileGap = 4.0;
const _groupGap = 12.0;
const _causeW = 240.0;
const _ruleW = 230.0;
const _actionW = 180.0;
const _outW = 240.0;
const _fanW = 40.0;
const _arrowW = 30.0;
const _margin = 20.0;

/// A pair on the right is at least this tall: its action box fits.
const _pairMinH = 104.0;

/// In the tree, an action's box is this tall: the lines meet its edges.
const _treeActionH = 118.0;

/// The canvas is never narrower than this: a rule's title has room over a
/// tree of one box.
const _treeMinW = 620.0;

/// The canvas: the flow of every rule, one under the other, with the search
/// and the zoom. A tap on a rule's box opens that rule.
class RuleFlowCanvas extends StatefulWidget {
  const RuleFlowCanvas({
    super.key,
    required this.rows,
    required this.nodes,
    required this.units,
    required this.zones,
    required this.onPick,
    required this.onFullScreen,
    required this.tree,
    required this.onTree,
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

  /// A rule's box was tapped.
  final ValueChanged<int> onPick;

  /// The full-screen button: opens the canvas alone on the whole screen,
  /// or — when [fullScreen] — leaves it.
  final VoidCallback onFullScreen;

  /// The rules are drawn as trees (top to bottom) instead of flows (left
  /// to right). Kept by who shows the canvas, so full screen opens alike.
  final bool tree;
  final ValueChanged<bool> onTree;

  /// The demonstration stands still. What is real never does.
  final bool paused;
  final ValueChanged<bool> onPaused;

  /// What is really running now.
  final RuleLiveView live;

  /// The Central is not connected: nothing real can arrive.
  final bool linkDown;

  /// A finger went down on the canvas (true) / the last one left (false):
  /// who scrolls around the canvas holds still meanwhile, so a drag pans
  /// the canvas and never the page or the tabs.
  final ValueChanged<bool>? onTouch;

  /// This canvas is the full-screen one: it takes all the height it is
  /// given (its parent must bound it) and its button leaves.
  final bool fullScreen;

  /// Not full screen: the canvas is as tall as the flows need, up to this;
  /// past it, it pans.
  final double maxHeight;

  static const keySearch = ValueKey('rule-flow-search');
  static const keyZoomIn = ValueKey('rule-flow-zoom-in');
  static const keyZoomOut = ValueKey('rule-flow-zoom-out');
  static const keyZoomText = ValueKey('rule-flow-zoom-text');
  static const keyFit = ValueKey('rule-flow-fit');
  static const keyFullScreen = ValueKey('rule-flow-full-screen');
  static const keyView = ValueKey('rule-flow-view');
  static ValueKey<String> titleKey(int id) => ValueKey('rule-flow-title-$id');
  static ValueKey<String> ruleKey(int id) => ValueKey('rule-flow-rule-$id');
  static ValueKey<String> causeKey(int id, String mac) =>
      ValueKey('rule-flow-$id-cause-$mac');
  static ValueKey<String> outputKey(int id, String mac) =>
      ValueKey('rule-flow-$id-output-$mac');

  /// The "+N dispositivos" / "mostrar menos" line of a box: [box] is "c3"
  /// (who triggers, zone 3) or "e0" (the rule's first output).
  static ValueKey<String> foldKey(int id, String box) =>
      ValueKey('rule-flow-$id-fold-$box');

  /// Devices drawn per box until it is opened.
  static const groupCap = 4;
  static const minScale = 0.3;
  static const maxScale = 3.0;

  @override
  State<RuleFlowCanvas> createState() => _RuleFlowCanvasState();
}

class _RuleFlowCanvasState extends State<RuleFlowCanvas>
    with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  final _search = TextEditingController();

  /// Boxes tapped open ("<rule id>:<box>").
  final _open = <String>{};

  /// What the last fit was made for: the canvas's size and the flows'. A
  /// rotated screen, a rule more or a box opened fits again — the flows are
  /// in sight; a pan or a zoom is kept otherwise.
  Object? _fitFor;
  Size _viewport = Size.zero;
  Size _content = Size.zero;

  /// Fingers on the canvas now.
  int _fingers = 0;

  // ── What moves ──

  late final _ticker = createTicker(_tick);

  /// Seconds of movement so far; about thirty steps a second, which is
  /// enough to the eye and half the work for the tablet.
  final _clock = ValueNotifier<double>(0);
  Duration _tickedAt = Duration.zero;

  /// Where each rule's boxes are, read after every layout.
  final _lanes = ValueNotifier<List<FlowLane>>(const []);
  final _flowKey = GlobalKey();
  final _keys = <String, GlobalKey>{};
  GlobalKey _at(String id) => _keys[id] ??= GlobalKey();

  /// When the steps of each report began to play, by its id.
  final _playedFrom = <int, double>{};

  /// The report the canvas last moved to.
  int? _focused;
  bool _still = false;

  void _tick(Duration elapsed) {
    final d = elapsed - _tickedAt;
    if (d < const Duration(milliseconds: 30)) return;
    _tickedAt = elapsed;
    // A long gap (the app was away) is not caught up with.
    _clock.value += math.min(0.1, d.inMicroseconds / 1e6);
  }

  /// The rules the demonstration runs: held by the Central as shown,
  /// switched on, with who triggers, an action and who sounds.
  Set<int> get _demo =>
      !widget.live.idle || widget.paused || _still ? const {} : _demonstrable;

  Set<int> get _demonstrable => {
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
    for (final l in widget.live.rules) {
      _playedFrom.putIfAbsent(
          l.runId,
          () => l.fresh && !_still
              ? _clock.value
              : _clock.value - RuleFlowMotionPainter.played);
    }
    final run = !_still && (!widget.live.idle || _demo.isNotEmpty);
    if (run && !_ticker.isActive) {
      _tickedAt = Duration.zero;
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _replay() => setState(() {
        for (final l in widget.live.rules) {
          _playedFrom[l.runId] = _clock.value;
        }
      });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(RuleFlowCanvas old) {
    super.didUpdateWidget(old);
    _sync();
  }

  Rect? _rectOf(String id) {
    final flow = _flowKey.currentContext?.findRenderObject();
    final box = _keys[id]?.currentContext?.findRenderObject();
    if (flow is! RenderBox || box is! RenderBox || !box.hasSize) return null;
    return MatrixUtils.transformRect(
        box.getTransformTo(flow), Offset.zero & box.size);
  }

  void _measure() {
    FlowBox? box(int rule, _Group g, {bool action = false}) {
      final rect = _rectOf('$rule:${g.id}');
      if (rect == null) return null;
      return FlowBox(
        box: rect,
        action: action ? _rectOf('$rule:${g.id}:action') : null,
        devices: {
          for (final n in g.shown)
            if (_rectOf('$rule:${g.id}:${n.mac}') case final r?) n.mac: r,
        },
      );
    }

    final lanes = <FlowLane>[];
    for (final row in widget.rows) {
      final bounds = _rectOf('${row.id}');
      final rule = _rectOf('${row.id}:rule');
      if (bounds == null || rule == null) continue;
      final (causes, outputs) = _sides(row);
      lanes.add(FlowLane(
        ruleId: row.id,
        bounds: bounds,
        rule: rule,
        vertical: widget.tree,
        gap: _fanW,
        causes: [
          for (final g in causes)
            if (box(row.id, g) case final b?) b,
        ],
        outputs: [
          for (final g in outputs)
            if (box(row.id, g, action: true) case final b?)
              if (b.action != null) b,
        ],
      ));
    }
    if (!listEquals(_lanes.value, lanes)) _lanes.value = lanes;
  }

  /// After a layout: the boxes are measured, and the canvas goes to the
  /// rule that just started to run; with none any more, back to all. A
  /// finger on it is never fought.
  void _settle({required bool refit}) {
    if (!mounted) return;
    _measure();
    final run =
        widget.live.rules.where((l) => _laneOf(l.ruleId) != null).firstOrNull;
    final moved = run?.runId != _focused;
    if ((!refit && !moved) || (_fingers > 0 && !refit)) return;
    _focused = run?.runId;
    if (run == null) {
      _fit();
    } else {
      _focus(_laneOf(run.ruleId)!);
    }
  }

  FlowLane? _laneOf(int ruleId) =>
      _lanes.value.where((l) => l.ruleId == ruleId).firstOrNull;

  void _focus(FlowLane lane) {
    if (_viewport.isEmpty) return;
    // With its title over it.
    final r = Rect.fromLTRB(lane.bounds.left, lane.bounds.top - _laneHeadH,
            lane.bounds.right, lane.bounds.bottom)
        .inflate(_margin / 2);
    final s = [
      1.0,
      _viewport.width / r.width,
      _viewport.height / r.height,
    ].reduce(math.min).clamp(RuleFlowCanvas.minScale, 1.0).toDouble();
    // In the page the canvas may go on below the screen: the rule is at its
    // top. So is one taller than the canvas.
    final y = !widget.fullScreen || r.height * s > _viewport.height
        ? -r.top * s
        : _viewport.height / 2 - r.center.dy * s;
    _transform.value = Matrix4.translationValues(
      _viewport.width / 2 - r.center.dx * s,
      y,
      0,
    ).multiplied(Matrix4.diagonal3Values(s, s, s));
  }

  static Color _liveColor(LiveRule l) => switch (l.what) {
        SafrRuleEventWhat.ended => AppColors.info,
        SafrRuleEventWhat.fired when !l.code.isLimit => alarmRingColor,
        SafrRuleEventWhat.fired => AppColors.trouble,
        _ => AppColors.warning,
      };

  Map<int, FlowLive> get _livePaint => {
        for (final l in widget.live.rules)
          l.ruleId: FlowLive(
            color: _liveColor(l),
            startedAt: _playedFrom[l.runId] ?? double.negativeInfinity,
            fired: l.fired,
            ended: l.what == SafrRuleEventWhat.ended,
            causes: l.causes,
            units: l.units,
            alarmed: {
              for (final n in widget.nodes)
                if (n.ringing || n.alarmLatched) n.mac,
            },
          ),
      };

  /// What is said beside a device that triggered the rule.
  _Tag? _causeTag(LiveRule? l, TopologyNode n) {
    if (l == null ||
        l.what == SafrRuleEventWhat.ended ||
        !l.causes.contains(n.mac)) {
      return null;
    }
    return l.code.isLimit
        ? _Tag('Aviso', AppColors.trouble, ruleEventCauseWords(l.code))
        : _Tag('Alarme', AppColors.error, ruleEventCauseWords(l.code));
  }

  /// What is said beside a siren of a rule that fired: its own word first,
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

  String _liveBadge(LiveRule l) => switch (l.what) {
        SafrRuleEventWhat.fired => 'Disparou',
        SafrRuleEventWhat.ended => 'Terminou',
        SafrRuleEventWhat.conditionFalse => 'Condição falsa',
        SafrRuleEventWhat.noOutput => 'Sem sirene',
      };

  Widget _status() {
    final live = widget.live;
    if (live.idle) {
      final some = _demonstrable.isNotEmpty;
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
        onButton:
            some && !_still ? () => widget.onPaused(!widget.paused) : null,
      );
    }
    final first = live.rules.firstOrNull;
    return RuleFlowStatus(
      live: true,
      color: first == null ? AppColors.error : _liveColor(first),
      text: ruleLiveWords(
        live,
        numberOf: (id) =>
            widget.rows.where((r) => r.id == id).firstOrNull?.number,
        nameOf: (mac) {
          final n = _nodeOf(mac);
          return n == null ? mac : deviceDisplayName(n);
        },
        ringing: (mac) => _nodeOf(mac)?.ringing ?? false,
      ),
      button: 'Rever',
      buttonIcon: Icons.replay_rounded,
      onButton: first == null || _still ? null : _replay,
    );
  }

  void _finger(int delta) {
    final was = _fingers > 0;
    _fingers = math.max(0, _fingers + delta);
    if ((_fingers > 0) != was) widget.onTouch?.call(_fingers > 0);
  }

  @override
  void dispose() {
    // Taken away under a finger (a rule was opened): nothing is held.
    if (_fingers > 0) widget.onTouch?.call(false);
    _ticker.dispose();
    _clock.dispose();
    _lanes.dispose();
    _transform.dispose();
    _search.dispose();
    super.dispose();
  }

  String get _query => _search.text.trim().toLowerCase();

  bool _matches(TopologyNode n) =>
      _query.isEmpty || deviceDisplayName(n).toLowerCase().contains(_query);

  TopologyNode? _nodeOf(String mac) =>
      widget.nodes.where((n) => n.mac == mac).firstOrNull;

  _Group _group(int rule, String id, String title, Iterable<RuleUnit> units) {
    final all = [
      for (final u in units)
        if (_nodeOf(u.mac) case final n?) n,
    ];
    final live = widget.live.of(rule);
    return _Group(
      id: id,
      title: title,
      all: all,
      // A search lists everybody, so a match is never behind "+N"; nor is a
      // device of a rule that is running.
      open: _open.contains('$rule:$id') ||
          _query.isNotEmpty ||
          (live != null &&
              all.skip(RuleFlowCanvas.groupCap).any((n) =>
                  live.causes.contains(n.mac) || live.units.contains(n.mac))),
    );
  }

  /// Who triggers [row]: a box per zone.
  List<_Group> _causes(RuleRow row) {
    final hits = [
      for (final u in widget.units)
        if (ruleCauseHits(row.rule, u)) u,
    ];
    final ids = <int>{
      for (final z in widget.zones)
        if (hits.any((u) => u.zoneId == z.id)) z.id,
      for (final u in hits) u.zoneId,
    };
    String title(int id) =>
        widget.zones.where((z) => z.id == id).map((z) => z.name).firstOrNull ??
        'Sem zona';
    return [
      for (final id in ids)
        _group(row.id, 'c$id', title(id), hits.where((u) => u.zoneId == id)),
    ];
  }

  /// Who acts: a box per output the rule names, in the rule's order.
  List<_Group> _outputs(RuleRow row) => [
        for (var i = 0; i < row.rule.effects.length; i++)
          _group(
            row.id,
            'e$i',
            i < row.effects.length ? row.effects[i] : 'saída',
            row.outputs.where((u) => selectorHolds(row.rule.effects[i], u)),
          ),
      ];

  /// The flows fitted to the canvas's width, from its top — centred when
  /// they are shorter than it — and never larger than life. The scale is
  /// the same on the three axes, as InteractiveViewer's own zoom is: its
  /// scale is read as the largest of the three.
  void _fit() {
    if (_viewport.isEmpty || _content.isEmpty) return;
    final s = math.min(1.0, _viewport.width / _content.width);
    _transform.value = Matrix4.translationValues(
      (_viewport.width - _content.width * s) / 2,
      math.max(0, (_viewport.height - _content.height * s) / 2),
      0,
    ).multiplied(Matrix4.diagonal3Values(s, s, s));
  }

  /// Zooms around the middle of the canvas.
  void _zoom(double factor) {
    final now = _transform.value.getMaxScaleOnAxis();
    final target = (now * factor)
        .clamp(RuleFlowCanvas.minScale, RuleFlowCanvas.maxScale)
        .toDouble();
    final f = target / now;
    final c = _viewport.center(Offset.zero);
    _transform.value = Matrix4.translationValues(c.dx, c.dy, 0)
        .multiplied(Matrix4.diagonal3Values(f, f, f))
        .multiplied(Matrix4.translationValues(-c.dx, -c.dy, 0))
        .multiplied(_transform.value);
  }

  void _toggle(int rule, String box) => setState(() {
        final id = '$rule:$box';
        if (!_open.remove(id)) _open.add(id);
      });

  /// A rule that is off is faded; while one runs, the others step back.
  double _opacityOf(RuleRow row) => widget.live.of(row.id) != null
      ? 1
      : widget.rows.any((r) => widget.live.of(r.id) != null)
          ? 0.35
          : row.rule.enabled
              ? 1
              : 0.6;

  /// The rule's box in what it shows now: its state on the Central, or —
  /// running — what the Central said it did.
  Widget _ruleNode(RuleRow row, {bool fill = false}) {
    final live = widget.live.of(row.id);
    return KeyedSubtree(
      key: _at('${row.id}:rule'),
      child: _RuleNode(
        key: RuleFlowCanvas.ruleKey(row.id),
        row: row,
        badge: live == null ? null : (_liveBadge(live), _liveColor(live)),
        onTap: () => widget.onPick(row.id),
        fill: fill,
      ),
    );
  }

  Widget _actionNode(RuleRow row, _Group g, {bool fill = false}) =>
      KeyedSubtree(
        key: _at('${row.id}:${g.id}:action'),
        child: _ActionNode(row: row, group: g, fill: fill),
      );

  /// The rule's box at a fixed height, so the tree's lines meet its edges.
  static double _treeRuleH(RuleRow row) => 172.0 + 40.0 * row.conditions.length;

  Widget _causeBox(RuleRow row, _Group g) => _GroupBox(
        group: g,
        caption: 'QUEM DISPARA',
        color: row.rule.isFire ? AppColors.error : AppColors.trouble,
        emptyText: 'nenhum dispositivo',
        matches: _matches,
        boxKey: _at('${row.id}:${g.id}'),
        avatarKey: (mac) => _at('${row.id}:${g.id}:$mac'),
        tagOf: (n) => _causeTag(widget.live.of(row.id), n),
        keyOf: (mac) => RuleFlowCanvas.causeKey(row.id, mac),
        foldKey: RuleFlowCanvas.foldKey(row.id, g.id),
        onFold: () => _toggle(row.id, g.id),
      );

  Widget _outputBox(RuleRow row, _Group g) => _GroupBox(
        group: g,
        caption: 'QUEM TOCA',
        color: AppColors.warning,
        emptyText:
            row.rule.effects.isEmpty ? 'escolha uma saída' : 'nenhuma sirene',
        matches: _matches,
        boxKey: _at('${row.id}:${g.id}'),
        avatarKey: (mac) => _at('${row.id}:${g.id}:$mac'),
        tagOf: (n) => _outputTag(widget.live.of(row.id), n),
        keyOf: (mac) => RuleFlowCanvas.outputKey(row.id, mac),
        foldKey: RuleFlowCanvas.foldKey(row.id, g.id),
        onFold: () => _toggle(row.id, g.id),
      );

  /// A side that names nobody still has its box.
  (List<_Group>, List<_Group>) _sides(RuleRow row) {
    final causes = _causes(row);
    final outputs = _outputs(row);
    return (
      causes.isEmpty
          ? const [_Group(id: 'c', title: '', all: [], open: false)]
          : causes,
      outputs.isEmpty
          ? const [_Group(id: 'e', title: '', all: [], open: false)]
          : outputs,
    );
  }

  /// One rule as a tree, its width and its height: who triggers it side by
  /// side on top, the rule under them, then a branch per output — the
  /// action and, under it, the devices it reaches.
  (Widget, double, double) _treeLane(BuildContext context, RuleRow row) {
    final (top, bottom) = _sides(row);
    final line = context.textSecondary.withValues(alpha: 0.75);
    final topW = _rowWidth(top.length, _causeW);
    final topH = top.map((g) => g.height).reduce(math.max);
    final bottomW = _rowWidth(bottom.length, _outW);
    final bottomH = bottom.map((g) => g.height).reduce(math.max);
    final ruleH = _treeRuleH(row);
    final width = [topW, _ruleW, bottomW].reduce(math.max);
    final height =
        topH + _fanW + ruleH + _fanW + _treeActionH + _arrowW + bottomH;

    Widget fan(List<double> from, double fromW, List<double> to, double toW,
            {double height = _fanW}) =>
        SizedBox(
          width: width,
          height: height,
          child: CustomPaint(
            painter: _FanPainter(
              from: from,
              fromHeight: fromW,
              to: to,
              toHeight: toW,
              color: line,
              vertical: true,
            ),
          ),
        );

    final lane = SizedBox(
      width: width,
      height: height,
      child: Opacity(
        opacity: _opacityOf(row),
        child: Column(
          children: [
            SizedBox(
              height: topH,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < top.length; i++) ...[
                    if (i > 0) const SizedBox(width: _groupGap),
                    SizedBox(width: _causeW, child: _causeBox(row, top[i])),
                  ],
                ],
              ),
            ),
            fan(_rowCentres(top.length, _causeW), topW, const [0], 0),
            SizedBox(
              width: _ruleW,
              height: ruleH,
              child: _ruleNode(row, fill: true),
            ),
            fan(const [0], 0, _rowCentres(bottom.length, _outW), bottomW),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < bottom.length; i++) ...[
                  if (i > 0) const SizedBox(width: _groupGap),
                  SizedBox(
                    width: _outW,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: _actionW,
                          height: _treeActionH,
                          child: _actionNode(row, bottom[i], fill: true),
                        ),
                        SizedBox(
                          width: _outW,
                          height: _arrowW,
                          child: CustomPaint(
                            painter: _FanPainter(
                              from: const [0],
                              fromHeight: 0,
                              to: const [0],
                              toHeight: 0,
                              color: line,
                              vertical: true,
                            ),
                          ),
                        ),
                        _outputBox(row, bottom[i]),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
    return (lane, width, height);
  }

  /// One rule's flow, its width and its height.
  (Widget, double, double) _lane(BuildContext context, RuleRow row) {
    final (left, right) = _sides(row);

    final leftHeights = [for (final g in left) g.height];
    final leftH = _stackHeight(leftHeights);
    final pairs = [for (final g in right) math.max(g.height, _pairMinH)];
    final rightH = _stackHeight(pairs);
    final height = [
      leftH,
      rightH,
      170.0 + 36.0 * row.conditions.length,
    ].reduce(math.max);
    final line = context.textSecondary.withValues(alpha: 0.75);

    Widget fan(List<double> from, double fromH, List<double> to, double toH,
            {double width = _fanW}) =>
        SizedBox(
          width: width,
          child: CustomPaint(
            painter: _FanPainter(
              from: from,
              fromHeight: fromH,
              to: to,
              toHeight: toH,
              color: line,
            ),
          ),
        );

    final lane = SizedBox(
      height: height,
      child: Opacity(
        opacity: _opacityOf(row),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: _causeW,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < left.length; i++) ...[
                      if (i > 0) const SizedBox(height: _groupGap),
                      _causeBox(row, left[i]),
                    ],
                  ],
                ),
              ),
            ),
            fan(_centres(leftHeights), leftH, const [0], 0),
            SizedBox(
              width: _ruleW,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                    width: _ruleW,
                    child: _ruleNode(row),
                  ),
                ),
              ),
            ),
            fan(const [0], 0, _centres(pairs), rightH),
            SizedBox(
              width: _actionW + _arrowW + _outW,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < right.length; i++) ...[
                      if (i > 0) const SizedBox(height: _groupGap),
                      SizedBox(
                        height: pairs[i],
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: _actionW,
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: SizedBox(
                                    width: _actionW,
                                    child: _actionNode(row, right[i]),
                                  ),
                                ),
                              ),
                            ),
                            fan(const [0], 0, const [0], 0, width: _arrowW),
                            SizedBox(
                              width: _outW,
                              child: Center(
                                child: _outputBox(row, right[i]),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return (lane, _flowW, height);
  }

  @override
  Widget build(BuildContext context) {
    final lanes = [
      for (final r in widget.rows)
        widget.tree ? _treeLane(context, r) : _lane(context, r),
    ];
    // As wide as the widest rule; a narrower one sits in the middle.
    final flowW = lanes.fold<double>(_treeMinW, (w, l) => math.max(w, l.$2));
    final flowH = lanes.fold<double>(0, (h, l) => h + l.$3 + _laneHeadH) +
        math.max(0, lanes.length - 1) * _laneGap;
    _content = Size(flowW + _margin * 2, flowH + _margin * 2);

    final Widget flow = SizedBox(
      key: _flowKey,
      width: _content.width,
      height: _content.height,
      child: Padding(
        padding: const EdgeInsets.all(_margin),
        child: Column(
          children: [
            for (var i = 0; i < lanes.length; i++) ...[
              if (i > 0) const SizedBox(height: _laneGap),
              _LaneHead(
                key: RuleFlowCanvas.titleKey(widget.rows[i].id),
                title: widget.rows[i].oneLine,
              ),
              KeyedSubtree(
                key: _at('${widget.rows[i].id}'),
                child: lanes[i].$1,
              ),
            ],
          ],
        ),
      ),
    );

    final n = widget.rows.length;
    // The search has a line of its own; the canvas's buttons are one row
    // right over it, the title on their left where there is room.
    final search = SizedBox(
      height: 40,
      child: TextField(
        key: RuleFlowCanvas.keySearch,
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
    final zoom = Container(
      height: 40,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.borderColor.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: RuleFlowCanvas.keyZoomOut,
            tooltip: 'Diminuir',
            visualDensity: VisualDensity.compact,
            onPressed: () => _zoom(1 / 1.25),
            icon: Icon(Icons.remove_rounded,
                size: 20, color: context.textPrimary),
          ),
          SizedBox(
            width: 46,
            child: ValueListenableBuilder<Matrix4>(
              valueListenable: _transform,
              builder: (context, m, _) => Text(
                '${(m.getMaxScaleOnAxis() * 100).round()}%',
                key: RuleFlowCanvas.keyZoomText,
                textAlign: TextAlign.center,
                style: TextStyle(color: context.textPrimary, fontSize: 13),
              ),
            ),
          ),
          IconButton(
            key: RuleFlowCanvas.keyZoomIn,
            tooltip: 'Aumentar',
            visualDensity: VisualDensity.compact,
            onPressed: () => _zoom(1.25),
            icon: Icon(Icons.add_rounded, size: 20, color: context.textPrimary),
          ),
        ],
      ),
    );
    Widget buttons(bool wide) => Row(
          children: [
            Expanded(
              child: Text(
                n == 0
                    ? 'Fluxo de Regras'
                    : wide
                        ? 'Fluxo de Regras · $n ${n == 1 ? 'regra' : 'regras'} '
                            '· toque em uma regra para abrir'
                        : '$n ${n == 1 ? 'regra' : 'regras'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            zoom,
            IconButton(
              key: RuleFlowCanvas.keyView,
              tooltip: widget.tree ? 'Ver em fluxo' : 'Ver em árvore',
              onPressed: () => widget.onTree(!widget.tree),
              icon: Icon(
                widget.tree
                    ? Icons.linear_scale_rounded
                    : Icons.account_tree_outlined,
                size: 22,
                color: context.textPrimary,
              ),
            ),
            IconButton(
              key: RuleFlowCanvas.keyFit,
              tooltip: 'Centralizar e ajustar',
              onPressed: _fit,
              icon: Icon(Icons.filter_center_focus_rounded,
                  size: 22, color: context.textPrimary),
            ),
            if (!widget.fullScreen)
              IconButton(
                key: RuleFlowCanvas.keyFullScreen,
                tooltip: 'Tela cheia',
                onPressed: widget.onFullScreen,
                icon: Icon(Icons.fullscreen_rounded,
                    size: 26, color: context.textPrimary),
              )
            // Full screen: the way out says so, in words where they fit.
            else if (wide)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: FilledButton.tonalIcon(
                  key: RuleFlowCanvas.keyFullScreen,
                  onPressed: widget.onFullScreen,
                  style: _closeStyle,
                  icon: const Icon(Icons.close_rounded, size: 20),
                  label: const Text('Fechar'),
                ),
              )
            else
              IconButton.filledTonal(
                key: RuleFlowCanvas.keyFullScreen,
                tooltip: 'Fechar',
                onPressed: widget.onFullScreen,
                style: _closeStyle,
                icon: const Icon(Icons.close_rounded, size: 22),
              ),
          ],
        );
    final toolbar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        search,
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, c) => buttons(c.maxWidth >= 640)),
      ],
    );

    final canvas = LayoutBuilder(
      builder: (context, c) {
        // Full screen: all the height there is. Otherwise as tall as the
        // flows are once they fit the width, up to [maxHeight]; past it
        // the canvas pans.
        final fitted = math.min(1.0, c.maxWidth / _content.width);
        final height = widget.fullScreen
            ? c.maxHeight
            : (_content.height * fitted)
                .clamp(220.0, math.max(220.0, widget.maxHeight))
                .toDouble();
        _viewport = Size(c.maxWidth, height);
        final fitFor = (_viewport, _content);
        var refit = false;
        if (fitFor != _fitFor) {
          _fitFor = fitFor;
          refit = true;
        }
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _settle(refit: refit));
        return SizedBox(
          height: height,
          child: widget.rows.isEmpty
              ? Center(
                  child: Text(
                    'Nenhuma regra ainda. Crie a primeira em Frases.',
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(color: context.textSecondary, fontSize: 14),
                  ),
                )
              : Listener(
                  onPointerDown: (_) => _finger(1),
                  onPointerUp: (_) => _finger(-1),
                  onPointerCancel: (_) => _finger(-1),
                  child: CustomPaint(
                    painter: _GridPainter(
                        context.textSecondary.withValues(alpha: 0.22)),
                    // On the canvas the wheel moves the canvas alone.
                    child: WheelStop(
                        child: InteractiveViewer(
                      transformationController: _transform,
                      constrained: false,
                      boundaryMargin: const EdgeInsets.all(double.infinity),
                      minScale: RuleFlowCanvas.minScale,
                      maxScale: RuleFlowCanvas.maxScale,
                      child: Stack(
                        children: [
                          RepaintBoundary(child: flow),
                          Positioned.fill(
                            child: IgnorePointer(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: RuleFlowMotionPainter(
                                    clock: _clock,
                                    lanes: _lanes,
                                    transform: _transform,
                                    viewport: _viewport,
                                    demo: _demo,
                                    demoColor: ruleDemoColor(context),
                                    live: _livePaint,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )),
                  ),
                ),
        );
      },
    );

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
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
            child: toolbar,
          ),
          Divider(height: 1, color: context.borderColor.withValues(alpha: 0.6)),
          if (widget.rows.isNotEmpty || !widget.live.idle) _status(),
          if (widget.fullScreen) Expanded(child: canvas) else canvas,
        ],
      ),
    );
  }
}

/// Over each rule on the canvas: its name and a line across, so where one
/// rule ends and the next begins is seen at any zoom.
class _LaneHead extends StatelessWidget {
  const _LaneHead({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: _laneHeadH,
        child: LayoutBuilder(
          builder: (context, c) => _row(context, c.maxWidth),
        ),
      );

  Widget _row(BuildContext context, double width) {
    // The whole name when it fits; the line takes what is left.
    final maxTitle = math.max(0.0, math.min(760.0, width - 12 - 24));
    return Row(
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxTitle),
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Container(
            height: 2,
            color: context.textSecondary.withValues(alpha: 0.55),
          ),
        ),
      ],
    );
  }
}

const _laneHeadH = 34.0;

/// Between two rules on the canvas.
const _laneGap = 20.0;

/// The full-screen canvas's "Fechar": the app's blue, not the theme's tint.
final _closeStyle = FilledButton.styleFrom(
  backgroundColor: AppColors.secondary.withValues(alpha: 0.18),
  foregroundColor: AppColors.secondary,
);

/// A rule drawn as a flow is this wide.
const _flowW = _causeW + _fanW + _ruleW + _fanW + _actionW + _arrowW + _outW;

/// [n] boxes of [width] side by side.
double _rowWidth(int n, double width) => n * width + (n - 1) * _groupGap;

/// The centre of each box of a row, from the row's own left.
List<double> _rowCentres(int n, double width) =>
    [for (var i = 0; i < n; i++) i * (width + _groupGap) + width / 2];

double _stackHeight(List<double> heights) =>
    heights.fold<double>(0, (h, v) => h + v) + (heights.length - 1) * _groupGap;

/// The centre of each box of a column, from the column's own top.
List<double> _centres(List<double> heights) {
  final out = <double>[];
  var y = 0.0;
  for (final h in heights) {
    out.add(y + h / 2);
    y += h + _groupGap;
  }
  return out;
}

/// [child], laid out [width] wide; when [fill], scaled down to the height
/// its box was given, from the box's top left.
Widget _fitted(bool fill, double width, Widget child) => !fill
    ? child
    : FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, child: child),
      );

/// What a rule is, in one word and its colour.
(String, Color) _ruleBadge(BuildContext context, RuleRow row) {
  if (row.status?.phase == TableSyncPhase.sending) {
    return ('Enviando', AppColors.warning);
  }
  if (row.dirty) return ('Não enviada', AppColors.warning);
  if (row.faults.isNotEmpty) return ('Com falha', AppColors.error);
  if (!row.rule.enabled) return ('Desligada', context.textSecondary);
  return ('Ligada', AppColors.success);
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          text,
          style: TextStyle(
              color: color, fontSize: 11.5, fontWeight: FontWeight.w700),
        ),
      );
}

/// The rule's box: SE … / ENTÃO ….
class _RuleNode extends StatelessWidget {
  const _RuleNode({
    super.key,
    required this.row,
    required this.onTap,
    this.badge,
    this.fill = false,
  });

  final RuleRow row;

  /// Said instead of the rule's own state, while it runs.
  final (String, Color)? badge;
  final VoidCallback onTap;

  /// The box has a height given from outside (the tree): its words are
  /// scaled down to stay inside it rather than cut.
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final (word, wordColor) = badge ?? _ruleBadge(context, row);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: AppColors.secondary, width: 1.6),
    );
    return Semantics(
      button: true,
      label: 'Abrir ${row.oneLine}',
      child: Material(
        color: AppColors.secondary.withValues(alpha: 0.10),
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: _fitted(
              fill,
              _ruleW - 24,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.settings_rounded,
                          size: 20, color: AppColors.secondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Regra ${row.number}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 108),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _Badge(word, wordColor),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _NodeLine('SE', '${row.cause} em ${row.where}'),
                  for (final c in row.conditions) _NodeLine('E SE', c),
                  _NodeLine(
                    'ENTÃO',
                    '${row.action?.name ?? 'ação apagada'} · ${row.duration}',
                    color: row.action == null ? AppColors.error : null,
                  ),
                  const SizedBox(height: 6),
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        'Abrir regra',
                        style: TextStyle(
                          color: AppColors.secondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          size: 18, color: AppColors.secondary),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "SE Alarme de incêndio em Zona A" inside the rule's box.
class _NodeLine extends StatelessWidget {
  const _NodeLine(this.caps, this.text, {this.color});

  final String caps;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$caps ',
                style: TextStyle(
                  color: context.textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
              TextSpan(
                text: text,
                style: TextStyle(
                  color: color ?? context.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      );
}

/// One output of the rule: the action, where, and how many devices it
/// reaches.
class _ActionNode extends StatelessWidget {
  const _ActionNode({
    required this.row,
    required this.group,
    this.fill = false,
  });

  final RuleRow row;
  final _Group group;

  /// As [_RuleNode.fill].
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final n = group.all.length;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warning, width: 1.4),
      ),
      child: _fitted(
        fill,
        _actionW - 20 - 2.8,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.campaign_outlined,
                    size: 20, color: AppColors.warning),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    row.action?.name ?? 'ação apagada',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: row.action == null
                          ? AppColors.error
                          : context.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (group.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  group.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style:
                      TextStyle(color: context.textSecondary, fontSize: 12.5),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                n == 0 ? 'nenhuma sirene' : sirenCount(n),
                style: TextStyle(
                  color: n == 0 ? AppColors.warning : context.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A box of devices: a row each — the 3D model with its live LED, the name
/// and whether the Central hears it. Every height is fixed, so the lines
/// between the columns know where each box is.
class _GroupBox extends StatelessWidget {
  const _GroupBox({
    required this.group,
    required this.caption,
    required this.color,
    required this.emptyText,
    required this.matches,
    required this.boxKey,
    required this.avatarKey,
    required this.tagOf,
    required this.keyOf,
    required this.foldKey,
    required this.onFold,
  });

  final _Group group;
  final String caption;
  final Color color;
  final String emptyText;
  final bool Function(TopologyNode) matches;

  /// What the canvas measures, to know where the movement goes.
  final Key boxKey;
  final Key Function(String mac) avatarKey;

  /// What is said of a device of a running rule, in place of its dot.
  final _Tag? Function(TopologyNode) tagOf;
  final Key Function(String mac) keyOf;
  final Key foldKey;
  final VoidCallback onFold;

  Widget _state(BuildContext context, TopologyNode n) {
    final tag = tagOf(n);
    return Tooltip(
      message:
          tag?.meaning ?? (n.online ? 'Com comunicação' : 'Sem comunicação'),
      child: tag != null
          ? _Badge(tag.text, tag.color)
          : Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: n.online
                    ? AppColors.success
                    : context.textSecondary.withValues(alpha: 0.5),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = group;
    return Container(
      key: boxKey,
      height: g.height,
      padding: const EdgeInsets.all(_pad),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: _headH,
            child: Text(
              g.title.isEmpty ? caption : '$caption · ${g.title}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
          ),
          if (g.all.isEmpty)
            SizedBox(
              height: _tileH,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  emptyText,
                  style:
                      TextStyle(color: context.textSecondary, fontSize: 12.5),
                ),
              ),
            ),
          for (var i = 0; i < g.shown.length; i++) ...[
            if (i > 0) const SizedBox(height: _tileGap),
            Opacity(
              // A search dims who it does not name.
              opacity: matches(g.shown[i]) ? 1 : 0.3,
              child: SizedBox(
                key: keyOf(g.shown[i].mac),
                height: _tileH,
                child: Row(
                  children: [
                    DeviceModelAvatar(
                        key: avatarKey(g.shown[i].mac),
                        node: g.shown[i],
                        size: 34),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        deviceDisplayName(g.shown[i]),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(color: context.textPrimary, fontSize: 13),
                      ),
                    ),
                    _state(context, g.shown[i]),
                  ],
                ),
              ),
            ),
          ],
          if (g.folds) ...[
            const SizedBox(height: _tileGap),
            SizedBox(
              height: _tileH,
              child: InkWell(
                key: foldKey,
                borderRadius: BorderRadius.circular(8),
                onTap: onFold,
                child: Row(
                  children: [
                    Icon(
                      g.more > 0
                          ? Icons.expand_more_rounded
                          : Icons.expand_less_rounded,
                      size: 20,
                      color: AppColors.secondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        g.more > 0
                            ? '+${g.more} '
                                '${g.more == 1 ? 'dispositivo' : 'dispositivos'}'
                            : 'mostrar menos',
                        style: const TextStyle(
                          color: AppColors.secondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One word about a device of a running rule, and what it means.
class _Tag {
  const _Tag(this.text, this.color, this.meaning);

  final String text;
  final Color color;
  final String meaning;
}

/// The lines between two columns: every box on the left joins one upright
/// line, which leaves with an arrow to every box on the right. Both columns
/// are centred in the row, so a centre is the row's middle plus the box's
/// place in its own column. Straight segments only, drawn once.
class _FanPainter extends CustomPainter {
  const _FanPainter({
    required this.from,
    required this.fromHeight,
    required this.to,
    required this.toHeight,
    required this.color,
    this.vertical = false,
  });

  /// The tree's lines: from the boxes above to the boxes below — the same
  /// picture turned, [from] / [to] being centres from their row's left.
  final bool vertical;

  /// Centres of the left boxes from their column's top ([fromHeight] tall).
  final List<double> from;
  final double fromHeight;
  final List<double> to;
  final double toHeight;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    // Along the flow / across it: x / y in a flow, y / x in a tree.
    final along = vertical ? size.height : size.width;
    final across = vertical ? size.width : size.height;
    Offset at(double a, double c) => vertical ? Offset(c, a) : Offset(a, c);
    final mid = across / 2;
    final left = [for (final c in from) mid - fromHeight / 2 + c];
    final right = [for (final c in to) mid - toHeight / 2 + c];
    final a = along / 2;
    final all = [...left, ...right];
    canvas.drawLine(
        at(a, all.reduce(math.min)), at(a, all.reduce(math.max)), paint);
    for (final c in left) {
      canvas.drawLine(at(0, c), at(a, c), paint);
    }
    const head = 5.0;
    for (final c in right) {
      canvas.drawLine(at(a, c), at(along - 1, c), paint);
      canvas.drawLine(at(along - 1, c), at(along - 1 - head, c - head), paint);
      canvas.drawLine(at(along - 1, c), at(along - 1 - head, c + head), paint);
    }
  }

  @override
  bool shouldRepaint(_FanPainter old) =>
      old.color != color ||
      old.vertical != vertical ||
      old.fromHeight != fromHeight ||
      old.toHeight != toHeight ||
      !listEquals(old.from, from) ||
      !listEquals(old.to, to);
}

/// The canvas's dotted grid: one call, drawn when the canvas changes size.
class _GridPainter extends CustomPainter {
  const _GridPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 24.0;
    final points = <Offset>[
      for (var y = step / 2; y < size.height; y += step)
        for (var x = step / 2; x < size.width; x += step) Offset(x, y),
    ];
    canvas.drawPoints(
      ui.PointMode.points,
      points,
      Paint()
        ..color = color
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.color != color;
}

// ── The counters at the top of Zonas ────────────────────────────────────

/// Four numbers, each read from what the tablet holds: devices, zones,
/// rules and the alarms held on the panel now. At the top of the Zonas tab
/// of "Automação" since 2026-12-16 (they were over the canvas).
class RuleFlowStats extends StatelessWidget {
  const RuleFlowStats({
    super.key,
    required this.devices,
    required this.zones,
    required this.rules,
    required this.rulesOn,
    required this.alarms,
  });

  final int devices;
  final int zones;

  /// Null = the Central's table has not arrived: "—", never 0.
  final int? rules;
  final int rulesOn;
  final int alarms;

  static const keyAlarms = ValueKey('rule-flow-stat-alarms');

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, Color color, String value, String label,
            {Key? key, bool alert = false, bool compact = false}) =>
        Container(
          key: key,
          constraints: const BoxConstraints(minHeight: 64),
          padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 14, vertical: compact ? 6 : 10),
          decoration: BoxDecoration(
            color: alert
                ? AppColors.error.withValues(alpha: 0.12)
                : context.surfaceColor,
            borderRadius: BorderRadius.circular(12),
            border:
                Border.all(color: context.borderColor.withValues(alpha: 0.6)),
          ),
          child: Row(
            children: [
              Icon(icon, size: compact ? 20 : 26, color: color),
              SizedBox(width: compact ? 8 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      value,
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      label,
                      maxLines: compact ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: context.textSecondary, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

    List<Widget> tiles(bool compact) => [
          tile(Icons.sensors_rounded, AppColors.secondary, '$devices',
              devices == 1 ? 'Dispositivo' : 'Dispositivos',
              compact: compact),
          tile(Icons.grid_view_rounded, AppColors.success, '$zones',
              zones == 1 ? 'Zona' : 'Zonas',
              compact: compact),
          tile(
              Icons.account_tree_outlined,
              AppColors.info,
              rules == null ? '—' : '$rules',
              rules == null || rules == 0
                  ? 'Regras'
                  : rulesOn == rules
                      ? 'Regras · todas ligadas'
                      : 'Regras · $rulesOn ligadas',
              compact: compact),
          tile(
            Icons.local_fire_department_rounded,
            alarms > 0 ? AppColors.error : context.textSecondary,
            '$alarms',
            alarms == 1 ? 'Alarme ativo' : 'Alarmes ativos',
            key: keyAlarms,
            alert: alarms > 0,
            compact: compact,
          ),
        ];
    return LayoutBuilder(
      builder: (context, c) {
        // Four in a row on a tablet — and, tighter, on a phone on its side,
        // where height is what is missing; two by two on one upright.
        final perRow = c.maxWidth >= 560 ? 4 : 2;
        final compact = perRow == 4 && c.maxWidth < 720;
        const gap = 10.0;
        final w = (c.maxWidth - gap * (perRow - 1)) / perRow;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final t in tiles(compact)) SizedBox(width: w, child: t)
          ],
        );
      },
    );
  }
}
