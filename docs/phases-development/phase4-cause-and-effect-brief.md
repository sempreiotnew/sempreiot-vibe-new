# Phase 4 brief — Zonas, Endereçamentos, Causa e efeito (linked devices), island transport, multi-central

_2026-10-28. Planning only: no code exists for anything below. Authority: below the protocol and the
blueprint; this file records the decisions taken in the planning sessions of 2026-10-28, what is
deliberately deferred, the phases, and the list of decisions still owed by the product owner.
Sibling briefs: `phase2-leaf-brief.md`, `phase3-ota-brief.md`. The reference registers the rows
(`docs/sempreiot-system-reference.md` §3.5 rows 5.10–5.14, §3.2 row 2.9).
**Updated 2026-11-30:** §9 — outputs only react, user-set sensor limits, user-made Ações, the
configuration screens (mockup), the delivery slices and OTA; still planning only._

---

## 1. What the product owner asked (2026-10-28)

1. Any product can be a **NODE or a LEAF** depending on how it is powered (a smoke detector on mains
   is a node, on batteries a leaf). A factory decision at the first flash.
2. Three pieces of information on every device: **Nome** (name), **Endereçamento** (where it is, e.g.
   "1º andar") and **Zona** (a group that is triggered together, e.g. "Zona de portões" — in a fire,
   zone 1 opens every door). Screens filter by zona and endereçamento; both are manageable.
3. **Linked devices**: the installer decides who triggers whom — this detector sounds these sirens,
   an alarm in this zone triggers that zone. A panel on the tablet (and remotely) to set it up.
4. **Communication between centrals**: two blocks, one central each; an alarm in block 2 sounds the
   sirens of block 1. By the mesh when the two sites' devices can hear each other, by the internet
   over long distances.
5. **Internet as the gap filler**: a device that neither wiring nor any Wi-Fi signal can reach joins
   the central through the internet. Not a channel commitment on the main mesh.

## 2. Decisions (2026-10-28)

### 2.1 Family at the factory (item 1) — no new mechanism

1. **The family is the image, chosen at the factory** (`tools/flash.sh node|leaf --model …`), exactly
   as reference §2.1 already says. A product that exists in both families has **one model string per
   family** (today: `SIOT-SMOKE-AC-01` node `0x0205`, `SIOT-SMOKE-01` leaf `0x0301`).
2. **The behaviour is one feature component compiled into both images** (`siot_sensing` when it
   comes), written image-agnostic from day one. The features contract (`firmware/components/features/README.md`)
   already allows it.
3. **The decision is final in the field.** Cross-family OTA is refused by design; changing a unit's
   family is a cable flash. Written on the product pages when they are updated.
4. **No runtime choice by the ACOK pin.** One image with Mesh-Lite and the deep-sleep leaf stack
   breaks "family = image" (OTA) and the 1.75 MB image cap.
5. Catalogue rule to add in reference §2.1: sibling models (same sensor, two families) are listed
   side by side and share the app's 3D model and display name.

### 2.2 Nome, Endereçamento, Zona (item 2)

1. **The units store none of this.** Name travels in `NAME_ANNOUNCE` as today (Case A needs it: the
   unit announces its own name so the board's roster never depends on the phone). Endereçamento and
   Zona live **only in the board's tables and on the tablet**. No node or leaf firmware change.
2. **Both are ids behind names.** The user types and sees names; the system keys everything by an id
   (`u16`, `0` = none). Why not strings on the wire: a rename would mean re-sending `SET_DEVICE` to
   every unit of that zone, and a rule keyed by text breaks on a typo or a rename. With ids a rename
   touches one row and every device, filter and rule follows. The number is never shown.
3. **Two label tables on the board**, `zones` and `addresses`: `{id u16, name ≤ 32 bytes}`, created,
   renamed and deleted from the tablet, pushed to it in a paged uplink frame like `DEVICE_TABLE`, so a
   replacement tablet recovers them with the roster (blueprint rule 5). The device table gains
   `zone_id u16` and `address_id u16` per entry.
4. **Setup asks for what the installer knows at that moment:** name mandatory (default: product +
   sticker id, one tap), endereçamento **optional** from the installation's list or typed, **zona
   not asked** (it is a design decision that belongs with the rules, on the tablet). Everything can be
   set and changed later on the tablet, always. The phone keeps endereçamento in its installation
   record / work log and it reaches the board through the enrolled list or the tablet, never
   through the unit.
5. **Today's 16-byte `zone` string in `NAME_ANNOUNCE`** becomes the **endereçamento by name** the
   installer typed at setup (protocol §7.11 ADDRESS; decided 2026-10-28 after the first bench run: an
   endereçamento typed at setup must show on the tablet without any further step). The board resolves it
   to a label id — creating the label when new — and sets it only while the unit has none; the tablet's
   `SET_DEVICE_IDS` always wins. In `SET_DEVICE` / `DEVICE_TABLE` the slot is *reserved* (length 0). The
   devtab / `SET_DEVICE` code that handled the string is **replaced** by the id handling (no dead code).
6. **The board's device-table record gets a version byte.** A board that boots a firmware with a newer
   record version **drops the table and rebuilds it** from what it hears; the tablet's existing
   "Reenviar nomes à placa" restores names, endereçamentos and zonas. No migration code, ever. Nothing
   has shipped, so no cable flash is needed either.
7. **Endereçamento stays ≤ 32 bytes as a label**; the per-unit cost is 4 bytes (two ids) against the
   17 the zone string cost.
8. Managed lists on the tablet: a **Zonas** screen and an **Endereçamentos** screen (create, rename,
   delete, assign units); filters by either on **Dispositivos** and **Rede**; both in the cloud mirror
   `state` message; both in the walk-test report; the OTA rollout filter gains `4 = one zone id`
   (`2 = one zone string` stays for old boards).

### 2.3 Causa e efeito — linked devices (item 3)

Name: **Causa e efeito** (the industry term; inspectors ask for the cause-and-effect matrix). Not a
"developer panel": the user is the installer at commissioning, the operator reads it.

1. **A rule = causes → effects.** A cause is an ALARM from **a unit, a zone, or anywhere**; an effect is
   an action on **a unit, a zone, or everything**. Actions start with **sound** (siren); the same model
   later covers a relay on the I/O module, the doors of a zone, a push to the phones, and an alarm
   forwarded to another central.
2. **Rules are stored and executed on the board.** The board is the certified control unit: the site
   must behave with the tablet unplugged and the internet down. On every authenticated ALARM the board
   resolves the matching rules and sends `COMMAND SOUND` (to be defined — the slot exists in protocol
   §7.6) to each effect with `F_ACK_REQ` and the downlink retry (§9.1).
3. **A safe floor the rules can never remove:** with **no rules, or with the board dead, every siren
   sounds on every authenticated alarm** it overhears (blueprint §6.3 rule). Rules only refine the floor.
   *(Recommended; owed by the product owner — §6 D1.)*
4. **Each effect unit holds its own expanded cause list** (MACs), pushed by the board whenever a rule
   or a zone changes (`SET_LINKS`, new COMMAND). A siren reacts to an overheard alarm from a linked
   unit with the board dead; the unit never needs to understand zones. *(Superseded 2026-11-30,
   §9.11: with the board dead **every** siren sounds on **every** alarm — the §14.1 floor; the list is
   the fast path while the board is alive.)*
5. **Rules are evaluated by the board that owns the effects; causes may be remote.** "Alarm in block 2
   sounds block 1" is a rule stored on board 1 whose cause is *(central 2, zona Portões)*. Board 2 never
   commands block 1's sirens; it only forwards its alarm events (unit MAC + zone id) to anyone paired
   with it. **Fixed now so the local engine is the complete engine**: every selector carries a
   `central` field (`0` = this central; the board's MAC otherwise), zone ids are per central (a remote
   zone is the pair central + zone). Local code ignores a non-zero central.
6. **Editing:** rules are edited on the tablet behind the installer PIN (Nível 4), every change
   audited; the operator reads. **A remote Administrador may edit too** (decided 2026-10-28, the third
   exception to mirror rule 2 after Identificar and the Internet update): the phone publishes on its own
   `{id}/cmd/{user}` topic, AWS proves who, the tablet checks the level and applies the change to the
   board, the board confirms. Conditions: the central must be online (a change with the central
   offline is **refused with a message, never queued**), the tablet shows who changed what, the matrix
   on the phone shows the rules **as the board confirmed them**, never as submitted.
7. **Two views of the same rules:** the **matrix** (causes as rows, effects as columns, a tick per
   link; what inspectors expect and what goes in the PDF) and the **map** (tap a detector → its effects
   light up; tap a siren → what triggers it).
8. **Every effect is confirmed on the map by the unit's own ACK**, like commands today (✓ board, ✓✓
   unit), so a siren that did not respond is visible.
