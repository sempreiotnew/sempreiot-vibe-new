/* The board's rule table and action table (protocol §14.3, §14.11, v3.18).
 * Pure C: no IDF header, host-tested (test_rules_board.c). */
#include "siot_rules_table.h"

#include <string.h>

/* ---- rules ------------------------------------------------------------------ */

int siot_rules_table_find(const siot_rules_table_t *t, uint16_t id)
{
    for (size_t i = 0; i < t->count; i++) {
        if (t->items[i].id == id) return (int)i;
    }
    return -1;
}

static bool rule_eq(const siot_safr_rule_t *a, const siot_safr_rule_t *b)
{
    uint8_t pa[SAFR_RULE_LEN], pb[SAFR_RULE_LEN];
    siot_safr_rule_put(pa, a);
    siot_safr_rule_put(pb, b);
    return memcmp(pa, pb, SAFR_RULE_LEN) == 0;
}

siot_rules_res_t siot_rules_table_set(siot_rules_table_t *t, const siot_safr_rule_t *r)
{
    if (!siot_safr_rule_valid(r)) return SIOT_RULES_BAD;
    int i = siot_rules_table_find(t, r->id);
    if (i >= 0) {
        if (rule_eq(&t->items[i], r)) return SIOT_RULES_UNCHANGED;
        t->items[i] = *r;
        t->rev++;
        return SIOT_RULES_OK;
    }
    if (t->count >= SAFR_RULE_CAP) return SIOT_RULES_FULL;
    i = (int)t->count;
    while (i > 0 && t->items[i - 1].id > r->id) {
        t->items[i] = t->items[i - 1];
        i--;
    }
    t->items[i] = *r;
    t->count++;
    t->rev++;
    return SIOT_RULES_OK;
}

siot_rules_res_t siot_rules_table_del(siot_rules_table_t *t, uint16_t id)
{
    const int i = siot_rules_table_find(t, id);
    if (i < 0) return SIOT_RULES_NOT_FOUND;
    for (size_t j = (size_t)i + 1; j < t->count; j++) t->items[j - 1] = t->items[j];
    t->count--;
    memset(&t->items[t->count], 0, sizeof(t->items[0]));
    t->rev++;
    return SIOT_RULES_OK;
}

bool siot_rules_table_zone_used(const siot_rules_table_t *t, uint16_t zone_id)
{
    if (zone_id == SAFR_LABEL_ID_NONE) return false;
    for (size_t i = 0; i < t->count; i++) {
        const siot_safr_rule_t *r = &t->items[i];
        if (siot_safr_selector_zone(&r->cause) == zone_id) return true;
        for (size_t e = 0; e < r->effect_count; e++) {
            if (siot_safr_selector_zone(&r->effects[e]) == zone_id) return true;
        }
    }
    return false;
}

bool siot_rules_table_action_used(const siot_rules_table_t *t, uint16_t action_id)
{
    for (size_t i = 0; i < t->count; i++) {
        if (t->items[i].action_id == action_id) return true;
    }
    return false;
}

size_t siot_rules_blob_encode(const siot_rules_table_t *t, uint8_t *out)
{
    size_t off = 0;
    out[off++] = SIOT_RULES_BLOB_VER;
    out[off++] = (uint8_t)(t->rev >> 8);
    out[off++] = (uint8_t)(t->rev & 0xFF);
    out[off++] = (uint8_t)t->count;
    for (size_t i = 0; i < t->count; i++) {
        siot_safr_rule_put(&out[off], &t->items[i]);
        off += SAFR_RULE_LEN;
    }
    return off;
}

bool siot_rules_blob_decode(const uint8_t *blob, size_t len, siot_rules_table_t *t)
{
    memset(t, 0, sizeof(*t));
    if (len < 4 || blob[0] != SIOT_RULES_BLOB_VER) return false;
    const size_t count = blob[3];
    if (count > SAFR_RULE_CAP || len != 4 + count * SAFR_RULE_LEN) return false;
    for (size_t i = 0; i < count; i++) {
        siot_safr_rule_t r;
        if (!siot_safr_rule_get(&blob[4 + i * SAFR_RULE_LEN], SAFR_RULE_LEN, &r) ||
            siot_rules_table_set(t, &r) != SIOT_RULES_OK) {
            memset(t, 0, sizeof(*t));
            return false; /* invalid or duplicated */
        }
    }
    t->rev = (uint16_t)(((uint16_t)blob[1] << 8) | blob[2]);
    return true;
}

/* ---- actions ---------------------------------------------------------------- */

int siot_actions_table_find(const siot_actions_table_t *t, uint16_t id)
{
    for (size_t i = 0; i < t->count; i++) {
        if (t->items[i].id == id) return (int)i;
    }
    return -1;
}

