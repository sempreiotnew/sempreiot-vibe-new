# SAFR v3 — Secure Alarm Frame Relay

**Serial protocol between the mesh ROOT node and the Central (tablet app).**

This document is the **single source of truth** for the SAFR v3 protocol. Both the
firmware (`mocked-device/`, later the real esp-mesh-lite firmware) and the Flutter
central app (`mobile/sempreiot_central_app/`) implement exactly what is written
here. Do **not** keep divergent layout comments in code — cite this file instead.

- Version: **3** (`VER = 0x03`). Revision **3.2** (2026-09-24) adds the installation-lifecycle
  messages (§7.6 CMD 0x11–0x19, §7.12–§7.15, ACK `DETAIL`) — all additive, `VER` unchanged; the
  flows are in `docs/others/installation-lifecycle-v1.md`. Revision **3.3** (2026-09-27) adds the
  failover rules (§7.3 board HEARTBEAT downlink, §7.12 unsolicited push, §9.2 root gone, §9.3 node-side
  board supervision). Revision **3.4** (2026-09-28) specifies the **leaf link** (§12): leaf HEARTBEAT
  acknowledged by its parent with `PENDING` / `NO_PATH`, the ACK `EPOCH` + `CHANNEL` extension, the parent
  mailbox, custody + leaf outbox, the alarm broadcast fallback, leaf `TOPOLOGY` (parent candidates), the
  button verdict and the 2-minute setup window — all additive, `VER` unchanged. Revision **3.5**
  (2026-09-29, first part) adds the **unit identity**: `PRODUCT` ‖ `HW_REV` ‖ `FW` appended to
  `NAME_ANNOUNCE` (§7.11) and, on request, to every `DEVICE_TABLE` entry (§7.12, `GET_DEVICE_TABLE`
  format byte), the board announcing itself; a leaf's `MSG_ID` continues across wakes (§12.2); and the
  **firmware update messages** (§13: push to the board, offer / status / result, rollout table) —
  additive, `VER` unchanged. Revision **3.6** (2026-10-26) makes a sender's retry reach every hop
  (§9.1: duplicates are relayed onward; the tablet retries a mesh COMMAND until the unit's own ACK)
  and adds `DL_HEARD` to the node HEARTBEAT (§7.3: the board heartbeats it heard, the downlink loss)
  with the weak-link / degraded-link rules of §9.4 — additive, `VER` unchanged. Revision **3.7**
  (2026-10-27) adds `DL_MAP` beside it (§7.3: *which* of the last 8 board heartbeats were heard, a
  bitmap placed by the board's `UPTIME_S`), so the central can draw every lost downlink beat where it
  happened — additive, `VER` unchanged. Revision **3.8** (2026-10-28, **specified, nothing
  implemented** — `docs/phases-development/phase4-cause-and-effect-brief.md`) adds **labels and
  cause-and-effect** (§14): zone and endereçamento **ids** behind names kept on the board (`SET_LABEL`
  / `DEL_LABEL` / `GET_LABELS`, `LABEL_TABLE`), the ids and the link kind on every `DEVICE_TABLE`
  entry (`format = 2`) and in `SET_DEVICE`, the rules (`SET_RULE` / `DEL_RULE` / `GET_RULES`,
  `RULE_TABLE`), `COMMAND SOUND`, the unit's own cause list (`SET_LINKS`), `SET_DEVICE_IDS` (a unit's
  zone and endereçamento, board-only) and OTA filter `4` (one zone id). The 16-byte zone **string** of
  `NAME_ANNOUNCE` / `SET_DEVICE` / `DEVICE_TABLE` becomes *reserved* (sent with length 0, ignored). All
  additive, `VER` unchanged. **Board side implemented 2026-10-28** (labels, `DEVICE_TABLE` format 2,
  `SET_DEVICE_IDS`, filter 4; host tests `test_labels.c`); rules, `SOUND`, `SET_LINKS` are Phase B.
  Revision **3.9** (2026-11-05) adds `COMMAND ROOT_YIELD` (§7.6, `0x1F`): the board keeps **one
  root** and tells any other unit attached to it to leave level 1 — additive, `VER` unchanged; a unit
  that does not know it ignores it (and the board then serves it as before, see the row).
  Revision **3.10** (2026-11-13) adds `COMMAND RESTART` (§7.6, `0x07`): a plain restart of one
  unit — the board, a mains unit or a battery unit — that erases nothing; additive, `VER` unchanged.
  Revision **3.11** (2026-11-13) adds `BOARD_RSSI` to the node HEARTBEAT (§7.3: how each mains unit
  hears the board) and `COMMAND ROOT_TAKE` (§7.6, `0x08`: the central makes one unit the root, on the
  operator's word) — additive, `VER` unchanged; a 22-byte heartbeat says nothing and changes nothing.
  Revision **3.12** (2026-11-16) adds `PATH_ADVERT` (§7.16, `0x18`): every mains unit says its path to
  the root on ESP-NOW and a unit with a weak path moves to a clearly better parent by itself —
  additive, `VER` unchanged; it never reaches the mesh, the board or the tablet, and a unit that does
  not know it never sees it. *First run on units 2026-11-16, with the bench times of §7.16.*
  Revision **3.13** (2026-11-18) gives `PARENT_OFFER` a fourth byte, `PATH` (§7.15), and a battery unit
  the mains units' rule (§12.3): it binds by the path through a parent, and leaves a path below −80 dBm
  for one 10 dB better — additive, `VER` unchanged; an older leaf ignores the byte, an older node's
  3-byte offer says no path. The rollout queue of §13.6 goes by the unit's `ROLE`, never by the family
  byte of its `PRODUCT`. *Built and host-tested 2026-11-18, not yet run on units.*
  Revision **3.14** (2026-11-23) is about a mains unit that has **no path** to the central: it gets
  back in within seconds (§7.16, "A unit with no path" rewritten: no 60–90 s wait, 20 s per neighbour,
  a missed neighbour passed over for one round instead of 30 minutes), restarts itself after 2 minutes
  whatever it can or cannot hear of the board, keeps its **alarm** across that restart, and tells the
  central afterwards what happened — `OUTAGE_REPORT` (§7.17, `0x19`). `PATH_ADVERT` gains the `HELD`
  flag (the central is off and the tree is whole: nobody restarts). Additive, `VER` unchanged; the
  board relays `0x19` like every uplink frame and an older tablet ACKs it without reading it.
  *Built and host-tested 2026-11-23, **not yet run on units**.*
  Revision **3.15** (2026-11-24) makes a unit **say when it left its parent by itself**, for a better
  path (§7.16): `OUTAGE_REPORT` gains `CAUSE 6`, `END 4` and — `VERSION 2`, 26 bytes — where the unit
  went, which unit it left and the two paths (§7.17); it is sent for **every** such move, also one
  that took seconds. Before, a move that went wrong was reported as "its parent went off the air"
  and one that worked was not reported at all. **What a unit does is unchanged** — when it moves, how
  it gets back in, every timer: only what it reports. Additive, `VER` unchanged; a report that is
  not about a move is `VERSION 1`, byte for byte as in 3.14; an older tablet reads the first twelve
  bytes of a `VERSION 2`. *Built and host-tested 2026-11-24, **not yet run on units**.*
  Revision **3.16** (2026-11-26, `docs/phases-development/phase5-heat-humidity-sensing-brief.md`) is
  the **heat and humidity sensing** of the HDC2080: two EVENT_CODEs — `HEAT_RISE_ALARM` (`0x0D`, the
  rate-of-rise alarm; `HEAT_ALARM` `0x02` stays the fixed-temperature one) and `SENSOR_WET` (`0x0E`,
  a TROUBLE: humidity at saturation) with its fault bit (§7.1.5 bit5) — and `HUMIDITY` appended to
  the HEARTBEAT at offset 23 (§7.3), a battery unit's heartbeat growing from 20 to 24 bytes with the
  three mains-only bytes sent as "nothing". Additive, `VER` unchanged: an older central shows the two
  codes as unknown events of their severity and reads the first bytes of the longer heartbeat.
  Revision **3.17** (2026-11-30, `docs/phases-development/phase4-cause-and-effect-brief.md` §9,
  slice 1 — **specified, not implemented**) adds the **sensor limits** (§15): the user's own minimum
  and maximum temperature and humidity, per zone and per unit, kept on the board and **checked on the
  unit** — four ALERT codes `TEMP_HIGH` `0x0F`, `TEMP_LOW` `0x10`, `HUMIDITY_HIGH` `0x11`,
  `HUMIDITY_LOW` `0x12` (§7.1.2), the board's limit table (`SET_LIMIT` / `DEL_LIMIT` / `GET_LIMITS`,
  `LIMIT_TABLE` `0x1A`), the unit's own limits (`SET_LIMITS`, `COMMAND 0x09`), ACK `DETAIL 0x0A`;
  and the unit's **capabilities** (`CAPS`, §7.11) at the end of `NAME_ANNOUNCE` and of every
  `DEVICE_TABLE` entry (`format = 3`), with the entry flag `PENDING_LIMITS`. The fire rules of §7.1.6
  are untouched. It also aligns §14 with the decision of 2026-11-30 (brief §9.11): with the board
  unreachable **every** sounder sounds on **every** fire ALARM, and the root reflects every ALARM
  down the tree (§14.9) so that it reaches them. Additive, `VER` unchanged: an older central shows
  the four codes as unknown ALERTs; a unit that sends no `CAPS` is never sent `SET_LIMITS`.
  Revision **3.18** (2026-12-01, brief §9.13) makes **cause-and-effect run on the board** (§14): the
  RULE record is replaced (68 bytes: which event fires it, up to 4 outputs, an action id, how long it
  lasts, up to 2 conditions — §14.3), the board evaluates rules on fire alarms **and** on the limit
  warnings of §15 (§14.6), the **action table** (`SET_ACTION` / `DEL_ACTION` / `GET_ACTIONS`
  `0x2A`–`0x2C`, `ACTION_TABLE` `0x1B`, §14.11), `RULE_EVENT` `0x1C` (what the board did, §14.12),
  the unit's sounder (`SOUND`, §14.13) and one more `HEARTBEAT` byte, `OUT_STATE` (§7.3): the unit's
  active limit warnings and what its sounder is doing. **Not in 3.18:** the root's reflector (§14.9)
  and the units' own cause lists (`SET_LINKS`, §14.5) — so with the board unreachable nothing sounds
  yet; that is the next revision. `VER` unchanged; the 30-byte RULE of 3.8 was never implemented.
  Revision **3.19** (2026-12-02) makes **a siren that was told to sound a unit in ALARM**: one more
  EVENT_CODE, `SOUNDER_ON` (`0x13`, §7.1.2), raised by the siren on a `SOUND` that starts `MODE` 1 or 2
  (§14.13). It latches and is rearmed like every alarm; it is an effect, never a FIRE cause (§14.6).
  The board, every mains unit and the tablet take it together. Also in 3.19, board only: **a rearmed
  unit sounds again while its cause is still there** (§14.10 item 10). `VER` unchanged.
  Revision **3.20** (2026-12-08) changes no frame: **a change is judged against what is active now**.
  A rule that is saved or switched on while its cause is already there starts at once (§14.10 item 11,
  board only), and a unit whose limit changed ends the warning of that limit and judges the new value
  from nothing (§15.5). Also in 3.20: **battery units take and judge limits** (§15.7) — their
  `NAME_ANNOUNCE` states `CAPS`, `SET_LIMITS` reaches them through the parent's mailbox, one reading
  per 60 s wake and two wakes to decide. `VER` unchanged; a unit on an older image keeps the 3.17
  behaviour.
  Revision **3.21** (2026-12-08) changes how **a siren's own alarm ends** (§14.13): `SOUNDER_ON` is
  held until the `RESET` only when the sound is "until the rearme"; a sound for a time, or for as long
  as its cause lasts, is an alarm for as long as it rings and **ends by itself** — the siren sends
  EVENT OK `SOUNDER_ON` and `OUT_STATE` bit 7 (§7.3) says "in my sounder's alarm". The ALARM's
  `FAULT_CODE` says which of the two it is. Also in 3.21: a unit whose sounder is ringing **blinks
  red fast** (200 ms on / 200 ms off). Every mains unit and the tablet take it together; the board
  changes nothing. `VER` unchanged.
- Status: implemented (uplink + downlink + journal backfill); v3.2 additions: implemented, bench pending;
  v3.3: implemented; **v3.4: specified, firmware Phase 2 (`docs/phases-development/phase2-leaf-brief.md`)**
- Supersedes: SAFR v2 (`VER = 0x02` — decode-only for stored packets) and
  SAFR v1 (`VER = 0x01` — deprecated, decode-only)

---

## 0. Compliance framework (normative)

SAFR v3 is designed so that a system built on it can be certified against the
fire-detection standards below. Every rule in this spec that exists **because of
a standard** is tagged inline with a `⛑` note naming the standard. These four
are permanent constraints on this project — any protocol or feature change must
be checked against them:

| Standard | Scope | What it imposes on SAFR |
|----------|-------|--------------------------|
| **UL 864** (10th ed.) | Control units and accessories for fire alarm systems (US listing) | Alarm priority over all other traffic; alarm latching until manual reset; monitoring for integrity of every communication path; distinct trouble annunciation; cybersecurity expectations (UL 2900 family). |
| **NFPA 72** (National Fire Alarm and Signaling Code, US) | Installation/performance code; §23.16 covers low-power wireless systems | Alarm delivery ≤ 10 s; loss of communication with any single device annunciated ≤ **200 s**; alarm signals repeated at intervals ≤ **60 s** until the initiating device restores; low-battery trouble identifying the specific device, with ≥ 7 days of operation remaining; alarm latching until manual reset. |
| **EN 54-25** | Fire detection components using radio links (EU) | First alarm indicated ≤ 10 s, last alarm ≤ 100 s, **no alarm message lost** (⇒ buffering + backfill); transmission-path fault signaled ≤ **300 s**, verified in **both directions**; site-specific identification (neighboring systems must be mutually incompatible); battery fault warning well before exhaustion (≈ 30 days). |
| **ISO 7240-25** | International mirror of EN 54-25 | Same requirements as EN 54-25. |

> **Architectural note (read this before extending the system):** UL 864 / EN 54-2
> require the *control unit* to be certified hardware with supervised redundant
> power and a hardware watchdog. A consumer tablet cannot be that. The intended
> certification path is: the **ROOT (or a dedicated panel board) is the control
> unit** and owns the safety logic — latching, supervision, the event journal —
> while the tablet app is a **supplementary annunciator/operator interface**.
> Every mandatory behavior in this spec is therefore written to be enforceable
> on the root even with the central disconnected. Today the app also implements
> the panel-side rules (latching, supervision) so the protocol can be validated
> end-to-end on the bench.

> **Editions caveat:** numeric limits quoted here (200 s, 300 s, 60 s, 10 s,
> 7/30 days) are from secondary sources. Before submitting to a test lab,
> verify clause numbers and values against the purchased current editions.

### Severity priority

`ALARM (3) > ALERT/supervisory (2) > TROUBLE (1) > OK/restore (0)`

⛑ **UL 864 / NFPA 72 §10.6:** alarm signals take precedence over supervisory,
supervisory over trouble. Consequences in this spec:

- Every transmitter (device, root, central) must give ALARM frames **absolute
  priority** in its TX queue — an ALARM frame preempts queued HEARTBEAT /
  TOPOLOGY / EVENT_LOG_DATA frames.
- The central renders/processes higher severities first.
- End-to-end latency budget for an ALARM: **≤ 10 s** from detector activation
  to display at the central (mesh hops + serial). ⛑ NFPA 72 / EN 54-25.

---

## 1. System model

```
[leaf]──┐
[leaf]──┤ esp-mesh-lite (Wi-Fi)          UART 115200 8N1           Flutter app
[leaf]──┼──> [node/relay] ──> [ROOT] <═══════════════════> [CENTRAL (tablet)]
[leaf]──┘                       │        binary SAFR v3
                             mains 24h + event journal
```

| Role | Power | Behavior |
|------|-------|----------|
| **CENTRAL** | tablet | Receives everything; ACKs critical uplink; sends COMMAND / TIME_SYNC / EVENT_LOG_REQ downlink; latches alarms until operator RESET. Reserved MAC `00:00:00:00:00:01`. |
| **ROOT** | mains, 24 h | The *active confirmer* and the future certified control unit. Bridges mesh⇄serial. ACKs central downlink, retries critical uplink, **persists every event in the journal (§8)** and replays it on request. |
| **NODE (relay)** | mains/battery | Forwards upstream traffic, emits own events/heartbeats/topology. |
| **LEAF** | battery | Passive: wake → measure → send → sleep. Never ACKs, never relays. Must stay awake while it has an active ALARM (§7.2). |

The protocol is **event-oriented**: devices push EVENTs when something changes,
HEARTBEATs prove liveness (supervision), TOPOLOGY describes the mesh shape,
and the journal guarantees no event is ever lost to a link outage.

---

## 2. Transport

- UART **115200 baud, 8N1**, raw binary. Firmware uses the UART **driver**
  (`uart_write_bytes` / RX ring buffer) — **never** stdout/console VFS, which
  translates `0x0A → 0x0D 0x0A` and corrupts frames (the SAFR v1 bug).
- Firmware builds with `CONFIG_ESP_CONSOLE_NONE=y` so no log text pollutes the link.
- ESP32 boot-ROM chatter after reset is unavoidable; receivers must resync using
  SOF + LEN + CRC (§5): on any validation failure, discard **one** byte and rescan.

⛑ **UL 864 (monitoring for integrity):** the serial path is supervised in
**both directions** (§9). An open port with no valid traffic is *not* a working
link.

---

## 3. Frame layout

All multi-byte integers are **big-endian**. One frame per message; no inter-frame
delimiter other than SOF + LEN + CRC validation.

```
Offset  Size  Field      Description
------  ----  ---------  ----------------------------------------------------------
0       1     SOF        0xA5
1       1     VER        0x03
2       2     LEN        Total frame length in bytes, SOF through CRC inclusive
4       1     MSG_TYPE   §7
5       2     MSG_ID     Per-sender sequence number; echoed by ACK
7       2     SYSTEM_ID  Installation (site) identity — §3.1
9       6     SRC_MAC    Sender MAC (central = 00:00:00:00:00:01)
15      6     DST_MAC    FF:FF:FF:FF:FF:FF = broadcast / "to central"
21      1     TTL        Initial 7 − layer; decremented per hop
22      1     HOPS       Hops travelled so far (== layer at origin)
23      1     FLAGS      §3.2
24      2     BOOT_CTR   Nonce component; ++ every device boot (NVS-persisted)
26      4     MSG_CTR    Nonce component; ++ every frame sent by this sender
------  ----  ---------  ---- header = 30 bytes = AAD (bytes 0..29) ----
30      N     PAYLOAD    Ciphertext if F_ENC, plaintext otherwise (§7)
30+N    16    TAG        AES-CCM tag — present ONLY if F_ENC
last-2  2     CRC16      Over bytes 0 .. LEN-3 (everything except the CRC itself)
```

Frame sizes: `LEN = 30 + N + (F_ENC ? 16 : 0) + 2`.
Receivers must reject `LEN < 34` or `LEN > 250`.
*(v3.1, 2026-09-22: cap lowered from 256 to 250 — the ESP-NOW payload limit — so every frame that is legal on
the serial/mesh hops is also legal on the battery-detector hop. Max payload = 250 − 30 − 16 − 2 = 202 bytes;
no existing message type comes close — worst case is INSTALLATION with two max-length entries ≈ 182 bytes.)*

### Field-by-field description (header)

| Field | What it is for |
|-------|----------------|
| **SOF** (`0xA5`) | Start-of-frame marker. The only job of this byte is resynchronization: after line noise or ESP32 boot chatter, the receiver scans for `0xA5` and validates the candidate with LEN + CRC. `0xA5` = `1010 0101`, an alternating bit pattern unlikely in ASCII debug text. |
| **VER** (`0x03`) | Protocol version. Lets one receiver speak to mixed firmware during upgrades: v3 is encode+decode, v2/v1 are decode-only (for packets stored in the DB before the upgrade). Unknown versions are rejected with a "bad version" diagnostic, never guessed at. |
| **LEN** | Total frame length including SOF and CRC. Combined with SOF+CRC it makes framing self-describing — the receiver knows exactly how many bytes to wait for and where the CRC lives. Bounds (34..250) reject absurd values early so a corrupted LEN can't stall the reframer. |
| **MSG_TYPE** | Selects the payload layout (§7). Payloads are fixed-layout per type (not TLV): constant offsets are simpler in C, trivially testable, and auditable line-by-line by a certification lab. |
| **MSG_ID** | Per-sender 16-bit sequence number. Two jobs: (a) ACK correlation — an ACK names the MSG_ID it confirms; (b) duplicate detection for fast retransmissions (§9.1), which reuse the MSG_ID so the receiver processes once but ACKs every time. |
| **SYSTEM_ID** | Site identity (§3.1). ⛑ EN 54-25: components of one installation must not be compatible with a neighboring installation. |
| **SRC_MAC** | Unique identity of the originating device. ⛑ NFPA 72: every signal (alarm, trouble, low battery) must identify the *specific* device. Also one of the three CCM nonce components (§4). The central uses the reserved MAC `00:00:00:00:00:01`. |
| **DST_MAC** | Routing target. `FF:FF:FF:FF:FF:FF` means "broadcast" uplink (to the central) or "all devices" downlink. Relays forward frames without needing the key because the header is authenticated but not encrypted. |
| **TTL** | Hop budget (initial `7 − layer`, decremented per hop). Kills routing loops in the mesh: a frame that circulates is discarded when TTL hits 0 instead of flooding the network forever. |
| **HOPS** | Hops travelled so far (= mesh layer at origin). Diagnostic: lets the central display how deep in the mesh a device sits and correlate delivery latency with depth. |
| **FLAGS** | Frame semantics bits (§3.2). |
| **BOOT_CTR** | Reboot counter, persisted in device NVS, incremented every boot. Half of the replay/nonce-freshness story: it guarantees nonce uniqueness across reboots even though MSG_CTR restarts at 0. |
| **MSG_CTR** | 32-bit per-sender frame counter, reset each boot. The other half of the nonce; also drives replay rejection (§4). Retransmissions ALWAYS use a fresh MSG_CTR — a CCM nonce is never reused, even for identical plaintext. |

### 3.1 SYSTEM_ID — site-specific identification

⛑ **EN 54-25 / ISO 7240-25** require that components of one installation are
not interoperable with a neighboring installation. Two mechanisms enforce this:

1. **The per-installation PSK (§4)** — a frame from a foreign site fails CCM
   authentication because the key differs. This is the *security* boundary.
2. **SYSTEM_ID** — a 16-bit installation identity assigned at provisioning,
   carried in clear (but authenticated, since the header is AAD). This is the
   *diagnostic* boundary: it lets the central distinguish **"neighboring
   system"** (SYSTEM_ID ≠ ours → log "sistema vizinho", ignore) from
   **"our device with a wrong key"** (SYSTEM_ID = ours, TAG fails → raise a
   key-mismatch trouble). Without it, both conditions look like "auth failed".

- Development/mock value: **`0x5346`** (ASCII "SF").
- `0x0000` is reserved for *unprovisioned* equipment and must never appear in
  a production installation **on the mesh**. *(v3.2)* On the **USB link only**
  it identifies the **setup channel**: frames keyed with
  `HKDF-SHA256(ikm = utf8(pop), salt = utf8(id), info = "siot-setinst-v1", L = 16)`
  of the board's own sticker. A board in SETUP (no code) accepts only
  `COMMAND SET_INSTALLATION` and `LINK_CHECK` on it; a provisioned board accepts
  only `COMMAND GET_CODE` on it (§7.6). A node never accepts SYSTEM_ID 0x0000.
- Receivers drop frames whose SYSTEM_ID differs from their own **before**
  attempting decryption, and count them separately (`foreign` diagnostic).

### 3.2 FLAGS

| Bit | Name | Meaning |
|-----|------|---------|
| 0 | **F_ENC** | Payload is encrypted (AES-CCM) and a 16-byte TAG follows it. **Production receivers must reject frames without F_ENC** (§4.1) — plaintext is a bench-debug facility only. |
| 1 | **F_ACK_REQ** | Sender demands an ACK (§9). Set on ALARM/TROUBLE events and on all central downlink except EVENT_LOG_REQ. *(v3.4)* Also on **every leaf EVENT and every leaf HEARTBEAT**: the parent's ACK is the leaf's permission to sleep (§12.2, §12.6). *(2026-10-31)* And on **every NAME_ANNOUNCE**: a leaf's (the parent's hop ACK makes it announced, §12.9) and a node's (the central's ACK does, §7.11). |
| 2 | **F_RETX** | This frame is a **periodic re-announcement** of a condition already reported (§7.2): same DEV_SEQ, fresh MSG_ID/MSG_CTR. Lets the log console label repeats honestly instead of showing what looks like a brand-new alarm every 60 s. ⛑ NFPA 72 §23.16: alarm repeated ≤ every 60 s until restore. |
| 3–7 | reserved | Must be 0. Receivers ignore them (forward compatibility). |

### 3.3 Why a whole-frame CRC *and* an AEAD tag?

They answer different questions, and the distinction drives the UI diagnostics:

| Check | Fails when | Human meaning |
|---|---|---|
| CRC16 | bytes were mangled on the wire (noise, bad cable, LF-translation class of bugs) | "Quadro corrompido na transmissão" |
| CCM TAG | bytes arrived intact but keys/nonce/AAD don't match | "Falha de autenticação — verifique a chave (PSK)" |

The CRC also gives plaintext debug frames (F_ENC = 0) integrity.

---

## 4. Cryptography

- **Cipher:** AES-128-CCM (mbedTLS `mbedtls_ccm_encrypt_and_tag` / PointyCastle
  `CCMBlockCipher(AESEngine())`).
- **Tag:** 16 bytes.
- **Nonce (12 bytes):** `SRC_MAC(6) ‖ BOOT_CTR(2) ‖ MSG_CTR(4)` — header bytes
  9..14 ‖ 24..29 — so nothing extra travels on the wire and the nonce is unique
  as long as `(BOOT_CTR, MSG_CTR)` never repeats per device. Real hardware
  persists BOOT_CTR in NVS and increments on every boot; the mock randomizes it
  at boot. MSG_CTR is a 32-bit per-sender counter reset each boot.
- **AAD:** the full 30-byte header (bytes 0..29). The header is authenticated
  but not encrypted, so relays can route — and receivers can check SYSTEM_ID —
  without the key.
- **Key (PSK, development only):**

  ```
  25 11 8B A1 DD 19 B8 45 09 DF 36 E9 41 6B 8D BE
  ```

  ⚠ DEV KEY. **Per-installation key provisioning is a production launch
  prerequisite, not future work** (⛑ EN 54-25 site separation; UL 864 10th ed.
  cybersecurity). The provisioning wizard (SoftAP flow) must inject a unique
  PSK + SYSTEM_ID into every device of an installation. Never ship this key.

- **Replay protection:** the central stores the last seen `(BOOT_CTR, MSG_CTR)`
  per SRC_MAC. A frame with a lower or equal counter pair from the same boot
  must be treated as a replay (log diagnostic, do not update device state).
  *(2026-10-29)* A SRC_MAC silent for **10 min** is forgotten by every replay
  table (board, nodes, tablet: `SAFR_REPLAY_FORGET_MS`, `replayForget`): its
  next frame is a new life whatever its counters say. And `BOOT_CTR` is kept
  in its own NVS namespace (`siot_sys`) that no factory reset, remote erase
  or re-provisioning touches, so it never restarts on a live MAC. Both were
  learned on the bench: a reflashed unit restarted at `BOOT_CTR` 2, every
  receiver still held its previous life's `(2, n)`, and the first frames of
  the new life — a leaf's TOPOLOGY, NAME_ANNOUNCE and verdict — were
  dropped as replays (lifecycle §5 L).

