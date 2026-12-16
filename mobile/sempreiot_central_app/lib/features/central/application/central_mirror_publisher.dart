import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/mqtt_log.dart';
import '../domain/rules/rule_runs.dart';
import '../domain/safr/safr_v2_payloads.dart';
import '../../iot/domain/entities/mqtt_message_entity.dart';
import 'alarm_latch_provider.dart';
import 'central_iot_provider.dart';
import '../domain/ota/firmware_release.dart';
import 'cause_rules_provider.dart';
import 'central_mirror_codec.dart';
import 'central_mirror_config.dart';
import 'central_mirror_viewer.dart' show asSuggestedRoot;
import 'device_command_provider.dart';
import 'device_labels_provider.dart';
import 'device_led_provider.dart';
import 'device_update_controller.dart';
import 'device_update_history.dart';
import 'device_update_source.dart';
import 'firmware_release_provider.dart';
import 'remote_config.dart';
import 'remote_ota.dart';
import 'panel_provider.dart';
import 'remote_system_test.dart';
import 'root_advisor_provider.dart';
import 'device_update_state.dart';
import 'ota_push_report.dart';
import 'ota_push_state.dart';
import 'rule_live_provider.dart';
import 'safr_traffic_provider.dart';
import 'sensor_limits_provider.dart';
import 'serial_link_provider.dart';
import '../domain/system_test/system_test_run.dart';
import 'system_test_provider.dart';
import 'topology_provider.dart';

/// Publishes one mirror message; false = not sent (MQTT down).
typedef MirrorPublish = bool Function(
  String topic,
  String payload, {
  bool retain,
  int qos,
});

/// A user's phone that has this central open right now.
class MirrorWatcher {
  const MirrorWatcher({
    required this.key,
    required this.since,
    this.sub,
    this.name,
  });

  /// What tells one watcher from another: the user's id, else the name.
  final String key;

  /// The user's id, as the phone reported it (Acessos lists the same id).
  final String? sub;

  /// The account name the user signed in with, as the phone reported it.
  final String? name;

  /// When this phone started watching.
  final DateTime since;
}

/// Who is watching this central right now (CENTRAL mode): empty = nothing
/// of the map is being sent to the cloud. Kept by the mirror publisher.
final mirrorWatchersProvider =
    StateProvider<List<MirrorWatcher>>((_) => const []);

/// The central's side of the mirror (docs/cloud/central-mirror.md): sends
/// the units and the frame movements **only while a user is watching**, and
/// the held alarms always.
///
/// - A phone's `watch` ping opens the stream; it closes when the last phone
///   says `unwatch` (the user left the central), or [watchTimeout] after
///   the last ping of a phone that just vanished. With nobody watching,
///   nothing but the alarm list leaves.
/// - Frames go in batches, one every [pump] (250 ms) that had any, or as
///   soon as a batch holds [maxTicksPerBatch].
/// - The snapshot goes on a `hello`, then when the map changes (at most one
///   a second); what changes on every heartbeat — last seen, dBm — is
///   refreshed every [softRefresh] instead.
/// - The alarm list is retained, so a user who opens the app after an alarm
///   started — even with the central offline by then — still gets it.
/// - The firmware update (the run on "Atualizar dispositivos" and the image
///   on its way to the board) goes on a `hello` and when it changes, looked
///   at once a second; the history only when a phone asks for it.
/// - IDENTIFY is what any watching phone may ask for: the central sends it
///   as its own menu does, and every IDENTIFY blink that starts — asked
///   from a phone or from the tablet — goes to the phones as an event, so
///   their LEDs blink with the unit's.
/// - An Administrador's phone may also ask, on its own topic, for an
///   update, for "Testar tudo" and for TESTAR of one unit (§4.6, §4.9,
///   §4.10); the central checks who asks.
/// - The tables of "Automação" (§4.8) go on a `hello` and when the board
///   sent other ones, on the same topic as the snapshots; a change of them
///   asked by an Administrador's phone goes through the tablet's own saves.
///
/// No timer of its own: the provider calls [pump]. Never in the fire path:
/// a failed publish is dropped, nothing waits for it.
class CentralMirrorPublisher {
  CentralMirrorPublisher({
    required String? Function() identityId,
    required MirrorPublish publish,
    required List<TopologyNode> Function() nodes,
    required String Function() link,
    ({DeviceUpdateRun? run, OtaPushState? push}) Function()? ota,
    Future<List<MirrorOtaHistoryRun>> Function()? otaHistory,
    Future<bool> Function(String mac, int seconds, String by)? identify,
    ({List<FirmwareRelease>? releases, UpdatesAvailable updates}) Function()?
        otaOffer,
    Future<String?> Function(String userIdentityId, MirrorRemoteOta command)?
        remoteOta,
    Future<String?> Function(String userIdentityId, MirrorRemoteTest command)?
        remoteTest,
    MirrorConfig Function()? config,
    Future<MirrorConfigAnswer> Function(
            String userIdentityId, MirrorConfigCommand command)?
        remoteConfig,
    void Function(List<MirrorWatcher> watchers)? onWatchers,
    List<DeviceCommandStatus> Function()? commands,
    DateTime Function()? clock,
  })  : _identityId = identityId,
        _publish = publish,
        _nodes = nodes,
        _link = link,
        _commands = commands,
        _ota = ota,
        _otaHistory = otaHistory,
        _identify = identify,
        _otaOffer = otaOffer,
        _remoteOta = remoteOta,
        _remoteTest = remoteTest,
        _config = config,
        _remoteConfig = remoteConfig,
        _onWatchers = onWatchers,
        _clock = clock ?? DateTime.now;

