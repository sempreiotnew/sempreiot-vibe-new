/* The board's cause-and-effect engine (protocol §14.6, §14.10, §14.12, v3.18).
 * Pure C: no IDF header, host-tested (test_rules_engine.c). The rules of the
 * text, in the order of the text, are marked where they are applied. */
#include "coord_fx.h"

#include <string.h>

#include "siot_rules_table.h"

#define FX_S_READING 0x01 /* temp_x10 / humidity / reading_ms hold a HEARTBEAT */
#define FX_S_BOOT    0x02 /* boot_ctr is known */
#define FX_S_TX_WAIT 0x04 /* tx_* is a SOUND not ACKed yet */
#define FX_S_FIRE    0x08 /* fire_seq is known */
#define FX_S_ALARM   0x10 /* a FIRE cause now: it raised an ALARM and no RESET for it passed since */
#define FX_S_RECHECK 0x20 /* a RESET rearmed it: judged again at recheck_ms */

#define RENEW_MS ((int64_t)SAFR_LEASE_RENEW_S * 1000)

static bool mac_eq(const uint8_t a[6], const uint8_t b[6]) { return memcmp(a, b, 6) == 0; }

static bool mac_is_bcast(const uint8_t m[6])
{
    for (int i = 0; i < 6; i++) {
        if (m[i] != 0xFF) return false;
    }
    return true;
}

static uint16_t get16(const uint8_t *p) { return (uint16_t)(((uint16_t)p[0] << 8) | p[1]); }

void coord_fx_init(coord_fx_t *fx, const coord_fx_io_t *io)
{
    memset(fx, 0, sizeof(*fx));
    fx->io = *io;
}

bool coord_fx_has_sounder(uint16_t caps, uint16_t product)
{
    if (caps != 0) return (caps & SAFR_CAP_SOUNDER) != 0;
    return product == 0x0201 || product == 0x02FF; /* states no CAPS: the siren, the bench devkit */
}

/* ---- slots ------------------------------------------------------------------ */

static coord_fx_slot_t *slot_find(coord_fx_t *fx, const uint8_t mac[6])
{
    for (size_t i = 0; i < COORD_FX_UNITS_MAX; i++) {
        if (fx->slots[i].used && mac_eq(fx->slots[i].mac, mac)) return &fx->slots[i];
    }
    return NULL;
}

static size_t slot_holders(const coord_fx_t *fx, size_t slot)
{
    size_t n = 0;
    for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
        if (fx->holders[i].used && fx->holders[i].effect == slot) n++;
    }
    return n;
}

/* The slot of `mac`, made when there is none. A full table gives up the slot
 * that holds nothing and was heard longest ago; NULL when every slot is busy. */
static coord_fx_slot_t *slot_get(coord_fx_t *fx, const uint8_t mac[6])
{
    coord_fx_slot_t *s = slot_find(fx, mac);
    if (s) return s;
    coord_fx_slot_t *victim = NULL;
    for (size_t i = 0; i < COORD_FX_UNITS_MAX; i++) {
        coord_fx_slot_t *c = &fx->slots[i];
        if (!c->used) {
            victim = c;
            break;
        }
        if (c->forever_mode || c->lease_next_ms != 0 || (c->flags & (FX_S_TX_WAIT | FX_S_ALARM | FX_S_RECHECK)) || c->warn != 0 ||
            slot_holders(fx, i) != 0) continue;
        if (victim == NULL || c->reading_ms < victim->reading_ms) victim = c;
    }
    if (victim == NULL) return NULL;
    memset(victim, 0, sizeof(*victim));
    victim->used = 1;
    memcpy(victim->mac, mac, 6);
    return victim;
}

/* ---- SOUND out (§14.6 item 4) ----------------------------------------------- */

static void sound_now(coord_fx_t *fx, coord_fx_slot_t *s, uint8_t mode, uint16_t t, int64_t now_ms)
{
    s->tx_id = fx->io.sound(fx->io.ctx, s->mac, mode, t, 0);
    s->tx_mode = mode;
    s->tx_t = t;
    s->tx_resends = 0;
    s->tx_next_ms = now_ms + COORD_FX_RESEND_MS;
    s->flags |= FX_S_TX_WAIT;
    if (mode != SAFR_SOUND_OFF && t == 0) {
        s->forever_mode = mode; /* until a SILENCE / RESET for it passes through the board */
        s->silent_beats = 0;
    }
}

/* §14.10 item 5: a unit the board drives until the rearme takes nothing that
 * could end or lessen it — no stop, no lease, no timed sound; and an
 * evacuation gives way to nothing but an evacuation. Returns false when
 * nothing was sent. */
static bool deliver(coord_fx_t *fx, coord_fx_slot_t *s, uint8_t mode, uint16_t t, int64_t now_ms)
{
    if (s->forever_mode != 0) {
        if (mode == SAFR_SOUND_OFF || t != 0) return false;
        if (s->forever_mode == SAFR_SOUND_EVACUATE && mode != SAFR_SOUND_EVACUATE) return false;
    }
    sound_now(fx, s, mode, t, now_ms);
    return true;
}

