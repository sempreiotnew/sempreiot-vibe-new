import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/mqtt_log.dart';
import '../../auth/application/auth_provider.dart';
import '../../iot/application/iot_provider.dart';
import '../../iot/application/presence_provider.dart';
import '../../iot/domain/entities/mqtt_message_entity.dart';
import '../../iot/domain/repositories/i_iot_mqtt_repository.dart';
import '../domain/ota/firmware_release.dart';
import '../domain/safr/safr_product.dart';
import 'central_mirror_codec.dart';
import 'central_mirror_config.dart';
import 'device_command_provider.dart';
import 'device_led_provider.dart';
import 'device_update_state.dart';
import 'ota_push_state.dart';
import 'safr_traffic_provider.dart';
import 'topology_provider.dart';

/// USER mode: the central whose screens are open (its identity id), or null.
/// While it is set, the Rede and Dispositivos screens draw that central from
/// the mirror instead of a board on this device's USB port — and are view
/// only (docs/cloud/central-mirror.md §5).
final viewedCentralProvider = StateProvider<String?>((_) => null);

/// True on a phone looking at a central through the mirror: nothing can be
/// commanded from here, so every action that sends a frame or edits the
/// central's registry is hidden.
final mirrorViewOnlyProvider =
    Provider<bool>((ref) => ref.watch(viewedCentralProvider) != null);

/// What became of an Identificar asked from the phone.
enum MirrorIdentifyOutcome {
  /// The root confirmed: the unit is blinking.
  confirmed,

  /// The central sent it and the root did not confirm (or the central
  /// refused: a unit without communication).
  notConfirmed,

  /// The central never said it heard the request: it is offline, or its
  /// app is a build that does not know the request.
  noAnswer,
}

/// What the phone knows of the viewed central.
class CentralMirrorView {
  const CentralMirrorView({
    this.nodes = const [],
    this.link = 'disconnected',
    this.snapshotAt,
    this.centralOnline = false,
    this.connected = false,
    this.run,
    this.push = const OtaPushState(),
    this.otaHistory = const [],
    this.releases,
    this.updates = UpdatesAvailable.none,
    this.config,
  });

  /// The units of the last snapshot, their last-seen time kept moving by
  /// the frames that arrived since.
  final List<TopologyNode> nodes;

  /// The central's board link (`SerialLinkStatus` name).
  final String link;

  /// When the central took the last snapshot; null = none arrived yet.
  final DateTime? snapshotAt;

  /// The central's presence (its retained `will`).
  final bool centralOnline;

  /// This phone's own MQTT session is up.
  final bool connected;

  /// The firmware update on the tablet's "Atualizar dispositivos": running,
  /// or ended and not dismissed there. Null = none.
  final DeviceUpdateRun? run;

  /// The image on its way from the tablet to the board (idle = none).
  final OtaPushState push;

  /// The updates kept on the tablet, newest first — as of the last time
  /// this phone asked ([CentralMirrorViewer.requestOtaHistory]).
  final List<MirrorOtaHistoryRun> otaHistory;

  /// The versions the central may install from the Internet, newest first;
  /// null = the central has not said (no catalog heard, or an older app).
  final List<FirmwareRelease>? releases;

  /// What the central's badge counts.
  final UpdatesAvailable updates;

  /// The tables of "Automação" as the central's board confirmed them; null
  /// = the central has not sent them (or runs an app that does not).
  final MirrorConfig? config;

  /// A snapshot arrived, the central is online and so is this phone: the
  /// picture is live.
  bool get live => snapshotAt != null && centralOnline && connected;

  /// The viewed central's board link is up.
  bool get linkUp => live && link == 'connected';