  static const watchTimeout = Duration(seconds: 75);
  static const snapshotGap = Duration(seconds: 1);
  static const softRefresh = Duration(seconds: 30);
  static const pumpEvery = Duration(milliseconds: 250);

  /// A retained message (`alarm`, `test`) that could not be written — no
  /// identity yet, no session at that instant — is tried again this often
  /// from [pump] until it lands, watched or not. Before 2026-10-31 it waited
  /// for the next change of its state: the end of a test lost that way
  /// left "running" on the broker for hours.
  static const retryEvery = Duration(seconds: 2);

  /// Retained writes to one topic are at least this far apart: the AWS IoT
  /// quota is one per second per topic, and the broker drops the rest
  /// (see [_retainedWriteDue]).
  static const retainedWriteGap = Duration(seconds: 1);

  /// About 70 bytes a tick: 50 stay inside one AWS-billed message (5 KB).
  static const maxTicksPerBatch = 50;

  /// How long a unit blinks on an IDENTIFY asked from a phone — what the
  /// tablet's own menu asks for.
  static const identifySeconds = 10;

  final String? Function() _identityId;
  final MirrorPublish _publish;
  final List<TopologyNode> Function() _nodes;
  final String Function() _link;
  final ({DeviceUpdateRun? run, OtaPushState? push}) Function()? _ota;
  final Future<List<MirrorOtaHistoryRun>> Function()? _otaHistory;

  /// Sends IDENTIFY to a unit and tells whether the root confirmed it; on
  /// a confirmation it starts the blink, which comes back as [onIdentify].
  final Future<bool> Function(String mac, int seconds, String by)? _identify;

  /// The published versions and what the badge counts (Internet updates).
  final ({List<FirmwareRelease>? releases, UpdatesAvailable updates})
      Function()? _otaOffer;

  /// Carries out a phone's `ota_start` / `ota_cancel`: null = done, else
  /// why not (for the phone). The topic already proved who asked.
  final Future<String?> Function(
      String userIdentityId, MirrorRemoteOta command)? _remoteOta;

  /// Carries out a phone's `test_start` / `test_cancel` (§4.9): null = done,
  /// else why not. One test at a time: the handler refuses while one runs.
  final Future<String?> Function(
      String userIdentityId, MirrorRemoteTest command)? _remoteTest;

  /// The tables of "Automação", as the board last sent them.
  final MirrorConfig Function()? _config;

  /// Carries out a phone's change of them (§4.8).
  final Future<MirrorConfigAnswer> Function(
      String userIdentityId, MirrorConfigCommand command)? _remoteConfig;
  final void Function(List<MirrorWatcher> watchers)? _onWatchers;

  /// The tablet's commands on the map right now (device_command_provider):
  /// they ride every snapshot, so a phone that joins mid-test — or asks for
  /// the snapshot again after a lost batch — gets the clocks, the ticks and
  /// the Central's tally, not only what moves from then on. Read when a
  /// snapshot leaves, never listened to here (the steps go as events).
  final List<DeviceCommandStatus> Function()? _commands;
  final DateTime Function() _clock;

