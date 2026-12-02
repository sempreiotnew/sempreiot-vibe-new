/* siot_devtab — the board's device table (docs/others/installation-lifecycle-v1.md §3,
 * spec §7.12). Board only.
 *
 * One entry per MAC. Persisted in NVS namespace "siot_devtab" (key = 12
 * lowercase hex chars of the MAC, blob = a versioned record, brief phase 4
 * §2.2 item 6: a record of another version is dropped on load and the table
 * rebuilt from what the board hears + what the tablet resends) only on first
 * sighting and operator actions; `online` / `missing` are derived at run time
 * from `last_seen_ms` and never written. Thread-safe (internal mutex).
 *
 * Zone and endereçamento are label ids (spec §14.1, siot_labels), never the
 * strings a unit announces: the zone slot of NAME_ANNOUNCE is reserved.
 *
 * Who writes what (lifecycle §3.2):
 *   discovery   siot_devtab_touch()      any authenticated frame → SEEN_EVER, online
 *   announce    siot_devtab_announce()   NAME_ANNOUNCE → name unless ANNOTATED
 *   hint        siot_devtab_hint()       /enroll from a phone → `expected`
 *   operator    set_name / set_ids / retire / unretire / replace / forget / decommission
 */
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "esp_err.h"
#include "sdkconfig.h"

#include "siot_config.h"

