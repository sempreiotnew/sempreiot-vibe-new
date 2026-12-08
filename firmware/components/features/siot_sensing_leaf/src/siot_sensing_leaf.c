/* siot_sensing_leaf — see siot_sensing_leaf.h.
 *
 * What is kept where (protocol §15.7):
 *   - the limits themselves: NVS, as the SET_LIMITS ARGS received (9 bytes) —
 *     they outlive a battery change;
 *   - what the unit has decided (which warnings are raised, the wake counts):
 *     RTC memory, in a variable of this file — it outlives the sleep between
 *     two wakes and nothing else. A power-on, or another image (whose RTC
 *     variables sit elsewhere), starts "inside": the magic says so.
 *
 * Everything here runs in the leafcore's task, inside a wake. */
#include "siot_sensing_leaf.h"

#include <string.h>

#include "esp_attr.h"
#include "esp_log.h"
#include "nvs.h"

#include "siot_leafcore.h"
#include "siot_safr.h"
#include "siot_sensing_limits.h"
#include "siot_sensor.h"

static const char *TAG = "siot_sense_leaf";

#define LIMITS_NVS_NS  "siot_sense"
#define LIMITS_NVS_KEY "limits" /* the SET_LIMITS ARGS as received (§15.4), 9 bytes */
#define STATE_MAGIC    0x4C4D5431u /* "LMT1" */

typedef struct {
    uint32_t              magic;
    uint16_t              rev; /* the limit table's revision these were computed from */
    siot_sensing_limits_t l;
} leaf_limits_t;

static RTC_DATA_ATTR leaf_limits_t s_st;

static const uint8_t s_code[SIOT_LIMIT_COUNT] = {
    [SIOT_LIMIT_TEMP_HIGH] = SAFR_EC_TEMP_HIGH,
    [SIOT_LIMIT_TEMP_LOW] = SAFR_EC_TEMP_LOW,
    [SIOT_LIMIT_HUM_HIGH] = SAFR_EC_HUM_HIGH,
    [SIOT_LIMIT_HUM_LOW] = SAFR_EC_HUM_LOW,
};
static const char *const s_name[SIOT_LIMIT_COUNT] = {
    "temperatura alta", "temperatura baixa", "umidade alta", "umidade baixa",
};

static siot_limits_cfg_t cfg_of(const siot_safr_limit_values_t *v)
{
    const siot_limits_cfg_t c = {
        .flags = v->flags, .t_min_x10 = v->t_min_x10, .t_max_x10 = v->t_max_x10, .h_min = v->h_min, .h_max = v->h_max,
    };
    return c;
}

/* The events of what just changed (§15.5): into the outbox, sent with this
 * wake's heartbeat when a parent answers, kept when none does. */
static void act(uint32_t acts)
{
    for (int i = 0; i < SIOT_LIMIT_COUNT; i++) {
        if (acts & SIOT_LIMIT_ACT_RAISE(i)) {
            ESP_LOGW(TAG, "limit: %s", s_name[i]);
            siot_leafcore_raise_event(SAFR_EVT_ALERT, s_code[i]);
        }
        if (acts & SIOT_LIMIT_ACT_CLEAR(i)) {
            ESP_LOGI(TAG, "limit: %s ended", s_name[i]);
            siot_leafcore_raise_event(SAFR_EVT_OK, s_code[i]);
        }
    }
}

static bool stored_args(uint8_t a[SAFR_SET_LIMITS_LEN])
{
    nvs_handle_t h;
    size_t len = SAFR_SET_LIMITS_LEN;
    if (nvs_open(LIMITS_NVS_NS, NVS_READONLY, &h) != ESP_OK) return false;
    const esp_err_t err = nvs_get_blob(h, LIMITS_NVS_KEY, a, &len);
    nvs_close(h);
    return err == ESP_OK && len == SAFR_SET_LIMITS_LEN;
}