/* ---- holders (§14.10 item 4) ------------------------------------------------ */

/* The mode an effect unit's lease carries: its holder with the lowest RULE_ID
 * (ending ones included when `with_ending`). 0 = nobody holds it. */
static uint8_t lease_mode(const coord_fx_t *fx, size_t slot, bool with_ending)
{
    const coord_fx_holder_t *best = NULL;
    for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
        const coord_fx_holder_t *h = &fx->holders[i];
        if (h->effect != slot || h->used == 0 || (h->used == 2 && !with_ending)) continue;
        if (best == NULL || h->rule_id < best->rule_id) best = h;
    }
    return best ? best->mode : 0;
}

static void holder_add(coord_fx_t *fx, size_t slot, uint16_t rule_id, uint16_t action_id, const uint8_t cause[6],
                       uint8_t bit, uint8_t mode)
{
    coord_fx_holder_t *free_h = NULL;
    for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
        coord_fx_holder_t *h = &fx->holders[i];
        if (!h->used) {
            if (free_h == NULL) free_h = h;
            continue;
        }
        if (h->effect == slot && h->rule_id == rule_id && mac_eq(h->cause, cause)) {
            h->bits |= (uint8_t)(1u << bit); /* another warning of the same unit under the same rule */
            h->miss &= (uint8_t)~(3u << (2 * bit));
            h->mode = mode;
            h->action_id = action_id;
            return;
        }
    }
    if (free_h == NULL) return; /* not held: the lease just sent runs out by itself */
    memset(free_h, 0, sizeof(*free_h));
    free_h->used = 1;
    free_h->bits = (uint8_t)(1u << bit);
    free_h->mode = mode;
    free_h->rule_id = rule_id;
    free_h->action_id = action_id;
    free_h->effect = (uint16_t)slot;
    memcpy(free_h->cause, cause, 6);
    fx->n_holders++;
}

/* Marks ending the holders of `cause` whose warnings in `mask` are all the
 * ones they had. `code` = the EVENT_CODE to report, 0 = the holder's lowest
 * warning. */
static void holders_clear_bits(coord_fx_t *fx, const uint8_t cause[6], uint8_t mask, uint8_t code)
{
    for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
        coord_fx_holder_t *h = &fx->holders[i];
        if (h->used != 1 || !mac_eq(h->cause, cause) || (h->bits & mask) == 0) continue;
        uint8_t lowest = 0;
        while (lowest < 3 && !(h->bits & (1u << lowest))) lowest++;
        h->bits &= (uint8_t)~mask;
        if (h->bits == 0) {
            h->used = 2;
            h->end_code = code ? code : (uint8_t)(SAFR_EC_TEMP_HIGH + lowest);
        }
    }
}

/* Every holder marked ending goes: one RULE_EVENT "ended" per (rule, cause)
 * when `report`, then each output is looked at once — nobody holds it any
 * more: the stop, at once (§14.10 item 6); somebody still does, with another
 * mode: that lease, now. Never to a unit driven until the rearme (item 5). */
static void holders_finish(coord_fx_t *fx, bool report, int64_t now_ms)
{
    if (report) {
        for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
            coord_fx_holder_t *h = &fx->holders[i];
            if (h->used != 2 || h->miss == 0xFF) continue;
            siot_safr_rule_event_t ev = {
                .rule_id = h->rule_id, .what = SAFR_RULE_EVT_ENDED, .event_code = h->end_code, .action_id = h->action_id,
            };
            memcpy(ev.cause_mac, h->cause, 6);
            for (size_t j = i; j < COORD_FX_HOLDERS_MAX; j++) { /* the outputs this (rule, cause) lets go */
                coord_fx_holder_t *o = &fx->holders[j];
                if (o->used != 2 || o->miss == 0xFF || o->rule_id != h->rule_id || !mac_eq(o->cause, h->cause)) continue;
                if (ev.count < SAFR_RULE_EVT_MACS_MAX) memcpy(ev.macs[ev.count++], fx->slots[o->effect].mac, 6);
                if (j != i) o->miss = 0xFF; /* reported */
            }
            h->miss = 0xFF;
            fx->io.report(fx->io.ctx, &ev);
        }
    }
    for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
        if (fx->holders[i].used != 2) continue;
        const size_t slot = fx->holders[i].effect;
        const uint8_t before = lease_mode(fx, slot, true);
        for (size_t j = i; j < COORD_FX_HOLDERS_MAX; j++) {
            if (fx->holders[j].used == 2 && fx->holders[j].effect == slot) {
                fx->holders[j].used = 0;
                fx->n_holders--;
            }
        }
        const uint8_t after = lease_mode(fx, slot, false);
        coord_fx_slot_t *s = &fx->slots[slot];
        if (after == 0) {
            s->lease_next_ms = 0;
            deliver(fx, s, SAFR_SOUND_OFF, 0, now_ms);
        } else if (after != before && deliver(fx, s, after, SAFR_LEASE_S, now_ms)) {
            s->lease_next_ms = now_ms + RENEW_MS;
        }
    }
}

