import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/device_led_provider.dart';
import '../../application/topology_provider.dart';
import '../../domain/led/led_language.dart';
import '../../domain/safr/safr_product.dart';
import '../../domain/safr/safr_v2_payloads.dart';
import 'network_3d/device_model_painter.dart';
import 'network_3d/device_model_sprites.dart';
import 'device_limit_aura.dart';

/// Opacity of a device that has been silent for longer than
/// [topologyStaleAfter]: still shown, visibly faded.
const deviceStaleOpacity = 0.32;

/// The device's name when set, otherwise its full MAC — never a fragment.
/// What the Rede map writes under a unit (decided 2026-10-28): where it is
/// — its endereçamento — before what it is called; the MAC only when it has
/// neither. The name stays on the popover and everywhere else.
String deviceMapLabel(TopologyNode node) =>
    node.address?.isNotEmpty == true ? node.address! : deviceDisplayName(node);

/// True when the map label is a word, not the MAC.
bool deviceMapLabelled(TopologyNode node) =>
    node.address?.isNotEmpty == true || node.name?.isNotEmpty == true;

String deviceDisplayName(TopologyNode node) =>
    node.name?.isNotEmpty == true ? node.name! : node.mac;

String deviceRoleLabel(TopologyNode node) => node.layer == 0
    ? 'Placa (gateway para a central)'
    : switch (node.role) {
        SafrNodeRole.root => 'Root da malha (alimentado 24h)',
        SafrNodeRole.node => 'Repetidor',
        SafrNodeRole.leaf => 'Sensor (dorme entre envios)',
        _ => 'Desconhecido',
      };

/// A unit that is being updated reads "Atualizando" — never "Sem
/// comunicação": it is silent while it restarts into its new firmware
/// (protocol §13.4).
String deviceStateLabel(TopologyNode node) =>
    node.updating ? 'Atualizando' : _deviceStateLabel(node);

String _deviceStateLabel(TopologyNode node) => node.online
    ? (node.sleeping
        ? 'Dormindo'
        : node.isLeaf
            ? (node.alarmLatched ? 'Acordado — em alarme' : 'Acordado')
            : 'Online')
    : node.stale
        ? 'Sem comunicação há muito tempo'
        : 'Sem comunicação';

/// A device drawn as a circle: double ring in its status colour, role icon
/// (or the moon of a sleeping leaf), the LED, and the ALARME /
/// ROOT / CANDIDATO badges.
/// One widget for the Rede map and the Dispositivos screen, so a device
/// looks the same everywhere. A unit whose product has a 3D model is drawn
/// as that model on Dispositivos and Dispositivo ([DeviceModelAvatar]).
/// An alarm that is NOT real, drawn on a device as Rede draws a real one:
/// "Fluxo 3D" shows what a rule would do when a device is tapped
/// (`rule_machine.dart`, the only place that may use it, always under the
/// word "Simulação"). Whoever shows it keeps its time.
class DeviceAlarmSimulation {
  const DeviceAlarmSimulation(
      {required this.seconds, required this.sounding, required this.led});

  /// Into the alarm.
  final double seconds;

  /// Its sounder rings.
  final bool sounding;

  /// What its LED would show now, from the LED language; null = dark.
  final LedColor? led;
}

class DeviceAvatar extends StatelessWidget {
  const DeviceAvatar({
    super.key,
    required this.node,
    this.isRoot = false,
    this.isCandidate = false,
    this.diameter = 46,
    this.simulation,
  });

