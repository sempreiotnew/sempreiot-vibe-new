/* Rules, actions and the sounder (v3.18, spec §14): the SELECTOR, CONDITION
 * and RULE records, the RULE_TABLE and ACTION_TABLE page encoders, RULE_EVENT
 * and the ARGS of SET_RULE / DEL_RULE / SET_ACTION / DEL_ACTION / SOUND. Pure:
 * host-tested (test_rules_codec.c). */
#include <string.h>

#include "siot_safr.h"

#define TABLE_HDR_LEN 7 /* page, page_count, total u16, rev u16, count */

/* RULE offsets (§14.3) */
#define R_ID        0
#define R_FLAGS     2
#define R_EVENT     3
#define R_MASK      4
#define R_CAUSE     5
#define R_ACTION    12
#define R_DURATION  14
#define R_SECONDS   15
#define R_EFF_COUNT 17
#define R_EFFECTS   18
#define R_CND_COUNT 46
#define R_CONDS     47
#define R_LAST      67

static void put16(uint8_t *p, uint16_t v)
{
    p[0] = (uint8_t)(v >> 8);
    p[1] = (uint8_t)(v & 0xFF);
}

static uint16_t get16(const uint8_t *p)
{
    return (uint16_t)(((uint16_t)p[0] << 8) | p[1]);
}

static bool all_zero(const uint8_t *p, size_t n)
{
    for (size_t i = 0; i < n; i++) {
        if (p[i] != 0) return false;
    }
    return true;
}

/* ---- SELECTOR --------------------------------------------------------------- */

void siot_safr_selector_set_zone(siot_safr_selector_t *s, uint16_t zone_id)
{
    memset(s, 0, sizeof(*s));
    s->kind = SAFR_SEL_ZONE;
    put16(s->ref, zone_id);
}

void siot_safr_selector_set_unit(siot_safr_selector_t *s, const uint8_t mac[6])
{
    s->kind = SAFR_SEL_UNIT;
    memcpy(s->ref, mac, 6);
}

void siot_safr_selector_set_any(siot_safr_selector_t *s)
{
    memset(s, 0, sizeof(*s));
    s->kind = SAFR_SEL_ANY;
}

uint16_t siot_safr_selector_zone(const siot_safr_selector_t *s)
{
    if (s->kind != SAFR_SEL_ZONE || !all_zero(&s->ref[2], 4)) return SAFR_LABEL_ID_NONE;
    return get16(s->ref);
}

static bool selector_bytes_ok(const uint8_t *p)
{
    switch (p[0]) {
    case SAFR_SEL_ANY:  return all_zero(&p[1], 6);
    case SAFR_SEL_UNIT: return true;
    case SAFR_SEL_ZONE: return get16(&p[1]) != SAFR_LABEL_ID_NONE && all_zero(&p[3], 4);
    default:            return false;
    }
}

static void selector_get(const uint8_t *p, siot_safr_selector_t *s)
{
    s->kind = p[0];
    memcpy(s->ref, &p[1], 6);
}

static void selector_put(uint8_t *p, const siot_safr_selector_t *s)
{
    p[0] = s->kind;
    memcpy(&p[1], s->ref, 6);
}

/* ---- CONDITION -------------------------------------------------------------- */

static bool cond_bytes_ok(const uint8_t *p)
{
    if (p[0] == SAFR_COND_TIME) {
        const uint16_t from = get16(&p[1]);
        const uint16_t to = get16(&p[3]);
        const uint8_t days = p[5];
        return from <= SAFR_COND_MIN_MAX && to <= SAFR_COND_MIN_MAX && from != to && days != 0 &&
               (days & (uint8_t)~SAFR_COND_DAYS_MASK) == 0 && all_zero(&p[6], 4);
    }
    if (p[0] == SAFR_COND_READING) {
        const uint8_t sensor = p[7] & 0x0F;
        const uint8_t op = p[7] >> 4;
        return (sensor == SAFR_COND_SENSOR_TEMP || sensor == SAFR_COND_SENSOR_HUM) &&
               (op == SAFR_COND_OP_ABOVE || op == SAFR_COND_OP_BELOW);
    }
    return false;
}

static void cond_get(const uint8_t *p, siot_safr_cond_t *c)
{
    memset(c, 0, sizeof(*c));
    c->type = p[0];
    if (c->type == SAFR_COND_TIME) {
        c->from_min = get16(&p[1]);
        c->to_min = get16(&p[3]);
        c->days = p[5];
    } else {
        memcpy(c->mac, &p[1], 6);
        c->sensor = p[7] & 0x0F;
        c->op = p[7] >> 4;
        c->value = (int16_t)get16(&p[8]);
    }
}