/* The record as the wire carries it: what the codec refuses, the table refuses. */
static bool action_ok(const siot_safr_action_t *a)
{
    uint8_t p[SAFR_ACTION_MAX_LEN];
    siot_safr_action_t back;
    if (a->name[0] == '\0' || strnlen(a->name, sizeof(a->name)) > SAFR_ACTION_NAME_MAX) return false;
    const size_t n = siot_safr_action_put(p, a);
    return siot_safr_action_get(p, n, &back) == n;
}

static bool action_eq(const siot_safr_action_t *a, const siot_safr_action_t *b)
{
    return a->id == b->id && a->kind == b->kind && a->mode == b->mode && a->duration_s == b->duration_s &&
           strncmp(a->name, b->name, sizeof(a->name)) == 0;
}

siot_rules_res_t siot_actions_table_set(siot_actions_table_t *t, const siot_safr_action_t *a)
{
    if (a->id < SAFR_ACTION_USER_MIN) return SIOT_RULES_BUILT_IN;
    if (!action_ok(a)) return SIOT_RULES_BAD;
    int i = siot_actions_table_find(t, a->id);
    if (i >= 0) {
        if (action_eq(&t->items[i], a)) return SIOT_RULES_UNCHANGED;
        t->items[i] = *a;
        t->rev++;
        return SIOT_RULES_OK;
    }
    if (t->count >= SAFR_ACTION_CAP) return SIOT_RULES_FULL;
    i = (int)t->count;
    while (i > 0 && t->items[i - 1].id > a->id) {
        t->items[i] = t->items[i - 1];
        i--;
    }
    t->items[i] = *a;
    t->count++;
    t->rev++;
    return SIOT_RULES_OK;
}

siot_rules_res_t siot_actions_table_del(siot_actions_table_t *t, uint16_t id)
{
    if (id < SAFR_ACTION_USER_MIN) return SIOT_RULES_BUILT_IN;
    const int i = siot_actions_table_find(t, id);
    if (i < 0) return SIOT_RULES_NOT_FOUND;
    for (size_t j = (size_t)i + 1; j < t->count; j++) t->items[j - 1] = t->items[j];
    t->count--;
    memset(&t->items[t->count], 0, sizeof(t->items[0]));
    t->rev++;
    return SIOT_RULES_OK;
}

bool siot_actions_lookup(const siot_safr_action_t *actions, size_t n, uint16_t id, uint8_t *mode_out,
                         uint16_t *duration_s_out)
{
    uint8_t mode = 0;
    uint16_t duration_s = 0; /* the built-in actions last until the rearme */
    if (id == SAFR_ACTION_EVACUATE) {
        mode = SAFR_SOUND_EVACUATE;
    } else if (id == SAFR_ACTION_ALERT) {
        mode = SAFR_SOUND_ALERT;
    } else {
        if (id < SAFR_ACTION_USER_MIN) return false; /* 3–15: reserved */
        size_t i = 0;
        while (i < n && actions[i].id != id) i++;
        if (i == n) return false;
        mode = actions[i].mode;
        duration_s = actions[i].duration_s;
    }
    if (mode_out) *mode_out = mode;
    if (duration_s_out) *duration_s_out = duration_s;
    return true;
}

bool siot_actions_table_lookup(const siot_actions_table_t *t, uint16_t id, uint8_t *mode_out,
                               uint16_t *duration_s_out)
{
    return siot_actions_lookup(t->items, t->count, id, mode_out, duration_s_out);
}

size_t siot_actions_blob_encode(const siot_actions_table_t *t, uint8_t *out)
{
    size_t off = 0;
    out[off++] = SIOT_ACTIONS_BLOB_VER;
    out[off++] = (uint8_t)(t->rev >> 8);
    out[off++] = (uint8_t)(t->rev & 0xFF);
    out[off++] = (uint8_t)t->count;
    for (size_t i = 0; i < t->count; i++) off += siot_safr_action_put(&out[off], &t->items[i]);
    return off;
}

bool siot_actions_blob_decode(const uint8_t *blob, size_t len, siot_actions_table_t *t)
{
    memset(t, 0, sizeof(*t));
    if (len < 4 || blob[0] != SIOT_ACTIONS_BLOB_VER) return false;
    const size_t count = blob[3];
    size_t off = 4;
    if (count > SAFR_ACTION_CAP) return false;
    for (size_t i = 0; i < count; i++) {
        siot_safr_action_t a;
        const size_t used = siot_safr_action_get(&blob[off], len - off, &a);
        if (used == 0 || siot_actions_table_set(t, &a) != SIOT_RULES_OK) {
            memset(t, 0, sizeof(*t));
            return false; /* invalid, duplicated or a built-in id */
        }
        off += used;
    }
    if (off != len) {
        memset(t, 0, sizeof(*t));
        return false;
    }
    t->rev = (uint16_t)(((uint16_t)blob[1] << 8) | blob[2]);
    return true;
}