  CentralMirrorView copyWith({
    List<TopologyNode>? nodes,
    String? link,
    DateTime? snapshotAt,
    bool? centralOnline,
    bool? connected,
    Object? run = _keep,
    OtaPushState? push,
    List<MirrorOtaHistoryRun>? otaHistory,
    Object? releases = _keep,
    UpdatesAvailable? updates,
    MirrorConfig? config,
  }) =>
      CentralMirrorView(
        nodes: nodes ?? this.nodes,
        link: link ?? this.link,
        snapshotAt: snapshotAt ?? this.snapshotAt,
        centralOnline: centralOnline ?? this.centralOnline,
        connected: connected ?? this.connected,
        run: identical(run, _keep) ? this.run : run as DeviceUpdateRun?,
        push: push ?? this.push,
        otaHistory: otaHistory ?? this.otaHistory,
        releases: identical(releases, _keep)
            ? this.releases
            : releases as List<FirmwareRelease>?,
        updates: updates ?? this.updates,
        config: config ?? this.config,
      );
}

const _keep = Object();

/// An Identificar this phone asked for: its outcome, and the timer that
/// ends the wait.
class _IdentifyAsked {
  final done = Completer<MirrorIdentifyOutcome>();
  Timer? timer;
}

/// An Internet update (or its cancel) this phone asked for: null when the
/// central did it, otherwise why not.
class _OtaAsked {
  final done = Completer<String?>();
  Timer? timer;
}

/// A change of "Automação" this phone asked for.
class _ConfigAsked {
  final done = Completer<MirrorConfigAnswer>();
  Timer? timer;
}

/// The phone's side of the mirror: tells the central it is watching, takes
/// its snapshots and replays its frame movements into the app's own traffic
/// bus — so the LED engine and the packets on the map run unchanged.
///
/// Pings every [pingEvery] while the central is open and the app is in the
/// foreground; the central stops streaming by itself when the pings stop.
class CentralMirrorViewer extends StateNotifier<CentralMirrorView> {
  CentralMirrorViewer({
    required this.centralId,
    required IIotMqttRepository repo,
    required SafrTrafficBus traffic,
    String? Function()? accountName,
    void Function(String mac, int seconds)? onIdentify,
    void Function(String mac, int wire, String? by, {String? note})? onCommand,
    DateTime Function()? clock,
  })  : _repo = repo,
        _onCommand = onCommand,
        _traffic = traffic,
        _accountName = accountName,
        _onIdentify = onIdentify,
        _clock = clock ?? DateTime.now,
        super(const CentralMirrorView());

  static const pingEvery = Duration(seconds: 30);

  /// A lost batch asks for the snapshot again, but not more often than this.
  static const helloGap = Duration(seconds: 5);

  final String? centralId;
  final IIotMqttRepository _repo;
  final SafrTrafficBus _traffic;

  /// The name the user signed in with: the tablet shows who is watching.
  final String? Function()? _accountName;

  /// An IDENTIFY blink started on the central: this phone's LED engine
  /// starts the same blink.
  final void Function(String mac, int seconds)? _onIdentify;

  /// A command to a unit moved on, on the central (Identificar, Testar …):
  /// this phone's map shows the same checks. Also every command a snapshot
  /// carries, so a phone joining mid-test gets the whole picture.
  final void Function(String mac, int wire, String? by, {String? note})?
      _onCommand;
  final DateTime Function() _clock;

  /// How long a phone waits for the central to say it heard an Identificar
  /// (it answers within a batch, a quarter of a second, plus the cloud).
  static const identifyAnswerTimeout = Duration(seconds: 6);

  /// How long it then waits for the outcome (the central itself retries
  /// the command for a few seconds).
  static const identifyTimeout = Duration(seconds: 15);

  /// Unit → the IDENTIFY this phone asked for and still waits on.
  final _identifyAsked = <String, _IdentifyAsked>{};

  /// How long a phone waits for the central to say it heard an update
  /// request, and then for the update to start (the central may have to
  /// download the images first).
  static const otaAnswerTimeout = Duration(seconds: 8);
  static const otaStartTimeout = Duration(minutes: 3);

