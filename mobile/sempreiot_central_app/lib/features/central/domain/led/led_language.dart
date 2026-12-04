/// The units' LED language, mirrored on screen: the same colours, the same
/// durations, the same queue as the firmware's pattern engine.
///
/// SOURCE OF TRUTH: firmware/components/ui/siot_ui_led/include/siot_ui_led.h
/// and src/siot_ui_led.c (reference §3.7 row 7.7). Change a number there,
/// change it here.
library;

import 'dart:math' as math;

enum LedColor { red, green, blue, cyan, magenta, yellow, white }

/// `SIOT_LED_TICK_MS` — background traffic (HEARTBEAT, TOPOLOGY, …).
const ledTickMs = 100;

/// `SIOT_LED_MSG_MS` — EVENT / ACK / COMMAND / TIME_SYNC, and the cyan ACK.
const ledMsgMs = 500;

/// `SIOT_LED_READING_MS` — the magenta fade of a measurement that left for
/// the central (`SIOT_LED_MAGENTA_FADE`): dark → full → dark, once.
const ledReadingMs = 1000;

/// `LED_TICK_MS` — the firmware's pattern engine steps every 50 ms; the fade
/// moves in those steps (`fade_duty`).
const ledEngineTickMs = 50;

/// `SLOW_PERIOD_TICKS` × 50 ms / `SLOW_ON_TICKS` × 50 ms — the root's green
/// and the board's magenta: a 250 ms flash every 5 s.
const ledSlowPeriodMs = 5000;
const ledSlowOnMs = 250;

/// `BLINK_HALF_TICKS` × 50 ms — IDENTIFY (blue) and a unit in alarm (red)
/// blink 500 ms on / 500 ms off.
const ledBlinkHalfMs = 500;

/// After a pulse the base resumes in its "off" part (`transient_done`:
/// phase = BLINK_HALF_TICKS), so the next slow flash comes 4.5 s later and
/// the alarm's red blink comes back dark for 500 ms, then lit.
const ledResumePhaseMs = ledBlinkHalfMs;

/// `SIOT_LED_PULSE_QUEUE` — pulses waiting behind the one lit.
const ledPulseQueue = 8;

/// `SIOT_LEAF_WALKTEST_ACK_MS` (siot_leaf_proto.h) — a leaf shows the cyan
/// only if the central's ACK comes within this window of its walk test.
const leafWalkTestAckMs = 3000;

/// `ALARM_RETX_MS` (siot_netcore.c) — a node in alarm re-announces its
/// ALARM this often, and stops the moment it leaves alarm (RESET). A restart does not end an
/// alarm (protocol 3.14): the unit comes back in it and re-announces.
/// The red blink is shown while re-announces keep coming, plus some slack for
/// the trip through the mesh.
const alarmRetxMs = 60000;
const alarmRetxGraceMs = 10000;

/// `BREATHE_PERIOD_TICKS` × 50 ms — WHITE_BREATHE: a triangle wave, dark →
/// [ledBreatheMaxDuty] → dark, over 3 s.
const ledBreathePeriodMs = 3000;

/// `BREATHE_MAX_DUTY` / 255 — the top of the breathe, ≤ 25 %: visible, not
/// glaring.
const ledBreatheMaxDuty = 64 / 255;

/// The steady pattern under the pulses (`pattern_for_state`).
///
/// [redBlink] is `SIOT_LED_RED_ALARM_BLINK`, a unit in alarm: 500 ms on /
/// 500 ms off until its alarm ends (red solid until 2026-11-11).
enum LedBase { off, redBlink, greenFlash, magentaFlash }

/// How bright a duty LOOKS. The real LED's output follows its PWM duty, and
/// the eye reads light on a curve close to a cube root (CIE lightness): the
/// breathe's 25 % duty is a clearly lit LED on the bench, not a quarter-lit
/// one. The on-screen lens (`LedLens`) draws this; [LedLook.intensity] stays
/// the duty, as the firmware has it. 0 stays dark, 1 stays full.
double ledPerceivedBrightness(double duty) {
  final d = duty.clamp(0.0, 1.0);
  return d <= 0 ? 0 : math.pow(d, 1 / 3).toDouble();
}

/// What the LED shows at one instant: a colour, or dark. [intensity] is the
/// duty, 0..1 (1 = full; the breathe never reaches it).
class LedLook {
  const LedLook(this.color, {this.intensity = 1});
  static const dark = LedLook(null, intensity: 0);

  final LedColor? color;
  final double intensity;
  bool get lit => color != null;
}

/// What a unit's LED shows while the phone is on its setup network
/// (`pattern_for_state`). None of this crosses the wire, so the tablet
/// never draws it; the provisioning wizard does, because it knows the
/// state: it is talking to the unit.
enum LedSetupPattern {
  /// `SIOT_STATE_SETUP` — the ONLY white blink: 500 ms on / 500 ms off,
  /// from the moment the unit raises `SIOT-SETUP-<id>` until the code is
  /// stored. `/identify` and `/provision` change nothing on the LED.
  whiteBlink,

  /// `SIOT_STATE_JOINING` / `OFFLINE` — configured, finding the network:
  /// a slow white breathe, never a blink.
  whiteBreathe,
}

