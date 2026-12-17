# Central mirror — the tablet's live picture on the user's phone (design v1)

**Status, 2026-10-03: the live map, the alarms, the firmware update (view only), the "who is
watching" eye and Identificar from the phone are in code, with tests. All but Identificar were seen
working on a tablet and a phone; Identificar has not run on devices yet. The cloud permissions of
§7 are applied. **2026-10-05:** release announcements (§4.4) and the Internet update started from
an Administrador's phone (rule 2, §4.6) are in code — design in `docs/ota/ota-internet-plan.md`;
not run on devices yet.**

A user who has access to a central opens it on the phone and sees what the tablet shows: the Rede
map with every unit, the LEDs blinking, the packets going up and down, a firmware update running.
The data travels central → AWS IoT (MQTT) → phone.

The one rule that shapes everything: **the central sends its live picture only while at least one
user is watching.** With nobody watching, nothing of it is published. The one exception: **the
alarms held on the panel, always** (decided 2026-10-03).

---

## 1. Rules

1. **On demand.** No watcher = no `state`, no `frames`, no `ota` message. Presence (`will`) and
   storage keep working as today — they are what makes the central reachable.
   **Alarms are the exception:** the list of held alarms is published on every change, watched or
   not, and retained — a user who opens the app after an alarm started gets it at once, even if
   the central has gone offline since.
2. **A mirror, not a second panel.** The phone shows; it does not command. Nothing is reset,
   silenced, renamed or retired from a phone. **The exceptions:**
   - **Identificar** (decided 2026-10-03): it lights a unit's LED and changes nothing else (§3.3).
   - **An Internet update** (decided 2026-10-05, replacing "a firmware update is never started from
     the cloud"): an **Administrador** may start one from the phone and cancel it (§4.6). Only a
     version **published** for that central, never a file chosen on the tablet. Never over a held
     alarm. The tablet shows who started it and can pause or cancel it at any moment.
   - **A test** (decided 2026-10-31 for "Testar tudo", 2026-11-05 for one unit): an
     **Administrador** may start the system test from the phone (§4.9) and send **Testar** to one
     unit (§4.10). A test raises a test event and changes nothing else.
   - **Reiniciar** (decided 2026-11-13): an **Administrador** may restart one unit — the central's
     board, a mains unit or a battery unit — from the phone (§4.11). A plain restart: nothing is
     erased, and the alarms held on the panel stay held.
   - **Tornar root** (decided 2026-11-13): an **Administrador** may approve, from the phone, the
     change of root **the central itself suggests** (§4.12). A phone approves; it never chooses.
3. **Never in the fire path.** Publishing runs beside the SAFR pipeline and never delays an ACK, a
   latch or a siren. If publishing fails, the tablet carries on.
4. **Never stale as live.** Every message carries a sequence number and a time. The phone shows the
   picture as live only while the central is `online` on `will` and messages keep their sequence;
   otherwise the map is dimmed with "sem dados ao vivo".
5. **The SAFR key never leaves the site.** The central publishes what it already decoded and
   authenticated, never raw frames. The phone needs no key.
6. **One LED language.** The phone runs the same `DeviceLedEngine` on the same ticks, so a mirrored
   LED is the tablet's LED, a little later. No new colour, no new duration (CLAUDE.md, LED rule).
7. **Same widgets.** The phone reuses the tablet's screens, fed from MQTT instead of USB.

---

## 2. Topics

`{id}` is the central's Cognito identity id, as today.

| Topic | Direction | Retained | When | Content |
|---|---|---|---|---|
| `{id}/will` | central → cloud | yes | always (exists) | online / offline, wifi, usb, mesh |
| `{id}/storage` | central → cloud | yes | always (exists) | disk usage |
| `{id}/alarm` | central → cloud | **yes** | **always**: every change of the held alarms, and every new MQTT session | the alarms held on the panel (§4.5) |
| `{id}/test` | central → cloud | **yes** | **always**: every change of the running system test or of the history, and every new MQTT session | the system test running now and the last 5 (§4.7); at most one write per second (the AWS quota on retained publishes per topic) |
| `{id}` | phone → central | no | while a phone has the central open | `watch` ping (§3) |
| `{id}/state` | central → cloud | no | watched: on hello, then on change | snapshot of every unit (§4.1) |
| `{id}/frames` | central → cloud | no | watched: every 250 ms if anything moved | frame movements (§4.2) |
| `{id}/ota` | central → cloud | no | watched: on hello, then on change (≤ 1/s) | the update run and the push to the board (§4.3) |
| `{id}/ota/history` | central → cloud | no | watched: when the phone asks | past runs (§4.3) |
| `sempreiot/releases/{channel}` | cloud → every central | **yes** | when `ota_release.sh` publishes | the catalog of published firmware (§4.4) |
| `{id}/release` | cloud → this central | **yes** | when `ota_release.sh --central` publishes | this central's own catalog (§4.4) |
| `{id}/cmd/{user}` | phone → central | no | an Administrador taps Atualizar / Cancelar | `ota_start` / `ota_cancel` (§4.6); `{user}` = the phone's Identity ID, which AWS lets only that user publish under |
| `{id}/cmd/{user}` | phone → central | no | an Administrador taps Testar tudo / Cancelar teste | `test_start` / `test_cancel` (§4.9), answered by a `test_answer` event |
| `{id}/cmd/{user}` | phone → central | no | an Administrador taps Testar on a unit | `unit_test` (§4.10), answered by a `test_answer` event; its steps follow as `command` events |
| `{id}/cmd/{user}` | phone → central | no | an Administrador taps Reiniciar on a unit or on the Central | `unit_restart` (§4.11), answered by a `test_answer` event; its steps follow as `command` events |
| `{id}/cmd/{user}` | phone → central | no | an Administrador taps Tornar root on Rede | `root_take` (§4.12), answered by a `test_answer` event; its steps follow as `command` events |
| `{id}/cmd/{user}` | phone → central | no | an Administrador changes Automação | `rule_*` / `action_*` / `limit_*` / `label_*` / `unit_place` (§4.8), answered by a `config_answer` event |
| `{id}/state`, `"type":"config"` | central → cloud | no | watched: on hello, then on change | the zones, rules, actions and limits **as the board confirmed them** (§4.8) |
| `{id}/mesh/up` · `{id}/mesh/down` *(planned, names to settle — Phase C)* | island root ↔ central | no | always while an island exists | SAFR frames, end-to-end authenticated, tunnelled over MQTT (`phase4-cause-and-effect-brief.md` §2.4) |

Why the ping rides the bare `{id}` topic: a user's `Access_…` policy already allows publishing
there and nowhere else under the central, so no lambda and no per-user policy changes.

The central subscribes **by name** to what others send it — `{id}` and `{id}/access` — and no
longer to `{id}/#`: that wildcard also returned everything the central itself publishes, which with
the mirror would be every frame batch, delivered and billed a second time.

Snapshots are **not retained**: a retained snapshot would have to be refreshed on every change with
nobody watching (rule 1) or would lie (rule 4). The alarm list is the opposite case — it changes a
few times in an incident, and it is exactly what must not be missed — so it is retained.

---

## 3. Watching

- The phone publishes `{"type":"watch","hello":true,"sub":"…","name":"…"}` when the user opens the
  central, then the same without `hello` every **30 s** while any screen of that central is open
  and the app is in the foreground. `sub` is the user's id (the one Acessos lists), `name` the
  account the user signed in with.
- **Watching = having the central open**, on any of its tabs (Principal included), not only on the
  map. It starts the moment the central is opened from Centrais.
- **Leaving says so.** When the user goes back to the home page (or the app goes to the
  background) the phone publishes `{"type":"unwatch"}` and unsubscribes; the central drops that
  phone at once and, if it was the last one, stops streaming at once.
- The **75 s** timeout (two missed pings plus margin) is only for a phone that vanishes without
  saying so: killed, no signal. Several phones = one stream; all of them receive it.
- **What leaving does not close:** the always-on channel. The alarm list (`alarm`, retained) is
  not part of the watch — the phone keeps it subscribed on the home page and on Centrais. Anything
  the home page is to show later (alarms, troubles, events of every central) belongs on that
  always-on side, published on change like `alarm`, never on `state` / `frames`.
- `hello` asks for the snapshots again (`state`, `ota`), so a second phone joining a running stream
  gets its starting picture. At most one snapshot per second, whatever the number of hellos.
- A phone that is closed, killed or without signal simply stops pinging. Leaving the central's
  screens also **unsubscribes** from `state` and `frames`, so a phone stops receiving (and AWS stops
  billing its deliveries) even while another phone keeps the stream open.
- After a reconnect of the central (new MQTT session) the watch list is empty; phones' next ping
  restarts the stream, and a phone that sees `will` go `online` sends a `hello` at once.

### 3.1 The eye on the tablet — who is watching

The tablet's top bar carries an eye (`mirror_watchers_button.dart`): **crossed out = nobody is
watching and nothing of the map is being sent; lit with a number = that many phones are watching
and the map is being sent.** A tap lists them: name, id, access level (from the central's own
Acessos list) and since when.

The central keeps one entry per `sub` and drops it when that phone says `unwatch`, or 75 s after
its last ping. The name and the id
are what the phone says of itself — a label for the operator, not a proof of identity; the access
itself is enforced by the IoT policy, not by this list.

### 3.2 Counting the messages

Both builds print one line a minute on the console whenever any MQTT message was sent or received
(`core/utils/mqtt_stats.dart`):

```
[MQTT] last 60 s — sent 214 msgs, 71 KB, 221 billed (frames 211 · state 3) · received 2 msgs, 0 KB, 2 billed (watch 2) · ≈ 13380 billed/h at this rate
```

"Billed" counts as AWS does (one unit per 5 KB started). A minute with no message prints nothing —
which is what the tablet shows with nobody watching. The account's totals are in CloudWatch,
namespace `AWS/IoT`, metrics `PublishIn.Success` and `PublishOut.Success`.

### 3.3 Identificar from a phone

The phone's unit menu has **Identificar** (mains units that are in communication, as on the
tablet). It does not send a frame itself — it asks the central:

1. The phone publishes `{"v":1,"type":"identify","mac":"…","sub":"…","name":"…"}` on `{id}`.
2. The central accepts it only from a phone that is watching, one request per unit at a time, and
   answers at once with the event `["identify_sending","<mac>",0]` — "heard". For a unit it knows,
   hears and that is not a battery detector it then sends IDENTIFY (10 s) the same way its own
   menu does, and writes an audit line (`remote` / `identify`, with who asked).
3. The blink starts only when the **unit itself** confirms — its own ACK relayed up by the board
   (2026-10-15; the board's ACK only says it relayed the command: a unit that just died blinked on
   the screens alone). The tablet's LED engine starts it and the mirror
   carries it to **every** watching phone as an event in the next frame batch
   (`"events":[["identify","<mac>",10]]`); each phone's LED engine starts the same blue blink. An
   Identificar pressed on the tablet reaches the phones the same way.
4. No confirmation from the root: `["identify_failed","<mac>",0]`, and the asking phone says "sem
   confirmação do root" (also when nothing follows the "heard" for 15 s). The board took it but the
   unit never answered: the command's own red step (`command` event, "sem resposta", after 15 s on
   the tablet) — the phone never gives a verdict of its own.
5. No "heard" within 6 s: the phone says "a central não respondeu" — the central is offline, or
   its app is a build that does not know the request. **Both apps must carry this feature: the
   tablet's build as well as the phone's.**

A batch that carries an event is sent QoS 1 (an event is not repeated by the next batch).