/* ---- conditions (§14.6 item 2) ---------------------------------------------- */

void coord_fx_time_sync(coord_fx_t *fx, uint32_t epoch, int8_t tz_qh, int64_t now_ms)
{
    fx->has_time = true;
    fx->epoch = epoch;
    fx->tz_qh = tz_qh;
    fx->time_ref_ms = now_ms;
}

static const coord_fx_slot_t *slot_find_c(const coord_fx_t *fx, const uint8_t mac[6])
{
    for (size_t i = 0; i < COORD_FX_UNITS_MAX; i++) {
        if (fx->slots[i].used && mac_eq(fx->slots[i].mac, mac)) return &fx->slots[i];
    }
    return NULL;
}

bool coord_fx_cond_holds(const coord_fx_t *fx, const siot_safr_cond_t *c, int64_t now_ms)
{
    if (c->type == SAFR_COND_TIME) {
        if (!fx->has_time) return false; /* no TIME_SYNC since the board started */
        const int64_t local = (int64_t)fx->epoch + (now_ms - fx->time_ref_ms) / 1000 + (int64_t)fx->tz_qh * 900;
        if (local < 0) return false;
        const uint16_t minute = (uint16_t)((local % 86400) / 60);
        const unsigned day = (unsigned)((local / 86400 + 3) % 7); /* 1970-01-01 was a Thursday; 0 = Monday */
        if (!(c->days & (1u << day))) return false;               /* the day the event happens */
        if (c->from_min < c->to_min) return minute >= c->from_min && minute < c->to_min;
        return minute >= c->from_min || minute < c->to_min;       /* crosses midnight */
    }
    if (c->type == SAFR_COND_READING) {
        const coord_fx_slot_t *s = slot_find_c(fx, c->mac);
        if (s == NULL || !(s->flags & FX_S_READING) || now_ms - s->reading_ms > COORD_FX_READING_MS) return false;
        int32_t v;
        if (c->sensor == SAFR_COND_SENSOR_TEMP) {
            if (s->temp_x10 == (int16_t)SAFR_NA_I16) return false;
            v = s->temp_x10;
        } else if (c->sensor == SAFR_COND_SENSOR_HUM) {
            if (s->humidity == SAFR_NA_U8) return false;
            v = s->humidity;
        } else {
            return false;
        }
        if (c->op == SAFR_COND_OP_ABOVE) return v > c->value;
        if (c->op == SAFR_COND_OP_BELOW) return v < c->value;
    }
    return false;
}

/* ---- what the board hears ---------------------------------------------------- */

/* A new BOOT_CTR of a mains unit: it restarted. What it was causing has ended
 * (§14.10: a restarted unit judges its limits from nothing). As an output it
 * came back silent (§14.13): what the board was driving until the rearme is
 * sent again — "its next start brings it back" must not wait for another
 * alarm in the middle of an evacuation; a lease comes back at its renewal. A
 * battery unit's every wake is a boot (§12.2): its counter says nothing. */
static void note_boot(coord_fx_t *fx, coord_fx_slot_t *s, bool mains, uint16_t boot_ctr, int64_t now_ms)
{
    if (!mains) return;
    if ((s->flags & FX_S_BOOT) && s->boot_ctr != boot_ctr) {
        if (s->forever_mode != 0) sound_now(fx, s, s->forever_mode, 0, now_ms);
        holders_clear_bits(fx, s->mac, SAFR_OUT_LIMITS_MASK, 0);
        holders_finish(fx, true, now_ms);
    }
    s->boot_ctr = boot_ctr;
    s->flags |= FX_S_BOOT;
}

