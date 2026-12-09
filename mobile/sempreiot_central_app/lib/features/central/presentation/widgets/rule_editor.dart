import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/rules_view_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/readings/temp_reading.dart';
import '../../domain/rules/cause_rules.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import 'device_avatar.dart';
import 'rule_widgets.dart';
import 'sensor_limit_widgets.dart';

/// The editor of one rule (phase 4 brief §9.4, §9.8, §9.10, §9.12; protocol
/// §14.3): QUANDO · EM · SE · ENTÃO ACIONAR · AÇÃO · POR QUANTO TEMPO, then
/// Salvar na Central · Testar sem som · Apagar regra. It offers only what
/// the Central takes. Every choice is inline — no menu, no dialog. Values
/// in, the changed rule out; nothing is sent from here.
class RuleEditor extends StatefulWidget {
  const RuleEditor({
    super.key,
    required this.row,
    required this.zones,
    required this.nodes,
    required this.units,
    required this.actions,
    required this.blocked,
    required this.busy,
    required this.onChanged,
    required this.onSave,
    required this.onTest,
    required this.onDelete,
  });

  final RuleRow row;
  final List<SafrLabel> zones;
  final List<TopologyNode> nodes;
  final List<RuleUnit> units;
  final List<ActionSpec> actions;

  /// Why nothing can be changed; null = it can.
  final String? blocked;
  final bool busy;
  final ValueChanged<SafrRule> onChanged;
  final VoidCallback onSave;
  final VoidCallback onTest;
  final VoidCallback onDelete;

  static const keySave = ValueKey('rule-save');
  static const keyTest = ValueKey('rule-test');
  static const keyDelete = ValueKey('rule-delete');
  static const keyStatus = ValueKey('rule-status-text');
  static const keyAddCondition = ValueKey('rule-add-condition');
  static const keyAddTime = ValueKey('rule-add-time');
  static const keyAddReading = ValueKey('rule-add-reading');
  static const keyCauseFire = ValueKey('rule-cause-fire');
  static const keyCauseLimit = ValueKey('rule-cause-limit');
  static const keyWhereUnit = ValueKey('rule-where-unit');
  static const keyDurationWhile = ValueKey('rule-duration-while');
  static const keyDurationTimed = ValueKey('rule-duration-timed');

  /// The red alert of a fire rule whose sirens stop by themselves, its
  /// "I understand" tick (first confirmation) — the second one is
  /// [keySave] itself, tapped twice.
  static const keyFireAlert = ValueKey('rule-fire-stops-alert');
  static const keyFireAck = ValueKey('rule-fire-stops-ack');
  static ValueKey<String> effectKey(SafrSelector s) =>
      ValueKey('rule-effect-$s');
  static ValueKey<String> actionKey(int id) => ValueKey('rule-action-$id');