static void cond_put(uint8_t *p, const siot_safr_cond_t *c)
{
    memset(p, 0, SAFR_COND_LEN);
    p[0] = c->type;
    if (c->type == SAFR_COND_TIME) {
        put16(&p[1], c->from_min);
        put16(&p[3], c->to_min);
        p[5] = c->days;
    } else {
        memcpy(&p[1], c->mac, 6);
        p[7] = (uint8_t)((c->op << 4) | (c->sensor & 0x0F));
        put16(&p[8], (uint16_t)c->value);
    }
}

/* ---- RULE ------------------------------------------------------------------- */

void siot_safr_rule_put(uint8_t *p, const siot_safr_rule_t *r)
{
    memset(p, 0, SAFR_RULE_LEN);
    put16(&p[R_ID], r->id);
    p[R_FLAGS] = r->flags;
    p[R_EVENT] = r->cause_event;
    p[R_MASK] = r->cause_mask;
    selector_put(&p[R_CAUSE], &r->cause);
    put16(&p[R_ACTION], r->action_id);
    p[R_DURATION] = r->duration;
    put16(&p[R_SECONDS], r->seconds);
    p[R_EFF_COUNT] = r->effect_count;
    for (size_t i = 0; i < r->effect_count && i < SAFR_RULE_EFFECTS_MAX; i++) {
        selector_put(&p[R_EFFECTS + i * SAFR_SELECTOR_LEN], &r->effects[i]);
    }
    p[R_CND_COUNT] = r->cond_count;
    for (size_t i = 0; i < r->cond_count && i < SAFR_RULE_CONDS_MAX; i++) {
        cond_put(&p[R_CONDS + i * SAFR_COND_LEN], &r->conds[i]);
    }
}

/* Every refusal of §14.3, on the 68 bytes. */
static bool rule_bytes_ok(const uint8_t *p)
{
    if (get16(&p[R_ID]) == 0) return false;
    if (p[R_FLAGS] & (uint8_t)~SAFR_RULE_F_ENABLED) return false;
    const uint8_t event = p[R_EVENT];
    if (event != SAFR_CAUSE_FIRE && event != SAFR_CAUSE_LIMIT) return false; /* BUTTON: reserved */
    const uint8_t mask = p[R_MASK];
    if (event == SAFR_CAUSE_LIMIT && (mask == 0 || (mask & (uint8_t)~SAFR_OUT_LIMITS_MASK))) return false;
    if (!selector_bytes_ok(&p[R_CAUSE])) return false;
    const uint8_t duration = p[R_DURATION];
    const uint16_t seconds = get16(&p[R_SECONDS]);
    if (duration > SAFR_DUR_WHILE) return false;
    if (duration == SAFR_DUR_TIMED ? (seconds < 1 || seconds > SAFR_RULE_SECONDS_MAX) : seconds != 0) return false;
    const uint8_t effects = p[R_EFF_COUNT];
    if (effects < 1 || effects > SAFR_RULE_EFFECTS_MAX) return false;
    for (size_t i = 0; i < SAFR_RULE_EFFECTS_MAX; i++) {
        const uint8_t *e = &p[R_EFFECTS + i * SAFR_SELECTOR_LEN];
        if (i < effects ? !selector_bytes_ok(e) : !all_zero(e, SAFR_SELECTOR_LEN)) return false;
    }
    const uint8_t conds = p[R_CND_COUNT];
    if (conds > SAFR_RULE_CONDS_MAX) return false;
    for (size_t i = 0; i < SAFR_RULE_CONDS_MAX; i++) {
        const uint8_t *c = &p[R_CONDS + i * SAFR_COND_LEN];
        if (i < conds ? !cond_bytes_ok(c) : !all_zero(c, SAFR_COND_LEN)) return false;
    }
    if (p[R_LAST] != 0) return false;
    /* Nothing can delay, narrow by time or end a fire evacuation by itself. */
    if (event == SAFR_CAUSE_FIRE && (duration == SAFR_DUR_WHILE || conds != 0 || mask != 0)) return false;
    /* The temporal-3 pattern is reserved to fire. */
    if (event != SAFR_CAUSE_FIRE && get16(&p[R_ACTION]) == SAFR_ACTION_EVACUATE) return false;
    return true;
}