  final TopologyNode node;
  final DeviceAlarmSimulation? simulation;
  final bool isRoot;
  final bool isCandidate;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final k = diameter / 46;
    // The type's icon (2026-10-29): a mains unit is the plug of the AC
    // network it hangs on, a battery unit the moon it sleeps under.
    final icon = switch (node.family) {
      SafrProductFamily.board => Icons.developer_board_rounded,
      SafrProductFamily.leaf => Icons.dark_mode_rounded,
      _ => deviceFamilyIcon(SafrProductFamily.node),
    };
    final ringColor = isRoot
        ? AppColors.warning
        : isCandidate
            ? AppColors.warning.withValues(alpha: 0.55)
            : node.online
                ? AppColors.secondary.withValues(alpha: 0.6)
                : AppColors.error.withValues(alpha: 0.65);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // A limit of its readings is crossed: the aura, behind it.
        if (DeviceLimitAura.levelFor(node) != null)
          DeviceLimitAura(node: node, size: diameter),
        // Outer ring + inner avatar (double-ring look)
        Container(
          width: diameter,
          height: diameter,
          padding: EdgeInsets.all(3 * k),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: ringColor, width: isRoot ? 1.8 : 1.1),
            boxShadow: [
              BoxShadow(
                color: (isRoot ? AppColors.warning : ringColor)
                    .withValues(alpha: node.online ? 0.28 : 0.10),
                blurRadius: 12 * k,
              ),
            ],
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: node.online
                  ? Color.alphaBlend(
                      ringColor.withValues(alpha: 0.10), context.surfaceColor)
                  : context.surfaceColor,
            ),
            child: node.sleeping
                ? FittedBox(
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: DeviceSleepingMoon(
                        color: context.textPrimary,
                        zColor: context.textSecondary,
                      ),
                    ),
                  )
                : Icon(
                    icon,
                    size: 19 * k,
                    color: node.online
                        ? context.textPrimary
                        : context.textSecondary.withValues(alpha: 0.7),
                  ),
          ),
        ),
        // The unit's RGB LED, where it sits on the real device: top centre.
        Positioned(
          top: -3 * k,
          left: (diameter - 10 * k) / 2,
          child: _led(node, simulation, 10 * k),
        ),
        if (node.alarmLatched || simulation != null) const DeviceAlarmBadge(),
        if (isRoot || isCandidate)
          DeviceRoleBadge(isRoot: isRoot, width: diameter),
      ],
    );
  }
}

Widget _led(
        TopologyNode node, DeviceAlarmSimulation? simulation, double size) =>
    simulation == null
        ? DeviceLedDot(node: node, size: size)
        : LedLens(color: simulation.led, size: size);

/// ALARME at the bottom left of a unit's avatar (the bottom right is the
/// firmware's on the Rede map).
class DeviceAlarmBadge extends StatelessWidget {
  const DeviceAlarmBadge({super.key});

  @override
  Widget build(BuildContext context) => const Positioned(
        left: -10,
        bottom: -7,
        child: _Badge(
          label: 'ALARME',
          background: AppColors.error,
          foreground: Colors.white,
          glow: AppColors.error,
        ),
      );
}

/// ROOT / CANDIDATO above a unit's avatar, centred — on top, where no
/// neighbour, tick, version or name can run over it. Decided by
/// root_election_provider, never by the unit's own claim.
class DeviceRoleBadge extends StatelessWidget {
  const DeviceRoleBadge({super.key, required this.isRoot, required this.width});

  final bool isRoot;

  /// The avatar's width: the badge is centred over it.
  final double width;

  @override
  Widget build(BuildContext context) => Positioned(
        top: -16,
        left: 0,
        width: width,
        child: Center(
          child: isRoot
              ? const _Badge(
                  label: 'ROOT',
                  background: AppColors.warning,
                  foreground: Colors.black,
                  glow: AppColors.warning,
                )
              : _Badge(
                  label: 'CANDIDATO',
                  background: AppColors.warning.withValues(alpha: 0.18),
                  foreground: AppColors.warning,
                  border: AppColors.warning.withValues(alpha: 0.7),
                ),
        ),
      );
}

/// OFFLINE over a unit the central does not hear: the word, not a colour
/// to decode. The unit itself is drawn faded, its LED dark.
class DeviceOfflineBadge extends StatelessWidget {
  const DeviceOfflineBadge({super.key});

  @override
  Widget build(BuildContext context) => _Badge(
        label: 'OFFLINE',
        background: AppColors.error.withValues(alpha: 0.16),
        foreground: AppColors.error,
        border: AppColors.error.withValues(alpha: 0.7),
      );
}

