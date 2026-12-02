/* siot_rules_table — the board's rule table and action table as plain data
 * (protocol §14.3, §14.11, v3.18). Pure C, no IDF header: the board's
 * siot_rules wraps them with a mutex and NVS, test/host checks them
 * (test_rules_board.c).
 *
 * Rules: at most SAFR_RULE_CAP, one per RULE_ID, kept in ascending RULE_ID so
 * RULE_TABLE pages are stable. Actions: at most SAFR_ACTION_CAP user actions
 * (ID >= SAFR_ACTION_USER_MIN), ascending ID; the built-in actions 1 and 2 are
 * code and never in the table. Each REV increments on every change and never
 * on a set that changes nothing. */
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "siot_safr.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    siot_safr_rule_t items[SAFR_RULE_CAP];
    size_t   count;
    uint16_t rev;
} siot_rules_table_t;

typedef struct {
    siot_safr_action_t items[SAFR_ACTION_CAP];
    size_t   count;
    uint16_t rev;
} siot_actions_table_t;

typedef enum {
    SIOT_RULES_OK = 0,      /* created or replaced: REV incremented */
    SIOT_RULES_UNCHANGED,   /* the same record was already there: REV kept */
    SIOT_RULES_BAD,         /* a record §14.3 / §14.11 refuses */
    SIOT_RULES_FULL,        /* the table already holds its cap */
    SIOT_RULES_NOT_FOUND,   /* del: no such id */
    SIOT_RULES_BUILT_IN,    /* an action id below SAFR_ACTION_USER_MIN */
} siot_rules_res_t;

/* ---- rules ---- */

/* Create (new RULE_ID) or replace. Whether its zones and its action exist is
 * the caller's to check (DETAIL 0x07). */
siot_rules_res_t siot_rules_table_set(siot_rules_table_t *t, const siot_safr_rule_t *r);
siot_rules_res_t siot_rules_table_del(siot_rules_table_t *t, uint16_t id);
/* Index of the rule, -1 when none. */
int siot_rules_table_find(const siot_rules_table_t *t, uint16_t id);

/* true when a rule's cause or one of its outputs names the zone: DEL_LABEL
 * refuses it (DETAIL 0x08). */
bool siot_rules_table_zone_used(const siot_rules_table_t *t, uint16_t zone_id);
/* true when a rule names the action: DEL_ACTION refuses it (DETAIL 0x08). */
bool siot_rules_table_action_used(const siot_rules_table_t *t, uint16_t action_id);

/* The NVS blob: VER u8 ‖ REV u16 ‖ COUNT u8 ‖ RULE[COUNT] (68 bytes each, the
 * wire record of §14.3). decode: false (table left empty) on another VER, a
 * wrong length or any record that is not valid. */
#define SIOT_RULES_BLOB_VER 1
#define SIOT_RULES_BLOB_MAX (4 + SAFR_RULE_CAP * SAFR_RULE_LEN)
size_t siot_rules_blob_encode(const siot_rules_table_t *t, uint8_t *out);
bool   siot_rules_blob_decode(const uint8_t *blob, size_t len, siot_rules_table_t *t);

/* ---- actions ---- */

siot_rules_res_t siot_actions_table_set(siot_actions_table_t *t, const siot_safr_action_t *a);
siot_rules_res_t siot_actions_table_del(siot_actions_table_t *t, uint16_t id);
int siot_actions_table_find(const siot_actions_table_t *t, uint16_t id);

/* What an action does (§14.11): the built-in ones (1 evacuate, 2 alert, both
 * until the rearme) and the user's. false when there is no such action.
 * `mode_out` / `duration_s_out` may be NULL. */
bool siot_actions_table_lookup(const siot_actions_table_t *t, uint16_t id, uint8_t *mode_out,
                               uint16_t *duration_s_out);
/* The same over a plain copy of the user actions (a snapshot). */
bool siot_actions_lookup(const siot_safr_action_t *actions, size_t n, uint16_t id, uint8_t *mode_out,
                         uint16_t *duration_s_out);

/* The NVS blob: VER u8 ‖ REV u16 ‖ COUNT u8 ‖ ACTION[COUNT] (7 + n bytes each,
 * the wire record of §14.11). */
#define SIOT_ACTIONS_BLOB_VER 1
#define SIOT_ACTIONS_BLOB_MAX (4 + SAFR_ACTION_CAP * SAFR_ACTION_MAX_LEN)
size_t siot_actions_blob_encode(const siot_actions_table_t *t, uint8_t *out);
bool   siot_actions_blob_decode(const uint8_t *blob, size_t len, siot_actions_table_t *t);

#ifdef __cplusplus
}
#endif