9. **A rule that points to a unit or zone that no longer exists is shown as a fault**, never silently
   dropped. Forgetting a unit that a rule names asks for confirmation.
10. **Scope by version:**
    - v1: immediate rules, unit/zone → unit/zone; the floor; the per-unit cause list; matrix + map;
      the audit; remote edit.
    - v1 also: **templates** (evacuação geral · por zona · por andar) — one tap gives a sane
      configuration before the installer refines it.
    - v1 also: **dry run** — "o que acontece se este detector alarmar?" lights the effects on the map
      and blinks the real units with `IDENTIFY`, sounding nothing; and a **real test** that drives the
      sirens, logged like the system test (`SystemTests`-style row).
    - later: delays before general evacuation, **double knock** (two detectors of one zone), day/night
      modes — all capped by the standards, so they come with the compliance review.
    - later: cross-central causes (§2.5).

### 2.4 Internet as the gap filler — the island transport (item 5)

1. **No uplink on the board, no channel commitment.** A unit that no mesh signal reaches does not need
   the mesh channel at all. It joins the **customer's Wi-Fi router** as a Mesh-Lite island (the mode
   Mesh-Lite was built for: router = the customer's SSID), on the router's channel. Its children and its
   leafs hang on it as usual (leafs learn the channel from the parent ACK).
2. **The island root tunnels SAFR frames over MQTT** (AWS IoT, TLS) to the central: the tablet
   subscribes and injects the frames into its pipeline as if they had arrived by USB, and sends downlink
   back the same way. SAFR stays end-to-end authenticated inside the tunnel (blueprint rule 7). The
   tablet is the junction and **re-injects every island frame to the board over USB** (§7 R3), so the
   board holds the whole site and its rules fire for island causes and island effects alike. With the
   tablet unplugged the island is unreachable, which is the supplementary nature of this path.
3. **An island is an installer's choice, never automatic**: provisioning gains optional
   `router_ssid` / `router_psk`, and a unit so marked uses the router, not the board's AP. A unit in
   reach of both must not flap.
4. **Supervision unchanged:** when the internet drops the island goes missing in 45 s and raises a
   trouble; its sirens keep sounding on local alarms (the floor). The island is a *supplementary* path.
5. **The same tunnel is the long-distance path between centrals** (§2.5).
6. **Cloud identity for the island root**: a per-unit identity (factory step or provisioned by the
   phone) and an IoT policy that allows only its central's tunnel topics — designed with the lambda.

### 2.5 Multi-central (item 4) — **deferred**

**Deferred on 2026-10-28: only one board exists on the bench.** Nothing is built; the design is
recorded so the local phases carry what it needs (§2.3 item 5: central field in every selector, the
board MAC as central identity, per-central zone ids, forwarded alarm events carry MAC + zone id).

When it returns, the two paths as discussed:

- **By the mesh, when any node of one site hears any node of the other:** **ESP-NOW** between the two
  meshes (connectionless, runs beside the mesh, already used by leafs). A border node of site B hands
  the frame to a node of site A, which injects it into its own uplink. Discovery reuses the survey
  probe with a new `purpose`. Needs: both sites on the **same Wi-Fi channel** (one radio cannot listen
  on two channels; the installer's choice, not an external router's), a shared SAFR key or a pair key
  pushed by both boards, a `PEER_EVENT` message with dedupe, supervision of the peer path ("bloco 2
  inalcançável"). No new hardware.
- **By the internet, long distance:** the MQTT tunnel of §2.4, central to central.
- **Wired peer link** (RS-485 / Ethernet on the board PCB, the certifiable path networked panels use):
  a PCB note for the future, not planned.

**Bench prerequisite:** a second board (and a second tablet or the phone mirror).

## 3. What exists already (nothing below is new work)

- Family = image, model per product, pin map per model, images refuse a foreign model (reference §2.1).
- `name` + `zone` strings on the wire and in the board's table (`NAME_ANNOUNCE` §7.11, `SET_DEVICE`
  §7.6, `DEVICE_TABLE` §7.12), the installation's `zones` list on the phone, the wizard's name + zone
  step, "Reenviar nomes à placa".
