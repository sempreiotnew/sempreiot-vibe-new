/* The board's sensor-limit table (protocol §15.1, v3.17). Pure C: no IDF
 * header, host-tested (test_limits_board.c). */
#include "siot_limits_table.h"

#include <string.h>

/* (SCOPE, REF) order: zones first (REF starts with the ZONE_ID big-endian),
 * then units by MAC. */
static int key_cmp(uint8_t sa, const uint8_t *ra, uint8_t sb, const uint8_t *rb)
{
    if (sa != sb) return sa < sb ? -1 : 1;
    return memcmp(ra, rb, SAFR_LIMIT_REF_LEN);
}

static bool values_eq(const siot_safr_limit_values_t *a, const siot_safr_limit_values_t *b)
{
    return a->flags == b->flags && a->t_min_x10 == b->t_min_x10 && a->t_max_x10 == b->t_max_x10 &&
           a->h_min == b->h_min && a->h_max == b->h_max;
}

static bool key_ok(uint8_t scope, const uint8_t ref[SAFR_LIMIT_REF_LEN])
{
    if (scope == SAFR_LIMIT_SCOPE_ZONE) return siot_safr_limit_ref_zone(ref) != SAFR_LABEL_ID_NONE;
    return scope == SAFR_LIMIT_SCOPE_UNIT;
}

static size_t count_scope(const siot_limits_table_t *t, uint8_t scope)
{
    size_t n = 0;
    for (size_t i = 0; i < t->count; i++) {
        if (t->items[i].scope == scope) n++;
    }
    return n;
}

int siot_limits_table_find(const siot_limits_table_t *t, uint8_t scope, const uint8_t ref[SAFR_LIMIT_REF_LEN])
{
    for (size_t i = 0; i < t->count; i++) {
        if (key_cmp(t->items[i].scope, t->items[i].ref, scope, ref) == 0) return (int)i;
    }
    return -1;
}

siot_limits_res_t siot_limits_table_set(siot_limits_table_t *t, const siot_safr_limit_t *l)
{
    if (!key_ok(l->scope, l->ref) || !siot_safr_limit_values_valid(&l->v)) return SIOT_LIMITS_BAD;
    int i = siot_limits_table_find(t, l->scope, l->ref);
    if (i >= 0) {
        if (values_eq(&t->items[i].v, &l->v)) return SIOT_LIMITS_UNCHANGED;
        t->items[i].v = l->v;
        t->rev++;
        return SIOT_LIMITS_OK;
    }
    const size_t cap = l->scope == SAFR_LIMIT_SCOPE_ZONE ? SAFR_LIMIT_ZONE_CAP : SAFR_LIMIT_UNIT_CAP;
    if (count_scope(t, l->scope) >= cap || t->count >= SIOT_LIMITS_CAP) return SIOT_LIMITS_FULL;
    i = (int)t->count;
    while (i > 0 && key_cmp(t->items[i - 1].scope, t->items[i - 1].ref, l->scope, l->ref) > 0) {
        t->items[i] = t->items[i - 1];
        i--;
    }
    t->items[i] = *l;
    t->count++;
    t->rev++;
    return SIOT_LIMITS_OK;
}

siot_limits_res_t siot_limits_table_del(siot_limits_table_t *t, uint8_t scope, const uint8_t ref[SAFR_LIMIT_REF_LEN])
{
    const int i = siot_limits_table_find(t, scope, ref);
    if (i < 0) return SIOT_LIMITS_NOT_FOUND;
    for (size_t j = (size_t)i + 1; j < t->count; j++) t->items[j - 1] = t->items[j];
    t->count--;
    memset(&t->items[t->count], 0, sizeof(t->items[0]));
    t->rev++;
    return SIOT_LIMITS_OK;
}

siot_safr_limit_values_t siot_limits_table_effective(const siot_limits_table_t *t, const uint8_t mac[6],
                                                     uint16_t zone_id)
{
    int i = siot_limits_table_find(t, SAFR_LIMIT_SCOPE_UNIT, mac);
    if (i < 0 && zone_id != SAFR_LABEL_ID_NONE) {
        uint8_t ref[SAFR_LIMIT_REF_LEN];
        siot_safr_limit_zone_ref(ref, zone_id);
        i = siot_limits_table_find(t, SAFR_LIMIT_SCOPE_ZONE, ref);
    }
    if (i >= 0) return t->items[i].v;
    const siot_safr_limit_values_t none = {0};
    return none;
}

bool siot_limits_table_zone_used(const siot_limits_table_t *t, uint16_t zone_id)
{
    if (zone_id == SAFR_LABEL_ID_NONE) return false;
    uint8_t ref[SAFR_LIMIT_REF_LEN];
    siot_safr_limit_zone_ref(ref, zone_id);
    /* An entry with both pairs off limits nothing: it does not hold the zone
     * in place (the tablet shows it as "sem limites"; DEL_LABEL drops it). */
    const int i = siot_limits_table_find(t, SAFR_LIMIT_SCOPE_ZONE, ref);
    return i >= 0 && t->items[i].v.flags != 0;
}

siot_safr_limit_values_t siot_limits_for_caps(siot_safr_limit_values_t v, uint16_t caps)
{
    if (!(caps & SAFR_CAP_TEMPERATURE)) v.flags &= (uint8_t)~SAFR_LIMIT_F_TEMP;
    if (!(caps & SAFR_CAP_HUMIDITY)) v.flags &= (uint8_t)~SAFR_LIMIT_F_HUM;
    return v;
}

bool siot_limits_caps_take_limits(uint16_t caps)
{
    return (caps & (SAFR_CAP_TEMPERATURE | SAFR_CAP_HUMIDITY)) != 0;
}

size_t siot_limits_blob_encode(const siot_limits_table_t *t, uint8_t *out)
{
    size_t off = 0;
    out[off++] = SIOT_LIMITS_BLOB_VER;
    out[off++] = (uint8_t)(t->rev >> 8);
    out[off++] = (uint8_t)(t->rev & 0xFF);
    out[off++] = (uint8_t)t->count;
    for (size_t i = 0; i < t->count; i++) {
        siot_safr_limit_put(&out[off], &t->items[i]);
        off += SAFR_LIMIT_REC_LEN;
    }
    return off;
}

bool siot_limits_blob_decode(const uint8_t *blob, size_t len, siot_limits_table_t *t)
{
    memset(t, 0, sizeof(*t));
    if (len < 4 || blob[0] != SIOT_LIMITS_BLOB_VER) return false;
    const size_t count = blob[3];
    if (count > SIOT_LIMITS_CAP || len != 4 + count * SAFR_LIMIT_REC_LEN) return false;
    for (size_t i = 0; i < count; i++) {
        siot_safr_limit_t l;
        if (!siot_safr_limit_get(&blob[4 + i * SAFR_LIMIT_REC_LEN], SAFR_LIMIT_REC_LEN, &l) ||
            siot_limits_table_set(t, &l) != SIOT_LIMITS_OK) {
            memset(t, 0, sizeof(*t));
            return false; /* invalid, duplicated or over a cap */
        }
    }
    t->rev = (uint16_t)(((uint16_t)blob[1] << 8) | blob[2]);
    return true;
}