  /// Per phone: who it is and when it last pinged.
  final _watchers = <String, ({MirrorWatcher who, DateTime lastPing})>{};
  bool _helloPending = false;
  bool _mapChanged = false;
  bool _softDirty = false;
  String? _lastSignature;
  DateTime? _lastSnapshotAt;
  int _stateSeq = 0;

  final _batch = <MirrorTick>[];
  final _events = <MirrorEvent>[];
  final _identifying = <String>{};
  DateTime? _batchStart;
  int _framesSeq = 0;

  String? _alarmSignature;
  List<MirrorAlarm> _alarms = const [];
  MirrorPanel? _panel;
  String? _testsSignature;
  SystemTestRun? _testRunning;
  List<SystemTestRun> _testsRecent = const [];

  /// A retained message that still has to be written (see [retryEvery]
  /// and [retainedWriteGap]).
  bool _alarmsDirty = false;
  bool _testsDirty = false;
  DateTime? _retryAt;

  /// When each retained topic was last written.
  final _retainedAt = <String, DateTime>{};

  bool _otaHelloPending = false;
  String? _lastOtaBody;
  DateTime? _lastOtaLookAt;
  int _otaSeq = 0;
  bool _sendingHistory = false;

  bool _configHelloPending = false;
  MirrorConfig? _lastConfig;
  String? _lastConfigBody;
  DateTime? _lastConfigLookAt;

  bool _alive(DateTime lastPing) =>
      _clock().difference(lastPing) < watchTimeout;

  /// A user has this central open right now.
  bool get watched => _watchers.values.any((w) => _alive(w.lastPing));

  /// The phones watching right now, the first to arrive first.
  List<MirrorWatcher> get watchers => [
        for (final w in _watchers.values)
          if (_alive(w.lastPing)) w.who,
      ]..sort((a, b) => a.since.compareTo(b.since));

  /// A message on the central's command topic.
  void onCommand(String payload) {
    if (isMirrorOtaHistoryRequest(payload)) {
      _sendOtaHistory();
      return;
    }
    final left = decodeMirrorUnwatch(payload);
    if (left != null) {
      if (_watchers.remove(left.sub ?? left.name ?? '?') != null) {
        _onWatchers?.call(watchers);
        if (!watched) {
          MqttLog.event('mirror: nobody watching — stream stopped',
              tag: 'Central');
        }
      }
      return;
    }
    final identify = decodeMirrorIdentify(payload);
    if (identify != null) {
      _identifyFor(identify.mac, identify.name ?? identify.sub ?? '?');
      return;
    }
    final ping = decodeMirrorWatch(payload);
    if (ping == null) return;
    final opening = !watched;
    final now = _clock();
    final key = ping.sub ?? ping.name ?? '?';
    final known = _watchers[key];
    final arriving = known == null || !_alive(known.lastPing);
    _watchers[key] = (
      who: MirrorWatcher(
        key: key,
        sub: ping.sub,
        name: ping.name ?? known?.who.name,
        since: arriving ? now : known.who.since,
      ),
      lastPing: now,
    );
    if (ping.hello || opening) {
      _helloPending = true;
      _otaHelloPending = true;
      _configHelloPending = true;
    }
    if (opening) MqttLog.event('mirror: a user is watching', tag: 'Central');
    if (arriving) _onWatchers?.call(watchers);
  }

  /// A message on a user's own command topic (`{id}/cmd/<user's Identity
  /// ID>`): AWS lets only that user publish there, so [userIdentityId] is
  /// who asked. Today: an Internet update or cancelling it
  /// (docs/ota/ota-internet-plan.md §5.4), "Testar tudo" or cancelling it,
  /// and TESTAR of one unit (docs/cloud/central-mirror.md §4.9, §4.10).
  void onUserCommand(String userIdentityId, String payload) {
    final test = decodeMirrorRemoteTest(payload);
    if (test != null) {
      _userTest(userIdentityId, test);
      return;
    }
    final change = decodeMirrorConfigCommand(payload);
    if (change != null) {
      _userConfig(userIdentityId, change);
      return;
    }
    final command = decodeMirrorRemoteOta(payload);
    final handle = _remoteOta;
    if (command == null || handle == null) return;
    // Heard: the phone now waits for the outcome, which may take a download.
    _answer(
        MirrorEventKind.otaAnswer, command.id, MirrorOtaAnswer.working, null);
    unawaited(() async {
      String? refused;
      try {
        refused = await handle(userIdentityId, command);
      } catch (e) {
        refused = 'A central não conseguiu: $e';
      }
      _answer(
          MirrorEventKind.otaAnswer,
          command.id,
          refused == null ? MirrorOtaAnswer.started : MirrorOtaAnswer.refused,
          refused);
      // The run (or its end) goes out at once, not at the next look.
      _otaHelloPending = true;
    }());
  }

