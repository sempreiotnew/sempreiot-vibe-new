/* Sensor limits on the board (protocol §15, v3.17): LIMIT_TABLE pages for the
 * tablet, and SET_LIMITS to each unit with its effective limits until the unit
 * ACKs them (§15.4).
 *
 * Who gets it: only a unit whose CAPS (§7.11) has TEMPERATURE or HUMIDITY,
 * with the flag of a sensor it lacks cleared. While the device-table flag
 * PENDING_LIMITS is set the board sends again on the next frame it hears from
 * that unit, at most once a minute. The flag clears on the unit's ACK OK of
 * the LAST SET_LIMITS sent to it, matched by (SRC_MAC, ACKED_MSG_ID) — the
 * MSG_ID is kept per unit in RAM, as the rollout does for OTA_OFFER; after a
 * board restart nothing matches, the flag (persisted) makes the board send
 * again on the unit's next frame.
 *
 * Every function here runs in a link's rx task, inside the coordinator's
 * dispatch (on_link_rx holds s_rx_lock): they are serialised, so the static
 * buffers below need no lock of their own. */
#include <string.h>

#include "esp_log.h"

#include "coord_internal.h"
#include "siot_coordinator.h"
#include "siot_devtab.h"
#include "siot_limits.h"
#include "siot_safr.h"
#include "siot_util.h"

static const char *TAG = "siot_coord";

#define RESEND_MIN_MS 60000 /* §15.4: at most once a minute */

typedef struct {
    bool     used;
    bool     awaiting;  /* msg_id is a SET_LIMITS not answered yet */
    uint8_t  mac[6];
    uint16_t msg_id;
    int64_t  tx_ms;
} tx_slot_t;

static tx_slot_t s_tx[SIOT_DEVTAB_CAP];
static siot_safr_limit_t s_lim[SIOT_LIMITS_CAP]; /* LIMIT_TABLE snapshot */

static tx_slot_t *slot_find(const uint8_t mac[6])
{
    for (size_t i = 0; i < SIOT_DEVTAB_CAP; i++) {
        if (s_tx[i].used && siot_mac_eq(s_tx[i].mac, mac)) return &s_tx[i];
    }
    return NULL;
}

static tx_slot_t *slot_for(const uint8_t mac[6])
{
    tx_slot_t *s = slot_find(mac);
    if (s) return s;
    tx_slot_t *oldest = &s_tx[0];
    for (size_t i = 0; i < SIOT_DEVTAB_CAP; i++) {
        if (!s_tx[i].used) { oldest = &s_tx[i]; break; }
        if (s_tx[i].tx_ms < oldest->tx_ms) oldest = &s_tx[i];
    }
    memset(oldest, 0, sizeof(*oldest));
    oldest->used = true;
    memcpy(oldest->mac, mac, 6);
    return oldest;
}

void coord_limits_send_table(uint8_t page, const uint8_t dst[6])
{
    uint16_t rev = 0;
    const size_t n = siot_limits_snapshot(s_lim, SIOT_LIMITS_CAP, &rev);
    uint8_t p[SAFR_MAX_PAYLOAD];
    uint8_t pages = 0;
    if (page != 0) {
        const size_t plen = siot_safr_limit_table_encode(p, rev, s_lim, n, page, &pages);
        if (plen) siot_safr_send(dst, SAFR_MSG_LIMIT_TABLE, siot_safr_next_msg_id(), 0, p, plen);
        return;
    }
    siot_safr_limit_table_encode(p, rev, s_lim, n, 1, &pages);
    for (uint8_t i = 1; i <= pages; i++) {
        const size_t plen = siot_safr_limit_table_encode(p, rev, s_lim, n, i, NULL);
        if (plen) siot_safr_send(dst, SAFR_MSG_LIMIT_TABLE, siot_safr_next_msg_id(), 0, p, plen);
    }
}

static void send_set_limits(const siot_devtab_entry_t *e, int64_t t)
{
    uint16_t rev = 0;
    const siot_safr_limit_values_t v = siot_limits_for_caps(siot_limits_effective(e->mac, e->zone_id, &rev),
                                                            e->caps);
    uint8_t args[SAFR_SET_LIMITS_LEN];
    siot_safr_set_limits_encode(args, rev, &v);
    const uint16_t id = siot_coordinator_command_unit(e->mac, SAFR_CMD_SET_LIMITS, args, sizeof(args));
    tx_slot_t *s = slot_for(e->mac);
    s->msg_id = id;
    s->awaiting = true;
    s->tx_ms = t;
    char mac_s[SIOT_MAC_STR_LEN];
    ESP_LOGI(TAG, "SET_LIMITS -> %s rev %u flags 0x%02X T %d..%d H %u..%u (id %u)", siot_mac_to_str(e->mac, mac_s),
             rev, v.flags, v.t_min_x10, v.t_max_x10, v.h_min, v.h_max, id);
}

bool coord_limits_refresh(const uint8_t mac[6], int64_t t)
{
    siot_devtab_entry_t e;
    if (!siot_devtab_get(mac, t, &e) || e.state == SIOT_DEV_RETIRED) return false;
    const bool was = (e.flags & SIOT_DEV_F_PENDING_LIMITS) != 0;
    if (!siot_limits_caps_take_limits(e.caps)) {
        /* No sensor stated: never sent (§15.4). A flag left from an image that
         * had one is dropped. */
        if (!was) return false;
        siot_devtab_clear_flags(mac, SIOT_DEV_F_PENDING_LIMITS);
        tx_slot_t *s = slot_find(mac);
        if (s) s->awaiting = false;
        return true;
    }
    if (!was) siot_devtab_set_flags(mac, SIOT_DEV_F_PENDING_LIMITS);
    /* Not heard lately: the flag stays, its next frame sends it (heard below). */
    if (e.state == SIOT_DEV_ONLINE) send_set_limits(&e, t);
    return !was;
}

bool coord_limits_heard(const uint8_t mac[6], int64_t t)
{
    const tx_slot_t *s = slot_find(mac);
    if (s && s->tx_ms != 0 && t - s->tx_ms < RESEND_MIN_MS) return false;
    siot_devtab_entry_t e;
    if (!siot_devtab_get(mac, t, &e) || !(e.flags & SIOT_DEV_F_PENDING_LIMITS)) return false;
    return coord_limits_refresh(mac, t);
}

bool coord_limits_on_ack(const uint8_t src[6], uint16_t acked_msg_id, uint8_t status, uint8_t detail, int64_t t)
{
    tx_slot_t *s = slot_find(src);
    if (s == NULL || !s->awaiting || s->msg_id != acked_msg_id) return false;
    s->awaiting = false;
    char mac_s[SIOT_MAC_STR_LEN];
    if ((status & 0x03) != SAFR_ACK_OK) {
        /* The flag stays: sent again on its next frame, once a minute. */
        ESP_LOGW(TAG, "SET_LIMITS refused by %s (status 0x%02X detail 0x%02X)", siot_mac_to_str(src, mac_s), status,
                 detail);
        return false;
    }
    siot_devtab_entry_t e;
    if (!siot_devtab_get(src, t, &e) || !(e.flags & SIOT_DEV_F_PENDING_LIMITS)) return false;
    siot_devtab_clear_flags(src, SIOT_DEV_F_PENDING_LIMITS);
    ESP_LOGI(TAG, "SET_LIMITS confirmed by %s", siot_mac_to_str(src, mac_s));
    return true;
}
