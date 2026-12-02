/* The sounder's state machine and patterns (protocol §14.13, v3.18). Pure C:
 * no IDF header, host-tested (test_siren.c). */
#include "siot_siren_logic.h"

void siot_siren_reset(siot_siren_t *s)
{
    s->mode = SIOT_SIREN_OFF;
    s->timed = 0;
    s->start_ms = 0;
    s->stop_ms = 0;
}

siot_siren_res_t siot_siren_sound(siot_siren_t *s, uint8_t mode, uint16_t duration_s, int64_t now_ms)
{
    if (mode > SIOT_SIREN_CHIRP) return SIOT_SIREN_BAD;
    if (mode == SIOT_SIREN_OFF) return siot_siren_stop(s) ? SIOT_SIREN_CHANGED : SIOT_SIREN_KEPT;
    /* An evacuation that lasts until the rearme is not turned into something less. */
    if (s->mode == SIOT_SIREN_EVACUATE && !s->timed && mode != SIOT_SIREN_EVACUATE) return SIOT_SIREN_KEPT;
    const bool changed = s->mode != mode;
    s->mode = mode;
    s->timed = duration_s != 0;
    s->start_ms = now_ms;
    s->stop_ms = now_ms + (int64_t)duration_s * 1000;
    return changed ? SIOT_SIREN_CHANGED : SIOT_SIREN_KEPT;
}

bool siot_siren_stop(siot_siren_t *s)
{
    const bool was = s->mode != SIOT_SIREN_OFF;
    siot_siren_reset(s);
    return was;
}

bool siot_siren_tick(siot_siren_t *s, int64_t now_ms)
{
    if (s->mode == SIOT_SIREN_OFF || !s->timed || now_ms < s->stop_ms) return false;
    siot_siren_reset(s);
    return true;
}

bool siot_siren_pin(const siot_siren_t *s, int64_t now_ms)
{
    const int64_t at = now_ms >= s->start_ms ? now_ms - s->start_ms : 0;
    switch (s->mode) {
    case SIOT_SIREN_EVACUATE: {
        const int64_t in_cycle = at % SIOT_SIREN_T3_CYCLE_MS;
        const int64_t pulse = SIOT_SIREN_T3_ON_MS + SIOT_SIREN_T3_OFF_MS;
        return in_cycle < 3 * pulse - SIOT_SIREN_T3_OFF_MS && in_cycle % pulse < SIOT_SIREN_T3_ON_MS;
    }
    case SIOT_SIREN_ALERT:
        return true;
    case SIOT_SIREN_CHIRP:
        return at % SIOT_SIREN_CHIRP_EVERY_MS < SIOT_SIREN_CHIRP_ON_MS;
    default:
        return false;
    }
}