  /// A phone's "Testar tudo" / "Cancelar teste" (§4.9), or its "Testar" of
  /// one unit (§4.10). The test starts or is refused within seconds (one
  /// at a time; the board takes the command or does not), so there is no
  /// "working": the answer is `started` or `refused` with the reason. The
  /// record of a system test reaches every phone through the retained
  /// `test` message, one unit's steps through the `command` events — as
  /// when the tablet starts them.
  void _userTest(String userIdentityId, MirrorRemoteTest command) {
    final handle = _remoteTest;
    if (handle == null) {
      _answer(MirrorEventKind.testAnswer, command.id, MirrorOtaAnswer.refused,
          'Esta central não aceita testes pela internet.');
      return;
    }
    unawaited(() async {
      String? refused;
      try {
        refused = await handle(userIdentityId, command);
      } catch (e) {
        refused = 'A central não conseguiu: $e';
      }
      _answer(
          MirrorEventKind.testAnswer,
          command.id,
          refused == null ? MirrorOtaAnswer.started : MirrorOtaAnswer.refused,
          refused);
    }());
  }

  /// A phone's change of "Automação" (§4.8). "Working" first: the board may
  /// need its three attempts. `started` = the board took it; the table that
  /// confirms it follows on its own.
  void _userConfig(String userIdentityId, MirrorConfigCommand command) {
    final handle = _remoteConfig;
    if (handle == null) return;
    const kind = MirrorEventKind.configAnswer;
    _answer(kind, command.id, MirrorOtaAnswer.working, null);
    unawaited(() async {
      MirrorConfigAnswer answer;
      try {
        answer = await handle(userIdentityId, command);
      } catch (e) {
        answer = MirrorConfigAnswer.refused('a Central não conseguiu ($e)');
      }
      _answer(
          kind,
          command.id,
          answer.ok
              ? MirrorOtaAnswer.started
              : answer.silent
                  ? MirrorOtaAnswer.boardSilent
                  : MirrorOtaAnswer.refused,
          answer.words);
    }());
  }

  void _answer(String kind, String id, int arg, String? text) {
    if (!watched) return;
    _events.add((kind: kind, mac: id, arg: arg, text: text));
  }

  /// One frame movement on the mesh.
  void onTick(SafrTrafficTick tick) {
    if (!watched) return;
    final now = _clock();
    _batchStart ??= now;
    _batch.add((
      offsetMs: now.difference(_batchStart!).inMilliseconds,
      tick: tick,
    ));
    if (_batch.length >= maxTicksPerBatch) _flushFrames();
  }

  /// The map or the board link changed.
  void onMapChanged() => _mapChanged = true;

  /// An IDENTIFY blink started on [mac] (the tablet's LED engine says so):
  /// the phones' LEDs blink too.
  void onIdentify(String mac, int seconds) {
    if (!watched) return;
    _events.add(
        (kind: MirrorEventKind.identify, mac: mac, arg: seconds, text: null));
  }

  /// A command to a unit moved on (device_command_provider): the phones
  /// show the same checks.
  void onCommandStatus(String mac, int wire, String? by) {
    if (!watched) return;
    _events.add((kind: MirrorEventKind.command, mac: mac, arg: wire, text: by));
  }