- `COMMAND` downlink with the unit's own ACK, retries (§9.1), ticks on the map; `IDENTIFY`.
- The cloud mirror, the watch rule, `{id}/cmd/{user}` with AWS-proved identity and the Administrador
  check (OTA internet plan D7/D8); the audit trail.
- Mesh-Lite NAT on every node; `esp_modem`, `iot_bridge` already dependencies of the node image.
- ESP-NOW survey probe / offer with a `purpose` byte (§7.14 / §7.15).

## 4. Protocol additions — **written 2026-10-28 as revision 3.8** (`docs/safr/protocol-safr-v3.md` §14, §7.6, §7.11, §7.12, §13.6)

_The table below was the to-do list; the protocol is now the authority for every layout. Differences from the
table: `SOUND` is `COMMAND 0x06`, `SET_LINKS` `0x1E`, labels `0x20–0x22`, rules `0x23–0x25`, `LABEL_TABLE`
`MSG_TYPE 0x16`, `RULE_TABLE` `0x17`, `DEVICE_TABLE` `format = 2` adds `ZONE_ID ‖ ADDRESS_ID ‖ LINK`; and
**`SET_DEVICE` is unchanged** — a unit's ids go in the new board-only `SET_DEVICE_IDS` (`0x26`), because
the node firmware rejects a `SET_DEVICE` with extra bytes and because assigning a zone must never send a
frame into the mesh or wake a detector._

**Phase A, board side — coded 2026-10-28:** `siot_labels` (two NVS blobs, revision per kind), the device-table
record v3 (version byte, ids, link, no zone string; records of another version dropped on load),
`DEVICE_TABLE` format 2 + `LABEL_TABLE` after it, `SET_DEVICE_IDS` / `SET_LABEL` / `DEL_LABEL` (refused
while a unit uses the label) / `GET_LABELS`, OTA filter 4; the zone slot sent empty everywhere. Board, node and
leaf build; 66 host tests pass (`test_labels.c` new). Nodes and leafs untouched.

**Phase A, app side — coded 2026-10-28:** schema v15 (`DeviceLabels`, `zoneId` / `addressId` / `linkKind` per unit, the
zone string column dropped), `LABEL_TABLE` + format 2 in the ingest, `labelIndexProvider` naming every unit's zone /
endereçamento, the **Zonas** and **Endereçamentos** screens (drawer; create / rename / delete behind the PIN, delete refused
while a unit carries the label), the Dispositivo screen's "Zona e endereçamento" picker (`SET_DEVICE_IDS`), Dispositivos
search + filter chips by zona / endereçamento, "Reenviar nomes à placa" resending labels and ids too, the mirror carrying
both names, the wizard's step 3 = name + optional endereçamento (zone left to the tablet; the phone's installation list
renamed `addresses`, old records read). `flutter analyze` clean, 744 tests pass (`safr_v38_labels_test.dart` new).
**Not in this slice:** a zona / endereçamento filter on the Rede map; the OTA screen offering filter 4 (the board supports it);
the walk-test report (not built yet). *Bench 2026-10-28:* steps 2–5 passed; the popover gained ENDEREÇAMENTO / ZONA and lost
the heartbeat monitor, the map labels units by endereçamento, each label opens its devices; an endereçamento typed at setup
now reaches the board through the unit's announce (protocol §7.11 ADDRESS) and the phone's `/enroll` list. **Bench order:** flash the board first — a v3.8 tablet on a pre-v3.8 board gets v3.2
device-table pages (no product fields) and its label commands would be relayed into the mesh.

| Item | Where | Note |
|---|---|---|
| `COMMAND SOUND` | §7.6 | pattern, duration, `SILENCE` interaction (§7.1.4); unit ACK |
| `SET_LINKS` (board → unit) | §7.6 | the unit's expanded cause list (MACs); stored in the unit's NVS; replaces, never appends |
| `SET_LABEL` / `LABEL_TABLE` | §7.6 / new uplink | board-only; `kind` (zone / address), `id`, `name ≤ 32`; paged like `DEVICE_TABLE` |
| `zone_id u16 ‖ address_id u16` | §7.12 `DEVICE_TABLE` entry | appended; `format = 2` |
| `SET_DEVICE` v2 | §7.6 | `mac ‖ name ‖ zone_id ‖ address_id` (string zone slot reserved, length 0) |
| `SET_RULE` / `DEL_RULE` / `GET_RULES` / `RULE_TABLE` | §7.6 / new uplink | selector = `{central[6] ‖ kind u8 ‖ id}`; causes × effects; paged |
| `NAME_ANNOUNCE` zone slot | §7.11 | *reserved*: senders put length 0, receivers ignore |
| OTA filter `4 = one zone id` | §13.6 | `2` stays for the string |
| Device-table record version | board NVS (`siot_devtab`) | not on the wire; documented in `docs/devices/board.md` storage |
| Island tunnel topics | `docs/cloud/central-mirror.md` §2 | `{id}/mesh/up`, `{id}/mesh/down` (names to settle), QoS, policies |

## 5. Phases (each ends with something you can see on the bench)

| Phase | Content | Firmware | App | Bench exit |
|---|---|---|---|---|
| **A — Zonas e Endereçamentos** | label tables on the board, ids in the device table, record version byte, wizard change, Zonas / Endereçamentos screens, filters, mirror, report, OTA filter 4 | board only | yes | rename a zone on the tablet, every unit of it follows; replace the tablet, "Reenviar" restores all; filter the map by zona |
| **B — Siren + Causa e efeito** | `siot_siren` (sounder, `SOUND`, the floor), rules engine on the board, `SET_LINKS`, Vínculos matrix + map, templates, dry run, real test, audit, remote edit | board + node | yes | one detector, two sirens: a rule sounds only the linked one; board unplugged → both sound (floor); dry run blinks without sound; a phone edits a rule and the tablet shows who |
| **C — Island transport** | SAFR over MQTT on the node (island root), tunnel in the tablet, island provisioning, cloud identity + policy | node | yes | a node on the bench router, no mesh path, shows online on the tablet, alarms, is commanded; internet cut → missing in 45 s, siren still sounds locally |
| **D — Multi-central** | **deferred** (§2.5) | — | — | needs a second board |

Order: A → B → C. C and B are independent in code and may be swapped if a siren PCB is late.

## 6. Decisions owed by the product owner — **recommendations adopted 2026-10-28** (the user: "follow the recommended decisions for now, later we may modify them")

