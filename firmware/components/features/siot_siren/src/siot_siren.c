/* The unit's side of siot_siren: siot_netcore hands it SOUND / SILENCE / RESET
 * (link rx task), a 50 ms timer drives the pattern on the product's `sounder`
 * pin and ends a timed sound, and every change of what it plays goes into the
 * unit's HEARTBEAT (OUT_STATE bits 4–6, one extra beat at once) and the log.
 * A siren told to sound (evacuate or alert, for any time — never the test
 * chirp) is a unit in ALARM (v3.19 §14.13): it raises ALARM SOUNDER_ON.
 * v3.21: how that alarm ends follows the sound. "Until the rearme" (SOUND
 * with no time) latches like any alarm, kept until its RESET. A sound with a
 * time ("por um tempo", or the lease of "enquanto durar") is an alarm for as
 * long as it rings: when it goes silent — its time ran out, SOUND off,
 * SILENCE — the unit ends that alarm itself (EVENT OK SOUNDER_ON).
 * The status LED is never touched: the LED language is siot_ui_led's alone —
 * it is told what the sounder plays (SIOT_EVT_SOUNDER) and blinks red fast
 * while it rings. */
#include "siot_siren.h"

#include "esp_log.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"

#include "siot_board_def.h"
#include "siot_evbus.h"
#include "siot_hal_gpio.h"
#include "siot_netcore.h"
#include "siot_safr.h"
#include "siot_siren_logic.h"

static const char *TAG = "siren";

#define TICK_US (50 * 1000) /* half of the shortest pulse (the chirp's 0.1 s) */

#define PRODUCT_SIREN  0x0201
#define PRODUCT_DEVKIT 0x02FF /* every bench devkit is a detector and a siren until the siren PCB exists */

_Static_assert(SIOT_SIREN_OFF == SAFR_SOUND_OFF && SIOT_SIREN_EVACUATE == SAFR_SOUND_EVACUATE &&
               SIOT_SIREN_ALERT == SAFR_SOUND_ALERT && SIOT_SIREN_CHIRP == SAFR_SOUND_CHIRP,
               "the sounder's modes are the SOUND MODEs of the wire");

static siot_siren_t       s_siren;
static SemaphoreHandle_t  s_lock;       /* s_siren, the pin and the timer */
static esp_timer_handle_t s_timer;
static int                s_pin = SIOT_PIN_NONE;
static uint8_t            s_last_status = SAFR_ACK_OK; /* the answer to the last SOUND, for its repeats */
static uint8_t            s_last_detail = SAFR_ACK_D_NONE;
static bool               s_held;       /* a sound "until the rearme" was taken since the last RESET: the alarm stays */

static int64_t now_ms(void) { return esp_timer_get_time() / 1000; }

static const char *mode_name(uint8_t mode)
{
    switch (mode) {
    case SIOT_SIREN_EVACUATE: return "EVACUATE (temporal-3)";
    case SIOT_SIREN_ALERT:    return "ALERT (continuous)";
    case SIOT_SIREN_CHIRP:    return "CHIRP (test)";
    default:                  return "silent";
    }
}

/* lock held: the pin and the timer follow the state. */
static void drive(void)
{
    siot_hal_gpio_write(s_pin, siot_siren_pin(&s_siren, now_ms()) ? 1 : 0);
    const bool playing = s_siren.mode != SIOT_SIREN_OFF;
    if (playing && !esp_timer_is_active(s_timer)) esp_timer_start_periodic(s_timer, TICK_US);
    if (!playing && esp_timer_is_active(s_timer)) esp_timer_stop(s_timer);
}

/* lock held: what it plays changed. */
static void changed(const char *why)
{
    ESP_LOGW(TAG, "sounder: %s (%s)%s", mode_name(s_siren.mode), why, s_pin == SIOT_PIN_NONE ? " — no sounder pin on this model: state only" : "");
    siot_netcore_set_out_state(SAFR_OUT_SOUND_MASK, (uint8_t)(s_siren.mode << SAFR_OUT_SOUND_SHIFT));
    const siot_evt_sounder_t ev = {.mode = s_siren.mode};
    siot_evbus_post(SIOT_EVT_SOUNDER, &ev, sizeof(ev));
    /* v3.21: an alarm sound that was not "until the rearme" is over — so is
     * the alarm it raised. (Nothing happens when the unit's alarm is another
     * one, or none.) */
    const bool ringing = s_siren.mode == SIOT_SIREN_EVACUATE || s_siren.mode == SIOT_SIREN_ALERT;
    siot_netcore_end_alarm(SAFR_EC_SOUNDER_ON, !ringing && !s_held);
}

/* esp_timer task, every 50 ms while it plays. */
static void on_tick(void *arg)
{
    (void)arg;
    xSemaphoreTake(s_lock, portMAX_DELAY);
    if (siot_siren_tick(&s_siren, now_ms())) changed("its time ran out");
    drive();
    xSemaphoreGive(s_lock);
}