### 4.1 Plaintext frames are rejected in production

⛑ **UL 864 (10th ed., cybersecurity) / EN 54-25:** state changes at the control
unit must not be triggerable by unauthenticated messages. Therefore:

- `F_ENC = 0` frames are accepted **only** when the receiver runs in explicit
  development mode (`kSafrAllowPlaintext` in the app; absent from production
  firmware).
- In production mode a plaintext frame produces a diagnostic feed entry
  (`plaintext_rejected`) and is otherwise ignored — it never updates device
  state and is never ACKed.

---

## 5. CRC-16 (CRC-16/CCITT-FALSE)

Polynomial `0x1021`, init `0xFFFF`, no reflection, no final XOR.
Check value: `crc16("123456789") == 0x29B1`.

C reference:

```c
uint16_t safr_crc16(const uint8_t *data, size_t len) {
    uint16_t crc = 0xFFFF;
    for (size_t i = 0; i < len; i++) {
        crc ^= (uint16_t)data[i] << 8;
        for (int b = 0; b < 8; b++)
            crc = (crc & 0x8000) ? (crc << 1) ^ 0x1021 : (crc << 1);
    }
    return crc;
}
```

Dart reference: `lib/features/central/domain/safr/crc16.dart` (same algorithm).

---

## 6. Event identity: DEV_SEQ

Every device keeps a persistent 16-bit **event sequence number** (`DEV_SEQ`),
incremented for every *distinct* event it originates (NVS-persisted on real
hardware, like BOOT_CTR). It travels in the EVENT payload (§7.1) and is the
**identity of the event**, distinct from the identity of the frame (MSG_ID):

| Counter | Identifies | Fresh on retransmit? |
|---------|-----------|----------------------|
| MSG_CTR | the *frame on the wire* (nonce) | always fresh |
| MSG_ID | the *transmission attempt group* (ACK correlation) | reused on fast retry (§9.1), fresh on 60 s re-announce |
| DEV_SEQ | the *event itself* | **never changes** for the same event |

Consequences:

- The central dedupes events by `(SRC_MAC, DEV_SEQ)` — a 60 s alarm
  re-announcement (F_RETX) updates "last heard" but does not create a second
  feed entry or a second siren trigger.
- Journal replay (§8) can deliver an event the central already saw live; the
  same dedupe silently absorbs it. **This is what makes "no alarm lost" (⛑
  EN 54-25) implementable without double-alarming.**
- A gap in DEV_SEQ tells the central events were missed → request backfill.

DEV_SEQ wraps at 0xFFFF → 1 (`0x0000` is reserved for "no sequence", used by
v2-decoded events).

---

## 7. Message types & payload layouts

Payloads are **fixed-layout per message type** (not TLV): constant offsets are
simpler to implement in C, trivially testable, and auditable for certification.

Sentinels for "not available": `0xFF` (uint8), `0xFFFF` (uint16), `0x7FFF` (int16).

| MSG_TYPE | Name | Direction | Payload |
|----------|------|-----------|---------|
| 0x01 | EVENT | uplink | 17 bytes |
| 0x02 | HEARTBEAT | uplink; the board's own copy also downlink (§7.3) | 20 bytes (up to 24 from v3.16, §7.3) |
| 0x03 | TOPOLOGY | uplink | 14 + 7·children |
| 0x04 | ACK | both | 4 bytes |
| 0x05 | COMMAND | downlink | 2 + n bytes |
| 0x06 | TIME_SYNC | downlink | 5 bytes |
| 0x07 | EVENT_LOG_REQ | downlink | 5 bytes |
| 0x08 | EVENT_LOG_DATA | uplink | 28 bytes |
| 0x09 | INSTALLATION | uplink (board → central) | variable, ≤ 202 bytes |
| 0x0A | NAME_ANNOUNCE | uplink | variable, ≤ 51 bytes (v3.2: optional ROLE byte) |
| 0x0B | DEVICE_TABLE *(v3.2)* | uplink (board → central, serial only) | variable, ≤ 202 bytes, paged |
| 0x0C | CODE *(v3.2)* | uplink (board → central, setup channel only) | variable, ≤ 90 bytes |
| 0x0D | PARENT_PROBE *(v3.2)* | ESP-NOW broadcast (leaf or surveying unit → neighbours) | 1 byte |
| 0x0E | PARENT_OFFER *(v3.2)* | ESP-NOW unicast (neighbour → prober) | 3 bytes |
| 0x0F | OTA_PUSH_BEGIN *(v3.5)* | downlink (central → board, serial only) | §13.3 |
| 0x10 | OTA_PUSH_CHUNK *(v3.5)* | downlink (central → board, serial only) | 10 bytes + raw data outside the frame, §13.3 |
| 0x11 | OTA_PUSH_END *(v3.5)* | downlink (central → board, serial only) | 0 bytes, §13.3 |
| 0x12 | OTA_PUSH_RESULT *(v3.5)* | uplink (board → central, serial only) | §13.3 |
| 0x13 | OTA_STATUS *(v3.5)* | uplink | 2 bytes, §13.4 |
| 0x14 | OTA_RESULT *(v3.5)* | uplink | §13.4 |
| 0x15 | OTA_ROLLOUT *(v3.5)* | uplink (board → central, serial only) | paged, §13.6 |
| 0x16 | LABEL_TABLE *(v3.8)* | uplink (board → central, serial only) | paged, §14.2 |
| 0x17 | RULE_TABLE *(v3.8)* | uplink (board → central, serial only) | paged, §14.4 |
| 0x18 | PATH_ADVERT *(v3.12)* | mains unit → mains units in radio range (ESP-NOW broadcast only) | 11 + 6·CHAIN_COUNT bytes, §7.16 |
| 0x19 | OUTAGE_REPORT *(v3.14; v3.15)* | uplink (mains unit → central, `F_ACK_REQ`) | 12 bytes, or 26 for a move to a better path, §7.17 |
| 0x1A | LIMIT_TABLE *(v3.17)* | uplink (board → central, serial only) | paged, §15.3 |

### 7.1 EVENT — `MSG_TYPE 0x01` (uplink) — payload 17 bytes

The core message: something changed at a device.

| Off | Size | Field | What it is for |
|----|------|-------------|-------|
| 0 | 1 | EVENT_TYPE | Severity class (§7.1.1). Drives priority, latching, and the color/sound at the central. |
| 1 | 1 | EVENT_CODE | *What happened* (§7.1.2) — the specific condition within the severity class. |
| 2 | 4 | TIMESTAMP | Unix epoch seconds at the device when the condition was detected (real wall-clock after TIME_SYNC). Kept even though the central also timestamps reception: for a buffered/replayed event the two differ, and the *detection* time is the one that matters for the mandatory event history. |
| 6 | 1 | PWR_FLAGS | Power/tamper snapshot (§7.1.3), mapped 1:1 to device GPIOs. |
| 7 | 1 | BATTERY_PCT | 0–100, 0xFF = n/a. Display/registry value; the *normative* battery signaling is via BATT_LOW/BATT_CRITICAL events (§7.1.4). |
| 8 | 2 | SMOKE | Raw ADU from the ADP188BI smoke sensor, 0xFFFF = n/a. Raw (not a boolean) so the central can show pre-alarm trends and the lab can verify thresholds. |
| 10 | 2 | TEMP | int16, °C × 10, 0x7FFF = n/a. |
| 12 | 1 | HUMIDITY | %, 0xFF = n/a. |
| 13 | 1 | FAULT_FLAGS | Bitmask of *all* currently active faults (§7.1.5) — a device can have several at once. |
| 14 | 1 | FAULT_CODE | The *primary* fault (0 = none). For RESTORE events this carries the code of the condition that cleared. |
| 15 | 2 | **DEV_SEQ** | Event identity (§6). |

**ALARM and TROUBLE events must set `F_ACK_REQ`.**

#### 7.1.1 EVENT_TYPE

| Value | Name | Severity | Latching at the central |
|-------|---------|---|---|
| 0x01 | OK / RESTORE | 0 | n/a — clears troubles/supervisory (§7.1.4), **never clears a latched ALARM** |
| 0x02 | ALERT (supervisory — pre-alarm) | 2 | not latched |
| 0x03 | ALARM | 3 | **latched until operator RESET** (§7.4) ⛑ UL 864 / NFPA 72 |
| 0x04 | TROUBLE | 1 | cleared by matching RESTORE; root/repeater AC-loss latches until power actually returns ⛑ NFPA 72 §23.16 |

#### 7.1.2 EVENT_CODE

| Value | Name | Typical EVENT_TYPE | Notes |
|-------|------|--------------------|-------|
| 0x00 | NONE / periodic status | OK | |
| 0x01 | SMOKE_ALARM | ALARM | |
| 0x02 | HEAT_ALARM | ALARM | |
| 0x03 | SMOKE_RISING (pre-alarm) | ALERT | |
| 0x04 | MANUAL_TEST (GPIO21 short press) | ALERT | distinct from a real alarm ⛑ NFPA 72 test signals |
| 0x05 | TAMPER (GPIO11 — removed from base) | TROUBLE | |
| 0x06 | BATT_LOW | TROUBLE | threshold = **≥ 7 days of operation remaining** (⛑ NFPA 72), targeting ~30 days warning (⛑ EN 54-25) — a runtime guarantee, not a raw % |
| 0x07 | BATT_CRITICAL | TROUBLE | imminent shutdown |
| 0x08 | SENSOR_FAULT | TROUBLE | |
| 0x09 | COMM_FAULT (child unreachable, reported by parent/root) | TROUBLE | |
| 0x0A | AC_LOST (on battery — GPIO6 BOOST) | TROUBLE | latches for root/repeaters ⛑ NFPA 72 §23.16 |
| 0x0B | RESTORE (condition cleared; pairs with prior code in FAULT_CODE) | OK | |
| 0x0C | **RF_INTERFERENCE** (RF path degraded/jammed) | TROUBLE | ⛑ EN 54-25: interference on the radio path must be detected and signaled |
| 0x0D | **HEAT_RISE_ALARM** *(v3.16)* | ALARM | rate of rise: the temperature went up **8.0 °C within 60 s** (§7.1.6). `HEAT_ALARM` 0x02 is the fixed-temperature alarm (**≥ 57.0 °C**). Two codes so the feed says why it fired |
| 0x0E | **SENSOR_WET** *(v3.16)* | TROUBLE | relative humidity **≥ 99.7 %** — the sensing element is saturated and the unit's readings are not to be trusted. Cleared by RESTORE with `FAULT_CODE 6` once below 95 % (§7.1.6) |
| 0x0F | **TEMP_HIGH** *(v3.17)* | ALERT | the temperature is above the **user's** maximum (§15.5) — "Temperatura alta". Not a fire alarm, not latched. Cleared by an EVENT of type OK with the **same** code |
| 0x10 | **TEMP_LOW** *(v3.17)* | ALERT | below the user's minimum — "Temperatura baixa". As above |
| 0x11 | **HUMIDITY_HIGH** *(v3.17)* | ALERT | above the user's maximum — "Umidade alta". As above |
| 0x12 | **HUMIDITY_LOW** *(v3.17)* | ALERT | below the user's minimum — "Umidade baixa". As above |
| 0x13 | **SOUNDER_ON** *(v3.19)* | ALARM | this unit is a siren and was told to sound (`SOUND` `MODE` 1 or 2, any duration — never the test chirp, §14.13) — "Sirene acionada". An alarm like every other while it lasts: re-announced (§7.2), red blink. *(v3.21)* How it ends is in its `FAULT_CODE`: `0` = the sound is "until the rearme" — latched (§7.1.4), cleared only by `RESET`, also after a `SILENCE`; `1` = the sound has a time or a lease — the alarm ends by itself when the sound does, and the siren says so with EVENT **OK** of this same code ("Sirene desligada"), ACK asked. It is the one alarm a unit may end by itself, and only this code. **Never a FIRE cause** for the board's rules (§14.6) |

#### 7.1.3 PWR_FLAGS (maps 1:1 to the device GPIOs)

| Bit | Name | GPIO | Meaning |
|-----|------------|------|---------|
| 0 | AC_OK | 5 (ACOK) | mains present |
| 1 | CHARGING | 7 (CHG) | battery charging |
| 2 | ON_BATTERY | 6 (BOOST) | running from battery |
| 3 | TAMPER | 11 (TAMPER) | removed from base |
| 4 | TEST_PRESSED| 21 (RST/TESTE) | test button held |
| 5-7 | reserved | | |

#### 7.1.4 Latching & restore semantics ⛑ UL 864 / NFPA 72

- An **ALARM** latches at the central the moment it is accepted. The latch is
  cleared **only** by an operator-initiated `RESET` command (§7.5) — never by
  a RESTORE event, never by a timeout, never by the device going silent.
  (A RESTORE after an alarm is still recorded in the feed — "detector voltou
  ao normal" — the *latch* is what persists.)
- A **TROUBLE** is cleared by the matching RESTORE (FAULT_CODE names the
  condition that cleared), except root/repeater AC-loss which is only cleared
  by a RESTORE reporting mains actually back.
- An **ALERT** (supervisory) is informational and does not latch.

#### 7.1.5 FAULT_FLAGS / FAULT_CODE

| Bit / Value | Name |
|------|------|
| bit0 / 1 | SMOKE_SENSOR (ADP188BI I2C failure) |
| bit1 / 2 | TEMP_SENSOR (HDC2080 failure) |
| bit2 / 3 | BATT_CRITICAL |
| bit3 / 4 | MESH_LOST |
| bit4 / 5 | RELAY_FAIL (GPIO12) |
| bit5 / 6 | SENSOR_WET *(v3.16)* — humidity at saturation (EVENT_CODE 0x0E) |

#### 7.1.6 Heat and humidity rules *(v3.16)*

Decided **on the unit**, with the full-resolution reading, never by the central: an alarm must not
depend on the radio. The numbers are fixed in the firmware (not settable from the central) and are
catalogued, with their status, in `docs/phases-development/phase5-heat-humidity-sensing-brief.md` §4.
All temperatures in °C; `TEMP` and `HUMIDITY` of the EVENT carry the reading that fired it.

| Rule | Fires | EVENT | Clears |
|---|---|---|---|
| Fixed temperature | reading ≥ 57.0 °C on 3 consecutive 1 s samples | ALARM `HEAT_ALARM` 0x02 | latched at the central until RESET (§7.1.4). The unit sends RESTORE (`FAULT_CODE 0`) once below 54.0 °C for 60 s — a line in the feed, never the end of the latch |
| Rate of rise | mean of the 4 newest samples ≥ 8.0 °C above the reference taken 60 s earlier | ALARM `HEAT_RISE_ALARM` 0x0D | as above |
| Humidity | reading ≥ 99.7 % on 10 consecutive 1 s samples (mains unit) or on 2 consecutive 60 s wakes (battery unit) | TROUBLE `SENSOR_WET` 0x0E, `FAULT_FLAGS` bit5 | RESTORE, `FAULT_CODE 6`, once < 95.0 % for the same count |
| Sensor failure | wrong identity, 3 failed I2C exchanges in a row, or the sensor lost its configuration | TROUBLE `SENSOR_FAULT` 0x08, `FAULT_FLAGS` bit1 | RESTORE, `FAULT_CODE 2`, after 3 good readings |

The amount of the rise is **not** on the wire: a rate-of-rise alarm is shown as "subida rápida" with
the reading. No rate of rise is evaluated during the first 120 s after power-up. A battery unit
measures while it sleeps (the sensor samples every second and wakes it): its heat alarms are not
tied to the 60 s wake (§12.2).

*(v3.17)* The **user's** limits (minimum / maximum temperature and humidity, set on the tablet) are
separate and are specified in §15. They raise ALERTs only, never change a number of this table, and
can neither delay nor disable a fire alarm.

### 7.2 Critical-event delivery ⛑ NFPA 72 §23.16 / EN 54-25

For EVENT frames with severity ALARM or TROUBLE:

1. **Fast phase:** send with `F_ACK_REQ`; if un-ACKed, retransmit up to
   **3 times with 2 s backoff** — same MSG_ID (receiver dedupes), fresh
   MSG_CTR. If still un-ACKed the sender raises its own local TROUBLE
   `COMM_FAULT` **and keeps going** — giving up is not permitted:
2. **Re-announcement phase (ALARM only):** while the alarm condition persists
   and no `RESET` was received, re-send the ALARM event **at least every
   60 s**: fresh MSG_ID + MSG_CTR, **same DEV_SEQ**, `F_RETX` set. The
   central ACKs each one; dedupe by DEV_SEQ prevents duplicate feed entries.
3. A **leaf in alarm must not sleep** — it stays awake, keeps its radio up and
   re-announces on schedule until restore or RESET.

The v2 behavior ("3 retries then give up") is **non-compliant and removed**.

### 7.3 HEARTBEAT — `MSG_TYPE 0x02` (uplink) — payload 20 bytes (21 from a v3.6 node, 22 from v3.7, 23 from v3.11, 24 from v3.16, **25 from v3.18**)

Supervision beacon (§9.2). Never sets `F_ACK_REQ`; never inserted into the
Events feed — it silently updates the device registry (battery, RSSI, last-seen).
*(v3.4)* **Exception — leafs:** a battery leaf's HEARTBEAT **does** set `F_ACK_REQ`
and is acknowledged by its **parent** (not the central) on the same wake, with the
extended leaf ACK of §12.4. That ACK is what lets the leaf sleep.

**The board's own HEARTBEAT goes both ways (v3.3, 2026-09-27).** The board sends
it to the central every 15 s as before *and* broadcasts the same frame down into
the mesh; every node relays it one hop further (dedupe §9.1 makes this
loop-safe). It is the one downlink frame a node hears on a fixed cadence with or
without a central attached, so a node that has joined the mesh takes it as proof
the board is behind the mesh (LED "online", §9.3 board-silence detection).
Before this a joined node waited for the central's LINK_CHECK (up to 30 s) or a
TEST tap, and with no central attached it waited forever. A node's own
HEARTBEAT is never relayed downward: uplink frames go root → central only.

| Off | Size | Field | What it is for |
|----|------|--------------------|---|
| 0 | 4 | TIMESTAMP (epoch s) | device clock check — drift shows here first |
| 4 | 4 | UPTIME_S | reboot detection / stability diagnostic |
| 8 | 1 | PWR_FLAGS (§7.1.3) | continuous power supervision without event spam |
| 9 | 1 | BATTERY_PCT | registry freshness |
| 10 | 2 | TEMP (int16 ×10) | ambient trend |
| 12 | 1 | RSSI_TO_PARENT (int8 dBm; root: 0x7F = n/a) | RF-link quality — feeds the RF_INTERFERENCE detection |
| 13 | 6 | PARENT_MAC (root: 00:00:00:00:00:01 = the central) | topology cross-check |
| 19 | 1 | LAYER (root = 0) | mesh depth |
| 20 | 1 | DL_HEARD *(v3.6, powered nodes only)* — board HEARTBEATs heard in the last 120 s: 0–8 (8 expected, capped); `0xFF` = not 120 s on this link yet | the **downlink loss** of the unit's link, measured where it happens (§9.4) |
| 21 | 1 | DL_MAP *(v3.7, powered nodes only)* — the last 8 board-heartbeat **slots**, bit 0 the most recent, 1 = heard, 0 = lost; meaningless (0) while DL_HEARD is `0xFF` | **which** beats were lost: the central draws each lost one as a gap at its time |
| 22 | 1 | BOARD_RSSI *(v3.11, powered nodes only)* — int8 dBm: how this unit hears the **board's access point**; `0x7F` = not heard in the last 200 s | what the unit's link would be **if it were the root**: the central compares it with the root's and tells the operator when another unit would be clearly better (§7.6 `ROOT_TAKE`) |
| 23 | 1 | HUMIDITY *(v3.16, every unit that has the sensor)* — relative humidity, whole %, `0xFF` = n/a | the reading between events: the central's device screen and its temperature / humidity chart are drawn from the heartbeats |
| 24 | 1 | OUT_STATE *(v3.18, mains units)* — bits 0–3: the unit's **active limit warnings** (bit 0 `TEMP_HIGH`, 1 `TEMP_LOW`, 2 `HUMIDITY_HIGH`, 3 `HUMIDITY_LOW`, §15.5); bits 4–6: what its **sounder is doing now** — the `SOUND` `MODE` (§7.6: `0` silent, `1` evacuate, `2` alert, `3` chirp); bit 7 *(v3.21)*: `1` = the unit is in the alarm its sounder raised (`SOUNDER_ON`), `0` = it is not (an image older than 3.21 always sends `0`) | a state the board and the central can read again: a lost "ended" event cannot hold an output on (§14.10 item 7), and "tocando" on the tablet is the unit's own word |

**OUT_STATE (v3.18, 2026-12-01).** A unit sends one extra HEARTBEAT at once whenever bits 4–6 change
(its sounder started, changed or stopped), so the tablet shows it within a second; a lost one is
repaired by the next regular beat. A receiver reads the byte only when it is present: a 24-byte
heartbeat says nothing about either half.

**HUMIDITY at a fixed offset (v3.16, 2026-11-26).** Bytes 20–22 are "powered nodes only", and a
battery unit's heartbeat ended at byte 19. So that `HUMIDITY` sits at **one** offset for every
sender, a v3.16 battery unit sends a **24-byte** heartbeat with the three bytes in between saying
nothing: `DL_HEARD = 0xFF`, `DL_MAP = 0`, `BOARD_RSSI = 0x7F` — exactly what a receiver already
reads as "not there". A receiver takes any length ≥ 20 and reads only the bytes that are present.
`TEMP` (offset 10) was already there; from v3.16 a unit with the sensor fills it (it was `0x7FFF`
on mains units).

**DL_HEARD (v3.6, 2026-10-26).** RSSI says how strong the parent is heard; nothing said how many
frames actually arrive. Every hop down the mesh is one broadcast with no retry (§9.1), so a unit at
−90 dBm can heartbeat up (unicast, retried by Wi-Fi) for ever while half the commands sent to it
are lost — and read "online" all along. The one downlink frame on a fixed cadence is the board's own
HEARTBEAT (above, every 15 s): a node keeps the times of the ones it heard and reports how many of
the last 8 arrived. The window restarts on every level change (a new parent is a new link); the
root hears them over TCP and reports 8. Leafs do not send it (their link is judged at bind, §12.7).
Receivers accept 20, 21 or 22 bytes: a 20-byte heartbeat is a unit that runs older firmware, and the
central shows nothing for it. The board relays the frame unchanged, so an older board passes the byte
through.

**BOARD_RSSI (v3.11, 2026-11-13).** The root reads it from its own station (it is attached to
the board: the same number as its `RSSI_TO_PARENT`). Every other mains unit **listens**: once a minute,
for 1.5 s, the radio hands it the management frames of its channel and it averages the board's beacons
(the board's SSID; a unit's own access point carries a suffix). Nothing is sent, the channel is not
left, and it is not a scan — the mesh library's own scans are untouched. Only while the unit is
attached to another unit, never while it looks for a parent. Leafs do not send it. *Not run on units
yet.*

**DL_MAP (v3.7, 2026-10-27).** The count says how many were lost, not which. The node knows which:
the board's HEARTBEAT carries the board's `UPTIME_S`, which advances 15 s per beat, so a 30 s jump
between two heard beats is one lost beat between them (a 45 s jump two, and so on; a jump under 8 s
is the extra beat the board sends on a link-up and shares its slot; a jump backwards is a board
reboot and starts a new run). The node keeps the last 8 slots as a bitmap, newest in bit 0, and
also advances it when a beat is overdue — no beat for 15 + 5 s means the newest slot is lost — so a
node that stops hearing the board says so in its next heartbeat instead of waiting for a beat that
is not coming. The map restarts with the window on a level change. The central aligns the slots
with the board's heartbeats it heard the board send (it sees each one over the cable as the board
broadcasts it) and draws, per beat sent, a spike when the node heard it and a flat gap when it did
not (`heartbeat_widgets.dart`). `DL_HEARD` stays as it is: the §9.4 rules read the count, older
centrals read nothing new. Both bytes are a node's own word; the central never infers a lost beat.

### 7.4 TOPOLOGY — `MSG_TYPE 0x03` (uplink) — payload 14 + 7·CHILD_COUNT bytes

Sent by every powered node (root included) **when its Mesh-Lite level changes** — with the
role-change HEARTBEAT (§9.2), which includes its first join after boot. *(2026-10-03: the
60 s periodic TOPOLOGY was dropped — layer, parent and RSSI already ride every 15 s
HEARTBEAT, and no receiver reads a node's children list; ≈ 20 % fewer node frames.)*
The board still sends its own to the tablet every 60 s (serial only, never on the mesh).
*(v3.4)* A **leaf** sends one TOPOLOGY **after every bind**, never periodically: its
"children" are the **parent candidates** it heard (§12.7). `NODE_ROLE = 2`.

| Off | Size | Field | What it is for |
|----|------|--------------------|---|
| 0 | 4 | TIMESTAMP | |
| 4 | 1 | NODE_ROLE (0 root, 1 node/relay, 2 leaf) | drives supervision interval selection (§9.2) |
| 5 | 1 | LAYER | |
| 6 | 6 | PARENT_MAC | mesh map edge |
| 12 | 1 | RSSI_TO_PARENT (int8) | |
| 13 | 1 | CHILD_COUNT (0–16) | |
| 14+7i | 6 | CHILD_MAC[i] | |
| 20+7i | 1 | CHILD_RSSI[i] (int8) | |

### 7.5 ACK — `MSG_TYPE 0x04` (both directions) — payload 4 bytes

| Off | Size | Field | What it is for |
|----|------|-------|---|
| 0 | 2 | ACKED_MSG_ID | which transmission is being confirmed |
| 2 | 1 | STATUS: 0x00 OK, 0x01 ERROR, 0x02 UNKNOWN_DST | OK = processed; ERROR = received but rejected; UNKNOWN_DST = no such device |
| 3 | 1 | DETAIL *(v3.2; was RESERVED, always 0 before)* | With STATUS ERROR on the v3.2 commands: `0x01` unknown MAC · `0x02` table full · `0x03` not retired · `0x04` bad ARGS · `0x05` refused (own MAC / broadcast) · `0x06` not in setup mode · *(v3.8)* `0x07` unknown label / rule id · `0x08` label in use · `0x09` no sounder on this unit · *(v3.17)* `0x0A` this unit has no sensor for that limit · `0x00` no detail. Pre-v3.2 receivers ignore the byte. |

*(v3.4)* **STATUS is a code in its low two bits plus flags above them:** bits 0–1 =
`0x00 OK` / `0x01 ERROR` / `0x02 UNKNOWN_DST`; bit 2 = **`PENDING` (0x04)** "frames
are queued for you, stay awake" (`DETAIL` = how many, §12.5); bit 3 = **`NO_PATH`
(0x08)** "I acknowledge, but I have no path to the board right now" (§12.4). Both
flags are set only by a **parent acknowledging a leaf**; every other ACK keeps
STATUS ≤ 0x02. A **leaf ACK** (parent → leaf) also carries **5 bytes appended** to
the payload — `EPOCH u32` and `CHANNEL u8` (§12.4). Receivers accept both the
4-byte and the 9-byte form.

`DST_MAC` = original sender; `SRC_MAC` = the confirmer. The **root** ACKs central
downlink on behalf of the mesh; the **central** ACKs any uplink frame carrying
`F_ACK_REQ` — **a leaf's HEARTBEAT included** *(amended 2026-11-25, the user's; from 2026-10-03 until then the central did not answer it)*: only a leaf's asks for an ACK, the ACK it acts on is its parent's (§12.4), and the central's crosses the mesh to be dropped by the parent (§12.5) — it is sent so the tablet's map shows the confirmation going back to the unit, at the cost of one frame down the cable and one copy through every node, per leaf, per minute. ACK frames themselves never set `F_ACK_REQ`. The **board** ACKs
every downlink COMMAND itself before relaying it, and **forwards the central's
ACKs down** into the mesh so a node sees the tablet's confirmation of its
`F_ACK_REQ` uplinks (Phase 1 brief §14 item 4).

