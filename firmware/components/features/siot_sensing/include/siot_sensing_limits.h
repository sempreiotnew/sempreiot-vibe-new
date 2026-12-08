/* siot_sensing_limits — the USER's temperature / humidity limits of a unit, as
 * pure logic (protocol §15.5, v3.17). Separate from the fire rules
 * (siot_sensing_rules.h, §7.1.6): a limit raises an ALERT only and can neither
 * delay nor disable a fire alarm.
 *
 * No hardware, no RTOS, no IDF header: the caller feeds one reading at a time;
 * the answer is a bitmask of what just changed. Plain data, no pointers (a
 * battery unit will keep it in RTC memory).
 *
 * Units: readings in centi-degrees C / centi-percent (as siot_sensing_rules);
 * limits in °C × 10 and whole % (as on the wire). */
#pragma once

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SIOT_LIMIT_SAMPLES_MAINS  10   /* consecutive 1 s samples, to raise and to clear */
#define SIOT_LIMIT_WAKES_BATTERY  2    /* consecutive 60 s wakes                         */
#define SIOT_LIMIT_T_MARGIN_C100  100  /* clear 1.0 °C inside the limit                  */
#define SIOT_LIMIT_H_MARGIN_C100  300  /* clear 3 % inside the limit                     */

#define SIOT_LIMIT_F_TEMP 0x01  /* same bits as SAFR_LIMIT_F_* */
#define SIOT_LIMIT_F_HUM  0x02

/* The four limits, in this order everywhere (state index, action bit). */
typedef enum {
    SIOT_LIMIT_TEMP_HIGH = 0,
    SIOT_LIMIT_TEMP_LOW  = 1,
    SIOT_LIMIT_HUM_HIGH  = 2,
    SIOT_LIMIT_HUM_LOW   = 3,
    SIOT_LIMIT_COUNT     = 4,
} siot_limit_t;

/* Action bits: RAISE(i) = the limit i just became active, CLEAR(i) = it just ended. */
#define SIOT_LIMIT_ACT_RAISE(i) (1u << (i))
#define SIOT_LIMIT_ACT_CLEAR(i) (1u << ((i) + 4))

typedef struct {
    uint8_t flags;      /* SIOT_LIMIT_F_*; 0 = no limits */
    int16_t t_min_x10;
    int16_t t_max_x10;
    uint8_t h_min;
    uint8_t h_max;
} siot_limits_cfg_t;

typedef struct {
    siot_limits_cfg_t cfg;
    uint8_t active[SIOT_LIMIT_COUNT];
    uint8_t n[SIOT_LIMIT_COUNT]; /* consecutive readings that move the state */
    uint8_t battery;
} siot_sensing_limits_t;

/* No limits, nothing active. */
void siot_sensing_limits_init(siot_sensing_limits_t *l, bool battery_unit);

/* New limits (SET_LIMITS), judged limit by limit (§15.5). A limit that did not
 * change — the same value, its pair still on or still off — keeps its state
 * and its count: the board sends a unit its limits again after every boot. A
 * limit that changed (its value, or its pair switched) starts from nothing: an
 * active warning ends at once (its CLEAR bit) and, the reading still beyond
 * the new value, is raised again by the next readings as a new event.
 * The caller has validated `cfg` (siot_safr_limit_values_valid). */
uint32_t siot_sensing_limits_set(siot_sensing_limits_t *l, const siot_limits_cfg_t *cfg);

/* Feed one reading. wake: a battery unit's 60 s wake (a battery unit counts only
 * those; a mains unit counts every sample). ok=false (a failed read) or
 * suspended=true (sensor fault, unit in alarm): no change, counts start over.
 * Returns SIOT_LIMIT_ACT_* bits. */
uint32_t siot_sensing_limits_sample(siot_sensing_limits_t *l, bool wake, bool ok, bool suspended,
                                    int32_t temp_c100, int32_t rh_c100);

bool siot_sensing_limits_active(const siot_sensing_limits_t *l, siot_limit_t which);

#ifdef __cplusplus
}
#endif