bool siot_safr_rule_get(const uint8_t *p, size_t len, siot_safr_rule_t *r)
{
    if (len < SAFR_RULE_LEN || !rule_bytes_ok(p)) return false;
    memset(r, 0, sizeof(*r));
    r->id = get16(&p[R_ID]);
    r->flags = p[R_FLAGS];
    r->cause_event = p[R_EVENT];
    r->cause_mask = p[R_MASK];
    selector_get(&p[R_CAUSE], &r->cause);
    r->action_id = get16(&p[R_ACTION]);
    r->duration = p[R_DURATION];
    r->seconds = get16(&p[R_SECONDS]);
    r->effect_count = p[R_EFF_COUNT];
    for (size_t i = 0; i < r->effect_count; i++) selector_get(&p[R_EFFECTS + i * SAFR_SELECTOR_LEN], &r->effects[i]);
    r->cond_count = p[R_CND_COUNT];
    for (size_t i = 0; i < r->cond_count; i++) cond_get(&p[R_CONDS + i * SAFR_COND_LEN], &r->conds[i]);
    return true;
}

bool siot_safr_rule_valid(const siot_safr_rule_t *r)
{
    if (r->effect_count > SAFR_RULE_EFFECTS_MAX || r->cond_count > SAFR_RULE_CONDS_MAX) return false;
    for (size_t i = 0; i < r->cond_count; i++) {
        /* what the record cannot carry: cond_put would cut it silently */
        if (r->conds[i].type == SAFR_COND_READING && (r->conds[i].sensor > 0x0F || r->conds[i].op > 0x0F)) return false;
    }
    uint8_t p[SAFR_RULE_LEN];
    siot_safr_rule_put(p, r);
    return rule_bytes_ok(p);
}

bool siot_safr_set_rule_decode(const uint8_t *a, size_t alen, siot_safr_rule_t *r)
{
    return alen == SAFR_RULE_LEN && siot_safr_rule_get(a, alen, r);
}

bool siot_safr_del_rule_decode(const uint8_t *a, size_t alen, uint16_t *id)
{
    if (alen != 2) return false;
    *id = get16(a);
    return *id != 0;
}

static size_t table_header(uint8_t *out, uint8_t page, uint8_t pages, size_t total, uint16_t rev, size_t count)
{
    out[0] = page;
    out[1] = pages;
    put16(&out[2], (uint16_t)total);
    put16(&out[4], rev);
    out[6] = (uint8_t)count;
    return TABLE_HDR_LEN;
}

size_t siot_safr_rule_table_encode(uint8_t *out, uint16_t rev, const siot_safr_rule_t *rules, size_t n,
                                   uint8_t page, uint8_t *page_count_out)
{
    const size_t pages_sz = n == 0 ? 1 : (n + SAFR_RULE_PER_PAGE - 1) / SAFR_RULE_PER_PAGE;
    const uint8_t pages = (uint8_t)(pages_sz > 255 ? 255 : pages_sz);
    if (page_count_out) *page_count_out = pages;
    if (page == 0 || page > pages) return 0;

    const size_t first = (size_t)(page - 1) * SAFR_RULE_PER_PAGE;
    const size_t end = first + SAFR_RULE_PER_PAGE < n ? first + SAFR_RULE_PER_PAGE : n;
    size_t off = table_header(out, page, pages, n, rev, end - first);
    for (size_t i = first; i < end; i++) {
        siot_safr_rule_put(&out[off], &rules[i]);
        off += SAFR_RULE_LEN;
    }
    return off;
}

/* ---- ACTION ----------------------------------------------------------------- */

size_t siot_safr_action_put(uint8_t *p, const siot_safr_action_t *a)
{
    const size_t n = strnlen(a->name, SAFR_ACTION_NAME_MAX);
    put16(&p[0], a->id);
    p[2] = a->kind;
    p[3] = a->mode;
    put16(&p[4], a->duration_s);
    p[6] = (uint8_t)n;
    memcpy(&p[SAFR_ACTION_HDR_LEN], a->name, n);
    return SAFR_ACTION_HDR_LEN + n;
}