  @override
  State<RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<RuleEditor> {
  /// The three kinds of condition are on show.
  bool _adding = false;

  /// "Apagar regra" was tapped once: the next tap deletes.
  bool _confirmDelete = false;

  /// A fire rule whose sirens stop by themselves: the alert's tick (first
  /// confirmation) and "Salvar" tapped once (the next tap saves). Both go
  /// back to nothing whenever the rule changes.
  bool _fireAck = false;
  bool _fireArmed = false;

  @override
  void didUpdateWidget(RuleEditor old) {
    super.didUpdateWidget(old);
    if (old.row.id != widget.row.id) {
      _adding = false;
      _confirmDelete = false;
    }
    if (old.row.id != widget.row.id || old.row.rule != widget.row.rule) {
      _fireAck = false;
      _fireArmed = false;
    }
  }

  /// "Salvar na Central": at once — or, for a fire rule whose sirens stop
  /// by themselves, only on the second tap after the alert was ticked.
  void _onSave(bool risky) {
    if (risky && !_fireArmed) {
      setState(() => _fireArmed = true);
      return;
    }
    setState(() => _fireArmed = false);
    widget.onSave();
  }

  SafrRule get _rule => widget.row.rule;
  bool get _can => widget.blocked == null && !widget.busy;

  void _set(SafrRule r) => widget.onChanged(r);

  RuleUnit? _unit(String? mac) {
    for (final u in widget.units) {
      if (u.mac == mac) return u;
    }
    return null;
  }

  TopologyNode? _node(String? mac) {
    for (final n in widget.nodes) {
      if (n.mac == mac) return n;
    }
    return null;
  }

  String _zoneName(int id) =>
      widget.zones.where((z) => z.id == id).map((z) => z.name).firstOrNull ??
      'zona $id (apagada)';

  String _zoneOf(RuleUnit u) =>
      u.zoneId == 0 ? 'Sem zona' : _zoneName(u.zoneId);

  /// The units a cause of this rule's kind may be: for a limit, only the
  /// ones that measure.
  List<RuleUnit> get _causeUnits => [
        for (final u in widget.units)
          if (!u.retired && (_rule.isFire ? u.canAlarm : u.measures)) u,
      ];

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final rule = _rule;
    final fireRisk = ruleFireStopsAlone(rule, row.action) != null;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Regra ${row.number}',
            style: TextStyle(
              color: context.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (widget.blocked != null) ...[
            const SizedBox(height: 10),
            RuleNote(
              icon: Icons.lock_outline_rounded,
              color: AppColors.trouble,
              child: Text(widget.blocked!),
            ),
          ],
          for (final f in row.faults) ...[
            const SizedBox(height: 8),
            _FaultLine(f),
          ],
          const SizedBox(height: 14),
          ..._when(rule),
          const SizedBox(height: 16),
          ..._where(rule),
          const SizedBox(height: 16),
          ..._conditions(rule),
          const SizedBox(height: 16),
          ..._effects(rule),
          const SizedBox(height: 16),
          ..._action(rule),
          const SizedBox(height: 16),
          ..._duration(rule, row.action),
          if (ruleFireStopsAlone(rule, row.action) case final after?) ...[
            const SizedBox(height: 12),
            _FireStopsAlert(
              after: after,
              acked: _fireAck,
              onAck: _can
                  ? (v) => setState(() {
                        _fireAck = v;
                        if (!v) _fireArmed = false;
                      })
                  : null,
            ),
          ],
          const SizedBox(height: 18),
          if (row.dryRun != null) ...[
            DryRunLine(row.dryRun!),
            const SizedBox(height: 8),
          ] else if (row.status != null) ...[
            SyncStatusLine(status: row.status!, textKey: RuleEditor.keyStatus),
            const SizedBox(height: 8),
          ],
          if (rule.problem != null && row.dirty) ...[
            Text(
              'Falta: ${rule.problem}.',
              style: const TextStyle(color: AppColors.warning, fontSize: 13),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton(
                key: RuleEditor.keySave,
                onPressed:
                    _can && row.dirty && rule.isValid && (!fireRisk || _fireAck)
                        ? () => _onSave(fireRisk)
                        : null,
                style: FilledButton.styleFrom(
                  backgroundColor: fireRisk && _fireArmed
                      ? AppColors.error
                      : AppColors.secondary,
                  foregroundColor: fireRisk && _fireArmed
                      ? Colors.white
                      : AppColors.backgroundDark,
                  minimumSize: const Size(0, 48),
                  textStyle: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                child: Text(fireRisk && _fireArmed
                    ? 'Confirmar: salvar mesmo assim'
                    : 'Salvar na Central'),
              ),
              OutlinedButton(
                key: RuleEditor.keyTest,
                onPressed: _can ? widget.onTest : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.textPrimary,
                  minimumSize: const Size(0, 48),
                ),
                child: const Text('Testar sem som'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: RuleEditor.keyDelete,
              onPressed: !_can
                  ? null
                  : () {
                      if (_confirmDelete) {
                        setState(() => _confirmDelete = false);
                        widget.onDelete();
                      } else {
                        setState(() => _confirmDelete = true);
                      }
                    },
              style: TextButton.styleFrom(
                foregroundColor: AppColors.error,
                minimumSize: const Size(48, 44),
              ),
              child: Text(_confirmDelete
                  ? 'Toque de novo para apagar a regra ${row.number}'
                  : 'Apagar regra'),
            ),
          ),
        ],
      ),
    );
  }

  // ── QUANDO ───────────────────────────────────────────────────────────────