### 7.6 COMMAND — `MSG_TYPE 0x05` (downlink, central → root) — payload 2 + n bytes

Sets `F_ACK_REQ`. `DST_MAC` selects the target device (broadcast allowed).

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | CMD |
| 1 | 1 | ARG_LEN (n) |
| 2 | n | ARGS |

| CMD | Name | ARGS | What it is for |
|-----|------|------|----------------|
| 0x00 | **LINK_CHECK** | — | Downlink path supervision (§9.3): a no-op the **board** ACKs and **does not relay** into the mesh *(2026-10-03; before, every node ACKed the broadcast too — N ACKs up the serial link every 30 s)*. Proves central→board TX works. Nodes take the board's own HEARTBEAT (§7.3, every 15 s down) as their proof of the board. ⛑ UL 864 integrity monitoring / EN 54-25 bidirectional link verification. |
| 0x01 | SILENCE (relay/sounder off) | — | Silences sounders. **Does not clear the alarm latch** — silencing and resetting are distinct operator actions. ⛑ UL 864. |
| 0x02 | TEST (self-test request) | — | Requests a device self-test; produces a MANUAL_TEST ALERT, distinguishable from a real alarm. |
| 0x03 | RELAY_SET | 1 byte: 0/1 (GPIO12) | Output control. |
| 0x04 | IDENTIFY (blink RGB) | 1 byte: seconds | Physically locate a device during commissioning. |
| 0x05 | **RESET** | — | Operator alarm reset (§7.1.4): device leaves alarm state (if the sensed condition has cleared), stops re-announcing, and the central clears its latch **after the root ACKs**. Broadcast = system reset. ⛑ UL 864 / NFPA 72: alarms clear only by manual reset. |
| 0x06 | **SOUND** *(v3.8, §14.5)* | `MODE u8 ‖ DURATION_S u16` | Drive the unit's sounder: `MODE` `0` off (behaves as `SILENCE` addressed to this unit) · `1` evacuate (temporal-3) · `2` alert (continuous) · `3` chirp (test). `DURATION_S` `0` = until `SILENCE` / `RESET`. Sent by the **board** as the effect of a rule (§14.6) and by the tablet for the real test (§14.7). A unit without a sounder ACKs ERROR/`DETAIL 0x09`. *(v3.18)* `DST_MAC` is the unit, never broadcast (the board refuses a broadcast with ERROR/`DETAIL 0x05`, a unit does too); a bad `MODE` or length → `0x04`; what replaces what is in §14.13. ⛑ pattern per NFPA 72 / ISO 8201 temporal-3, EN 54-3 — verify editions. |
| 0x07 | **RESTART** *(v3.10)* | — | A plain restart of **one** unit; **nothing is erased** (the code, the name, the journal and a battery unit's outbox stay — it is not `DECOMMISSION`). `DST_MAC` is the unit, **never broadcast**: the board refuses a broadcast with ERROR/`DETAIL 0x05`, and a unit refuses one that is not addressed to its own MAC. **To the board** (`DST_MAC` = the board's MAC): the board ACKs on the serial link and restarts ≈ 300 ms later; never relayed. **To a mains unit:** the board ACKs and relays as for every command; the unit ACKs and restarts ≈ 300 ms later. **To a battery unit:** queued in its parent's mailbox (§12.5); the unit ACKs on the wake that takes it, finishes that wake's mailbox, then restarts instead of sleeping — a cold boot, so it finds its parent and sends `NAME_ANNOUNCE` again. **The ACK is sent before the restart** and proves only that the command arrived. **That the unit is back** is read from its next frame: `BOOT_CTR` (header, §3) differs from the one of its ACK (it goes up on every boot; for a battery unit every wake is a boot, so only a frame **after** its ACK counts). A mains unit in alarm **comes back in alarm** *(v3.14: its alarm is kept across a restart, §7.16)*; the central's latch stays until `RESET`. The central does not send it while a system test or a firmware update runs. |
| 0x08 | **ROOT_TAKE** *(v3.11)* | — | The central makes **one** mains unit the root — the unit it found to hear the board clearly better than the root (`BOARD_RSSI`, §7.3), after the operator said yes. `DST_MAC` is that unit: never broadcast, never the board (ERROR/`DETAIL 0x05`). **The board** remembers the choice for 60 s, ACKs and relays as for every command. **The unit** accepts only when it is addressed to its own MAC, it is a child in the mesh (level ≥ 2) and it is not in alarm (otherwise ACK ERROR); it ACKs, then leaves its parent and may be at level 1 only, so it attaches to the board and dials it. **When it dials**, the board gives it the root whatever the signals say and tells the old root to yield (`ROOT_YIELD`): the old root closes its access point and joins the mesh as a child, and the units re-form under the new root. The unit's restriction to level 1 ends the moment it has its session with the board, or after **45 s** if it never got there — it then looks for a parent as any unit does, and the old root, never told to yield, is still the root. For the seconds the mesh takes to re-form nothing reaches the central; an alarm raised then is retried and arrives late. The central does not send it while an alarm is held, a system test or a firmware update runs. A leaf ACKs ERROR. *Not run on units yet.* |
| 0x09 | **SET_LIMITS** *(v3.17, §15.4)* | `REV u16 ‖ FLAGS u8 ‖ T_MIN i16 ‖ T_MAX i16 ‖ H_MIN u8 ‖ H_MAX u8` (9 bytes) | Board → **one** unit (`DST_MAC` = the unit, never broadcast, `F_ACK_REQ`): the unit's **effective** limits, which it stores (NVS) and checks itself (§15.5). `FLAGS` bit 0 `TEMP_ON`, bit 1 `HUM_ON`; `0` = no limits. Sent only to units whose `CAPS` (§7.11) has the sensor. ERROR/`DETAIL 0x0A` a flag for a sensor the unit does not have; `0x04` a value out of range. Battery units: through the parent's mailbox (§12.5). |
| 0x10 | GET_INSTALLATION *(v3.1, POC round 1 — pocs/POC-BRIEF.md §4.2)* | — | Sent by the central to the board over the serial link only (never relayed into the mesh). The board replies with INSTALLATION (§7.10). |
| 0x11 | SET_INSTALLATION *(v3.2, Case B)* | `system_id u16 ‖ channel u8 ‖ mesh_id u8 ‖ ssid_len u8 ‖ ssid (≤ 31) ‖ psk_len u8 ‖ psk (≤ 31) ‖ safr_psk[16] ‖ name_len u8 ‖ name (≤ 32)` | Tablet writes the code into a board that has none (blueprint §3.2 B1). **Setup channel only** (§3.1: header SYSTEM_ID `0x0000`, pop-derived key, `SRC_MAC` = central, `DST_MAC` = board). The board validates (`system_id ≠ 0`, `channel ∈ {1,6,11}`, lengths), stores the code, ACKs OK and reboots ≈ 1 s later. A provisioned board answers ERROR/`DETAIL 0x06`. Never relayed. |
| 0x12 | SET_DEVICE *(v3.2)* | `mac[6] ‖ name_len u8 ‖ name (≤ 32) ‖ zone_len u8 ‖ zone (≤ 16)` | Rename a unit (lifecycle §5 H). The board updates its device table (`ANNOTATED`; `PENDING_RENAME` if the unit is not online), ACKs at once, then relays with `DST_MAC = mac`. The unit stores its name in NVS, ACKs, and sends `NAME_ANNOUNCE`. Unknown MAC → the board creates an `expected` entry. *(v3.8)* The zone **string** slot is *reserved*: a v3.8 tablet and the board send `zone_len = 0`, the board ignores what it receives there; a unit's zone and endereçamento are set with `SET_DEVICE_IDS` (`0x26`), which never reaches the unit — so assigning a zone to 100 units sends nothing into the mesh and wakes no detector. |
| 0x13 | RETIRE_DEVICE *(v3.2)* | `mac[6]` | Board-only (serial, never relayed): entry → `retired`; the board drops that MAC's frames from now on (lifecycle §3.2). ERROR/`0x01` unknown MAC. |
| 0x14 | UNRETIRE_DEVICE *(v3.2)* | `mac[6]` | Board-only: `retired` → `expected` (never heard) or `missing` (heard before); clears `HEARD_WHILE_RETIRED`. ERROR/`0x03` if not retired. |
| 0x15 | REPLACE_DEVICE *(v3.2)* | `old_mac[6] ‖ new_mac[6]` | Board-only: copies name/zone from old to new (`ANNOTATED` + `PENDING_RENAME` on new), retires old, and — if old is `online` — originates a `DECOMMISSION` to it. ERROR/`0x01` if old unknown; `0x05` if either MAC is the board's or broadcast. |
| 0x16 | DECOMMISSION *(v3.2)* | `mac[6]` | Remote factory reset. `DST_MAC` **must equal** `ARGS.mac` and must not be broadcast; the board refuses otherwise (`0x05`) and refuses its own MAC. The board marks the entry `retired` (`PENDING_DECOMMISSION` if not online), ACKs, relays. The node accepts only if `DST_MAC == own MAC == ARGS.mac`: it ACKs, waits ≈ 300 ms, erases `siot_inst`, and reboots into setup mode (white blink). Leafs: delivered through the parent mailbox when it exists (lifecycle §5.2). |
| 0x17 | FORGET_DEVICE *(v3.2)* | `mac[6]` | Board-only: deletes a `retired` entry. ERROR/`0x03` if not retired, `0x01` unknown. |
| 0x18 | GET_DEVICE_TABLE *(v3.2)* | `page u8` (`0` = all pages) ‖ `format u8` *(v3.5, optional: `1` = entries with the product fields, §7.12; absent or `0` = v3.2 entries; **v3.8: `2` = product fields + label ids + link kind**; **v3.17: `3` = format 2 + `CAPS`**)* | Board-only: the board answers with one `DEVICE_TABLE` frame per page (§7.12). Sent by the tablet on link-up after `GET_INSTALLATION`, and on "Ressincronizar". |
| 0x19 | GET_CODE *(v3.2)* | — | **Setup channel only**, accepted by a **provisioned** board: the tablet proves the board's `pop` (the operator typed or scanned the board sticker; the key is derived from it) and the board answers `CODE` (§7.13). This is how a tablet — camera or not — gets the code after the board was provisioned from a phone, and the only way the code ever leaves the board over USB (blueprint rule 5, lifecycle §4.1). |
| 0x26 | SET_DEVICE_IDS *(v3.8, §14.1)* | `mac[6] ‖ zone_id u16 ‖ address_id u16` | Board-only (serial, never relayed): the unit's zone and endereçamento, `0` = none. The board stores them in its device table (an unknown MAC → a new `expected` entry) and ACKs; the tablet applies them on the ACK. An id that is not in the board's label table → ERROR/`DETAIL 0x07`; the board's own MAC or broadcast → `0x05`. |
| 0x1F | **ROOT_YIELD** *(v3.9)* | `root_mac[6]` (the unit that keeps the root; zeros = not known) | **One root** (blueprint §4). Board → a unit that is attached to the board's access point and is **not** the root, sent on **that unit's own session** to the board (never down the root's session, never relayed into the mesh, never to the tablet), then the session is closed. `DST_MAC` = broadcast, no `F_ACK_REQ`: the unit that receives it at level 1 is the unit it is for; at any other level it is ignored. The unit **closes its own access point** (its children are dropped and it stops advertising itself, so the units under it look for the real mesh instead of staying under a unit with no path — without this a whole branch stayed dead, building 2026-11-05), leaves the board and bars itself from level 1; both are undone as soon as it has a parent in the mesh, or after 90 s when it finds none — the root may be gone by then, and the board says so again if it is not. **When the board sends it:** a second unit dials while the root's session is alive (proven: a frame from the root in the last 2 s, or the session still open 6 s later — TCP keepalive drops a dead root in ≈ 5 s, and the unit that waited is then the new root, so failover is not delayed). **A root that works is left alone:** the root stays unless its own link is weak (the board's access point hears it below **−85 dBm**, the weak-link level of §9.4) **and** the board hears the newcomer **≥ 10 dB** better; then the newcomer becomes the root and the old root is sent `ROOT_YIELD`. **A unit that does not know the command** (node firmware ≤ 0.5.2) dials again 2 s later: the board takes a unit that comes back within 30 s of a `ROOT_YIELD` for one of those and, for 60 s, lets the newest dial be the root as before 3.9 — so such a unit stays reachable for its update. |
| 0x1E | SET_LINKS *(v3.8, §14.5)* | `REV u16 ‖ FLAGS u8 ‖ COUNT u8 ‖ MAC[6] × COUNT` (≤ 32) | Board → one unit (`DST_MAC` = the unit, `F_ACK_REQ`): the unit's **own cause list** — the units whose authenticated ALARM it acts on at once, without waiting for the board. `FLAGS` bit 0 **ANY** = act on every alarm (the floor, §14.6). Replaces the stored list entirely (NVS); the unit ACKs. Leafs: never (they have no effects). |
| 0x20 | SET_LABEL *(v3.8, §14.2)* | `KIND u8 ‖ ID u16 ‖ NAME_LEN u8 ‖ NAME (≤ 32)` | Board-only (serial, never relayed): create or rename a label. `KIND` `1` zone · `2` endereçamento. The **tablet chooses the id** (next free in its copy; `0` refused, `DETAIL 0x04`). Existing id = rename. Table full → `DETAIL 0x02`. The board answers with the changed `LABEL_TABLE` page. |
| 0x21 | DEL_LABEL *(v3.8)* | `KIND u8 ‖ ID u16` | Board-only: delete a label. Refused with `DETAIL 0x08` **while any device-table entry or any rule references it** (a zone: also while it has a limit entry **with a pair on**, §15.3 — *(v3.19)* an entry with `FLAGS = 0` limits nothing, does not count, and is deleted with the zone); `0x07` unknown id. *(v3.19, 2026-12-02)* A **`retired`** entry does not count: a removed unit never holds a label in place, and when the label is deleted the retired entries that carried it carry none (`0`). One code for three reasons: the tablet, which holds the same tables, says which (limits, a rule, a unit — or a unit it does not list: "Sincronizar com a placa"). |
| 0x22 | GET_LABELS *(v3.8)* | `KIND u8` (`0` = both) ‖ `PAGE u8` (`0` = all) | Board-only: the board answers with `LABEL_TABLE` pages (§14.2). Sent by the tablet on link-up after `GET_DEVICE_TABLE`. |
| 0x23 | SET_RULE *(v3.8; record of v3.18, §14.3)* | one `RULE` record (68 bytes, §14.3) | Board-only: create (new `RULE_ID`, chosen by the tablet, `0` refused) or replace a rule. Unknown zone or action id → `DETAIL 0x07`; table full → `0x02`; anything §14.3 does not allow → `0x04`. A unit MAC the board does not know is stored as sent (§14.6: kept and reported). The board answers with **every** `RULE_TABLE` page and drops the holders of the rule it replaced (§14.10). |
| 0x24 | DEL_RULE *(v3.8)* | `RULE_ID u16` | Board-only: delete a rule; `0x07` unknown. Same `RULE_TABLE` follow-up; its holders are dropped (§14.10). |
| 0x25 | GET_RULES *(v3.8)* | `PAGE u8` (`0` = all) | Board-only: the board answers with `RULE_TABLE` pages (§14.4). Sent on link-up after `GET_LABELS`. |
| 0x27 | SET_LIMIT *(v3.17, §15.3)* | one `LIMIT` record (14 bytes, §15.2) | Board-only (serial, never relayed): create or replace the limits of one zone or one unit. Answered with every `LIMIT_TABLE` page; then the board sends `SET_LIMITS` to every unit whose effective limits changed. Unknown zone → `DETAIL 0x07`; unknown unit MAC → a new `expected` entry (as `SET_DEVICE`); bad `SCOPE` or a value out of range → `0x04`; the board's MAC or broadcast → `0x05`; table full → `0x02`. |
| 0x28 | DEL_LIMIT *(v3.17)* | `SCOPE u8 ‖ REF[6]` | Board-only: delete the limits of one zone or one unit (a unit then follows its zone again). `0x07` no such entry. Same follow-up as `SET_LIMIT`. |
| 0x29 | GET_LIMITS *(v3.17)* | `PAGE u8` (`0` = all) | Board-only: the board answers with `LIMIT_TABLE` pages (§15.3). Sent by the tablet on link-up after `GET_LABELS`. |
| 0x2A | SET_ACTION *(v3.18, §14.11)* | one `ACTION` record (`ID u16 ‖ KIND u8 ‖ MODE u8 ‖ DURATION_S u16 ‖ NAME_LEN u8 ‖ NAME ≤ 32`) | Board-only (serial, never relayed): create or replace a user action. `ID` < 16 (the built-in actions) → `DETAIL 0x05`; a bad `KIND` / `MODE` / name → `0x04`; table full → `0x02`. Answered with every `ACTION_TABLE` page. |
| 0x2B | DEL_ACTION *(v3.18)* | `ID u16` | Board-only: delete a user action. `0x07` unknown; `0x08` while a rule names it; `0x05` a built-in. Same follow-up. |
| 0x2C | GET_ACTIONS *(v3.18)* | `PAGE u8` (`0` = all) | Board-only: the board answers with `ACTION_TABLE` pages (§14.11). Sent by the tablet on link-up after `GET_LIMITS`, then `GET_RULES`. |

### 7.7 TIME_SYNC — `MSG_TYPE 0x06` (downlink, central → root) — payload 5 bytes

Sent by the central on link-up and every hour. The root adopts the epoch and
re-distributes it into the mesh; device timestamps become real wall-clock time —
which is what makes the journal's detection timestamps (§8) meaningful in the
mandatory event history.

| Off | Size | Field |
|----|------|-------|
| 0 | 4 | EPOCH (Unix seconds, UTC) |
| 4 | 1 | TZ_OFFSET_QH (int8, quarter-hours from UTC; display hint only) |

### 7.8 EVENT_LOG_REQ — `MSG_TYPE 0x07` (downlink, central → root) — payload 5 bytes

Backfill request: "give me every journaled event after JRN_SEQ N".
Sent on every link-up (after TIME_SYNC), and whenever the central suspects a
gap. Does not set `F_ACK_REQ` — the EVENT_LOG_DATA response *is* the
confirmation; if none arrives in 5 s the central re-requests (3×), then raises
a link TROUBLE.

| Off | Size | Field | What it is for |
|----|------|-------|---|
| 0 | 4 | SINCE_JRN_SEQ | last journal sequence the central has (0 = everything the root still holds) |
| 4 | 1 | MAX_COUNT | cap on replayed entries per request (0 = root's default batch, 32) — flow control so a long outage doesn't flood the UART ahead of live alarms |

### 7.9 EVENT_LOG_DATA — `MSG_TYPE 0x08` (uplink, root → central) — payload 28 bytes

One journaled event, replayed. Emitted only by the root, in response to
EVENT_LOG_REQ. ⛑ **EN 54-25: no alarm message shall be lost** — this message
is how events that occurred during a serial outage reach the central afterward.

| Off | Size | Field | What it is for |
|----|------|-------|---|
| 0 | 4 | JRN_SEQ | Root-assigned, monotonically increasing journal sequence. The central persists the highest value seen and uses it as SINCE_JRN_SEQ next time. |
| 4 | 1 | LOG_FLAGS | bit0 **LAST** = final entry of this batch (if more remain, the central sends another EVENT_LOG_REQ); bit1 **EMPTY** = journal has nothing newer (offsets 5..27 are zero and must be ignored). |
| 5 | 6 | ORIG_SRC_MAC | The device that originated the event — the frame's own SRC_MAC is the root's. |
| 11 | 17 | EVENT payload (§7.1) | The original event, byte-for-byte, including its original TIMESTAMP and DEV_SEQ — so dedupe and the event history behave exactly as if it had arrived live. |

Replayed events go through the same acceptance pipeline as live ones
(dedupe by `(ORIG_SRC_MAC, DEV_SEQ)`, latching, feed insertion flagged as
"historic"). Live EVENT frames are **not** wrapped — wrapping happens only on
replay, because the root cannot modify authenticated device frames in flight.

### 7.10 INSTALLATION — `MSG_TYPE 0x09` (uplink, board → central) — variable, ≤ 202 bytes

*v3.1, POC round 1 (pocs/POC-BRIEF.md §4.2).* Sent by the board in reply to
`GET_INSTALLATION` (§7.6), over the serial link only. Lets the app show
installation identity and the enrolled device list without the tablet ever
holding `net_psk` or `safr_psk` — those two are **never** carried in this
message.

| Off | Size | Field | What it is for |
|----|------|-------|---|
| 0 | 2 | SYSTEM_ID | |
| 2 | 1 | CHANNEL | |
| 3 | 1 | NET_SSID_LEN (n1, ≤ 32) | |
| 4 | n1 | NET_SSID | |
| 4+n1 | 1 | NAME_LEN (n2, ≤ 32) | installation name |
| 5+n1 | n2 | NAME | |
| 5+n1+n2 | 1 | ENROLLED_COUNT (m) | |
| 6+n1+n2 | ... | ENROLLED[m] | repeated record, see below |

Each `ENROLLED[i]` record:

| Size | Field |
|------|-------|
| 6 | MAC |
| 1 | NAME_LEN (≤ 32) |
| NAME_LEN | NAME |
| 1 | ZONE_LEN (≤ 16) |
| ZONE_LEN | ZONE |

Round 1 only ever enrolls the two AC devices (POC-BRIEF §7 step 2), so the
worst case (2 entries, max-length names/zones) stays well inside
`SAFR_MAX_PAYLOAD`. *(v3.2)* The board now encodes this message from the first
entries of its device table, stopping cleanly at the payload cap; it is the
legacy view for pre-v3.2 tablets. New tablets use `DEVICE_TABLE` (§7.12).

### 7.11 NAME_ANNOUNCE — `MSG_TYPE 0x0A` (uplink) — variable, ≤ 50 bytes

*v3.1, POC round 1 (pocs/POC-BRIEF.md §4.2/§4.3).* Sent by a node after
boot (and forwarded by the board like any other frame) so the central can
attach the operator-chosen name/zone to a device without waiting on the
enrolled list. `SRC_MAC` (header) identifies which device this is.
*(2026-10-31)* A node's carries `F_ACK_REQ` and is sent **again** — 3 × 2 s,
then once a minute — until the central's ACK for it comes down; the board
adopts the first copy and ignores the repeats. Before this a node announced
once, marked done on the local send, and a copy lost above it (a root
session flipping during network formation) left the unit a bare MAC with no
model on the tablet until a reboot.
*(2026-11-05)* A joined node also sends it again — same rule, until the ACK —
when the central has confirmed nothing of that node for **5 minutes**, or right
after one of its frames went unanswered: HEARTBEATs are not acknowledged, so
this is how an idle node learns whether the central still hears it. A node
whose ask stays unanswered for 2 minutes (then 4, 8, 10) **while it sees the
central ACK another unit** leaves its parent and joins the mesh again; with no
ACK passing for anybody (the tablet is off) it does nothing.

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | NAME_LEN (n1, ≤ 32) |
| 1 | n1 | NAME |
| 1+n1 | 1 | ADDRESS_LEN (n2, ≤ 16) — *(v3.8, was ZONE_LEN)*: the **endereçamento** typed at setup, `0` = none |
| 2+n1 | n2 | ADDRESS *(v3.8, was ZONE)*: a **hint by name**, UTF-8. The board resolves it to an endereçamento label id (§14.1): an existing label of that exact name, else a new one (next free id, while there is room), and gives the id to the unit **only while the unit has none** — an id set from the tablet (`SET_DEVICE_IDS`) is never overridden. The string itself is never shown or stored on the board. Zones never travel here. |
| 2+n1+n2 | 1 | ROLE *(v3.2, optional)*: `SAFR_ROLE_*` (0 root-capable AC unit currently root, 1 AC unit, 2 battery leaf). Receivers MUST accept the frame without it (treat as `0xFF` unknown). |
| 3+n1+n2 | 2 | PRODUCT *(v3.5, optional, only after ROLE)*: what the unit **is** — family byte ‖ product byte, table below. `0x0000` = unknown. |
| 5+n1+n2 | 1 | HW_REV *(v3.5)*: PCB revision, `0` = not stated. |
| 6+n1+n2 | 1 | FW_LEN *(v3.5)* (n3, ≤ 24) |
| 7+n1+n2 | n3 | FW *(v3.5)*: the firmware version the unit **runs**, ASCII (`firmware/VERSION`, e.g. `0.1.0-dev`). |
| 7+n1+n2+n3 | 2 | CAPS *(v3.17, optional, only after FW)*: what the unit **can do**, bits below. Absent = not stated. |

Worst case 1 + 32 + 1 + 16 + 1 + 4 + 24 + 2 = 81 bytes. Receivers MUST accept the
frame without the v3.5 fields, and MUST ignore them (keeping name, zone and
role) when they are truncated or `FW_LEN` > 24. *(v3.17)* Receivers MUST accept the
frame without `CAPS` and read it only when both bytes are present.

**CAPS** *(v3.17)* — 16 bits: what the unit **can do with the image it runs**.
Each bit is added by the firmware feature that provides it — `TEMPERATURE` and
`HUMIDITY` by the sensing feature once its sensor is found at boot (the real
HDC2080 or the mock backend, `CONFIG_SIOT_SENSOR_MOCK`, so the bench devkits can
exercise §15); a sensor that stops answering later stays in `CAPS` and is a
`SENSOR_FAULT`. The product's entry in `tools/pinmap/pinmap.yaml` says what it is
built with (phase 4 brief §9.9); a bit appears only when the image also runs it —
the battery image has no sensing yet, so a battery unit sends no sensor bit and
receives no limits. A unit that adds a bit after it announced announces again.

| Bit | Name | Meaning |
|---|---|---|
| 0 | SMOKE | smoke sensor |
| 1 | TEMPERATURE | temperature sensor — the unit can take `TEMP` limits (§15) |
| 2 | HUMIDITY | humidity sensor — the unit can take `HUM` limits (§15) |
| 3 | SOUNDER | it has a sounder (`SOUND`, §14.5) |
| 4 | RELAY | relay output *(reserved for the I/O module)* |
| 5 | INPUT | wired input *(reserved for the I/O module)* |
| 6–15 | — | reserved, `0` |

The board keeps each unit's `CAPS` in its device table, written only when it
changes, and decides from it which units get `SET_LIMITS` (§15.4) and which
units have a sounder (§14.6). A unit that sends no `CAPS` is treated as having
none of them, except that the sounder test of §14.6 then falls back to the
product list.

**PRODUCT** *(v3.5)* — 16 bits, `family ‖ product`. The **family** is the
firmware image the unit runs, i.e. which file an update sends it: `0x01` board,
`0x02` node (every mains unit), `0x03` leaf (every battery unit). The
**product** is what the unit is inside that family; it never selects an image,
it selects **which units** a rollout reaches. The unit keeps its model string
in the factory identity (`nvs_factory` key `model`); the code comes from the
pin map entry of that model (`tools/pinmap/pinmap.yaml`, field `code`).

| PRODUCT | Model | Family | Product |
|---|---|---|---|
| `0x0100` | `SIOT-BOARD-01` | board | control unit |
| `0x0201` | `SIOT-SIREN-01` | node | siren |
| `0x0202` | `SIOT-PBS-01` | node | push-button (manual call) station |
| `0x0203` | `SIOT-IO-01` | node | I/O module |
| `0x0204` | `SIOT-REPEATER-01` | node | repeater |
| `0x0205` | `SIOT-SMOKE-AC-01` | node | AC smoke detector |
| `0x02FF` | `SIOT-NODE-01` | node | bench devkit |
| `0x0301` | `SIOT-SMOKE-01` | leaf | battery smoke detector |
| `0x0302` | `SIOT-HEAT-01` | leaf | battery heat detector |
| `0x03FF` | `SIOT-LEAF-01` | leaf | bench devkit |

**A code is a contract:** never reused, never renumbered once a unit shipped
with it; a new product takes the next free code of its family. A receiver that
meets a code it does not know keeps it and shows it as such (the family byte
still says which image the unit takes). Master copy of this table: reference
§2.1.

*(v3.2)* Also sent after a `SET_DEVICE` (§7.6) has been applied. A battery leaf
sends it **once after provisioning**, not on every deep-sleep wake — and
*(v3.5)* again after any reset that is not a wake (power-on, the reboot into a
new firmware), so the version the board and the tablet hold is the one running.
*(2026-10-31)* A leaf's carries `F_ACK_REQ` and counts as sent only on the parent's
hop ACK without `NO_PATH`; the parent keeps it in custody (§12.6) until the
central's ACK. A leaf announces again after **every** bind (§12.9).

NAME and ADDRESS are **bytes** of UTF-8: an accented letter costs two. The unit
cuts a longer text at the limit **on a character boundary** (`siot_utf8_trim`),
and the tablet decodes both leniently (a bad byte becomes U+FFFD) — a cut name
must never cost the frame, nor the DEVICE_TABLE page that carries it.

### 7.12 DEVICE_TABLE — `MSG_TYPE 0x0B` (uplink, board → central, serial only) — variable, ≤ 202 bytes, paged

*(v3.2)* The board's device table (`docs/others/installation-lifecycle-v1.md` §3),
in reply to `GET_DEVICE_TABLE`. One frame per page; the board fills each page up
to `SAFR_MAX_PAYLOAD`. Never carries the code. `INSTALLATION` (§7.10) stays as
the legacy view for pre-v3.2 tablets.

**Unsolicited push (v3.3, 2026-09-27).** The board also sends the full table,
`DST = broadcast`, without a request, the moment its root's TCP session drops
(§9.2 "root gone"). The central applies it exactly like a reply.

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | PAGE (1-based) |
| 1 | 1 | PAGE_COUNT |
| 2 | 2 | TOTAL entries in the table |
| 4 | 1 | COUNT: bits 0–5 = m, entries in this page *(v3.17: bits 0–4 when bit 5 is set — a page never holds more than 31 entries)*; **bit 7 *(v3.5)*** = every entry of this page carries the product fields; **bit 6 *(v3.8)*** = every entry also carries the v3.8 fields (`format = 2`; implies bit 7); **bit 5 *(v3.17)*** = every entry also carries `CAPS` (`format = 3`; implies bits 6 and 7) — set only for a tablet that asked `format = 3`, so an older tablet never sees it |
| 5 | ... | ENTRY[m] |

Each `ENTRY[i]`:

| Size | Field |
|------|-------|
| 6 | MAC |
| 1 | ROLE (`SAFR_ROLE_*`, `0xFF` unknown) |
| 1 | STATE: `0` expected · `1` online · `2` missing · `3` retired |
| 1 | FLAGS: `0x01` SEEN_EVER · `0x02` ANNOTATED · `0x04` PENDING_RENAME · `0x08` HEARD_WHILE_RETIRED · `0x10` PENDING_DECOMMISSION · *(v3.17)* `0x20` PENDING_LIMITS — the unit has not yet acknowledged its current limits (§15.4) |
| 2 | LAST_SEEN_AGE_S (`0xFFFF` = never) |
| 1 | NAME_LEN (≤ 32) |
| NAME_LEN | NAME |
| 1 | ZONE_LEN (≤ 16) |
| ZONE_LEN | ZONE |
| 2 | PRODUCT *(v3.5, only when COUNT bit 7 is set)*: §7.11, `0x0000` = the unit has not announced it |
| 1 | HW_REV *(v3.5)* |
| 1 | FW_LEN *(v3.5)* (≤ 24) |
| FW_LEN | FW *(v3.5)*: the version the unit last announced |
| 2 | ZONE_ID *(v3.8, only when COUNT bit 6 is set)*: §14.1, `0` = none |
| 2 | ADDRESS_ID *(v3.8)*: `0` = none |
| 1 | LINK *(v3.8)*: `0` mesh / ESP-NOW · `1` island (reached through the tablet's tunnel, brief §2.4) — the board never looks for an island unit down the mesh |
| 2 | CAPS *(v3.17, only when COUNT bit 5 is set)*: §7.11, `0x0000` = the unit has not stated it |

*(v3.8)* `ZONE_LEN` / `ZONE` in the entry are *reserved*: a v3.8 board sends `ZONE_LEN = 0`.
A tablet reads the ids with `format = 2`; a board that does not know v3.8 answers with bit 6
clear and the tablet shows every unit "sem zona" / "sem endereçamento".

*(v3.5)* The board sends the product fields only to a tablet that asked for
them: `GET_DEVICE_TABLE` with `format = 1`. It remembers the last format asked
and uses it for the unsolicited push too; a pre-v3.5 tablet never sends the
byte and keeps receiving the v3.2 entries. A pre-v3.5 board ignores the byte
and answers with bit 7 clear. The board learns the fields from each unit's
`NAME_ANNOUNCE` and keeps them in its device table (NVS), written only when
they change. **The board is not an entry of its own table:** after the pages
of a `format = 1` request it sends **its own `NAME_ANNOUNCE`** (§7.11) on the
serial link — its name and zone, `ROLE = 0xFF` (it has no mesh role), and its
`PRODUCT`, `HW_REV` and `FW`. That is how the tablet knows what the board runs,
before and after the board updates itself (§13.3).

### 7.13 CODE — `MSG_TYPE 0x0C` (uplink, board → central, **setup channel only**) — variable, ≤ 90 bytes

*(v3.2)* Reply to `GET_CODE`. Same layout as the `SET_INSTALLATION`
ARGS: `system_id u16 ‖ channel u8 ‖ mesh_id u8 ‖ ssid_len u8 ‖ ssid ‖ psk_len u8 ‖ psk ‖ safr_psk[16] ‖ name_len u8 ‖ name`.
Encrypted under the setup-channel key (§3.1), header SYSTEM_ID `0x0000`. Never
sent on the mesh.

### 7.14 PARENT_PROBE — `MSG_TYPE 0x0D` (ESP-NOW broadcast) — payload 1 byte

*(v3.2; blueprint §9.2 leaf discovery + lifecycle §6 survey)* Authenticated
with the installation key like every frame; `DST_MAC` = broadcast.

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | PURPOSE: `0` parent discovery (battery leaf looking for an AC parent) · `1` survey (range test, TEST button on a unit with no network) |

### 7.15 PARENT_OFFER — `MSG_TYPE 0x0E` (ESP-NOW unicast, neighbour → prober) — payload 4 bytes (3 before v3.13)

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | PURPOSE (echoes the probe) |
| 1 | 1 | RSSI_SEEN (int8 dBm) at which the probe was received |
| 2 | 1 | LAYER of the answering unit (`0xFF` = not on a mesh) — lets a leaf prefer a shallow parent |
| 3 | 1 | PATH *(v3.13, 2026-11-18)*: int8 dBm, the weakest unit-to-unit link between the root and the answering unit — what it says in its `PATH_ADVERT` (§7.16) when that is `COMPLETE`; `0` = it is the root; `0x7F` = not known (no path, in a move, a parent whose advert is not believed, the board). Absent in a 3-byte offer = not known. |

Survey (`PURPOSE = 1`): the prober is any provisioned AC node or leaf with no
path to the board; it sends the probe four times 1.2 s apart under the same
MSG_ID (outlasting a unit's ~3 s router scan). **Every** provisioned unit holding the code answers each copy — AC
nodes, awake leafs and the board (LAYER `0x00` in its offer) — and shows the
RSSI it heard the probe at on its LED for 1 s (green ≥ −75 dBm, yellow ≥ −85,
red); the prober's LED is dark for the 4.5 s window (TEST locked), it counts
one answer per SRC_MAC and blinks once per answering unit in the colour of
`min(RSSI_SEEN, own rx RSSI)`; no answer = one red blink; base pattern back =
unlocked. Parent discovery (`PURPOSE = 0`) *(v3.4, 2026-09-28)*: every **AC
node** answers — with its LAYER when ONLINE, with **`LAYER 0xFF`** when it has
no path to the board ("here, but no board yet"); the **board never answers**
`PURPOSE = 0` (it is not a leaf's parent). The leaf binds only to a LAYER ≠
`0xFF` answer; §12.3 has the selection rule and the back-off.

### 7.16 PATH_ADVERT — `MSG_TYPE 0x18` (ESP-NOW broadcast, mains unit → mains units) — payload 11 + 6·CHAIN_COUNT bytes *(v3.12, 2026-11-16)*

**Why.** Mesh-Lite chooses a unit's parent once, when it joins, by the signal of that one hop, and
looks again only when the unit's level changes. A unit that joined the root at −85 dBm stayed there
beside units it heard at −50, and the units under it — which heard *it* at −50 — never knew their
path had a −85 link in it (building, 2026-11-16). With this frame each unit knows the **path** every
neighbour offers, and moves by itself when another is clearly better.

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | VERSION = `1` (another value: the frame is ignored) |
| 1 | 1 | FLAGS — bit 0 `COMPLETE`: CHAIN reaches the root and PATH counts every link down to this unit · bit 1 `FULL`: its access point takes no more units · bits 2–4 `ALARM` *(2026-11-16)*: `0` = no alarm known, `1` = the sender is in alarm, `n` = a unit in alarm is n−1 radio hops from the sender (up to 7) · bit 5 `HELD` *(v3.14, 2026-11-23)*: the sender has no path because the **central** is not there — it is the root that had its session with the board and lost the board, or its parent says `HELD`; never together with `COMPLETE` · bits 6–7 zero |
| 2 | 1 | LEVEL of the sender (1 = the root) |
| 3 | 1 | PATH — int8 dBm: the **weakest unit-to-unit link** between the root and the sender. The root says `0` (no link above it; its own link to the board is not counted — every path shares it) |
| 4 | 6 | AP — the address of the sender's access point: what a child attaches to (its SSID is `NET_SSID` + `-` + the last three bytes of `SRC_MAC`) |
| 10 | 1 | CHAIN_COUNT (0…14) |
| 11 | 6·n | CHAIN — the access points above the sender, its parent first, the root last |

**Who sends it.** Every mains unit that is in the mesh — the root with its session to the board
(otherwise without `COMPLETE`), a child attached to another unit — every **10 s** (plus up to 2 s),
`DST_MAC` broadcast, no `F_ACK_REQ`, encrypted and authenticated like every frame. Not a unit whose
access point is closed, nor one in the middle of a move. A child's PATH is the weaker of its own
link to its parent (the station's signal, smoothed) and the PATH its parent last said; it is
`COMPLETE` only when its parent's was. The board and the battery units never send it.

**Where it travels.** ESP-NOW only, on a type byte of its own (`0xD3`; the survey and the leaf link
use `0xD2`, §12.1) — so a unit with firmware from before 3.12, a battery unit and the board never
see it: on `0xD2` an older unit would take it for a frame of a leaf and pass it up to the central.
It is **never** relayed, never sent on the mesh, never reaches the board or the tablet. It does not
go through the receiver's replay and dedupe tables of §9.1/§10 (a dozen neighbours every 10 s would
push real traffic out of them): the receiver keeps the last `(BOOT_CTR, MSG_CTR)` per sender and
drops anything not newer.

**What a receiver does.** It keeps, per sender, the signal the adverts arrive at (smoothed), and
believes a sender heard **3 times** with no gap over **45 s**. The path it would have through a
neighbour is `min(signal the neighbour is heard at, the neighbour's PATH)`; the path it has is
`min(its link to its parent, its parent's PATH)`. A unit **moves** to the neighbour with the best
path when all of this holds, for **3 minutes** in a row (plus up to 30 s, by its address, so two
units do not leave together):

- its own path is **below −80 dBm** — a path that works is left alone (−75 until 2026-11-16; −80 by
  the owner's decision: only units under −80 are reorganised);
- the other path is **≥ 10 dB better** (the margin also covers what one number cannot say: the
  advert is heard in one direction only) — **≥ 5 dB** for the first **10 minutes** after the unit
  attached to a parent it did not choose by its path (Mesh-Lite's join, or the way out of "no
  path" below): after a power cut the units return in any order and each takes the first one it
  hears;
- the neighbour is `COMPLETE`, not `FULL`, at level ≤ 14, and the unit itself is **not in its
  CHAIN** (a unit never attaches to a unit that hangs from it);
- the unit is a child (never the root — `ROOT_TAKE`, §7.6, is how a root changes), ONLINE, the
  central heard through its parent in the last 60 s, not in alarm, no event of its own waiting for
  an ACK, and **no COMMAND seen for 10 minutes** (any command but `LINK_CHECK`: a test, an update or
  an edit is going on, and the tree holds still);
- **no unit it hears of is in alarm**: a unit in alarm says `ALARM = 1` in its advert, a unit that
  hears a number says the smallest it hears plus one (nothing above 7), and nobody moves while its
  own number is not 0. One advert is enough, no older than 45 s; when the alarm is reset the word
  dies out by itself in about a minute. (An alarm's frames go straight to the root: a unit on the
  way never sees them, so this is how it knows.) A battery unit's alarm is not said this way;
- it did not move in the last **10 minutes** — 20, 40, then 80 after each further move, back to 10
  after 6 hours without one.

**The move.** The unit pins that one access point as the only parent it takes, leaves its parent
and attaches (a few seconds; its own units stay attached to it and are off the air meanwhile — an
alarm raised then is retried and arrives late, as on any re-parenting). Level 1 is barred for those
seconds, so a unit that misses its new parent in one scan never dials the board as a second root.
Not attached in **45 s**: it takes any parent again and does not try that one for 30 minutes (a
move to a *better* path only — a unit with no path has its own, shorter numbers below). The
pin stays until the station loses that parent; from then on it looks for a parent as any unit does.
Nothing is stored: after a restart the unit joins as before and looks at the paths again. The
central sees the result in the unit's next HEARTBEAT (PARENT, LAYER) and TOPOLOGY.

**Why a swap needs nobody to step aside.** In the building above, a unit under the −85 parent
learns its path is −85, hears the root's advert at −65 and moves to the root by itself; the old
parent then hears its former child — no longer under it, with a good path — and moves under it.

**A unit with no path (2026-11-16; rewritten 2026-11-23, v3.14).** A unit that loses its parent
and finds no other is sent to the board by Mesh-Lite and calls itself level 1 from then on — and a
level-1 unit looks for the board only, never for a parent again. Out of the board's reach — where
most units of a building are — it stayed so (building, 2026-11-16). The first rules for it waited
60–90 s before looking, gave one neighbour 45 s, **refused that neighbour for 30 minutes when the
attach was missed**, and the unit's own restart never came, because "attached to nothing and the
board is not on the air" was read as "the board is off". Units stayed offline for hours until
restarted by hand (2026-11-23). A fire alarm unit with no path is the worst state there is; every
way out is now short, and **none of it changes the choice of a better parent above** — that is for
a unit whose path works.

- **It says so.** A unit that is not in the mesh — attached to nothing, or holding the root's role
  with no board — sends its advert without `COMPLETE` (LEVEL as the library has it, PATH `0`, no
  CHAIN) instead of staying silent, so the units under it and around it stop believing what it
  said before at the next advert, not 45 s later.
- **Its parent went off the air** (attached to nothing, level ≥ 2): Mesh-Lite gets **6 s** for its
  own first try at the same parent — a parent that only blinked keeps its unit and the tree keeps
  its shape — then the unit goes to the neighbour with the best path among those that are
  `COMPLETE`, not `FULL`, not under it, at level ≤ 14. For **60 s** it does not believe the units
  whose CHAIN goes through the parent it lost: they say `COMPLETE` until the news reaches them, one
  advert per level. (The parent itself, heard `COMPLETE` again, ends that wait at once.)
- **It holds the root's role with no board** (level 1, attached to nothing, no session): the same
  move, as soon as the Wi-Fi driver has said once that the board's access point is not on the air,
  or after **20 s**.
- **Its parent gives it nothing** (attached, nothing of the central down for **30 s**, the parent's
  advert not `COMPLETE`): the same move, if a neighbour has a path. **Nobody `COMPLETE` in reach**
  means the central is silent for everyone — it restarted, or it is off — and the unit **stays
  where it is**; the older rule (60 s, then Mesh-Lite's own choice, doubling to 10 minutes) goes on
  as before.
- **The move for a unit with no path** has **20 s** (Mesh-Lite is asked to scan again every 7 s
  meanwhile; by itself it scans once and then waits 10 s). Not attached: that neighbour is passed
  over for **30 s** and the next one is tried at once — never the 30 minutes of a move to a better
  path. The waits between moves do not apply.
- **Nobody says it has a path, and the unit never had the board:** every 30 s it bars level 1 for
  20 s with no parent pinned, so Mesh-Lite takes any unit it hears, as at start (the adverts may be
  what is not heard).
- **The root that had the board keeps still.** A unit that had its session with the board and lost
  the board itself keeps the role and the mesh (§9.2), and says `HELD`. A child whose parent's
  advert says `HELD` says it too. Such a unit goes to a `COMPLETE` neighbour when one appears, and
  otherwise does nothing — and does not restart itself.
- **Last resort: the restart** (siot_netcore). A path is proven by a frame of the central coming
  down (the board's HEARTBEAT every 15 s) or, on the root, by its session with the board. A unit
  with no proof for **2 minutes** restarts itself, and again every **4 minutes** while it stays so
  — Mesh-Lite keeps state that only a restart clears, and every unit that ever stuck came back on
  RESTART. Not while its tree is `HELD`. **An alarm survives it** (RTC memory): the unit comes back
  in alarm, LED and 60 s re-announcement included (§7.2). *It replaces "out of the mesh for 5
  minutes, never in alarm" (2026-11-06).*
- Afterwards the unit tells the central what happened: `OUTAGE_REPORT`, §7.17.

Every start looks for a parent afresh: the library's RTC state is erased at boot.
*The 2026-11-16 rules ran on the building. The 2026-11-23 rewrite builds and is host-tested
(`test_path.c`: the lost parent's branch, the one-round skip, `HELD`); **not run on units yet**. The
table cannot put a unit out of the board's reach, so there is a bench build that is deaf to the
board (`firmware/build.sh node --deaf`, `docs/ota/before-production.md` item 12).*

**Bench times.** While `SIOT_PATH_BENCH_TIMES` is 1 (`docs/ota/before-production.md` item 11) the
three waits above — 3 minutes with the better path in sight, 10 minutes after a command, 10 minutes
after a move (doubling to 80) — are **1 minute** each (the last doubling to 8), and the 10 minutes
of the 5 dB margin after a join are **3**.

*Written 2026-11-16; host-tested (`test/host/main/test_path.c`). First run on units the same day, on
the building above with the bench times: the tree re-formed by itself and was judged to work (seen
on the map, no console captured). Not yet run with the production times. The −80 line, the 5 dB
margin after a join and `ALARM` were written later the same day: host-tested, **not run on units**.*

#### 7.16.1 Asking the parent before leaving it *(2026-11-25)*

A unit used to judge its path by listening only: the board's HEARTBEAT comes down every 15 s and each
unit passes it on **once**, to all its children, with no second try. Two lost in a row were 30 s of
silence, and a unit whose parent's advert did not vouch for a path at that moment left a parent that
worked (bench, 2026-11-25: "ficou 44 s sem caminho" on a table where every unit heard 8 of 8).

A unit now **asks** before it decides. This is not a SAFR frame: it is two raw messages of the mesh
link itself, between a unit and its parent, like the two that carry SAFR frames up and down.

| Message | Mesh-Lite raw id | Direction | Payload |
|---|---|---|---|
| ASK | `0x53414651` ("SAFQ") | child → its parent | `VERSION = 1` (1 byte) |
| ANSWER | `0x53414641` ("SAFA") | parent → **all** its children | `VERSION = 1` ‖ `AGE_S` u16 big-endian (3 bytes) |

`AGE_S` = how many seconds ago the parent had **proof of a path**: `0` for the root with its session to
the board; for any other unit, since the last frame of the central that came down to it or since the
proof its own parent answered with, whichever is newer; `0xFFFF` = none.

**Rule.**

- 20 s with nothing from the central: the unit asks, 3 times, 3 s apart (then once every 30 s while
  it stays where it is).
- The parent's proof is the unit's own, from the moment it was made: the 30 s start over from there,
  the unit stays, nothing is recorded and nothing is reported. A unit that learns a newer proof this
  way passes it on to its own children at once, so one question settles the whole branch below.
- 30 s with no proof, and the parent **answered** within the last 10 s (it has nothing newer either):
  the parent itself says it has no path — the unit goes to a neighbour that has one, whatever the
  parent's advert says.
- 30 s with no proof and **no answer** (a parent on a firmware before this one, or gone): the rule as
  it was — it leaves only if the parent's advert does not vouch for a path.

Not touched: nobody in reach with a path = the unit stays; 60 s with no *frame* actually coming down
(doubling to 10 min) = the unit looks for another parent whatever the answers said; 2 minutes with no
frame = the restart (§7.17). The messages are not authenticated beyond the mesh's own Wi-Fi key: a
false "yes" can hold a unit for those 60 s at most, a false "no" changes nothing unless the central
has been silent for 30 s.

*Written 2026-11-25; the node image builds. **Not run on units.** It helps only between two units that
both run it.*

---

### 7.17 OUTAGE_REPORT — `MSG_TYPE 0x19` (uplink, mains unit → central) — payload 12 bytes, 26 for a move *(v3.14, 2026-11-23; v3.15, 2026-11-24)*

**Why.** Units are on a ceiling; nobody reads their console. A unit that was without a path to the
central — for minutes or, before v3.14, for hours — left no trace but the gap in its heartbeats.
With this frame the unit says, **once it is back**, how long it was out, how it began, what it
tried and whether it had to restart itself.

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | VERSION = `1`; `2` when the fourteen bytes of a move follow *(v3.15)* |
| 1 | 4 | DURATION_S — seconds with no proof of a path (§7.16), restarts of this outage included |
| 5 | 1 | CAUSE — how it began: `0` not known · `1` no path since the unit started · `2` its parent went off the air · `3` attached, and nothing of the central came down · `4` the root: its session with the board dropped · `5` at the board and not its root (told to yield, or never proven) · `6` *(v3.15)* it **left its parent by itself**, for a unit with a better path (§7.16) |
| 6 | 1 | FLAGS — bit 0: it held the root's role with no board in reach · bit 1: it was under a parent with no path · bit 2: it was attached to nothing, as a child |
| 7 | 1 | RESCUES — moves to a neighbour that said it had a path |
| 8 | 1 | RESCUES_MISSED — of those, the ones that did not attach in time |
| 9 | 1 | ANY_ROUNDS — rounds of "any parent Mesh-Lite finds" |
| 10 | 1 | RESTARTS — times the unit restarted itself for having no path |
| 11 | 1 | END — how it came back: `1` moved to a neighbour with a path · `2` as the root, on the board · `3` otherwise (Mesh-Lite's own choice, or the path of the parent it had came back) · `4` *(v3.15)* on the unit with the better path it left its parent for |
| 12 | 6 | TO *(VERSION 2)* — the unit it went for (its SAFR address) |
| 18 | 6 | FROM *(VERSION 2)* — the unit it left; all zero = not known |
| 24 | 1 | PATH_BEFORE *(VERSION 2)* — int8 dBm, the path it had; `0x7F` = not known |
| 25 | 1 | PATH_AFTER *(VERSION 2)* — int8 dBm, the path the other unit offered |

**When.** An outage begins when nothing has proven a path for 20 s and ends at the next proof. It
is reported when the link did something about it (CAUSE, FLAGS or a counter is not zero), and a
start that took 60 s or more to find the mesh is reported as CAUSE `1`. **Not** reported: an
outage during which the unit's tree said `HELD` (the central was off; it knows, and every unit
saying so at once would be a storm) — unless the unit restarted itself in it. A silence with
nothing done about it (the central restarted) is not an outage of the unit and is not reported.

**A move to a better path *(v3.15)*.** A unit that leaves its parent for a better path (§7.16)
is off the air for some seconds, and so is everything under it. It says so: `CAUSE 6`, and
`VERSION 2` with where it went. It is reported **every time**, once the path is proven again —
also when the move took a few seconds and never became an outage (`DURATION_S` is then the
seconds from leaving to that proof); `END 4` = it is on the unit it went for, any other `END` =
it did not get there. A move that became an outage (20 s with no proof) is reported by the rule
above, with `CAUSE 6` as how it began; if the unit restarted itself meanwhile, the fourteen bytes
are not kept and the report is `VERSION 1` with `CAUSE 6`. The units under it report as before
(`CAUSE 3`): that they were under a unit that was moving is read at the central, from the two
reports standing in the same seconds. A central reads `CAUSE 6` with no restart as news, not as
a trouble, however the move ended *(2026-11-25: a reorganisation is never listed as a problem; it
was "`VERSION 2` with `END 4` and no restart")*.

**How.** `F_ACK_REQ`, `DST_MAC` broadcast: sent again with the **same `MSG_ID`** (fresh `MSG_CTR`)
until the central's ACK comes down — 3 × 2 s, then once a minute, 8 tries in all, then dropped.
The central lists a report once: a copy of the same unit that says the same within 10 minutes is
ACKed and not listed again.
What happened before a restart is carried over it in RTC memory (not over a power cut). The board
relays it unchanged like every uplink frame; it keeps nothing of it. The tablet records it in the
unit's history (reference §3.6.1 `DeviceEvents`, `msgType 0x19`) and ACKs it; a tablet that does
not know the type ACKs it all the same.

*Built and host-tested 2026-11-23 (v3.15: 2026-11-24); **not run on units yet**.*

---

## 8. The root event journal ⛑ EN 54-25 "no alarm lost"

- The root appends **every EVENT it forwards or originates** to a journal:
  `{JRN_SEQ, ORIG_SRC_MAC, 17-byte EVENT payload}`.
- Capacity: at least **64 entries** (mock: RAM ring buffer; real hardware:
  flash-persisted so it survives a root reboot — required for certification).
- JRN_SEQ starts at 1 and never resets while the journal persists; the mock
  restarts at 1 each boot (acceptable only because the central treats a
  JRN_SEQ *lower* than its stored value as "journal was reset — request from
  0").
- The journal is drained by EVENT_LOG_REQ/DATA (§7.8/§7.9). Live traffic —
  especially ALARM — always preempts replay traffic in the root's TX queue.

---

## 9. Delivery assurance

### 9.1 ACK / fast-retry state machine

```
sender (needs ACK)                      confirmer
      │ frame (F_ACK_REQ, MSG_ID=n)          │
      ├────────────────────────────────────►│  validate CRC → SYSTEM_ID →
      │                                      │  decrypt → process
      │◄────────────────────────────────────┤  ACK { ACKED_MSG_ID = n, STATUS }
      │
      │ no ACK after 2 s → retransmit (same MSG_ID, FRESH MSG_CTR) ×3
      │ still no ACK → local TROUBLE COMM_FAULT
      │ if the frame was an ALARM → continue per §7.2 (60 s F_RETX
      │ re-announcements, forever, until restore/RESET)
```

- Retransmissions reuse **MSG_ID** (so the receiver can dedupe) but must use a
  **fresh MSG_CTR** (CCM nonces are never reused, even for identical plaintext).
- Receivers deduplicate: EVENTs by `(SRC_MAC, DEV_SEQ)` (§6); everything else
  by `(SRC_MAC, MSG_ID)` within a 30 s window. Process once, **ACK every time**.
- **A duplicate is relayed onward like the first copy** *(v3.6, 2026-10-26)*: the board relays a
  duplicate COMMAND / TIME_SYNC into the mesh, a node relays a duplicate downlink frame to its
  children (the mailbox hook of §12.5 still queues a leaf's copy once). A duplicate here is the
  sender's retransmission, and the copy it is resent for may have been lost on the hop *below* the
  node that already saw the MSG_ID — every hop down is one broadcast with no retry. Before, the
  retry stopped at the first hop that had seen the frame and never reached a unit two hops away.
  The tree has one path down, so each hop receives a frame once: no loop, no storm.
- **A COMMAND into the mesh is retried until the unit confirms** *(v3.6)*: the board ACKs every
  COMMAND before relaying it (§7.5), and that ACK used to end the central's retries. Now, for a
  COMMAND addressed to a powered unit, the central keeps retransmitting (same MSG_ID, fresh
  MSG_CTR, 2 s apart, 3 transmissions in all) until the **unit's own** ACK comes up; for a
  broadcast, until every online powered unit has ACKed — and *(2026-10-28)* **once the board took
  the broadcast, each retry is addressed to the units still missing, one frame per unit, same
  MSG_ID** (never the broadcast again): a unit that confirmed is not sent the command twice, and
  the board's ACKs of those unit-addressed copies count as nobody's confirmation. A battery unit's command is not retried —
  it waits in the parent's mailbox (§12.5) for the unit's next wake. The board's ACK still lights
  the first check on the map; the unit's the second. Three transmissions turn a link that loses
  half its frames from a coin toss into ≈ 88 % delivery; a link that loses more still reads
  "sem resposta" — honestly, and now with the loss on the unit's card (§7.3 DL_HEARD, §9.4).

### 9.2 Uplink supervision (device → central) ⛑ NFPA 72 ≤ 200 s / EN 54-25 ≤ 300 s

**Root gone (v3.3).** The board knows the root is dead before anyone's silence
rule does: the root's TCP session is aborted by TCP keepalive ~5 s after its last
segment. The board then marks the unit it last saw at LAYER 1 / ROLE root as
`missing` in its device table and pushes the table (§7.12). The central treats
the board's `missing` as authoritative whenever the table is newer than its own
last frame from that unit; any later authenticated frame from the unit makes it
online again on both sides. The silence rule below stays as the backstop and is
what still applies to a non-root node.

**Role change announce (v3.3).** A node whose Mesh-Lite level changed sends
HEARTBEAT + TOPOLOGY as soon as the new path is proven — root: its board session
is up; child: a downlink frame arrived after the change — retrying until both
frames left, then restarts its 15 s heartbeat timer. The board sends its own
HEARTBEAT (up and down) the moment a root connects, which is that proof for the
whole re-formed tree.

| Sender | HEARTBEAT | TOPOLOGY |
|--------|-----------|----------|
| root / relay (powered) | every 15 s | on a level change only (§7.4) |
| leaf (sleeping) | every 60 s (on wake), ACKed by its parent (§12) | once per bind (§12.7) |

**Rule:** if the central hears nothing (no frame of any type) from a known
device for **3 × its heartbeat interval** (45 s powered, 180 s leaf), it must
raise a synthetic TROUBLE "device missing" and mark the device offline. Both
detection times sit inside the 200 s (NFPA) and 300 s (EN 54-25) limits with
margin for one lost heartbeat. Any valid frame restores the device.

### 9.3 Downlink supervision (central → root) ⛑ UL 864 / EN 54-25 both-directions

Heartbeats prove the uplink; nothing in v2 proved the *downlink* more than
hourly. v3 rule: while the link is up, the central sends **CMD LINK_CHECK every
30 s** (F_ACK_REQ); the board answers it and keeps it off the mesh. Three consecutive unconfirmed LINK_CHECKs (~36 s worst
case with fast retries) → the central raises a link TROUBLE ("falha no enlace
de descida") — well inside 200 s.

The central's **USB link status** additionally follows the stricter local rule:
the link is "connected" only when the port is open **and** a structurally valid
frame arrived within the last **20 s** (one 15 s board HEARTBEAT plus margin;
was 10 s, which would flap on a healthy link). Past that the link is
**stalled**: the port is open — a USB-UART adapter stays enumerated when the
board behind it dies — but the board is silent. Every device is then offline at
once and the central raises one TROUBLE ("placa sem resposta"), restored when
the board's frames return. *(v3.3, 2026-09-27; before, a dead board behind an
open port was only noticed by LINK_CHECK ≤ 36 s and per-device silence 45 s.)*

**Node-side board supervision (v3.3).** A node counts the board as reachable
while any downlink frame arrived within the last 90 s — in steady state the
board's downlink HEARTBEAT (§7.3) every 15 s, i.e. 6 missed heartbeats. A node
whose mesh is up but whose board is silent stays in "finding the network" (LED
white breathe) and its TEST button runs the range survey instead of a walk test.

### 9.4 Link-quality trouble

Receivers count CRC failures and auth failures per rolling window. Sustained
corruption (≥ 5 failures within 60 s) must raise a TROUBLE ("qualidade do
enlace degradada") even if some frames still get through — degraded is not
"working". ⛑ UL 864 monitoring for integrity; EN 54-25 interference immunity.

**Weak link and downlink loss (v3.6, 2026-10-26) — withdrawn 2026-11-18.** The central no longer
applies the two rules below: units choose and change their parent by path signal on their own (§7.16,
§12.3), and the flag misread strong links. `DL_HEARD` / `DL_MAP` stay on the wire as readings. As it
was: two rules the central applied to every
powered node, both from its HEARTBEAT (§7.3), neither touching "online" (§9.2 stays the silence rule):

- **Weak link:** `RSSI_TO_PARENT` < **−85 dBm** — the leaf bind threshold of §12.3, applied to nodes.
  The unit is flagged "enlace fraco" on the map and its card, with the advice to put a node between
  it and its parent. A flag, not a trouble: a weak link that loses nothing is a warning.
- **Degraded link:** `DL_HEARD` ≤ **6** of 8 (≥ 25 % of the board's heartbeats lost over 2 min) →
  the central raises the TROUBLE "qualidade do enlace degradada" on that unit (the §9.4 trouble,
  raised by the central from the unit's own count, like "device missing" of §9.2); restored when the
  unit reports **8** of 8 again. `0xFF` (not 120 s on the link yet) and a 20-byte heartbeat (older
  firmware) say nothing and change nothing.

---

## 10. Receiver algorithm (both sides)

1. Scan the byte stream for `0xA5`.
2. Read LEN (bytes [2..3]); reject if `< 34` or `> 250`; wait for LEN bytes.
3. Verify CRC16 over `[0 .. LEN-3]` against `[LEN-2 .. LEN-1]`.
   Fail → **discard exactly 1 byte** (the false SOF) and rescan.
4. Check VER: `0x03` full processing; `0x02`/`0x01` decoded read-only by the
   central for old stored packets; anything else → "bad version" diagnostic.
5. Check SYSTEM_ID: foreign → count + drop (no decryption attempt).
6. Check F_ENC: absent in production mode → `plaintext_rejected` diagnostic,
   stop (§4.1).
7. Build nonce from header, decrypt+verify CCM (AAD = bytes 0..29).
   Tag fail → diagnostic "auth failed"; never update device state from it.
8. Replay check (§4). Parse payload by MSG_TYPE.
9. Dedupe (§9.1) — EVENTs by DEV_SEQ, others by MSG_ID.
10. If F_ACK_REQ (and frame was fully valid): send ACK — even for duplicates.
11. Apply latching rules (§7.1.4).

---

## 11. Compliance work that lives OUTSIDE this protocol

Recorded so nobody mistakes the protocol for the whole certification story:

- **Root as certified control unit**: watchdog, supervised redundant power
  (mains + battery, both monitored), flash journal, and local sounder output —
  UL 864 / EN 54-2 hardware requirements.
- **Battery runtime characterization**: BATT_LOW must fire with ≥ 7 days
  (NFPA 72) / ~30 days (EN 54-25) of operation left — needs real hardware
  power profiling; the % threshold is then derived, not guessed.
- **Trouble re-sound**: UL 864 requires unacknowledged troubles to re-annunciate
  every 24 h at the panel — an app/panel behavior, not a wire format.
- **Event history retention**: NFPA 72 requires a panel event log; the app's
  Drift `DeviceEvents` table is append-only and must stay that way.
- **Sleeping-leaf command mailbox**: *(v3.4)* specified in §12.5 — the `PENDING`
  flag on the parent's heartbeat ACK, the parent-side queue, and the drain on
  wake. `SET_DEVICE` and `DECOMMISSION` addressed to a leaf ride it
  (`docs/others/installation-lifecycle-v1.md` §5.2). Until the leaf firmware
  exists (`phase2-leaf-brief.md`) the board keeps the pending flags in its table.
- **Leaf battery life**: the standards' minimum battery life for radio devices
  (NFPA 72: at least 1 year; EN 54-25: at least 3 years — **verify against the
  purchased editions**) is a hardware + cadence question, §12.12; the protocol
  fixes the wake cost, POC D measures it.

---

## 12. Leaf link — battery detectors over ESP-NOW *(v3.4, 2026-09-28)*

Normative for battery leafs and for the **parent duties** of AC nodes. Decided
2026-09-28 (blueprint §5.1, §5.2, §6; lifecycle §5.2, §6 and the installation
guide follow this section). Everything here is additive: existing payload
layouts are unchanged, new fields are appended, new behaviour hangs on reserved
bits.

### 12.1 Transport rules

1. **ESP-NOW only** after provisioning: station interface, never associated,
   installation `CHANNEL` from the code, no scanning ever. The one exception is
   the OTA pull (OTA blueprint §3.5), gated by battery ≥ 60 %.
2. Every ESP-NOW frame is an ordinary SAFR v3 frame, `LEN ≤ 250`, authenticated
   under the installation key. The SAFR header is untouched by the transport:
   an uplink EVENT still has `DST_MAC` = central; only the **ESP-NOW peer
   address** (parent MAC or broadcast) changes.
3. On a node ESP-NOW belongs to Mesh-Lite (`esp_mesh_lite_espnow_*`, data-type
   byte `0xD2`, as in §7.14); the board uses raw ESP-NOW with the same prefix.
4. **Unicast to the bound parent** for everything except `PARENT_PROBE` and the
   alarm fallback (§12.6). A unicast is acknowledged at the 802.11 MAC layer
   (the ESP-NOW send callback reports success or failure): that is the
   **hop-delivery proof**. The SAFR ACK on top is the **application proof**.
5. **Peers:** a parent adds a leaf as an *unencrypted* ESP-NOW peer when its
   frame arrives, answers, and drops it (IDF 5.5.2: 20 peers total, 6
   encrypted). SAFR does the cryptography.
6. Rate: the base 1 Mbps rate (best sensitivity; a Mesh-Lite link needs a
   stronger signal than one ESP-NOW frame — hence the thresholds of §12.3).

### 12.2 Leaf states and the wake cycle

A deep-sleep wake is a reboot: all leaf state lives in RTC memory (parent MAC,
channel, miss counter, state, outbox, "announced" flag, **last `MSG_ID`**),
mirrored to NVS where §12.6 says so.

**`MSG_ID` continues across wakes** (amended 2026-09-29). A leaf does not
restart at 1 on every wake: receivers dedupe by `(SRC_MAC, MSG_ID)` for 30 s
(§9.1) whatever the `BOOT_CTR`, so a restarted counter made two wakes within
30 s look like one frame repeated — the second TEST press lit no node, a walk
test sent right after a heartbeat was journaled as a repeat by the board, and
an ACK kept for the previous wake could be taken for this wake's. With no RTC
state (power-on) the leaf starts at `BOOT_CTR << 4`.

```
SETUP ──/provision→ STORED_UNBOUND ──bind→ BOUND ──2 misses→ (probe) ──nobody→ COMM_FAULT
                                            │  ▲                                     │
                                            │  └──── any parent answers ◄────────────┘
                                            └──ALARM→ ALARM_ACTIVE ──RESET / restore→ BOUND
```

Wake sources: **timer** every `HB_INTERVAL` = **60 s** (fixed in v3.4, §12.12),
**sensor** (GPIO 4, smoke / heat threshold), **button** (GPIO 21, §12.8).

Timer wake, in order:

1. Radio on, installation channel.
2. **Outbox drain** (§12.6): every stored EVENT, oldest first.
3. `HEARTBEAT` unicast to the bound parent, `F_ACK_REQ`.
4. Wait **≤ 100 ms** for the parent's ACK (§12.4). MAC failure → one retry, then
   count a **miss**.
5. ACK with `PENDING` → stay awake and receive `DETAIL` frames (§12.5), ACK
   those that carry `F_ACK_REQ`.
6. Sleep. **Hard budget 500 ms** outside alarm: whatever state the exchange is
   in, the leaf sleeps at the budget; undelivered mailbox frames wait.

**No LED in sleep, ever.** A leaf shows patterns only while awake: the setup
window, the verdict after provisioning, a button press, the COMM_FAULT chirp
and (amended 2026-11-25) the heartbeat of each wake (§12.8). The heartbeat's
pulses keep the unit awake ≈ 1.1 s past the exchange — outside the 500 ms
budget, which still bounds the exchange itself.

### 12.3 Parent discovery, binding and back-off

- **Probe:** `PARENT_PROBE {PURPOSE = 0}` broadcast, listen ≈ 200 ms. Every AC
  node answers (`PARENT_OFFER`, §7.15): ONLINE ones with their LAYER, the others
  with `LAYER 0xFF` — heard, listed in the leaf's TOPOLOGY, **never bound**.
  **First contact** *(2026-10-09)*: while the leaf has never bound since it was
  provisioned, a discovery is **3 copies 300 ms apart** (same `MSG_ID`, fresh
  `MSG_CTR`, as the survey's), listening ≈ 800 ms in all; each copy's send status
  is checked and a copy that did not leave the radio is sent once more at once.
  A probe is a broadcast nobody acknowledges: one copy at the first second of a
  cold boot was lost often enough that a just-provisioned leaf went silent until
  its button was pressed. A leaf that has bound once re-probes with one copy.
- **Link quality** of a candidate = the weaker direction:
  `min(RSSI_SEEN in the offer, RSSI at which the leaf received the offer)`.
- **Selection** *(v3.13)*: the best **path** wins — the weaker of the link and
  the `PATH` of the offer (§7.15; a parent that says none, or is the root,
  counts by the link alone) — and lower `LAYER` breaks ties. A near unit that
  itself hangs from a −88 dBm link is a −88 path. Prefer candidates
  with link ≥ **−85 dBm**; if none reaches it, bind to the best anyway (a weak
  parent beats none) — the leaf's `TOPOLOGY` (§12.7) exposes the weakness to the
  tablet.
- **A better parent** *(v3.13, 2026-11-18)*: a leaf used to keep the parent of
  its first bind for as long as it answered, whoever came up nearer since
  (after a power cut each leaf took the first unit that had a path, and stayed
  for 24 h). Now, on every heartbeat the parent ACKs, the leaf's path is
  `min(RSSI of that ACK, link of the last probe, PATH of the parent)`. Below
  **−80 dBm** for **3 heartbeats in a row**, it probes — **2 copies 300 ms
  apart**, after the heartbeat and the mailbox drain, so a search never costs
  a command — and moves only to a path **10 dB better**; the parent's own
  answer renews what the leaf knows of it (link in both directions, `PATH`,
  `LAYER`) whether it moves or not. Then `TOPOLOGY` and `NAME_ANNOUNCE` to the
  new parent, as after any bind. No other search for **10 wakes**, doubling
  each time up to **80**, back to 10 once the path is good: a leaf with
  nothing better in reach spends one search every 80 min. Never with an event
  in the outbox, frames left in the mailbox, after `NO_PATH` (its own rule
  below), or on the wake of a firmware self-test or result. The same numbers
  as a mains unit's (§7.16), on the leaf's clock.
- **After a bind:** `NAME_ANNOUNCE` (once after provisioning, RTC flag; §7.11
  — *and again every 10th wake since 2026-10-29, ~10 min, one frame: the one
  announce could be lost between the parent and the board and nothing would
  ever tell the tablet the unit's name, endereçamento and product*),
  `TOPOLOGY` (§12.7), then the first `HEARTBEAT`.
- **Re-probe at once** *(2026-10-03)*: when a unicast to the parent gets **no
  MAC ACK** (two sends — the parent is off or out of reach), the leaf probes
  on that same wake (once per wake), binds to the best answer and sends the
  same frame (same `MSG_ID`) to it. A failed probe keeps the old parent. Before
  this, a TEST press with the parent off went red and its event waited ≈ 2 min
  in the outbox with other nodes in reach. A parent that answers at the MAC but
  not with its ACK is alive and is kept (the rule below).
- **Re-probe:** on the **2nd consecutive miss** (so a dead parent is replaced at
  ≈ 120 s, before the board's 180 s missing rule) — the outbox and the
  heartbeat then go to the new parent on that same wake; on the next wake after an ACK
  with `NO_PATH`; and once every **24 h** to pick up a better parent that
  appeared later.
- **Back-off while unbound:** offers were heard but all `LAYER 0xFF` (nodes
  exist, board not there yet) → probe **every wake**, so the leaf appears
  within a minute of the board arriving. Nobody answered at all → probe every
  **5 min** (every 5th wake); there is nothing to wait for and a probe is a full
  wake. **Exception, first contact** *(2026-10-09)*: a leaf that has never bound
  since provisioning probes on **every one of its first 10 wakes** whatever it
  heard — the installer is standing there; only after those does the 5-min rule
  apply. A **button press** on an unbound leaf also runs one discovery first
  (§12.8).

### 12.4 Leaf ACK (parent → leaf) — payload 9 bytes

The §7.5 ACK with 5 bytes **appended**:

| Off | Size | Field | What it is for |
|----|------|-------|---|
| 0 | 2 | ACKED_MSG_ID | as §7.5 |
| 2 | 1 | STATUS | bits 0–1 code; **bit 2 `PENDING` (0x04)**, **bit 3 `NO_PATH` (0x08)** |
| 3 | 1 | DETAIL | with `PENDING`: **number of queued frames** (≤ 4 will follow this wake); with `ERROR`: the v3.2 detail codes; else 0 |
| 4 | 4 | EPOCH (Unix s, UTC) | the parent's clock (from `TIME_SYNC`, §7.7); the leaf sets its RTC — `TIME_SYNC` is **never** queued for a leaf |
| 8 | 1 | CHANNEL | the installation channel as the parent sees it; differs from the leaf's stored one → the leaf switches and stores it (this is how `SET_CHANNEL` reaches leafs) |

`NO_PATH` = the parent is up but has no path to the board (no downlink frame in
90 s, §9.3). The parent still takes custody of the leaf's events (§12.6); the
leaf keeps the parent, probes on the next wake (§12.3) and treats a button press
as a survey (§12.8). `EPOCH = 0` = the parent has no clock yet; the leaf keeps
its RTC. Fields appended later are versioned by **length**: the firmware
offer (§13.5) is `OFFER_MSG_ID u16 ‖ OTA_OFFER ARGS` after these 9 bytes, on
a HEARTBEAT ACK only.

### 12.5 Mailbox — downlink to a sleeping leaf

- **What is queued:** any downlink frame whose `DST_MAC` is a leaf the parent
  has heard within `3 × HB_INTERVAL` (180 s): `COMMAND` (`SET_DEVICE`,
  `DECOMMISSION`, `RESET`, `SILENCE`, `IDENTIFY`, `TEST`, `RELAY_SET`, `RESTART` *(v3.10)*, `SET_LIMITS` *(v3.17)*), the
  central's `ACK` for a leaf frame still awaiting it. `TIME_SYNC` is never
  queued (§12.4), nor is `OTA_OFFER` — it rides the HEARTBEAT ACK (§13.5). Broadcast downlink is delivered to every
  leaf the parent knows.
- **Depth:** 4 per leaf. A newer `COMMAND` with the same `CMD` **replaces** the
  older one; a full mailbox drops the oldest and counts it.
- **Drain:** after an ACK with `PENDING`, the parent sends the queued frames
  **unchanged, in order, immediately**, at most 4 per wake; the leaf ACKs each
  `F_ACK_REQ` frame (the parent relays those ACKs up) and sleeps after the
  `DETAIL`-th frame or at the budget. Undelivered frames stay for the next wake.
  A frame is "delivered" when the leaf's radio acknowledged it at the MAC layer.
- **Which ACKs reach a leaf:** only an ACK that closes an EVENT the parent
  holds in custody (§12.6) is delivered or queued — the walk-test cyan and the
  end-to-end alarm ACK. The central also ACKs a leaf's HEARTBEAT (it carries
  `F_ACK_REQ`, §7.5); the parent drops those: the leaf needs nothing from
  them and a queued one would cost it a mailbox drain on every wake.
- **Immediate delivery:** a downlink frame for a leaf the parent heard within
  the last **3 s** (walk test, alarm: it is still awake) is sent at once; only
  if the MAC acknowledgement fails does it go to the mailbox. This is how the
  central's ACK reaches a leaf waiting for its cyan (§12.8).
- **Expiry:** entries are dropped after `3 × HB_INTERVAL` without a frame from
  that leaf, and when the leaf is next heard through **another** parent.
- **The board's device table is the truth, the mailbox is a cache:** on the
  first frame from a leaf — through any parent — the board re-originates every
  pending `SET_DEVICE` / `DECOMMISSION` for it (lifecycle §3.2), which fills the
  *current* parent's mailbox. A stale mailbox on the old parent is therefore
  harmless.

### 12.6 Uplink events — custody, alarm, outbox

**Every leaf EVENT carries `F_ACK_REQ`** (§3.2). *(2026-10-31)* So does a leaf's
**NAME_ANNOUNCE**, which the parent keeps in custody like a non-alarm event
(tier 1: the 3 fast retries) — its ACK from the central is consumed by the
parent and **not** queued for the leaf, which needs nothing from it. Three tiers:

1. **Hop ACK = custody.** The parent acknowledges on the same wake (`SRC_MAC` =
   parent). From then on the **parent** owns delivery: it forwards the frame
   into the mesh and retries **the identical bytes** — 3 fast retries 2 s
   apart, then, for an ALARM only, every 60 s for ever — until the ACK for
   that (leaf, `MSG_ID`) comes back down. Custody queue 32 frames per node;
   when full, drop the oldest non-ALARM; ALARM is never dropped. A non-ALARM
   event whose fast phase is exhausted is released (the leaf's own COMM_FAULT
   rule covers the outage). A retransmission is a "replay" to the **board's**
   RAM replay table; the board therefore forwards a replayed mesh frame to the
   central unchanged without processing it again, and the central ACKs every
   ack-required frame (§9.1). The leaf sleeps on the hop ACK — except for an alarm.
2. **ALARM = end to end.** The leaf does **not** sleep on the hop ACK. It stays
   awake until the **board's** ACK arrives (`SRC_MAC` = board, relayed down by the
   parent), re-announces every 60 s (`F_RETX`, same `DEV_SEQ`, §7.2) and drives
   its local sounder throughout. The leaf tells the two ACKs apart by `SRC_MAC`.
3. **Alarm broadcast fallback.** If the unicast ALARM fails at the MAC layer
   (send status FAIL — parent dead or out of range), the leaf **immediately**
   resends the same frame (same `MSG_ID`, fresh `MSG_CTR`) as an ESP-NOW
   **broadcast**. Every node that hears it — bound or not — forwards it up and
   takes custody; the board dedupes by `DEV_SEQ`; the board's ACK is relayed
   down by every node that forwarded, the leaf dedupes by `MSG_ID`. Then the leaf
   probes and re-binds as usual, still awake, still sounding.

**Leaf outbox** — for events raised while **no parent acknowledges at all**:

- RTC memory, **16 entries**, ≈ 40 B each (`{dev_seq, timestamp, event payload
  17 B}`), **mirrored to NVS on every write** (events are rare, a write costs
  milliseconds; the mirror survives a battery swap). Never heartbeats. Full →
  drop the oldest non-ALARM.
- Drained **oldest first at the start of the next wake that has a parent,
  before the heartbeat**, each with its **original `DEV_SEQ` and `TIMESTAMP`**
  and its original flags (a late first delivery is not a re-announcement, so
  `F_RETX` stays clear). The board journals them in order and dedupes.
- An **active** alarm is never "in the outbox": it is live (tier 2–3). If the
  condition clears before anyone acknowledged, **both** the ALARM and its
  RESTORE go to the outbox, so the panel still learns it happened.

### 12.7 Leaf TOPOLOGY — parent candidates

Sent once after every bind (§12.3), the §7.4 layout with:

| Field | Leaf value |
|---|---|
| NODE_ROLE | 2 (leaf) |
| LAYER | parent's layer + 1 |
| PARENT_MAC / RSSI_TO_PARENT | the bound parent / its link (§12.3) |
| CHILD_COUNT | number of **candidate parents** heard in the probe (≤ 16) |
| CHILD_MAC[i] / CHILD_RSSI[i] | candidate parent / its link |

The tablet draws the leaf under its parent and flags, in the walk-test report,
any leaf with **fewer than 2 candidates** or a link **below −85 dBm**
(blueprint §6.4).

### 12.8 Button, LED and the installer verdict

The single button on GPIO 21 (§7.1.2) is also the wake pin. **A press always
transmits** — a manual press is negligible against 1 440 timer wakes a day —
and the LED answers at once:

| Step | LED | What is sent |
|---|---|---|
| Press | **blue 100 ms immediately** ("heard you, sending"). No dark / locked period on a leaf | — |
| BOUND and the last ACK had no `NO_PATH` | **blue 500 ms** when sent; **cyan 500 ms** when the central's ACK arrives (board → mesh → parent → leaf, `SRC_MAC` = central) within ≈ 3 s; otherwise **one red blink** | `EVENT ALERT MANUAL_TEST`, `F_ACK_REQ` — the **walk test**, ticked on the tablet with time and RSSI |
| Unbound, or BOUND and the last ACK had `NO_PATH` | first one **discovery** (`PURPOSE = 0`, 200 ms, **no LED**: its result is the walk test or the survey that follows); bound with a path → continue as the row above. A `NO_PATH` leaf that gets no usable offer keeps its parent (as on a timer wake, §12.3). Without this probe a `NO_PATH` leaf could only survey — a survey carries no acked frame, so the flag would stay until the next heartbeat ACK, up to 60 s after the board is back (amended 2026-09-29) | `PARENT_PROBE {PURPOSE = 0}` |
| Otherwise (still unbound, or `NO_PATH`) | **one blink per answering unit** (400 ms, then 200 ms dark — separate blinks, exactly a node's survey) in that link's colour: green ≥ −75 dBm · yellow ≥ −85 · red below; **one red blink** = nobody | `PARENT_PROBE {PURPOSE = 1}` ×4 — the **survey** (§7.14, lifecycle §6). Only the test EVENT pulses blue; probe copies never do |
| Then | sleep | |

Hold **5 s** = factory reset (unchanged). Double tap = bench ALARM (as on nodes).
The installer never chooses a mode: **cyan = the panel confirmed; coloured
blinks = neighbours answered; red = nothing came back.**

**Verdict right after provisioning** (amended 2026-09-29: the same as a
press). On `/provision` → `stored` the leaf stays awake **≤ 30 s** and does by
itself exactly what a press does, table above: blue 100 ms → discovery (no
LED) → bound with a path: `TOPOLOGY` + `NAME_ANNOUNCE`, then **the walk test**
— **blue 500 ms** (`EVENT ALERT MANUAL_TEST` sent) → **cyan 500 ms** when the
central's ACK arrives within ≈ 3 s, otherwise **one red blink** — or, with no
path to the board, **the survey** (one blink per answering unit, one red =
nobody; the leaf sleeps and retries on its own, §12.3) → sleep. "Cyan = the
panel confirmed; coloured blinks = neighbours hear it, the board is not there;
red = move it or add an AC device." Cyan is the one "confirmed" colour on
every unit (reference §3.7 row 7.7); a leaf has no green verdict, and green
only ever means a good link in a survey. The tablet ticks the unit and mirrors
the same LEDs from that EVENT.

**One LED language** (root `CLAUDE.md`): every colour above is produced by
`siot_ui_led` from the same events a node posts (`SAFR_TX`, `ACK_RECEIVED`,
`SURVEY_ANSWER`, `SURVEY_RESULT`). The first cut pulsed the offers itself,
400 ms back to back with no gap: four good neighbours read as 1.6 s of solid
green instead of four blinks (found on the bench 2026-09-29).

**Each wake's heartbeat** (amended 2026-11-25, the user's: a wake shows what a
press shows; from 2026-10-03 until then a provisioned leaf was dark on every
timer wake). **Blue 500 ms** = the `HEARTBEAT` left (the parent's radio took
it); **cyan 500 ms** = the parent's ACK came **without `NO_PATH`**; **one red
blink** (400 ms, once per wake) = no ACK, or an ACK with `NO_PATH`. This cyan
is the **parent's word** that it has a path to the central — the central
answers the heartbeat too (§9.1) but the parent drops that ACK (§12.5); only
the walk test's cyan is the central's own ACK. It is the one exception to "cyan = the central
confirmed this unit's frame" (root `CLAUDE.md`). The other frames of a wake
(outbox events, `TOPOLOGY`, `NAME_ANNOUNCE`) light nothing. The unit sleeps
when the pulses have played (≈ 1.1 s). The tablet draws the blue and the cyan
from the heartbeat it receives; it cannot show the red (that heartbeat never
arrives). On the Rede map the heartbeat travels up as a blue packet and the
central's ACK of it travels back to the unit as a cyan one (as before
2026-09-28).

**COMM_FAULT:** on each wake one short **red blink + trouble chirp** (the
conventional detector behaviour; colours not final).

**Alarm:** the pattern of every unit in alarm is the **red blink, 500 ms on /
500 ms off** (`SIOT_LED_RED_ALARM_BLINK`, 2026-11-11; was red solid). The leaf
firmware lights no alarm LED yet; when it does, it is this one.

**Survey is run *from* the leaf, never *to* it:** a sleeping leaf answers
nothing; an awake one answers but nobody relies on it. AC devices and the board
are always awake to answer a leaf's probe.

### 12.9 Setup window and provisioning

- No code (factory, factory reset, `DECOMMISSION`): the setup network
  `SIOT-SETUP-<id>` for **2 minutes** (was 10; blueprint §2 amended 2026-09-28).
  **Activity** restarts the 2-minute clock: an HTTP request on the setup
  network (`/info`, `/identify`, `/provision`, …) or a phone joining. A phone
  that merely stays associated is **not** activity — phones reconnect on their
  own and must not keep a detector awake. Two minutes without activity, or
  **10 minutes after boot whatever happens** (the battery backstop) → **deep
  sleep with the button as the only wake source, no timer**; the radio is
  stopped first. A short press opens a new window.
- `/provision` → `stored` → the verdict of §12.8 (its discovery is a first
  contact: 3 probe copies, §12.3) → sleep at `HB_INTERVAL`. Not bound after
  the verdict → a discovery on every one of the next wakes (§12.3 first
  contact), so the leaf joins within a minute of a node being in reach.
- `NAME_ANNOUNCE` after provisioning with `ROLE = 2` (§7.11); then
  **TOPOLOGY + NAME_ANNOUNCE again on each of the next 3 bound wakes** and
  NAME_ANNOUNCE every 10th wake after that (2026-10-29: the verdict's frames
  can be lost or dropped, and nothing else ever carries the name,
  endereçamento and product). From that frame (or the first `TOPOLOGY`) the
  board knows the role and applies the 3 × 60 s = 180 s missing rule (§9.2).
- *(2026-10-31)* The announce is **acknowledged**: it carries `F_ACK_REQ`, and the
  leaf marks itself announced only on the parent's hop ACK **without
  `NO_PATH`** — a MAC-layer ACK alone meant "the radio heard it" while a
  parent with no path dropped the frame. Not acknowledged → again on the next
  heard wake. The parent keeps it in custody to the board (§12.6). The leaf
  announces again **after every bind** (first contact, a replaced parent): a
  new parent is a new path. The order on the verdict wake is TOPOLOGY,
  NAME_ANNOUNCE, then the walk-test EVENT.
- *(2026-10-31)* **Late hop ACK.** The 100 ms ACK wait is the normal case; on
  silence the leaf keeps listening up to **400 ms more**, once per acked send,
  never past the 500 ms wake budget. A miss declared at 100 ms cost a re-probe
  (listen window, bind, TOPOLOGY) and silenced every re-announce rule, which is
  more battery than the wait; a normal wake pays nothing.

### 12.10 Numbers

| Quantity | Value | Where |
|---|---|---|
| `HB_INTERVAL` | 60 s, fixed | §12.2, §12.12 |
| Wake budget / ACK wait / late-ACK grace / probe listen | 500 ms / 100 ms / + 400 ms once, within the budget / ≈ 200 ms | §12.2, §12.3, §12.9 |
| NAME_ANNOUNCE | acked by the parent (hop ACK, no `NO_PATH`), custody to the board; after provisioning, every bind, the next 3 bound wakes, every 10th wake, after SET_DEVICE, after a new image | §12.9, §12.6 |
| First contact (never bound since provisioning) | 3 probe copies 300 ms apart, ≈ 800 ms listen; a probe on every one of the first 10 wakes | §12.3, §12.9 |
| Post-provisioning verdict window | ≤ 30 s awake | §12.8 |
| Bind preference / weak-link flag | link ≥ −85 dBm / < −75 dBm reported, < −85 flagged | §12.3, §12.7 |
| Re-probe | 2nd consecutive miss; next wake after `NO_PATH`; every 24 h | §12.3 |
| A better parent *(v3.13)* | path < −80 dBm for 3 heartbeats → 2 probe copies; move for ≥ 10 dB; then 10 wakes of wait, doubling to 80 | §12.3 |
| Unbound back-off | every wake (nodes heard) / every 5 min (nobody) | §12.3 |
| Missing at the board | 3 × 60 s = 180 s (NFPA 72 200 s, EN 54-25 300 s) | §9.2 |
| Mailbox | 4 per leaf, same-`CMD` replace, drain ≤ 4 per wake, expiry 180 s | §12.5 |
| Custody queue | 32 per node, ALARM never dropped | §12.6 |
| Outbox | 16 entries ≈ 40 B, NVS-mirrored | §12.6 |
| Alarm | awake until the board's ACK; 3 × 2 s retries; broadcast on MAC failure; re-announce 60 s | §12.6, §7.2 |
| Walk-test cyan timeout | ≈ 3 s | §12.8 |
| Setup window | 2 min, then button-only sleep | §12.9 |
| ESP-NOW peers per parent | 20 total, 6 encrypted; add-answer-drop | §12.1 |

### 12.11 Parent duties (AC node) — checklist

1. Offer on `PARENT_PROBE {0}` always: `LAYER` when ONLINE, `0xFF` when there is no path to the board; echo `RSSI_SEEN`; say its own `PATH` *(v3.13)*. (The board never offers on `{0}`.)
2. Add the leaf as an unencrypted peer on its frame, answer, drop the peer.
3. ACK every leaf `HEARTBEAT` / `EVENT` at once with the 9-byte leaf ACK: set
   `PENDING` + `DETAIL` from the mailbox, `NO_PATH` when the board is silent
   (§9.3), `EPOCH` from its clock, `CHANNEL`.
4. Keep a leaf table (per leaf: MAC, the ESP-NOW address it sends from, last
   seen, battery, replay counters, mailbox); drop entries silent for 180 s.
   Replay = same boot, counter not newer; duplicate = same boot, same `MSG_ID`
   (the same id under another `BOOT_CTR` is a new frame, §12.2) — ACK again,
   forward once.
5. Custody: forward every leaf EVENT upward with §9.1 retries until the board's
   ACK; queue bounded, ALARM never dropped.
6. Forward an ALARM received by **broadcast** from any leaf, bound or not, and
   relay the board's ACK back to it.
7. Queue downlink frames for leafs it knows; drain after `PENDING`; expire as
   §12.5.
8. Relay the central's ACK for a leaf `MANUAL_TEST` (the cyan of §12.8).
9. Never `TIME_SYNC` a leaf; never accept an ESP-NOW frame as a mesh child.

### 12.12 Why 60 s fixed, and the battery question

The missing rule (§9.2) is **3 × interval**, so under NFPA 72's 200 s the
interval is capped at ≈ 66 s; the blueprint's former "60–150 s configurable"
cannot coexist with it (150 s × 3 = 450 s fails both standards). A 1-miss rule
would allow longer intervals but turns one lost ESP-NOW frame into a trouble.
v3.4 therefore fixes **60 s** and drops the range until measured.

Energy, rough: one wake ≈ 300 ms at ≈ 90 mA ≈ 7.5 µAh; 1 440 wakes/day ≈
11 mAh/day; deep sleep is negligible against it → ≈ 7 months on 2 500 mAh.
The standards' minimum battery life for radio devices (NFPA 72 ≥ 1 year,
EN 54-25 ≥ 3 years — verify against the purchased editions) is therefore a
**hardware + cadence decision (POC D)**, not a protocol one. What the protocol
guarantees is that a wake costs one frame and one ACK, and that nothing but the
alarm keeps the radio on.

---

## 13. Firmware update *(v3.5, 2026-09-29)*

The messages that carry a firmware image from the tablet to the board and
from the board to every unit. Design and reasons: `docs/ota/ota-and-production-blueprint-v1.md`
§3–§4; plan and bench checklist: `docs/phases-development/phase3-ota-brief.md`.
**Status, 2026-09-29: §13.2, §13.3 and §13.7 implemented and seen working
on the bench (a node image stored, the board updated itself); §13.4 and §13.6
implemented — board: `siot_ota_board` (`ota_rollout.c`, `ota_server.c`), node:
`siot_ota_node`, tablet — bench pending; §13.5 (battery units) reserved, not
written.** All additive, `VER` unchanged: a unit that does not know a
message answers nothing (`NO_HANDLER`) and a board treats that as "cannot be
updated over the air".

### 13.1 Rules

1. **Three images, by family** (§7.11): `0x01` board, `0x02` node, `0x03`
   leaf. An image is installed only by a unit of its family
   (`esp_app_desc_t.project_name` = `sempreiot-board` / `-node` / `-leaf`).
   The **product** never selects an image; it selects which units a rollout
   reaches (§13.6).
2. **Every image is signed** and a unit refuses one that is not signed by the
   key it trusts (`docs/ota/signing-key.md`). Nothing in this section replaces
   that check: `SHA256` and `CRC32` below detect damage, the signature detects
   forgery.
3. **The tablet never talks to a unit about firmware.** It pushes to the board
   and steers the rollout; the board offers, the unit pulls over HTTP from the
   board (`http://<gateway>/fw/<family>.bin` on the installation network).
4. **Alarms win.** A unit in alarm or trouble refuses an offer
   (`BUSY_ALARM`); a rollout pauses while any alarm is latched on the site.
5. **One unit at a time, the deepest first, the root last** — a unit that
   restarts never cuts off one still waiting below it; the root is the bridge
   to the board. The board decides at every pick from the LAYER each unit
   reported (HEARTBEAT / TOPOLOGY) since the board started; a unit not heard
   yet counts as shallow, and LAYER 1 is the root even before the board knows
   it (2026-10-02: right after the board's restart the root was offered
   first). A battery unit is never queued, it is offered the image in its
   parent's ACK (§13.5).

### 13.2 Version

ASCII, at most 24 bytes, `LEN ‖ bytes` on the wire:
`MAJOR.MINOR.PATCH`, optionally `-PRERELEASE` (letters, digits, `.` and `-`);
anything after `+` is build metadata and is ignored. One version per
**release** = the three images built from one tag (`firmware/VERSION`).

Order: numbers compare as numbers (`0.2.0 < 0.10.0`); a pre-release is older
than its release (`0.2.0-dev < 0.2.0`); two pre-releases of the same number
compare as text. **A unit installs an image only if `offered > running`.**
`FLAGS` bit 0 `FORCE` lifts that rule for the bench (a downgrade, the same
version again); a production build answers `FORCE_REFUSED`. A unit that
cannot read its own version accepts.

> **Bench, 2026-09-29: the rule above is switched OFF in the firmware**
> (`CONFIG_SIOT_OTA_TEST_ANY_VERSION`, default on), so the same image can be
> pushed again and again. It is the rule in production:
> `docs/ota/before-production.md` item 1, enforced by
> `firmware/ci/check.sh --release`.

### 13.3 Push to the board (serial link only, never relayed)

| Message | `MSG_TYPE` | Dir | Payload |
|---|---|---|---|
| `OTA_PUSH_BEGIN` | `0x0F` | ↓ `F_ACK_REQ` | `FAMILY u8 ‖ SIZE u32 ‖ SHA256[32] ‖ CHUNK u16 ‖ FLAGS u8 ‖ VER_LEN u8 ‖ VERSION` |
| `OTA_PUSH_CHUNK` | `0x10` | ↓ `F_ACK_REQ` | `SEQ u32 ‖ LEN u16 ‖ CRC32 u32`, **then `LEN` raw bytes on the wire, outside the frame** |
| `OTA_PUSH_END` | `0x11` | ↓ `F_ACK_REQ` | — |
| `OTA_PUSH_RESULT` | `0x12` | ↑ | `PHASE u8 ‖ REASON u8 ‖ FAMILY u8 ‖ NEXT_SEQ u32 ‖ VER_LEN u8 ‖ VERSION` |
| `OTA_BAUD` | `COMMAND 0x1A` | ↓ | `BAUD u32` |

- `SIZE` = the signed `.bin` in bytes; `SHA256` = of that file; `CHUNK` =
  bytes per chunk, 1…4096 (4096 is the design value); the last chunk is
  shorter. `SEQ` counts from 0.
- **Where it goes:** `FAMILY 0x01` → the board's inactive app slot;
  `0x02` / `0x03` → `/fw/node.bin` / `/fw/leaf.bin` in `fw_store`.
- **Why the data is outside the frame:** a frame holds 202 payload bytes; a
  900 KB image would be ≈ 4 800 acknowledged frames. The 10-byte header is
  encrypted and authenticated like any frame; the raw bytes that follow are
  covered by `CRC32` (IEEE 802.3, check value `0xCBF43926`), then by `SHA256`
  over the whole image, then by the signature. After a valid `OTA_PUSH_CHUNK`
  the receiver reads exactly `LEN` bytes as data — they are not scanned for
  `SOF`.
- **`BEGIN`:** accepted → the board sends `OTA_PUSH_RESULT {RECEIVING,
  NEXT_SEQ}` **and then** the ACK, always in that order: the tablet that has
  the ACK knows where to start (`0`, or the first chunk the board lacks).
  Refused → ACK `ERROR` with the `REASON`, no result. A **board** image is
  refused when its version is not newer than the running one (`NOT_NEWER`,
  §13.2), when an ALARM crossed the board in the last 10 minutes
  (`BUSY_ALARM`), or while the running image is still in its self-test
  (`BUSY`). A node or leaf image is refused when the board has no `fw_store`
  (the 4 MB table) or no room (`NO_SPACE`).
- **Resume:** a `BEGIN` with the `FAMILY`, `SIZE` and `SHA256` of the transfer
  the board holds part of continues it (`NEXT_SEQ` = the first chunk it
  lacks); anything else starts a new one. The board keeps a transfer nobody
  continues for 120 s, in RAM: a board that restarted answers `0`.
- **`CHUNK`:** `LEN` = `CHUNK` for every chunk but the last, the rest of the
  file for the last. The board ACKs **after** it has the bytes, their `CRC32`
  matched and they are written. ACK `ERROR`: `BAD_CRC` → the tablet sends the
  same chunk again; `OUT_OF_ORDER` → `OTA_PUSH_RESULT {RECEIVING, NEXT_SEQ}`
  was sent just before it, the tablet continues from `NEXT_SEQ`; with no
  transfer at all, `OTA_PUSH_RESULT {FAILED, OUT_OF_ORDER}` → `BEGIN` again. A
  repeat of a chunk already written is ACKed `OK` and dropped. Raw bytes that
  stop for 1 s end that chunk without an ACK. The first chunk carries the
  image's own description: another `project_name` than the family's
  (`WRONG_FAMILY`) or another version than `BEGIN` said (`BAD_VERSION`) ends
  the push at once.
- **Nothing between a `CHUNK` frame and the end of its raw bytes:** the tablet
  writes every frame through one queue.
- **`END`:** ACK `OK` = heard. The verdict follows as `OTA_PUSH_RESULT`
  (1–3 s): `PHASE 1`, or `PHASE 2` with `SHA_FAIL`, `SIG_FAIL` (not signed, or
  by another key), `NO_SPACE`, `BUSY_ALARM` (an alarm came in meanwhile).
- **A board image after `PHASE 1`** ("verified, restarting"): the board puts
  its line back to 115200 and restarts 1.5 s later; the tablet sets its own
  port to 115200 and keeps its normal traffic going. The new image has
  **120 s to hear the tablet** (any frame that passes authentication) — its
  self-test. Heard → it confirms itself and sends its `NAME_ANNOUNCE` (§7.11)
  and a second `OTA_PUSH_RESULT {PHASE 1, VERSION = what it runs}`
  ("confirmed"). **That second result is the confirmation, the announce is
  not:** every boot announces, also the boot of an image that will fail its
  self-test and be thrown away two minutes later. The tablet tells the second
  result from the first by the frame's `BOOT_CTR`; with no second result it
  waits and takes the version the board still announces 150 s after it came
  back. Not heard → the bootloader goes back to the previous image,
  which sends its `NAME_ANNOUNCE` and `OTA_PUSH_RESULT {PHASE 2,
  SELFTEST_FAIL, VERSION = the image that was thrown away}` — once, the first
  time it hears the tablet.
- **A node or leaf image after `PHASE 1`** is stored: `/fw/node.bin` or
  `/fw/leaf.bin`, with `/fw/<family>.inf` (version, size, SHA-256) written
  last, so an `.inf` always describes a complete, verified image. The stored
  image of a family is replaced only by a verified one (or removed first when
  both do not fit).
- **`OTA_BAUD`:** 115200, 230400, 460800 or 921600. The board ACKs at the
  current speed and switches when the ACK has left; the tablet switches after
  the ACK and waits 150 ms. 20 s without a **valid frame** (bytes that are
  not one do not count: the other side talking at another speed arrives as
  noise) at another speed than 115200 → both fall back to 115200 (§9.3). 921600 is the design value. On native
  USB the command is accepted and changes nothing.
- `PHASE`: `0` receiving · `1` ok · `2` failed.

### 13.4 Offer, progress and result (mesh)

| Message | How it travels | Dir | Payload |
|---|---|---|---|
| `OTA_OFFER` | `COMMAND 0x1B`, `DST_MAC` = one unit, `F_ACK_REQ` | ↓ | `FAMILY u8 ‖ SIZE u32 ‖ SHA256[32] ‖ DEADLINE_S u16 ‖ FLAGS u8 ‖ VER_LEN u8 ‖ VERSION` |
| `OTA_STATUS` | `MSG_TYPE 0x13` | ↑ | `STATE u8 ‖ PERCENT u8` |
| `OTA_RESULT` | `MSG_TYPE 0x14`, `F_ACK_REQ` | ↑ | `OK u8 ‖ REASON u8 ‖ AWAKE_S u16 ‖ VER_LEN u8 ‖ VERSION [‖ DETAIL u8]` |

- **Where the unit pulls from:** `http://192.168.4.1:8070/fw/node.bin` (or
  `leaf.bin`) — the board's fixed address on the installation network, plain
  HTTP `GET`, the whole file. The network is WPA2 and the image is signed; the
  offer's `SIZE` and `SHA256` are checked on what arrives. A unit at depth ≥ 2
  reaches the board through its parents (NAPT). The server runs only while a
  rollout is `rolling` or `paused`.
- The unit ACKs the offer at once: `OK` = it will pull; `ERROR` = refused,
  with the `REASON` in `DETAIL` (no `OTA_RESULT` follows a refusal).
  Refusals: `WRONG_FAMILY`, `NOT_NEWER`, `BUSY_ALARM`, `LOW_BATTERY`,
  `FORCE_REFUSED`, `BAD_VERSION`, `BUSY` (it is already updating, or the
  image it runs is still in its self-test).
- **A unit that knows nothing of this section** (firmware before v3.5) ACKs
  any command `OK` and does nothing. The board therefore waits 30 s after the
  ACK for the first `OTA_STATUS`; none → the unit is `failed`, `TIMED_OUT`,
  and it is not offered the image again in this rollout.
- `DEADLINE_S` (design value 300): for that long the board shows the unit as
  **UPDATING**, not missing (§9.2) — the only exception to supervision. The
  tablet does the same from the unit's row in `OTA_ROLLOUT`.
- **What the unit does:** `OTA_STATUS downloading` with the percent →
  `verifying` (size, `SHA256`, `project_name`, version, signature) →
  `rebooting` → restart into the new image → `selftest`: it has 120 s to be
  back on the mesh **and** to hear the board (any downlink frame, §9.3) →
  it confirms the image and sends `OTA_RESULT {OK = 1}`. Otherwise the
  bootloader returns to the previous image, which sends `OTA_RESULT {OK = 0,
  SELFTEST_FAIL}` once it hears the board.
- **Every one of these frames reaches the tablet too:** the board forwards
  uplink frames unchanged (§7), so the tablet sees a unit's `OTA_STATUS` and
  `OTA_RESULT` as they happen; `OTA_ROLLOUT` (§13.6) is the board's own view
  and the one that counts.
- `OTA_STATUS`: on every state change and every 10 % while downloading; never
  acknowledged, never retried. `STATE`: `0` waiting · `1` offered ·
  `2` downloading · `3` verifying · `4` rebooting · `5` self-test · `6` done ·
  `7` failed · `8` skipped.
- `OTA_RESULT`: once per offer **that was taken**, by the image that is
  running when the matter is settled — the new one after its self-test passed
  (`OK = 1`), or the old one after a failed download (`OK = 0`, the reason)
  or a rollback (`OK = 0`, `SELFTEST_FAIL`). A refused offer has no result,
  only its ACK. The old image tells the three ways a new one can be thrown
  away apart, from the state the bootloader left in `otadata`:
  `SELFTEST_FAIL` — the new image ran and gave up its own self-test;
  `NOT_VALIDATED` (18) — it started but was reset (crash, watchdog, power)
  before its self-test ended; `NOT_BOOTED` (19) — it was written and never
  ran at all. The unit remembers what it installed (NVS) until the board
  acknowledges the result, so a lost report is made again on the next boot —
  every attempt is reported, never "once per image". With `NOT_VALIDATED`
  the optional trailing `DETAIL` byte is the chip's reset reason
  (`esp_reset_reason_t`: 3 software, 4 panic, 5/6/7 watchdogs, 9 brownout,
  …) that ended the new image — the RTC keeps it across the boot into the old
  one. Absent otherwise (a decoder accepts both lengths). The board does not
  offer the same image again to a unit that answered `SELFTEST_FAIL`,
  `NOT_VALIDATED` or `NOT_BOOTED`: it is final for that rollout (the image
  demonstrably does not run there); the retry of §13.6 is for the download. The board ACKs it (down the mesh) and so does the tablet that
  sees it relayed: **the unit counts a frame as confirmed once**, whoever
  confirms it — one cyan on its LED. `VERSION` = what the unit runs **now**. `AWAKE_S` =
  seconds a battery unit stayed awake for this update, `0` on a mains unit.
  The board journals it; the tablet keeps it (§13.6).

### 13.5 Battery units *(v3.5, final 2026-09-30 — brief step 4)*

A leaf sleeps; nothing is pushed to it. The board runs a leaf rollout exactly
like a node one (§13.6, family `0x03`): `OTA_OFFER` (`COMMAND 0x1B`,
`F_ACK_REQ`) to the leaf's MAC, one leaf at a time, the same `OTA_STATUS` /
`OTA_RESULT` back. What differs is how the offer reaches the leaf and when the
leaf acts.

- **The parent holds the offer.** The node that hosts the leaf (§12.11) does
  not queue an `OTA_OFFER` in the mailbox (§12.5): it keeps the **latest** one
  per leaf and appends it to the leaf's next **HEARTBEAT ACK** (§12.4), whose
  fields are versioned by length. After the 9 known bytes:
  `OFFER_MSG_ID u16 ‖ ARGS` — `ARGS` are the `OTA_OFFER` arguments unchanged
  (`FAMILY ‖ SIZE ‖ SHA256 ‖ DEADLINE_S ‖ FLAGS ‖ VER_LEN ‖ VERSION`, 41 + `VER_LEN`
  bytes). The parent drops the held offer once the leaf answered it, when a
  newer one replaces it, after `DEADLINE_S`, or with the leaf record.
- **The leaf answers on that wake** with a plain `ACK` (§7.5 form, `DST` =
  broadcast; the parent forwards every leaf ACK up): `ACKED_MSG_ID` =
  `OFFER_MSG_ID`, `OK` = taken, `ERROR` + `DETAIL` = the `REASON`: `NOT_NEWER`,
  `LOW_BATTERY` (battery < **60 %**), `BUSY_ALARM` (a sensor or alarm wake),
  `WRONG_FAMILY`, `BUSY` (backing off, below). The board treats it as a node's
  offer ACK.
- **Taken:** still on that wake, the leaf sends `OTA_STATUS downloading 0`,
  joins Wi-Fi as a **station on its parent's SoftAP** (`<NET_SSID>-xxxxxx`
  with the parent's MAC bytes 3–5, the installation PSK; the board's own AP as
  the fallback), pulls `http://192.168.4.1:8070/fw/leaf.bin`, verifies size,
  `SHA256`, `project_name`, version and signature, writes the inactive slot,
  remembers the install (NVS: version, slot, seconds awake) and `OTA_STATUS
  rebooting`, then **sleeps 1 s** *(2026-10-03; before, the rest of its
  60 s)*. The 500 ms budget (§12.2) does not
  apply to this wake; it is capped at **120 s**. That timer wake boots the
  new image — another image, whose RTC variables need not sit where this
  one's do: the leaf mirrors its RTC state (parent, channel, bind, counters)
  to NVS before that boot and before a rollback, and the next image takes it
  back once, so it wakes bound and skips the post-provisioning verdict. With
  no mirror it probes for a parent on that wake anyway.
- **Self-test = the next wake, 1 s after the install.** A deep-sleep wake goes through the bootloader,
  which gives an unverified image exactly one boot (rollback, OTA blueprint
  §4.4). On that wake the new image runs the normal heartbeat cycle; the
  parent's ACK is the proof it can still talk, so it marks itself valid and
  sends `OTA_RESULT {OK = 1, AWAKE_S}` — `AWAKE_S` = the seconds the pull wake
  lasted, then a `NAME_ANNOUNCE` with the version it runs now *(2026-10-03:
  a leaf announces once per installation, so the first wake of any other
  image — new, or the old one after a rollback — announces again)*. No ACK
  after the heartbeat's retries (up to **3** on this wake):
  `esp_ota_mark_app_invalid_rollback_and_reboot()`, and the old image, back on
  the same wake, reports `OTA_RESULT {OK = 0}` with the reason of §13.4
  (`SELFTEST_FAIL` / `NOT_VALIDATED` + `DETAIL` / `NOT_BOOTED`). A leaf's
  `OTA_RESULT` carries `F_ACK_REQ` and the **parent's hop ACK closes it**
  (custody, like an EVENT §12.6): the leaf never waits for the board.
- **Back-off:** a pull that failed (`HTTP_ERR`, `SHA_FAIL`, …) is answered as
  usual; the leaf then refuses the same `SHA256` with `BUSY` on its next
  wake, then for **6 h**, and after **5** failed attempts for good (RTC state,
  cleared by a power cycle or another image).
- **Timing on the board** (§13.6 with leaf numbers): an offer is answered
  within one wake interval, so the board waits **90 s** for the offer ACK
  (not 5 s) and gives a leaf **600 s** (`DEADLINE_S`) from the offer — pull
  wake, sleep, self-test wake and result. Re-offers carry a new `MSG_ID`; the
  parent keeps only the latest, the leaf answers that one.

### 13.6 Rollout (serial link, board ↔ tablet)

| Message | How it travels | Dir | Payload |
|---|---|---|---|
| `OTA_CONTROL` | `COMMAND 0x1D`, `F_ACK_REQ` | ↓ | `ACTION u8 ‖ FAMILY u8 ‖ FILTER u8 ‖ filter data` |
| `GET_ROLLOUT` | `COMMAND 0x1C` | ↓ | `PAGE u8` (`0` = all pages) |
| `OTA_ROLLOUT` | `MSG_TYPE 0x15` | ↑ | header, then `COUNT` entries |

`ACTION`: `1` start · `2` pause · `3` resume · `4` abort.
`FILTER`: `0` all units of the family (no data) · `1` one product
(`PRODUCT u16`, not `0x0000`; since 2026-11-18 it need not be of `FAMILY`'s
native family — a product may run the other image) · `2` one zone by its **string**
(`ZONE_LEN u8 ‖ ZONE`; kept for pre-v3.8 boards, which a v3.8 board matches
against nothing) · `3` one unit (`MAC[6]`, never broadcast) · *(v3.8)* `4` one
**zone id** (`ZONE_ID u16`, §14.1).
"Update only the sirens" = `{start, 0x02, 1, 0x0201}`: a push-button station
runs the same node image and is left alone.

`OTA_ROLLOUT` header: `PAGE u8 ‖ PAGE_COUNT u8 ‖ TOTAL u16 ‖ COUNT u8 ‖
STATE u8 ‖ FAMILY u8 ‖ VER_LEN u8 ‖ TARGET`. `STATE`: `0` idle · `1` staged ·
`2` rolling · `3` paused · `4` done · `5` partial (some unit failed).

Each entry: `MAC[6] ‖ PRODUCT u16 ‖ STATE u8 ‖ PERCENT u8 ‖ ATTEMPTS u8 ‖
REASON u8 ‖ AGE_S u16 ‖ VER_LEN u8 ‖ VERSION` — `STATE` as in `OTA_STATUS`,
`AGE_S` = seconds since this entry last changed (`0xFFFF` never), `VERSION` =
what the unit runs now. 15 to 39 bytes: at least 4 entries per page.

`ATTEMPTS` = offers of this rollout that ended without the image running on
the unit (`0` = none yet; a `waiting` row with `1` will be tried once more, a
`failed` row has `2`).

Sent in reply to `GET_ROLLOUT`, on every change, and every 5 s while
`rolling` or `paused`. **`GET_ROLLOUT` is always answered:** a board that
holds nothing and rolls nothing out sends one header, `STATE` idle,
`TOTAL = 0` — silence means a board that does not know this section. The
header carries neither the reason of a pause nor the time the rollout began;
the tablet shows what it knows of them. `TOTAL = 0` with `STATE` idle = no
rollout. After a `FAMILY` was
stored by a push and no rollout was started, `STATE` is `staged`, `TARGET` =
the stored version and `TOTAL = 0`: **this is how the tablet learns what the
board holds**, also after the app restarted. `GET_ROLLOUT` answers one header
per family that has something stored (or a rollout), each with its own pages.

**`OTA_CONTROL`, board side:**

- `start`: needs a stored image of `FAMILY` (`BAD_ARGS` without one), no
  rollout running (`BUSY`), no ALARM in the last 10 minutes (`BUSY_ALARM`).
  `FAMILY 0x03` (leaf) is refused with `BAD_ARGS` until §13.5 exists. The
  queue = the units of the board's device table that are **online**, that
  **run that family's image** — by the `ROLE` they announce: a leaf is a
  battery unit (`0x03`), every other unit a mains one (`0x02`); never by the
  family byte of `PRODUCT`, which is the product's native family (2026-11-18:
  a `SIOT-SMOKE-01` on the node image, `0x0301`, was left out of every node
  rollout and offered the leaf image) — that announced a `PRODUCT` (a unit
  that never did is not offered anything) and that pass the filter. An empty
  queue → `BAD_ARGS`.
- **Order:** one unit at a time; the unit that is the mesh root goes last.
- **A unit that fails** (refusal, no status in 30 s, no result by
  `DEADLINE_S`, `OTA_RESULT` not ok) is offered the image once more, after
  the others; a second failure → `failed`, and the rollout ends `partial`.
  `NOT_NEWER` is not a failure: the unit is `skipped` (it already runs it).
- **`pause`** / an ALARM crossing the board: no new offer; the unit that is
  downloading finishes. Only `resume` from the tablet continues.
- **`abort`:** no new offer; units still `waiting` become `skipped`
  (`ABORTED`); the rollout ends `partial` (or `done` when nothing was left).
- A push (§13.3) of the family that is rolling out is refused with `BUSY`.
- The board keeps the rollout in `fw_store` (`/fw/rollout.dat`): after a
  restart it goes on from the first unit that is not settled, `paused` — the
  tablet says `resume`.

### 13.7 `REASON`

| | | | |
|---|---|---|---|
| `0` none | `1` `NOT_NEWER` | `2` `BUSY_ALARM` | `3` `LOW_BATTERY` |
| `4` `SIG_FAIL` | `5` `SHA_FAIL` | `6` `WRONG_FAMILY` | `7` `NO_SPACE` |
| `8` `HTTP_ERR` | `9` `SELFTEST_FAIL` | `10` `TIMED_OUT` | `11` `ABORTED` |
| `12` `BAD_ARGS` | `13` `BUSY` | `14` `BAD_CRC` | `15` `OUT_OF_ORDER` |
| `16` `BAD_VERSION` | `17` `FORCE_REFUSED` | `18` `NOT_VALIDATED` | `19` `NOT_BOOTED` |

An ACK `ERROR` to any message of this section carries the `REASON` in its
`DETAIL` byte — never one of the general `DETAIL` codes of §7.5, whose numbers
mean something else here. A board that cannot take an update at all answers
`BUSY`. A reason is never renumbered.

---

## 14. Labels and cause-and-effect *(v3.8, 2026-10-28; rules, actions and the sounder as of v3.18, 2026-12-01)*

Plan and decisions: `docs/phases-development/phase4-cause-and-effect-brief.md` §2.2 / §2.3.
Reference rows 5.10 / 5.11. Everything in this section is **board ↔ tablet on the serial link**
except `SOUND` and `SET_LINKS`, which the board sends into the mesh.

### 14.1 Model

- Every unit has a **name** (in the unit and in the board's table, §7.11), a **zone** and an
  **endereçamento**. Zone and endereçamento are **labels**: `{kind, id u16, name ≤ 32}` kept in two
  tables **on the board** and shown by name on the tablet; the id never reaches a user and **never
  reaches a unit**. A unit belongs to at most one zone and one endereçamento (`0` = none), set with
  `SET_DEVICE_IDS` (§7.6 `0x26`, board-only) and read back in every `DEVICE_TABLE` entry (`format = 2`).
- **The board's device-table record carries a version byte** (`siot_devtab`, record v3 since v3.8):
  a record of another version is dropped on load, never migrated; the table rebuilds from traffic and
  from the tablet's "Reenviar nomes à placa" (brief phase 4 §2.2 item 6).
- A **rule** is one **cause**, up to four **outputs**, one **action**, how long it lasts and up to
  two **conditions** (§14.3). The board evaluates rules on every authenticated fire ALARM and limit
  warning (§14.6). Rules live on the board — the control unit must behave with the tablet
  unplugged ⛑ UL 864 / EN 54-2 — and are edited from the tablet (Nível 4) or by a remote Administrador
  through the tablet (`docs/cloud/central-mirror.md` §4.8).
- **The floor** (decided 2026-10-28, brief §6 D1; **confirmed 2026-11-30, brief §9.11**): with **no
  rule at all**, or with **the board unreachable** (§9.3: no board HEARTBEAT for 3 intervals, or the
  root's `HELD` flag, §7.16 — whichever comes first), **every unit with a sounder sounds on every
  authenticated fire ALARM that reaches it** — zones, rules and cause lists narrow nothing while the
  board is unreachable. The ALARM reaches every mains unit through the root's reflector (§14.9). Rules
  refine the floor only while the board is reachable; nothing can remove it.
- Caps (v1): 64 zones, 64 endereçamentos, **32 rules, 16 user actions** *(v3.18 — the board's NVS
  is 24 KB, brief R9)*, 32 MACs per `SET_LINKS`. The board stores the tables in NVS beside the device
  table; each table carries a **revision** `REV u16` that
  increments on every change, so a tablet or phone can tell a stale copy.

### 14.2 LABEL_TABLE — `MSG_TYPE 0x16` (uplink, board → central, serial only) — ≤ 202 bytes, paged

Sent in reply to `GET_LABELS`, after every `SET_LABEL` / `DEL_LABEL` (the page that changed), and
once after the `DEVICE_TABLE` pages of a `format = 2` request.

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | KIND: `1` zone · `2` endereçamento |
| 1 | 1 | PAGE (1-based) |
| 2 | 1 | PAGE_COUNT |
| 3 | 2 | TOTAL labels of this kind |
| 5 | 2 | REV: revision of this kind's table |
| 7 | 1 | COUNT (m) |
| 8 | … | ENTRY[m]: `ID u16 ‖ NAME_LEN u8 ‖ NAME` (≤ 35 bytes each, ≥ 5 per page) |

An empty table is one page, `TOTAL = 0`, `COUNT = 0` — silence means a board that does not know
this section.

### 14.3 Selector and RULE record *(v3.18 — replaces the 30-byte record of v3.8, which was never implemented)*

**SELECTOR** (7 bytes) — where the cause is, or one output:

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | KIND: `0` everywhere / every output · `1` one unit · `2` one zone |
| 1 | 6 | REF: KIND 1 → the unit's MAC; KIND 2 → `ZONE_ID u16` (≠ 0) then 4 zero bytes; KIND 0 → zeros |

**CONDITION** (10 bytes) — `SE`:

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | TYPE: `1` TIME · `2` READING |
| 1 | 9 | by TYPE, below |

- **TIME:** `FROM_MIN u16 ‖ TO_MIN u16 ‖ DAYS u8 ‖` 4 zero bytes. Minutes of the **local** day,
  0–1439; `FROM > TO` crosses midnight; `FROM = TO` refused. `DAYS`: bit 0 Monday … bit 6 Sunday, of
  the day the event happens; bit 7 `0`; `0` refused. The window holds from `FROM` up to, not
  including, `TO`.
- **READING:** `MAC[6] ‖ SENSOR_OP u8 ‖ VALUE i16`. `SENSOR_OP` bits 0–3 = the sensor (`1`
  temperature, `2` humidity), bits 4–7 = the comparison (`1` above, `2` below). `VALUE` in °C × 10 or
  whole %; "above" and "below" are strict (a reading equal to `VALUE` is neither).

**RULE** (68 bytes):

| Off | Size | Field |
|----|------|-------|
| 0 | 2 | RULE_ID (≠ 0, chosen by the tablet) |
| 2 | 1 | FLAGS: bit 0 ENABLED; bits 1–7 `0` |
| 3 | 1 | CAUSE_EVENT: `1` FIRE (any EVENT of type ALARM, §7.1.1) · `2` LIMIT (a limit warning, §15.5). `3` BUTTON (emergency button) is reserved and refused until the station exists |
| 4 | 1 | CAUSE_MASK: for LIMIT, which warnings — the bits of `OUT_STATE` 0–3 (§7.3), `0x0F` = any, `0` refused; for FIRE `0` |
| 5 | 7 | CAUSE selector: where the event comes from |
| 12 | 2 | ACTION_ID (§14.11) |
| 14 | 1 | DURATION: `0` AS_ACTION (the action's own time; "até o rearme" for the built-in actions) · `1` TIMED · `2` WHILE (§14.10) |
| 15 | 2 | SECONDS: TIMED 1–3600; otherwise `0` |
| 17 | 1 | EFFECT_COUNT: 1–4 |
| 18 | 28 | EFFECT[4]: selectors — the outputs that act; unused slots all zero |
| 46 | 1 | COND_COUNT: 0–2. All must hold (`E`); an "or" is two rules |
| 47 | 20 | COND[2]; unused slots all zero |
| 67 | 1 | `0` |

The board refuses (`DETAIL 0x04`) a record that breaks any line above, and also:

- a FIRE rule with `DURATION = WHILE`, with a condition, or with a `CAUSE_MASK` — nothing can delay,
  narrow by time or end a fire evacuation by itself;
- action `1` (evacuation) on a rule that is not FIRE — the temporal-3 pattern is reserved to fire.

Unknown zone id in a selector, or unknown `ACTION_ID` → `DETAIL 0x07`.

### 14.4 RULE_TABLE — `MSG_TYPE 0x17` (uplink, board → central, serial only) — ≤ 202 bytes, paged

Sent in reply to `GET_RULES` and, all pages, after every `SET_RULE` / `DEL_RULE`.

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | PAGE (1-based) |
| 1 | 1 | PAGE_COUNT |
| 2 | 2 | TOTAL rules |
| 4 | 2 | REV: revision of the rule table |
| 6 | 1 | COUNT (m, ≤ 2) |
| 7 | 68·m | RULE[m] (§14.3), ascending `RULE_ID` |

An empty table is one page, `TOTAL = 0`, `COUNT = 0`. What the tablet and every phone show is **this
table as the board sent it**, never a rule as submitted: a `SET_RULE` is confirmed by the pages that
come back.

### 14.5 Effects on the unit: `SOUND` and `SET_LINKS`

- *(v3.18)* **`SET_LINKS` and the reflector are not implemented yet**: every effect below reaches a
  unit as the board's `SOUND`. The `SET_LINKS` text stays as the design of the next revision.
- **`SOUND`** (`COMMAND 0x06`, §7.6) is the only effect of v1. The unit starts the pattern, ACKs, and
  keeps sounding until `DURATION_S` elapses, or `SILENCE` / `RESET` / `SOUND 0` arrives. A unit sounding
  because of the floor or of its own cause list is also stopped by `SILENCE`. `SILENCE` never clears the
  latch (§7.1.4); a silenced unit sounds again on a **new** alarm (new `DEV_SEQ`).
- **`SET_LINKS`** (`COMMAND 0x1E`) gives each effect unit its **own cause list**, expanded by the board
  to MACs (a zone cause becomes its units' MACs; a KIND 0 cause becomes `FLAGS.ANY`). The unit acts
  on an authenticated ALARM from a listed MAC **the moment it reaches it** (§14.9), without waiting for
  the board's `SOUND` — the fast and redundant path **while the board is reachable**. *(v3.17)* With the
  board unreachable the list is not consulted: the floor applies (§14.1). The board re-sends it to every affected unit after any
  change of a rule, a zone membership, or a unit's retirement; with **no rules at all** it sends
  `FLAGS.ANY` to every sounder. More than 32 MACs → the board sends `ANY` instead (fail-safe side).
  The list is stored in the unit's NVS and survives reboots; a unit that never received one behaves as
  `ANY` (the floor).

### 14.6 Evaluation on the board *(v3.18)*

The board looks at every authenticated EVENT from a unit U (zone Z), **after** latching and
journaling (§7.1.4, §8), once per `(SRC_MAC, DEV_SEQ)` — a re-announcement (§7.2) never fires a rule
again:

| EVENT | Is |
|---|---|
| type ALARM (any code but `0x13` `SOUNDER_ON`) | a **FIRE** start |
| type ALARM, code `0x13` *(v3.19)* | nothing: a siren saying it sounds is an effect, never a cause — no rule, not the floor |
| type ALERT, code `0x0F`–`0x12` | a **LIMIT** start (its `OUT_STATE` bit) |
| type OK, code `0x0F`–`0x12` | the **end** of that LIMIT cause from U (§14.10) |

On a start:

1. **Match.** Every ENABLED rule with that `CAUSE_EVENT` (and, for LIMIT, the bit in its
   `CAUSE_MASK`) whose cause selector holds: KIND 0; KIND 1 with `REF = U`; KIND 2 with `REF = Z`
   (a unit with no zone matches no zone rule).
2. **Conditions** (§14.3), all of them, now:
   - TIME — the board's local time is its clock plus the `TZ_OFFSET_QH` of the last `TIME_SYNC`
     (§7.7). No `TIME_SYNC` since the board started → the condition is **false**.
   - READING — the value of that unit's last HEARTBEAT (`TEMP`, `HUMIDITY`, §7.3). None in the last
     120 s, or the value is n/a → **false**.
   A rule that matched but whose conditions failed is reported (`RULE_EVENT` `WHAT 3`), not fired.
3. **Outputs.** Each EFFECT selector resolves to units (KIND 1 that unit; KIND 2 the zone's units;
   KIND 0 all), kept only when the unit **has a sounder** (`CAPS` bit 3, §7.11; a unit that states no
   `CAPS`: PRODUCT `0x0201` or the bench devkit `0x02FF`), is not retired and, for `WHILE`, is
   mains-powered. The union over the rule's selectors, each unit once.
4. **Send** `SOUND {MODE, T}` to each (`DST_MAC` = the unit, `F_ACK_REQ`; sent again every 2 s, up
   to 3 times, until the unit's ACK), FIRE first in the TX queue. `MODE` is the action's (§14.11);
   `T` by `DURATION`: AS_ACTION → the action's `DURATION_S`; TIMED → `SECONDS`; WHILE → the lease of
   §14.10. Two rules reaching the same unit on the same event: FIRE's evacuation wins, otherwise the
   lower `RULE_ID`.
5. **Report** one `RULE_EVENT` per rule that fired (§14.12).
6. **The floor on the board.** A FIRE start with **no ENABLED FIRE rule in the table** → the board
   sends `SOUND {1, 0}` to every sounder (reported with `RULE_ID 0`). With at least one ENABLED FIRE
   rule the rules alone decide: an alarm that matches none of them sounds nothing, and the tablet's
   Matriz says so ("sirene sem regra"). *(Until the reflector of §14.9 exists this is the whole
   floor: it needs the board.)*
7. Island units (`LINK = 1`, §7.12) are reached through the tablet's tunnel like any other command.

**`SILENCE` and `RESET` passing through the board** (from the tablet, to one unit or broadcast) end
what the board holds for the units they address: every holder and lease of §14.10 is dropped, and
the board sends nothing more for them until a **new** start. They are relayed as always; the units
stop by themselves (§14.13). *(v3.19)* After a `RESET` — never a `SILENCE` — a cause that is still
there is such a new start for the rearmed units (§14.10 item 10).

A rule whose cause or output names a unit that is `retired` / forgotten, or a zone or action that no
longer exists, is **kept and reported** (`RULE_TABLE` unchanged; the tablet shows it as a fault,
reference row 5.11) — never dropped by the board, and never fired for the missing part.

### 14.7 Dry run and real test (tablet)

- **Dry run** ("o que acontece se este detector alarmar?"): the tablet resolves the rules itself from
  its copies of the tables (§14.2 / §14.4), lights the effects on the map and sends `IDENTIFY` to the
  real effect units. Nothing sounds. No new message.
- **Real test**: the tablet sends `SOUND {3, 5}` (chirp, 5 s) to the resolved effect units and logs
  the run like a system test (`SystemTests`-style row, mirror `test` message).

### 14.8 Setup and announce

The unit announces its name and, when the installer typed one, its endereçamento **by name** (§7.11
ADDRESS, ≤ 16 bytes); the phone's `/enroll` list carries the same string per unit. The board turns the
name into a label id — creating the endereçamento when it is new — and sets it on the unit only while
the unit has none, then pushes its `DEVICE_TABLE` so the tablet shows it at once. Zona is set on the
tablet. Everything can be changed later; nothing in this section is required for a unit to count as
installed (brief §6 D3).

### 14.9 The root's alarm reflector *(v3.17, 2026-11-30 — specified, not implemented)*

An ALARM travels **up** the tree (unicast) to the root and on to the board; until v3.17 nothing made a
mains unit on another branch receive it, so with the board gone most sounders would never hear most
alarms (brief §7 R6, §9.11).

1. **The root re-broadcasts every authenticated ALARM EVENT (severity 3) it receives or raises down the
   whole tree**, with the downlink flood the board's frames already use (each unit dedupes and passes
   it on to its own children, §9.1): the frame unchanged, `DST_MAC` = broadcast. **Always** — with the
   board reachable as well — so the path an outage needs is exercised every day.
2. A unit that receives a reflected ALARM **never sends it up again**, and acts on it once per
   `(SRC_MAC, DEV_SEQ)`: by its cause list (§14.5) while the board is reachable, by the floor (§14.1)
   while it is not. A unit without a sounder only passes it on.
3. A battery unit's ALARM enters the tree at its parent like any uplink frame and is reflected the
   same way; a battery unit never receives reflected frames (it has no children and sleeps).
4. Bench proof before anything is built on it (brief §9.5 slice 2): the board unplugged, a detector on
   another branch alarms, every sounder reacts; the time from the farthest unit recorded (brief R7).

### 14.10 How long an effect lasts — `ENQUANTO` *(decided 2026-12-01; bytes in §14.3, v3.18)*

Brief §9.12. Every rule states how long its effect lasts (`DURATION`, `SECONDS`, §14.3).

| DURATION | Screen | The effect ends |
|----|----|----|
| `0` AS_ACTION | "até o rearme", or the action's own time when it has one ("2 min") | on `SILENCE` / `RESET`, or after the action's `DURATION_S` (§14.11) — the default |
| `1` TIMED | "por N segundos" | after `SECONDS u16`, whatever the action says |
| `2` WHILE | "enquanto durar" | when the cause ends, whatever the action says |

**Numbers (v3.18, bench starting point):** `LEASE_S` = 120; the board renews every 60 s; a holder
whose cause unit shows the bit clear in two consecutive HEARTBEATs, or a new `BOOT_CTR`, is ended.
A holder whose cause unit goes OFFLINE (§9.2) is **ended** — open item 7 below is settled on the
safe side for sounders; an output that must stay on is a per-product rule (I/O devices).

Rules for `WHILE`:

1. **Start** = the cause's event (the cause-event field: a user limit §15.5, a TROUBLE, later an
   input). **End** = the EVENT of type OK with the **same code from the same unit** (§7.1.2, §15.5).
2. **A fire ALARM never uses it.** An alarm is latched until `RESET` (§7.1.4), so for an ALARM cause
   `WHILE` would equal `UNTIL_RESET`; the board refuses such a rule (`DETAIL 0x04`) and the tablet's
   editor does not offer it.
3. **Only the board runs it.** Like a conditioned rule (brief §9.10), a `WHILE` rule is left out of
   the units' cause lists (`SET_LINKS`, §14.5): a unit cannot know when another unit's cause ended.
4. **Holders.** The board keeps, per effect unit, the set of `(RULE_ID, cause MAC)` holding it. The
   effect is stopped only when the set becomes empty: two zones holding one output release it at the
   last end. Disabling or deleting a rule, or retiring its cause unit, removes its holders. A
   holder whose rule's `CAUSE_MASK` took more than one warning of the same unit ends when the last
   of them has ended. While more than one rule holds a unit its lease carries the `MODE` of the
   lowest `RULE_ID`.
5. **A stop never ends an evacuation.** The board sends no stop and no lease to a unit that it is
   driving with `SOUND {…, 0}` (the floor, or a rule that lasts until the rearme) — until a
   `SILENCE` / `RESET` for that unit passes through it. The unit refuses the downgrade as well
   (§14.13). *(As built, v3.18:)* to such a unit the board sends nothing with a duration either (a
   timed sound would end what must last until the rearme), and to one evacuating only another
   evacuation. The board stops taking a unit as driven when the unit refuses the `SOUND`
   (ACK ERROR) or its `OUT_STATE` says "silent" in two consecutive HEARTBEATs after its ACK; a unit
   it drives that restarts (new `BOOT_CTR`) is sent the same `SOUND {…, 0}` again; and a unit whose
   `OUT_STATE` says "evacuate" while the board has no record of it (the board restarted during an
   alarm) is taken as driven, until it says "silent" twice.
6. **The effect is a lease, never an open-ended "on".** The board sends the effect with a duration
   (`SOUND {mode, LEASE_S}`; the same shape for a relay later) and **sends it again before it runs
   out**, for as long as the holder set is not empty. On the last end it sends the stop
   (`SOUND {0, 0}`) at once. If the board dies, or a stop is lost, the effect ends by itself when the
   lease runs out. `LEASE_S` and the renewal period are set with the bytes (bench starting point:
   120 s, renewed every 60 s). ⛑ An output that must stay **on** when the Central is lost (e.g. a
   door release) is a per-product rule, to settle with the I/O devices (brief E3–E7).
7. **A lost end must not hold an output forever.** A limit warning is not re-announced (§15.5), so
   the board needs a state it can read again: the unit's active limit warnings in its `HEARTBEAT`
   (one bit per code), added in the same revision. A cause whose heartbeat no longer shows it, whose
   unit restarted (a new `BOOT_CTR`), or whose unit was retired is **ended**. A cause unit that went
   OFFLINE keeps its holders until the lease policy of item 6 is decided for that case — open.
8. **Conditions** (`SE`, brief §9.10) are checked **at the start only**. "On while between 18:00 and
   08:00" (the board acting on the clock with no event) is not part of this.
9. **Battery units.** A battery cause reports its end at its next wake (up to 60 s late, §12). A
   battery **effect** unit takes commands from its parent's mailbox (§12.5) and cannot renew a lease
   in time: `WHILE` targets mains-powered outputs only, until that is designed.
10. **A rearmed unit sounds again while its cause is still there** *(v3.19, 2026-12-02, board only)*.
    A `RESET` passing through the board for a unit drops what the board holds for it (§14.6) and ends
    that unit as a FIRE cause. **5 s after the last `RESET`** (Rearmar tudo is one `RESET` per unit: the
    causes are rearmed before their sirens are judged, whatever the order) the board judges the rearmed
    units again: for every online unit that is **still a cause** — it raised an ALARM (not `0x13`) and
    no `RESET` for it has passed since, or it has a limit warning raised (`OUT_STATE` bits 0–3 of its
    last HEARTBEAT; its events for a unit that sends no `OUT_STATE`) — the rules run as on a start
    (the floor, the match, the conditions as they are now, the action's time), with **only the rearmed
    units as outputs**. Fire first, then the limit warnings. A rule that reaches a rearmed unit sends
    its `SOUND` and one `RULE_EVENT` `FIRED`; one that reaches none says nothing. A re-announcement
    (§7.2) of an alarm that was rearmed does not make the unit a cause again; a **new** ALARM does.
    **`SILENCE` judges nothing again:** it is how a siren is quieted while the cause lasts. RAM state:
    a board restart forgets who is in alarm (the limit warnings come back with the heartbeats).
11. **A rule saved while its cause is already there starts now** *(v3.20, 2026-12-08, board only)*.
    After a `SET_RULE` that changed the rule (a new one, an edit, its switch) the board first drops
    what the rule held (item 4) and then judges **that rule alone**, as the table now holds it, against
    the causes that are active now: every online unit that raised an ALARM (not `0x13`) with no `RESET`
    since, for a FIRE rule; every online unit with a limit warning raised that the rule's `CAUSE_MASK`
    names (`OUT_STATE` bits 0–3 of its last HEARTBEAT; its events for a unit that sends no
    `OUT_STATE`), for a LIMIT rule. It runs as on a start — the match, the conditions as they are now,
    the outputs, the action's time, `RULE_EVENT` `FIRED` / `COND_FALSE` / `NO_OUTPUT` — with every
    output of the rule, not only rearmed ones. **No other rule starts again**, and the floor of §14.6
    item 6 is not judged. A rule that was deleted or is switched off starts nothing. Nothing of this
    stops or lessens an evacuation (item 5). The same RAM state as item 10: after a board restart the
    limit warnings are known again from each unit's next heartbeat.

### 14.11 Actions *(v3.18)*

An action is a name for something a unit's firmware already does (brief §9.3). A rule names one by
`ACTION_ID`.

- **Built in, never stored, never changed:** `1` "Tocar evacuação" = `SOUND` `MODE 1`, until the
  rearme; `2` "Alerta contínuo" = `MODE 2`, until the rearme. Ids 3–15 are reserved.
- **User actions**, `ID` ≥ 16, kept by the board (NVS, `REV u16`), at most 16.

**ACTION** record (7 + n bytes): `ID u16 ‖ KIND u8 ‖ MODE u8 ‖ DURATION_S u16 ‖ NAME_LEN u8 ‖ NAME`
(UTF-8, 1–32 bytes). `KIND` `1` sounder (`2` relay reserved). `MODE` `2` alert · `3` chirp — never
`1`. `DURATION_S` `0` = until the rearme, else 1–3600.

**`ACTION_TABLE`** — `MSG_TYPE 0x1B` (uplink, board → central, serial only), ≤ 202 bytes, paged — in
reply to `GET_ACTIONS` and, all pages, after every `SET_ACTION` / `DEL_ACTION`:

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | PAGE (1-based) |
| 1 | 1 | PAGE_COUNT |
| 2 | 2 | TOTAL user actions |
| 4 | 2 | REV |
| 6 | 1 | COUNT (m, ≤ 4) |
| 7 | … | ACTION[m], ascending `ID` |

The built-in actions are never in the table. An empty table is one page, `TOTAL = 0`, `COUNT = 0`.
Changing an action changes what the rules naming it do from their **next** start; nothing already
sounding is touched.

### 14.12 RULE_EVENT — `MSG_TYPE 0x1C` (uplink, board → central, serial only) *(v3.18)*

What the board did with a rule, the moment it did it — the tablet's event history and its "✓ Central"
come from this, never from the tablet's own reading of the tables. No `F_ACK_REQ`; a lost one is a
missing line, the unit's own `OUT_STATE` (§7.3) still says what it does.

| Off | Size | Field |
|----|------|-------|
| 0 | 2 | RULE_ID (`0` = the floor, §14.6 item 6) |
| 2 | 1 | WHAT: `1` fired · `2` ended (the cause of a `WHILE` rule ended and the outputs it held were released) · `3` matched, a condition was false — nothing sent · `4` matched, no output found (no sounder behind its selectors) |
| 3 | 6 | CAUSE_MAC: the unit whose event it was |
| 9 | 1 | EVENT_CODE of that event (§7.1.2) |
| 10 | 2 | ACTION_ID |
| 12 | 1 | MODE sent (`0` for `WHAT` 2–4) |
| 13 | 2 | T sent, seconds (`0` = until the rearme) |
| 15 | 1 | COUNT (m, ≤ 16; more outputs than that are sent to, not listed) |
| 16 | 6·m | MAC[m]: the units the board sent to (`WHAT 1`) or released (`WHAT 2`) |

`MAC[m]` of `WHAT 1` lists the units **this rule's** `SOUND` went to: a unit that another rule won
on the same event (§14.6 item 4), or that the board is driving until the rearme (§14.10 item 5), is
not listed, so `WHAT 1` may carry `COUNT 0`. The floor is reported with `RULE_ID 0`, `ACTION_ID 1`:
`WHAT 1`, or `WHAT 4` when the installation has no sounder. `WHAT 2` is sent per `(RULE_ID, cause
MAC)` with the units that holder let go (one of them may still be held by another), `EVENT_CODE` =
the warning that ended last; it is **not** sent when the holders were dropped by `SILENCE` / `RESET`
or by a change of the rule — the tablet did that itself.

That each unit **took** it is its own ACK to the `SOUND` (which the board passes to the tablet like
every ACK) and its `OUT_STATE`.

`RULE_EVENT` carries no reading. The board hands a unit's EVENT to the tablet before it queues it for
the rules (§14.6), so the tablet's line of a limit rule takes the reading — and the limit — from that
EVENT, already stored *(app, 2026-12-03)*; when the EVENT never reached the tablet the line has no number.

### 14.13 The sounder on the unit *(v3.18)*

- **Who has one:** the unit's image runs the sounder feature and adds `CAPS` bit 3 when its PRODUCT
  is a siren (`0x0201`) or the bench devkit (`0x02FF` — every bench devkit is a detector **and** a
  siren until the siren PCB exists). The output pin is the product's `sounder` pin in
  `tools/pinmap/pinmap.yaml`; a product with none (the devkit today) keeps the state and drives
  nothing. **Never the status LED** (one LED language).
- **Patterns** (the pin, active high): `1` evacuate — temporal-3: three 0.5 s pulses 0.5 s apart,
  then 1.5 s off (on 0.5 · off 0.5 · on 0.5 · off 0.5 · on 0.5 · off 1.5 — a **4 s** cycle), repeated
  ⛑ NFPA 72 / ISO 8201, EN 54-3 — verify editions; `2` alert — on; `3` chirp — 0.1 s on every 2 s.
- **`SOUND {MODE, T}`:** starts `MODE` for `T` seconds (`0` = until told to stop) and ACKs OK. What
  replaces what: while it plays `1` with `T = 0`, a `SOUND` with another `MODE` ≠ 0 is ACKed OK and
  **ignored**; anything else replaces what was playing. `SOUND {0, …}` stops it — also an
  evacuation: the board is the one that never sends that stop (§14.10 item 5).
- **`SILENCE`** (to it or broadcast) and **`RESET`** stop it. A restart starts silent (RAM state);
  the board's lease or its next start brings it back.
- **A sounding siren is a unit in ALARM** *(v3.19, 2026-12-02)*: a `SOUND` that starts or changes to
  `MODE` 1 or 2 — for any `T`, timed and leased sounds included, never the chirp — makes the unit raise
  EVENT ALARM `SOUNDER_ON` (`0x13`) when it is not already in alarm (a unit in alarm keeps the alarm it
  has: one latch, one cause; a later alarm of its own detector replaces the cause as any new alarm
  does). From there it is §7.1.4 unchanged: red blink, re-announced every 60 s, kept across a restart,
  listed on the tablet as "em alarme — Sirene acionada" with its own **Rearmar**. The `RESET`
  of the detector that caused the sound does not reach the sirens: each is rearmed as a unit in alarm.
- **How that alarm ends follows the sound** *(v3.21, 2026-12-08 — until then every `SOUNDER_ON` was
  held until the `RESET`, whatever the rule's duration)*. The three durations of a rule (§14.3) are
  two cases on the unit:
  - **"Até o rearme"** — a `SOUND` with `T = 0`. The ALARM carries `FAULT_CODE 0`; it is latched:
    `SILENCE` and `SOUND 0` stop the sound and **leave the alarm**, only `RESET` to the siren (its own
    Rearmar, or Rearmar tudo) clears it. Once such a sound was taken, the unit is held until its
    `RESET` whatever comes after (a later timed sound that runs out leaves it in alarm, silent).
  - **"Por um tempo"** and **"Enquanto durar"** — a `SOUND` with `T ≠ 0` (the rule's seconds, the
    action's, or the board's 120 s lease). The ALARM carries `FAULT_CODE 1`; the unit is in alarm
    **for as long as it rings**. When the sound stops — its time ran out, the lease was not renewed
    because the cause ended, `SOUND 0`, `SILENCE`, another mode (the chirp) replaced it — the unit
    **ends that alarm itself**: the latch and its re-announcement go, it sends EVENT **OK**
    `SOUNDER_ON` (ACK asked, retried like a trouble) and its LED leaves the red. `RESET` ends it too,
    at once, as for any alarm.
  - A timed alarm that is followed by an "até o rearme" sound is said again (a new ALARM
    `SOUNDER_ON`, `FAULT_CODE 0`): held from then on.
  - **Only its own alarm.** A unit that is in alarm for another reason (its detector — every bench
    devkit is both) never raised `SOUNDER_ON`, and the end of a sound never touches that alarm.
  - **A lost "ended" cannot keep it in alarm.** `OUT_STATE` bit 7 (§7.3) is `1` while the unit is in
    its sounder's alarm. A receiver that holds a `SOUNDER_ON` alarm for the unit and reads bit 7 `0`
    in its HEARTBEAT lets the alarm go — the heartbeat is sent at once when the sound stops.
  - **A restart** starts silent: an alarm of `FAULT_CODE 1` is over (the unit drops it and says OK
    `SOUNDER_ON` once it has a path); one of `FAULT_CODE 0` is kept, as every alarm.
  - **Mixed images:** a 3.19/3.20 unit always sends `FAULT_CODE 0` and bit 7 `0`: a 3.21 tablet then
    lets its `SOUNDER_ON` go at the first heartbeat after the sound, while the unit itself still
    blinks red until its `RESET`. Sirens and tablet are updated together.
- **The LED while it rings** *(v3.21)*: red, **200 ms on / 200 ms off** (2.5 Hz — under 3 Hz), for as
  long as the sounder plays `MODE` 1 or 2, whatever the duration; never for the chirp. Silent and
  still in alarm: the alarm's 500 ms / 500 ms. Only a unit with a sounder ever shows it
  (`SIOT_LED_RED_SOUND_BLINK`, mirrored on the tablet from `OUT_STATE` bits 4–6).
- **Reports:** `OUT_STATE` bits 4–6 in every HEARTBEAT, and one extra HEARTBEAT at once on every
  change (§7.3). A log line on every change.
- A battery unit has no sounder.

---

## 15. Sensor limits *(v3.17, 2026-11-30)*

Plan and decisions: `docs/phases-development/phase4-cause-and-effect-brief.md` §9.2, §9.5 slice 1,
§9.7 E2; reference row 5.13. The board ↔ tablet part is serial only; `SET_LIMITS` goes into the mesh.

### 15.1 Model

- The user sets a **minimum and a maximum temperature** and a **minimum and a maximum humidity**,
  each pair switched on or off, **per zone** (the default of its units) and **per unit** (an override).
- **The board holds the table** (NVS, a revision `REV u16` that increments on every change) and the
  tablet keeps a copy from `LIMIT_TABLE`. **Each unit holds its own effective limits** (NVS) and
  **checks them itself**, so they work with the board, the tablet and the internet all down.
- A unit's **effective** limits are its own entry if it has one, otherwise its zone's entry, otherwise
  none. A zone change (`SET_DEVICE_IDS`) changes them.
- These are **not fire rules**: §7.1.6 is untouched, and a limit can neither delay nor disable a fire
  alarm. A crossed limit is an **ALERT** (severity 2, not latched, §7.1.4).
- Caps: one entry per zone (≤ 64) and one per unit (≤ 120, the device table's cap). A zone that has a
  limit entry counts as in use for `DEL_LABEL` (`DETAIL 0x08`).

### 15.2 LIMIT record (14 bytes)

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | SCOPE: `1` zone · `2` unit |
| 1 | 6 | REF: SCOPE 1 → `ZONE_ID u16` then 4 zero bytes; SCOPE 2 → the unit's MAC |
| 7 | 1 | FLAGS: bit 0 `TEMP_ON` · bit 1 `HUM_ON` · bits 2–7 `0` |
| 8 | 2 | T_MIN: int16, °C × 10 |
| 10 | 2 | T_MAX: int16, °C × 10 |
| 12 | 1 | H_MIN: whole % |
| 13 | 1 | H_MAX: whole % |

Valid when its flag is set: −20.0 °C ≤ `T_MIN` and `T_MAX` ≤ 55.0 °C (above 55 °C the fire alarm of
§7.1.6 already acts), `T_MIN` ≤ `T_MAX` − 2.0 °C; 5 % ≤ `H_MIN` and `H_MAX` ≤ 95 % (above it
`SENSOR_WET` already acts), `H_MIN` ≤ `H_MAX` − 10 %. With a flag clear its two values are stored as
sent and not checked, so a switched-off pair keeps the numbers the user typed.

### 15.3 Board ↔ tablet: `SET_LIMIT`, `DEL_LIMIT`, `GET_LIMITS`, `LIMIT_TABLE`

The commands are in §7.6 (`0x27`–`0x29`). **`LIMIT_TABLE`** — `MSG_TYPE 0x1A` (uplink, board → central,
serial only), ≤ 202 bytes, paged — is sent in reply to `GET_LIMITS` (the tablet asks on link-up after
`GET_LABELS`) and, all pages, after every `SET_LIMIT` / `DEL_LIMIT`:

| Off | Size | Field |
|----|------|-------|
| 0 | 1 | PAGE (1-based) |
| 1 | 1 | PAGE_COUNT |
| 2 | 2 | TOTAL entries |
| 4 | 2 | REV: revision of the limit table |
| 6 | 1 | COUNT (m, ≤ 13) |
| 7 | 14·m | LIMIT[m] (§15.2) |

An empty table is one page, `TOTAL = 0`, `COUNT = 0` — silence means a board that does not know this
section. What the tablet shows is **this table as the board sent it**; a `SET_LIMIT` is confirmed by the
pages that come back.

### 15.4 Board → unit: `SET_LIMITS`

`SET_LIMITS` (`COMMAND 0x09`, §7.6) carries the unit's **effective** limits: `REV` (the limit table's
revision they were computed from — kept by the unit for diagnostics), `FLAGS` and the four values as
in §15.2; `FLAGS = 0` means no limits. The unit validates, stores them in NVS, applies them from its
next reading and ACKs OK; `DST_MAC` must be its own MAC.

- **Who gets it:** only units whose `CAPS` (§7.11) has `TEMPERATURE` or `HUMIDITY`; a flag for a sensor
  the unit lacks is cleared by the board before sending. A unit that states no `CAPS` is never sent it.
- **When:** after every change of the unit's effective limits (`SET_LIMIT`, `DEL_LIMIT`, a zone change),
  and after every `NAME_ANNOUNCE` of the unit (a mains unit's boot, a battery unit's bind) — cheap, and
  it repairs a unit that was replaced or reflashed.
- **Until acknowledged:** the board sets the device-table flag `PENDING_LIMITS` (§7.12) and clears it on
  the unit's ACK OK. While it is set, the board sends it again on the next frame it hears from that unit,
  at most once a minute. Each time the flag changes, the board sends the `DEVICE_TABLE` page holding
  that unit (in the format the tablet last asked), so the tablet shows "enviando aos detectores" and
  then "confirmado pelo detector".
- **Battery units:** through the parent's mailbox (§12.5); a newer `SET_LIMITS` replaces an older one
  there. The unit applies it on the wake that takes it.

### 15.5 Evaluation on the unit

On the full-resolution reading, never by the central:

| Limit (its flag set) | Raises | Clears — EVENT type OK, the same code |
|---|---|---|
| temperature > `T_MAX` | ALERT `TEMP_HIGH` `0x0F` | temperature ≤ `T_MAX` − 1.0 °C |
| temperature < `T_MIN` | ALERT `TEMP_LOW` `0x10` | temperature ≥ `T_MIN` + 1.0 °C |
| humidity > `H_MAX` | ALERT `HUMIDITY_HIGH` `0x11` | humidity ≤ `H_MAX` − 3 % |
| humidity < `H_MIN` | ALERT `HUMIDITY_LOW` `0x12` | humidity ≥ `H_MIN` + 3 % |

- **Counts, to raise and to clear:** 10 consecutive 1 s samples on a mains unit; 2 consecutive 60 s
  wakes on a battery unit (as `SENSOR_WET`, §7.1.6).
- **The clear is an EVENT of type OK (`0x01`) carrying the same EVENT_CODE** — "a temperatura voltou ao
  normal" — not a RESTORE with a `FAULT_CODE`: a limit is not a fault. Decided 2026-11-30 (brief E2):
  the warning clears by itself; every crossing stays in the event history.
- The EVENT carries the reading that decided it (`TEMP`, `HUMIDITY`), sets `F_ACK_REQ` and takes the
  fast phase of §7.2 (3 retries, 2 s); no re-announcement (it is not an alarm). A battery unit's goes
  through custody tier 1 and, with no parent, the outbox (§12.6).
- **Not evaluated** while the sensor is in `SENSOR_FAULT` (the states are kept until a good reading
  decides), nor while the unit is in ALARM (the alarm says more; evaluation resumes after `RESET`).
- **When the limits change** (`SET_LIMITS`) *(v3.20, 2026-12-08)*, each of the four limits is taken
  by itself. One that **did not change** — the same value, its flag as it was — keeps its state and its
  count: the board sends a unit its limits again after every `NAME_ANNOUNCE` (§15.4), and that must move
  nothing. One that **changed** — its value, or its flag set or cleared — starts from nothing: an
  active warning is cleared at once with its OK event, whatever the reading, and the new value is
  judged by the next readings; still beyond it, the warning is raised again after the count as a
  **new** ALERT. So a warning never outlives the limit it was decided by, the central's line carries
  the limit in force, and a rule fires on the new limit (§14.6). The cost: an output held `WHILE` that
  warning lasts stops for the count (10 s on a mains unit) and starts again. The numbers of a pair
  whose flag is clear are not a limit: changing them moves nothing. Until v3.20 a warning ended on a
  change only when its flag was cleared or the reading was inside the new value with its margin.
- **State:** RAM on a mains unit (a restart starts "inside"), RTC memory on a battery unit (§15.7).
- **LED:** none of its own. The EVENT is a message frame like any other (blue 500 ms when sent, cyan
  when the central's ACK comes back — reference §3.7 row 7.7, unchanged).

### 15.6 The central

- A unit is "Temperatura alta / baixa", "Umidade alta / baixa" from the last of these codes it raised
  until the OK with the same code. **Never shown as an alarm, never latched, no RESET needed.**
- The EVENT carries the reading, never the limit. The tablet's event history adds the limit from its own
  copy of the table — the unit's own entry, else its zone's — kept with the line when the event arrives,
  and only when the unit's `PENDING_LIMITS` is clear and the reading agrees with it *(app, 2026-12-03;
  reference §3.6.1 `DeviceEvents`)*. Nothing changed on the wire.
- An older central shows the four codes as unknown ALERTs and the OK as a status line.
- A rule whose cause is one of these events ("QUANDO temperatura alta em …") is a `LIMIT` rule of §14
  *(v3.18)*. The unit also carries its active warnings in `OUT_STATE` (§7.3), and the central takes
  that byte as the truth: a warning whose event was lost appears, one whose end was lost goes.

### 15.7 Battery units *(v3.20, 2026-12-08)*

A battery unit that has the sensor takes the same limits as a mains unit and judges them itself. What
differs comes from its sleep (§12): it is awake for a moment every 60 s.

- **It says what it measures.** Its `NAME_ANNOUNCE` (§7.11) carries `CAPS` — `TEMPERATURE` and
  `HUMIDITY` when the HDC2080 is found, `0` otherwise. An older battery image states no `CAPS` and is
  never sent limits (§15.4).
- **How the limits reach it.** The board sends `SET_LIMITS` to the unit's MAC as to any other; the
  unit's parent keeps the frame in its mailbox (§12.5, 180 s) and hands it over right after the unit's
  next heartbeat. The unit validates, stores and applies it and ACKs **on that wake**, so the board's
  `PENDING_LIMITS` clears **up to about 60 s** after the change — longer when a wake is lost, the
  mailbox entry runs out or the unit has no parent: the board sends again on a later frame of the
  unit, at most once a minute (§15.4). A newer `SET_LIMITS` replaces an older one still in the
  mailbox. The unit judges a repeated `SET_LIMITS` again instead of answering "OK, duplicate": the
  same limits move nothing (§15.5) and a refused frame is refused again.
- **One reading per wake, two wakes to decide.** At every wake that is not a button press the unit
  takes **one** reading, before its heartbeat, and feeds it to the rule of §15.5: a limit is raised —
  and cleared — by **2 consecutive wakes** that agree. So a warning starts **between about 60 s and
  120 s** after the reading crosses the limit, and ends the same way.
  *Why not several readings in one wake (asked 2026-12-08):* temperature and humidity move over
  minutes, so readings taken a second apart say the same thing — they would confirm a number, not a
  condition, and each one keeps the ESP awake. What tells "the room is too humid" from "somebody
  opened the door" is **time**, and the second wake gives 60 s of it for nothing. One reading per
  wake is also what the heartbeat already carries, so the chart and the decision agree.
- **Events.** A limit EVENT (ALERT to raise, OK to clear, §15.5) is put in the unit's **outbox**
  (§12.6): it leaves on the same wake, before the heartbeat, when the parent answers, and waits in
  flash for a parent otherwise — a warning raised while the unit is out of reach is told late, not
  lost. One raised by a `SET_LIMITS` from the mailbox (a changed limit ends its warning, §15.5)
  leaves on that wake too.
- **What is kept where.** The limits: flash (NVS), as received — written only when they changed; they
  outlive a battery change. What the unit has decided (which warnings are raised, the wake counts):
  RTC memory — it outlives the sleep, not a power-on or a change of image, after which the unit
  starts "inside" and a warning still true is raised again by its next two wakes (a second ALERT;
  no OK is sent for the one that was forgotten).
- **No `OUT_STATE`.** Its heartbeat stays 24 bytes (§7.3): the board knows a battery unit's warnings
  from its events alone (§14.10 items 7, 10 and 11), and a battery cause reports its end at its next
  wake (§14.10 item 9).
- **Not suspended.** The battery image has no fire-alarm or sensor-fault state yet (phase 5 brief
  §5.3): the "not evaluated while…" rule of §15.5 comes with them.
- **The board and the unit's periodic name.** A battery unit says its name again every ~10 minutes as
  insurance (§12.9). That announce does **not** send its limits again when the unit was ONLINE, owes
  no ACK (`PENDING_LIMITS` clear) and states the same `CAPS` and firmware as before — otherwise
  every battery unit would take a mailbox frame, and show as "pending" on the tablet, every 10
  minutes. A unit that is new, was missing, changed image or sensors, or still owes its ACK is sent
  them. Known gap: a battery unit erased by its own button and provisioned again **while the board
  still shows it ONLINE** (within its 180 s) gets its limits only at the next change of them.
- **The tablet.** After Salvar a battery unit's confirmation takes **one wake (≤ ~60 s), two when the
  first is missed**: the app waits for it before saying a unit did not confirm.
- **Status:** written 2026-12-08 (`siot_sensing_leaf`, `siot_leafcore` hooks), host-tested judging
  (`test_limits.c`), leaf / node / board images build; **not run on units**.

---

## Appendix A — Deterministic test vectors

On boot, the mock firmware emits these three frames **before** starting the
simulation, with fixed counters and payloads, so any implementation can be
checked bit-for-bit. The Dart test suite generates the same frames and the
captured-fixture test asserts the firmware bytes match.

*(v3.2)* Two more vectors are added by the Phase 1 app work, generated by the
same Dart tool and stored in `test/fixtures/setinst_vectors.json` for the
firmware host test to replay: **V-SETINST** (setup-channel key derivation from
`id = "dev-00000001"`, `pop = "0123456789ABCDEF"`, plus one `SET_INSTALLATION`
frame under SYSTEM_ID `0x0000`) and **V-DEVTAB** (one `DEVICE_TABLE` page with
two entries). Until they exist, the v3.2 messages are specified, not verified.

Common inputs:

```
PSK        = 25118BA1DD19B84509DF36E9416B8DBE
SYSTEM_ID  = 0x5346
SRC_MAC    = 5A:46:52:00:00:01   (virtual root)
DST_MAC    = FF:FF:FF:FF:FF:FF
TTL=7 HOPS=0 FLAGS=0x01 (F_ENC)   BOOT_CTR=0x0001
```

| # | MSG_TYPE | MSG_ID | MSG_CTR | Payload (plaintext hex) |
|---|----------|--------|---------|--------------------------|
| V1 | EVENT 0x01 | 0x0001 | 0x00000001 | `03 01 68 6E 2F 00 05 55 10 68 02 26 2A 00 00 00 01` (ALARM/SMOKE, ts 0x686E2F00, AC_OK+ON_BATT, 85%, smoke 0x1068, 55.0 °C, 42%, no fault, DEV_SEQ 1) |
| V2 | HEARTBEAT 0x02 | 0x0002 | 0x00000002 | `68 6E 2F 01 00 00 0E 10 01 64 00 FA 7F 00 00 00 00 00 01 00` (ts, uptime 3600, AC_OK, 100%, 25.0 °C, rssi n/a, parent = central, layer 0) |
| V3 | TOPOLOGY 0x03 | 0x0003 | 0x00000003 | `68 6E 2F 02 00 00 00 00 00 00 00 01 7F 02 5A 46 52 00 00 02 BE 5A 46 52 00 00 03 C4` (root, layer 0, parent central, 2 children with RSSI −66/−60) |

Full frame hex (header + ciphertext + tag + CRC), generated and asserted by
`test/safr/safr_v3_vectors_test.dart` (regenerate with
`dart run tool/print_safr_v3_vectors.dart`); firmware must reproduce these
bytes exactly:

```
V1 (65 bytes):
A503004101000153465A4652000001FFFFFFFFFFFF07000100010000000141AF9429BA4D87A82CC6B4BE0C598D6A9244EE915438245C31277D89868FA4723F5820

V2 (68 bytes):
A503004402000253465A4652000001FFFFFFFFFFFF07000100010000000212D0A08D33693CEA467B1F3810E79100A6AEEB92C38A0DFC61192C6FD3A987FA85DFF5C9E9ED

V3 (76 bytes):
A503004C03000353465A4652000001FFFFFFFFFFFF070001000100000003D92DFFDAFE51A2120096E2C02AA08E7655180495E70530D730B37389B0278118BAD4AE559B6C5FDE8530F8D233A1
```
