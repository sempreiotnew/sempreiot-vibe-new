/* siot_rules — the board's rule table and action table (protocol §14, v3.18).
 * Board only. REV u16 of each table incremented and persisted on every change;
 * the tablet keeps a copy from RULE_TABLE / ACTION_TABLE and the engine in
 * siot_coordinator reads a snapshot on every event.
 *
 * Persisted in NVS namespace "siot_rules", keys "rules" and "actions", the
 * blobs of siot_rules_table.h. A blob of another VER is dropped on load (no
 * migration; the tablet sends the table again). A change that cannot be written
 * (the partition is full: ESP_ERR_NO_MEM) is not kept in RAM either.
 * Thread-safe (internal mutex). */
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "esp_err.h"

#include "siot_rules_table.h"
#include "siot_safr.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Loads both tables. Call once after nvs_flash_init(). */
esp_err_t siot_rules_init(void);

/* Create or replace one rule. ESP_ERR_INVALID_ARG on a record §14.3 refuses,
 * ESP_ERR_NO_MEM when the table holds its cap. `changed_out` (may be NULL) =
 * false when the same record was already there (REV kept, nothing written).
 * The caller checks the zones and the action exist. */
esp_err_t siot_rules_set(const siot_safr_rule_t *r, bool *changed_out);
/* ESP_ERR_NOT_FOUND when there is no such rule. */
esp_err_t siot_rules_del(uint16_t id);
/* Copies up to `max` rules, ascending RULE_ID; `*rev_out` (may be NULL) = the
 * table's REV. Returns the count. */
size_t siot_rules_snapshot(siot_safr_rule_t *out, size_t max, uint16_t *rev_out);
/* true when a rule names the zone / the action (DETAIL 0x08). */
bool siot_rules_zone_used(uint16_t zone_id);
bool siot_rules_action_used(uint16_t action_id);

/* Create or replace one user action. ESP_ERR_NOT_ALLOWED for an id below
 * SAFR_ACTION_USER_MIN (the built-in actions), ESP_ERR_INVALID_ARG on a bad
 * record, ESP_ERR_NO_MEM when the table holds its cap. */
esp_err_t siot_actions_set(const siot_safr_action_t *a, bool *changed_out);
/* ESP_ERR_NOT_ALLOWED a built-in id; ESP_ERR_NOT_FOUND unknown. The caller
 * checks no rule names it. */
esp_err_t siot_actions_del(uint16_t id);
size_t siot_actions_snapshot(siot_safr_action_t *out, size_t max, uint16_t *rev_out);
/* true for the built-in actions and every user action in the table. */
bool siot_actions_exists(uint16_t id);

/* Erases both tables (factory reset). */
esp_err_t siot_rules_erase_all(void);

#define SIOT_RULES_NS "siot_rules"

#ifdef __cplusplus
}
#endif
