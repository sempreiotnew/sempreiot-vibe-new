/* siot_netcore — what an AC node does on the network (brief §5.3, §9):
 *
 *   emitter    HEARTBEAT 15 s, TOPOLOGY on a level change only (§7.4),
 *              NAME_ANNOUNCE once after join
 *   button     tap → EVENT ALERT MANUAL_TEST (F_ACK_REQ, brief §14 item 3 default)
 *              double tap → EVENT ALARM SMOKE_ALARM, latched, LED red
 *   fast retry 3 × 2 s, same MSG_ID, fresh MSG_CTR; exhausted → DEGRADED +
 *              TROUBLE COMM_FAULT (spec §9.1)
 *   re-announce ALARM every 60 s with F_RETX, same DEV_SEQ, until RESET (§7.2)
 *   downlink   ACK (clears the pending frame), TIME_SYNC (adopt epoch),
 *              COMMAND (LINK_CHECK, TEST, IDENTIFY, RESET, …) — every downlink
 *              frame is also pushed to this node's children once (§6.3)
 *   states     JOINING → ONLINE → DEGRADED / OFFLINE on the bus (brief §3)
 *
 * Ported from pocs/node/main/node_safr.c with the bench mode removed and
 * the counters from siot_config / siot_safr (BOOT_CTR and DEV_SEQ persist).
 */
#pragma once

#include "esp_err.h"

#include "siot_safr.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Requires siot_identity, siot_config (with a code), siot_safr_init,
 * siot_evbus and siot_link_mesh_node_init to have run. Starts the mesh link
 * and the 250 ms scheduler task. */
esp_err_t siot_netcore_start(void);

/* ---- seams for features (protocol §12 parent role lives in features/siot_leafmgr) ----
 * A feature never includes netcore internals; it registers hooks. */

/* Called for every frame this node originates, before it goes to the mesh.
 * Return true to claim it (e.g. an ACK or a COMMAND addressed to a leaf, sent
 * over ESP-NOW instead). PARENT_PROBE / PARENT_OFFER never reach it. */
typedef bool (*siot_netcore_tx_hook_t)(const uint8_t *frame, size_t len, const uint8_t dst_mac[6], void *ctx);
void siot_netcore_set_tx_hook(siot_netcore_tx_hook_t hook, void *ctx);

/* Called for every downlink frame this node hears from the mesh (ACK,
 * COMMAND, TIME_SYNC, the board's HEARTBEAT), after netcore's own handling
 * and the one-hop relay to its mesh children; `dup` = seen before. */
typedef void (*siot_netcore_downlink_hook_t)(const siot_safr_frame_t *f, const uint8_t *raw, size_t raw_len,
                                             bool dup, void *ctx);
void siot_netcore_set_downlink_hook(siot_netcore_downlink_hook_t hook, void *ctx);

/* This node's view for a leaf's ACK (§12.4): a path to the board exists
 * (spec §9.3 rule), and the wall clock adopted from TIME_SYNC (0 = none yet). */
/* A COMMAND addressed to this unit that netcore itself does not know (the
 * firmware update's OTA_OFFER, protocol §13.4). Returns SAFR_ACK_OK / _ERROR
 * and the ACK's DETAIL; called again with `dup` for a retransmission. Runs in
 * the link's rx task. Without a hook such a command is ACKed OK and ignored. */
typedef uint8_t (*siot_netcore_cmd_hook_t)(uint8_t cmd, const uint8_t *args, size_t alen, bool dup,
                                           uint8_t *detail, void *ctx);
void siot_netcore_set_command_hook(siot_netcore_cmd_hook_t hook, void *ctx);

/* ---- seams for the unit's own sensing (features/siot_sensing, protocol §7.1.6) ---- */

/* What this unit measures, asked whenever netcore builds an EVENT or a
 * HEARTBEAT: fill TEMP (tenths of °C, 0x7FFF = n/a), HUMIDITY (whole %,
 * 0xFF = n/a) and FAULT_FLAGS (§7.1.5). Without a hook all three say "n/a". */
