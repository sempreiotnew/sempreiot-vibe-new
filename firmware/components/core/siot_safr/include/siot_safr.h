/* siot_safr — SAFR v3 on the device: codec, crypto, counters, replay, dedupe,
 * dispatcher (brief §5). The ONLY public header of the component.
 *
 * Wire format: docs/safr/protocol-safr-v3.md — the single source of truth.
 * Do NOT document the layout here; change the spec first, then the code.
 *
 * Ported from pocs/components/safr (safr_proto.h, safr_frame.h/.c, which came
 * from mocked-device/main/safr_*.[ch]). Codec behaviour is unchanged except
 * SAFR_MAX_FRAME = 250 (spec §3, v3.1 2026-09-22: ESP-NOW payload limit).
 * Counters, replay, dedupe and the dispatcher are new in this component;
 * the dedupe table is the one from pocs/node/main/node_mesh.c.
 *
 * Threading: one CCM context and one state lock, both behind src/safr_port.h.
 * siot_safr_rx() runs in the net task; siot_safr_send() may be called from
 * any task, including from inside a handler.
 */
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "esp_err.h"

#ifdef __cplusplus
extern "C" {
#endif

/* =========================================================================
 * Protocol constants (spec §3–§7) — from pocs/components/safr/safr_proto.h
 * ========================================================================= */

#define SAFR_SOF        0xA5
#define SAFR_VER        0x03

#define SAFR_HDR_LEN    30   /* header == CCM AAD, bytes 0..29 */
#define SAFR_TAG_LEN    16
#define SAFR_CRC_LEN    2
#define SAFR_NONCE_LEN  12   /* SRC_MAC(6) ‖ BOOT_CTR(2) ‖ MSG_CTR(4) */
#define SAFR_MIN_FRAME  34
#define SAFR_MAX_FRAME  250  /* spec §3 (v3.1): ESP-NOW limit; POC had 256 */
#define SAFR_MAX_PAYLOAD (SAFR_MAX_FRAME - SAFR_HDR_LEN - SAFR_TAG_LEN - SAFR_CRC_LEN) /* 202 */

/* MSG_TYPE */
#define SAFR_MSG_EVENT          0x01
#define SAFR_MSG_HEARTBEAT      0x02
#define SAFR_MSG_TOPOLOGY       0x03
#define SAFR_MSG_ACK            0x04
#define SAFR_MSG_COMMAND        0x05
#define SAFR_MSG_TIME_SYNC      0x06
#define SAFR_MSG_EVENT_LOG_REQ  0x07
#define SAFR_MSG_EVENT_LOG_DATA 0x08
#define SAFR_MSG_INSTALLATION   0x09 /* v3.1, POC round 1 -- spec §7.10 */
#define SAFR_MSG_NAME_ANNOUNCE  0x0A /* v3.1, POC round 1 -- spec §7.11 */
#define SAFR_MSG_DEVICE_TABLE   0x0B /* v3.2 -- spec §7.12 (board → central, paged) */
#define SAFR_MSG_CODE           0x0C /* v3.2 -- spec §7.13 (setup channel only) */
#define SAFR_MSG_PARENT_PROBE   0x0D /* v3.2 -- spec §7.14 (ESP-NOW) */
#define SAFR_MSG_PARENT_OFFER   0x0E /* v3.2 -- spec §7.15 (ESP-NOW) */
/* v3.5 firmware update -- spec §13; codecs in siot_ota_proto */
#define SAFR_MSG_OTA_PUSH_BEGIN  0x0F /* tablet → board, serial only */
#define SAFR_MSG_OTA_PUSH_CHUNK  0x10 /* tablet → board, serial only; raw bytes follow the frame */
#define SAFR_MSG_OTA_PUSH_END    0x11 /* tablet → board, serial only */
#define SAFR_MSG_OTA_PUSH_RESULT 0x12 /* board → tablet */
#define SAFR_MSG_OTA_STATUS      0x13 /* unit → board */
#define SAFR_MSG_OTA_RESULT      0x14 /* unit → board, F_ACK_REQ */
#define SAFR_MSG_OTA_ROLLOUT     0x15 /* board → tablet, paged */
/* v3.8, spec §14: labels and cause-and-effect (board → tablet, paged) */
#define SAFR_MSG_LABEL_TABLE     0x16 /* §14.2 */
#define SAFR_MSG_RULE_TABLE      0x17 /* §14.4 (Phase B) */
/* v3.12, spec §7.16: a mains unit's path to the root, unit to unit on ESP-NOW
 * only (its own ESP-NOW type; never on the mesh, the board or the tablet) */
#define SAFR_MSG_PATH_ADVERT     0x18
/* v3.14, spec §7.17: a mains unit that had no path to the central says, once
 * it is back, how long, how it began and what it took (unit → central,
 * F_ACK_REQ; relayed by the board like every uplink frame) */
#define SAFR_MSG_OUTAGE_REPORT   0x19
/* v3.17, spec §15.3: the user's sensor limits (board → tablet, serial only, paged) */
#define SAFR_MSG_LIMIT_TABLE     0x1A
/* v3.18, spec §14.11 / §14.12: the user's actions (paged) and what the board
 * did with a rule (board → tablet, serial only) */
#define SAFR_MSG_ACTION_TABLE    0x1B
#define SAFR_MSG_RULE_EVENT      0x1C

/* FLAGS */
#define SAFR_F_ENC      0x01
#define SAFR_F_ACK_REQ  0x02
#define SAFR_F_RETX     0x04 /* ≤60 s re-announcement of same event (NFPA 72) */

/* EVENT_TYPE */
#define SAFR_EVT_OK       0x01
#define SAFR_EVT_ALERT    0x02
#define SAFR_EVT_ALARM    0x03
#define SAFR_EVT_TROUBLE  0x04

/* EVENT_CODE */
#define SAFR_EC_NONE          0x00
#define SAFR_EC_SMOKE_ALARM   0x01
#define SAFR_EC_HEAT_ALARM    0x02
#define SAFR_EC_SMOKE_RISING  0x03
#define SAFR_EC_MANUAL_TEST   0x04
#define SAFR_EC_TAMPER        0x05
#define SAFR_EC_BATT_LOW      0x06
#define SAFR_EC_BATT_CRIT     0x07
#define SAFR_EC_SENSOR_FAULT  0x08
#define SAFR_EC_COMM_FAULT    0x09
#define SAFR_EC_AC_LOST       0x0A
#define SAFR_EC_RESTORE       0x0B
#define SAFR_EC_RF_INTERF     0x0C
#define SAFR_EC_HEAT_RISE     0x0D /* v3.16: rate-of-rise alarm (0x02 HEAT_ALARM is the fixed temperature) */
#define SAFR_EC_SENSOR_WET    0x0E /* v3.16: humidity at saturation, TROUBLE */
/* v3.17 §15.5: the user's limits, ALERT (never a fire alarm, never latched).
 * Cleared by an EVENT of type OK carrying the same code. */
#define SAFR_EC_TEMP_HIGH     0x0F
#define SAFR_EC_TEMP_LOW      0x10
#define SAFR_EC_HUM_HIGH      0x11
#define SAFR_EC_HUM_LOW       0x12
/* v3.19 §14.13: a siren told to sound (evacuate or alert, any duration) is a unit
 * in ALARM — latched, red blink, until its RESET. Never a fire cause (§14.6). */
#define SAFR_EC_SOUNDER_ON    0x13

/* EVENT payload length (spec §7.1: v3 = 15 + DEV_SEQ) */
#define SAFR_EVENT_LEN  17

/* EVENT_LOG_DATA (spec §7.9) */
#define SAFR_LOG_DATA_LEN   28
#define SAFR_LOG_F_LAST     0x01
#define SAFR_LOG_F_EMPTY    0x02
#define SAFR_LOG_BATCH_DEF  32

/* PWR_FLAGS */
#define SAFR_PWR_AC_OK        0x01
#define SAFR_PWR_CHARGING     0x02
#define SAFR_PWR_ON_BATTERY   0x04
#define SAFR_PWR_TAMPER       0x08
#define SAFR_PWR_TEST_PRESSED 0x10

/* FAULT_FLAGS / FAULT_CODE */
#define SAFR_FLT_SMOKE_SENSOR 0x01
#define SAFR_FLT_TEMP_SENSOR  0x02
#define SAFR_FLT_BATT_CRIT    0x04
#define SAFR_FLT_MESH_LOST    0x08
#define SAFR_FLT_RELAY_FAIL   0x10
#define SAFR_FLT_SENSOR_WET   0x20 /* v3.16 */
/* FAULT_CODE values (§7.1.5): the bit's position + 1 */
#define SAFR_FC_TEMP_SENSOR    2
#define SAFR_FC_SENSOR_WET     6

/* NODE_ROLE */
#define SAFR_ROLE_ROOT  0
#define SAFR_ROLE_NODE  1
#define SAFR_ROLE_LEAF  2

/* PRODUCT (v3.5, §7.11 / §7.12): family byte ‖ product byte. The catalogue is
 * tools/pinmap/pinmap.yaml (reference §2.1); only the family byte is known here. */
#define SAFR_PRODUCT_UNKNOWN 0x0000
#define SAFR_FAMILY_BOARD    0x01
#define SAFR_FAMILY_NODE     0x02
#define SAFR_FAMILY_LEAF     0x03
#define SAFR_FW_MAX_LEN      24   /* FW version string, no terminator on the wire */
#define SAFR_PRODUCT_MAX_LEN (2 + 1 + 1 + SAFR_FW_MAX_LEN)

/* COMMAND CMD */
#define SAFR_CMD_LINK_CHECK 0x00 /* downlink supervision no-op (§9.3) */
#define SAFR_CMD_SILENCE    0x01
#define SAFR_CMD_TEST       0x02
#define SAFR_CMD_RELAY_SET  0x03
#define SAFR_CMD_IDENTIFY   0x04
#define SAFR_CMD_RESET      0x05 /* operator reset — only alarm-latch clear */
#define SAFR_CMD_SOUND      0x06 /* v3.8 §14.5, v3.18 §14.13 -- board / tablet → ONE unit: MODE u8 ‖ DURATION_S u16, never broadcast */
#define SAFR_CMD_RESTART    0x07 /* v3.10 §7.6 -- plain restart of ONE unit (board, node or leaf): nothing erased, never broadcast */
#define SAFR_CMD_ROOT_TAKE  0x08 /* v3.11 §7.6 -- central → ONE mains unit: leave your parent, be the root on the board */
#define SAFR_CMD_SET_LIMITS 0x09 /* v3.17 §15.4 -- board → ONE unit: its effective limits (9 bytes), never broadcast */
#define SAFR_CMD_GET_INSTALLATION 0x10 /* v3.1, POC round 1 -- spec §7.6 */
#define SAFR_CMD_SET_INSTALLATION 0x11 /* v3.2, Case B: setup channel only -- spec §7.6 */
#define SAFR_CMD_SET_DEVICE       0x12 /* v3.2 -- mac ‖ name ‖ zone */
#define SAFR_CMD_RETIRE_DEVICE    0x13 /* v3.2 -- board only */
#define SAFR_CMD_UNRETIRE_DEVICE  0x14 /* v3.2 -- board only */
#define SAFR_CMD_REPLACE_DEVICE   0x15 /* v3.2 -- board only: old_mac ‖ new_mac */
#define SAFR_CMD_DECOMMISSION     0x16 /* v3.2 -- remote factory reset, never broadcast */
#define SAFR_CMD_FORGET_DEVICE    0x17 /* v3.2 -- board only, retired entries */
#define SAFR_CMD_GET_DEVICE_TABLE 0x18 /* v3.2 -- board only: page u8 (0 = all) */
#define SAFR_CMD_GET_CODE         0x19 /* v3.2 -- setup channel only, provisioned board */
#define SAFR_CMD_OTA_BAUD         0x1A /* v3.5 -- board only: baud u32 for the push (§13.3) */
#define SAFR_CMD_OTA_OFFER        0x1B /* v3.5 -- board → one unit (§13.4) */
#define SAFR_CMD_GET_ROLLOUT      0x1C /* v3.5 -- board only: page u8 (0 = all) */
#define SAFR_CMD_OTA_CONTROL      0x1D /* v3.5 -- board only: start / pause / resume / abort */
#define SAFR_CMD_SET_LINKS        0x1E /* v3.8 §14.5 -- board → one unit: its own cause list (Phase B) */
#define SAFR_CMD_ROOT_YIELD       0x1F /* v3.9 §7.6 -- board → a unit attached to it that is not the root: root_mac[6] */
#define SAFR_CMD_SET_LABEL        0x20 /* v3.8 §14.2 -- board only: kind ‖ id ‖ name_len ‖ name */
#define SAFR_CMD_DEL_LABEL        0x21 /* v3.8 -- board only: kind ‖ id */
#define SAFR_CMD_GET_LABELS       0x22 /* v3.8 -- board only: kind (0 = both) ‖ page (0 = all) */
#define SAFR_CMD_SET_RULE         0x23 /* v3.8; v3.18 §14.3 -- board only: one RULE record (68 bytes) */
#define SAFR_CMD_DEL_RULE         0x24 /* v3.8 -- board only: rule_id u16 */
#define SAFR_CMD_GET_RULES        0x25 /* v3.8 -- board only: page (0 = all) */
#define SAFR_CMD_SET_DEVICE_IDS   0x26 /* v3.8 §14.1 -- board only: mac ‖ zone_id ‖ address_id */
#define SAFR_CMD_SET_LIMIT        0x27 /* v3.17 §15.3 -- board only: one LIMIT record (14 bytes) */
#define SAFR_CMD_DEL_LIMIT        0x28 /* v3.17 -- board only: scope ‖ ref[6] */
#define SAFR_CMD_GET_LIMITS       0x29 /* v3.17 -- board only: page (0 = all) */
#define SAFR_CMD_SET_ACTION       0x2A /* v3.18 §14.11 -- board only: one ACTION record */
#define SAFR_CMD_DEL_ACTION       0x2B /* v3.18 -- board only: id u16 */
#define SAFR_CMD_GET_ACTIONS      0x2C /* v3.18 -- board only: page (0 = all) */

/* PARENT_PROBE / PARENT_OFFER purpose (spec §7.14) */
#define SAFR_PROBE_PARENT 0x00
#define SAFR_PROBE_SURVEY 0x01

/* ACK STATUS */
#define SAFR_ACK_OK          0x00
#define SAFR_ACK_ERROR       0x01
#define SAFR_ACK_UNKNOWN_DST 0x02

/* ACK DETAIL, byte 3 (spec §7.5 v3.2) */
#define SAFR_ACK_D_NONE           0x00
#define SAFR_ACK_D_UNKNOWN_MAC    0x01
#define SAFR_ACK_D_TABLE_FULL     0x02
#define SAFR_ACK_D_NOT_RETIRED    0x03
#define SAFR_ACK_D_BAD_ARGS       0x04
#define SAFR_ACK_D_REFUSED        0x05
#define SAFR_ACK_D_NOT_SETUP_MODE 0x06
#define SAFR_ACK_D_UNKNOWN_ID     0x07 /* v3.8: label / rule id not in the board's table */
#define SAFR_ACK_D_IN_USE         0x08 /* v3.8: a label a unit or a rule still references */
#define SAFR_ACK_D_NO_SOUNDER     0x09 /* v3.8: SOUND to a unit without a sounder */
#define SAFR_ACK_D_NO_SENSOR      0x0A /* v3.17: SET_LIMITS for a sensor the unit does not have */

/* CAPS (v3.17, §7.11): what a unit can do, from its product entry in
 * tools/pinmap/pinmap.yaml. */
#define SAFR_CAP_SMOKE       0x0001
#define SAFR_CAP_TEMPERATURE 0x0002
#define SAFR_CAP_HUMIDITY    0x0004
#define SAFR_CAP_SOUNDER     0x0008
#define SAFR_CAP_RELAY       0x0010 /* reserved: the I/O module */
#define SAFR_CAP_INPUT       0x0020 /* reserved: the I/O module */
#define SAFR_CAPS_LEN        2

/* Sensor limits (v3.17, §15). Temperatures in °C × 10, humidity in whole %. */
#define SAFR_LIMIT_SCOPE_ZONE 1
#define SAFR_LIMIT_SCOPE_UNIT 2
#define SAFR_LIMIT_F_TEMP     0x01
#define SAFR_LIMIT_F_HUM      0x02
#define SAFR_LIMIT_T_LO_X10   (-200) /* −20.0 °C */
#define SAFR_LIMIT_T_HI_X10   550    /*  55.0 °C — above it the fire alarm acts */
#define SAFR_LIMIT_T_GAP_X10  20     /* T_MIN ≤ T_MAX − 2.0 °C */
#define SAFR_LIMIT_H_LO       5
#define SAFR_LIMIT_H_HI       95     /* above it SENSOR_WET acts */
#define SAFR_LIMIT_H_GAP      10
#define SAFR_LIMIT_REC_LEN    14     /* §15.2 */
#define SAFR_LIMIT_REF_LEN    6
#define SAFR_SET_LIMITS_LEN   9      /* §15.4 */
#define SAFR_LIMIT_ZONE_CAP   64
#define SAFR_LIMIT_UNIT_CAP   120    /* the device table's cap */

/* SOUND (§7.6 0x06, §14.13) and what a mains unit says of itself in its
 * HEARTBEAT (§7.3 OUT_STATE, byte 24, v3.18). */
#define SAFR_SOUND_OFF        0
#define SAFR_SOUND_EVACUATE   1    /* temporal-3 */
#define SAFR_SOUND_ALERT      2    /* continuous */
#define SAFR_SOUND_CHIRP      3    /* test */
#define SAFR_SOUND_LEN        3    /* MODE u8 ‖ DURATION_S u16 */
#define SAFR_HB_OUT_STATE_OFF 24
#define SAFR_HB_LEN           25   /* a v3.18 mains unit's HEARTBEAT */
#define SAFR_OUT_LIMITS_MASK  0x0F /* bit 0 TEMP_HIGH · 1 TEMP_LOW · 2 HUMIDITY_HIGH · 3 HUMIDITY_LOW */
#define SAFR_OUT_SOUND_SHIFT  4
#define SAFR_OUT_SOUND_MASK   0x70 /* the SOUND MODE playing now */
#define SAFR_OUT_SOUND_ALARM  0x80 /* v3.21: this unit is in the alarm its sounder raised (SOUNDER_ON) */
/* v3.21 §14.13: FAULT_CODE of an ALARM SOUNDER_ON — how that alarm ends. */
#define SAFR_SOUNDER_UNTIL_RESET 0 /* held until the RESET ("até o rearme") */
#define SAFR_SOUNDER_WITH_SOUND  1 /* ends by itself when the sound ends ("por um tempo", "enquanto durar") */

/* Rules and actions (v3.18, §14.3 / §14.10 / §14.11 / §14.12), board only. */
#define SAFR_SEL_ANY            0  /* everywhere / every output */
#define SAFR_SEL_UNIT           1
#define SAFR_SEL_ZONE           2
#define SAFR_SELECTOR_LEN       7
#define SAFR_COND_TIME          1
#define SAFR_COND_READING       2
#define SAFR_COND_LEN           10
#define SAFR_COND_MIN_MAX       1439
#define SAFR_COND_DAYS_MASK     0x7F /* bit 0 Monday … bit 6 Sunday */
#define SAFR_COND_SENSOR_TEMP   1
#define SAFR_COND_SENSOR_HUM    2
#define SAFR_COND_OP_ABOVE      1
#define SAFR_COND_OP_BELOW      2
#define SAFR_RULE_LEN           68
#define SAFR_RULE_CAP           32
#define SAFR_RULE_EFFECTS_MAX   4
#define SAFR_RULE_CONDS_MAX     2
#define SAFR_RULE_F_ENABLED     0x01
#define SAFR_CAUSE_FIRE         1
#define SAFR_CAUSE_LIMIT        2
#define SAFR_CAUSE_BUTTON       3    /* reserved: refused until the station exists */
#define SAFR_DUR_AS_ACTION      0
#define SAFR_DUR_TIMED          1
#define SAFR_DUR_WHILE          2
#define SAFR_RULE_SECONDS_MAX   3600
#define SAFR_RULE_PER_PAGE      2
#define SAFR_ACTION_EVACUATE    1    /* built in: SOUND MODE 1 until the rearme */
#define SAFR_ACTION_ALERT       2    /* built in: SOUND MODE 2 until the rearme */
#define SAFR_ACTION_USER_MIN    16   /* ids 3–15 are reserved */
#define SAFR_ACTION_CAP         16
#define SAFR_ACTION_KIND_SOUNDER 1
#define SAFR_ACTION_NAME_MAX    32
#define SAFR_ACTION_HDR_LEN     7    /* ID u16 ‖ KIND ‖ MODE ‖ DURATION_S u16 ‖ NAME_LEN */
#define SAFR_ACTION_MAX_LEN     (SAFR_ACTION_HDR_LEN + SAFR_ACTION_NAME_MAX)
#define SAFR_ACTION_PER_PAGE    4
#define SAFR_RULE_EVT_FIRED      1
#define SAFR_RULE_EVT_ENDED      2
#define SAFR_RULE_EVT_COND_FALSE 3
#define SAFR_RULE_EVT_NO_OUTPUT  4
#define SAFR_RULE_EVT_HDR_LEN    16
#define SAFR_RULE_EVT_MACS_MAX   16
#define SAFR_RULE_ID_FLOOR       0   /* RULE_EVENT: the floor, §14.6 item 6 */
#define SAFR_LEASE_S             120 /* §14.10: a WHILE effect is a lease … */
#define SAFR_LEASE_RENEW_S       60  /* … the board renews */

/* Labels (v3.8, §14.1 / §14.2): zone and endereçamento ids behind names, board only. */
#define SAFR_LABEL_ZONE     1
#define SAFR_LABEL_ADDRESS  2
#define SAFR_LABEL_NAME_MAX 32
#define SAFR_LABEL_CAP      64   /* per kind (§14.1 v1 caps) */
#define SAFR_LABEL_ID_NONE  0

/* DEVICE_TABLE entry LINK (v3.8, §7.12 format 2). */
#define SAFR_DT_LINK_MESH   0
#define SAFR_DT_LINK_ISLAND 1

/* Sentinels */
#define SAFR_NA_U8   0xFF
#define SAFR_NA_U16  0xFFFF
#define SAFR_NA_I16  0x7FFF
#define SAFR_NA_RSSI 0x7F

/* TTL at origin = SAFR_TTL_MAX − level; HOPS at origin = level (spec §3). */
#define SAFR_TTL_MAX 7

/* Reserved MAC of the central on the serial link; broadcast / "to central". */
extern const uint8_t SAFR_CENTRAL_MAC[6];
extern const uint8_t SAFR_BCAST_MAC[6];

/* =========================================================================
 * Codec (from safr_frame.h/.c) — stateless apart from SYSTEM_ID + key
 * ========================================================================= */

typedef struct {
    uint8_t  msg_type;
    uint16_t msg_id;
    uint16_t system_id;
    uint8_t  src_mac[6];
    uint8_t  dst_mac[6];
    uint8_t  ttl;
    uint8_t  hops;
    uint8_t  flags;
    uint16_t boot_ctr;
    uint32_t msg_ctr;
    uint8_t  payload[SAFR_MAX_PAYLOAD];
    size_t   payload_len;
} siot_safr_frame_t;

/* CRC-16/CCITT-FALSE (spec §5): check value crc16("123456789") == 0x29B1. */
uint16_t siot_safr_crc16(const uint8_t *data, size_t len);

/* Builds a complete encrypted frame into `out` (>= SAFR_MAX_FRAME bytes) with
 * the SYSTEM_ID and key given to siot_safr_init(). F_ENC is forced on.
 * Returns the frame length, or 0 on error (payload too long, CCM failure).
 * Byte-exact with pocs/components/safr and Appendix A of the spec. */
size_t siot_safr_build_frame(uint8_t *out,
                             uint8_t msg_type,
                             uint16_t msg_id,
                             const uint8_t src_mac[6],
                             const uint8_t dst_mac[6],
                             uint8_t ttl,
                             uint8_t hops,
                             uint8_t flags,
                             uint16_t boot_ctr,
                             uint32_t msg_ctr,
                             const uint8_t *payload,
                             size_t payload_len);

typedef enum {
    SIOT_SAFR_PARSE_OK = 0,
    SIOT_SAFR_PARSE_BAD_FRAME,   /* SOF / VER / LEN bounds / LEN≠len / CRC */
    SIOT_SAFR_PARSE_FOREIGN,     /* SYSTEM_ID ≠ ours — dropped before decrypt (§3.1) */
    SIOT_SAFR_PARSE_AUTH_FAILED, /* CCM tag mismatch: wrong key / nonce / AAD */
} siot_safr_parse_result_t;

/* Validates SOF/VER/LEN/CRC, checks SYSTEM_ID, decrypts (or copies a
 * plaintext payload when F_ENC is clear) and fills `rx`. Does NOT apply the
 * plaintext policy, replay check or dedupe — that is siot_safr_rx(). */
siot_safr_parse_result_t siot_safr_parse_frame(const uint8_t *buf, size_t len,
                                               siot_safr_frame_t *rx);

/* Same codec with an explicit (SYSTEM_ID, key) instead of the installed one:
 * the setup channel of spec §3.1 (SYSTEM_ID 0x0000, key from the board
 * sticker) on the USB link. A temporary CCM context per call; never used on
 * the mesh. The caller owns BOOT_CTR / MSG_CTR uniqueness for that key. */
size_t siot_safr_build_frame_with(uint16_t system_id, const uint8_t key[16], uint8_t *out,
                                  uint8_t msg_type, uint16_t msg_id,
                                  const uint8_t src_mac[6], const uint8_t dst_mac[6],
                                  uint8_t ttl, uint8_t hops, uint8_t flags,
                                  uint16_t boot_ctr, uint32_t msg_ctr,
                                  const uint8_t *payload, size_t payload_len);

siot_safr_parse_result_t siot_safr_parse_frame_with(uint16_t system_id, const uint8_t key[16],
                                                    const uint8_t *buf, size_t len,
                                                    siot_safr_frame_t *rx);

/* =========================================================================
 * Device-side state: identity, counters, TX
 * ========================================================================= */

/* Delivers a built frame to the link layer. `dst_mac` is the frame's DST_MAC
 * (broadcast/central or one device) so the backend can route. Called with no
 * siot_safr lock held. */
typedef void (*siot_safr_tx_fn)(const uint8_t *frame, size_t len,
                                const uint8_t dst_mac[6], void *ctx);

typedef struct {
    uint16_t system_id;        /* the installation's SYSTEM_ID (≠ 0 in production) */
    uint8_t  safr_psk[16];     /* the installation's AES-128-CCM key */
    uint8_t  src_mac[6];       /* our STA MAC — SRC_MAC of every frame we build */
    uint16_t boot_ctr;         /* persisted + incremented per boot by the caller (siot_config) */
    int64_t (*now_ms)(void);   /* monotonic clock for the dedupe/replay tables (required) */
    bool     allow_plaintext;  /* bench only: accept F_ENC = 0 frames (spec §4.1). Default false */
} siot_safr_config_t;

/* Resets every table and counter (MSG_ID → 0, MSG_CTR → 0), installs the key.
 * May be called again (e.g. after provisioning) — handlers are kept. */
esp_err_t siot_safr_init(const siot_safr_config_t *cfg);

/* Where siot_safr_send() delivers frames. NULL disables sending. */
void siot_safr_set_tx(siot_safr_tx_fn fn, void *ctx);

/* Mesh level at origin: TTL = 7 − level, HOPS = level (spec §3). Board = 0. */
void siot_safr_set_level(uint8_t level);

/* Next MSG_ID for a NEW transmission group (spec §6): fast retries reuse it,
 * a 60 s re-announcement takes a new one. */
uint16_t siot_safr_next_msg_id(void);

/* The product fields appended to NAME_ANNOUNCE (§7.11) and to a v3.5
 * DEVICE_TABLE entry (§7.12): PRODUCT u16 ‖ HW_REV u8 ‖ FW_LEN u8 ‖ FW.
 * put: writes them at `p` (room for SAFR_PRODUCT_MAX_LEN), `fw` cut at
 *      SAFR_FW_MAX_LEN, NULL = empty; returns the bytes written.
 * get: reads them from the `len` bytes at `p`; returns the bytes consumed, or
 *      0 when they are absent, truncated or FW_LEN is out of range (the
 *      outputs are then unknown / 0 / ""). `fw` holds SAFR_FW_MAX_LEN + 1. */
size_t siot_safr_put_product(uint8_t *p, uint16_t product, uint8_t hw_rev, const char *fw);
size_t siot_safr_get_product(const uint8_t *p, size_t len, uint16_t *product, uint8_t *hw_rev,
                             char fw[SAFR_FW_MAX_LEN + 1]);

/* ---- labels (v3.8, §14.2) — pure codecs, host-tested (safr_labels.c) ------ */
typedef struct {
    uint16_t id;                            /* never SAFR_LABEL_ID_NONE */
    char     name[SAFR_LABEL_NAME_MAX + 1]; /* UTF-8, ≤ 32 bytes */
} siot_safr_label_t;

/* LABEL_TABLE page `page` (1-based) of `labels` for `kind`: KIND ‖ PAGE ‖ PAGE_COUNT ‖
 * TOTAL u16 ‖ REV u16 ‖ COUNT ‖ (ID u16 ‖ NAME_LEN ‖ NAME)[COUNT], pages cut at
 * SAFR_MAX_PAYLOAD. `out` >= SAFR_MAX_PAYLOAD. `*page_count_out` (may be NULL) =
 * pages needed (1 for an empty table). Returns the payload length, 0 when `page`
 * is 0 or past the end. */
size_t siot_safr_label_table_encode(uint8_t *out, uint8_t kind, uint16_t rev,
                                    const siot_safr_label_t *labels, size_t n, uint8_t page,
                                    uint8_t *page_count_out);

/* SET_LABEL ARGS: KIND ‖ ID u16 ‖ NAME_LEN ‖ NAME. False on a bad kind, id 0, an
 * empty or over-long name, or a length that does not match. `name` holds
 * SAFR_LABEL_NAME_MAX + 1. */
bool siot_safr_set_label_decode(const uint8_t *a, size_t alen, uint8_t *kind, uint16_t *id,
                                char name[SAFR_LABEL_NAME_MAX + 1]);
/* DEL_LABEL ARGS: KIND ‖ ID u16 (id ≠ 0). */
bool siot_safr_del_label_decode(const uint8_t *a, size_t alen, uint8_t *kind, uint16_t *id);
/* SET_DEVICE_IDS ARGS: MAC[6] ‖ ZONE_ID u16 ‖ ADDRESS_ID u16 (0 = none). */
bool siot_safr_set_device_ids_decode(const uint8_t *a, size_t alen, uint8_t mac[6],
                                     uint16_t *zone_id, uint16_t *address_id);

/* ---- sensor limits (v3.17, §15) — pure codecs, host-tested (safr_limits.c) - */

/* The values of one limit pair set: FLAGS (SAFR_LIMIT_F_*) and the four numbers.
 * A pair whose flag is clear keeps its numbers unchecked (§15.2). */
typedef struct {
    uint8_t flags;
    int16_t t_min_x10;
    int16_t t_max_x10;
    uint8_t h_min;
    uint8_t h_max;
} siot_safr_limit_values_t;

/* One LIMIT record (§15.2): a zone's default or a unit's override. */
typedef struct {
    uint8_t                  scope;                     /* SAFR_LIMIT_SCOPE_* */
    uint8_t                  ref[SAFR_LIMIT_REF_LEN];   /* zone: ZONE_ID u16 ‖ 4 zeros; unit: MAC */
    siot_safr_limit_values_t v;
} siot_safr_limit_t;

/* §15.2 ranges, checked only for the pairs whose flag is set; unknown flag bits refused. */
bool siot_safr_limit_values_valid(const siot_safr_limit_values_t *v);

/* A zone REF from its id, and back (0 when `ref` is not a zone REF). */
void     siot_safr_limit_zone_ref(uint8_t ref[SAFR_LIMIT_REF_LEN], uint16_t zone_id);
uint16_t siot_safr_limit_ref_zone(const uint8_t ref[SAFR_LIMIT_REF_LEN]);

/* The 14-byte record. put writes SAFR_LIMIT_REC_LEN bytes. get: false on a
 * short buffer, a bad scope, a zone REF with id 0 or non-zero padding, or
 * values that are not valid. */
void siot_safr_limit_put(uint8_t *p, const siot_safr_limit_t *l);
bool siot_safr_limit_get(const uint8_t *p, size_t len, siot_safr_limit_t *l);

/* SET_LIMIT ARGS = one record (exactly 14 bytes). DEL_LIMIT ARGS = SCOPE ‖ REF[6]. */
bool siot_safr_set_limit_decode(const uint8_t *a, size_t alen, siot_safr_limit_t *l);
bool siot_safr_del_limit_decode(const uint8_t *a, size_t alen, uint8_t *scope,
                                uint8_t ref[SAFR_LIMIT_REF_LEN]);

/* LIMIT_TABLE page `page` (1-based): PAGE ‖ PAGE_COUNT ‖ TOTAL u16 ‖ REV u16 ‖
 * COUNT ‖ LIMIT[COUNT] (≤ 13 a page). `out` >= SAFR_MAX_PAYLOAD. `*page_count_out`
 * (may be NULL) = pages needed (1 for an empty table). Returns the payload
 * length, 0 when `page` is 0 or past the end. */
size_t siot_safr_limit_table_encode(uint8_t *out, uint16_t rev, const siot_safr_limit_t *limits,
                                    size_t n, uint8_t page, uint8_t *page_count_out);

/* SET_LIMITS ARGS (§15.4): REV u16 ‖ FLAGS ‖ T_MIN i16 ‖ T_MAX i16 ‖ H_MIN ‖ H_MAX.
 * encode writes SAFR_SET_LIMITS_LEN bytes; decode: false on a wrong length or
 * values that are not valid. */
void siot_safr_set_limits_encode(uint8_t *a, uint16_t rev, const siot_safr_limit_values_t *v);
bool siot_safr_set_limits_decode(const uint8_t *a, size_t alen, uint16_t *rev,
                                 siot_safr_limit_values_t *v);

/* ---- rules, actions, RULE_EVENT, SOUND (v3.18, §14) — pure codecs,
 * host-tested (safr_rules.c, test_rules_codec.c) ----------------------------- */

/* SELECTOR (§14.3): where the cause is, or one output. */
typedef struct {
    uint8_t kind;   /* SAFR_SEL_* */
    uint8_t ref[6]; /* UNIT: the MAC · ZONE: ZONE_ID u16 ‖ 4 zeros · ANY: zeros */
} siot_safr_selector_t;

/* CONDITION (§14.3). Only the fields of its TYPE mean anything. */
typedef struct {
    uint8_t  type;     /* SAFR_COND_* */
    uint16_t from_min; /* TIME: minutes of the local day, FROM > TO crosses midnight */
    uint16_t to_min;
    uint8_t  days;     /* TIME: bit 0 Monday … bit 6 Sunday */
    uint8_t  mac[6];   /* READING: the unit whose last HEARTBEAT is read */
    uint8_t  sensor;   /* READING: SAFR_COND_SENSOR_* */
    uint8_t  op;       /* READING: SAFR_COND_OP_* */
    int16_t  value;    /* READING: °C × 10 or whole % */
} siot_safr_cond_t;

/* RULE (§14.3). */
typedef struct {
    uint16_t             id;
    uint8_t              flags;       /* SAFR_RULE_F_ENABLED */
    uint8_t              cause_event; /* SAFR_CAUSE_* */
    uint8_t              cause_mask;  /* LIMIT: OUT_STATE bits 0–3; FIRE: 0 */
    siot_safr_selector_t cause;
    uint16_t             action_id;
    uint8_t              duration;    /* SAFR_DUR_* */
    uint16_t             seconds;     /* TIMED: 1–3600; otherwise 0 */
    uint8_t              effect_count;
    siot_safr_selector_t effects[SAFR_RULE_EFFECTS_MAX];
    uint8_t              cond_count;
    siot_safr_cond_t     conds[SAFR_RULE_CONDS_MAX];
} siot_safr_rule_t;

/* A selector for a zone / a unit / everywhere, and the zone of one (0 when it
 * is not a zone selector). */
void     siot_safr_selector_set_zone(siot_safr_selector_t *s, uint16_t zone_id);
void     siot_safr_selector_set_unit(siot_safr_selector_t *s, const uint8_t mac[6]);
void     siot_safr_selector_set_any(siot_safr_selector_t *s);
uint16_t siot_safr_selector_zone(const siot_safr_selector_t *s);

/* The 68-byte record. put writes SAFR_RULE_LEN bytes (unused slots zero). get:
 * false on a short buffer or on anything §14.3 refuses — every line of the
 * record's table, and a FIRE rule with WHILE, a condition or a CAUSE_MASK,
 * action 1 on a rule that is not FIRE. Whether a zone or an action exists is
 * the board's table to say (DETAIL 0x07), not the codec's. */
void siot_safr_rule_put(uint8_t *p, const siot_safr_rule_t *r);
bool siot_safr_rule_get(const uint8_t *p, size_t len, siot_safr_rule_t *r);
/* The same check on a rule in memory. */
bool siot_safr_rule_valid(const siot_safr_rule_t *r);

/* SET_RULE ARGS = one record (exactly 68 bytes). DEL_RULE ARGS = RULE_ID u16 (≠ 0). */
bool siot_safr_set_rule_decode(const uint8_t *a, size_t alen, siot_safr_rule_t *r);
bool siot_safr_del_rule_decode(const uint8_t *a, size_t alen, uint16_t *id);

/* RULE_TABLE page `page` (1-based, §14.4): PAGE ‖ PAGE_COUNT ‖ TOTAL u16 ‖
 * REV u16 ‖ COUNT ‖ RULE[COUNT] (≤ 2 a page), `rules` in ascending RULE_ID.
 * `out` >= SAFR_MAX_PAYLOAD. `*page_count_out` (may be NULL) = pages needed (1
 * for an empty table). Returns the payload length, 0 when `page` is 0 or past
 * the end. */
size_t siot_safr_rule_table_encode(uint8_t *out, uint16_t rev, const siot_safr_rule_t *rules, size_t n,
                                   uint8_t page, uint8_t *page_count_out);

/* ACTION (§14.11): a user action. */
typedef struct {
    uint16_t id;         /* >= SAFR_ACTION_USER_MIN in the table */
    uint8_t  kind;       /* SAFR_ACTION_KIND_SOUNDER */
    uint8_t  mode;       /* SAFR_SOUND_ALERT or SAFR_SOUND_CHIRP, never EVACUATE */
    uint16_t duration_s; /* 0 = until the rearme, else 1–3600 */
    char     name[SAFR_ACTION_NAME_MAX + 1];
} siot_safr_action_t;

/* The record (7 + n bytes). put returns the bytes written (room for
 * SAFR_ACTION_MAX_LEN). get returns the bytes consumed, 0 on a truncated
 * record, a bad KIND / MODE / DURATION_S or a name that is empty, over-long or
 * holds a zero byte. The ID is not judged here (built-in ids: DETAIL 0x05). */
size_t siot_safr_action_put(uint8_t *p, const siot_safr_action_t *a);
size_t siot_safr_action_get(const uint8_t *p, size_t len, siot_safr_action_t *a);

/* SET_ACTION ARGS = exactly one record. DEL_ACTION ARGS = ID u16. */
bool siot_safr_set_action_decode(const uint8_t *a, size_t alen, siot_safr_action_t *act);
bool siot_safr_del_action_decode(const uint8_t *a, size_t alen, uint16_t *id);

/* ACTION_TABLE page `page` (1-based, §14.11): PAGE ‖ PAGE_COUNT ‖ TOTAL u16 ‖
 * REV u16 ‖ COUNT ‖ ACTION[COUNT] (≤ 4 a page), ascending ID. Same contract as
 * the rule table's. */
size_t siot_safr_action_table_encode(uint8_t *out, uint16_t rev, const siot_safr_action_t *actions, size_t n,
                                     uint8_t page, uint8_t *page_count_out);

/* RULE_EVENT (§14.12). */
typedef struct {
    uint16_t rule_id;    /* SAFR_RULE_ID_FLOOR = the floor */
    uint8_t  what;       /* SAFR_RULE_EVT_* */
    uint8_t  cause_mac[6];
    uint8_t  event_code;
    uint16_t action_id;
    uint8_t  mode;       /* 0 for WHAT 2–4 */
    uint16_t t;          /* seconds, 0 = until the rearme */
    uint8_t  count;      /* ≤ SAFR_RULE_EVT_MACS_MAX */
    uint8_t  macs[SAFR_RULE_EVT_MACS_MAX][6];
} siot_safr_rule_event_t;

/* encode: `out` >= SAFR_RULE_EVT_HDR_LEN + 6·16; returns the payload length.
 * decode: false on a short payload or a COUNT that does not fit. */
size_t siot_safr_rule_event_encode(uint8_t *out, const siot_safr_rule_event_t *ev);
bool   siot_safr_rule_event_decode(const uint8_t *p, size_t len, siot_safr_rule_event_t *ev);

/* SOUND ARGS (§7.6): MODE u8 ‖ DURATION_S u16. decode: false on a wrong length
 * or a MODE above SAFR_SOUND_CHIRP. */
void siot_safr_sound_encode(uint8_t a[SAFR_SOUND_LEN], uint8_t mode, uint16_t duration_s);
bool siot_safr_sound_decode(const uint8_t *a, size_t alen, uint8_t *mode, uint16_t *duration_s);

/* The last MSG_ID handed out, and a way to continue from one. For a unit whose
 * every wake is a boot (battery leaf, spec §12.2): siot_safr_init() restarts
 * at 0, so without this each wake would reuse MSG_ID 1, 2, … and every
 * receiver's (SRC_MAC, MSG_ID) dedupe window (§9.1, 30 s) would take a new
 * frame for a repeat of the previous wake's. */
uint16_t siot_safr_last_msg_id(void);
void siot_safr_set_last_msg_id(uint16_t last);

/* Builds a frame from this device (fresh MSG_CTR every call — a CCM nonce is
 * never reused, spec §4) and hands it to the TX callback.
 *   ESP_ERR_INVALID_STATE  not initialised or no TX callback
 *   ESP_ERR_INVALID_SIZE   payload > SAFR_MAX_PAYLOAD
 *   ESP_FAIL               CCM failure
 * `flags`: SAFR_F_ACK_REQ / SAFR_F_RETX as needed; F_ENC is always set. */
esp_err_t siot_safr_send(const uint8_t dst_mac[6], uint8_t msg_type, uint16_t msg_id,
                         uint8_t flags, const uint8_t *payload, size_t payload_len);

/* =========================================================================
 * RX pipeline + dispatcher (spec §10 steps 3–10)
 * ========================================================================= */

/* `frame` is the parsed view; `raw`/`raw_len` are the exact wire bytes, for
 * relays that forward frames unchanged (the board to the tablet, a node to
 * its children — spec §4: never re-encoded).
 * `duplicate` = the frame passed every check but its (SRC_MAC, MSG_ID) was
 * seen within the dedupe window: do not process again, but ACK / forward if
 * the protocol says so ("process once, ACK every time", spec §9.1). Runs in
 * the caller's task (net task); must not block. */
typedef void (*siot_safr_handler_t)(const siot_safr_frame_t *frame, const uint8_t *raw,
                                    size_t raw_len, bool duplicate, void *ctx);

/* One handler per MSG_TYPE; registering the same type again replaces it.
 * ESP_ERR_NO_MEM when CONFIG_SIOT_SAFR_HANDLERS_MAX distinct types exist. */
esp_err_t siot_safr_register(uint8_t msg_type, siot_safr_handler_t handler, void *ctx);

/* The handler of every MSG_TYPE that has none of its own (NULL removes it). A
 * unit that relays what it does not understand — the board, towards the
 * tablet — registers one, so a message added to the protocol later crosses it
 * without a change here. Without one such a frame is counted no_handler. */
esp_err_t siot_safr_register_default(siot_safr_handler_t handler, void *ctx);
esp_err_t siot_safr_unregister(uint8_t msg_type);

typedef enum {
    SIOT_SAFR_RX_OK = 0,             /* dispatched to a handler (duplicate = false) */
    SIOT_SAFR_RX_DUPLICATE,          /* dispatched with duplicate = true */
    SIOT_SAFR_RX_NO_HANDLER,         /* valid, new, nobody registered for MSG_TYPE */
    SIOT_SAFR_RX_BAD_FRAME,          /* SOF/VER/LEN/CRC */
    SIOT_SAFR_RX_FOREIGN,            /* other installation */
    SIOT_SAFR_RX_PLAINTEXT_REJECTED, /* F_ENC = 0 and !allow_plaintext */
    SIOT_SAFR_RX_AUTH_FAILED,        /* CCM tag */
    SIOT_SAFR_RX_REPLAY,             /* (BOOT_CTR, MSG_CTR) ≤ last from same boot */
    SIOT_SAFR_RX_NOT_INIT,
} siot_safr_rx_result_t;

/* One whole frame in (the link layer already reassembled it on SOF+LEN).
 * Order: parse (CRC, SYSTEM_ID, CCM) → plaintext policy → replay → dedupe →
 * handler. Every outcome is counted in the stats. */
siot_safr_rx_result_t siot_safr_rx(const uint8_t *buf, size_t len);

/* =========================================================================
 * Stats (console `safr stats`, exit checklist item 6)
 * ========================================================================= */

typedef struct {
    uint32_t rx_frames;          /* every call to siot_safr_rx() */
    uint32_t rx_ok;              /* dispatched, new */
    uint32_t dup;                /* dispatched, duplicate */
    uint32_t no_handler;
    uint32_t bad_frame;          /* SOF/VER/LEN/CRC ("quadro corrompido") */
    uint32_t foreign;            /* SYSTEM_ID mismatch, not decrypted */
    uint32_t plaintext_rejected;
    uint32_t auth;               /* CCM failures ("verifique a chave") */
    uint32_t replay;
    uint32_t tx_frames;          /* frames handed to the TX callback */
    uint32_t tx_failed;
} siot_safr_stats_t;

void siot_safr_get_stats(siot_safr_stats_t *out);
void siot_safr_reset_stats(void);

#ifdef __cplusplus
}
#endif