/// The LED [ms] into a setup pattern (the unit's phase starts "on", as
/// `pattern_rgb` does: `(phase / BLINK_HALF_TICKS) & 1 == 0`).
LedLook ledSetupLook(LedSetupPattern pattern, int ms) {
  switch (pattern) {
    case LedSetupPattern.whiteBlink:
      return (ms ~/ ledBlinkHalfMs).isEven
          ? const LedLook(LedColor.white)
          : LedLook.dark;
    case LedSetupPattern.whiteBreathe:
      // `breathe_duty`: 0 → max → 0 over the period.
      final t = ms % ledBreathePeriodMs;
      const half = ledBreathePeriodMs / 2;
      final up = t < half ? t : ledBreathePeriodMs - t;
      final duty = up / half * ledBreatheMaxDuty;
      return duty <= 0
          ? LedLook.dark
          : LedLook(LedColor.white, intensity: duty);
  }
}

class _Segment {
  _Segment(this.color, this.start, this.end,
      {this.blink = false, this.fade = false});
  final LedColor color;
  final DateTime start;
  DateTime end;
  final bool blink;

  /// `fade_duty`: a triangle over the whole segment, never fully dark.
  final bool fade;
  int get ms => end.difference(start).inMilliseconds;
}

/// One unit's LED: the base pattern plus the transients (pulses, IDENTIFY)
/// laid out on a timeline, exactly as `siot_ui_led_pulse` / `_set` queue
/// them. Pure: every call takes the time, so it is testable.
class LedTimeline {
  LedTimeline(DateTime now) : _baseEpoch = now;

  final _segments = <_Segment>[];
  DateTime? _identifyUntil;

  /// Origin of the slow flash and of the alarm blink; moved to the end of
  /// every transient.
  DateTime _baseEpoch;

  void _prune(DateTime now) {
    while (_segments.isNotEmpty && !_segments.first.end.isAfter(now)) {
      _baseEpoch = _segments.first.end
          .subtract(const Duration(milliseconds: ledResumePhaseMs));
      _segments.removeAt(0);
    }
    if (_identifyUntil != null && !_identifyUntil!.isAfter(now)) {
      _identifyUntil = null;
    }
  }

  /// `siot_ui_led_pulse`: behind whatever is lit; dropped while IDENTIFY
  /// runs or when the queue is full; `fold` merges a tick into an identical
  /// one still lit or last in line.
  /// [fade]: the pulse rises to full and falls back over its whole length
  /// (`SIOT_LED_MAGENTA_FADE`) instead of staying lit.
  void pulse(LedColor color, int ms, DateTime now,
      {bool fold = false, bool fade = false}) {
    _prune(now);
    if (_identifyUntil != null) return;
    if (_segments.isEmpty) {
      _segments.add(_Segment(color, now, now.add(Duration(milliseconds: ms)),
          fade: fade));
      return;
    }
    final last = _segments.last;
    if (fold && last.color == color && !last.blink && !last.fade) {
      if (_segments.length == 1 &&
          last.end.difference(now).inMilliseconds <= ms) {
        return; // same short pulse still lit
      }
      if (_segments.length > 1 && last.ms == ms) return; // same, last in line
    }
    if (_segments.length - 1 >= ledPulseQueue) return; // queue full
    _segments.add(_Segment(
        color, last.end, last.end.add(Duration(milliseconds: ms)),
        fade: fade));
  }

  /// `SIOT_EVT_IDENTIFY`: blue blink for [seconds], wins over queued pulses
  /// and keeps new ones out while it runs.
  void identify(int seconds, DateTime now) {
    _prune(now);
    _segments
      ..clear()
      ..add(_Segment(LedColor.blue, now, now.add(Duration(seconds: seconds)),
          blink: true));
    _identifyUntil = _segments.first.end;
  }

  /// True while a transient is lit or queued (the screen must animate).
  bool busy(DateTime now) {
    _prune(now);
    return _segments.isNotEmpty;
  }

  LedLook look(LedBase base, DateTime now) {
    _prune(now);
    if (_segments.isNotEmpty) {
      final s = _segments.first;
      if (s.start.isAfter(now)) return _base(base, now);
      final into = now.difference(s.start).inMilliseconds;
      if (s.fade) {
        // `fade_duty`: 1/half … half/half, half/half … 1/half of full.
        final ticks = s.ms ~/ ledEngineTickMs;
        final half = ticks ~/ 2;
        final t = (into ~/ ledEngineTickMs).clamp(0, ticks - 1);
        final up = t < half ? t + 1 : ticks - t;
        return LedLook(s.color, intensity: up / half);
      }
      if (!s.blink) return LedLook(s.color);
      return (into ~/ ledBlinkHalfMs).isEven ? LedLook(s.color) : LedLook.dark;
    }
    return _base(base, now);
  }

  LedLook _base(LedBase base, DateTime now) {
    final phaseMs = now.difference(_baseEpoch).inMilliseconds;
    final flashOn = phaseMs % ledSlowPeriodMs < ledSlowOnMs;
    // `pattern_to_rgb`: on = (phase / BLINK_HALF_TICKS) & 1 == 0.
    final blinkOn = (phaseMs ~/ ledBlinkHalfMs).isEven;
    return switch (base) {
      LedBase.off => LedLook.dark,
      LedBase.redBlink => blinkOn ? const LedLook(LedColor.red) : LedLook.dark,
      LedBase.greenFlash =>
        flashOn ? const LedLook(LedColor.green) : LedLook.dark,
      LedBase.magentaFlash =>
        flashOn ? const LedLook(LedColor.magenta) : LedLook.dark,
    };
  }
}
