/* siot_sensing_leaf — the user's temperature / humidity limits on a battery
 * unit (protocol §15.5, §15.7).
 *
 * A battery unit sleeps: it judges ONE reading at each 60 s wake, and a limit
 * is raised or cleared by two wakes in a row that agree (siot_sensing_limits).
 * The limits come in a SET_LIMITS kept by its parent until the unit wakes
 * (§12.5); the events leave through the unit's outbox, so one raised with no
 * parent in reach is not lost (§12.6). */
#pragma once

#include "esp_err.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Call once per boot (every wake is a boot), before siot_leafcore_run(). On a
 * unit with no temperature / humidity sensor the hooks do nothing: it states
 * no CAPS, so the board never sends it limits. */
esp_err_t siot_sensing_leaf_init(void);

#ifdef __cplusplus
}
#endif