| # | Question | Recommendation |
|---|---|---|
| D1 | With the board dead, or with no rules: do sirens sound on **any** alarm, or only on linked ones? | any alarm (fail-safe floor); rules refine |
| D2 | Rule shape confirmed: causes = unit / zone / anywhere; effects = unit / zone / everything? | yes |
| D3 | Is a unit without a zona allowed to count as installed, or is zona mandatory before commissioning ends? | allowed; the walk-test report flags "sem zona" |
| D4 | May one unit belong to more than one zona? | no in v1 (one `zone_id`); zones are exclusive like panel zones |
| D5 | Remote edit of rules by an Administrador: confirmed? | yes, with §2.3 item 6 conditions |
| D6 | Endereçamento: a flat list ("1º andar") or hierarchical (bloco / andar / sala)? | flat list in v1 |
| D7 | Both blocks on one Wi-Fi channel is acceptable for the mesh bridge (when multi-central returns)? | yes |
| D8 | Who may use the customer's Wi-Fi for an island: any installer, or a decision per site? | installer, per unit, written in the report |

## 7. Open risks

- **R0 — one root session on the board** (found on the bench 2026-10-28): the board's TCP listener keeps a single root; with two level-1 units (the far unit hears the board's AP but not its sibling, so Mesh-Lite's fusion never demotes it) the two roots replace each other on the board. The tablet now shows both as ROOT; the board must accept one session per level-1 unit and send the downlink through all of them. Not in Phase A; before Phase B's bench.

- **R1 — TLS heap on an N4 island root** carrying children, NAT and the tunnel. Measure early (Phase C
  step 1); it decides whether islands need the N8R8 (reference §4.1 "if the heap test fails").
- **R2 — AWS IoT message cost** for an island at 250 units × 4 heartbeats/min. The island root should
  batch heartbeats into one message per interval.
- **R3 — settled 2026-10-28: the board sees every island frame.** The tablet re-injects each frame
  that arrives through the tunnel to the board over USB, and relays the board's downlink for island
  units back through the tunnel, so the board holds the whole site and runs every rule: an island
  detector sounds the main building's sirens and the other way round. Open detail: the board must
  tell an island unit from a mesh unit in its table (a flag per entry) so it does not try to reach it
  down the mesh.
- **R4 — Sound pattern and delays** are standard-bound (temporal-3, EN 54-3, capped delays); verify
  against purchased editions before the compliance review (reference §4).
- **R5 — Rules referencing retired / forgotten units** (§2.3 item 9) must be visible on the tablet and
  on the phone; never dropped by a sync.
- **R6 — Delivery with the Central dead** (found 2026-11-30). An ALARM travels **up** the tree
  (unicast) and stops at the root; nothing in the protocol made a mains unit on another branch
  "overhear" it, so with the board dead most sirens would never hear most alarms. Fix in §9.11 (the
  root reflects every ALARM down the tree). Depends on the v3.14 `HELD` behaviour (the tree stays
  whole when the Central is off), **written but not yet run on units**. First thing proved in slice 2.
- **R7 — Alarm → siren time.** Alarm up to the Central, `SOUND` down with retries, or the reflected
  alarm: seconds, unmeasured. The standards set a maximum (to look up with R8). Measured on the real
  bench mesh in slice 2, from the farthest unit.
- **R9 — The board's NVS partition is 24 KB** (`partitions_board.csv`, `nvs` 0x6000), shared by Wi-Fi,
  up to 120 device records (3 NVS entries each), the two label tables and, from slice 1, the limit
  table (≈ 2.6 KB full); rules and Ações will add more. At full capacity it may not fit. Measure free
  entries on the bench with a full table; growing the partition changes the partition table, which
  is a **cable flash** of every board — decide before production, not after.
- **R8 — The certification standard is unknown** (phase 5 brief O1). User-edited rules, conditions
  (SE), user actions, delays and the outage behaviour are all bounded by it (EN 54-2 / UL 864 and
  the sounder standards). Answer before slices 3–4 are coded.

## 8. Deliberately not done in this phase

- Multi-central (§2.5): no second board. Design points that it needs are carried (§2.3 item 5).
- Wired peer link: PCB note.
- Runtime family choice by the power pin (§2.1 item 4): rejected.
- An uplink (STA / Ethernet / 4G) on the board: not needed by any item above; the board stays AP-only.
- Delays, double knock, day/night: later rows of Causa e efeito.

---

## 9. Planning session 2026-11-30 — outputs, sensor limits, Ações, the configuration screens

_Planning only: no code, no protocol text yet. **Decided** = the product owner said it; **adopted** =
recommended in the session and not contradicted, to confirm before the protocol revision (§9.7).
Mockup: the Design canvas "Configuração do sistema" (claude.ai artifact
`NEs9pDzyPFZatAZdYLrpSG`, private to the product owner): boards 1 Zonas, 2 O que acontece, 2b Matriz,
2c Ações, 3 Limites dos sensores._

### 9.1 Decided by the product owner

1. **Everything works offline — never forget it.** The full path is tablet → Central (USB) → units
   (mesh). Zones, rules, Ações and limits are stored and executed on the Central and, where a unit
   must act with the Central dead, on the unit. A remote edit from a phone is an extra: refused with
   a message when the Central is offline, never queued, never required.
2. **Only output devices react to an event** (sirens now; the I/O module, its relays and doors later).
   Detectors, push-button stations and sensors are causes only.
3. **Start with sirens.** The I/O module and doors come when their device definitions exist
   (catalogue `0x0203` `SIOT-IO-01` is identity only).
4. **No buzzer or siren hardware yet.** Slices 2–3 (§9.5) are bench-tested by *seeing* the effect,
   not hearing it: the tablet shows which outputs the Central commanded and each one's own ACK
   (✓ Central, ✓✓ unit), and the unit reports that it is sounding. Optional on a devkit: the sounder
   output wired to a plain LED or read with a meter — never the status RGB LED (one LED language,
   CLAUDE.md).
5. **Users set minimum and maximum temperature and humidity** themselves, per zone and per device.
6. **Users create their own actions** ("labels with behaviours"), §9.3.
7. **A self-service configuration area on the tablet** (the "dash"), §9.4.
8. **Every image reaches the units by OTA** (§9.6).

### 9.2 Adopted — zones, limits, confirmations

