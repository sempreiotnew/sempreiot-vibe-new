# SempreIoT — Siren (`SIOT-SIREN-01`)

_2026-09-28. Product page: what this unit is, what it does today, what it will do, and where that is
specified. Family page: `node.md` (everything an AC device does is inherited from there). Catalogue:
`docs/sempreiot-system-reference.md` §2.1. The reference wins on conflict._

**Status in one line (2026-12-01, protocol v3.18 — written, not run on units):** a `SIOT-SIREN-01`
unit is a **node** that obeys `COMMAND SOUND`, `SILENCE` and `RESET` (`features/siot_siren`) and says
what its sounder is doing in every heartbeat. There is **no siren hardware and no output pin yet**: the
unit keeps the sounder state and reports it, and drives nothing. Until the PCB exists every bench devkit
(`SIOT-NODE-01`, `0x02FF`) behaves as a siren too. "Sound on any overheard alarm" (the floor with the
Central dead) is **not built** — it needs the root's reflector (protocol §14.9).

---

## 1. Definition

A mains-powered sounder for the installation: an **AC device** (blueprint §0), so a Mesh-Lite node,
root-capable, always awake, a parent for battery leafs. Its own job is to **sound** when the board says
so, and to sound on its own when it overhears an authenticated alarm, board reachable or not
(blueprint §6.3, rule that survives a dead board — blueprint §7).

What it is not: not a detector (no sensors), not a control unit (it never latches for the site; the
board does), not a leaf (never sleeps).

## 2. Hardware

| Item | Value | Source |
|---|---|---|
| Module | ESP32-S3-WROOM-1-**N4** (4 MB, no PSRAM), N8R8 fallback | reference §4.1 |
| Firmware image | **node** (`firmware/apps/node`, 4 MB table) | reference §2.1 |
| Model string | `SIOT-SIREN-01` in `nvs_factory` (`tools/flash.sh --model`) | reference §2.1 |
| Power | Mains, battery backup on the PCB (ACOK 5, BOOST 6, CHG 7 → `PWR_FLAGS`) | spec §7.1.3 |
| Sounder | **PCB pending.** Placeholder: relay on GPIO 12 (`RELAY_SET`) drives the sounder; a PWM-driven piezo/horn with a temporal pattern is the target | `docs/spec/definition-detector.md` (relay), `pinmap.yaml` |
| LED / button | RGB 14 / 47 / 48, button 21 (TEST / factory reset), devkit wiring until the PCB map exists | `pinmap.yaml` |

## 3. Rules that bind a siren (on top of the node rules)

1. **Sounds on any authenticated ALARM it overhears**, from any unit, whether or not the board is
   reachable (blueprint §6.3 default rule; §7 "board dies": sirens keep sounding).
2. **`SILENCE` stops the sounder and keeps the alarm latched** at the panel; only `RESET` clears the
   latch (spec §7.6 0x01, §7.1.4). A silenced siren sounds again on a *new* alarm.
3. **Cause-and-effect** is the board's: `COMMAND SOUND` to selected sirens (blueprint §6.3); the
   overheard-alarm rule is the floor, never the ceiling.
4. Sound pattern: the evacuation signal of the target standard (temporal-3 for NFPA 72 / ISO 8201; EN 54-3
   defines sound level and pattern tolerances) — **to verify against the purchased editions** (reference §4).
5. Everything else is the node's: heartbeat 15 s, topology 60 s, leaf parent role, walk test, lifecycle.

## 4. Behaviour today (inherited from the node image)

