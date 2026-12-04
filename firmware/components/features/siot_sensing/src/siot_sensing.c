/* The mains unit's side of siot_sensing: one reading per second, the rules,
 * and the unit's own EVENTs through siot_netcore. The unit never sleeps, so
 * the sensor's interrupt pin is not needed to detect anything; it is watched
 * and logged (the DTR test, brief §10.1 part A). */
#include "siot_sensing.h"

#include <stdlib.h>
#include <string.h>

#include "sdkconfig.h"

#include "driver/gpio.h"
#include "esp_log.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "nvs.h"

#include "siot_evbus.h"
#include "siot_netcore.h"
#include "siot_safr.h"
#include "siot_sensing_limits.h"
#include "siot_sensing_rules.h"
#include "siot_sensor.h"

static const char *TAG = "sensing";

#define LOG_EVERY_S   30
#define REARM_EVERY_S 60

#define LIMITS_NVS_NS  "siot_sense"
#define LIMITS_NVS_KEY "limits" /* the SET_LIMITS ARGS as received (§15.4), 9 bytes */

static siot_sensing_rules_t s_rules;

/* ---- the user's limits (protocol §15, v3.17) -------------------------------- */

static siot_sensing_limits_t s_limits;   /* sensing task only */
static uint16_t              s_limits_rev;
/* A SET_LIMITS accepted in the link's rx task, applied by the sensing task on
 * its next second (the state is that task's alone). */
static portMUX_TYPE s_limits_mux = portMUX_INITIALIZER_UNLOCKED;
static bool         s_limits_new;
static uint8_t      s_limits_args[SAFR_SET_LIMITS_LEN];
static uint8_t      s_limits_last_status = SAFR_ACK_OK;
static uint8_t      s_limits_last_detail = SAFR_ACK_D_NONE;

static const uint8_t s_limit_code[SIOT_LIMIT_COUNT] = {
    [SIOT_LIMIT_TEMP_HIGH] = SAFR_EC_TEMP_HIGH,
    [SIOT_LIMIT_TEMP_LOW] = SAFR_EC_TEMP_LOW,
    [SIOT_LIMIT_HUM_HIGH] = SAFR_EC_HUM_HIGH,
    [SIOT_LIMIT_HUM_LOW] = SAFR_EC_HUM_LOW,
};
static const char *const s_limit_name[SIOT_LIMIT_COUNT] = {
    "temperatura alta", "temperatura baixa", "umidade alta", "umidade baixa",
};

static siot_limits_cfg_t limits_cfg(const siot_safr_limit_values_t *v)
{
    const siot_limits_cfg_t c = {
        .flags = v->flags, .t_min_x10 = v->t_min_x10, .t_max_x10 = v->t_max_x10, .h_min = v->h_min, .h_max = v->h_max,
    };
    return c;
}

/* OUT_STATE bits 0–3 of the HEARTBEAT (§7.3, v3.18): the active limit
 * warnings — the state the board reads again when an "ended" event was lost
 * (§14.10 item 7). The limit order is the bit order. */
static void limits_publish(void)
{
    uint8_t bits = 0;
    for (int i = 0; i < SIOT_LIMIT_COUNT; i++) {
        if (siot_sensing_limits_active(&s_limits, (siot_limit_t)i)) bits |= (uint8_t)(1u << i);
    }
    siot_netcore_set_out_state(SAFR_OUT_LIMITS_MASK, bits);
}

/* Raise / clear the events of what just changed (§15.5). */
static void limits_act(uint32_t acts, const siot_sensor_env_t *e)
{
    limits_publish(); /* the state first: a heartbeat never says less than the event */
    for (int i = 0; i < SIOT_LIMIT_COUNT; i++) {
        if (acts & SIOT_LIMIT_ACT_RAISE(i)) {
            ESP_LOGW(TAG, "limit: %s (%ld.%02ld C, %ld %%RH)", s_limit_name[i], (long)(e->temp_c100 / 100),
                     (long)labs(e->temp_c100 % 100), (long)(e->rh_c100 / 100));
            siot_netcore_raise_event(SAFR_EVT_ALERT, s_limit_code[i], 0);
        }
        if (acts & SIOT_LIMIT_ACT_CLEAR(i)) {
            ESP_LOGI(TAG, "limit: %s ended", s_limit_name[i]);
            siot_netcore_raise_event(SAFR_EVT_OK, s_limit_code[i], 0);
        }
    }
}