1. **Multiple zones per unit: not needed.** A unit keeps one zone (D4). An output that reacts to
   several zones gets several rules ("alarme na Zona A → sirene do corredor", "alarme na Zona B →
   sirene do corredor") — the many-to-many lives in the rules, as on a classic panel's
   cause-and-effect matrix. Real multi-membership would change the board's device record, the
   `DEVICE_TABLE` frame and the app schema; only if a case appears that rules cannot cover.
2. **The fire heat alarm stays fixed and locked**: 57 °C and 8 °C in 60 s (phase 5 brief §4.2–4.3),
   on every detector, shown with a lock on the Limites screen. User limits **only add** warnings,
   they never relax or disable the fire alarm. Caps: maximum ≤ 55 °C (above it the fire alarm
   already acts), humidity maximum ≤ 95 % (above it `SENSOR_WET` already acts).
3. **A user limit is not a fire alarm.** Crossing it raises a new event, "Fora do limite"
   (temperature or humidity, high or low), of severity **ALERT** (`0x02`, not latched, protocol
   §7.1). What it triggers is chosen in the rules (a cold room must not evacuate the building).
   This changes phase 5 brief §3.2 item 4 for user limits only; the fire thresholds stay in the
   firmware.
4. **Limits are stored and checked on the unit.** The Central keeps the table (per zone, per device
   override), pushes each unit its effective limits, and keeps the copy so a replacement tablet
   recovers them. A unit checks them on every reading, Central dead or not; a battery unit gets
   them and checks them on its 60 s wake.
5. **Every screen shows the configuration as the Central confirmed it**, never as typed: "Enviando à
   Central…" → "✓ Confirmado pela Central"; for limits a second step for the units ("bateria recebe
   ao acordar, até 60 s") and, since 2026-12-08, a sheet that lists every device of the save with one
   check (the Central is sending it) and two (the device confirmed), "Tentar de novo" for a device
   that did not confirm in 90 s (mains) / 150 s (battery) — `docs/others/app-sempreiot-central.md`.
6. **The real 3D models** (`DeviceModelAvatar`, `assets/models/`) draw the units on these screens,
   not generic icons.
7. **Doors, when they come:** the lock wired fail-safe (opens when power is cut — firmware alone
   cannot guarantee it); unlocked until `RESET`, never relocked by `SILENCE`; only mains units drive
   doors; "unlocked" on the map only from the unit's ACK (and a door-contact input if the hardware
   has one). The `RELAY` action (`ACTION 2`, §14.3) is already reserved.

### 9.3 Adopted — Ações (user-made actions)

1. **An action is a name for something the device already knows how to do**, built from fixed
   pieces. Users cannot invent a new behaviour: the siren plays only the patterns its firmware knows.
2. **Built-in, locked, never deleted:** "Tocar evacuação" (temporal-3, until `RESET`) and "Alerta
   contínuo". **The evacuation pattern is reserved to fire**: a user-made action cannot use it
   (NFPA 72 / ISO 8201 temporal-3, EN 54-3 — verify editions, R4).
3. **User-made:** name ≤ 32 + device kind (sirene now; saída do módulo I/O later) + sound (alerta
   contínuo · bipe curto) + duration (até o RESET · 10 s · 30 s · 2 min · 5 min). Later, with the
   compliance review: delay before sounding, relay modes (travar / destravar, pulso).
4. **Stored on the Central** as a third table beside zones and endereçamentos (id behind a name,
   paged to the tablet, revision counter); a rule's `ACTION` names an action id. The Central
   translates the action into `SOUND MODE ‖ DURATION_S` (§7.6 `0x06`), so **a user-made action needs
   no node firmware change**.
5. Deleting an action is refused while a rule uses it (like a label in use). `SILENCE` and `RESET`
   stop any action, always.

### 9.4 The configuration screens (tablet, Nível 4)

One area, **Configuração do sistema**, four tabs; the header always says whether the Central is
connected and that the internet is not needed. No dialogs on the central (inline panels only).

| Tab | What the user does |
|---|---|
| **Zonas** | create / rename zones; tick the units of a zone (a unit in another zone moves); filter Todos / Detectores / Saídas; pick on the map; "sem zona" warning (they stay under the floor; the report flags them) |
| **O que acontece** | rules as sentences: QUANDO *[alarme de incêndio · fora do limite · botão de emergência]* em *[zona · qualquer lugar · um dispositivo]* → ENTÃO *[saídas: zona or unit — only output devices are offered]* → *[ação]*; on/off per rule; "Testar sem som" (IDENTIFY blink); templates; "Salvar na Central"; the safety floor explained on screen. **Matriz** view: rows = causes (one per rule, with its status), columns = outputs (+ the future doors column), each cell says what happens (Evacuação / Alerta / a user action; dashed = not on the Central yet; grey = rule off), a tap opens the rule; a bottom row counts the rules per output and flags an output no rule triggers; export to the report (PDF) |
| **Ações** | the built-in actions (locked) and the user's own, §9.3; "Usada em" lists the rules |
| **Limites dos sensores** | per zone a default, per device an override ("limites próprios" / "voltar ao padrão"); temperature and humidity min/max with −/+ and on/off; the locked fire row; the last hour's chart with the limit lines |

### 9.5 Delivery slices (replaces the order of §5 B)

Each slice: protocol text → firmware + host tests → app → bench, and works on its own. Drawing the
screens first is the mockup; coding the screens before the firmware is not done — they would show
confirmations that do not exist, and the firmware's limits shape them.

| # | Slice | Firmware | App | Bench exit |
|---|---|---|---|---|
| 0 | Plan | — | mockup final | §9.7 answered; protocol revision written |
| 1 | Sensor limits | node + leaf store and check min/max, "Fora do limite" ALERT; the Central keeps the table and pushes it | Limites tab, limit lines on the chart, events | internet off: set 25 °C on the tablet, warm the sensor by hand → the warning on the tablet; a battery unit takes the limit on its next wake |
| 2 | Siren + floor + outage | **first** the root's alarm reflector (§9.11) and the outage floor; then `siot_siren`: `SOUND`, `SILENCE`, `RESET`; LED language + app mirror | the siren on the map, the real test | **Central unplugged → a detector on another branch alarms → every siren reacts**, time recorded from the farthest unit (R6, R7); with the Central: any alarm → the siren is commanded and ACKs (seen on the tablet, §9.1 item 4) |
| 3 | Rules + matrix | the rules engine on the Central, `SET_LINKS` | O que acontece (sentences, Matriz, editor, test without sound), templates, audit | §5 B exit, seen rather than heard |
| 4 | Ações | the Central only (action table, translation into `SOUND`) | Ações tab | a user action is commanded with its pattern and duration |
| 5 | Online | — | the mirror carries rules, Ações and limits; an Administrador edits from a phone (`{id}/cmd/{user}`) | a phone edits a rule, the tablet shows who; Central offline → refused |
| later | I/O module + doors | needs the hardware definition | the doors column comes alive | — |