size_t siot_safr_action_get(const uint8_t *p, size_t len, siot_safr_action_t *a)
{
    if (len < SAFR_ACTION_HDR_LEN) return 0;
    const size_t n = p[6];
    if (n < 1 || n > SAFR_ACTION_NAME_MAX || len < SAFR_ACTION_HDR_LEN + n) return 0;
    memset(a, 0, sizeof(*a));
    a->id = get16(&p[0]);
    a->kind = p[2];
    a->mode = p[3];
    a->duration_s = get16(&p[4]);
    if (a->kind != SAFR_ACTION_KIND_SOUNDER) return 0; /* 2 relay: reserved */
    if (a->mode != SAFR_SOUND_ALERT && a->mode != SAFR_SOUND_CHIRP) return 0;
    if (a->duration_s > SAFR_RULE_SECONDS_MAX) return 0;
    if (memchr(&p[SAFR_ACTION_HDR_LEN], 0, n) != NULL) return 0;
    memcpy(a->name, &p[SAFR_ACTION_HDR_LEN], n);
    return SAFR_ACTION_HDR_LEN + n;
}

bool siot_safr_set_action_decode(const uint8_t *a, size_t alen, siot_safr_action_t *act)
{
    const size_t used = siot_safr_action_get(a, alen, act);
    return used != 0 && used == alen;
}

bool siot_safr_del_action_decode(const uint8_t *a, size_t alen, uint16_t *id)
{
    if (alen != 2) return false;
    *id = get16(a);
    return true;
}

size_t siot_safr_action_table_encode(uint8_t *out, uint16_t rev, const siot_safr_action_t *actions, size_t n,
                                     uint8_t page, uint8_t *page_count_out)
{
    /* 7 + 4 × 39 = 163 ≤ SAFR_MAX_PAYLOAD: four always fit. */
    const size_t pages_sz = n == 0 ? 1 : (n + SAFR_ACTION_PER_PAGE - 1) / SAFR_ACTION_PER_PAGE;
    const uint8_t pages = (uint8_t)(pages_sz > 255 ? 255 : pages_sz);
    if (page_count_out) *page_count_out = pages;
    if (page == 0 || page > pages) return 0;

    const size_t first = (size_t)(page - 1) * SAFR_ACTION_PER_PAGE;
    const size_t end = first + SAFR_ACTION_PER_PAGE < n ? first + SAFR_ACTION_PER_PAGE : n;
    size_t off = table_header(out, page, pages, n, rev, end - first);
    for (size_t i = first; i < end; i++) off += siot_safr_action_put(&out[off], &actions[i]);
    return off;
}

/* ---- RULE_EVENT ------------------------------------------------------------- */

size_t siot_safr_rule_event_encode(uint8_t *out, const siot_safr_rule_event_t *ev)
{
    const uint8_t count = ev->count > SAFR_RULE_EVT_MACS_MAX ? SAFR_RULE_EVT_MACS_MAX : ev->count;
    put16(&out[0], ev->rule_id);
    out[2] = ev->what;
    memcpy(&out[3], ev->cause_mac, 6);
    out[9] = ev->event_code;
    put16(&out[10], ev->action_id);
    out[12] = ev->mode;
    put16(&out[13], ev->t);
    out[15] = count;
    for (size_t i = 0; i < count; i++) memcpy(&out[SAFR_RULE_EVT_HDR_LEN + 6 * i], ev->macs[i], 6);
    return SAFR_RULE_EVT_HDR_LEN + 6u * count;
}

bool siot_safr_rule_event_decode(const uint8_t *p, size_t len, siot_safr_rule_event_t *ev)
{
    if (len < SAFR_RULE_EVT_HDR_LEN) return false;
    const uint8_t count = p[15];
    if (count > SAFR_RULE_EVT_MACS_MAX || len < SAFR_RULE_EVT_HDR_LEN + 6u * count) return false;
    memset(ev, 0, sizeof(*ev));
    ev->rule_id = get16(&p[0]);
    ev->what = p[2];
    memcpy(ev->cause_mac, &p[3], 6);
    ev->event_code = p[9];
    ev->action_id = get16(&p[10]);
    ev->mode = p[12];
    ev->t = get16(&p[13]);
    ev->count = count;
    for (size_t i = 0; i < count; i++) memcpy(ev->macs[i], &p[SAFR_RULE_EVT_HDR_LEN + 6 * i], 6);
    return true;
}

/* ---- SOUND ------------------------------------------------------------------ */

void siot_safr_sound_encode(uint8_t a[SAFR_SOUND_LEN], uint8_t mode, uint16_t duration_s)
{
    a[0] = mode;
    put16(&a[1], duration_s);
}

bool siot_safr_sound_decode(const uint8_t *a, size_t alen, uint8_t *mode, uint16_t *duration_s)
{
    if (alen != SAFR_SOUND_LEN) return false;
    *mode = a[0];
    *duration_s = get16(&a[1]);
    return *mode <= SAFR_SOUND_CHIRP;
}