static void limits_load(void)
{
    nvs_handle_t h;
    uint8_t a[SAFR_SET_LIMITS_LEN];
    size_t len = sizeof(a);
    siot_safr_limit_values_t v;
    if (nvs_open(LIMITS_NVS_NS, NVS_READONLY, &h) != ESP_OK) return;
    const esp_err_t err = nvs_get_blob(h, LIMITS_NVS_KEY, a, &len);
    nvs_close(h);
    if (err != ESP_OK || !siot_safr_set_limits_decode(a, len, &s_limits_rev, &v)) return;
    const siot_limits_cfg_t c = limits_cfg(&v);
    siot_sensing_limits_set(&s_limits, &c);
    ESP_LOGI(TAG, "limits (rev %u): flags 0x%02X, %d..%d (x0.1 C), %u..%u %%", s_limits_rev, v.flags, v.t_min_x10,
             v.t_max_x10, v.h_min, v.h_max);
}

static void limits_store(const uint8_t a[SAFR_SET_LIMITS_LEN])
{
    nvs_handle_t h;
    if (nvs_open(LIMITS_NVS_NS, NVS_READWRITE, &h) != ESP_OK) {
        ESP_LOGE(TAG, "limits: NVS open failed, kept in RAM only");
        return;
    }
    if (nvs_set_blob(h, LIMITS_NVS_KEY, a, SAFR_SET_LIMITS_LEN) != ESP_OK || nvs_commit(h) != ESP_OK) {
        ESP_LOGE(TAG, "limits: NVS write failed, kept in RAM only");
    }
    nvs_close(h);
}

/* Sensing task: a SET_LIMITS the rx task accepted. */
static void limits_apply_pending(const siot_sensor_env_t *e)
{
    uint8_t a[SAFR_SET_LIMITS_LEN];
    bool fresh;
    portENTER_CRITICAL(&s_limits_mux);
    fresh = s_limits_new;
    s_limits_new = false;
    memcpy(a, s_limits_args, sizeof(a));
    portEXIT_CRITICAL(&s_limits_mux);
    if (!fresh) return;
    siot_safr_limit_values_t v;
    if (!siot_safr_set_limits_decode(a, sizeof(a), &s_limits_rev, &v)) return; /* checked by the hook already */
    const siot_limits_cfg_t c = limits_cfg(&v);
    limits_act(siot_sensing_limits_set(&s_limits, &c), e);
    limits_store(a);
    ESP_LOGW(TAG, "new limits (rev %u): flags 0x%02X, %d..%d (x0.1 C), %u..%u %%", s_limits_rev, v.flags,
             v.t_min_x10, v.t_max_x10, v.h_min, v.h_max);
}

/* netcore's limits hook (link rx task): check, queue for the sensing task, answer. */
static uint8_t on_set_limits(const uint8_t *args, size_t alen, bool dup, uint8_t *detail, void *ctx)
{
    (void)ctx;
    if (dup) { /* the same frame again: the same answer, applied once */
        *detail = s_limits_last_detail;
        return s_limits_last_status;
    }
    uint16_t rev;
    siot_safr_limit_values_t v;
    uint8_t status = SAFR_ACK_OK;
    uint8_t d = SAFR_ACK_D_NONE;
    if (!siot_safr_set_limits_decode(args, alen, &rev, &v)) {
        status = SAFR_ACK_ERROR;
        d = SAFR_ACK_D_BAD_ARGS;
    } else {
        /* The HDC2080 measures both: every flag of §15.2 is a sensor this unit has. */
        portENTER_CRITICAL(&s_limits_mux);
        memcpy(s_limits_args, args, SAFR_SET_LIMITS_LEN);
        s_limits_new = true;
        portEXIT_CRITICAL(&s_limits_mux);
    }
    s_limits_last_status = status;
    s_limits_last_detail = d;
    *detail = d;
    return status;
}
/* What the frames carry, written by the sampling task and read by netcore's
 * task: single aligned words, no lock. */
static volatile int16_t s_temp_x10 = (int16_t)SAFR_NA_I16;
static volatile uint8_t s_humidity = SAFR_NA_U8;
static volatile uint8_t s_fault_flags;

static uint32_t now_s(void) { return (uint32_t)(esp_timer_get_time() / 1000000); }

static void env_hook(int16_t *temp_x10, uint8_t *humidity, uint8_t *fault_flags, void *ctx)
{
    (void)ctx;
    *temp_x10 = s_temp_x10;
    *humidity = s_humidity;
    *fault_flags = s_fault_flags;
}