/* siot_netcore's sounder hook (link rx task). */
static uint8_t on_command(uint8_t cmd, const uint8_t *args, size_t alen, bool dup, uint8_t *detail, void *ctx)
{
    (void)ctx;
    if (cmd != SAFR_CMD_SOUND) { /* SILENCE / RESET */
        xSemaphoreTake(s_lock, portMAX_DELAY);
        if (cmd == SAFR_CMD_RESET) s_held = false; /* the rearme: netcore dropped the latch already */
        if (siot_siren_stop(&s_siren)) changed(cmd == SAFR_CMD_RESET ? "RESET" : "SILENCE");
        drive();
        xSemaphoreGive(s_lock);
        *detail = SAFR_ACK_D_NONE;
        return SAFR_ACK_OK;
    }
    if (dup) { /* the same frame again: the same answer, applied once */
        *detail = s_last_detail;
        return s_last_status;
    }
    uint8_t mode = 0;
    uint16_t seconds = 0;
    uint8_t status = SAFR_ACK_OK;
    uint8_t d = SAFR_ACK_D_NONE;
    if (!siot_safr_sound_decode(args, alen, &mode, &seconds)) {
        status = SAFR_ACK_ERROR;
        d = SAFR_ACK_D_BAD_ARGS;
    } else {
        bool alarm = false;
        xSemaphoreTake(s_lock, portMAX_DELAY);
        const bool alarm_sound = mode == SIOT_SIREN_EVACUATE || mode == SIOT_SIREN_ALERT;
        /* "Until the rearme", and it is what the sounder will play (an
         * evacuation until the rearme takes nothing less: then it is held
         * already). Noted before the state changes: changed() reads it. */
        const bool takes = !(s_siren.mode == SIOT_SIREN_EVACUATE && !s_siren.timed && mode != SIOT_SIREN_EVACUATE);
        if (alarm_sound && seconds == 0 && takes) s_held = true;
        const bool held = s_held;
        const siot_siren_res_t res = siot_siren_sound(&s_siren, mode, seconds, now_ms());
        if (res == SIOT_SIREN_CHANGED) {
            alarm = alarm_sound;
            changed(seconds ? "SOUND, timed" : "SOUND");
        } else if (s_siren.mode != mode) {
            ESP_LOGW(TAG, "SOUND {%u, %u s} ignored: evacuating until the rearme", mode, seconds);
        } else {
            ESP_LOGI(TAG, "SOUND {%u, %u s}: the same mode again", mode, seconds);
        }
        drive();
        xSemaphoreGive(s_lock);
        /* A unit already in alarm (its own detector, or an earlier sound not yet
         * rearmed) keeps the alarm it has: one latch, one cause. v3.21: the
         * ALARM says how it ends (FAULT_CODE) — and a sound "until the rearme"
         * that follows a timed one says it again, now held. */
        const uint8_t how = held ? SAFR_SOUNDER_UNTIL_RESET : SAFR_SOUNDER_WITH_SOUND;
        uint8_t was = 0;
        if (alarm && !siot_netcore_alarm_active()) {
            siot_netcore_raise_event(SAFR_EVT_ALARM, SAFR_EC_SOUNDER_ON, how);
        } else if (alarm_sound && held && siot_netcore_alarm_is(SAFR_EC_SOUNDER_ON, &was) &&
                   was == SAFR_SOUNDER_WITH_SOUND) {
            siot_netcore_raise_event(SAFR_EVT_ALARM, SAFR_EC_SOUNDER_ON, SAFR_SOUNDER_UNTIL_RESET);
        }
    }
    s_last_status = status;
    s_last_detail = d;
    *detail = d;
    return status;
}

esp_err_t siot_siren_init(void)
{
    const uint16_t product = siot_board_def_product();
    if (product != PRODUCT_SIREN && product != PRODUCT_DEVKIT) return ESP_ERR_NOT_SUPPORTED;

    siot_siren_reset(&s_siren); /* a restart starts silent */
    s_lock = xSemaphoreCreateMutex();
    if (s_lock == NULL) return ESP_ERR_NO_MEM;
    const esp_timer_create_args_t targs = {.callback = on_tick, .name = "siren"};
    esp_err_t err = esp_timer_create(&targs, &s_timer);
    if (err != ESP_OK) return err;

    s_pin = siot_board_def()->sounder;
    if (s_pin != SIOT_PIN_NONE) {
        err = siot_hal_gpio_output_init(s_pin, 0);
        if (err != ESP_OK) {
            ESP_LOGE(TAG, "sounder pin GPIO %d: %s — state only", s_pin, esp_err_to_name(err));
            s_pin = SIOT_PIN_NONE;
        }
    }
    siot_netcore_set_sounder_hook(on_command, NULL);
    siot_netcore_set_out_state(SAFR_OUT_SOUND_MASK, 0);
    siot_netcore_add_caps(SAFR_CAP_SOUNDER); /* §7.11: the board may send it SOUND */
    if (s_pin != SIOT_PIN_NONE) ESP_LOGI(TAG, "sounder on GPIO %d (product 0x%04X), silent", s_pin, product);
    else ESP_LOGW(TAG, "sounder (product 0x%04X): no `sounder` pin in the pin map — the state is kept and reported, nothing is driven", product);
    return ESP_OK;
}