void coord_fx_heartbeat(coord_fx_t *fx, const uint8_t src[6], bool mains, uint16_t boot_ctr, int16_t temp_x10,
                        uint8_t humidity, bool has_out, uint8_t out_state, int64_t now_ms)
{
    coord_fx_slot_t *s = slot_get(fx, src);
    if (s == NULL) return;
    s->temp_x10 = temp_x10;
    s->humidity = humidity;
    s->reading_ms = now_ms;
    s->flags |= FX_S_READING;
    note_boot(fx, s, mains, boot_ctr, now_ms);
    if (!has_out) return; /* a 24-byte heartbeat says nothing about either half (§7.3) */
    s->warn = out_state & SAFR_OUT_LIMITS_MASK; /* the unit's own word: what a rearme judges again (item 10) */

    /* As a cause (§14.10 item 7): a warning its heartbeat no longer shows, twice
     * in a row, has ended — the OK event was lost. */
    bool ended = false;
    for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
        coord_fx_holder_t *h = &fx->holders[i];
        if (h->used != 1 || !mac_eq(h->cause, src)) continue;
        for (uint8_t bit = 0; bit < 4; bit++) {
            if (!(h->bits & (1u << bit))) continue;
            const uint8_t shift = (uint8_t)(2 * bit);
            if (out_state & (1u << bit)) {
                h->miss &= (uint8_t)~(3u << shift);
                continue;
            }
            const uint8_t n = (uint8_t)(((h->miss >> shift) & 3u) + 1);
            h->miss = (uint8_t)((h->miss & ~(3u << shift)) | (uint8_t)(n << shift));
            if (n < COORD_FX_END_BEATS) continue;
            h->bits &= (uint8_t)~(1u << bit);
            if (h->bits == 0) {
                h->used = 2;
                h->end_code = (uint8_t)(SAFR_EC_TEMP_HIGH + bit);
                ended = true;
            }
        }
    }
    if (ended) {
        for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
            if (fx->holders[i].used == 2) fx->holders[i].miss = 0; /* not "reported" yet */
        }
        holders_finish(fx, true, now_ms);
    }

    /* As an output, the unit's own word. The board believes it sounds until
     * the rearme and the unit says "silent" twice in a row after its ACK: the
     * board is not driving it (somebody stopped it, or it never took the
     * command). The other way round — it says it is evacuating and the board
     * has no record of it (the board restarted in the middle of an alarm):
     * taken as driven, so that nothing of the board's can stop or lessen an
     * evacuation it has forgotten (§14.10 item 5); a timed one clears itself
     * the same way once it is over. */
    if (!(s->flags & FX_S_TX_WAIT)) {
        const uint8_t playing = (uint8_t)((out_state & SAFR_OUT_SOUND_MASK) >> SAFR_OUT_SOUND_SHIFT);
        if (s->forever_mode != 0) {
            if (playing == SAFR_SOUND_OFF) {
                if (++s->silent_beats >= COORD_FX_END_BEATS) s->forever_mode = 0;
            } else {
                s->silent_beats = 0;
            }
        } else if (playing == SAFR_SOUND_EVACUATE) {
            s->forever_mode = SAFR_SOUND_EVACUATE;
            s->silent_beats = 0;
        }
    }
}

void coord_fx_ack(coord_fx_t *fx, const uint8_t src[6], uint16_t acked_msg_id, uint8_t status)
{
    coord_fx_slot_t *s = slot_find(fx, src);
    if (s == NULL || !(s->flags & FX_S_TX_WAIT) || s->tx_id != acked_msg_id) return;
    s->flags &= (uint8_t)~FX_S_TX_WAIT;
    s->silent_beats = 0;
    if ((status & 0x03) != SAFR_ACK_OK && s->tx_mode != SAFR_SOUND_OFF && s->tx_t == 0) {
        s->forever_mode = 0; /* refused (no sounder on this unit): the board drives nothing there */
    }
}

static void slot_let_go(coord_fx_t *fx, size_t slot)
{
    for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
        if (fx->holders[i].used && fx->holders[i].effect == slot) {
            fx->holders[i].used = 0;
            fx->n_holders--;
        }
    }
    coord_fx_slot_t *s = &fx->slots[slot];
    s->lease_next_ms = 0;
    s->forever_mode = 0;
    s->flags &= (uint8_t)~FX_S_TX_WAIT;
}

void coord_fx_quiet(coord_fx_t *fx, const uint8_t dst[6])
{
    const bool all = mac_is_bcast(dst);
    for (size_t i = 0; i < COORD_FX_UNITS_MAX; i++) {
        if (fx->slots[i].used && (all || mac_eq(fx->slots[i].mac, dst))) slot_let_go(fx, i);
    }
}

void coord_fx_rearm(coord_fx_t *fx, const uint8_t dst[6], int64_t now_ms)
{
    const bool all = mac_is_bcast(dst);
    if (!all) (void)slot_get(fx, dst); /* a siren the board has not heard yet is judged again too */
    for (size_t i = 0; i < COORD_FX_UNITS_MAX; i++) {
        coord_fx_slot_t *s = &fx->slots[i];
        if (!s->used || !(all || mac_eq(s->mac, dst))) continue;
        slot_let_go(fx, i);
        s->flags &= (uint8_t)~FX_S_ALARM; /* rearmed: no longer a fire cause (a new ALARM of its own makes it one again) */
        s->flags |= FX_S_RECHECK;
    }
    /* After the last RESET of a burst (Rearmar tudo is one RESET per unit): the
     * causes are rearmed before their sirens are judged, whatever the order. */
    fx->recheck_ms = now_ms + COORD_FX_RECHECK_MS;
}

void coord_fx_rule_changed(coord_fx_t *fx, uint16_t rule_id, int64_t now_ms)
{
    bool any = false;
    for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
        if (fx->holders[i].used == 1 && fx->holders[i].rule_id == rule_id) {
            fx->holders[i].used = 2;
            any = true;
        }
    }
    if (any) holders_finish(fx, false, now_ms); /* the tablet did it: its own RULE_TABLE says so */
}