  List<Widget> _when(SafrRule rule) {
    void cause(SafrRuleCause c) {
      var next = ruleWithCause(rule, c);
      // A limit comes only from a unit that measures.
      if (next.cause.isUnit &&
          !(c == SafrRuleCause.fire
              ? (_unit(next.cause.mac)?.canAlarm ?? false)
              : (_unit(next.cause.mac)?.measures ?? false))) {
        next = next.copyWith(cause: const SafrSelector.everywhere());
      }
      setState(() => _adding = false);
      _set(next);
    }

    return [
      const RuleCaps('QUANDO'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          RuleChoice(
            key: RuleEditor.keyCauseFire,
            label: 'Alarme de incêndio',
            selected: rule.isFire,
            color: AppColors.error,
            onTap: _can ? () => cause(SafrRuleCause.fire) : null,
          ),
          RuleChoice(
            key: RuleEditor.keyCauseLimit,
            label: 'Temperatura ou umidade fora do limite',
            selected: !rule.isFire,
            color: AppColors.trouble,
            onTap: _can ? () => cause(SafrRuleCause.limit) : null,
          ),
          const RuleChoice(
            label: 'Botão de emergência — em breve',
            selected: false,
            dashed: true,
          ),
        ],
      ),
      if (!rule.isFire) ...[
        const SizedBox(height: 10),
        Text('Quais avisos',
            style: TextStyle(color: context.textSecondary, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            RuleChoice(
              label: 'Qualquer aviso',
              selected: rule.causeMask == safrRuleMaskAny,
              color: AppColors.trouble,
              onTap: _can
                  ? () => _set(rule.copyWith(causeMask: safrRuleMaskAny))
                  : null,
            ),
            for (final code in const [
              SafrEventCode.tempHigh,
              SafrEventCode.tempLow,
              SafrEventCode.humidityHigh,
              SafrEventCode.humidityLow,
            ])
              RuleChoice(
                label: limitWarningWords(code)!,
                selected: rule.causeMask != safrRuleMaskAny &&
                    rule.causeMask & code.limitBit != 0,
                color: AppColors.trouble,
                onTap: !_can
                    ? null
                    : () {
                        // From "any" a tap starts a new pick; the last one
                        // cannot be taken away (a mask of 0 is refused).
                        final from = rule.causeMask == safrRuleMaskAny
                            ? 0
                            : rule.causeMask;
                        final next = from ^ code.limitBit;
                        if (next != 0) _set(rule.copyWith(causeMask: next));
                      },
              ),
          ],
        ),
      ],
    ];
  }

  // ── EM ───────────────────────────────────────────────────────────────────

  List<Widget> _where(SafrRule rule) {
    final candidates = _causeUnits;
    return [
      const RuleCaps('EM'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final z in widget.zones)
            RuleChoice(
              label: z.name,
              selected: rule.cause.isZone && rule.cause.zoneId == z.id,
              onTap: _can
                  ? () => _set(rule.copyWith(cause: SafrSelector.zone(z.id)))
                  : null,
            ),
          RuleChoice(
            label: 'Qualquer lugar',
            selected: rule.cause.isEverywhere,
            onTap: _can
                ? () =>
                    _set(rule.copyWith(cause: const SafrSelector.everywhere()))
                : null,
          ),
          RuleChoice(
            key: RuleEditor.keyWhereUnit,
            label: 'Um dispositivo…',
            selected: rule.cause.isUnit,
            onTap: _can && candidates.isNotEmpty && !rule.cause.isUnit
                ? () => _set(rule.copyWith(
                    cause: SafrSelector.unit(candidates.first.mac)))
                : null,
          ),
        ],
      ),
      if (rule.cause.isZone &&
          !widget.zones.any((z) => z.id == rule.cause.zoneId))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _FaultLine('Esta regra aponta para uma zona apagada '
              '(id ${rule.cause.zoneId}). Escolha outro lugar.'),
        ),
      if (rule.cause.isUnit) ...[
        const SizedBox(height: 8),
        _UnitPickList(
          units: candidates,
          nodeOf: _node,
          zoneOf: _zoneOf,
          selectedMac: rule.cause.mac,
          onPick: _can
              ? (mac) => _set(rule.copyWith(cause: SafrSelector.unit(mac)))
              : null,
        ),
        if (!rule.isFire)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Só aparecem os dispositivos que medem temperatura ou umidade.',
              style: TextStyle(color: context.textSecondary, fontSize: 12),
            ),
          ),
      ],
    ];
  }

  // ── SE ───────────────────────────────────────────────────────────────────

  List<Widget> _conditions(SafrRule rule) {
    final fire = rule.isFire;
    final full = rule.conditions.length >= safrRuleMaxConditions;
    final sensors = [
      for (final u in widget.units)
        if (!u.retired && u.measures) u,
    ];

    void replace(int i, SafrCondition c) {
      final list = [...rule.conditions];
      list[i] = c;
      _set(rule.copyWith(conditions: list));
    }

    void add(SafrCondition c) {
      setState(() => _adding = false);
      _set(rule.copyWith(conditions: [...rule.conditions, c]));
    }

    return [
      const RuleCaps('SE',
          note: '· opcional; com mais de uma, todas precisam valer'),
      const SizedBox(height: 8),
      for (var i = 0; i < rule.conditions.length; i++) ...[
        _ConditionCard(
          condition: rule.conditions[i],
          sensors: sensors,
          nodeOf: _node,
          zoneOf: _zoneOf,
          unitOf: _unit,
          onChanged: _can ? (c) => replace(i, c) : null,
          onRemove: _can
              ? () => _set(
                  rule.copyWith(conditions: [...rule.conditions]..removeAt(i)))
              : null,
        ),
        const SizedBox(height: 8),
      ],
      if (_adding && !fire && !full)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            RuleChoice(
              key: RuleEditor.keyAddTime,
              label: 'Horário',
              selected: false,
              color: ruleConditionColor,
              onTap: _can
                  ? () => add(
                      const SafrTimeCondition(fromMin: 18 * 60, toMin: 8 * 60))
                  : null,
            ),
            RuleChoice(
              key: RuleEditor.keyAddReading,
              label: 'Leitura de um sensor',
              selected: false,
              color: ruleConditionColor,
              onTap: _can && sensors.isNotEmpty
                  ? () {
                      final u = sensors.first;
                      add(SafrReadingCondition(
                        mac: u.mac,
                        humidity: !u.measuresTemp,
                        above: true,
                        value: u.measuresTemp ? 350 : 70,
                      ));
                    }
                  : null,
            ),
            const RuleChoice(
              label: 'Confirmação por 2 detectores · em breve',
              selected: false,
              dashed: true,
            ),
          ],
        )
      else if (!fire && !full)
        Align(
          alignment: Alignment.centerLeft,
          child: RuleChoice(
            key: RuleEditor.keyAddCondition,
            label: '+ Adicionar condição',
            selected: false,
            color: ruleConditionColor,
            onTap: _can ? () => setState(() => _adding = true) : null,
          ),
        ),
      const SizedBox(height: 6),
      Text(
        fire
            ? 'Alarme de incêndio: nenhuma condição pode impedir a '
                'evacuação. Só a confirmação por 2 detectores, com o tempo '
                'máximo da norma, virá depois.'
            : 'A Central confere as condições no momento do aviso. Uma '
                'condição que ela não consegue conferir (sem a hora certa, '
                'ou leitura com mais de 2 minutos) conta como não atendida, '
                'e isso fica no histórico.',
        style: TextStyle(
          color: fire ? AppColors.error : context.textSecondary,
          fontSize: 12,
          height: 1.45,
        ),
      ),
    ];
  }

  // ── ENTÃO ACIONAR ────────────────────────────────────────────────────────

  List<Widget> _effects(SafrRule rule) {
    final sounders = [
      for (final u in widget.units)
        if (u.hasSounder && !u.retired) u,
    ];
    final options = <SafrSelector>[
      const SafrSelector.everywhere(),
      for (final z in widget.zones)
        if (sounders.any((u) => u.zoneId == z.id)) SafrSelector.zone(z.id),
      for (final u in sounders) SafrSelector.unit(u.mac),
    ];
    // What the rule names and is no longer offered stays on show, ticked,
    // so it can be taken out.
    final gone = [
      for (final e in rule.effects)
        if (!options.contains(e)) e,
    ];
    final full = rule.effects.length >= safrRuleMaxEffects;

    void toggle(SafrSelector s) {
      final has = rule.effects.contains(s);
      _set(rule.copyWith(effects: [
        for (final e in rule.effects)
          if (e != s) e,
        if (!has) s,
      ]));
    }

    Widget option(SafrSelector s, {bool missing = false}) {
      final on = rule.effects.contains(s);
      final node = s.isUnit ? _node(s.mac) : null;
      final count =
          s.isUnit ? null : sounders.where((u) => selectorHolds(s, u)).length;
      final label = switch (s.kind) {
        SafrSelectorKind.everywhere => 'Todas as sirenes',
        SafrSelectorKind.zone => 'Sirenes de ${_zoneName(s.zoneId!)}',
        SafrSelectorKind.unit => _unit(s.mac)?.name ?? s.mac!,
      };
      final enabled = _can && (on || !full);
      return _TickRow(
        key: RuleEditor.effectKey(s),
        on: on,
        label: label,
        hint: missing
            ? 'não existe mais'
            : count == null
                ? (node == null ? '' : _zoneOf(_unit(s.mac)!))
                : sirenCount(count),
        warn: missing,
        node: node,
        onTap: enabled ? () => toggle(s) : null,
      );
    }

    return [
      const RuleCaps('ENTÃO ACIONAR', note: '· só dispositivos de saída'),
      const SizedBox(height: 4),
      for (final s in options) option(s),
      for (final s in gone) option(s, missing: true),
      const _TickRow(
        on: false,
        label: 'Portas e saídas do módulo I/O',
        hint: 'em breve',
        onTap: null,
      ),
      if (sounders.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Nenhuma sirene na instalação ainda.',
            style: TextStyle(color: context.textSecondary, fontSize: 12),
          ),
        ),
      if (full)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Uma regra aciona até $safrRuleMaxEffects escolhas. Para mais, '
            'use uma zona, "Todas as sirenes" ou outra regra.',
            style: TextStyle(color: context.textSecondary, fontSize: 12),
          ),
        ),
    ];
  }

  // ── AÇÃO ─────────────────────────────────────────────────────────────────

  List<Widget> _action(SafrRule rule) {
    final known = widget.actions.any((a) => a.id == rule.actionId);
    return [
      const RuleCaps('AÇÃO'),
      const SizedBox(height: 4),
      for (final a in widget.actions)
        _RadioRow(
          key: RuleEditor.actionKey(a.id),
          on: rule.actionId == a.id,
          label: a.isEvacuation ? '${a.name} (temporal-3)' : a.name,
          hint: a.isEvacuation && !rule.isFire
              ? 'só para incêndio'
              : a.builtin
                  ? a.summary
                  : '${a.summary} · criada por você',
          onTap: _can && !(a.isEvacuation && !rule.isFire)
              ? () => _set(rule.copyWith(actionId: a.id))
              : null,
        ),
      if (!known)
        _FaultLine('A ação desta regra (id ${rule.actionId}) foi apagada. '
            'Escolha outra.'),
      const _RadioRow(
        on: false,
        label: 'Destravar portas',
        hint: 'em breve',
        onTap: null,
      ),
    ];
  }

  // ── POR QUANTO TEMPO ─────────────────────────────────────────────────────

  List<Widget> _duration(SafrRule rule, ActionSpec? action) {
    final fire = rule.isFire;
    Widget choice(SafrRuleDuration d, String label,
            {Key? key, bool off = false}) =>
        Expanded(
          child: _SegmentButton(
            key: key,
            label: label,
            selected: rule.duration == d,
            onTap: _can && !off ? () => _set(ruleWithDuration(rule, d)) : null,
          ),
        );

    final String note;
    var noteColor = context.textSecondary;
    if (fire) {
      note = 'Alarme de incêndio: "Enquanto durar" não existe aqui — o '
          'alarme do detector só termina no rearme. O recomendado é "Até o '
          'rearme": as sirenes tocam até alguém rearmar ou silenciar.';
    } else if (rule.duration == SafrRuleDuration.whileCause) {
      note = 'A saída fica acionada só enquanto a causa durar e desliga '
          'sozinha quando voltar ao normal. Se a Central sair do ar, desliga '
          'em até 2 minutos. Só saídas ligadas à rede elétrica.';
      noteColor = AppColors.success;
    } else if (rule.duration == SafrRuleDuration.timed) {
      note = 'A saída desliga sozinha depois do tempo escolhido.';
    } else if (action != null && action.durationS != 0) {
      note = 'A saída desliga sozinha depois do tempo da ação.';
    } else {
      note = 'A saída fica acionada até alguém rearmar ou silenciar na '
          'Central.';
    }

    return [
      const RuleCaps('POR QUANTO TEMPO'),
      const SizedBox(height: 8),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          choice(SafrRuleDuration.asAction, ruleAsActionLabel(action)),
          const SizedBox(width: 6),
          choice(SafrRuleDuration.timed, 'Por um tempo',
              key: RuleEditor.keyDurationTimed),
          const SizedBox(width: 6),
          choice(SafrRuleDuration.whileCause, 'Enquanto durar',
              key: RuleEditor.keyDurationWhile, off: fire),
        ],
      ),
      if (rule.duration == SafrRuleDuration.timed) ...[
        const SizedBox(height: 10),
        Text('Desligar depois de',
            style: TextStyle(color: context.textSecondary, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s
                in {...ruleTimedChoices, rule.seconds}.toList()..sort())
              if (s > 0)
                RuleChoice(
                  label: secondsLabel(s),
                  selected: rule.seconds == s,
                  onTap: _can ? () => _set(rule.copyWith(seconds: s)) : null,
                ),
          ],
        ),
      ],
      const SizedBox(height: 6),
      Text(note,
          style: TextStyle(color: noteColor, fontSize: 12, height: 1.45)),
    ];
  }
}