/// The thin ring that turns around a unit's circle while its 3D model
/// loads — a quiet "its picture is on its way", nothing more.
const deviceModelLoadingKey = ValueKey('model-loading');

/// Opacity of a unit's LED dot when the LED is on the far side of its 3D
/// model: still clearly showing its status, a little dimmed for depth.
const deviceLedAwayOpacity = 0.75;

/// A device drawn as its product's 3D model (system reference §2.1.1 —
/// the Blender renders of the model factory), as rendered (no outline), with
/// everything [DeviceAvatar] shows: the LED on the model's LED (always
/// visible), the sleeping moon and the ALARME / ROOT / CANDIDATO badges (no
/// status dot: Dispositivos says the state on the card). In ALARME a siren
/// lights up red and rings ([DeviceModelPainter]). A unit whose product has no model — or while its
/// model loads — is the [DeviceAvatar] circle, same size, so a list never
/// jumps.
///
/// [size] is the layout box (the circle's diameter); the model's largest
/// side fills it. [spin]: it turns on itself, one turn every [spinPeriod]
/// (Dispositivos); still otherwise, three-quarter from the front
/// (Dispositivo). [interactive]: a horizontal drag turns it, a double tap
/// puts it back. Spinning stops when the system asks for reduced motion.
class DeviceModelAvatar extends StatefulWidget {
  const DeviceModelAvatar({
    super.key,
    required this.node,
    this.isRoot = false,
    this.isCandidate = false,
    this.size = 46,
    this.spin = false,
    this.interactive = false,
    this.typeIcon = true,
    this.spec,
    this.placeholder,
    this.simulation,
  });

  /// Draw this alarm, which is not real, over what [node] says.
  final DeviceAlarmSimulation? simulation;

  final TopologyNode node;

  /// Draw this model instead of the one picked for [node]: its product's
  /// ([deviceModelFor]), or the tablet for the Central (layer 0).
  final DeviceModelSpec? spec;

  /// Shown instead of the [DeviceAvatar] circle while the model loads or
  /// when there is none (the CENTRAL's blue disc).
  final Widget? placeholder;
  final bool isRoot;
  final bool isCandidate;
  final double size;
  final bool spin;
  final bool interactive;

  /// The type icon at the top left — the moon of a sleeping battery unit,
  /// the plug of an AC one. Off only on Rede, from its strip's switch.
  final bool typeIcon;

  /// The resting view: turned 30° to show the unit's right side, seen from
  /// the spin tilt (15° above) — how it reads on a wall.
  static const restYaw = 30 * math.pi / 180;
  static const spinPeriod = Duration(seconds: 7);

  @override
  State<DeviceModelAvatar> createState() => _DeviceModelAvatarState();
}