**Every command's steps, since 2026-10-08.** The tablet follows each command it sends to a unit
(`device_command_provider.dart`: Identificar, Testar, Silenciar / Ligar som, Rearmar — from its own
popover or a phone's request) and publishes every step as `["command", mac, kind × 16 + step, who]`:
kind 0 Identificar · 1 Testar · 2 Silenciar · 3 Ligar som · 4 Rearmar (5–7 are what a unit sent — never published, each phone derives them from the ticks); step 0 sent · 1 the board took
it · 2 the unit confirmed it (its own ACK) · 3 the test came back · 4 no confirmation; `who` = the
phone user who asked, absent for the tablet. The phone puts it into its own tracker — learning a system test's membership from the events themselves (the broadcast's `sending` opens the list, every unit status of the same command joins it), so outcomes stay for the whole test, the tally counts them and they leave together, as on the tablet; a phone never invents a verdict past the window, it waits for the tablet's — so its Rede map
draws the same pill, checks and rings as the tablet; the command packets themselves arrive as ticks
(a COMMAND going down, the unit's ACK coming up). On this open topic a phone asks only for
Identificar, as above; the `identify*` events stay for phones of older builds. **Testar** of one unit
is asked on the phone's own topic, by an Administrador (§4.10); so is **Reiniciar** (§4.11).

The level of the user is not checked for Identificar: any accepted user may identify (open
decision D3).

---

## 4. Messages

All JSON, all with `"v":1`. Field names are short on `frames` only, where size is the cost.

### 4.1 `state` — the units

```json
{"v":1,"seq":41,"at":"2026-10-03T21:00:05.236Z","link":"connected",
 "units":[{"mac":"AA:BB:…","role":"node","layer":1,"parent":null,"rssi":-58,"bat":null,
           "online":true,"heard":true,"awaiting":false,"updating":false,"lastSeen":"…",
           "alarm":false,"alarmAt":null,"name":"Hall","zone":"Térreo",
           "product":3,"hw":1,"fw":"0.2.1","boardState":2,"boardFlags":0,
           "candidates":[["CC:DD:…",-61]]}]}
```

One entry per `TopologyNode` (`topology_provider.dart`), same fields; absent = null / false / 0.
`awaiting` (2026-10-08): known from the board's table only, never heard by the tablet — `layer` is
then -1, the unit is counted "aguardando o primeiro sinal" and not drawn in the tree.
`link` is the board link (`serialLinkProvider`): with the cable down every unit is offline on the
phone too.

`commands` (2026-10-14, absent when there is none): every command of the tablet still on the map —
a system test (`FF:FF:FF:FF:FF:FF`, first) with each of its units, an Identificar, a Rearmar — as
`{"mac":"…","wire":<DeviceCommandStatus.wire>,"by":"<phone account>","note":"2 confirmaram · 1 pendente"}`.
The steps still travel as `command` events (§4.2) as they happen; the snapshot is for a phone that
joins in the middle of a test (or asks for the snapshot again after a lost batch): it starts with
the clocks, the ticks and the Central's tally, not only with what moves from then on. The tracker on
the phone ignores a step it has already passed, so a snapshot older than the events never goes back.

**Heat and humidity (2026-11-26, protocol 3.16).** A unit that ever sent a reading also says `temp`
(°C × 10), `hum` (whole %, absent when the frame carried none) and `tempAt` (when the central
received it) — its last reading, as the tablet's Dispositivo screen shows it, with its age. They
change on every heartbeat, so they travel as `rssi` and `lastSeen` do: with the next snapshot, every
30 s at most, never a snapshot of their own. What the screen *says* of the reading does change the
map and is published at once: `rising` (the central's own stored points show ≥ 4.0 °C within 60 s —
the amber pill; the phone does not compute it), `alarmCode` + `alarmTemp` (why the alarm is held:
the EVENT_CODE of the newest ALARM and its TEMP — a heat alarm reads "Calor — 58 °C" and turns the
pill red) and `wet` (the unit said `SENSOR_WET` and has not said it cleared). An older phone ignores
them; an older central does not send them and the phone shows no pill and no reading. About 60 bytes
more per unit that has the sensor.
**The chart is not mirrored**: the last hour of points lives in the tablet's `DeviceReadings` table,
and sending it needs a request/answer on a topic of its own (as `ota/history`) and so an IoT policy
change — not built. The phone's Dispositivo screen shows the current values and says the chart is at
the central.

When it is published, while watched:

- on `hello`;
- when the map changes — a unit appears, goes missing, alarms, is renamed, changes parent, the
  board link changes — at most once per second;
- every 30 s when only what every heartbeat changes moved (last seen, dBm). Between two snapshots
  the phone keeps "last seen" moving by itself, from the frames it replays.

Size: about 250 bytes per unit — 12 KB for 50 units, 60 KB for 250, in one message (AWS limit:
128 KB, about 500 units).

### 4.2 `frames` — what moved

```json
{"v":1,"seq":1207,"t0":1791061205236,
 "ticks":[[0,"AA:BB:…",0,0,0,"11:22:…",2,null,5310],[180,"AA:BB:…",1,0,1,null,1,null,null]]}
```

`events` (optional) carries what is not a frame movement: `["identify_sending", mac, 0]`,
`["identify", mac, seconds]`, `["identify_failed", mac, 0]` and `["command", mac, kind × 16 + step,
who?]` (§3.3).

One tick = one `SafrTrafficTick` (`safr_traffic_provider.dart`):
`[ms since t0, mac, direction (0 up, 1 down), severity, ack, parentMac, msgType, eventCode, uptimeS]`.
The phone replays the ticks with their offsets into its own traffic bus; the LED engine and the
packet animation consume them unchanged. A gap in `seq` = frames were lost: the phone asks a
`hello` and carries on.

A batch closes every 250 ms, or earlier at 50 ticks (about 4 KB — one batch stays inside one
AWS-billed message of 5 KB), and is not sent when empty. QoS 0: a lost batch is not resent, the
next snapshot repairs what it changed.

### 4.3 `ota` — the update

```json
{"v":1,"seq":4,
 "run":{"runId":"…","all":true,"phases":["board","node"],"phase":1,"target":"…",
        "targets":{"node":"0.2.1"},"queues":{"node":["AA:BB:…"]},
        "units":[{"key":"AA:BB:…","family":"node","state":"downloading","percent":43,
                  "attempts":1,"before":"0.2.0","version":"0.2.0"}],
        "stage":"rolling","pausedBy":"alarm","message":"…","startedAt":"…","startedBy":"master"},
 "push":{"phase":"sending","chunksDone":30,"chunksTotal":120,"bytesDone":30000,"bytesTotal":120000}}
```

Since 2026-10-05 it also carries `releases` (the published versions the central may install:
version, date, who published, notes, `mine` for one-central releases, sizes — no keys or hashes) and
`updates` (what the central's badge counts: the units per family below the highest version).

`run` is the tablet's `DeviceUpdateRun` (`device_update_state.dart`), every field; `null` = no
update on screen. `push` is the image on its way from the tablet to the board — only its phase and
how far it is; `null` = none. The image itself, the steps of the push, its log lines and the
board's rollout table stay on the tablet.

While watched the central looks at the update once a second and publishes when it is not what it
last sent (and on `hello`): a percent that moves ten times in a second is one message. With nobody
watching the update is not even read.

`ota/history` answers `{"type":"ota_history"}` from a phone: the rows of `OtaRuns` and
`OtaRunUnits`, newest first, the last 20 updates or as many as fit in 100 KB. The phone asks when
its "Atualizar dispositivos" opens and when a run ends. Nothing is stored in the cloud, so
`syncedAt` stays unused.

On the phone "Atualizar dispositivos" is the tablet's screen, view only: the map with the ring and
the phase on the unit being updated, the pill, the bar with the same words, a unit's details and
its past updates, Registro → Histórico. No Pausar / Retomar / Concluir, no "Firmwares no
tablet"; choosing, "Atualizar" and Cancelar only for an Administrador, Internet only (§4.6). The line on Rede ("Atualização de firmware em
andamento · Abrir") is there too.

### 4.4 `release` — a new firmware exists

**Built 2026-10-05** — `docs/ota/ota-internet-plan.md` (design), `docs/ota/ota-tools.md` (the
script).

- **What it is:** the catalog of every published version — one retained message per channel for
  every central, plus one on `{id}/release` for a single central. It is published by
  `firmware/tools/ota_release.sh`, never by a phone or a central, and nothing polls.
- **Where the images are:** the private bucket `sempreiot-releases`, organised by version.
- **What the central does with it:**
  - It downloads the highest version of each family into "Firmwares no tablet".
  - It checks hash, family and version.
  - It counts the units below that version for the badge on "Atualizar dispositivos".
- **What the phone gets:** the published versions and the count, inside `ota` (§4.3).

### 4.6 An Internet update from a phone (`{id}/cmd/{user}`)

```json
{"v":1,"type":"ota_start","id":"muvia60t-1","all":true,"name":"…"}
{"v":1,"type":"ota_start","id":"…","family":"node","version":"0.3.4","units":["AA:BB:…"],"name":"…"}
{"v":1,"type":"ota_cancel","id":"…","name":"…"}
```

- **Who is asking.** The topic's last level is the phone's Identity ID. `SempreIoTCognitoPolicy`
  allows `topic/*/cmd/${cognito-identity.amazonaws.com:sub}`: a user can publish there only under
  its own ID. The central reads who asked from the topic, never from the payload (`name` is only
  the label it shows).
- **Who may.** The central looks that Identity ID up in its access relations. It must be an
  accepted Administrador (`LEVEL_4`) or Master; anyone else is refused.
- **The checks after that.** The version must be published for this central. The controller's own
  blockers apply (a run, a push, a rollout, a held alarm). The units must be ones the central knows.
- **The run itself.** The same `DeviceUpdateController.start/startAll` as the tablet's, with
  `source = internet` and `startedBy = remote:<name>`. The tablet shows "Atualização iniciada
  remotamente por …" over the run.
- **The answer.** It goes back as an `ota_answer` event on `frames`: `working` at once, then
  `started` or `refused` plus the reason. The phone waits up to 8 s for `working`, then up to
  3 min, because the central may have to download the images first.
- **Audit.** Every start, cancel and refusal is in the audit trail, with the user's Identity ID.
- **On the phone.** An Administrador sees the Internet bar (no Manual, no "Firmwares no tablet")
  and the same update sheet, without a PIN, plus **Cancelar** while a run goes. Everyone else sees
  what is available and "Só um Administrador desta central pode iniciar uma atualização pela
  internet." Code: `remote_ota.dart` (the central), `central_mirror_viewer.dart` `sendOtaStart` /
  `sendOtaCancel` (the phone). Tests: `test/central/remote_ota_test.dart`, the "from a phone" group
  of `test/ota/device_update_controller_test.dart`, `test/central/central_mirror_screen_test.dart`.

### 4.7 `test` — the system test (2026-10-14)

```json
{"v":1,"at":"2026-10-14T18:42:05.236Z",
 "running":{"id":"63f2…","started":"2026-10-14T18:41:50.000Z","verdict":"running","boardAcked":true,
            "units":[{"mac":"AA:BB:…","name":"Sirene Hall","outcome":"confirmed","at":"…"},
                     {"mac":"CC:DD:…","name":"Detector Cozinha","outcome":"pendingWake"}]},
 "recent":[{"id":"…","started":"…","ended":"…","verdict":"passed","units":[…]}, …]}
```

`running` (absent = no test runs) and `recent` (the last 5, newest first) are `SystemTestRun`
(`domain/system_test/system_test_run.dart`): `verdict` = `running` / `passed` / `failed` /
`cancelled`; a unit's `outcome` = `pending` / `pendingWake` (a battery detector, on its next wake) /
`confirmed` / `noAnswer` / `missing` (offline when the test started) / `cancelled`; `by` = the phone
account that started it (`remote:<name>`; absent = the tablet). Retained, QoS 1, written on every change of either
and on every new MQTT session — **with nobody watching too**, like `alarm`: a phone that opens the
central, or is reloaded, in the middle of a test reads it the moment it subscribes, whatever the
timing of `state` and `frames`. On the phone it **seeds the command tracker** (the map's clocks and
ticks, the Central's tally) through the same door as the `command` events, so nothing already passed
goes back; the Central's popover lists it under "Últimos testes" and the report sheet opens by
itself when a running test ends, on the tablet and on the phone alike — from the main screen,
whatever tab is open (`SystemTestReportWatcher`; until 2026-10-31 it opened only for a user who was
on Rede at that moment, the other tabs' screens being destroyed by the tab switcher). A phone's
Administrador may start and cancel it too (§4.9).

**The record must be true (2026-10-31).** It is the lock every phone reads: `running` present =
nobody may start another test. Two rules keep it honest:

- **One retained write per second per topic (2026-10-31).** AWS IoT Core accepts **one retained
  publish per second per topic** (a fixed quota) and silently drops the rest. The central wrote the
  record on every change: the last tally and the end of a test, a millisecond apart, and the broker
  kept the tally — the three stuck "running" records of 2026-10-31 (`65f28dfc942f3`, `65f29e1d0ec49`,
  `65f2a1d0c1401`). Now a change inside the gap leaves the message dirty and the pump writes the
  **latest** state once the second has passed (`retainedWriteGap`). Intermediate tallies may be
  skipped; the end never is. Same for `alarm`. It is also the cheaper way: at most one billed write
  per second during a test, never one the broker throws away.
- **The central retries until it lands.** A write that fails (no session at that instant, no
  identity yet at start-up) marks the message dirty and the publisher's pump tries again every 2 s,
  watched or not, until the broker has it — the same for `alarm`. Before this, a lost write waited
  for the next change of the test state, which is the next test: the end of a test lost that way left
  `running` on the broker for hours, every phone showed ✓✓ on every unit while the central was clean,
  and their "Testar tudo" would have stayed locked.
- **The MQTT client keeps a packet that spans two WebSocket frames (2026-10-31).** The stream does
  not respect frame boundaries; the client used to drop the tail of a frame holding the start of a
  packet and misread the next frame, so the largest messages were lost at random — the end record of
  a test is the largest on the link, and a phone that lost it kept "Cancelar teste" and ✓✓ on every
  unit while the broker already held the end (seen on the bench, run `65f29b5c4b486`). Tablet and
  phones share the client (`iot_mqtt_repository_impl.dart`, `mqttPacketBounds`).
- **A phone distrusts an old "running".** The central rewrites the record on every change and a test
  ends inside its 100 s window, so a `running` whose `at` is older than **3 min**
  (`mirrorTestsStaleAfter`) is a record whose end never arrived: the phone treats it as no test —
  nothing lights up, the button is free. `MirrorTests.runningAt(now)`.

Size: about 90 bytes per unit per run — 6 runs × 50 units ≈ 27 KB (AWS limit 128 KB; the tablet
keeps every run in its database, the message carries the last 5 — was 10 until 2026-10-31: billed in
5 KB steps, the record was about to cross one on the bench).

### 4.9 Testar tudo from a phone (`{id}/cmd/{user}`) — 2026-10-31

```json
{"v":1,"type":"test_start","id":"muvia60t-1","name":"…"}
{"v":1,"type":"test_cancel","id":"…","name":"…"}
```

- **Who is asking / who may.** As §4.6: the topic's last level is the phone's Identity ID; it must
  be an accepted Administrador (`LEVEL_4`) or Master of this central.
- **One test at a time.** The central is the only arbiter: every start, from the tablet or from any
  phone, goes through `SystemTestController.start()`, which refuses while a run is current. A phone
  that loses the race gets `refused` — "Já há um teste em andamento. Iniciado por …" — and the
  retained `test` record (§4.7) is the lock every phone's button reads. Runs never overlap.
- **The checks after that.** The board must be on the link. The run is the tablet's own, with
  `by = remote:<name>`; the tablet's report shows who started it.
- **Cancel.** The tablet's "Cancelar teste", and the phone account that started the run; any other
  phone is refused ("Só a central, ou quem iniciou o teste, pode cancelá-lo").
- **The answer.** A `test_answer` event on `frames`: `started` or `refused` plus the reason, at once
  (no `working`: a test starts or is refused immediately). The phone waits up to 8 s. The run itself
  reaches every phone through the retained record, exactly as when the tablet starts it.
- **Audit.** `test_remote_started` / `test_remote_cancelled` / `test_remote_refused`, with the
  user's Identity ID.
- **On the phone.** The Central's popover (Rede → the CENTRAL chip) shows "Testar tudo" /
  "Cancelar teste" to everyone; for anyone who is not an Administrador of this central the button is
  there but disabled, with "Só um Administrador desta central pode testar." under it. Code:
  `remote_system_test.dart` (the central), `central_mirror_viewer.dart` `sendTestStart` /
  `sendTestCancel` (the phone), `device_menu.dart`. Tests: `test/central/system_test_remote_test.dart`.

### 4.10 Testar one unit from a phone (`{id}/cmd/{user}`) — 2026-11-05

```json
{"v":1,"type":"unit_test","id":"muvia60t-2","mac":"AA:BB:CC:DD:EE:FF","name":"…"}
```

The unit popover's **Testar**, from a phone: the central sends `COMMAND TEST` (protocol §7.6) to
that unit exactly as its own popover does (`DeviceCommandTracker.run`), and the unit answers with
its `MANUAL_TEST` event.

- **Who is asking / who may.** As §4.6 and §4.9: the topic's last level is the phone's Identity ID;
  it must be an accepted Administrador (`LEVEL_4`) or Master of this central. Never taken from the
  open `{id}` topic, where nobody is proven.
- **The checks after that**, each refused with a short reason the phone writes beside the unit
  ("Testar · …"): no system test running ("Teste do sistema em andamento" — one test at a time,
  §4.9) · the board on the link ("Central sem a placa") · a unit the central knows and hears ("Sem
  comunicação") · a mains unit ("Não disponível para detector a bateria": the tablet's popover does
  not offer it either — a detector's firmware takes TEST and raises no test event yet) · no other
  command on its way to that unit ("Outro comando em andamento").
- **The answer.** A `test_answer` event on `frames` with the request's `id`: `started` when **the
  board took the command**, `refused` plus the reason otherwise ("A placa não confirmou" after the
  tablet's three tries, ≈ 6 s). The phone waits up to 8 s, then says "A central não respondeu" —
  the central is offline, or its app is a build without this. **Both apps must carry it.**
- **What follows** is not in the answer: the unit's own ACK (✓✓) and its test event ("Teste
  recebido") reach every phone as the `command` events of §3.3 (kind 1), with who asked; the test
  frame itself arrives as a tick, so the unit's LED on the phone goes blue then cyan as the unit's
  does. The phone never gives a verdict of its own.
- **Audit.** `unit_test_remote_started` / `unit_test_remote_refused`, with the user's Identity ID
  and the unit's MAC.
- **On the phone.** The unit popover (Rede → a unit) shows **Testar** beside Identificar for a mains
  unit; for anyone who is not an Administrador of this central the button is there but disabled,
  with "só para Administrador" under it. No snackbar: the answer is drawn on the map, as on the
  tablet. Code: `remote_system_test.dart` (the central), `central_mirror_viewer.dart`
  `sendUnitTest` and `device_command_provider.dart` (the phone), `device_menu.dart`. Tests:
  `test/central/unit_test_remote_test.dart`, `central_mirror_screen_test.dart`,
  `device_command_test.dart`.

### 4.11 Reiniciar one unit from a phone (`{id}/cmd/{user}`) — 2026-11-13

```json
{"v":1,"type":"unit_restart","id":"muvia60t-3","mac":"AA:BB:CC:DD:EE:FF","name":"…"}
```

**Reiniciar**, from a phone: the central sends `COMMAND RESTART` (protocol §7.6, v3.10) to that
unit exactly as its own popover does. `mac` is a mains unit, a battery unit, or **the central's
own board** (the Central's popover). A plain restart — nothing is erased.

- **Who is asking / who may.** As §4.10: the topic's last level is the phone's Identity ID; it must
  be an accepted Administrador (`LEVEL_4`) or Master of this central.
- **The checks after that**, each refused with a short reason: no system test running ("Teste do
  sistema em andamento") · no update running ("Atualização em andamento") · the board on the link
  ("Central sem a placa") · a unit the central knows and hears ("Sem comunicação"; the board is on
  the link by the check before) · no other command on its way to it ("Outro comando em andamento").
  A battery unit is **not** refused: the command waits on its parent for the next wake.
- **The answer.** The same `test_answer` event as §4.10: `started` when the board took the command,
  `refused` plus the reason otherwise.
- **What follows** reaches every phone as the `command` events of §3.3 (kind **8**, appended at
  the end of the list so a phone of an older build ignores it instead of reading another command):
  ✓✓ when the unit's own ACK came back (sent before it restarts), then step `answered` —
  "Reiniciar · voltou" — when the tablet hears the unit's first frame of the next boot (another
  `BOOT_CTR`), or `failed` with "não voltou" when nothing came within 120 s (not measured on the
  bench yet). The verdict is the tablet's; the phone never gives one of its own.
- **The board.** The tablet stays on MQTT while its board restarts, so the answer and the steps
  still reach the phones; the central's board link drops for the seconds the board takes to boot,
  and the map says so as it does for any link loss.
- **Audit.** `unit_restart_remote_started` / `unit_restart_remote_refused`, with the user's
  Identity ID and the unit's MAC.
- **On the phone.** **Reiniciar** in the unit popover and **Reiniciar central** in the Central's
  popover, two taps each (the first arms it, "Confirmar"); for anyone who is not an Administrador
  they are there but disabled, with why. Code: `remote_system_test.dart` (the central),
  `central_mirror_viewer.dart` `sendUnitRestart`, `device_command_provider.dart`,
  `device_menu.dart`. Tests: `test/central/device_restart_test.dart`, `unit_test_remote_test.dart`,
  `rede_feedback_test.dart`, `central_mirror_screen_test.dart`.

### 4.12 Tornar root from a phone (`{id}/cmd/{user}`) — 2026-11-13

```json
{"v":1,"type":"root_take","id":"muvia60t-4","mac":"AA:BB:CC:DD:EE:FF","name":"…"}
```

The central works out by itself when another unit hears its board clearly better than the root
does (`root_advisor_provider.dart`: at least **10 dB** better for **10 minutes** without a break,
from every mains unit's `BOARD_RSSI`, protocol §7.3) and shows it on Rede with **Tornar root**.

- **What the snapshot carries.** Each unit of `state` has `brd` (its `BOARD_RSSI`, dBm, like `rssi`:
  not part of what makes a new snapshot) and the suggested unit has `rootHint: true` (it is: the
  snapshot goes out when the suggestion appears or goes). The phone shows the suggestion from that
  mark and never works one out by itself.
- **Who may / the checks.** An accepted Administrador or Master, as §4.10. Then: no system test, no
  update, the board on the link, **`mac` is the unit the central suggests at that moment** ("A
  central não sugere mais essa troca" otherwise), no other command on its way to it.
- **What follows.** The central sends `COMMAND ROOT_TAKE` (protocol §7.6) and stops suggesting for
  one hour. The steps reach every phone as `command` events (kind **9**): ✓✓ the unit confirmed,
  then `answered` — "Tornar root · é o root agora" — when the tablet's own map shows the unit at
  level 1, or `failed` with "não assumiu" after 120 s.
- **Audit.** `root_take_remote_started` / `root_take_remote_refused`.
- **On the phone.** The same line as on the tablet (Rede, under the strip), two taps; disabled with
  why for anyone below Administrador. "Agora não" is the tablet's only. Code:
  `root_advisor_provider.dart`, `root_advice_banner.dart`, `remote_system_test.dart`,
  `central_mirror_viewer.dart` `sendRootTake`. Tests: `test/central/root_advice_test.dart`,
  `unit_test_remote_test.dart`.

**The list of users is read before anyone is refused (2026-11-05).** The central's list of users
(`centralAccessRelationsProvider`) is built the first time something reads it and starts empty; the
checks of §4.6, §4.9 and §4.10 read it at once, so the **first** request after the tablet's app
started was refused — "Só um Administrador desta central pode testar pela internet" — to an
Administrador, and the second went through. Now the check (`adminOf`) waits for the tablet's own
copy of the list and, when the user is not in it and the backend's list was not read yet in this
run of the app, for that one (5 s at most) — "no" is never answered from a list that was not read.

### 4.8 Automação from a phone — as built 2026-12-16

The same Automação screens as on the tablet (Zonas, O que acontece with both its canvases, Ações, Limites dos sensores), on a
phone and on the web. **Every user with access sees them; only an Administrador (Nível 4) or the Master
changes anything.** Tested in the app's suite (phone and tablet joined by a fake broker); **not run on
devices yet**. Firmware unchanged, AWS unchanged.

**The tables, central → phones: a second kind of message on `{id}/state`**, sent only while watched: on
`hello`, then when the text of the message changes (looked at once a second). The topic is one the
central may already publish and every user already receives, so no policy changes (the plan of
2026-10-28 had a topic of its own, `{id}/rules`). An older phone finds no `units` in it and ignores it.

```json
{"v":1,"type":"config",
 "labels":[[1,1,"Térreo"],[2,4,"Recepção"]],
 "rules":{"rev":7,"at":"…","r":["<base64 of the 68-byte RULE>"]},
 "actions":{"rev":2,"at":"…","r":["<base64 of the ACTION>"]},
 "limits":{"rev":5,"at":"…","r":["<base64 of the 14-byte LIMIT>"]},
 "runs":[[9,"…",3,1,"AA:…",1,60,["CC:…"]]]}
```

- Labels are `[kind, id, name]`; a rule, an action and a limit are the protocol's own records (§14, §15).
- A table the board has not sent is **absent** — unknown, never empty. `runs`: the last 10 RULE_EVENTs.
- The tables are **what the board confirmed**, never what somebody submitted.
- The snapshot's units gained `zoneId`, `addrId`, `caps`, `snd` (what the sounder is doing).

**One change, phone → central, on `{id}/cmd/{user}`:** `rule_set` / `rule_del`, `action_set` /
`action_del`, `limit_set` / `limit_del`, `label_set` / `label_del`, `unit_place` (a unit's zone and
endereçamento).

```json
{"v":1,"id":"mxq-1","type":"rule_set","ref":3,"value":"<record>","was":"<record>","name":"<account>"}
```

`was` is what the phone's table held when the user saved. The central (`remote_config.dart`), one change
at a time and in order:

1. who asked = the Identity ID in the topic; it must be an accepted Administrador or Master of this central;
2. the board must be on the link; rules and actions do not change under a fire alarm, as on the tablet;
3. the record must be one the board would take (valid, a zone that exists, a name not already used, the caps);
4. its own table must still say `was` — otherwise "isto mudou na Central enquanto você editava": two
   people never overwrite each other without knowing;
5. then the tablet's own save runs (same SAFR command, same table asked back) and the audit line is
   written as `remote:<name>`. A refusal of steps 1–4 is audited as `config_remote_refused`.

The answer is the event `config_answer` (§4.2), `arg`: 2 heard, working · 1 the board took it · 0 refused,
with the reason in words · 3 the board did not answer. The phone waits 8 s to be heard, then 25 s.

- **"Confirmado" on the phone waits for the table** that comes back, exactly as on the tablet.
- **Never queued.** Cloud down, central offline or central without its board: the screens stay readable
  and say why nothing can be changed.
- **No PIN on the phone**: the level granted on that central stands for it, and the central checks it again.
- "Testar sem som" is IDENTIFY (§3.3): open to every user, as Identificar is (D3).
- A central whose app is older sends no tables: the phone says so after 8 s instead of showing empty lists.
- **Both sides need the new app**: the central's tablet and the phone.

### 4.5 `alarm` — the alarms held on the panel

```json
{"v":1,"at":"2026-10-03T21:00:05.236Z",
 "alarms":[{"mac":"CC:DD:…","name":"Hall","zone":"Térreo","since":"2026-10-03T20:59:41.000Z"}]}
```

The units whose alarm is latched (protocol §7.1.4): held until the operator resets at the tablet,
whatever the sensor says afterwards. Retained, QoS 1.

- Published on every change of the list — an alarm latches, the reset clears — whether anyone is
  watching or not. After the reset the retained message is the **empty list**, not a deleted one,
  so a phone that is connected sees the alarm end.
- Published again on **every new MQTT session** of the central: an alarm that latched while the
  tablet had no internet reaches the cloud the moment it is back, and a restarted tablet rewrites
  what the broker holds.
- The central's Last Will does not touch this topic: if the central drops during an alarm, `will`
  says offline and `alarm` still says what was held.

On the phone: an **ALARME** badge on the central's card of the Centrais list, and the alarm banner
on its Principal (the tablet's banner without "Rearmar"). A unit in alarm is also red on the map,
from `state`.

What this is not: a notification. With the app closed the phone shows nothing until it is opened
(§8 D5).

**The panel on the same message (2026-11-19).** The alarm message also carries what the phone's
Principal needs without watching the live map — the numbers and the last events:

```json
{"v":1,"at":"…","alarms":[…],
 "panel":{"n":12,"nt":2,
          "tr":[{"n":"Sala 2","w":"offline"},{"n":"Corredor","w":"battery"}],
          "ev":[{"t":"2026-11-19T21:00:05.000Z","s":3,"x":"Hall — alarme de fumaça"}]}}
```

- *(2026-11-23)* Each entry of `alarms` may also say `addr` (the unit's endereçamento), `prod` (its
  product code) and `leaf` = 1 (a battery unit): what a phone needs to draw the unit itself — its 3D
  model, in alarm, with its name and where it is — before it has the central's map. An older phone
  ignores them; an older central does not send them and the phone draws the unit without its model.
- *(2026-11-26)* Each entry of `alarms` may also say `code` (the EVENT_CODE of the newest ALARM of
  the latch) and `temp` (its TEMP, °C × 10): a heat alarm's tile then reads "Calor — 58 °C" or
  "Calor — subida rápida, 41 °C" instead of "em alarme · há 5 min". A `tr` entry may say `w` =
  `wet`: the unit said `SENSOR_WET` (protocol §7.1.2) — listed as "Sensor molhado". **An older
  phone reads any `w` that is not `battery` as "sem comunicação"**, so on an app older than this a
  wet sensor is listed with the wrong reason until the phone is updated.
- *(2026-12-15)* A `tr` entry may say `w` = `limit` with `lw` (the unit's active limit warnings,
  protocol §15.6, the four `safrLimitWarn*` bits): its temperature or humidity is outside the user's
  limits — a problem, never an alarm — listed as "Temperatura alta", "Temp. alta · Umidade alta". The
  same caution: an older phone says "sem comunicação" of it until it is updated.
- `n` units installed (heard at least once) · `nt` units that need attention — not heard, a wet sensor,
  a reading outside the user's limits, or battery under 20 %; one unit counts once, with the first of
  these · `tr` the first 10 of them, by name and why (`offline` | `wet` | `limit` | `battery`) · `ev` the last
  **20** rows of the tablet's event table (`DeviceEvents`), newest first, already in words: time,
  severity (0 ok · 1 trouble · 2 alert · 3 alarm), text. *(2026-11-23)* An event may also say `k`,
  the kind it is listed with when that is not the severity's own (`4` = AVISO: a manual test, news
  from the central — an older phone reads `s` alone), and `m`, the unit it is about; a `tr` entry
  may say `m` too, with `a` its endereçamento, `p` its product code, `l` = 1 for a battery unit and
  `b` its battery %, so a phone draws the unit itself (its 3D model, its name and where it is) and,
  once it follows the map, opens it. *(2026-11-24)* So that a phone groups the lines as the tablet
  does (Eventos, "Agrupado" — app doc §8), an event that is a unit's `OUTAGE_REPORT` also says `o`,
  its eight numbers as stored (`[duration_s, cause, flags, rescues, rescues_missed, any_rounds,
  restarts, end]`, protocol §7.17), and a supervision line says `c` (`1` the unit went silent ·
  `2` it was heard again), and any line about a unit says `z` and `a`, the unit's zona and
  endereçamento as the central has them now (the columns of Eventos); an older phone ignores them. Every kind the table holds today travels
  (unit events, supervision, the central's own lines, frame diagnostics); the 60 s re-announcement
  of an alarm does not.
- **Why here and not a topic of its own:** no cloud change. A central may publish (retained) only
  where its IoT policy says, and a publish anywhere else drops its connection for ever
  (`tools/cloud_test_topic_policy.sh`); `alarm` is already allowed and already read by every phone.
  An app that does not know `panel` ignores it; a phone that gets no `panel` (the central's app is
  older) shows the alarms alone and says the events are not sent yet.
- **Cost:** the message is written again on every new event or change of the numbers — one retained
  write per second at most, as every retained topic — about 3 KB (one billed message). A quiet site:
  a handful a day.
- **What it is not:** the full history. The Eventos tab on a phone lists these 20 and says the rest is at
  the central; a deeper history from a phone needs a request/answer on a topic of its own (and the
  policy change), not built.

---

## 5. The user's view of a central (phone)

After the user picks a central on **Centrais**, the phone shows **the same shell as the tablet**:
the same app bar, the same bottom bar — **Principal · Dispositivos · Rede · Eventos** — and the same screens,
fed by the mirror. The back arrow returns to Centrais.

Above Dispositivos and Rede a strip says when the picture is not live: "Conectando à central…",
"Central sem conexão — última imagem há …", "Sem conexão com a nuvem". The units are then drawn
without communication (rule 4).

Menu and actions — what a user gets:

| Item on the tablet | On the phone | Why |
|---|---|---|
| Principal, Dispositivos, Rede, Eventos | shown | the mirror (Eventos: the retained alarm message, §4.5) |
| Armazenamento | shown (exists) | already published |
| **Automação** | **shown** to every user; changed only by an Administrador or the Master, through the central (§4.8) | setup from afar; the central checks and makes every change |
| Informações | not yet | the central does not publish it yet |
| Atualizar dispositivos | shown, **view only** — no choosing, start, pause, cancel; no "Firmwares no tablet" | updates start on site |
| Sobre, theme | shown | the phone's own |
| **Instalação** | hidden | joins the central to an installation: on site only |
| **Logs seriais** | hidden | raw packets and key diagnostics stay on site |
| **Bloquear central** (lock button, PIN) | hidden | locks the tablet's own screen |
| Acessos | hidden | the operator at the tablet grants access |
| Identificar | **shown** — asked to the central, which sends it (§3.3) | lights an LED, changes nothing |
| Testar (a mains unit) | **shown** — an Administrador's, asked to the central (§4.10); disabled for everyone else, with why | raises a test event, changes nothing |
| Reiniciar (any unit, and the Central's board) | **shown** — an Administrador's, asked to the central (§4.11); disabled for everyone else, with why | restarts the unit, erases nothing |
| Tornar root (the line on Rede, when the central suggests a better root) | **shown** — an Administrador's, asked to the central (§4.12); disabled for everyone else, with why | changes which unit is the root; the mesh re-forms for some seconds |
| Limites dos sensores (a unit's menu) | shown once the central sent its tables (§4.8) | opens Automação |
| Other unit actions (rename, RESET / Rearmar, silence, retire, Sincronizar com a placa) | hidden | rule 2: no command from a phone |
| A tap on a unit | its basics, Identificar, Testar and the Dispositivo screen, read only | — |

What cannot be mirrored, as on the tablet: survey blinks, setup, button hold — they never cross the
wire (see the header of `device_led_provider.dart`). The **IDENTIFY blink** is mirrored: the
tablet starts it on the root's ACK, which is not a tick, so it travels as an event (§3.3).

Principal's counters and its last events come from the retained `alarm` message (§4.5, 2026-11-19): the phone shows them without watching. The central's battery and temperature are placeholders on the tablet too.

---

## 6. Cost

A 50-unit site moves about 3 frames per second (mains units every 15 s, detectors every 60 s).

| | Messages | Data |
|---|---|---|
| Nobody watching | 0 — plus one retained `alarm` message per alarm, per reset and per reconnect of the central | 0 |
| One phone watching, per hour | about 14,000 from the central, the same number delivered to the phone, 120 pings | about 2 MB |

AWS IoT bills per message (about US$ 1 per million, to be confirmed on the bill), so one hour of
watching costs about three cents; a second phone on the same central adds only its deliveries.

---

## 7. Cloud changes

| Change | Repository | Live in AWS |
|---|---|---|
| **Central policy**: publish on `state`, `frames`, `ota`, `ota/*`, without retain | done (`lambda/central/policies.mjs`) | **applied 2026-10-03** (`Central_central-002` v7, `Central_central-003` v8) |
| **Rule `telemetry_2` disabled** | — | **applied 2026-10-03** |
| **Central policy**: publish **and retain** on `alarm` | done (`lambda/central/policies.mjs`) | **applied 2026-10-03** |
| **Central policy**: publish **and retain** on `test` (§4.7) | done (`lambda/central/policies.mjs`, 2026-10-14) | **applied 2026-10-14** with `tools/cloud_test_topic_policy.sh` (`Central_central-003` v11, `Central_central-002` v10). It had to go BEFORE the build of 2026-10-14 reached a tablet — without it the tablet is dropped the moment it connects (it publishes `test` right after `alarm`), reconnects and is dropped again: seen on the bench 2026-10-14 as "wifi: limited" flapping |

**A policy goes live before the build that needs it:** AWS IoT closes the connection of a client
that publishes where its policy does not allow. A tablet whose build publishes a topic its policy
lacks is dropped, reconnects and is dropped again — its presence flaps and nothing of the cloud
works until the policy is updated.

**Seen 2026-10-03, not fixed:** the live `Central_central-002` does not allow `storage` (the
repository's builder and `Central_central-003` do). A tablet signed in as central-002 is dropped
each time it publishes its storage snapshot.

Why the rule goes: it copies every MQTT message of the account (`FROM '#'`) into the `Telemetry`
table under one fixed key, and each row wakes a lambda that only logs it. Nothing reads that table.
With the mirror it would have stored and billed every frame batch.

Both live policies already hold five versions (the AWS limit), so the oldest one is deleted before
the new version is created.

**Automação from a phone (§4.8, 2026-12-16): no cloud change** — it rides `{id}/state` and
`{id}/cmd/{user}`, both already allowed.

Not needed: any change to the user policies (`Access_…`, `SempreIoTCognitoPolicy`) or to the access
lambdas.

Left for later: an IAM user with limited rights for cloud administration (today the root user).

**2026-10-05 (OTA through the Internet), applied with `firmware/tools/ota_cloud_setup.sh`:**
- `Central_*`: Subscribe + Receive on `sempreiot/releases/*`. Also in `lambda/central/policies.mjs`.
- `SempreIoTCognitoPolicy`: Publish on `topic/*/cmd/${cognito-identity.amazonaws.com:sub}` (§4.6).
- The identity pool's role: read the release images (each central only its own private folder).
- The release script publishes as the person who runs it (`aws login`).

---

## 8. Open decisions

| # | Question | State |
|---|---|---|
| D1 | Alarms with nobody watching | **Decided 2026-10-03: always published, retained** (§4.5) |
| D2 | The menu of §5 | **Decided 2026-10-03: Instalação, Logs seriais, Bloquear central (and Acessos, unit actions) are hidden** |
| D3 | Do access levels (1–4) change what a user sees, and who may Identificar? | Open — every accepted user sees the same and may identify. (Starting an update or a test, and Testar of a unit, are an Administrador's: §4.6, §4.9, §4.10) |
| D4 | A history of frames in the cloud (replay, audit) — needs always-on publishing and its cost | Open — none |
| D5 | A notification on the phone with the app closed (push) when an alarm latches — needs a cloud rule on `alarm` and a push service | Open — today the alarm is shown when the app is opened |

---

## 9. Build order

1. **This page and the cloud permissions.** Done 2026-10-03.
2. **Live map and alarms.** Central: watch list, `state`, `frames`, `alarm`
   (`central_mirror_publisher.dart`). Phone: the tablet's shell inside a central, Principal /
   Dispositivos / Rede fed by the mirror, the reduced menu, the alarm banner and badge
   (`central_mirror_viewer.dart`). Format: `central_mirror_codec.dart`; tests:
   `test/central/central_mirror_test.dart`. **Seen working on a tablet and a phone,
   2026-10-03.**
3. **Updates and who is watching.** `ota`, `ota/history`, the phone's view-only "Atualizar
   dispositivos"; the eye on the tablet; the per-minute message count. Seen working 2026-10-03.
4. **Identificar from the phone**, and the IDENTIFY blink mirrored (§3.3). **In code 2026-10-03,
   not run on devices yet.**

5. **Releases and the Internet update from a phone** (§4.4, §4.6). **In code 2026-10-05**, not run
   on devices yet.
6. **Testar one unit from a phone** (§4.10), and the list of users read before a request is
   refused. **In code 2026-11-05**, tested in the app's suite, not run on devices yet.
7. **Reiniciar one unit from a phone** (§4.11), with `COMMAND RESTART` in the three firmware
   images. **In code 2026-11-13**, tested in the app's suite, firmware built; not run on devices yet.
8. **The better root, suggested and approved** (§4.12), with `BOARD_RSSI` and `COMMAND ROOT_TAKE`
   in the node and board images. **In code 2026-11-13**, tested in the app's suite, firmware built;
   not run on devices yet.
9. **Automação from a phone** (§4.8). **In code 2026-12-16**, tested in the app's suite; not run on
   devices yet.