| Ref | Function | On a `SIOT-SIREN-01` today |
|---|---|---|
| 2.2–2.5 | Mesh, failover, uplink / downlink | as the node |
| 2.7 | Parent role for leafs | as the node (`features/siot_leafmgr`) |
| 5.2 | `SILENCE` / `RESET` | stop the sounder (`SILENCE` keeps the alarm latched) |
| 5.2 | In alarm while told to sound *(protocol 3.19, 2026-12-02)* | a `SOUND` that starts evacuate or alert (any duration, never the test chirp) makes the siren a unit **in alarm**: EVENT ALARM `SOUNDER_ON` (`0x13`), LED red blink 500 ms / 500 ms, "em alarme — Sirene acionada" on the tablet. *(protocol 3.21, 2026-12-08)* How the alarm ends follows the rule's "Por quanto tempo": **"Até o rearme"** — it stays in alarm after the sound is silenced, only its own `RESET` (Rearmar / Rearmar tudo) clears it; **"Por um tempo"** / **"Enquanto durar"** — it is in alarm while it rings and goes back to normal by itself when the sound ends (the time ran out, or the cause is back to normal): "Sirene desligada" on the tablet, no rearme needed. While it rings its LED blinks red fast (200 ms / 200 ms). Never a fire cause for the rules. Rearmed while its cause is still there (the detector still in alarm, the limit warning still raised), the board sounds it again 5 s later (protocol §14.10 item 10); `SILENCE` quiets it without that |
| 5.6 | `COMMAND SOUND {MODE, T}` | `1` evacuate (temporal-3: three 0.5 s pulses 0.5 s apart, 1.5 s off), `2` alert (on), `3` chirp (0.1 s every 2 s), `0` off; `T` seconds, `0` = until told to stop. While it evacuates until the rearme another mode is acknowledged and ignored. A restart starts silent. The state rides the heartbeat (`OUT_STATE` bits 4–6) and one extra heartbeat goes at once on every change |
| 5.3 | Test button | `MANUAL_TEST` walk test, survey without a path |
| 5.4 | `IDENTIFY` | blue blink |
| 7.1 | Rename / retire / replace / decommission | as the node |

## 5. Planned behaviour — what `siot_siren` does not do yet (reference rows 5.2, 5.6)

_Built 2026-12-01: `COMMAND SOUND` (protocol §7.6, §14.13) and `SILENCE` / `RESET` on the sounder. The rows
below are what is left: the driver of a real sounder (the pin is one optional `sounder` entry in
`tools/pinmap/pinmap.yaml`, active high, on / off only), sounding on an overheard alarm, supervision._

| Ref | Function | What the feature adds | Spec |
|---|---|---|---|
| 5.6 | Sirens and cause-and-effect | Sounder driver (pattern, level); **`COMMAND SOUND`** (undefined today — to be added to spec §7.6 with pattern / duration args); sound on overheard ALARM | blueprint §6.3; spec §7.6 |
| 5.2 | SILENCE | stops the sounder, latch untouched; resound on a new ALARM | spec §7.6 0x01 |
| 5.8 | Power troubles | AC lost / on battery / charging as troubles (node-wide) | spec §7.1.2 |
| — | Supervision of the sounder | `FAULT_FLAGS` bit for a failed sounder / relay (`RELAY_FAIL` exists) | spec §7.1.5 |
| 7.4 | OTA | node image, per-model rollout | OTA blueprint |

Adding it = one component `firmware/components/features/siot_siren/` enabled when the model is
`SIOT-SIREN-01` (features/README.md contract), a `COMMAND SOUND` row in the spec first, and the PCB's pins
in `tools/pinmap/pinmap.yaml`.

## 6. LED language

Exactly the node's (reference row 7.7): white blink setup · white breathe finding the network · green
flash root / off child · blue / cyan traffic pulses · red **fast** blink (200 ms on / 200 ms off) = its sounder is ringing now · red blink (500 ms on / 500 ms off) = in alarm and silent (protocol 3.21, 2026-12-08).

## 7. Open items

1. Sounder hardware and drive (relay vs PWM), sound level, the temporal pattern per standard.
2. `COMMAND SOUND` layout (pattern, duration, which sirens) in the protocol.
3. Whether a siren in alarm keeps sounding after `SILENCE` when it later hears a *different* unit's alarm
   (yes by the rule above) — confirm with the standard's re-sound requirements.
4. PCB GPIO map (`docs/spec/definition-siren.md`, to write).

## 8. Where it lives

Image `firmware/apps/node`; pin map `tools/pinmap/pinmap.yaml` (`SIOT-SIREN-01`, family node); feature
`firmware/components/features/siot_siren/` (2026-12-01). Specs: reference §2.1, rows 5.2 / 5.6 / 5.8;
blueprint §6, §7; spec §7.1.4, §7.6.
