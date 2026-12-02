/* Sensor limits (v3.17, spec §15): the LIMIT record, the LIMIT_TABLE page
 * encoder and the ARGS of SET_LIMIT / DEL_LIMIT / SET_LIMITS. Pure:
 * host-tested (test_limits.c). */
#include <string.h>

#include "siot_safr.h"

#define LT_HDR_LEN   7  /* page, page_count, total u16, rev u16, count */
#define LT_PER_PAGE  ((SAFR_MAX_PAYLOAD - LT_HDR_LEN) / SAFR_LIMIT_REC_LEN) /* 13 */

static void put16(uint8_t *p, uint16_t v)
{
    p[0] = (uint8_t)(v >> 8);
    p[1] = (uint8_t)(v & 0xFF);
}

static uint16_t get16(const uint8_t *p)
{
    return (uint16_t)(((uint16_t)p[0] << 8) | p[1]);
}

bool siot_safr_limit_values_valid(const siot_safr_limit_values_t *v)
{
    if (v->flags & (uint8_t)~(SAFR_LIMIT_F_TEMP | SAFR_LIMIT_F_HUM)) return false;
    if (v->flags & SAFR_LIMIT_F_TEMP) {
        if (v->t_min_x10 < SAFR_LIMIT_T_LO_X10 || v->t_max_x10 > SAFR_LIMIT_T_HI_X10) return false;
        if ((int32_t)v->t_min_x10 > (int32_t)v->t_max_x10 - SAFR_LIMIT_T_GAP_X10) return false;
    }
    if (v->flags & SAFR_LIMIT_F_HUM) {
        if (v->h_min < SAFR_LIMIT_H_LO || v->h_max > SAFR_LIMIT_H_HI) return false;
        if ((int32_t)v->h_min > (int32_t)v->h_max - SAFR_LIMIT_H_GAP) return false;
    }
    return true;
}

void siot_safr_limit_zone_ref(uint8_t ref[SAFR_LIMIT_REF_LEN], uint16_t zone_id)
{
    memset(ref, 0, SAFR_LIMIT_REF_LEN);
    put16(ref, zone_id);
}

uint16_t siot_safr_limit_ref_zone(const uint8_t ref[SAFR_LIMIT_REF_LEN])
{
    for (size_t i = 2; i < SAFR_LIMIT_REF_LEN; i++) {
        if (ref[i] != 0) return 0;
    }
    return get16(ref);
}

static bool scope_ref_ok(uint8_t scope, const uint8_t ref[SAFR_LIMIT_REF_LEN])
{
    if (scope == SAFR_LIMIT_SCOPE_ZONE) return siot_safr_limit_ref_zone(ref) != SAFR_LABEL_ID_NONE;
    return scope == SAFR_LIMIT_SCOPE_UNIT;
}

void siot_safr_limit_put(uint8_t *p, const siot_safr_limit_t *l)
{
    p[0] = l->scope;
    memcpy(&p[1], l->ref, SAFR_LIMIT_REF_LEN);
    p[7] = l->v.flags;
    put16(&p[8], (uint16_t)l->v.t_min_x10);
    put16(&p[10], (uint16_t)l->v.t_max_x10);
    p[12] = l->v.h_min;
    p[13] = l->v.h_max;
}

bool siot_safr_limit_get(const uint8_t *p, size_t len, siot_safr_limit_t *l)
{
    if (len < SAFR_LIMIT_REC_LEN) return false;
    l->scope = p[0];
    memcpy(l->ref, &p[1], SAFR_LIMIT_REF_LEN);
    l->v.flags = p[7];
    l->v.t_min_x10 = (int16_t)get16(&p[8]);
    l->v.t_max_x10 = (int16_t)get16(&p[10]);
    l->v.h_min = p[12];
    l->v.h_max = p[13];
    return scope_ref_ok(l->scope, l->ref) && siot_safr_limit_values_valid(&l->v);
}

bool siot_safr_set_limit_decode(const uint8_t *a, size_t alen, siot_safr_limit_t *l)
{
    return alen == SAFR_LIMIT_REC_LEN && siot_safr_limit_get(a, alen, l);
}

bool siot_safr_del_limit_decode(const uint8_t *a, size_t alen, uint8_t *scope,
                                uint8_t ref[SAFR_LIMIT_REF_LEN])
{
    if (alen != 1 + SAFR_LIMIT_REF_LEN) return false;
    *scope = a[0];
    memcpy(ref, &a[1], SAFR_LIMIT_REF_LEN);
    return scope_ref_ok(*scope, ref);
}

size_t siot_safr_limit_table_encode(uint8_t *out, uint16_t rev, const siot_safr_limit_t *limits,
                                    size_t n, uint8_t page, uint8_t *page_count_out)
{
    const size_t pages_sz = n == 0 ? 1 : (n + LT_PER_PAGE - 1) / LT_PER_PAGE;
    const uint8_t pages = (uint8_t)(pages_sz > 255 ? 255 : pages_sz);
    if (page_count_out) *page_count_out = pages;
    if (page == 0 || page > pages) return 0;

    const size_t first = (size_t)(page - 1) * LT_PER_PAGE;
    const size_t end = first + LT_PER_PAGE < n ? first + LT_PER_PAGE : n;
    size_t off = 0;
    out[off++] = page;
    out[off++] = pages;
    put16(&out[off], (uint16_t)n);
    off += 2;
    put16(&out[off], rev);
    off += 2;
    out[off++] = (uint8_t)(end - first);
    for (size_t i = first; i < end; i++) {
        siot_safr_limit_put(&out[off], &limits[i]);
        off += SAFR_LIMIT_REC_LEN;
    }
    return off;
}

void siot_safr_set_limits_encode(uint8_t *a, uint16_t rev, const siot_safr_limit_values_t *v)
{
    put16(&a[0], rev);
    a[2] = v->flags;
    put16(&a[3], (uint16_t)v->t_min_x10);
    put16(&a[5], (uint16_t)v->t_max_x10);
    a[7] = v->h_min;
    a[8] = v->h_max;
}

bool siot_safr_set_limits_decode(const uint8_t *a, size_t alen, uint16_t *rev,
                                 siot_safr_limit_values_t *v)
{
    if (alen != SAFR_SET_LIMITS_LEN) return false;
    *rev = get16(&a[0]);
    v->flags = a[2];
    v->t_min_x10 = (int16_t)get16(&a[3]);
    v->t_max_x10 = (int16_t)get16(&a[5]);
    v->h_min = a[7];
    v->h_max = a[8];
    return siot_safr_limit_values_valid(v);
}