/* ---- an EVENT (§14.6) -------------------------------------------------------- */

static bool seen_before(coord_fx_t *fx, const uint8_t src[6], uint16_t dev_seq)
{
    for (size_t i = 0; i < fx->seen_count; i++) {
        if (fx->seen[i].dev_seq == dev_seq && mac_eq(fx->seen[i].mac, src)) return true;
    }
    memcpy(fx->seen[fx->seen_next].mac, src, 6);
    fx->seen[fx->seen_next].dev_seq = dev_seq;
    fx->seen_next = (fx->seen_next + 1) % COORD_FX_SEEN_MAX;
    if (fx->seen_count < COORD_FX_SEEN_MAX) fx->seen_count++;
    return false;
}

static bool selector_holds(const siot_safr_selector_t *sel, const uint8_t mac[6], uint16_t zone_id)
{
    switch (sel->kind) {
    case SAFR_SEL_ANY:  return true;
    case SAFR_SEL_UNIT: return mac_eq(sel->ref, mac);
    case SAFR_SEL_ZONE: return zone_id != SAFR_LABEL_ID_NONE && siot_safr_selector_zone(sel) == zone_id;
    default:            return false;
    }
}

static void report(coord_fx_t *fx, uint16_t rule_id, uint8_t what, const uint8_t cause[6], uint8_t code,
                   uint16_t action_id, uint8_t mode, uint16_t t, const coord_fx_world_t *w, int rule_idx)
{
    siot_safr_rule_event_t ev = {
        .rule_id = rule_id, .what = what, .event_code = code, .action_id = action_id, .mode = mode, .t = t,
    };
    memcpy(ev.cause_mac, cause, 6);
    if (what == SAFR_RULE_EVT_FIRED) { /* the units the board sent to; past 16 they are sent to, not listed */
        for (size_t j = 0; j < w->n_units && ev.count < SAFR_RULE_EVT_MACS_MAX; j++) {
            if (fx->win[j].sent && fx->win[j].rule == (uint8_t)rule_idx) memcpy(ev.macs[ev.count++], w->units[j].mac, 6);
        }
    }
    fx->io.report(fx->io.ctx, &ev);
}

#define FLOOR_IDX 0xFE /* win[].rule of the floor */
#define NO_RULE   0xFF

/* `recheck` (item 10): the same start again after a rearme — only the units
 * the RESET rearmed (FX_S_RECHECK) are outputs, and a rule that reaches none
 * of them says nothing. */
static bool rechecked(coord_fx_t *fx, const uint8_t mac[6])
{
    const coord_fx_slot_t *s = slot_find(fx, mac);
    return s != NULL && (s->flags & FX_S_RECHECK);
}

/* only_rule: 0 = every rule of the table; a RULE_ID = that rule alone, judged
 * again after it was saved (coord_fx_rule_rejudge) — the floor is not its. */