static void act(uint32_t acts, const siot_sensor_env_t *e)
{
    const int t10 = e->ok ? (int)(e->temp_c100 / 10) : 0;
    if (acts & SIOT_SENSE_ACT_FAULT_SET) {
        ESP_LOGE(TAG, "SENSOR_FAULT: the temperature sensor does not answer");
        siot_netcore_raise_event(SAFR_EVT_TROUBLE, SAFR_EC_SENSOR_FAULT, SAFR_FC_TEMP_SENSOR);
    }
    if (acts & SIOT_SENSE_ACT_FAULT_CLEAR) {
        ESP_LOGW(TAG, "the temperature sensor answers again: RESTORE");
        siot_netcore_raise_event(SAFR_EVT_OK, SAFR_EC_RESTORE, SAFR_FC_TEMP_SENSOR);
    }
    if (acts & SIOT_SENSE_ACT_HEAT_ALARM) {
        ESP_LOGE(TAG, "HEAT_ALARM: %d.%d C (fixed, >= 57.0 C)", t10 / 10, t10 % 10);
        siot_netcore_raise_event(SAFR_EVT_ALARM, SAFR_EC_HEAT_ALARM, 0);
    }
    if (acts & SIOT_SENSE_ACT_RISE_ALARM) {
        ESP_LOGE(TAG, "HEAT_RISE_ALARM: 8.0 C or more within 60 s, now %d.%d C", t10 / 10, t10 % 10);
        siot_netcore_raise_event(SAFR_EVT_ALARM, SAFR_EC_HEAT_RISE, 0);
    }
    if (acts & SIOT_SENSE_ACT_HEAT_RESTORE) {
        ESP_LOGW(TAG, "temperature back below 54.0 C for 60 s: RESTORE (the alarm stays latched until RESET)");
        siot_netcore_raise_event(SAFR_EVT_OK, SAFR_EC_RESTORE, 0);
    }
    if (acts & SIOT_SENSE_ACT_WET_SET) {
        ESP_LOGE(TAG, "SENSOR_WET: humidity %ld.%02ld %%", (long)(e->rh_c100 / 100), (long)(e->rh_c100 % 100));
        siot_netcore_raise_event(SAFR_EVT_TROUBLE, SAFR_EC_SENSOR_WET, SAFR_FC_SENSOR_WET);
    }
    if (acts & SIOT_SENSE_ACT_WET_CLEAR) {
        ESP_LOGW(TAG, "humidity back below 95 %%: RESTORE");
        siot_netcore_raise_event(SAFR_EVT_OK, SAFR_EC_RESTORE, SAFR_FC_SENSOR_WET);
    }
}

/* The interrupt pin, seen from a unit that is awake: active low, held by the
 * sensor until its status register is read. */
static void watch_int_pin(void)
{
    static int s_last = 1;
    const int pin = siot_sensor_int_pin();
    if (pin < 0) return;
    const int level = gpio_get_level((gpio_num_t)pin);
    if (level == s_last) return;
    s_last = level;
    if (level == 0) {
        const uint8_t st = siot_sensor_int_status(); /* releases the pin */
        ESP_LOGW(TAG, "sensor interrupt: GPIO %d went LOW, status 0x%02X%s; pin after the read: %d", pin, st,
                 (st & SIOT_SENSOR_INT_TH) ? " (temperature-high)" : " (NOT temperature-high?)",
                 gpio_get_level((gpio_num_t)pin));
        s_last = gpio_get_level((gpio_num_t)pin);
    } else {
        ESP_LOGI(TAG, "sensor interrupt: GPIO %d released", pin);
    }
}

#if CONFIG_SIOT_SENSOR_BUS_DIAG
/* BENCH ONLY (docs/ota/before-production.md item 16): tell the LED that the
 * sensor works — SIOT_EVT_SENSOR_OK, one magenta fade of 1 s — once after a
 * start and again each time the sensor answers after a fault. "Works" = three
 * readings in a row that arrived and are not a register's end value (a data
 * line stuck low reads −40.5 °C / 0 %, stuck high 124.5 °C / 100 %). */
#define OK_CUE_READINGS 3

static void bench_ok_cue(uint32_t acts, const siot_sensor_env_t *e)
{
    static uint8_t s_good;
    static bool    s_shown;
    if (acts & (SIOT_SENSE_ACT_FAULT_SET | SIOT_SENSE_ACT_FAULT_CLEAR)) s_shown = false;
    if (!e->ok || e->temp_c100 <= -4000 || e->temp_c100 >= 12400) {
        s_good = 0;
        return;
    }
    if (s_good < OK_CUE_READINGS) s_good++;
    if (s_good < OK_CUE_READINGS || s_shown || siot_sensing_rules_fault(&s_rules)) return;
    s_shown = true;
    ESP_LOGW(TAG, "BENCH: the HDC2080 works (%d good readings in a row): magenta fade", OK_CUE_READINGS);
    siot_evbus_post(SIOT_EVT_SENSOR_OK, NULL, 0);
}
#endif