/// The red alert of a fire rule whose sirens stop by themselves while the
/// fire alarm is still held, with its tick — the first of the two
/// confirmations "Salvar" asks for.
class _FireStopsAlert extends StatelessWidget {
  const _FireStopsAlert(
      {required this.after, required this.acked, required this.onAck});

  final String after;
  final bool acked;
  final ValueChanged<bool>? onAck;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: RuleEditor.keyFireAlert,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.error, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_rounded, color: AppColors.error, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'ATENÇÃO — ALARME DE INCÊNDIO',
                  style: TextStyle(
                    color: AppColors.error,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Com esta regra as sirenes param sozinhas depois de $after, '
            'mesmo com o incêndio ainda ativo e sem ninguém ter rearmado. '
            'O recomendado para incêndio é "Até o rearme".',
            style: TextStyle(
                color: context.textPrimary, fontSize: 13, height: 1.45),
          ),
          InkWell(
            key: RuleEditor.keyFireAck,
            onTap: onAck == null ? null : () => onAck!(!acked),
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Checkbox(
                    value: acked,
                    activeColor: AppColors.error,
                    onChanged: onAck == null ? null : (v) => onAck!(v ?? false),
                  ),
                  Expanded(
                    child: Text(
                      'Entendo: as sirenes vão parar sozinhas com o '
                      'incêndio ainda ativo.',
                      style: TextStyle(
                        color: context.textPrimary,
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
      ),
    );
  }
}

/// Something of the rule that is no longer there: red, never hidden.
class _FaultLine extends StatelessWidget {
  const _FaultLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(Icons.error_outline_rounded,
              size: 16, color: AppColors.error),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text,
              style: const TextStyle(
                  color: AppColors.error, fontSize: 13, height: 1.35)),
        ),
      ],
    );
  }
}