class _DeviceModelAvatarState extends State<DeviceModelAvatar>
    with SingleTickerProviderStateMixin {
  double _yaw = DeviceModelAvatar.restYaw;
  DeviceModelSpec? _spec;
  Future<DeviceModelSprites>? _future;
  DeviceModelSprites? _sprites;

  /// Seconds since the clock started; drives the spin and the alarm.
  final _clock = ValueNotifier<double>(0);
  late final Ticker _ticker =
      createTicker((elapsed) => _clock.value = elapsed.inMicroseconds / 1e6);

  void _resolve() {
    // The Central (the board, layer 0) is the tablet's model everywhere —
    // Dispositivos and Dispositivo as on the Rede map — never a product's.
    final spec = widget.spec ??
        (widget.node.layer == 0
            ? deviceCentralModel
            : deviceModelFor(widget.node.productCode,
                isLeaf: widget.node.isLeaf));
    if (spec?.slug == _spec?.slug && (_future != null || spec == null)) {
      return;
    }
    _spec = spec;
    // Already loaded (another card, the map, the preload): drawn at once —
    // no circle, no ring, no fade.
    _sprites = spec == null ? null : DeviceModelSprites.cached(spec);
    _future = spec == null ? null : DeviceModelSprites.load(spec);
    if (_sprites != null) return;
    _future?.then((s) {
      if (!mounted || _spec?.slug != s.spec.slug) return;
      setState(() => _sprites = s);
    }, onError: (_) {});
  }

  bool get _reduceMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// The sound waves of a siren's model: while it really rings (its own
  /// word, HEARTBEAT OUT_STATE). A unit that does not say what its sounder
  /// does (older firmware) is drawn as before: sounding while in alarm.
  static bool _sounding(TopologyNode node) =>
      node.sounderMode == null ? node.alarmLatched : node.ringing;

  /// The clock runs only while something moves: a spinning model, or an
  /// alarm on a model that shows one.
  void _syncTicker() {
    final s = _sprites;
    final alarmFx = s != null &&
        widget.simulation == null &&
        ((widget.node.alarmLatched && s.hasAlarmLights) ||
            (_sounding(widget.node) && s.spec.alarmSound));
    final run = s != null && ((widget.spin && !_reduceMotion) || alarmFx);
    if (run && !_ticker.isActive) {
      _ticker.start();
    } else if (!run && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(DeviceModelAvatar old) {
    super.didUpdateWidget(old);
    _resolve();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sprites = _sprites;
    _syncTicker();
    final Widget shown;
    if (sprites == null) {
      final circle = widget.placeholder ??
          DeviceAvatar(
            key: const ValueKey('model-circle'),
            node: widget.node,
            isRoot: widget.isRoot,
            isCandidate: widget.isCandidate,
            diameter: widget.size,
            simulation: widget.simulation,
          );
      // No model for this product: the circle is its picture. A model on
      // its way: the circle a little quieter, with a thin ring turning on
      // its rim — the picture is loading, nothing is wrong.
      shown = _future == null
          ? circle
          : Stack(
              key: const ValueKey('model-loading-stack'),
              clipBehavior: Clip.none,
              children: [
                Opacity(opacity: 0.72, child: circle),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CircularProgressIndicator(
                      key: deviceModelLoadingKey,
                      strokeWidth: 1.2,
                      color: AppColors.secondary.withValues(alpha: 0.6),
                      backgroundColor: Colors.transparent,
                    ),
                  ),
                ),
              ],
            );
    } else {
      shown = ValueListenableBuilder<double>(
        key: ValueKey('model-${sprites.spec.slug}'),
        valueListenable: _clock,
        builder: (context, t, _) => _model(context, sprites, t),
      );
    }
    // The model fades in over the circle when it arrives.
    final model = AnimatedSwitcher(
      duration: const Duration(milliseconds: 280),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: shown,
    );
    if (!widget.interactive) return model;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) => setState(() => _yaw -= d.delta.dx * 0.018),
      onDoubleTap: () => setState(() => _yaw = DeviceModelAvatar.restYaw),
      child: model,
    );
  }

  Widget _model(BuildContext context, DeviceModelSprites sprites, double t) {
    final node = widget.node;
    final size = widget.size;
    final k = size / 46;
    final spinning = widget.spin && !_reduceMotion;
    final yaw = spinning
        ? DeviceModelAvatar.restYaw +
            t * 2 * math.pi * 1e6 / DeviceModelAvatar.spinPeriod.inMicroseconds
        : _yaw;
    final pose = sprites.spinPose(yaw);
    // Same visual weight for every product (deviceModelVisualWeight).
    final box = sprites.frameBox(size);
    final dst = Rect.fromCenter(
        center: Offset(size / 2, size / 2), width: box, height: box);
    final led = pose.led;
    final simulation = widget.simulation;
    final alarm = simulation != null
        ? simulation.seconds
        : node.alarmLatched
            ? (_reduceMotion ? 0.06 : t)
            : null;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // A limit of its readings is crossed: the aura, behind it.
          if (DeviceLimitAura.levelFor(node) != null)
            DeviceLimitAura(node: node, size: size),
          Positioned.fill(
            child: CustomPaint(
              painter: DeviceModelPainter(
                pose: pose,
                dst: dst,
                bodyFraction: sprites.frames.bodyFraction,
                online: node.online,
                isDark: context.isDark,
                alarm: alarm,
                sound: sprites.spec.alarmSound &&
                    (simulation?.sounding ?? _sounding(node)),
              ),
            ),
          ),
          // The unit's LED where it is on the model — always shown, a little
          // dimmed on the far side. No LED marker: top centre, as on the
          // circle.
          Positioned(
            left: led == null
                ? (size - 10 * k) / 2
                : dst.left + led.at.dx * dst.width - 5 * k,
            top:
                led == null ? -3 * k : dst.top + led.at.dy * dst.height - 5 * k,
            child: Opacity(
              opacity: led == null || led.visible ? 1 : deviceLedAwayOpacity,
              child: _led(node, simulation, 10 * k),
            ),
          ),
          if (!widget.typeIcon)
            const SizedBox.shrink()
          else if (node.sleeping)
            Positioned(
              left: -2,
              top: -2,
              width: 20 * k,
              height: 20 * k,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.surfaceColor,
                  border: Border.all(color: context.borderColor, width: 0.8),
                ),
                child: DeviceSleepingMoon(
                  color: context.textPrimary,
                  zColor: context.textSecondary,
                ),
              ),
            )
          else if (node.family == SafrProductFamily.node)
            Positioned(
              left: -2,
              top: -2,
              width: 20 * k,
              height: 20 * k,
              child: const DeviceAcBadge(),
            ),
          if (node.alarmLatched || simulation != null) const DeviceAlarmBadge(),
          if (widget.isRoot || widget.isCandidate)
            DeviceRoleBadge(isRoot: widget.isRoot, width: size),
          if (widget.interactive && !node.alarmLatched)
            Positioned(
              right: -4 * k,
              bottom: -4 * k,
              child: Tooltip(
                message: 'Arraste para girar',
                child: Icon(
                  Icons.threesixty_rounded,
                  size: 13 * k,
                  color: context.textSecondary.withValues(alpha: 0.7),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Screen colour of each LED colour — the Rede packets use the same blue
/// and cyan (AppColors.ledBlue / ledCyan).
Color ledDisplayColor(LedColor c) => switch (c) {
      LedColor.red => const Color(0xFFEF4444),
      LedColor.green => const Color(0xFF22C55E),
      LedColor.blue => AppColors.ledBlue,
      LedColor.cyan => AppColors.ledCyan,
      LedColor.magenta => const Color(0xFFD946EF),
      LedColor.yellow => const Color(0xFFFACC15),
      LedColor.white => Colors.white,
    };

/// A small LED lens showing what [node]'s LED shows right now: dark when
/// off, its colour with a glow when lit (device_led_provider). Redraws every
/// frame only while that LED is changing — a pulse, IDENTIFY, the root /
/// board slow flash — and sits still otherwise.
class DeviceLedDot extends ConsumerStatefulWidget {
  const DeviceLedDot({super.key, required this.node, this.size = 10});

  final TopologyNode node;
  final double size;

  @override
  ConsumerState<DeviceLedDot> createState() => _DeviceLedDotState();
}

class _DeviceLedDotState extends ConsumerState<DeviceLedDot>
    with SingleTickerProviderStateMixin {
  // From the TickerProvider, so it pauses with the tab (TickerMode).
  late final Ticker _ticker = createTicker(_onFrame);
  LedColor? _shown;

  void _onFrame(Duration _) {
    if (!mounted) return;
    final engine = ref.read(deviceLedProvider);
    final now = engine.look(widget.node).color;
    if (now != _shown) setState(() => _shown = now);
    if (!engine.animating(widget.node)) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(deviceLedProvider);
    _shown = engine.look(widget.node).color;
    if (engine.animating(widget.node)) {
      if (!_ticker.isActive) _ticker.start();
    } else if (_ticker.isActive) {
      _ticker.stop();
    }
    return LedLens(color: _shown, size: widget.size);
  }
}

/// The lens itself: dark when [color] is null, the colour with a hot centre
/// and a glow when lit, dimmed by [intensity] (the breathe). Drawn by
/// [DeviceLedDot] from the wire, and by the provisioning wizard from the
/// setup patterns (`ledSetupLook`).
class LedLens extends StatelessWidget {
  const LedLens({
    super.key,
    required this.color,
    this.size = 10,
    this.intensity = 1,
  });

  final LedColor? color;
  final double size;
  final double intensity;

  @override
  Widget build(BuildContext context) {
    final size = this.size;
    final full = color == null ? null : ledDisplayColor(color!);
    // A low duty on the real LED is a dimmer lens: the colour towards the
    // dark lens, the glow fainter — at the brightness the eye sees for that
    // duty (ledPerceivedBrightness), not the duty itself: the breathe's 25 %
    // looked nearly off on screen while the unit's LED is clearly lit.
    final lit = ledPerceivedBrightness(intensity);
    final dark = Color.alphaBlend(
        Colors.black.withValues(alpha: context.isDark ? 0.35 : 0.55),
        context.surfaceColor);
    final led = full == null ? null : Color.lerp(dark, full, lit)!;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // Unlit: a dark lens. Lit: the colour, a hot centre and a glow.
        gradient: led == null
            ? null
            : RadialGradient(
                center: const Alignment(-0.3, -0.3),
                colors: [Color.lerp(led, Colors.white, 0.55 * lit)!, led],
              ),
        color: led == null ? dark : null,
        border: Border.all(
          color: led == null
              ? context.borderColor
              : Color.lerp(led, Colors.white, 0.3)!,
          width: 0.8,
        ),
        boxShadow: led == null
            ? null
            : [
                BoxShadow(
                  color: full!.withValues(alpha: 0.9 * lit),
                  blurRadius: size * 0.9,
                  spreadRadius: size * 0.15,
                ),
              ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    required this.background,
    required this.foreground,
    this.glow,
    this.border,
  });

  final String label;
  final Color background;
  final Color foreground;
  final Color? glow;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
        border: border == null ? null : Border.all(color: border!),
        boxShadow: glow == null
            ? null
            : [BoxShadow(color: glow!.withValues(alpha: 0.4), blurRadius: 6)],
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 7.5,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// The icon of a unit's type (Central / Dispositivo AC / Dispositivo
/// Bateria), the same wherever a type is named: the board, the plug of the
/// AC network a mains unit hangs on, the moon a battery unit sleeps under.
IconData deviceFamilyIcon(SafrProductFamily family) => switch (family) {
      SafrProductFamily.board => Icons.developer_board_rounded,
      SafrProductFamily.node => Icons.electrical_services_rounded,
      SafrProductFamily.leaf => Icons.dark_mode_rounded,
      SafrProductFamily.unknown => Icons.memory_rounded,
    };

/// The mains unit's badge where a sleeping leaf shows its moon: the plug
/// of the AC network (2026-10-29). Same disc, same corner, so every unit
/// on the map says its type at a glance.
class DeviceAcBadge extends StatelessWidget {
  const DeviceAcBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.surfaceColor,
        border: Border.all(color: context.borderColor, width: 0.8),
      ),
      child: FittedBox(
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(
            deviceFamilyIcon(SafrProductFamily.node),
            size: 12,
            color: context.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// The moon of a sleeping leaf with two small "z" beside it. A still
/// picture (2026-11-19): it used to drift and fade, one animation running
/// for ever per sleeping detector — the cause of the web's memory leak and
/// too much trouble for what it said. Nothing here moves.
class DeviceSleepingMoon extends StatelessWidget {
  const DeviceSleepingMoon({
    super.key,
    required this.color,
    required this.zColor,
  });

  final Color color;
  final Color zColor;

  Widget _z(double size, double right, double bottom) => Positioned(
        right: right,
        bottom: bottom,
        child: Text(
          'z',
          style: TextStyle(
            color: zColor,
            fontSize: size,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    // Kept inside its disc (the small badge has room for the moon alone).
    // A rounded-rectangle clip, never ClipOval: a path clip is what leaks
    // on the web.
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.translate(
            offset: const Offset(-1.5, 1.5),
            child: Icon(Icons.dark_mode_rounded, size: 18, color: color),
          ),
          _z(7.5, 7, 24),
          _z(6, 3.5, 30),
        ],
      ),
    );
  }
}
