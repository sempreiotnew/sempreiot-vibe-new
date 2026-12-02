/* siot_siren — the sounder on a unit (protocol §14.13, v3.18). The state
 * machine and the patterns are in siot_siren_logic.h. */
#pragma once

#include "esp_err.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Mains unit (node image), after siot_netcore_start(): takes SOUND / SILENCE /
 * RESET from siot_netcore, adds CAPS SOUNDER and reports OUT_STATE bits 4–6.
 * ESP_ERR_NOT_SUPPORTED when this unit's product is not a siren (0x0201) or
 * the bench devkit (0x02FF) — it then keeps answering SOUND with ERROR /
 * DETAIL 0x09. Starts silent. */
esp_err_t siot_siren_init(void);

#ifdef __cplusplus
}
#endif