typedef void (*siot_netcore_env_hook_t)(int16_t *temp_x10, uint8_t *humidity, uint8_t *fault_flags, void *ctx);
void siot_netcore_set_env_hook(siot_netcore_env_hook_t hook, void *ctx);

/* An EVENT of this unit's own. ALARM latches and is re-announced every 60 s
 * until RESET, like every alarm; ALARM, TROUBLE and the user's limits (v3.17
 * §15.5, raised or cleared) ask for the central's ACK.
 * Never call it from the env hook. */
void siot_netcore_raise_event(uint8_t evt_type, uint8_t evt_code, uint8_t fault_code);

/* What this unit can do (CAPS, protocol §7.11 v3.17), added by the feature that
 * provides it (siot_sensing: TEMPERATURE | HUMIDITY once its sensor answers).
 * NAME_ANNOUNCE carries the sum; a new bit after the unit announced makes it
 * announce again. Safe before siot_netcore_start(). */
void siot_netcore_add_caps(uint16_t caps);

/* SET_LIMITS (protocol §15.4, v3.17) addressed to this unit — netcore has
 * already refused a broadcast or another unit's MAC. Returns SAFR_ACK_OK /
 * _ERROR and the ACK's DETAIL; called again with `dup` for a retransmission
 * (answer what was decided). Runs in the link's rx task: keep it short. Without
 * a hook the unit answers ERROR / SAFR_ACK_D_NO_SENSOR. */
typedef uint8_t (*siot_netcore_limits_hook_t)(const uint8_t *args, size_t alen, bool dup, uint8_t *detail,
                                              void *ctx);
void siot_netcore_set_limits_hook(siot_netcore_limits_hook_t hook, void *ctx);

/* ---- seams for the unit's sounder (features/siot_siren, protocol §14.13, v3.18) ---- */

/* SOUND addressed to this unit — netcore has already refused a broadcast or
 * another unit's MAC: returns SAFR_ACK_OK / _ERROR and the ACK's DETAIL; called
 * again with `dup` for a retransmission (answer what was decided). SILENCE and
 * RESET (to this unit or broadcast) are passed too, once, `args` NULL: the
 * sounder stops, the answer is not used. Runs in the link's rx task: keep it
 * short. Without a hook the unit answers SOUND with ERROR / SAFR_ACK_D_NO_SOUNDER. */
typedef uint8_t (*siot_netcore_sounder_hook_t)(uint8_t cmd, const uint8_t *args, size_t alen, bool dup,
                                               uint8_t *detail, void *ctx);
void siot_netcore_set_sounder_hook(siot_netcore_sounder_hook_t hook, void *ctx);

/* OUT_STATE, byte 24 of this unit's HEARTBEAT (protocol §7.3, v3.18): each
 * feature sets its own bits — siot_sensing the active limit warnings
 * (SAFR_OUT_LIMITS_MASK), siot_siren what the sounder is doing
 * (SAFR_OUT_SOUND_MASK). A change of the sounder bits sends one extra
 * HEARTBEAT at once. Safe from any task, before or after siot_netcore_start(). */
void siot_netcore_set_out_state(uint8_t mask, uint8_t bits);

/* This unit is in alarm (latched until RESET). */
bool     siot_netcore_alarm_active(void);

/* True when this unit is in the alarm of `evt_code`; `fault_code` (may be
 * NULL) gets that ALARM's FAULT_CODE. */
bool     siot_netcore_alarm_is(uint8_t evt_code, uint8_t *fault_code);

/* v3.21 §14.13: the alarm of `evt_code` ends by itself (a siren whose sound
 * was not "until the rearme" went silent). Nothing happens when this unit is
 * not in that alarm — an alarm of another cause is never touched. The netcore
 * task does it: the latch is dropped, EVENT OK `evt_code` goes to the central
 * (ACK asked), the LED follows. Safe from any task, the esp_timer one too.
 * `end` false takes back a request the netcore task has not served yet (the
 * sounder rings again before it was). */
void     siot_netcore_end_alarm(uint8_t evt_code, bool end);

bool     siot_netcore_board_reachable(void);
uint32_t siot_netcore_epoch(void);

#ifdef __cplusplus
}
#endif