/// A scrolling list of units with their 3D model, one picked.
class _UnitPickList extends StatelessWidget {
  const _UnitPickList({
    required this.units,
    required this.nodeOf,
    required this.zoneOf,
    required this.selectedMac,
    required this.onPick,
  });

  final List<RuleUnit> units;
  final TopologyNode? Function(String? mac) nodeOf;
  final String Function(RuleUnit) zoneOf;
  final String? selectedMac;
  final ValueChanged<String>? onPick;

  @override
  Widget build(BuildContext context) {
    final missing =
        selectedMac != null && !units.any((u) => u.mac == selectedMac);
    return Container(
      constraints: const BoxConstraints(maxHeight: 200),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: context.bgColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.borderColor),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (missing)
              Padding(
                padding: const EdgeInsets.all(6),
                child: _FaultLine('$selectedMac não está mais na instalação. '
                    'Escolha outro dispositivo.'),
              ),
            for (final u in units)
              if (nodeOf(u.mac) case final node?)
                RuleDeviceRow(
                  node: node,
                  subtitle: zoneOf(u),
                  selected: u.mac == selectedMac,
                  onTap: onPick == null ? null : () => onPick!(u.mac),
                ),
          ],
        ),
      ),
    );
  }
}

/// One condition: a time window with its days, or a unit's reading.
class _ConditionCard extends StatelessWidget {
  const _ConditionCard({
    required this.condition,
    required this.sensors,
    required this.nodeOf,
    required this.zoneOf,
    required this.unitOf,
    required this.onChanged,
    required this.onRemove,
  });