  /// Request id → the update request this phone waits on.
  final _otaAsked = <String, _OtaAsked>{};
  int _otaRequests = 0;

  /// Request id → the change of "Automação" this phone waits on. Once the
  /// central says it heard it, its board has three attempts to answer.
  final _configAsked = <String, _ConfigAsked>{};
  static const configTimeout = Duration(seconds: 25);

  /// The account name, as last read: [dispose] must not ask for it again
  /// (the provider behind it is gone by then).
  String? _name;

  String? _who() {
    try {
      return _name = _accountName?.call() ?? _name;
    } catch (_) {
      return _name;
    }
  }

  StreamSubscription<MqttMessageEntity>? _stateSub;
  StreamSubscription<MqttMessageEntity>? _framesSub;
  StreamSubscription<MqttMessageEntity>? _otaSub;
  StreamSubscription<MqttMessageEntity>? _otaHistorySub;
  Timer? _pingTimer;
  final _replay = <Timer>{};
  bool _connected = false;
  bool _foreground = true;
  int? _framesSeq;
  DateTime? _lastHelloAt;

  /// The user's MQTT session is up (again): subscribe and say hello.
  void onConnected() {
    final id = centralId;
    if (id == null || !mounted) return;
    _connected = true;
    _cancelSubs();
    try {
      _stateSub = _repo
          .subscribe(mirrorStateTopic(id))
          .listen((m) => _onState(m.payload), onError: (_) {});
      _framesSub = _repo
          .subscribe(mirrorFramesTopic(id))
          .listen((m) => _onFrames(m.payload), onError: (_) {});
      _otaSub = _repo
          .subscribe(mirrorOtaTopic(id))
          .listen((m) => _onOta(m.payload), onError: (_) {});
      _otaHistorySub = _repo
          .subscribe(mirrorOtaHistoryTopic(id))
          .listen((m) => _onOtaHistory(m.payload), onError: (_) {});
    } catch (_) {
      // Dropped between the notice and the subscribe: the next one retries.
      _connected = false;
      return;
    }
    _framesSeq = null;
    state = state.copyWith(connected: true);
    _startPinging();
  }

  /// The user's MQTT session dropped: the picture stops being fed.
  void onDisconnected() {
    _connected = false;
    _pingTimer?.cancel();
    _pingTimer = null;
    _cancelSubs();
    if (mounted && state.connected) state = state.copyWith(connected: false);
  }

  /// The central's presence changed. Back online = a new session on its
  /// side, which knows of no watcher: say hello at once.
  void setCentralOnline(bool online) {
    if (!mounted || online == state.centralOnline) return;
    state = state.copyWith(centralOnline: online);
    if (online) _ping(hello: true);
  }