static void start(coord_fx_t *fx, const coord_fx_world_t *w, const uint8_t src[6], uint8_t cause_event, uint8_t bit,
                  uint8_t code, int64_t now_ms, bool recheck, uint16_t only_rule)
{
    const size_t n_units = w->n_units < COORD_FX_UNITS_MAX ? w->n_units : COORD_FX_UNITS_MAX;
    const size_t n_rules = w->n_rules < SAFR_RULE_CAP ? w->n_rules : SAFR_RULE_CAP;
    uint16_t zone = SAFR_LABEL_ID_NONE; /* a unit with no zone matches no zone rule */
    for (size_t j = 0; j < n_units; j++) {
        fx->hit[j] = 0;
        fx->win[j].rule = NO_RULE;
        fx->win[j].sent = 0;
        if (mac_eq(w->units[j].mac, src)) zone = w->units[j].zone_id;
    }

    /* Item 6, the floor on the board: a fire with no ENABLED fire rule in the
     * table sounds every sounder. With one or more, the rules alone decide. */
    if (cause_event == SAFR_CAUSE_FIRE && only_rule == 0) {
        bool any_fire_rule = false;
        for (size_t i = 0; i < n_rules; i++) {
            if ((w->rules[i].flags & SAFR_RULE_F_ENABLED) && w->rules[i].cause_event == SAFR_CAUSE_FIRE) any_fire_rule = true;
        }
        if (!any_fire_rule) {
            size_t found = 0;
            for (size_t j = 0; j < n_units; j++) {
                const coord_fx_unit_t *u = &w->units[j];
                if (!(u->flags & COORD_FX_U_SOUNDER) || (u->flags & COORD_FX_U_RETIRED)) continue;
                if (recheck && !rechecked(fx, u->mac)) continue;
                coord_fx_slot_t *s = slot_get(fx, u->mac);
                if (s == NULL) continue;
                found++;
                fx->win[j].rule = FLOOR_IDX;
                fx->win[j].sent = deliver(fx, s, SAFR_SOUND_EVACUATE, 0, now_ms);
            }
            if (found || !recheck) {
                report(fx, SAFR_RULE_ID_FLOOR, found ? SAFR_RULE_EVT_FIRED : SAFR_RULE_EVT_NO_OUTPUT, src, code,
                       SAFR_ACTION_EVACUATE, found ? SAFR_SOUND_EVACUATE : 0, 0, w, FLOOR_IDX);
            }
            return;
        }
    }

    /* Items 1–3: match, conditions, outputs — per rule, ascending RULE_ID. */
    uint32_t fired = 0; /* bit i: rule i reached at least one output */
    uint8_t  mode_of[SAFR_RULE_CAP] = {0};
    uint16_t t_of[SAFR_RULE_CAP] = {0};
    for (size_t i = 0; i < n_rules; i++) {
        const siot_safr_rule_t *r = &w->rules[i];
        if (!(r->flags & SAFR_RULE_F_ENABLED) || r->cause_event != cause_event) continue;
        if (only_rule != 0 && r->id != only_rule) continue;
        if (cause_event == SAFR_CAUSE_LIMIT && !(r->cause_mask & (1u << bit))) continue;
        if (!selector_holds(&r->cause, src, zone)) continue;
        uint8_t mode;
        uint16_t t;
        if (!siot_actions_lookup(w->actions, w->n_actions, r->action_id, &mode, &t)) continue; /* its action is gone: kept, never fired */
        if (r->duration == SAFR_DUR_TIMED) t = r->seconds;
        else if (r->duration == SAFR_DUR_WHILE) t = SAFR_LEASE_S;

        bool conds = true;
        for (size_t c = 0; c < r->cond_count && c < SAFR_RULE_CONDS_MAX; c++) {
            if (!coord_fx_cond_holds(fx, &r->conds[c], now_ms)) conds = false;
        }
        if (!conds) {
            if (!recheck) report(fx, r->id, SAFR_RULE_EVT_COND_FALSE, src, code, r->action_id, 0, 0, w, (int)i);
            continue;
        }

        size_t found = 0;
        for (size_t j = 0; j < n_units; j++) {
            const coord_fx_unit_t *u = &w->units[j];
            if (!(u->flags & COORD_FX_U_SOUNDER) || (u->flags & COORD_FX_U_RETIRED)) continue;
            if (r->duration == SAFR_DUR_WHILE && !(u->flags & COORD_FX_U_MAINS)) continue; /* §14.10 item 9 */
            if (recheck && !rechecked(fx, u->mac)) continue;
            bool reached = false;
            for (size_t e = 0; e < r->effect_count && e < SAFR_RULE_EFFECTS_MAX; e++) {
                if (selector_holds(&r->effects[e], u->mac, u->zone_id)) reached = true;
            }
            if (!reached) continue;
            found++;
            fx->hit[j] |= 1u << i;
            /* Item 4: two rules on one unit — fire's evacuation wins, otherwise the lower RULE_ID. */
            if (fx->win[j].rule == NO_RULE || (cause_event == SAFR_CAUSE_FIRE && mode == SAFR_SOUND_EVACUATE &&
                                               fx->win[j].mode != SAFR_SOUND_EVACUATE)) {
                fx->win[j].rule = (uint8_t)i;
                fx->win[j].mode = mode;
                fx->win[j].t = t;
            }
        }
        if (found == 0) {
            if (!recheck) report(fx, r->id, SAFR_RULE_EVT_NO_OUTPUT, src, code, r->action_id, 0, 0, w, (int)i);
            continue;
        }
        fired |= 1u << i;
        mode_of[i] = mode;
        t_of[i] = t;
    }

    /* Item 4: one SOUND per unit. A WHILE rule holds every output it reached
     * (§14.10 item 4), whichever rule's sound the unit got. */
    for (size_t j = 0; j < n_units; j++) {
        if (fx->hit[j] == 0) continue;
        coord_fx_slot_t *s = slot_get(fx, w->units[j].mac);
        if (s == NULL) continue;
        fx->win[j].sent = deliver(fx, s, fx->win[j].mode, fx->win[j].t, now_ms);
        const size_t slot = (size_t)(s - fx->slots);
        for (size_t i = 0; i < n_rules; i++) {
            if (!(fx->hit[j] & (1u << i)) || w->rules[i].duration != SAFR_DUR_WHILE) continue;
            holder_add(fx, slot, w->rules[i].id, w->rules[i].action_id, src, bit, mode_of[i]);
            if (s->lease_next_ms == 0 || fx->win[j].rule == (uint8_t)i) s->lease_next_ms = now_ms + RENEW_MS;
        }
    }

    /* Item 5: one RULE_EVENT per rule that fired. */
    for (size_t i = 0; i < n_rules; i++) {
        if (fired & (1u << i)) {
            report(fx, w->rules[i].id, SAFR_RULE_EVT_FIRED, src, code, w->rules[i].action_id, mode_of[i], t_of[i], w, (int)i);
        }
    }
}

