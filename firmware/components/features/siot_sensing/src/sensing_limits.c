/* siot_sensing_limits — see siot_sensing_limits.h. Pure C: nothing here may
 * include an IDF header (compiled for the linux host tests). */
#include "siot_sensing_limits.h"

#include <string.h>

void siot_sensing_limits_init(siot_sensing_limits_t *l, bool battery_unit)
{
    memset(l, 0, sizeof(*l));
    l->battery = battery_unit ? 1 : 0;
}

static bool pair_on(const siot_limits_cfg_t *c, siot_limit_t i)
{
    const uint8_t f = (i == SIOT_LIMIT_TEMP_HIGH || i == SIOT_LIMIT_TEMP_LOW) ? SIOT_LIMIT_F_TEMP : SIOT_LIMIT_F_HUM;
    return (c->flags & f) != 0;
}

/* Is the reading past the limit (to raise) / back inside with the margin (to clear)? */
static bool beyond(const siot_limits_cfg_t *c, siot_limit_t i, int32_t t, int32_t rh)
{
    switch (i) {
    case SIOT_LIMIT_TEMP_HIGH: return t > (int32_t)c->t_max_x10 * 10;
    case SIOT_LIMIT_TEMP_LOW:  return t < (int32_t)c->t_min_x10 * 10;
    case SIOT_LIMIT_HUM_HIGH:  return rh > (int32_t)c->h_max * 100;
    case SIOT_LIMIT_HUM_LOW:   return rh < (int32_t)c->h_min * 100;
    default:                   return false;
    }
}

static bool back_inside(const siot_limits_cfg_t *c, siot_limit_t i, int32_t t, int32_t rh)
{
    switch (i) {
    case SIOT_LIMIT_TEMP_HIGH: return t <= (int32_t)c->t_max_x10 * 10 - SIOT_LIMIT_T_MARGIN_C100;
    case SIOT_LIMIT_TEMP_LOW:  return t >= (int32_t)c->t_min_x10 * 10 + SIOT_LIMIT_T_MARGIN_C100;
    case SIOT_LIMIT_HUM_HIGH:  return rh <= (int32_t)c->h_max * 100 - SIOT_LIMIT_H_MARGIN_C100;
    case SIOT_LIMIT_HUM_LOW:   return rh >= (int32_t)c->h_min * 100 + SIOT_LIMIT_H_MARGIN_C100;
    default:                   return true;
    }
}

/* The value limit i is judged by. */
static int32_t value_of(const siot_limits_cfg_t *c, siot_limit_t i)
{
    switch (i) {
    case SIOT_LIMIT_TEMP_HIGH: return c->t_max_x10;
    case SIOT_LIMIT_TEMP_LOW:  return c->t_min_x10;
    case SIOT_LIMIT_HUM_HIGH:  return c->h_max;
    default:                   return c->h_min;
    }
}

uint32_t siot_sensing_limits_set(siot_sensing_limits_t *l, const siot_limits_cfg_t *cfg)
{
    uint32_t act = 0;
    for (int i = 0; i < SIOT_LIMIT_COUNT; i++) {
        const siot_limit_t k = (siot_limit_t)i;
        const bool was_on = pair_on(&l->cfg, k), is_on = pair_on(cfg, k);
        /* A switched-off pair keeps the numbers the user typed (§15.2): they judge nothing. */
        if (was_on == is_on && (!is_on || value_of(&l->cfg, k) == value_of(cfg, k))) continue;
        /* This limit changed: what was decided under the old one is over. The
         * warning ends now and the new limit is judged from nothing — still
         * beyond it, the warning is raised again as a new event. */
        l->n[i] = 0;
        if (l->active[i]) {
            l->active[i] = 0;
            act |= SIOT_LIMIT_ACT_CLEAR(i);
        }
    }
    l->cfg = *cfg;
    return act;
}

uint32_t siot_sensing_limits_sample(siot_sensing_limits_t *l, bool wake, bool ok, bool suspended,
                                    int32_t temp_c100, int32_t rh_c100)
{
    if (l->battery && !wake) return 0; /* a battery unit judges its 60 s wakes only */
    if (!ok || suspended) {
        memset(l->n, 0, sizeof(l->n));
        return 0;
    }
    const uint8_t need = l->battery ? SIOT_LIMIT_WAKES_BATTERY : SIOT_LIMIT_SAMPLES_MAINS;
    uint32_t act = 0;
    for (int i = 0; i < SIOT_LIMIT_COUNT; i++) {
        const siot_limit_t k = (siot_limit_t)i;
        if (!pair_on(&l->cfg, k)) {
            l->n[i] = 0;
            continue;
        }
        const bool moves = l->active[i] ? back_inside(&l->cfg, k, temp_c100, rh_c100)
                                        : beyond(&l->cfg, k, temp_c100, rh_c100);
        if (!moves) {
            l->n[i] = 0;
            continue;
        }
        if (++l->n[i] < need) continue;
        l->n[i] = 0;
        l->active[i] = l->active[i] ? 0 : 1;
        act |= l->active[i] ? SIOT_LIMIT_ACT_RAISE(i) : SIOT_LIMIT_ACT_CLEAR(i);
    }
    return act;
}

bool siot_sensing_limits_active(const siot_sensing_limits_t *l, siot_limit_t which)
{
    return which < SIOT_LIMIT_COUNT && l->active[which] != 0;
}