  /// In the background nobody is looking: stop pinging, the central stops
  /// streaming after its timeout. Back in front: hello.
  void setForeground(bool foreground) {
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) {
      _startPinging();
    } else {
      _pingTimer?.cancel();
      _pingTimer = null;
      _unwatch();
    }
  }

  /// Tells the central this phone is not looking any more, so it stops
  /// streaming now instead of at its timeout.
  void _unwatch() {
    final id = centralId;
    if (id == null || !_connected || !_repo.isConnected) return;
    try {
      _repo.publish(
        mirrorCommandTopic(id),
        encodeMirrorUnwatch(sub: _repo.userId, name: _who()),
      );
    } catch (e) {
      MqttLog.event('mirror unwatch failed: $e');
    }
  }

  void _startPinging() {
    _pingTimer?.cancel();
    _pingTimer = null;
    if (!_connected || !_foreground) return;
    _ping(hello: true);
    _pingTimer = Timer.periodic(pingEvery, (_) => _ping());
  }

  void _ping({bool hello = false}) {
    final id = centralId;
    if (id == null || !_connected || !_foreground || !_repo.isConnected) {
      return;
    }
    if (hello) _lastHelloAt = _clock();
    try {
      _repo.publish(
        mirrorCommandTopic(id),
        encodeMirrorWatch(hello: hello, sub: _repo.userId, name: _who()),
      );
    } catch (e) {
      MqttLog.event('mirror ping failed: $e');
    }
  }

  void _onState(String payload) {
    if (!mounted) return;
    final snapshot = decodeMirrorState(payload);
    if (snapshot == null) {
      // The other message of this topic: the tables of "Automação".
      final config = decodeMirrorConfig(payload);
      if (config != null) state = state.copyWith(config: config);
      return;
    }
    state = state.copyWith(
      nodes: snapshot.nodes,
      link: snapshot.link,
      snapshotAt: snapshot.at,
    );
    // The commands on the map at that moment, the broadcast first (the
    // central orders them so; a step this phone already passed is ignored
    // by the tracker, so a snapshot older than the events never goes
    // back).
    for (final c in snapshot.commands) {
      _onCommand?.call(c.mac, c.wire, c.by, note: c.note);
    }
  }

  void _onOta(String payload) {
    final ota = decodeMirrorOta(payload);
    if (ota == null || !mounted) return;
    final ended = state.run?.running == true && ota.run?.running != true;
    state = state.copyWith(
      run: ota.run,
      push: ota.push ?? const OtaPushState(),
      releases: ota.releases,
      updates: ota.updates,
    );
    // An update just ended: the history has a new line.
    if (ended && state.otaHistory.isNotEmpty) requestOtaHistory();
  }

  void _onOtaHistory(String payload) {
    final runs = decodeMirrorOtaHistory(payload);
    if (runs == null || !mounted) return;
    state = state.copyWith(otaHistory: runs);
  }

  /// Asks the central for the updates it keeps (the phone's "Atualizar
  /// dispositivos" does, when it opens).
  void requestOtaHistory() {
    final id = centralId;
    if (id == null || !_connected || !_repo.isConnected) return;
    try {
      _repo.publish(mirrorCommandTopic(id), encodeMirrorOtaHistoryRequest());
    } catch (e) {
      MqttLog.event('mirror history request failed: $e');
    }
  }

  /// Asks the central to make [mac] blink (IDENTIFY). Confirmed once the
  /// central says the root confirmed it — the unit and its LED on screen
  /// blink then.
  Future<MirrorIdentifyOutcome> sendIdentify(String mac) {
    final id = centralId;
    if (id == null || !_connected || !_repo.isConnected) {
      return Future.value(MirrorIdentifyOutcome.noAnswer);
    }
    final waiting = _identifyAsked[mac];
    if (waiting != null) return waiting.done.future;
    try {
      _repo.publish(
        mirrorCommandTopic(id),
        encodeMirrorIdentify(mac, sub: _repo.userId, name: _who()),
      );
    } catch (e) {
      MqttLog.event('mirror identify failed: $e');
      return Future.value(MirrorIdentifyOutcome.noAnswer);
    }
    final asked = _IdentifyAsked();
    _identifyAsked[mac] = asked;
    asked.timer = Timer(identifyAnswerTimeout,
        () => _identifyDone(mac, MirrorIdentifyOutcome.noAnswer));
    return asked.done.future;
  }

  /// Asks the central for an Internet update: "Atualizar tudo" ([all]), or
  /// [family] at [version] on [units]. Null when it started; otherwise why
  /// not. The central checks who asks (the topic) and that the version is
  /// published (docs/ota/ota-internet-plan.md §5.4).
  Future<String?> sendOtaStart({
    bool all = false,
    SafrProductFamily? family,
    String? version,
    List<String> units = const [],
  }) =>
      _sendOta((id) => encodeMirrorOtaStart(
            id: id,
            all: all,
            family: family,
            version: version,
            units: units,
            name: _who(),
          ));

  /// Asks the central to cancel the update that runs.
  Future<String?> sendOtaCancel() =>
      _sendOta((id) => encodeMirrorOtaCancel(id: id, name: _who()));

  /// Asks the central to start "Testar tudo" (§4.9). Null when it started;
  /// otherwise why not — "já há um teste em andamento" when one runs,
  /// whoever started it: one test at a time. The run itself then arrives
  /// as the retained `test` record, as when the tablet starts it.
  Future<String?> sendTestStart() =>
      _sendOta((id) => encodeMirrorTestStart(id: id, name: _who()));

  /// Asks the central to cancel the test this phone started.
  Future<String?> sendTestCancel() =>
      _sendOta((id) => encodeMirrorTestCancel(id: id, name: _who()));

  /// Asks the central to send TESTAR to the unit [mac] (§4.10). Null when
  /// the board took it; otherwise why not, as the central worded it. What
  /// follows — the unit's own ACK, its test event — arrives as the
  /// central's `command` events, as when the tablet's own menu sends it.
  Future<String?> sendUnitTest(String mac) =>
      _sendOta((id) => encodeMirrorUnitTest(id: id, mac: mac, name: _who()));

  /// Asks the central to restart the unit [mac] — its board, a mains unit
  /// or a battery unit (§4.11). Null when the board took it; otherwise why
  /// not. The unit's own ACK and its return arrive as `command` events.
  Future<String?> sendUnitRestart(String mac) =>
      _sendOta((id) => encodeMirrorUnitRestart(id: id, mac: mac, name: _who()));

  /// Asks the central to make the unit [mac] the root — the one it
  /// suggests (§4.12). Null when the board took it; otherwise why not.
  Future<String?> sendRootTake(String mac) =>
      _sendOta((id) => encodeMirrorRootTake(id: id, mac: mac, name: _who()));

  /// One request on this phone's own command topic, answered by an
  /// `ota_answer` / `test_answer` event that carries the same id.
  Future<String?> _sendOta(String Function(String id) payload) {
    final central = centralId;
    final me = _repo.identityId;
    if (central == null || me == null || !_connected || !_repo.isConnected) {
      return Future.value('Sem conexão com a nuvem.');
    }
    final id = _requestId();
    try {
      _repo.publish(mirrorUserCommandTopic(central, me), payload(id));
    } catch (e) {
      MqttLog.event('mirror ota request failed: $e');
      return Future.value('Não foi possível enviar o pedido.');
    }
    final asked = _OtaAsked();
    _otaAsked[id] = asked;
    asked.timer = Timer(otaAnswerTimeout,
        () => _otaDone(id, 'A central não respondeu. Ela está conectada?'));
    return asked.done.future;
  }

  String _requestId() => '${_clock().millisecondsSinceEpoch.toRadixString(36)}-'
      '${++_otaRequests}';

  /// Asks the central for one change of "Automação" (§4.8): it checks who
  /// asks (the topic), makes the change on its board and answers. Taken is
  /// the board's word; the confirmation is the table that comes back.
  Future<MirrorConfigAnswer> sendConfig(ConfigChange change) {
    final central = centralId;
    final me = _repo.identityId;
    if (central == null || me == null || !_connected || !_repo.isConnected) {
      return Future.value(
          const MirrorConfigAnswer.silent('sem conexão com a nuvem'));
    }
    final id = _requestId();
    try {
      _repo.publish(mirrorUserCommandTopic(central, me),
          encodeMirrorConfigCommand(id: id, change: change, name: _who()));
    } catch (e) {
      MqttLog.event('mirror config request failed: $e');
      return Future.value(
          const MirrorConfigAnswer.silent('não foi possível enviar o pedido'));
    }
    final asked = _ConfigAsked();
    _configAsked[id] = asked;
    asked.timer = Timer(
        otaAnswerTimeout,
        () => _configDone(
            id,
            const MirrorConfigAnswer.silent(
                'a Central não respondeu · ela está conectada?')));
    return asked.done.future;
  }

  void _configDone(String id, MirrorConfigAnswer answer) {
    final asked = _configAsked.remove(id);
    if (asked == null) return;
    asked.timer?.cancel();
    if (!asked.done.isCompleted) asked.done.complete(answer);
    MqttLog.event('mirror config $id: ${answer.words ?? 'ok'}');
  }

  /// Everything the central holds, sent again (a table that did not come).
  void askAgain() => _ping(hello: true);

  void _otaDone(String id, String? refused) {
    final asked = _otaAsked.remove(id);
    if (asked == null) return;
    asked.timer?.cancel();
    if (!asked.done.isCompleted) asked.done.complete(refused);
    MqttLog.event('mirror request $id: ${refused ?? 'ok'}');
  }

  void _identifyDone(String mac, MirrorIdentifyOutcome outcome) {
    final asked = _identifyAsked.remove(mac);
    if (asked == null) return;
    asked.timer?.cancel();
    if (!asked.done.isCompleted) asked.done.complete(outcome);
    MqttLog.event('mirror identify $mac: ${outcome.name}');
  }

  void _onEvent(MirrorEvent event) {
    switch (event.kind) {
      case MirrorEventKind.identifySending:
        // The central heard it: now wait for what the root says.
        final asked = _identifyAsked[event.mac];
        if (asked == null) return;
        asked.timer?.cancel();
        asked.timer = Timer(identifyTimeout,
            () => _identifyDone(event.mac, MirrorIdentifyOutcome.notConfirmed));
      case MirrorEventKind.identify:
        _onIdentify?.call(event.mac, event.arg);
        _identifyDone(event.mac, MirrorIdentifyOutcome.confirmed);
      case MirrorEventKind.identifyFailed:
        _identifyDone(event.mac, MirrorIdentifyOutcome.notConfirmed);
      case MirrorEventKind.command:
        _onCommand?.call(event.mac, event.arg, event.text);
      case MirrorEventKind.configAnswer:
        final asked = _configAsked[event.mac];
        if (asked == null) return;
        switch (event.arg) {
          case MirrorOtaAnswer.working:
            asked.timer?.cancel();
            asked.timer = Timer(
                configTimeout,
                () => _configDone(
                    event.mac,
                    const MirrorConfigAnswer.silent(
                        'a Central não disse se a mudança foi feita · '
                        'confira antes de repetir')));
          case MirrorOtaAnswer.started:
            _configDone(event.mac, const MirrorConfigAnswer.taken());
          case MirrorOtaAnswer.boardSilent:
            _configDone(
                event.mac,
                MirrorConfigAnswer.silent(
                    event.text ?? MirrorConfigAnswer.boardSilent));
          default:
            _configDone(event.mac,
                MirrorConfigAnswer.refused(event.text ?? 'sem dizer o motivo'));
        }
      case MirrorEventKind.testAnswer:
        // Started or refused at once: no "working" for a test.
        _otaDone(
            event.mac,
            event.arg == MirrorOtaAnswer.started
                ? null
                : (event.text ?? 'A central recusou.'));
      case MirrorEventKind.otaAnswer:
        final asked = _otaAsked[event.mac];
        if (asked == null) return;
        if (event.arg == MirrorOtaAnswer.working) {
          asked.timer?.cancel();
          asked.timer = Timer(otaStartTimeout,
              () => _otaDone(event.mac, 'A central não confirmou o início.'));
        } else {
          _otaDone(
              event.mac,
              event.arg == MirrorOtaAnswer.started
                  ? null
                  : (event.text ?? 'A central recusou.'));
        }
    }
  }

  void _onFrames(String payload) {
    final frames = decodeMirrorFrames(payload);
    if (frames == null || !mounted) return;
    frames.events.forEach(_onEvent);
    final expected = _framesSeq == null ? null : _framesSeq! + 1;
    _framesSeq = frames.seq;
    // A batch went missing: what it changed is unknown, so ask for the
    // snapshot again and carry on.
    if (expected != null && frames.seq != expected) {
      final last = _lastHelloAt;
      if (last == null || _clock().difference(last) >= helloGap) {
        _ping(hello: true);
      }
    }
    for (final t in frames.ticks) {
      if (t.offsetMs <= 0) {
        _emit(t.tick);
        continue;
      }
      late final Timer timer;
      timer = Timer(Duration(milliseconds: t.offsetMs), () {
        _replay.remove(timer);
        _emit(t.tick);
      });
      _replay.add(timer);
    }
  }

  void _emit(SafrTrafficTick tick) {
    if (!mounted) return;
    // A frame from a unit is the unit heard now: what the tablet's registry
    // does on every frame, done here from the tick.
    if (tick.direction == SafrTrafficDirection.uplink) {
      final i = state.nodes.indexWhere((n) => n.mac == tick.mac);
      if (i >= 0) {
        final nodes = [...state.nodes];
        nodes[i] = _copy(nodes[i], lastSeenAt: _clock().toUtc());
        state = state.copyWith(nodes: nodes);
      }
    }
    _traffic.emit(tick);
  }

  void _cancelSubs() {
    _stateSub?.cancel();
    _framesSub?.cancel();
    _otaSub?.cancel();
    _otaHistorySub?.cancel();
    _stateSub = null;
    _framesSub = null;
    _otaSub = null;
    _otaHistorySub = null;
  }

  @override
  void dispose() {
    _pingTimer?.cancel();
    for (final t in _replay) {
      t.cancel();
    }
    for (final mac in _identifyAsked.keys.toList()) {
      _identifyDone(mac, MirrorIdentifyOutcome.noAnswer);
    }
    for (final id in _otaAsked.keys.toList()) {
      _otaDone(id, 'A tela foi fechada antes da resposta.');
    }
    for (final id in _configAsked.keys.toList()) {
      _configDone(
          id,
          const MirrorConfigAnswer.silent(
              'a tela foi fechada antes da resposta'));
    }
    _cancelSubs();
    final id = centralId;
    if (_foreground) _unwatch(); // in the background it was already said
    if (id != null && _repo.isConnected) {
      // Without this the broker keeps delivering the stream to this phone
      // for as long as anyone else is watching the same central.
      try {
        _repo.unsubscribe(mirrorStateTopic(id));
        _repo.unsubscribe(mirrorFramesTopic(id));
        _repo.unsubscribe(mirrorOtaTopic(id));
        _repo.unsubscribe(mirrorOtaHistoryTopic(id));
      } catch (_) {}
    }
    super.dispose();
  }
}