  /// A phone asked for IDENTIFY. Only from a phone that is watching, only
  /// for a mains unit the tablet hears, one at a time per unit.
  Future<void> _identifyFor(String mac, String by) async {
    final send = _identify;
    if (send == null || !watched || _identifying.contains(mac)) return;
    // Heard: the phone can now tell a central that does not answer (off
    // line, or a build without this) from a root that does not confirm.
    _events.add(
        (kind: MirrorEventKind.identifySending, mac: mac, arg: 0, text: null));
    final known = _nodes().any((n) => n.mac == mac && n.online && !n.isLeaf);
    if (!known) {
      _events.add(
          (kind: MirrorEventKind.identifyFailed, mac: mac, arg: 0, text: null));
      return;
    }
    _identifying.add(mac);
    var ok = false;
    try {
      ok = await send(mac, identifySeconds, by);
    } catch (e) {
      MqttLog.event('mirror: identify failed: $e', tag: 'Central');
    } finally {
      _identifying.remove(mac);
    }
    if (!ok && watched) {
      _events.add(
          (kind: MirrorEventKind.identifyFailed, mac: mac, arg: 0, text: null));
    }
  }

  /// Every [pumpEvery]: sends what is due.
  void pump() {
    // The retained messages first, watched or not: what is dirty — a write
    // that failed, or one held inside the per-topic gap — goes as soon as
    // it may (see [retainedWriteGap], [retryEvery]).
    if (_alarmsDirty) _publishAlarms(force: false);
    if (_testsDirty) _publishTests(force: false);
    // Phones whose pings stopped: closed, in the background, no signal.
    final before = _watchers.length;
    _watchers.removeWhere((_, w) => !_alive(w.lastPing));
    if (_watchers.length != before) {
      _onWatchers?.call(watchers);
      if (_watchers.isEmpty) {
        MqttLog.event('mirror: nobody watching — stream stopped',
            tag: 'Central');
      }
    }
    if (!watched) {
      _events.clear();
      _batch.clear();
      _batchStart = null;
      _helloPending = false;
      _otaHelloPending = false;
      _configHelloPending = false;
      return;
    }
    _flushFrames();
    _maybeSnapshot();
    _maybeOta();
    _maybeConfig();
  }

  /// The tables of "Automação": looked at once a second, sent when a phone
  /// said hello or when they are not what was last sent.
  void _maybeConfig() {
    final source = _config;
    if (source == null) return;
    final now = _clock();
    final last = _lastConfigLookAt;
    if (last != null && now.difference(last) < snapshotGap) return;
    _lastConfigLookAt = now;

    final config = source();
    if (!_configHelloPending && config.sameAs(_lastConfig)) return;
    final body = encodeMirrorConfig(config);
    if (!_configHelloPending && body == _lastConfigBody) {
      _lastConfig = config;
      return;
    }
    final id = _identityId();
    if (id == null) return;
    if (!_publish(mirrorStateTopic(id), body, retain: false, qos: 1)) return;
    _configHelloPending = false;
    _lastConfig = config;
    _lastConfigBody = body;
  }

  /// The update: looked at once a second, sent when a phone said hello or
  /// when it is not what was last sent.
  void _maybeOta() {
    final source = _ota;
    if (source == null) return;
    final now = _clock();
    final last = _lastOtaLookAt;
    if (last != null && now.difference(last) < snapshotGap) return;
    _lastOtaLookAt = now;

    final ota = source();
    final offer = _otaOffer?.call();
    final body = mirrorOtaBody(ota.run, ota.push,
        releases: offer?.releases,
        updates: offer?.updates ?? UpdatesAvailable.none);
    if (!_otaHelloPending && body == _lastOtaBody) return;
    final id = _identityId();
    if (id == null) return;
    final sent = _publish(
      mirrorOtaTopic(id),
      encodeMirrorOta(
        seq: ++_otaSeq,
        run: ota.run,
        push: ota.push,
        releases: offer?.releases,
        updates: offer?.updates ?? UpdatesAvailable.none,
      ),
      retain: false,
      qos: 1,
    );
    if (!sent) return;
    _otaHelloPending = false;
    _lastOtaBody = body;
  }

  /// A phone asked for the update history.
  Future<void> _sendOtaHistory() async {
    final source = _otaHistory;
    if (source == null || !watched || _sendingHistory) return;
    _sendingHistory = true;
    try {
      final runs = await source();
      final id = _identityId();
      if (id == null || !watched) return;
      _publish(
        mirrorOtaHistoryTopic(id),
        encodeMirrorOtaHistory(runs),
        retain: false,
        qos: 1,
      );
    } catch (e) {
      MqttLog.event('mirror: update history not sent: $e', tag: 'Central');
    } finally {
      _sendingHistory = false;
    }
  }