void coord_fx_event(coord_fx_t *fx, const coord_fx_world_t *w, const uint8_t src[6], bool mains, uint16_t boot_ctr,
                    const uint8_t *payload, int64_t now_ms)
{
    const uint8_t type = payload[0];
    const uint8_t code = payload[1];
    const bool limit_code = code >= SAFR_EC_TEMP_HIGH && code <= SAFR_EC_HUM_LOW;
    /* v3.19: a siren saying it sounds (ALARM 0x13) is an effect, never a cause. */
    const bool fire = type == SAFR_EVT_ALARM && code != SAFR_EC_SOUNDER_ON;
    const bool limit_start = type == SAFR_EVT_ALERT && limit_code;
    const bool limit_end = type == SAFR_EVT_OK && limit_code;
    if (!fire && !limit_start && !limit_end) return;

    coord_fx_slot_t *s = slot_get(fx, src);
    if (s) note_boot(fx, s, mains, boot_ctr, now_ms);
    /* Once per (SRC_MAC, DEV_SEQ): a re-announcement (§7.2) never fires a rule
     * again. An alarm is re-announced every 60 s for as long as it is latched —
     * longer than any list of recent events lasts on a busy site — so the unit's
     * last ALARM is remembered with the unit as well. */
    const uint16_t dev_seq = get16(&payload[15]);
    const bool again = fire && s != NULL && (s->flags & FX_S_FIRE) && s->fire_seq == dev_seq;
    if (seen_before(fx, src, dev_seq) || again) return;
    if (fire && s != NULL) {
        s->fire_seq = dev_seq;
        s->fire_code = code;
        s->flags |= FX_S_FIRE | FX_S_ALARM; /* a new alarm only: a re-announcement crossing its RESET must not bring it back */
    }
    if (s != NULL && limit_code && type == SAFR_EVT_ALERT) s->warn |= (uint8_t)(1u << (code - SAFR_EC_TEMP_HIGH));
    if (s != NULL && limit_end) s->warn &= (uint8_t)~(1u << (code - SAFR_EC_TEMP_HIGH));

    const uint8_t bit = limit_code ? (uint8_t)(code - SAFR_EC_TEMP_HIGH) : 0;
    if (limit_end) {
        holders_clear_bits(fx, src, (uint8_t)(1u << bit), code);
        holders_finish(fx, true, now_ms);
        return;
    }
    start(fx, w, src, fire ? SAFR_CAUSE_FIRE : SAFR_CAUSE_LIMIT, bit, code, now_ms, false, 0);
}

/* ---- time -------------------------------------------------------------------- */

void coord_fx_tick(coord_fx_t *fx, int64_t now_ms)
{
    for (size_t i = 0; i < COORD_FX_UNITS_MAX; i++) {
        coord_fx_slot_t *s = &fx->slots[i];
        if (!s->used) continue;
        /* Item 4: again every 2 s, up to 3 times, until the unit's ACK. After
         * that the board still takes a "until the rearme" as given — the ACKs
         * may be what was lost — and the unit's heartbeat settles it. */
        if ((s->flags & FX_S_TX_WAIT) && now_ms >= s->tx_next_ms) {
            if (s->tx_resends >= COORD_FX_RESENDS) {
                s->flags &= (uint8_t)~FX_S_TX_WAIT;
            } else {
                fx->io.sound(fx->io.ctx, s->mac, s->tx_mode, s->tx_t, s->tx_id);
                s->tx_resends++;
                s->tx_next_ms = now_ms + COORD_FX_RESEND_MS;
            }
        }
        /* §14.10 item 6: the lease goes again before it runs out, for as long
         * as somebody holds the output. */
        if (s->lease_next_ms != 0 && now_ms >= s->lease_next_ms) {
            const uint8_t mode = lease_mode(fx, i, false);
            if (mode == 0) {
                s->lease_next_ms = 0;
            } else {
                deliver(fx, s, mode, SAFR_LEASE_S, now_ms); /* not while driven until the rearme (item 5) */
                s->lease_next_ms = now_ms + RENEW_MS;
            }
        }
    }
}

bool coord_fx_recheck_due(const coord_fx_t *fx, int64_t now_ms)
{
    return fx->recheck_ms != 0 && now_ms >= fx->recheck_ms;
}

/* §14.10 item 10: a rearmed unit whose cause is still there sounds again.
 * Fire first (its evacuation gives way to nothing), then the limit warnings. */