/// [n] with what changed. Every field of the unit goes over — one left
/// out here is lost on the phone at the unit's next frame, and for every
/// unit when the picture is not live (2026-11-06: a unit never heard was
/// drawn on the map, a weak link lost its mark).
/// [n] as the unit the central suggests for the root: what the central's
/// snapshot carries (central_mirror_publisher).
TopologyNode asSuggestedRoot(TopologyNode n) => _copy(n, suggestedRoot: true);

TopologyNode _copy(
  TopologyNode n, {
  DateTime? lastSeenAt,
  bool? online,
  bool? heard,
  bool? updating,
  bool? suggestedRoot,
}) =>
    TopologyNode(
      mac: n.mac,
      role: n.role,
      layer: n.layer,
      parentMac: n.parentMac,
      rssi: n.rssi,
      batteryPct: n.batteryPct,
      online: online ?? n.online,
      lastSeenAt: lastSeenAt ?? n.lastSeenAt,
      alarmLatched: n.alarmLatched,
      alarmLatchedAt: n.alarmLatchedAt,
      name: n.name,
      zone: n.zone,
      address: n.address,
      zoneId: n.zoneId,
      addressId: n.addressId,
      boardState: n.boardState,
      boardFlags: n.boardFlags,
      parentCandidates: n.parentCandidates,
      productCode: n.productCode,
      hwRev: n.hwRev,
      fwVersion: n.fwVersion,
      updating: updating ?? n.updating,
      heard: heard ?? n.heard,
      awaitingSignal: n.awaitingSignal,
      dlHeard: n.dlHeard,
      boardRssi: n.boardRssi,
      suggestedRoot: suggestedRoot ?? n.suggestedRoot,
      tempTenths: n.tempTenths,
      humidityPct: n.humidityPct,
      readingAt: n.readingAt,
      tempRising: n.tempRising,
      alarmCode: n.alarmCode,
      alarmTempTenths: n.alarmTempTenths,
      sensorWet: n.sensorWet,
      caps: n.caps,
      limitWarnings: n.limitWarnings,
      sounderMode: n.sounderMode,
    );