Slice 1 follows the HDC2080 work directly. Slices 2–3 need a siren PCB only for sound.

**Corrected by the product owner, 2026-12-01: "Configuração do sistema" is for the Central AND for
users.** A user (phone / web, over MQTT) gets the same tabs and the same fields as the tablet, with
the same permission level. So the remote side is **part of every slice**, not a last slice: a slice is
done when the tablet edits it offline **and** a user edits it through the Central. Row 5 above is
what remains common (who-edited audit, refusal while the Central is offline); it no longer holds the
rules, Ações and limits back. The offline rule does not change: the user's request goes to the
Central, which stores and runs everything; a screen shows "Confirmado pela Central" only from the
Central's answer; with the Central offline a user can read but not change. **Owed for slice 1:** the
user side of Zonas + Limites (today the drawer entry exists only in the central build).

### 9.6 OTA for every slice

- Order: the Central first, then mains units, then battery units (a newer tablet on an older Central
  is the known failure, §4 bench order).
- Every slice keeps old and new working together: an older unit ignores the new commands and the
  tablet says "firmware antiga", never fails silently.
- Battery units update only at ≥ 60 % on a wake; slice 1's limits need them updated.
- Watch the 1.75 MB image cap before slice 2 (siren + rules code).
- Keep the OTA path itself tested on every slice: an image that breaks OTA is a cable fix.

### 9.7 Still owed by the product owner

| # | Question | Recommendation |
|---|---|---|
| E1 | Confirm §9.2 and §9.3 as adopted | yes |
| E2 | Does a "Fora do limite" warning clear by itself when the reading is back inside the limits (with a hysteresis), or is it held until RESET? | **Decided 2026-11-30: clears by itself**, margin 1.0 °C / 3 %, every crossing in the event history (protocol §15.5). **Also decided:** the screen names are "Temperatura alta / baixa" and "Umidade alta / baixa" — "Fora do limite" is only the family's name in this brief |
| E3 | Doors: with no rules or the Central dead, do **all** doors unlock on **any** alarm? | decide with the I/O module (security vs. life safety) |
| E4 | Doors: a door unit that lost the Central — unlock or keep its state? | same |
| E5 | Doors: what relocks — only `RESET`, or also a timer? | only `RESET` |
| E6 | I/O hardware: how many relays, and a door-contact input for feedback? | needed before slice "later" |
| E7 | With the Central dead nobody can send `SILENCE`: how is a sounding siren stopped? | a long press on the siren's own button silences that siren (never clears an alarm); everything else waits for the Central — §9.11 item 6 |

**Written 2026-11-30 as protocol revision 3.17** (specified, not implemented): the limit event codes
(`TEMP_HIGH` / `TEMP_LOW` / `HUMIDITY_HIGH` / `HUMIDITY_LOW`, §7.1.2), the board → unit command
(`SET_LIMITS`, §7.6 `0x09`), the board ↔ tablet limit table (§15), `CAPS` in `NAME_ANNOUNCE` and
`DEVICE_TABLE` `format = 3` (§7.11, §7.12), the floor aligned with §9.11 (§14.1, §14.5) and the root's
alarm reflector (§14.9). **Still to write** (with slices 3–5): the cause-event field, the
conditions and the **duration** (§9.12 — behaviour already in protocol §14.10) in the RULE record, the
unit's active limit warnings in `HEARTBEAT`, the action table, the mirror messages.

Protocol additions to write in the revision (to-do list, not layouts): the "Fora do limite" event
codes; a board → unit command carrying the unit's limits; the board ↔ tablet limit table
(set / delete / get / paged table); the action table (set / delete / get / paged table) and the
`ACTION` byte naming an action id; **a cause-event field in the RULE record** (which event of the
cause fires the rule: fire alarm · fora do limite · botão de emergência; §14.3 today assumes ALARM
only) — §9.8; **capability bits in `NAME_ANNOUNCE` and the `DEVICE_TABLE` entry** — §9.9; the
mirror messages for rules, Ações and limits.

### 9.8 Device-to-device links — part of Causa e efeito, not of zones (decided 2026-11-30)

1. **A link is a rule whose sides name one device** (§14.3 `KIND 1`): "alarme em Detector — garagem →
   Sirene — garagem". A zone is only a group and triggers nothing by itself; the rules trigger, and
   either side may be one device, a zone, or everything.
2. **A linked output reacts by itself** the moment the alarm of a device in its own cause list
   reaches it (`SET_LINKS`, §14.5; the alarm reaches every mains unit through the root's reflector,
   §9.11) — without waiting for the Central's `SOUND`, and without internet. **With the Central dead
   the links do not narrow anything: every siren sounds on every alarm (§9.11, the §14.1 floor).**
3. **Only output devices react; causes never chain** (decided by the product owner: outputs only).
   An output is never a cause, so no loop (sirene A → sirene B → sirene A) can exist. The one future
   exception is an I/O module *input* (a door contact, a wired button), which is a cause like a
   detector.
4. **Changing this later is contained, not a redesign**, provided the revision carries the
   cause-event field (above): the restriction lives in the tablet's editor and the Central's
   validation, not in the stored format. Lifting it means: the output reports "I started" as an event
   (it must report that anyway for the ✓✓ on the map), the Central also evaluates rules on that
   event, a loop check refuses a rule that closes a cycle, and the editor offers outputs as causes.
   No migration, no change to the siren's firmware if it already reports that it is sounding.