  void _flushFrames() {
    if (_batch.isEmpty && _events.isEmpty) return;
    final id = _identityId();
    if (id != null) {
      _publish(
        mirrorFramesTopic(id),
        encodeMirrorFrames(
          seq: ++_framesSeq,
          t0: _batchStart ?? _clock(),
          ticks: _batch,
          events: _events,
        ),
        retain: false,
        // An event is not repeated by the next batch: acknowledged.
        qos: _events.isEmpty ? 0 : 1,
      );
    }
    _batch.clear();
    _events.clear();
    _batchStart = null;
  }

  /// What the snapshot says of the commands: the tablet's own (what a unit
  /// sent is derived from the ticks the phone replays), the broadcast
  /// first so a phone opens the test before it meets the test's units.
  List<MirrorCommand> _commandsInFlight() {
    final all = _commands?.call() ?? const <DeviceCommandStatus>[];
    final own = [
      for (final s in all)
        if (!s.kind.fromUnit) s
    ]..sort((a, b) => (a.mac == safrBroadcastMac ? 0 : 1)
        .compareTo(b.mac == safrBroadcastMac ? 0 : 1));
    return [
      for (final s in own) (mac: s.mac, wire: s.wire, by: s.by, note: s.note),
    ];
  }

  void _maybeSnapshot() {
    final now = _clock();
    final last = _lastSnapshotAt;
    if (last != null && now.difference(last) < snapshotGap) return;

    var due = _helloPending;
    if (_mapChanged) {
      _mapChanged = false;
      if (mirrorStateSignature(_link(), _nodes()) != _lastSignature) {
        due = true;
      } else {
        _softDirty = true;
      }
    }
    if (!due &&
        _softDirty &&
        (last == null || now.difference(last) >= softRefresh)) {
      due = true;
    }
    if (!due) return;

    final id = _identityId();
    if (id == null) return;
    final link = _link();
    final nodes = _nodes();
    final sent = _publish(
      mirrorStateTopic(id),
      encodeMirrorState(
        seq: ++_stateSeq,
        at: now,
        link: link,
        nodes: nodes,
        commands: _commandsInFlight(),
      ),
      retain: false,
      qos: 1,
    );
    if (!sent) return;
    _helloPending = false;
    _softDirty = false;
    _lastSignature = mirrorStateSignature(link, nodes);
    _lastSnapshotAt = now;
  }

  /// The alarms held on the panel changed (or were read for the first
  /// time): published always, watched or not, and retained.
  void onAlarms(List<MirrorAlarm> alarms) {
    _alarms = alarms;
    _publishAlarms(force: false);
  }

  /// Principal's numbers or its last events changed: they travel on the
  /// same retained message as the alarms (one write per second at most,
  /// as every retained topic — [retainedWriteGap]).
  void onPanel(MirrorPanel panel) {
    _panel = panel;
    _publishAlarms(force: false);
  }

  /// A new MQTT session: no phone is known to be watching yet, and the
  /// retained alarm list is written again — it may have changed while the
  /// central was offline.
  void onConnected() {
    _retryAt = null; // a new session: nothing to back off from
    if (_watchers.isNotEmpty) {
      _watchers.clear();
      _onWatchers?.call(const []);
    }
    _publishAlarms(force: true);
    _publishTests(force: true);
  }

  /// The system test running now, or the last ones, changed: the retained
  /// `test` message is written again (with nobody watching too — a phone
  /// opened or reloaded in the middle of a test reads it on subscribing).
  void onSystemTests(SystemTestRun? running, List<SystemTestRun> recent) {
    _testRunning = running;
    _testsRecent = recent;
    _publishTests(force: false);
  }

  /// A retained write to [topic] may go now. The broker takes **one
  /// retained publish per second per topic** (an AWS IoT quota, not
  /// adjustable) and silently drops the rest: the end of a test, written a
  /// millisecond after its last tally, was dropped that way and "running"
  /// stayed on the broker (2026-10-31). Inside the gap the message stays
  /// dirty and [pump] writes the latest state once the second has passed —
  /// fewer billed messages (one per second at most, never one the broker
  /// throws away), and the end never lost.
  bool _retainedWriteDue(String topic) {
    final last = _retainedAt[topic];
    return last == null || _clock().difference(last) >= retainedWriteGap;
  }