/// The mirror of the viewed central; rebuilt (and the old one unsubscribed)
/// whenever another central is opened or the user leaves.
///
/// It must have a listener for as long as the app runs in USER mode
/// (MainScreen listens): an unlistened provider is only rebuilt when it is
/// next read, so the mirror would start watching when a screen first asks
/// for the map (not when the central is opened) and — worse — would go on
/// pinging after the user left, because nothing reads it any more.
// (Typed by hand: it reaches the LED engine, which reaches the map, which
// reads this provider — too round for the type to be inferred.)
final StateNotifierProvider<CentralMirrorViewer, CentralMirrorView>
    centralMirrorProvider =
    StateNotifierProvider<CentralMirrorViewer, CentralMirrorView>((ref) {
  final id = ref.watch(viewedCentralProvider);
  final viewer = CentralMirrorViewer(
    centralId: id,
    repo: ref.read(iotMqttRepositoryProvider),
    traffic: ref.read(safrTrafficProvider),
    accountName: () => ref.read(authNotifierProvider).valueOrNull?.userId,
    onIdentify: (mac, seconds) =>
        ref.read(deviceLedProvider).identify(mac, seconds),
    onCommand: (mac, wire, by, {note}) {
      final s =
          DeviceCommandStatus.fromWire(mac, wire, by: by, at: DateTime.now());
      if (s == null) return;
      ref
          .read(deviceCommandProvider.notifier)
          .applyRemote(note == null ? s : s.copyWith(note: note));
    },
  );
  if (id == null) return viewer;

  ref.listen(iotConnectionProvider, (_, next) {
    if (next.valueOrNull == true) {
      viewer.onConnected();
    } else {
      viewer.onDisconnected();
    }
  }, fireImmediately: true);
  ref.listen(presenceStatusProvider(id), (_, next) {
    viewer.setCentralOnline(next == PresenceStatus.online);
  }, fireImmediately: true);

  final lifecycle = AppLifecycleListener(
    onResume: () => viewer.setForeground(true),
    onHide: () => viewer.setForeground(false),
    onPause: () => viewer.setForeground(false),
  );
  ref.onDispose(lifecycle.dispose);
  return viewer;
});

/// The viewed central's units for the Rede and Dispositivos screens. Never
/// stale as live: without a live picture (no snapshot yet, or the central
/// offline) every unit is drawn without communication.
final mirrorTopologyProvider = Provider<List<TopologyNode>>((ref) {
  final view = ref.watch(centralMirrorProvider);
  if (view.live) return view.nodes;
  return [
    for (final n in view.nodes)
      _copy(n, online: false, heard: false, updating: false),
  ];
});

/// The alarms a central holds, from its retained alarm list: there even
/// when the alarm started before the app was opened, and even when the
/// central is offline now. Null until the list arrives.
final centralAlarmsProvider =
    Provider.family<MirrorAlarms?, String>((ref, identityId) {
  final msg = ref.watch(iotMessageStreamProvider(mirrorAlarmTopic(identityId)));
  final payload = msg.valueOrNull?.payload;
  return payload == null ? null : decodeMirrorAlarms(payload);
});