void coord_fx_recheck(coord_fx_t *fx, const coord_fx_world_t *w, int64_t now_ms)
{
    fx->recheck_ms = 0;
    for (int pass = 0; pass < 2; pass++) {
        for (size_t j = 0; j < w->n_units && j < COORD_FX_UNITS_MAX; j++) {
            const coord_fx_unit_t *u = &w->units[j];
            if ((u->flags & COORD_FX_U_RETIRED) || !(u->flags & COORD_FX_U_ONLINE)) continue; /* an ended cause (§14.10) */
            const coord_fx_slot_t *c = slot_find(fx, u->mac);
            if (c == NULL) continue;
            uint8_t mac[6];
            memcpy(mac, c->mac, 6);
            if (pass == 0) {
                if (c->flags & FX_S_ALARM) start(fx, w, mac, SAFR_CAUSE_FIRE, 0, c->fire_code, now_ms, true, 0);
                continue;
            }
            const uint8_t warn = c->warn;
            for (uint8_t bit = 0; bit < 4; bit++) {
                if (warn & (1u << bit)) start(fx, w, mac, SAFR_CAUSE_LIMIT, bit, (uint8_t)(SAFR_EC_TEMP_HIGH + bit), now_ms, true, 0);
            }
        }
    }
    for (size_t i = 0; i < COORD_FX_UNITS_MAX; i++) fx->slots[i].flags &= (uint8_t)~FX_S_RECHECK;
}

/* §14.10 item 11: a rule saved while its cause is already there starts now. */
void coord_fx_rule_rejudge(coord_fx_t *fx, const coord_fx_world_t *w, uint16_t rule_id, int64_t now_ms)
{
    const siot_safr_rule_t *r = NULL;
    for (size_t i = 0; i < w->n_rules && i < SAFR_RULE_CAP; i++) {
        if (w->rules[i].id == rule_id) r = &w->rules[i];
    }
    if (rule_id == 0 || r == NULL || !(r->flags & SAFR_RULE_F_ENABLED)) return; /* deleted or switched off */
    for (size_t j = 0; j < w->n_units && j < COORD_FX_UNITS_MAX; j++) {
        const coord_fx_unit_t *u = &w->units[j];
        if ((u->flags & COORD_FX_U_RETIRED) || !(u->flags & COORD_FX_U_ONLINE)) continue; /* an ended cause (§14.10) */
        const coord_fx_slot_t *c = slot_find(fx, u->mac);
        if (c == NULL) continue;
        uint8_t mac[6];
        memcpy(mac, c->mac, 6);
        if (r->cause_event == SAFR_CAUSE_FIRE) {
            if (c->flags & FX_S_ALARM) start(fx, w, mac, SAFR_CAUSE_FIRE, 0, c->fire_code, now_ms, false, rule_id);
            continue;
        }
        const uint8_t warn = c->warn & r->cause_mask;
        for (uint8_t bit = 0; bit < 4; bit++) {
            if (warn & (1u << bit)) {
                start(fx, w, mac, SAFR_CAUSE_LIMIT, bit, (uint8_t)(SAFR_EC_TEMP_HIGH + bit), now_ms, false, rule_id);
            }
        }
    }
}

bool coord_fx_scan_due(const coord_fx_t *fx, int64_t now_ms)
{
    return fx->n_holders != 0 && now_ms >= fx->next_scan_ms;
}

void coord_fx_scan(coord_fx_t *fx, const coord_fx_world_t *w, int64_t now_ms)
{
    fx->next_scan_ms = now_ms + COORD_FX_SCAN_MS;
    bool ended = false;
    for (size_t i = 0; i < COORD_FX_HOLDERS_MAX; i++) {
        coord_fx_holder_t *h = &fx->holders[i];
        if (h->used != 1) continue;
        const coord_fx_unit_t *cause = NULL, *effect = NULL;
        for (size_t j = 0; j < w->n_units; j++) {
            if (mac_eq(w->units[j].mac, h->cause)) cause = &w->units[j];
            if (mac_eq(w->units[j].mac, fx->slots[h->effect].mac)) effect = &w->units[j];
        }
        if (effect == NULL || (effect->flags & COORD_FX_U_RETIRED)) {
            slot_let_go(fx, h->effect); /* a retired output: nothing is sent to it any more */
            continue;
        }
        /* §14.10: a cause unit that went OFFLINE, was retired or forgotten has ended. */
        if (cause == NULL || (cause->flags & COORD_FX_U_RETIRED) || !(cause->flags & COORD_FX_U_ONLINE)) {
            uint8_t lowest = 0;
            while (lowest < 3 && !(h->bits & (1u << lowest))) lowest++;
            h->used = 2;
            h->miss = 0;
            h->end_code = (uint8_t)(SAFR_EC_TEMP_HIGH + lowest);
            ended = true;
        }
    }
    if (ended) holders_finish(fx, true, now_ms);
}

/* ---- for the tests and the log ----------------------------------------------- */

size_t coord_fx_holder_count(const coord_fx_t *fx) { return fx->n_holders; }

size_t coord_fx_holders_of(const coord_fx_t *fx, const uint8_t effect[6])
{
    const coord_fx_slot_t *s = slot_find_c(fx, effect);
    return s ? slot_holders(fx, (size_t)(s - fx->slots)) : 0;
}

uint8_t coord_fx_forever_mode(const coord_fx_t *fx, const uint8_t mac[6])
{
    const coord_fx_slot_t *s = slot_find_c(fx, mac);
    return s ? s->forever_mode : 0;
}