static void store_args(const uint8_t a[SAFR_SET_LIMITS_LEN])
{
    uint8_t old[SAFR_SET_LIMITS_LEN];
    /* The board sends the same limits again now and then: the flash is written
     * only when something changed. */
    if (stored_args(old) && memcmp(old, a, SAFR_SET_LIMITS_LEN) == 0) return;
    nvs_handle_t h;
    if (nvs_open(LIMITS_NVS_NS, NVS_READWRITE, &h) != ESP_OK) {
        ESP_LOGE(TAG, "limits: NVS open failed, kept until the next power-on only");
        return;
    }
    if (nvs_set_blob(h, LIMITS_NVS_KEY, a, SAFR_SET_LIMITS_LEN) != ESP_OK || nvs_commit(h) != ESP_OK) {
        ESP_LOGE(TAG, "limits: NVS write failed, kept until the next power-on only");
    }
    nvs_close(h);
}

/* No state to continue from: nothing raised, the limits as NVS holds them. */
static void start_fresh(void)
{
    memset(&s_st, 0, sizeof(s_st));
    s_st.magic = STATE_MAGIC;
    siot_sensing_limits_init(&s_st.l, true);
    uint8_t a[SAFR_SET_LIMITS_LEN];
    siot_safr_limit_values_t v;
    if (!stored_args(a) || !siot_safr_set_limits_decode(a, sizeof(a), &s_st.rev, &v)) return;
    const siot_limits_cfg_t c = cfg_of(&v);
    siot_sensing_limits_set(&s_st.l, &c);
    ESP_LOGI(TAG, "limits (rev %u): flags 0x%02X, %d..%d (x0.1 C), %u..%u %%", s_st.rev, v.flags, v.t_min_x10,
             v.t_max_x10, v.h_min, v.h_max);
}

/* ---- the leafcore's hooks ---------------------------------------------------- */

static uint16_t caps(void)
{
    /* The HDC2080 measures both (§7.11): stated only when the sensor is there. */
    return siot_sensor_env_present() ? (uint16_t)(SAFR_CAP_TEMPERATURE | SAFR_CAP_HUMIDITY) : 0;
}

static uint8_t on_set_limits(const uint8_t *args, size_t alen, uint8_t *detail)
{
    uint16_t rev;
    siot_safr_limit_values_t v;
    *detail = SAFR_ACK_D_NONE;
    if (!siot_safr_set_limits_decode(args, alen, &rev, &v)) {
        *detail = SAFR_ACK_D_BAD_ARGS;
        return SAFR_ACK_ERROR;
    }
    if (v.flags != 0 && !siot_sensor_env_present()) {
        *detail = SAFR_ACK_D_NO_SENSOR;
        return SAFR_ACK_ERROR;
    }
    const siot_limits_cfg_t c = cfg_of(&v);
    s_st.rev = rev;
    /* A limit that changed ends its warning now (§15.5); the same limits again
     * move nothing, so a repeated frame is harmless. */
    act(siot_sensing_limits_set(&s_st.l, &c));
    store_args(args);
    ESP_LOGW(TAG, "limits taken (rev %u): flags 0x%02X, %d..%d (x0.1 C), %u..%u %%", rev, v.flags, v.t_min_x10,
             v.t_max_x10, v.h_min, v.h_max);
    return SAFR_ACK_OK;
}

static void on_wake(void)
{
    if (!siot_sensor_env_present()) return;
    siot_sensor_env_t e;
    siot_sensor_env_read(&e);
    /* One reading per wake; two wakes in a row that agree move a limit. No
     * "suspended": the battery image has no alarm or sensor-fault state yet. */
    act(siot_sensing_limits_sample(&s_st.l, true, e.ok, false, e.temp_c100, e.rh_c100));
}

esp_err_t siot_sensing_leaf_init(void)
{
    if (s_st.magic != STATE_MAGIC) start_fresh();
    const siot_leafcore_sensing_t hooks = {.caps = caps, .on_set_limits = on_set_limits, .on_wake = on_wake};
    siot_leafcore_set_sensing(&hooks);
    return ESP_OK;
}