#ifdef __cplusplus
extern "C" {
#endif

#define SIOT_DEVTAB_CAP CONFIG_SIOT_DEVTAB_CAP

/* Entry states on the wire (spec §7.12). */
typedef enum {
    SIOT_DEV_EXPECTED = 0,
    SIOT_DEV_ONLINE   = 1,
    SIOT_DEV_MISSING  = 2,
    SIOT_DEV_RETIRED  = 3,
} siot_dev_state_t;

/* Flags on the wire (spec §7.12). */
#define SIOT_DEV_F_SEEN_EVER            0x01
#define SIOT_DEV_F_ANNOTATED            0x02
#define SIOT_DEV_F_PENDING_RENAME       0x04
#define SIOT_DEV_F_HEARD_WHILE_RETIRED  0x08
#define SIOT_DEV_F_PENDING_DECOMMISSION 0x10
#define SIOT_DEV_F_PENDING_LIMITS       0x20 /* v3.17 §15.4: the unit has not ACKed its current SET_LIMITS */

#define SIOT_DEV_ROLE_UNKNOWN 0xFF
#define SIOT_DEVTAB_FW_MAX_LEN 24 /* = SAFR_FW_MAX_LEN */

typedef struct {
    uint8_t  mac[6];
    uint8_t  role;          /* SAFR_ROLE_* or SIOT_DEV_ROLE_UNKNOWN */
    uint8_t  state;         /* siot_dev_state_t, derived by snapshot(); stored only as expected/retired */
    uint8_t  flags;         /* SIOT_DEV_F_* */
    uint32_t first_seen;    /* epoch s of the first authenticated frame, 0 = never */
    int64_t  last_seen_ms;  /* RAM only; <0 = never this boot */
    char     name[SIOT_NAME_MAX_LEN + 1];
    uint16_t product;       /* PRODUCT the unit announced (spec §7.11), 0 = not yet */
    uint8_t  hw_rev;
    char     fw[SIOT_DEVTAB_FW_MAX_LEN + 1]; /* firmware version it announced, "" = not yet */
    uint16_t zone_id;       /* label ids (spec §14.1), SAFR_LABEL_ID_NONE = none */
    uint16_t address_id;
    uint8_t  link;          /* SAFR_DT_LINK_* (spec §7.12 format 2) */
    uint16_t caps;          /* CAPS the unit announced (spec §7.11 v3.17), 0 = not stated */
    uint8_t  layer;         /* RAM only: mesh LAYER of its last HEARTBEAT / TOPOLOGY, 0 = not this boot */
} siot_devtab_entry_t;

/* Loads every persisted entry into RAM. Call once after nvs_flash_init(). */
esp_err_t siot_devtab_init(void);

size_t siot_devtab_count(void);

/* Copy of one entry with its derived state (see siot_devtab_snapshot). */
bool siot_devtab_get(const uint8_t mac[6], int64_t now_ms, siot_devtab_entry_t *out);

/* Discovery: an authenticated frame from `mac` just arrived. Creates the
 * entry when unknown (if there is room). `role` = SAFR_ROLE_* when the frame
 * says so, else SIOT_DEV_ROLE_UNKNOWN. `epoch_now` = wall clock s or 0.
 * Returns true when the MAC is RETIRED: the caller must drop the frame
 * (HEARD_WHILE_RETIRED is set here). `pending_out` (may be NULL) receives the
 * entry's flags so the caller can push a pending SET_DEVICE / DECOMMISSION. */
bool siot_devtab_touch(const uint8_t mac[6], int64_t now_ms, uint32_t epoch_now,
                       uint8_t role, uint8_t *flags_out);

/* The mesh LAYER the unit just reported (HEARTBEAT / TOPOLOGY; 1 = the root).
 * RAM only, never persisted: after the board restarts every unit is "not
 * known" (0) until it is heard again. Unknown MAC: ignored. */
void siot_devtab_set_layer(const uint8_t mac[6], uint8_t layer);

/* Its LAYER as last reported since the board started, 0 = not known. */
uint8_t siot_devtab_layer(const uint8_t mac[6]);

/* NAME_ANNOUNCE: adopt the name unless ANNOTATED; when it equals the pending
 * rename, PENDING_RENAME clears. */
esp_err_t siot_devtab_announce(const uint8_t mac[6], const char *name, uint8_t role);

/* NAME_ANNOUNCE v3.5: what the unit is (PRODUCT, HW_REV) and the firmware
 * it runs. Stored only when something changed (an OTA changes `fw`); a
 * product of 0 or an empty `fw` never erases a known value. Creates nothing:
 * ESP_ERR_NOT_FOUND when the MAC is unknown. */
esp_err_t siot_devtab_set_product(const uint8_t mac[6], uint16_t product, uint8_t hw_rev, const char *fw);

/* NAME_ANNOUNCE v3.17: what the unit can do (CAPS, only when the frame
 * carried both bytes). Stored only when it changed. Creates nothing:
 * ESP_ERR_NOT_FOUND when the MAC is unknown. */
esp_err_t siot_devtab_set_caps(const uint8_t mac[6], uint16_t caps);

/* /enroll hint from a phone: creates an `expected` entry (no-op when known). */
esp_err_t siot_devtab_hint(const uint8_t mac[6], const char *name);

/* SET_DEVICE from the tablet: ANNOTATED; PENDING_RENAME unless online now.
 * Unknown MAC → new `expected` entry. ESP_ERR_NO_MEM when the table is full. */
esp_err_t siot_devtab_set_name(const uint8_t mac[6], const char *name, bool online_now);

/* SET_DEVICE_IDS from the tablet (spec §14.1): the unit's zone and
 * endereçamento. Board-only data, never pushed to the unit. Unknown MAC → new
 * `expected` entry. The caller validates the ids against siot_labels. */
esp_err_t siot_devtab_set_ids(const uint8_t mac[6], uint16_t zone_id, uint16_t address_id);

/* The endereçamento a unit announced (spec §7.11 ADDRESS, resolved to an id
 * by the caller): taken only while the entry has none — an id set from the
 * tablet (SET_DEVICE_IDS) is never overridden. ESP_OK = set now;
 * ESP_ERR_INVALID_STATE = it already had one; ESP_ERR_NOT_FOUND unknown MAC. */
esp_err_t siot_devtab_set_address_if_unset(const uint8_t mac[6], uint16_t address_id);

/* true when an entry that is not RETIRED carries this label (DEL_LABEL
 * refuses, spec §7.6 0x08). A removed unit keeps its ids for a Reativar, and
 * never holds a label in place: the tablet does not list it there. */
bool siot_devtab_uses_label(uint8_t kind, uint16_t id);

/* The label was deleted: the RETIRED entries that still carried it carry none
 * (an id must never outlive its label). Returns how many changed. */
size_t siot_devtab_clear_label(uint8_t kind, uint16_t id);

/* ESP_ERR_NOT_FOUND when unknown. */
esp_err_t siot_devtab_retire(const uint8_t mac[6], bool pending_decommission);
/* ESP_ERR_NOT_FOUND unknown; ESP_ERR_INVALID_STATE not retired. */
esp_err_t siot_devtab_unretire(const uint8_t mac[6]);
esp_err_t siot_devtab_forget(const uint8_t mac[6]);
/* Copies name and ids old → new (ANNOTATED + PENDING_RENAME on new, created as
 * expected if unknown), retires old. `old_online_out` tells the caller
 * whether to originate a DECOMMISSION. ESP_ERR_NOT_FOUND when old unknown. */
esp_err_t siot_devtab_replace(const uint8_t old_mac[6], const uint8_t new_mac[6], int64_t now_ms,
                              bool *old_online_out);
/* Clears PENDING_RENAME / PENDING_DECOMMISSION after the command went out
 * (and PENDING_LIMITS on the unit's ACK). */
esp_err_t siot_devtab_clear_flags(const uint8_t mac[6], uint8_t flags);

/* Sets operator flags (PENDING_LIMITS). Persisted only when one was not set
 * yet. ESP_ERR_NOT_FOUND when unknown. */
esp_err_t siot_devtab_set_flags(const uint8_t mac[6], uint8_t flags);

/* The MACs of the entries whose zone is `zone_id` (≠ 0), retired ones left
 * out; up to `max`. Returns the count. */
size_t siot_devtab_macs_in_zone(uint16_t zone_id, uint8_t (*out)[6], size_t max);

/* The board learned out of band that `mac` is gone (its root TCP session
 * dropped): age its last-seen so snapshot() derives MISSING now instead of
 * after the 45 s silence. RAM only; the next authenticated frame from the
 * unit makes it ONLINE again. ESP_ERR_NOT_FOUND when unknown. */
esp_err_t siot_devtab_mark_missing(const uint8_t mac[6], int64_t now_ms);

/* Copies up to `max` entries with `state` derived from `now_ms`
 * (AC / unknown role: missing after 45 s; leaf: after 450 s). Returns count. */
size_t siot_devtab_snapshot(siot_devtab_entry_t *out, size_t max, int64_t now_ms);

/* Erases the namespace (factory reset). */
esp_err_t siot_devtab_erase_all(void);

#define SIOT_DEVTAB_NS "siot_devtab"
#define SIOT_DEVTAB_AC_TIMEOUT_MS   45000   /* 3 × 15 s HEARTBEAT (spec §9.2) */
#define SIOT_DEVTAB_LEAF_TIMEOUT_MS 450000  /* 3 × 150 s, the longest leaf cadence */

#ifdef __cplusplus
}
#endif
