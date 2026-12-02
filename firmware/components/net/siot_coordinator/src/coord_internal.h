#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "coord_fx.h"
#include "siot_config.h"
#include "siot_devtab.h"
#include "siot_safr.h"

/* INSTALLATION payload (spec §7.10): SYSTEM_ID, CHANNEL, NET_SSID, NAME,
 * ENROLLED {MAC, NAME, ZONE}[m] from the first device-table entries that fit.
 * Never net_psk / safr_psk. `out` >= SAFR_MAX_PAYLOAD. Legacy view for
 * pre-v3.2 tablets. */
size_t coord_installation_encode(const siot_installation_t *code,
                                 const siot_devtab_entry_t *entries, size_t n,
                                 uint8_t *out);

/* DEVICE_TABLE (spec §7.12): encodes page `page` (1-based) of `entries` into
 * `out` (>= SAFR_MAX_PAYLOAD), filling each page up to the payload cap.
 * `format` = what the tablet asked for (GET_DEVICE_TABLE format byte): 0 the
 * v3.2 entry; 1 every entry ends with PRODUCT ‖ HW_REV ‖ FW_LEN ‖ FW and COUNT
 * carries COORD_DT_F_PRODUCT; 2 then ZONE_ID ‖ ADDRESS_ID ‖ LINK too and COUNT
 * also carries COORD_DT_F_LABELS (v3.8); 3 then CAPS u16 too, COUNT also
 * carries COORD_DT_F_CAPS and a page holds at most 31 entries (v3.17).
 * `*page_count_out` = pages needed for `n` entries in that layout. Returns the
 * payload length, 0 when `page` is past the end (page 1 of an empty table is
 * valid). */
#define COORD_DT_F_PRODUCT 0x80 /* bit 7 of COUNT */
#define COORD_DT_F_LABELS  0x40 /* bit 6 of COUNT (v3.8) */
#define COORD_DT_F_CAPS    0x20 /* bit 5 of COUNT (v3.17) */
size_t coord_devtable_encode_page(const siot_devtab_entry_t *entries, size_t n, int64_t now_ms,
                                  uint8_t page, uint8_t format, uint8_t *page_count_out, uint8_t *out);

/* The page (1-based) that holds entries[index] in that format's layout, 0 when
 * `index` is past the end. */
uint8_t coord_devtable_page_of(const siot_devtab_entry_t *entries, size_t n, uint8_t format, size_t index);

/* Sensor limits (coord_limits.c, protocol §15, v3.17). All of them run in a
 * link's rx task, inside the coordinator's dispatch. */
/* LIMIT_TABLE pages to `dst` (`page` 0 = all). */
void coord_limits_send_table(uint8_t page, const uint8_t dst[6]);
/* The unit's effective limits may have changed (SET_LIMIT, DEL_LIMIT, a zone
 * change, its NAME_ANNOUNCE): a unit whose CAPS has a sensor is marked
 * PENDING_LIMITS and, when online, sent SET_LIMITS now. Returns true when
 * PENDING_LIMITS changed (the caller pushes its DEVICE_TABLE page). */
bool coord_limits_refresh(const uint8_t mac[6], int64_t now_ms);
/* A frame from the unit was heard: while PENDING_LIMITS is set, send again,
 * at most once a minute. Returns true when PENDING_LIMITS changed. */
bool coord_limits_heard(const uint8_t mac[6], int64_t now_ms);
/* An ACK from a unit: true when it confirmed the last SET_LIMITS sent to it
 * and PENDING_LIMITS was cleared. */
bool coord_limits_on_ack(const uint8_t src[6], uint16_t acked_msg_id, uint8_t status, uint8_t detail, int64_t now_ms);

/* Cause and effect (coord_rules.c, protocol §14, v3.18). */
esp_err_t coord_rules_init(void);
/* SET_RULE / DEL_RULE / GET_RULES / SET_ACTION / DEL_ACTION / GET_ACTIONS from
 * the tablet (serial rx task). false = not one of them. */
bool coord_rules_command(const siot_safr_frame_t *f, uint8_t cmd, const uint8_t *a, size_t alen, bool dup);
/* What the engine must see, queued from a link's rx task (never blocks): a
 * unit's EVENT, HEARTBEAT or ACK (not a duplicate, not a retired unit's); a
 * SILENCE / RESET passing through the board for `dst`; the tablet's TIME_SYNC. */
void coord_rules_on_uplink(const siot_safr_frame_t *f, int64_t now_ms);
void coord_rules_on_quiet(const uint8_t dst[6], bool reset); /* reset: a RESET (§14.10 item 10), else a SILENCE */
void coord_rules_on_time_sync(uint32_t epoch, int8_t tz_qh);
/* The coordinator's task: take the queue, run the engine; then sleep up to
 * `ms`, less when something was queued. */
void coord_rules_run(int64_t now_ms);
void coord_rules_wait(uint32_t ms);

/* siot_coordinator.c, for the engine. */
/* The device table as the engine sees it (zone, sounder, mains, online, retired). */
size_t coord_units_view(coord_fx_unit_t *out, size_t max, int64_t now_ms);
/* A COMMAND the board originates for one unit, F_ACK_REQ. `msg_id` 0 = a new
 * transmission (returns its MSG_ID); otherwise the same one again. */
uint16_t coord_command_unit_id(const uint8_t mac[6], uint8_t cmd, const uint8_t *args, size_t alen, uint16_t msg_id);

/* Setup channel (coord_setup.c): a serial frame that is not on the
 * installation key. Returns true when it was a setup-channel frame (handled
 * or rejected), false when it is simply foreign. */
bool coord_setup_handle(const uint8_t *frame, size_t len, bool provisioned);

/* Admin window (coord_admin.c, lifecycle §11). */
esp_err_t coord_admin_init(void);
void coord_admin_note_alarm(void);
bool coord_admin_alarm_recent(void);