  final SafrCondition condition;
  final List<RuleUnit> sensors;
  final TopologyNode? Function(String? mac) nodeOf;
  final String Function(RuleUnit) zoneOf;
  final RuleUnit? Function(String? mac) unitOf;
  final ValueChanged<SafrCondition>? onChanged;
  final VoidCallback? onRemove;

  static const _step = 30;

  @override
  Widget build(BuildContext context) {
    final c = condition;
    final can = onChanged != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 12),
      decoration: BoxDecoration(
        color: ruleConditionColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ruleConditionColor.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  c is SafrTimeCondition ? 'Horário' : 'Leitura de um sensor',
                  style: TextStyle(
                    color: context.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Tirar esta condição',
                onPressed: onRemove,
                icon: const Icon(Icons.close_rounded, size: 20),
                color: context.textSecondary,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: switch (c) {
              SafrTimeCondition t => _time(context, t, can),
              SafrReadingCondition r => _reading(context, r, can),
            },
          ),
        ],
      ),
    );
  }

  Widget _time(BuildContext context, SafrTimeCondition t, bool can) {
    int wrap(int m) => (m % 1440 + 1440) % 1440;
    void set(SafrTimeCondition next) {
      // FROM = TO is refused: a step that would land there goes past it.
      if (next.fromMin != next.toMin) onChanged!(next);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: LimitStepper(
                label: 'Entre',
                value: minutesLabel(t.fromMin),
                minusLabel: 'Início 30 minutos antes',
                plusLabel: 'Início 30 minutos depois',
                onMinus: can
                    ? () => set(t.copyWith(fromMin: wrap(t.fromMin - _step)))
                    : null,
                onPlus: can
                    ? () => set(t.copyWith(fromMin: wrap(t.fromMin + _step)))
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LimitStepper(
                label: 'e',
                value: minutesLabel(t.toMin),
                minusLabel: 'Fim 30 minutos antes',
                plusLabel: 'Fim 30 minutos depois',
                onMinus: can
                    ? () => set(t.copyWith(toMin: wrap(t.toMin - _step)))
                    : null,
                onPlus: can
                    ? () => set(t.copyWith(toMin: wrap(t.toMin + _step)))
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final d in const [
              SafrTimeCondition.allDays,
              SafrTimeCondition.weekdays,
              SafrTimeCondition.weekend,
            ])
              RuleChoice(
                label: daysLabel(d),
                selected: t.days == d,
                color: ruleConditionColor,
                onTap: can ? () => onChanged!(t.copyWith(days: d)) : null,
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Vale a partir das ${minutesLabel(t.fromMin)} e até antes das '
            '${minutesLabel(t.toMin)}.'
            '${t.fromMin > t.toMin ? ' Passa da meia-noite: conta o dia em que o aviso acontece.' : ''}',
            style: TextStyle(color: context.textSecondary, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _reading(BuildContext context, SafrReadingCondition r, bool can) {
    final unit = unitOf(r.mac);
    final step = r.humidity ? 1 : 10;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _UnitPickList(
          units: sensors,
          nodeOf: nodeOf,
          zoneOf: zoneOf,
          selectedMac: r.mac,
          onPick: !can
              ? null
              : (mac) {
                  final u = unitOf(mac);
                  // A unit without that sensor: the one it has.
                  final humidity = u == null
                      ? r.humidity
                      : r.humidity
                          ? u.measuresHumidity
                          : !u.measuresTemp;
                  onChanged!(humidity == r.humidity
                      ? r.copyWith(mac: mac)
                      : SafrReadingCondition(
                          mac: mac,
                          humidity: humidity,
                          above: r.above,
                          value: humidity ? 70 : 350,
                        ));
                },
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            RuleChoice(
              label: 'Temperatura',
              selected: !r.humidity,
              color: ruleConditionColor,
              onTap: can && (unit?.measuresTemp ?? true) && r.humidity
                  ? () => onChanged!(SafrReadingCondition(
                      mac: r.mac, humidity: false, above: r.above, value: 350))
                  : null,
            ),
            RuleChoice(
              label: 'Umidade',
              selected: r.humidity,
              color: ruleConditionColor,
              onTap: can && (unit?.measuresHumidity ?? true) && !r.humidity
                  ? () => onChanged!(SafrReadingCondition(
                      mac: r.mac, humidity: true, above: r.above, value: 70))
                  : null,
            ),
            RuleChoice(
              label: 'acima de',
              selected: r.above,
              color: ruleConditionColor,
              onTap: can ? () => onChanged!(r.copyWith(above: true)) : null,
            ),
            RuleChoice(
              label: 'abaixo de',
              selected: !r.above,
              color: ruleConditionColor,
              onTap: can ? () => onChanged!(r.copyWith(above: false)) : null,
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Uma leitura igual ao valor não conta nem como acima nem como '
          'abaixo.',
          style: TextStyle(color: context.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: LimitStepper(
            label: 'Valor',
            value: readingValueLabel(r),
            minusLabel: 'Diminuir o valor',
            plusLabel: 'Aumentar o valor',
            onMinus: can && r.value > (r.humidity ? 0 : -400)
                ? () => onChanged!(r.copyWith(value: r.value - step))
                : null,
            onPlus: can && r.value < (r.humidity ? 100 : 1250)
                ? () => onChanged!(r.copyWith(value: r.value + step))
                : null,
          ),
        ),
      ],
    );
  }
}

/// A row with a tick: an output a rule acts on.
class _TickRow extends StatelessWidget {
  const _TickRow({
    super.key,
    required this.on,
    required this.label,
    required this.hint,
    required this.onTap,
    this.node,
    this.warn = false,
  });

  final bool on;
  final String label;
  final String hint;
  final VoidCallback? onTap;
  final TopologyNode? node;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null && !on;
    final pills = node == null ? const <Widget>[] : deviceStatePills(node!);
    return Semantics(
      checked: on,
      enabled: onTap != null,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Opacity(
            opacity: off ? 0.5 : 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
              child: Row(
                children: [
                  Icon(
                    on
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 24,
                    color: on ? AppColors.secondary : context.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  if (node != null) ...[
                    DeviceModelAvatar(node: node!, size: 32),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: context.textPrimary, fontSize: 14),
                        ),
                        if (pills.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Wrap(
                                spacing: 4, runSpacing: 3, children: pills),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 110),
                    child: Text(
                      hint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: warn ? AppColors.error : context.textSecondary,
                        fontSize: 12,
                      ),
                    ),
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

/// A row with a radio mark: the rule's action.
class _RadioRow extends StatelessWidget {
  const _RadioRow({
    super.key,
    required this.on,
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final bool on;
  final String label;
  final String hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null && !on;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: on,
      enabled: onTap != null,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Opacity(
            opacity: off ? 0.5 : 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Row(
                children: [
                  Icon(
                    on
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: on ? AppColors.secondary : context.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: context.textPrimary, fontSize: 14),
                        ),
                        Text(
                          hint,
                          style: TextStyle(
                              color: context.textSecondary, fontSize: 12),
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
    );
  }
}

/// One of the three duration choices, side by side.
class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final off = onTap == null && !selected;
    return Semantics(
      button: true,
      selected: selected,
      enabled: onTap != null,
      child: Material(
        color: selected
            ? AppColors.secondary.withValues(alpha: 0.16)
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: selected ? AppColors.secondary : context.borderColor,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: off
                        ? context.textSecondary.withValues(alpha: 0.6)
                        : context.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    height: 1.25,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