  /// One retained write; false = not written (no session at this instant,
  /// or inside [retryEvery] after such a failure): the caller stays dirty.
  bool _retainedWrite(String topic, String payload) {
    final now = _clock();
    final retryAt = _retryAt;
    if (retryAt != null && now.isBefore(retryAt)) return false;
    final sent = _publish(topic, payload, retain: true, qos: 1);
    if (sent) {
      _retainedAt[topic] = now;
    } else {
      _retryAt = now.add(retryEvery);
    }
    return sent;
  }

  void _publishTests({required bool force}) {
    final signature = mirrorTestsSignature(_testRunning, _testsRecent);
    if (!force && !_testsDirty && signature == _testsSignature) return;
    final id = _identityId();
    if (id == null || !_retainedWriteDue(mirrorTestTopic(id))) {
      _testsDirty =
          true; // no identity yet, or inside the gap: [pump] writes it
      return;
    }
    final sent = _retainedWrite(
      mirrorTestTopic(id),
      encodeMirrorTests(
          at: _clock(), running: _testRunning, recent: _testsRecent),
    );
    _testsDirty = !sent;
    if (sent) _testsSignature = signature;
  }

  void _publishAlarms({required bool force}) {
    final signature = mirrorAlarmsSignature(_alarms, _panel);
    if (!force && !_alarmsDirty && signature == _alarmSignature) return;
    final id = _identityId();
    if (id == null || !_retainedWriteDue(mirrorAlarmTopic(id))) {
      _alarmsDirty = true;
      return;
    }
    final sent = _retainedWrite(
      mirrorAlarmTopic(id),
      encodeMirrorAlarms(at: _clock(), alarms: _alarms, panel: _panel),
    );
    _alarmsDirty = !sent;
    if (sent) _alarmSignature = signature;
  }
}

MirrorAlarm _alarmOf(MeshDevice d, LabelIndex labels) => MirrorAlarm(
      mac: d.mac,
      name: d.name,
      zone: labels.name(SafrLabelKind.zone, d.zoneId),
      since: d.alarmLatchedAt,
      address: labels.name(SafrLabelKind.address, d.addressId),
      productCode: d.productCode,
      leaf: d.role == SafrNodeRole.leaf.wire,
      code: d.alarmCode,
      tempTenths: d.alarmTempTenths,
    );

