/* siot_limits_table — the board's sensor-limit table as plain data (protocol
 * §15.1, v3.17). Pure C, no IDF header: the board's siot_limits wraps it with a
 * mutex and NVS, test/host checks it (test_limits_board.c).
 *
 * At most SAFR_LIMIT_ZONE_CAP zone entries and SAFR_LIMIT_UNIT_CAP unit
 * entries, one per (SCOPE, REF). Kept in (SCOPE, REF) order — zones first, by
 * id, then units, by MAC — so LIMIT_TABLE pages are stable. REV increments on
 * every change and never on a set that changes nothing. */
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "siot_safr.h"

#ifdef __cplusplus
extern "C" {
#endif

#define SIOT_LIMITS_CAP (SAFR_LIMIT_ZONE_CAP + SAFR_LIMIT_UNIT_CAP)

typedef struct {
    siot_safr_limit_t items[SIOT_LIMITS_CAP];
    size_t   count;
    uint16_t rev;
} siot_limits_table_t;

typedef enum {
    SIOT_LIMITS_OK = 0,      /* created or replaced: REV incremented */
    SIOT_LIMITS_UNCHANGED,   /* the same values were already there: REV kept */
    SIOT_LIMITS_BAD,         /* bad SCOPE / REF, or a value out of range (§15.2) */
    SIOT_LIMITS_FULL,        /* the scope already holds its cap */
    SIOT_LIMITS_NOT_FOUND,   /* del: no such entry */
} siot_limits_res_t;

/* Create or replace the entry of (l->scope, l->ref). */
siot_limits_res_t siot_limits_table_set(siot_limits_table_t *t, const siot_safr_limit_t *l);

/* Delete the entry of (scope, ref). */
siot_limits_res_t siot_limits_table_del(siot_limits_table_t *t, uint8_t scope, const uint8_t ref[SAFR_LIMIT_REF_LEN]);

/* Index of the entry of (scope, ref), -1 when none. */
int siot_limits_table_find(const siot_limits_table_t *t, uint8_t scope, const uint8_t ref[SAFR_LIMIT_REF_LEN]);

/* A unit's effective limits (§15.1): its own entry if it has one (even one
 * with both pairs off), otherwise its zone's entry, otherwise FLAGS 0 and
 * every number 0. `zone_id` = SAFR_LABEL_ID_NONE for a unit with no zone. */
siot_safr_limit_values_t siot_limits_table_effective(const siot_limits_table_t *t, const uint8_t mac[6],
                                                     uint16_t zone_id);

/* true when the zone has an entry (DEL_LABEL refuses it, DETAIL 0x08). */
bool siot_limits_table_zone_used(const siot_limits_table_t *t, uint16_t zone_id);

/* What a unit with these CAPS (§7.11) is sent (§15.4): the flag of a sensor it
 * lacks is cleared, the numbers kept. */
siot_safr_limit_values_t siot_limits_for_caps(siot_safr_limit_values_t v, uint16_t caps);

/* true when CAPS has a sensor a limit applies to (TEMPERATURE or HUMIDITY):
 * only those units are ever sent SET_LIMITS (§15.4). */
bool siot_limits_caps_take_limits(uint16_t caps);

/* The NVS blob: VER u8 ‖ REV u16 ‖ COUNT u8 ‖ LIMIT[COUNT] (14 bytes each, the
 * wire record of §15.2). decode: false (table left empty) on another VER, a
 * wrong length or any record that is not valid. */
#define SIOT_LIMITS_BLOB_VER 1
#define SIOT_LIMITS_BLOB_MAX (4 + SIOT_LIMITS_CAP * SAFR_LIMIT_REC_LEN)
size_t siot_limits_blob_encode(const siot_limits_table_t *t, uint8_t *out);
bool   siot_limits_blob_decode(const uint8_t *blob, size_t len, siot_limits_table_t *t);

#ifdef __cplusplus
}
#endif