5. **Screens (mockup):** the EM picker offers "Um dispositivo…" (a list with the real 3D models);
   a **Mapa** view (tap a detector → the outputs it triggers light up with the action and rule;
   tap a siren → the detectors that trigger it); a **Vínculos** section on the Dispositivo screen
   ("Este dispositivo aciona →" / "← É acionada por", how — by zone or direct — and which rule).
   **Vínculos is a section of the existing Dispositivo screen (`DeviceSettingsScreen`), not a new
   screen.** It is reached the way that screen is today — Dispositivos → tap the unit; Rede → tap
   the unit → popover → "Abrir dispositivo" — plus a "Vínculos ›" on each unit of the Zonas tab and
   "Abrir dispositivo · Vínculos" on the Mapa view. The popover may carry one line ("aciona 2
   sirenes") with the same link.

### 9.10 Conditions — SE (adopted 2026-11-30, asked by the product owner)

1. **A rule reads QUANDO … em … SE … → ENTÃO …** The SE part is optional; with more than one
   condition all must hold (E). No OU: an "or" is two rules.
2. **Condition types, v1:** *Horário* (between two times, optionally seg–sex / sáb–dom — the Central
   has the time from `TIME_SYNC` and its RTC) and *Leitura de um sensor* (a unit's temperature above /
   below a value). Later, with the compliance review: *Confirmação por 2 detectores* (double knock,
   with the standard's maximum time) and day / night modes.
3. **No condition can stop a fire evacuation.** For a fire-alarm cause the editor offers no Horário
   or Leitura (only the future double knock, standard-bound); conditions are for "Fora do limite",
   the emergency button and the user's own actions. Example in the mockup: "Fora do limite em Sala de
   servidores **SE entre 18:00 e 08:00** → aviso".
4. **Conditions are evaluated by the Central only.** A unit's own cause list (`SET_LINKS`) carries no
   conditions, so **a conditioned rule is left out of the units' lists** and acts only through the
   Central's `SOUND` (otherwise the fast path would fire it with its condition false). With the
   Central dead the floor applies (§9.11): every siren sounds on every fire alarm, conditions or not —
   the safe side, stated on the screen. The Matriz and the Mapa mark a conditioned link "· SE".
5. **Protocol:** the RULE record (§14.3) needs room for its conditions (a count and a small
   condition record: type, operands) — added to the revision's to-do list with the cause-event field.

### 9.11 A Central outage — the system keeps evacuating (decided 2026-11-30)

**Decided by the product owner: §14.1 wins.** With the Central (board) unreachable, **every unit with
a sounder sounds on every authenticated fire ALARM that reaches it** — zones, rules, links,
conditions and Ações do not narrow anything. A dead Central is itself a fault; evacuating everyone is
the safe side and does not depend on the lists being right. Protocol §14.5 ("a siren reacts to an
overheard alarm from a linked unit with the board dead") is to be aligned with §14.1 in the revision.

1. **Where everything lives, and what an outage takes away:**

   | Where | Holds | If it is lost |
   |---|---|---|
   | Tablet (database) | a copy of everything, to show and edit | nothing changes: the Central runs on |
   | Central (board, NVS) | the master: zones, rules, Ações, limits, conditions | the units fall back to the floor (below) |
   | Each output unit (NVS) | its cause list: which units' alarms trigger it, with which action — zones expanded to MACs, **unconditioned rules only** (§9.10 item 4) | the floor still applies (it needs no list) |
   | Each sensor unit (NVS) | its own min / max limits | — (it checks itself) |

2. **The alarm must reach every mains unit — the root reflects it (fixes R6).** Today an ALARM goes up
   the tree to the root and on to the Central; a siren on another branch never sees it. The root
   **re-broadcasts every authenticated ALARM down the whole tree**, with the downlink flood that
   already exists (the board's commands: broadcast to the children, each unit dedupes and
   re-broadcasts to its own — `link_mesh_node.c` "SAFD", Mesh-Lite 1.0.2
   `esp_mesh_lite_send_broadcast_msg_to_child`), deduped by `(SRC_MAC, DEV_SEQ)`. A battery
   detector's alarm enters at its parent and travels up like any other, so it is reflected too.
3. **Always on, not only during an outage.** The reflector runs with the Central alive as well: the
   path the bad day needs is then exercised every day. While the Central is alive a siren acts on a
   reflected alarm only if the sender is in its cause list (the fast path); the Central's `SOUND` is the
   second path and carries what the lists cannot (conditions, Ações with a duration).
4. **How a siren knows the Central is gone:** the root's `HELD` flag (v3.14, `PATH_ADVERT`: "the
   central is off and the tree is whole") reaches it within seconds, or no board HEARTBEAT for 3
   intervals (45 s, §9.3), whichever comes first. From then on: the floor. When the Central comes
   back, the floor ends and the Central's own state (latched alarms, `SOUND`) takes over.
5. **The floor covers fire ALARMs only** (severity 3). A "Fora do limite" ALERT or a user action sounds
   nothing while the Central is dead; the unit keeps it and reports it when the path is back.
6. **Stopping a siren with the Central dead (E7):** nobody can send `SILENCE`. Proposed: a long press on
   the siren's own button silences that siren only (it never clears an alarm; a **new** alarm sounds it
   again); everything else waits for the Central. To confirm with R8.
7. **If the tree itself breaks** (the root dies with the Central, or a branch is cut): Mesh-Lite
   re-forms on the fixed channel; if the bench shows units isolated for long, a neighbour-to-neighbour
   ESP-NOW alarm flood is added (ESP-NOW is already in every mains unit). Not designed until the bench
   asks for it.
8. **Bench proof, first in slice 2 (§9.5):** unplug the Central → trigger a detector on another branch →
   every siren reacts; record the time from the farthest unit (R7). Then the same with the root
   unplugged too (item 7). Then plug the Central back: the latched alarm is there and `SILENCE` /
   `RESET` work.
9. **On the screens:** the safety-floor note says "com a Central fora do ar, toda sirene toca em
   qualquer alarme de incêndio"; Vínculos and the Mapa do not promise that a link narrows anything
   during an outage.

### 9.9 Capabilities live in `tools/pinmap/pinmap.yaml` (decided 2026-11-30)

1. **Two kinds of information, two homes.** What a product *can do* is a factory fact per product →
   `pinmap.yaml`, next to `pins:`. What a site *wants it to do* (zones, rules, Ações, limits) is
   installation data → stored on the Central, edited from the tablet, never in a repository file.
2. **Per product in `pinmap.yaml`:** `outputs` (e.g. `sounder` with the patterns it supports by
   name — `evacuation`, `alert`, `beep`; later `relay` with a count and `latch` / `pulse`),
   `inputs` (later: `door_contact`, wired button) and `sensors` (`smoke`, `temperature`,
   `humidity`). The patterns' timings stay in the firmware's code (`siot_siren`); the YAML only says
   which ones a product has.
3. **Generated, never hand-copied:** the C table every image already gets (`gen_board_def.py`), and a
   Dart table for the app (as `tool/blender/model_factory.py` does for the 3D models), so the screens
   only offer what a device can do (only sounders as siren outputs, only relays for "destravar",
   only units with a temperature sensor on Limites). `firmware/ci/check.sh` fails when a generated
   file is older than the YAML.
4. **Each unit announces its own capabilities** (bits in `NAME_ANNOUNCE`, kept in the Central's
   device table and passed to the tablet in `DEVICE_TABLE`), taken from its own generated table. A new
   product then works with an older Central and an older tablet (OTA reaches units in any order), and
   the Central no longer needs its own copy of the catalogue to know "this unit has a sounder" (§14.6
   step 3). The product list stops drifting between reference §2.1, `pinmap.yaml`, the app's
   `safr_product.dart` and the 3D `models.json`.
5. The file keeps its name for now (renaming touches the build and the docs); `products.yaml` only if
   it starts to mislead.
6. **As built in slice 1 (2026-11-30):** a `CAPS` bit is added at run time by the feature that provides
   it (`siot_netcore_add_caps`: the sensing feature adds TEMPERATURE | HUMIDITY once its sensor answers
   at boot), so a unit never claims what its image does not run (protocol §7.11). The `pinmap.yaml`
   capability block and its C / Dart generators come with slice 2, when the outputs (sounder) need
   them.
7. **Battery units in slice 1:** the battery image has no sensing yet (phase 5 brief step 5), so it
   states no sensor bit and receives no limits; slice 1 checks limits on **mains units only**. The
   battery side (2 consecutive wakes, RTC state — already in `siot_sensing_limits`) is wired when the
   battery unit's sensing is.

### 9.12 How long the effect lasts — ENQUANTO (decided 2026-12-01, asked by the product owner)

1. **A rule reads QUANDO … em … SE … → ENTÃO … [duração].** Three choices in the editor:
   **até o rearme** (today's behaviour, the default) · **por N segundos** · **enquanto durar** (the
   output is on only while the cause lasts and stops by itself). Example: "Temperatura alta em Sala
   de servidores → liga o exaustor **enquanto durar**".
2. **SE and ENQUANTO are different things.** SE is checked once, when the event arrives, and decides
   whether the rule fires. ENQUANTO decides when the effect stops. A rule can have both.
3. **A fire alarm never uses it:** it is latched until the rearme, and nothing stops an evacuation
   by itself. The editor offers ENQUANTO for the limit warnings (§9.2 — they already send a start
   and an end, slice 1), faults, and later the inputs of the I/O devices.
4. **Run by the Central only**, offline like everything else. Behaviour in protocol §14.10: the
   Central counts who is holding each output (two zones on one relay release it at the last end);
   the output is a **lease the Central renews**, so a dead Central or a lost message cannot leave it
   on forever; the Central re-reads each unit's state from its heartbeat, so a lost "ended" is
   noticed.
5. **Limits:** a battery unit reports the end up to 60 s late; battery outputs are left out; "on
   while between 18:00 and 08:00" (the clock as the cause) is not included.
6. **Delivery:** with slice 3 (rules + matrix), where the RULE record gets the duration, the
   cause-event field and the conditions in one protocol revision. Sirens gain little from it; it
   matters with the I/O devices. No change to slice 1.
7. **Open:** an output that must stay **on** when the Central is lost (a door release) — with
   E3–E7; what happens to an output held by a unit that went offline; the lease time (bench starting
   point 120 s, renewed every 60 s). The mockup does not show the duration selector yet.

### 9.13 Rules, Ações and the sounder in one step (decided 2026-12-01)

The product owner asked for the **O que acontece** and **Ações** tabs now. A rule needs an output
that obeys, so slices 2 (sounder only), 3 and 4 of §9.5 are built together as protocol revision
**3.18**; the root's reflector and the Central-outage floor (§9.11) follow as the next step, and the
user side (phone / web) of all four tabs after that.

1. **Built:** the sounder on the unit (`SOUND`, `SILENCE`, `RESET`, its state in the heartbeat); on
   the Central the rule table and engine (fire alarms and limit warnings as causes, conditions,
   duration with holders and leases), the action table, and a report of every rule it fires
   (`RULE_EVENT`); on the tablet the two tabs (Frases, Matriz, Mapa, editor, "Testar sem som", the
   two templates). Layouts: protocol §14.3–§14.13, §7.3 `OUT_STATE`.
2. **No siren hardware:** every bench devkit (`0x02FF`) is a detector **and** a siren; it keeps the
   sounder state, reports it, and drives the product's `sounder` pin when `pinmap.yaml` has one
   (none today — add a pin and wire a plain LED to see it). Never the status LED. The tablet shows
   "tocando" from the unit's own heartbeat.
3. **One rule, up to four outputs** (the mockup's tick list), instead of one rule per output.
4. **Two durations, one meaning.** The mockup has a time on the action (Ações) and on the rule (POR
   QUANTO TEMPO). The rule's first choice is "the action's own time" — shown as "até o rearme" for
   an action that has no time; "por um tempo" and "enquanto durar" override the action.
5. **The floor while the Central is alive:** with no enabled fire rule, the Central sounds every
   siren on every fire alarm. With one or more, the rules decide — an alarm no rule covers sounds
   nothing, and the Matriz flags it. **With the Central dead nothing sounds until the reflector is
   built** (§9.11) — stated on the screen.
6. **Caps:** 32 rules, 16 user actions (the Central's NVS is 24 KB, R9).
7. **Conditions that cannot be judged are false:** a time condition before the Central got the time
   from the tablet since it started, a reading older than 120 s. Reported, never silent.
8. **A cause unit that goes offline ends its "enquanto durar"** (safe side for sounders; an output
   that must stay on is decided with the I/O devices, E3–E7).
9. **Not in this step:** the reflector and the outage floor; the units' own cause lists
   (`SET_LINKS`); the emergency button as a cause (no station yet); "confirmação por 2 detectores";
   the Matriz PDF export; the Vínculos section of the Dispositivo screen; the user side.
10. **Firmware status (2026-12-01): written, host-tested (148 tests), built for node / board / leaf,
    not run on units.** Also not done on the firmware side: `SOUND` from the Central to island units
    (the tablet's tunnel carries only what the tablet sends). **R9 in numbers:** the Central's `nvs`
    holds 630 entries of 32 bytes (5 of its 6 pages; one stays free). Full tables take: rules 71–73
    entries (2,180 bytes), Ações 22 (628 bytes), the two label tables 146, limits 83; each device
    record takes **5** entries (76 bytes — not 3), so 120 units take 600; Wi-Fi, the radio calibration
    and the installation code take about 125 (estimated, not measured on a unit). Everything at its
    cap is about 1,050 entries: **it does not fit, and did not before this step** (about 955). With
    every table at its cap there is room for about 36 units; with 120 units there is room for no
    table. A table that cannot be written is refused ("table full") and not kept in RAM either.
