/* siot_limits — the board's sensor-limit table (protocol §15, v3.17). Board
 * only. One entry per zone (the default of its units) and one per unit (an
 * override), REV u16 incremented and persisted on every change; the tablet
 * keeps a copy from LIMIT_TABLE and every unit keeps its own effective values
 * (SET_LIMITS, sent by siot_coordinator).
 *
 * Persisted in NVS namespace "siot_limits", key "tab", the blob of
 * siot_limits_table.h (VER ‖ REV ‖ COUNT ‖ LIMIT[COUNT]). A blob of another VER
 * is dropped on load (no migration; the tablet sends the table again).
 * Thread-safe (internal mutex). */
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "esp_err.h"

#include "siot_limits_table.h"
#include "siot_safr.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Loads the table. Call once after nvs_flash_init(). */
esp_err_t siot_limits_init(void);

/* Create or replace one entry. ESP_ERR_INVALID_ARG on a bad scope / ref /
 * value (§15.2), ESP_ERR_NO_MEM when the scope holds its cap. `changed_out`
 * (may be NULL) = false when the same values were already there (REV kept,
 * nothing written). The caller checks the zone exists and the MAC is a unit's. */
esp_err_t siot_limits_set(const siot_safr_limit_t *l, bool *changed_out);

/* ESP_ERR_NOT_FOUND when there is no such entry. */
esp_err_t siot_limits_del(uint8_t scope, const uint8_t ref[SAFR_LIMIT_REF_LEN]);

/* Copies up to `max` entries, (SCOPE, REF) order; `*rev_out` (may be NULL) =
 * the table's REV. Returns the count. */
size_t siot_limits_snapshot(siot_safr_limit_t *out, size_t max, uint16_t *rev_out);

uint16_t siot_limits_rev(void);

/* The unit's effective limits (§15.1): its own entry, else its zone's, else
 * FLAGS 0. `*rev_out` (may be NULL) = the REV they were computed from. */
siot_safr_limit_values_t siot_limits_effective(const uint8_t mac[6], uint16_t zone_id, uint16_t *rev_out);

/* true when the unit has an entry of its own. */
bool siot_limits_has_unit(const uint8_t mac[6]);

/* true when the zone has an entry: DEL_LABEL refuses it (DETAIL 0x08). */
bool siot_limits_zone_used(uint16_t zone_id);

/* Erases the table (factory reset). */
esp_err_t siot_limits_erase_all(void);

#define SIOT_LIMITS_NS "siot_limits"

#ifdef __cplusplus
}
#endif