/// Central mode only: runs [CentralMirrorPublisher] on the tablet's live
/// providers. Must stay watched while the app runs (MainScreen watches it).
final centralMirrorPublisherProvider = Provider<void>((ref) {
  if (!AppConfig.isCentral) return;

  // The last RULE_EVENTs, read from the history only while a user watches.
  StreamSubscription<List<RuleRun>>? runsSub;
  var runs = const <RuleRun>[];

  final publisher = CentralMirrorPublisher(
    identityId: () => ref.read(centralMqttRepositoryProvider).identityId,
    publish: (topic, payload, {retain = false, qos = 1}) {
      final repo = ref.read(centralMqttRepositoryProvider);
      if (!repo.isConnected) return false;
      try {
        repo.publish(topic, payload, retain: retain, qos: qos);
        return true;
      } catch (e) {
        MqttLog.event('mirror publish failed: $e', tag: 'Central');
        return false;
      }
    },
    // The unit the central suggests as the root is marked on the snapshot:
    // a phone shows the same suggestion, never one of its own.
    nodes: () {
      final nodes = ref.read(topologyProvider);
      final advice = ref.read(rootAdvisorProvider);
      if (advice == null) return nodes;
      return [
        for (final n in nodes) n.mac == advice.mac ? asSuggestedRoot(n) : n,
      ];
    },
    link: () => ref.read(serialLinkProvider).name,
    commands: () => ref.read(deviceCommandProvider).values.toList(),
    // Read once a second while a user is watching, never listened to: with
    // nobody watching the mirror does not touch the update's providers.
    ota: () => (
      run: ref.read(deviceUpdateProvider),
      push: ref.read(otaPushViewProvider),
    ),
    otaHistory: () => ref.read(deviceUpdateHistoryProvider).recent(limit: 20),
    // What is published, and what the badge counts: the phone shows both.
    otaOffer: () {
      final releases = ref.read(firmwareReleasesProvider);
      return (
        releases: releases.known ? releases.releases : null,
        updates: ref.read(updatesAvailableProvider),
      );
    },
    remoteOta: (user, command) =>
        ref.read(remoteOtaProvider).handle(user, command),
    remoteTest: (user, command) =>
        ref.read(remoteSystemTestProvider).handle(user, command),
    config: () => MirrorConfig(
      labels: ref.read(labelIndexProvider),
      rules: ref.read(ruleTableProvider),
      actions: ref.read(actionTableProvider),
      limits: ref.read(limitTableProvider),
      runs: runs,
    ),
    remoteConfig: (user, command) =>
        ref.read(remoteConfigProvider).handle(user, command),
    // The same path as the tablet's own popover (device_menu.dart): the
    // command goes down; the blink starts only on the unit's own ACK. The
    // answer here is the board's (it took the command); "identify_failed"
    // when it did not — the unit's silence reaches the phones as the
    // command's own red step.
    identify: (mac, seconds, by) async {
      final ok = await ref
          .read(deviceCommandProvider.notifier)
          .run(mac, DeviceCommandKind.identify, by: by);
      try {
        await ref.read(appDatabaseProvider).addAudit(
          'remote',
          'identify',
          {'mac': mac, 'by': by, 'ok': ok},
        );
      } catch (_) {
        // The audit line is evidence, not state.
      }
      return ok;
    },
    onWatchers: (watchers) {
      ref.read(mirrorWatchersProvider.notifier).state = watchers;
      if (watchers.isEmpty) {
        runsSub?.cancel();
        runsSub = null;
      } else {
        runsSub ??= watchRuleRuns(ref.read(appDatabaseProvider)).listen((all) {
          final next = all.take(mirrorConfigRuns).toList();
          // Any other event rewrites the history too: the same reports are
          // not news.
          if (next.length != runs.length ||
              next.firstOrNull?.id != runs.firstOrNull?.id) {
            runs = next;
          }
        });
      }
    },
  );

  // The notifier's own stream, not the StreamProvider over it: two equal
  // pings in a row must both arrive.
  final commands = ref
      .watch(centralIotConnectionProvider.notifier)
      .messages
      .listen((MqttMessageEntity msg) {
    final id = ref.read(centralMqttRepositoryProvider).identityId;
    if (id == null) return;
    if (msg.topic == mirrorCommandTopic(id)) {
      publisher.onCommand(msg.payload);
      return;
    }
    final user = mirrorCommandUser(id, msg.topic);
    if (user != null) publisher.onUserCommand(user, msg.payload);
  });
  final traffic = ref.read(safrTrafficProvider).stream.listen(publisher.onTick);
  // read, not watch: the engine notifies on every frame, and on the tablet
  // it is the same engine for as long as the app runs.
  final identifies = ref
      .read(deviceLedProvider)
      .identifies
      .listen((i) => publisher.onIdentify(i.mac, i.seconds));

  ref.listen<Map<String, DeviceCommandStatus>>(deviceCommandProvider,
      (prev, next) {
    for (final s in next.values) {
      // What a unit sent is derived from the ticks the phone replays; only
      // the tablet's commands need telling.
      if (!s.kind.fromUnit && !identical(prev?[s.mac], s)) {
        publisher.onCommandStatus(s.mac, s.wire, s.by);
      }
    }
  });
  ref.listen(topologyProvider, (_, __) => publisher.onMapChanged());
  ref.listen(serialLinkProvider, (_, __) => publisher.onMapChanged());
  ref.listen<SystemTestsState>(systemTestControllerProvider, (_, next) {
    publisher.onSystemTests(next.running, next.recent);
  }, fireImmediately: true);
  ref.listen(latchedAlarmsProvider, (_, next) {
    final latched = next.valueOrNull;
    if (latched != null) {
      final labels = ref.read(labelIndexProvider);
      publisher.onAlarms([for (final d in latched) _alarmOf(d, labels)]);
    }
  }, fireImmediately: true);
  ref.listen<MirrorPanel?>(localMirrorPanelProvider, (_, next) {
    if (next != null) publisher.onPanel(next);
  }, fireImmediately: true);
  ref.listen(centralIotConnectionProvider, (prev, next) {
    if (next.valueOrNull == true && prev?.valueOrNull != true) {
      publisher.onConnected();
    }
  }, fireImmediately: true);

  final pump = Timer.periodic(
    CentralMirrorPublisher.pumpEvery,
    (_) => publisher.pump(),
  );

  ref.onDispose(() {
    pump.cancel();
    commands.cancel();
    traffic.cancel();
    identifies.cancel();
    runsSub?.cancel();
  });
});