static void sensing_task(void *arg)
{
    (void)arg;
    uint32_t last_log = 0, last_arm = 0;
    TickType_t wake = xTaskGetTickCount();
    for (;;) {
        vTaskDelayUntil(&wake, pdMS_TO_TICKS(1000));
        const uint32_t t = now_s();
        siot_sensor_env_t e;
        siot_sensor_env_read(&e);
        const uint32_t acts = siot_sensing_rules_sample(&s_rules, t, SIOT_SENSE_TICK, e.ok, e.temp_c100, e.rh_c100);

        /* the frames first, so an event raised below carries this reading */
        if (e.ok) {
            s_temp_x10 = (int16_t)((e.temp_c100 + (e.temp_c100 >= 0 ? 5 : -5)) / 10);
            const int32_t rh = (e.rh_c100 + 50) / 100;
            s_humidity = (uint8_t)(rh < 0 ? 0 : rh > 100 ? 100 : rh);
        } else {
            s_temp_x10 = (int16_t)SAFR_NA_I16;
            s_humidity = SAFR_NA_U8;
        }
        s_fault_flags = (uint8_t)((siot_sensing_rules_fault(&s_rules) ? SAFR_FLT_TEMP_SENSOR : 0) |
                                  (siot_sensing_rules_wet(&s_rules) ? SAFR_FLT_SENSOR_WET : 0));
        if (acts) act(acts, &e);

        /* The user's limits (§15.5): never while the sensor is in fault or the unit in alarm. */
        limits_apply_pending(&e);
        const bool suspended = siot_sensing_rules_fault(&s_rules) || siot_netcore_alarm_active();
        const uint32_t lacts = siot_sensing_limits_sample(&s_limits, false, e.ok, suspended, e.temp_c100, e.rh_c100);
        if (lacts) limits_act(lacts, &e);

        watch_int_pin();
#if CONFIG_SIOT_SENSOR_BUS_DIAG
        bench_ok_cue(acts, &e);
#endif
#if CONFIG_SIOT_SENSING_DTR_TEST
        if (e.ok && t - last_arm >= REARM_EVERY_S) {
            last_arm = t;
            int32_t arm = e.temp_c100 + SIOT_SENSE_WAKE_MARGIN_C100;
            if (arm > SIOT_SENSE_HEAT_FIXED_C100) arm = SIOT_SENSE_HEAT_FIXED_C100;
            const uint8_t code = siot_sensing_th_code_floor(arm);
            const int32_t at = siot_sensing_th_code_c100(code);
            ESP_LOGW(TAG, "DTR test: threshold re-armed at code %u = %ld.%02ld C (reading %ld.%02ld C + 4.0): %s", code,
                     (long)(at / 100), (long)(at % 100), (long)(e.temp_c100 / 100), (long)(e.temp_c100 % 100),
                     esp_err_to_name(siot_sensor_heat_arm(code)));
        }
#else
        (void)last_arm;
#endif
        if (t - last_log >= LOG_EVERY_S) {
            last_log = t;
            if (e.ok) {
                ESP_LOGI(TAG, "%ld.%02ld C, %ld.%02ld %%RH%s%s", (long)(e.temp_c100 / 100), (long)(e.temp_c100 % 100),
                         (long)(e.rh_c100 / 100), (long)(e.rh_c100 % 100),
                         siot_sensing_rules_heat_alarm(&s_rules) ? " [HEAT ALARM]" : "",
                         siot_sensing_rules_wet(&s_rules) ? " [WET]" : "");
            } else {
                ESP_LOGW(TAG, "no reading%s", siot_sensing_rules_fault(&s_rules) ? " [SENSOR FAULT]" : "");
            }
        }
    }
}

esp_err_t siot_sensing_init(void)
{
    const esp_err_t err = siot_sensor_init();
    if (err != ESP_OK) return err;
    if (!siot_sensor_env_present()) return ESP_ERR_NOT_SUPPORTED;
    siot_sensing_rules_init(&s_rules, false, now_s());
    siot_sensing_limits_init(&s_limits, false);
    limits_load();
    siot_netcore_set_env_hook(env_hook, NULL);
    siot_netcore_set_limits_hook(on_set_limits, NULL);
    /* CAPS (§7.11 v3.17): this unit measures, so the board may send it limits. */
    siot_netcore_add_caps(SAFR_CAP_TEMPERATURE | SAFR_CAP_HUMIDITY);
    ESP_LOGI(TAG, "heat and humidity rules on (%s): 57.0 C fixed, 8.0 C in 60 s, 99.7 %%RH", siot_sensor_backend());
    return xTaskCreate(sensing_task, "sensing", 4096, NULL, 4, NULL) == pdPASS ? ESP_OK : ESP_ERR_NO_MEM;
}
