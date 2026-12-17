/* HDC2080 temperature / humidity sensor (TI SNAS678C, docs/datasheets/hdc2080.pdf).
 *
 * How it is run (docs/phases-development/phase5-heat-humidity-sensing-brief.md §5.1):
 *   - auto measurement, 1 sample per second, 14 bit both: the sensor converts by
 *     itself, also while a battery unit sleeps; a read only fetches the result;
 *   - interrupt: TEMPERATURE-HIGH ONLY (see siot_sensor.h for why), latched until
 *     register 0x04 is read, ACTIVE LOW — the ESP32-S3 has one ext1 wake level
 *     for all its pins (no SOC_PM_SUPPORT_EXT1_WAKEUP_MODE_PER_PIN) and the
 *     button already wakes on low;
 *   - every register is volatile: the configuration is read back on a schedule
 *     and a sensor that lost it fails that reading (→ SENSOR_FAULT upstream)
 *     and is configured again.
 *
 * The level shifter (PCA9306, pin i2c_en) is opened ONCE, at start, and stays
 * open while the unit is awake, on every unit (the 3.3 V development unit has
 * nothing on that pin, brief §9). It is not closed between two exchanges: on
 * the first 1.8 V board the enable takes more than 50 ms to rise after having
 * been low (bench, 2026-12-09), so a shifter closed after every exchange made
 * every reading fail. The start waits until the sensor answers, not a fixed
 * time. A deep sleep resets the pin: the shifter is closed while a unit sleeps.
 *
 * CONFIG_SIOT_SENSOR_BUS_DIAG (bench, set by hand; no build turns it on): a numbered
 * check of the bus at every start ("DIAG n/6" lines) and one line per reading,
 * for the first 1.8 V boards. It adds 300 ms to the start (the enable is held
 * low first, to time its rise from rest).
 */
#include "sensor_backend.h"

#include "sdkconfig.h"

#if !CONFIG_SIOT_SENSOR_MOCK

#include "driver/gpio.h"
#include "esp_adc/adc_cali.h"
#include "esp_adc/adc_cali_scheme.h"
#include "esp_adc/adc_oneshot.h"
#include "driver/i2c_master.h"
#include "esp_log.h"
#include "esp_rom_sys.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"

#include "siot_board_def.h"

static const char *TAG = "hdc2080";

#define REG_DATA        0x00 /* T low, T high, RH low, RH high — LSB first, one read */
#define REG_INT_STATUS  0x04
#define REG_INT_ENABLE  0x07
#define REG_TH          0x0B /* temperature threshold high, 8 bit */
#define REG_CONFIG      0x0E
#define REG_MEAS        0x0F
#define REG_ID          0xFC /* manufacturer low, high, device low, high */

#define INT_ENABLE_TH_ONLY 0x40 /* TH_ENABLE; DRDY, TL, HH, HL off */
/* AMM = 101 (1 Hz), heater off, DRDY/INT_EN = 1, INT_POL = 0 (active low), INT_MODE = 0 (latched) */
#define CONFIG_VALUE       0x54
/* The DTR wake check (siot_sensor_use_drdy_wake, battery image): DRDY_ENABLE alone, and
 * AMM = 011 (one sample every 10 s), DRDY/INT_EN = 1, INT_POL = 1 (active HIGH), INT_MODE = 0 */
#define INT_ENABLE_DRDY    0x80
#define CONFIG_DRDY        0x36
#define CONFIG_SOFT_RESET  0x80
#define MEAS_14BIT_BOTH    0x00 /* 14 bit T, 14 bit RH, humidity + temperature */
#define MEAS_TRIGGER       0x01 /* starts the conversions (and the auto mode) */

#define TH_CODE_57C        151  /* 56.83 °C: the last step at or below 57.0 °C */
#define I2C_HZ             100000
#define XFER_TIMEOUT_MS    50
#define SHIFTER_SETTLE_US  1000 /* a shifter that opens at once: the first try comes this soon */
#define SHIFTER_POLL_MS    10   /* then one try every 10 ms ... */
#define SHIFTER_OPEN_MAX_MS 500 /* ... for at most this long */
#define POWER_UP_US        3000 /* datasheet §8.5.2: ready at most 3 ms after power-up / reset */
#define READBACK_EVERY     30   /* readings between two configuration read-backs */

static const uint8_t ADDRS[] = {0x40, 0x41}; /* ADDR to GND or open / ADDR to VDD */

static i2c_master_bus_handle_t s_bus;
static i2c_master_dev_handle_t s_dev;
static int     s_en_pin = SIOT_PIN_NONE;
static int     s_int_pin = SIOT_PIN_NONE;
static bool    s_present;      /* the model has a sensor bus */
static bool    s_found;        /* an HDC2080 answered with its identity */
static uint8_t s_th_code = TH_CODE_57C;
static uint8_t s_since_readback;
static uint8_t s_want_ie = INT_ENABLE_TH_ONLY, s_want_cfg = CONFIG_VALUE;
static bool    s_drdy;         /* DRDY on an active-high pin instead of the temperature threshold */
static uint8_t s_addr;         /* where the sensor answered */
static int     s_open_ms = -1; /* level-shifter enable to first answer, at start */
static siot_sensor_dtr_t s_dtr; /* what hdc2080_init found, for the caller's log */
static uint32_t s_reads_ok, s_reads_failed, s_config_lost; /* since boot, for the logs */

/* The interrupt wire: its digital level and its voltage (ADC), pull-down on.
 * The ADC driver turns the pulls and the digital input off, so they are set after it. */
static void int_pin_sample(int *level, int *mv)
{
    *level = -1;
    *mv = -1;
    if (s_int_pin == SIOT_PIN_NONE) return;
    adc_unit_t unit;
    adc_channel_t ch;
    adc_oneshot_unit_handle_t adc = NULL;
    adc_cali_handle_t cali = NULL;
    if (adc_oneshot_io_to_channel(s_int_pin, &unit, &ch) == ESP_OK) {
        const adc_oneshot_unit_init_cfg_t ucfg = {.unit_id = unit};
        const adc_oneshot_chan_cfg_t ccfg = {.atten = ADC_ATTEN_DB_12, .bitwidth = ADC_BITWIDTH_DEFAULT};
        const adc_cali_curve_fitting_config_t kcfg = {
            .unit_id = unit, .chan = ch, .atten = ADC_ATTEN_DB_12, .bitwidth = ADC_BITWIDTH_DEFAULT};
        if (adc_oneshot_new_unit(&ucfg, &adc) != ESP_OK) adc = NULL;
        else if (adc_oneshot_config_channel(adc, ch, &ccfg) != ESP_OK ||
                 adc_cali_create_scheme_curve_fitting(&kcfg, &cali) != ESP_OK) cali = NULL;
    }
    const gpio_config_t in = {.pin_bit_mask = 1ULL << s_int_pin, .mode = GPIO_MODE_INPUT,
                              .pull_down_en = GPIO_PULLDOWN_ENABLE};
    gpio_config(&in);
    esp_rom_delay_us(500);
    if (cali != NULL) {
        int sum = 0, n = 0;
        for (int i = 0; i < 16; i++) {
            int v;
            if (adc_oneshot_get_calibrated_result(adc, cali, ch, &v) == ESP_OK) { sum += v; n++; }
        }
        if (n > 0) *mv = sum / n;
        adc_cali_delete_scheme_curve_fitting(cali);
    }
    if (adc != NULL) adc_oneshot_del_unit(adc);
    *level = gpio_get_level((gpio_num_t)s_int_pin);
}

static void shifter_set(int level)
{
    if (s_en_pin != SIOT_PIN_NONE) gpio_set_level((gpio_num_t)s_en_pin, level);
}

/* Opens the level shifter and waits until a sensor address answers: the time
 * the enable takes to rise depends on the board (more than 50 ms on the first
 * 1.8 V board), so it is measured, not assumed. Leaves the shifter OPEN.
 * Returns the milliseconds it took, -1 when nothing answered in
 * SHIFTER_OPEN_MAX_MS. Task context (it sleeps between two tries). */
static int shifter_open_wait(void)
{
    const int64_t t0 = esp_timer_get_time();
    shifter_set(1);
    esp_rom_delay_us(SHIFTER_SETTLE_US + POWER_UP_US);
    for (;;) {
        for (size_t i = 0; i < sizeof(ADDRS); i++) {
            const esp_err_t err = i2c_master_probe(s_bus, ADDRS[i], XFER_TIMEOUT_MS);
            if (err == ESP_ERR_TIMEOUT) i2c_master_bus_reset(s_bus);
            if (err != ESP_OK) continue;
            const int took_ms = (int)((esp_timer_get_time() - t0) / 1000);
            /* A slow enable: the first answer comes while it is still rising.
             * Half of that time again before the first real exchange. */
            if (took_ms > SHIFTER_POLL_MS) vTaskDelay(pdMS_TO_TICKS(took_ms / 2) + 1);
            return took_ms;
        }
        if (esp_timer_get_time() - t0 >= (int64_t)SHIFTER_OPEN_MAX_MS * 1000) return -1;
        vTaskDelay(pdMS_TO_TICKS(SHIFTER_POLL_MS));
    }
}

/* shifter open */
static esp_err_t reg_write(uint8_t reg, uint8_t value)
{
    const uint8_t buf[2] = {reg, value};
    return i2c_master_transmit(s_dev, buf, sizeof(buf), XFER_TIMEOUT_MS);
}

/* shifter open */
static esp_err_t reg_read(uint8_t reg, uint8_t *out, size_t len)
{
    return i2c_master_transmit_receive(s_dev, &reg, 1, out, len, XFER_TIMEOUT_MS);
}

/* shifter open. The four registers this driver owns, as it wants them? */
static bool config_matches(void)
{
    uint8_t ie, th, cfg;
    if (reg_read(REG_INT_ENABLE, &ie, 1) != ESP_OK || reg_read(REG_TH, &th, 1) != ESP_OK ||
        reg_read(REG_CONFIG, &cfg, 1) != ESP_OK) {
        return false;
    }
    return ie == s_want_ie && th == s_th_code && (cfg & (uint8_t)~CONFIG_SOFT_RESET) == s_want_cfg;
}

/* shifter open */
static esp_err_t configure(void)
{
    esp_err_t err;
    if ((err = reg_write(REG_TH, s_th_code)) != ESP_OK) return err;
    if ((err = reg_write(REG_INT_ENABLE, s_want_ie)) != ESP_OK) return err;
    if ((err = reg_write(REG_CONFIG, s_want_cfg)) != ESP_OK) return err;
    if ((err = reg_write(REG_MEAS, MEAS_14BIT_BOTH | MEAS_TRIGGER)) != ESP_OK) return err;
    uint8_t status;
    reg_read(REG_INT_STATUS, &status, 1); /* a stale latch from before: released */
    return ESP_OK;
}

/* shifter open: an HDC2080 at `addr`? */
static bool identify(uint8_t addr)
{
    if (i2c_master_probe(s_bus, addr, XFER_TIMEOUT_MS) != ESP_OK) return false;
    const i2c_device_config_t dev = {
        .dev_addr_length = I2C_ADDR_BIT_LEN_7,
        .device_address = addr,
        .scl_speed_hz = I2C_HZ,
    };
    if (i2c_master_bus_add_device(s_bus, &dev, &s_dev) != ESP_OK) return false;
    uint8_t id[4] = {0};
    const esp_err_t err = reg_read(REG_ID, id, sizeof(id));
    if (err == ESP_OK && id[0] == 0x49 && id[1] == 0x54 && id[2] == 0xD0 && id[3] == 0x07) {
        return true;
    }
    /* Something acknowledged the address and is not an HDC2080, or the bytes arrived damaged. */
    ESP_LOGE(TAG, "0x%02X answers, but not as an HDC2080: identity read %s, bytes %02X %02X %02X %02X"
                  " (expected 49 54 D0 07). All FF / all 00 = the data line is not following the sensor"
                  " (level shifter, pull-up on the 1.8 V side)", addr, esp_err_to_name(err), id[0], id[1], id[2], id[3]);
    i2c_master_bus_rm_device(s_dev);
    s_dev = NULL;
    return false;
}

#if CONFIG_SIOT_SENSOR_BUS_DIAG

static const char *probe_text(esp_err_t err)
{
    switch (err) {
    case ESP_OK:            return "ANSWERED";
    case ESP_ERR_NOT_FOUND: return "no answer (NACK)";
    case ESP_ERR_TIMEOUT:   return "BUS STUCK (timeout)";
    default:                return esp_err_to_name(err);
    }
}

/* bus as the caller left it */
static esp_err_t diag_probe(uint8_t addr)
{
    const esp_err_t err = i2c_master_probe(s_bus, addr, XFER_TIMEOUT_MS);
    if (err == ESP_ERR_TIMEOUT) i2c_master_bus_reset(s_bus); /* free the bus for the next step */
    return err;
}

static void diag_lines(const siot_board_def_t *bd, const char *when, int *sda, int *scl)
{
    *sda = gpio_get_level((gpio_num_t)bd->i2c_sda);
    *scl = gpio_get_level((gpio_num_t)bd->i2c_scl);
    ESP_LOGI(TAG, "         idle lines, %s: SDA(GPIO %d) = %d, SCL(GPIO %d) = %d (both must be 1)", when,
             bd->i2c_sda, *sda, bd->i2c_scl, *scl);
}

/* The bus exists, the enable is low. Leaves the shifter OPEN (as shifter_open_wait). */
static void diag_bus(const siot_board_def_t *bd)
{
    int sda, scl;
    ESP_LOGW(TAG, "DIAG ---- HDC2080 bus check (bench build, CONFIG_SIOT_SENSOR_BUS_DIAG) ----");
    ESP_LOGI(TAG, "DIAG 1/6 pins: SDA GPIO %d, SCL GPIO %d, level-shifter enable GPIO %d, interrupt GPIO %d;"
                  " supply taken as %d mV; model %s", bd->i2c_sda, bd->i2c_scl, s_en_pin, s_int_pin,
             CONFIG_SIOT_SENSOR_SUPPLY_MV, bd->model);
    if (s_en_pin == SIOT_PIN_NONE) {
        ESP_LOGE(TAG, "DIAG 1/6 FAIL: this model has no level-shifter enable pin in tools/pinmap/pinmap.yaml");
    }

    /* 2: shifter closed. The ESP32 side must idle high and the sensor must be out of reach. */
    ESP_LOGI(TAG, "DIAG 2/6 level shifter CLOSED (GPIO %d = 0):", s_en_pin);
    diag_lines(bd, "shifter closed", &sda, &scl);
    if (!sda || !scl) {
        ESP_LOGE(TAG, "DIAG 2/6 FAIL: a line is low on the ESP32 side with the shifter closed:"
                      " short to ground, or no pull-up to 3.3 V on that line");
    }
    bool closed_answer = false;
    for (size_t i = 0; i < sizeof(ADDRS); i++) {
        const esp_err_t err = diag_probe(ADDRS[i]);
        ESP_LOGI(TAG, "         probe 0x%02X: %s", ADDRS[i], probe_text(err));
        if (err == ESP_OK) closed_answer = true;
    }
    if (closed_answer) {
        ESP_LOGW(TAG, "DIAG 2/6 WARNING: the sensor answers with the shifter CLOSED: GPIO %d does not gate the"
                      " bus (enable held high on the board, shifter bypassed, or another pin is the enable)", s_en_pin);
    } else if (sda && scl) {
        ESP_LOGI(TAG, "DIAG 2/6 ok: lines idle high, nothing answers with the shifter closed");
    }

    /* 3: shifter open. Both sides are joined: the 1.8 V side can now pull the lines down. */
    ESP_LOGI(TAG, "DIAG 3/6 level shifter OPEN (GPIO %d = 1):", s_en_pin);
    shifter_set(1);
    esp_rom_delay_us(SHIFTER_SETTLE_US + POWER_UP_US);
    diag_lines(bd, "shifter open", &sda, &scl);
    if (!sda || !scl) {
        ESP_LOGE(TAG, "DIAG 3/6 FAIL: a line went low when the shifter opened: the 1.8 V side holds it down"
                      " (1.8 V rail missing, no pull-up on the sensor side, or a chip on that side stuck)");
    } else {
        ESP_LOGI(TAG, "DIAG 3/6 ok: lines stay high with both sides joined");
    }
    shifter_set(0);

    /* 4: how long after the enable does the sensor answer, starting from rest? */
    vTaskDelay(pdMS_TO_TICKS(300)); /* closed long enough for the enable to fall back */
    const int took_ms = shifter_open_wait();
    if (took_ms < 0) {
        ESP_LOGE(TAG, "DIAG 4/6 FAIL: no HDC2080 at 0x40 or 0x41, even %d ms after the enable. With steps 2 and 3"
                      " ok the wires are alive and the sensor is silent: check its 1.8 V supply, the shifter's"
                      " two reference voltages, and SDA / SCL not swapped", SHIFTER_OPEN_MAX_MS);
    } else if (took_ms > SHIFTER_POLL_MS) {
        ESP_LOGW(TAG, "DIAG 4/6 WARNING: the sensor answers only %d ms after the enable (after 300 ms closed): the"
                      " enable rises slowly on this board. The driver waited for it, and keeps the shifter open"
                      " from here on", took_ms);
    } else {
        ESP_LOGI(TAG, "DIAG 4/6 ok: the sensor answers %d ms after the enable", took_ms);
    }

    /* 5: everything on the bus (the smoke sensor shares it on the detector PCB). */
    int found = 0;
    for (uint8_t a = 0x08; a <= 0x77; a++) {
        const esp_err_t err = i2c_master_probe(s_bus, a, XFER_TIMEOUT_MS);
        if (err == ESP_OK) {
            found++;
            ESP_LOGI(TAG, "DIAG 5/6 scan: a chip answers at 0x%02X%s", a,
                     (a == 0x40 || a == 0x41) ? " (HDC2080 address)" : "");
        } else if (err == ESP_ERR_TIMEOUT) {
            i2c_master_bus_reset(s_bus);
            ESP_LOGE(TAG, "DIAG 5/6 scan stopped at 0x%02X: bus stuck (timeout)", a);
            break;
        }
    }
    ESP_LOGI(TAG, "DIAG 5/6 scan 0x08..0x77 done: %d chip(s) answered", found);
}

/* bus open, the sensor found and configured (or its configuration kept). */
static void diag_sensor(uint8_t addr)
{
    uint8_t ie = 0, th = 0, cfg = 0, meas = 0, st = 0;
    const esp_err_t e1 = reg_read(REG_INT_ENABLE, &ie, 1), e2 = reg_read(REG_TH, &th, 1),
                    e3 = reg_read(REG_CONFIG, &cfg, 1), e4 = reg_read(REG_MEAS, &meas, 1);
    const bool regs_ok = e1 == ESP_OK && e2 == ESP_OK && e3 == ESP_OK && e4 == ESP_OK && ie == s_want_ie &&
                         th == s_th_code && (cfg & (uint8_t)~CONFIG_SOFT_RESET) == s_want_cfg;
    ESP_LOGI(TAG, "DIAG 6/6 sensor at 0x%02X, registers read back: 0x07 = 0x%02X (want 0x%02X), 0x0B = 0x%02X"
                  " (want 0x%02X), 0x0E = 0x%02X (want 0x%02X), 0x0F = 0x%02X (want 0x%02X while measuring)", addr, ie,
             s_want_ie, th, s_th_code, cfg, s_want_cfg, meas, MEAS_14BIT_BOTH | MEAS_TRIGGER);
    if (!regs_ok) {
        ESP_LOGE(TAG, "DIAG 6/6 FAIL: the registers do not hold what was written (reads: %s %s %s %s):"
                      " writes or reads are being damaged on the way", esp_err_to_name(e1), esp_err_to_name(e2),
                 esp_err_to_name(e3), esp_err_to_name(e4));
    }
    if (s_int_pin == SIOT_PIN_NONE || s_drdy) return; /* below: the active-low idle level */

    /* The interrupt wire: now driven by the sensor, idle = HIGH at the sensor's
     * own supply. Read the status first so that no latched interrupt holds it low. */
    const esp_err_t es = reg_read(REG_INT_STATUS, &st, 1);
    esp_rom_delay_us(1000);
    int highs = 0;
    for (int i = 0; i < 50; i++) {
        highs += gpio_get_level((gpio_num_t)s_int_pin);
        esp_rom_delay_us(1000);
    }
    ESP_LOGI(TAG, "DIAG 6/6 interrupt wire GPIO %d: status register 0x%02X (%s), then 50 samples in 50 ms: %d high,"
                  " %d low (idle = all high)", s_int_pin, st, esp_err_to_name(es), highs, 50 - highs);
    if (highs == 50) {
        ESP_LOGI(TAG, "DIAG 6/6 ok: the sensor's idle level reaches the ESP32 as a clean HIGH");
    } else if (highs == 0) {
        ESP_LOGE(TAG, "DIAG 6/6 FAIL: GPIO %d reads LOW with no interrupt pending. Measure it with a multimeter:"
                      " about 1.8 V = the wire is not level-shifted and the ESP32 does not see 1.8 V as a high;"
                      " about 0 V = something holds it low (the smoke sensor shares this wire)", s_int_pin);
    } else {
        ESP_LOGE(TAG, "DIAG 6/6 FAIL: GPIO %d flickers between high and low while idle: a level in between,"
                      " typical of a 1.8 V high on a 3.3 V input (no level shifter on this wire)", s_int_pin);
    }
}

#endif /* CONFIG_SIOT_SENSOR_BUS_DIAG */

esp_err_t hdc2080_init(void)
{
    const siot_board_def_t *bd = siot_board_def();
    if (bd->i2c_sda == SIOT_PIN_NONE || bd->i2c_scl == SIOT_PIN_NONE) {
        ESP_LOGI(TAG, "model %s has no sensor bus: no temperature / humidity", bd->model);
        return ESP_ERR_NOT_FOUND;
    }
    s_present = true;
    s_en_pin = bd->i2c_en;
    s_int_pin = bd->sensor_int;

    if (s_en_pin != SIOT_PIN_NONE) {
        /* input too with the DTR check: its log reads the pin back */
        const gpio_config_t en = {.pin_bit_mask = 1ULL << s_en_pin,
                                  .mode = s_drdy ? GPIO_MODE_INPUT_OUTPUT : GPIO_MODE_OUTPUT};
        gpio_config(&en);
        gpio_set_level((gpio_num_t)s_en_pin, 0);
    }
    if (s_drdy) {
        int_pin_sample(&s_dtr.level_closed, &s_dtr.mv_closed); /* as it was asleep: the shifter still closed */
    } else if (s_int_pin != SIOT_PIN_NONE) {
        /* Active low, push-pull at the sensor; the pull-up keeps the line idle
         * while the sensor's pin is still floating (before it is configured). */
        const gpio_config_t in = {.pin_bit_mask = 1ULL << s_int_pin, .mode = GPIO_MODE_INPUT,
                                  .pull_up_en = GPIO_PULLUP_ENABLE};
        gpio_config(&in);
    }

    const i2c_master_bus_config_t bus = {
        .i2c_port = -1,
        .sda_io_num = (gpio_num_t)bd->i2c_sda,
        .scl_io_num = (gpio_num_t)bd->i2c_scl,
        .clk_source = I2C_CLK_SRC_DEFAULT,
        .glitch_ignore_cnt = 7,
        .flags.enable_internal_pullup = true, /* the PCB has its own; these only help a bare breakout */
    };
    esp_err_t err = i2c_new_master_bus(&bus, &s_bus);
    if (err != ESP_OK) {
        ESP_LOGE(TAG, "I2C bus on SDA %d / SCL %d: %s", bd->i2c_sda, bd->i2c_scl, esp_err_to_name(err));
        return err;
    }

#if CONFIG_SIOT_SENSOR_BUS_DIAG
    diag_bus(bd);
#else
    const int took_ms = shifter_open_wait();
    s_open_ms = took_ms;
    if (took_ms > SHIFTER_POLL_MS) {
        ESP_LOGW(TAG, "the sensor answered only %d ms after the level-shifter enable (GPIO %d)", took_ms, s_en_pin);
    }
#endif
    uint8_t addr = 0;
    for (size_t i = 0; i < sizeof(ADDRS) && !s_found; i++) {
        if (identify(ADDRS[i])) { s_found = true; addr = ADDRS[i]; }
    }
    if (!s_found) {
        shifter_set(0);
        ESP_LOGE(TAG, "no HDC2080 at 0x40 or 0x41 (SDA %d, SCL %d, enable %d): SENSOR_FAULT", bd->i2c_sda,
                 bd->i2c_scl, s_en_pin);
        return ESP_OK; /* present but not answering: every read fails, the rules raise the fault */
    }
    s_dtr.found = true;
    s_addr = addr;
    if (s_drdy) { /* before anything reads the data or the status: both release the pin */
        int_pin_sample(&s_dtr.level_open, &s_dtr.mv_open);
        s_dtr.status_ok = reg_read(REG_INT_STATUS, &s_dtr.status, 1) == ESP_OK;
    }
    /* A battery unit waking from deep sleep finds the sensor as it left it,
     * still measuring: leave it alone (a reconfiguration would also drop a
     * latched interrupt before anyone read it). Anything else: configure. */
    s_dtr.config_kept = config_matches();
    if (s_drdy) {
        err = s_dtr.config_kept ? ESP_OK : configure();
        ESP_LOGI(TAG, "HDC2080 at 0x%02X: data-ready every 10 s, pin active HIGH (0x07 = 0x%02X, 0x0E = 0x%02X): %s", addr,
                 s_want_ie, s_want_cfg, s_dtr.config_kept ? "configuration kept" : esp_err_to_name(err));
        s_dtr.config_ok = err == ESP_OK && config_matches();
    } else if (s_dtr.config_kept) {
        ESP_LOGI(TAG, "HDC2080 at 0x%02X: configuration kept (1 Hz, TH only, threshold code %u)", addr, s_th_code);
    } else {
        err = configure();
        ESP_LOGI(TAG, "HDC2080 at 0x%02X: configured 1 Hz, 14 bit, interrupt = temperature-high only, active low,"
                      " threshold code %u, supply %d mV: %s", addr, s_th_code, CONFIG_SIOT_SENSOR_SUPPLY_MV,
                 esp_err_to_name(err));
    }
#if CONFIG_SIOT_SENSOR_BUS_DIAG
    diag_sensor(addr);
    ESP_LOGW(TAG, "DIAG ---- end of the bus check; one line per reading follows ----");
#endif
    return ESP_OK; /* the shifter stays open */
}

void hdc2080_use_drdy_wake(void)
{
    s_drdy = true;
    s_want_ie = INT_ENABLE_DRDY;
    s_want_cfg = CONFIG_DRDY;
}

void hdc2080_dtr_get(siot_sensor_dtr_t *out) { *out = s_dtr; }

esp_err_t hdc2080_dtr_release(uint8_t *status, int *level, int *mv)
{
    esp_err_t err = ESP_ERR_NOT_FOUND;
    *status = 0;
    for (int i = 0; s_found && i < 3; i++) {
        err = reg_read(REG_INT_STATUS, status, 1);
        if (err == ESP_OK) break;
        ESP_LOGE(TAG, "register 0x04, try %d of 3: %s", i + 1, esp_err_to_name(err));
        i2c_master_bus_reset(s_bus);
        vTaskDelay(pdMS_TO_TICKS(20));
    }
    int_pin_sample(level, mv);
    return err;
}

/* Steady HIGH for a multimeter: the pin enabled, ACTIVE LOW, with no interrupt
 * source — its idle level is then the sensor's supply. off = the DRDY setup back. */
esp_err_t hdc2080_dtr_hold_high(bool on)
{
    if (!s_found) return ESP_ERR_NOT_FOUND;
    if (!on) return configure();
    const uint8_t want = CONFIG_DRDY & (uint8_t)~0x02; /* INT_POL = 0 */
    uint8_t ie = 0xFF, cfg = 0xFF, st;
    esp_err_t err;
    if ((err = reg_write(REG_INT_ENABLE, 0x00)) != ESP_OK) return err;
    if ((err = reg_write(REG_CONFIG, want)) != ESP_OK) return err;
    if ((err = reg_read(REG_INT_STATUS, &st, 1)) != ESP_OK) return err;
    if ((err = reg_read(REG_INT_ENABLE, &ie, 1)) != ESP_OK) return err;
    if ((err = reg_read(REG_CONFIG, &cfg, 1)) != ESP_OK) return err;
    return ie == 0x00 && cfg == want ? ESP_OK : ESP_ERR_INVALID_RESPONSE;
}

/* ---- when does the sensor stop answering, and what brings it back? ----------
 * The address alone is probed: no register is read, the pin stays as it is. */
static volatile bool s_trace_run, s_trace_stop;
static volatile int  s_trace_last_ok_ms = -1, s_trace_silent_ms = -1;

static int up_ms(void) { return (int)(esp_timer_get_time() / 1000); }

static bool answers(void) { return i2c_master_probe(s_bus, s_addr, XFER_TIMEOUT_MS) == ESP_OK; }

static void log_lines(const char *when)
{
    const siot_board_def_t *bd = siot_board_def();
    ESP_LOGW(TAG, "%s: SDA (GPIO %d) reads %d, SCL (GPIO %d) reads %d, shifter enable (GPIO %d) reads %d (all must be 1)",
             when, bd->i2c_sda, gpio_get_level((gpio_num_t)bd->i2c_sda), bd->i2c_scl,
             gpio_get_level((gpio_num_t)bd->i2c_scl), s_en_pin,
             s_en_pin == SIOT_PIN_NONE ? -1 : gpio_get_level((gpio_num_t)s_en_pin));
}

static void trace_task(void *arg)
{
    (void)arg;
    int fails = 0;
    while (!s_trace_stop) {
        if (answers()) {
            s_trace_last_ok_ms = up_ms();
            if (s_trace_silent_ms >= 0) {
                ESP_LOGW(TAG, "TRACE: the sensor answers AGAIN at %d ms", up_ms());
                s_trace_silent_ms = -1;
            }
            fails = 0;
        } else if (++fails == 3 && s_trace_silent_ms < 0) {
            s_trace_silent_ms = up_ms();
            ESP_LOGE(TAG, "TRACE: the sensor STOPPED ANSWERING; last answer at %d ms, now %d ms", s_trace_last_ok_ms,
                     s_trace_silent_ms);
            log_lines("TRACE");
        }
        vTaskDelay(pdMS_TO_TICKS(100));
    }
    s_trace_run = false;
    vTaskDelete(NULL);
}

void hdc2080_dtr_trace_start(void)
{
    if (!s_found || s_trace_run) return;
    s_trace_stop = false;
    s_trace_run = xTaskCreate(trace_task, "hdc_trace", 4096, NULL, 4, NULL) == pdPASS;
}

/* One attempt: true = the sensor answers now, and the log says what state it is in. */
static bool recovered(const char *what)
{
    vTaskDelay(pdMS_TO_TICKS(200));
    const bool ok = answers();
    if (!ok) {
        ESP_LOGE(TAG, "RECOVERY %s: still silent", what);
    } else {
        ESP_LOGW(TAG, "RECOVERY %s: the sensor ANSWERS, its configuration is %s", what,
                 config_matches() ? "kept (it never lost power)" : "LOST (it lost power and started again)");
    }
    return ok;
}

static void int_pin_pull(bool up)
{
    const gpio_config_t in = {.pin_bit_mask = 1ULL << s_int_pin, .mode = GPIO_MODE_INPUT,
                              .pull_up_en = up ? GPIO_PULLUP_ENABLE : GPIO_PULLUP_DISABLE};
    gpio_config(&in);
}

void hdc2080_dtr_trace_report(void)
{
    s_trace_stop = true;
    while (s_trace_run) vTaskDelay(pdMS_TO_TICKS(10));
    if (!s_found) return; /* already said at start */
    ESP_LOGW(TAG, "TRACE: first answer %d ms after the shifter enable; last answer at %d ms since boot", s_open_ms,
             s_trace_last_ok_ms);
    if (answers()) {
        ESP_LOGW(TAG, "TRACE: the sensor answers now");
        return;
    }
    ESP_LOGE(TAG, "TRACE: the sensor is SILENT now (%d ms). Trying to bring it back, one thing at a time:", up_ms());
    log_lines("TRACE");
    i2c_master_bus_reset(s_bus);
    if (recovered("1/4 (I2C bus reset)")) return;
    if (s_int_pin != SIOT_PIN_NONE) {
        int_pin_pull(false);
        if (recovered("2/4 (GPIO 4 released, no pull-down)")) {
            ESP_LOGE(TAG, "LIKELY CAUSE: the firmware's pull-down on the signal wire silences the sensor");
            return;
        }
        int_pin_pull(true);
        if (recovered("3/4 (GPIO 4 with the pull-up the firmware had before)")) {
            ESP_LOGE(TAG, "LIKELY CAUSE: the sensor is fed through GPIO 4: its own 1.8 V supply (VDD) is missing or weak");
            return;
        }
    }
    int level, mv;
    int_pin_sample(&level, &mv); /* the pull-down back */
    shifter_set(0);
    vTaskDelay(pdMS_TO_TICKS(500));
    const int took = shifter_open_wait();
    if (recovered("4/4 (level shifter off and on)")) {
        ESP_LOGE(TAG, "LIKELY CAUSE: the level shifter or its enable (GPIO 38); it answered %d ms after the enable", took);
        return;
    }
    ESP_LOGE(TAG, "LIKELY CAUSE: nothing in the firmware brings it back: the sensor's 1.8 V supply (VDD) or its soldering");
}

void hdc2080_dtr_sample(int *level, int *mv) { int_pin_sample(level, mv); }

bool hdc2080_dtr_config_ok(void) { return s_found && config_matches(); }

bool hdc2080_present(void) { return s_present; }

int hdc2080_int_pin(void) { return s_found ? s_int_pin : SIOT_PIN_NONE; }

bool hdc2080_read(siot_sensor_env_t *out)
{
    out->ok = false;
    out->temp_c100 = 0;
    out->rh_c100 = 0;
    if (!s_found) return false;

    if (++s_since_readback >= READBACK_EVERY) {
        s_since_readback = 0;
        if (!config_matches()) {
            const esp_err_t err = configure();
            s_config_lost++;
            s_reads_failed++;
            ESP_LOGE(TAG, "the sensor lost its configuration (power dip?): configured again (%s); this reading fails"
                          " (lost %lu time(s) since boot)", esp_err_to_name(err), (unsigned long)s_config_lost);
            return false;
        }
    }
    uint8_t d[4];
    const esp_err_t err = reg_read(REG_DATA, d, sizeof(d));
    if (err != ESP_OK) {
        s_reads_failed++;
        ESP_LOGW(TAG, "read failed: %s (%s); %lu failed / %lu good since boot", esp_err_to_name(err),
                 err == ESP_ERR_TIMEOUT ? "bus stuck" : "the sensor did not acknowledge",
                 (unsigned long)s_reads_failed, (unsigned long)s_reads_ok);
        return false;
    }
    s_reads_ok++;
    const uint32_t t_raw = (uint32_t)d[0] | ((uint32_t)d[1] << 8);
    const uint32_t rh_raw = (uint32_t)d[2] | ((uint32_t)d[3] << 8);
    /* Datasheet eq. 2: T = raw / 2^16 × 165 − (40.5 + 0.08 × (VDD − 1.8 V)); eq. 3: RH = raw / 2^16 × 100.
     * In centi-units, rounded to nearest. 0.08 °C/V = 8 centi-°C per 1000 mV. */
    const int32_t supply_corr = (8 * ((int32_t)CONFIG_SIOT_SENSOR_SUPPLY_MV - 1800) + 500) / 1000;
    out->temp_c100 = (int32_t)((t_raw * 16500u + 32768u) >> 16) - 4050 - supply_corr;
    out->rh_c100 = (int32_t)((rh_raw * 10000u + 32768u) >> 16);
    out->ok = true;
#if CONFIG_SIOT_SENSOR_BUS_DIAG
    {
        const int32_t t = out->temp_c100, ta = t < 0 ? -t : t;
        ESP_LOGI(TAG, "reading: T raw 0x%04lX = %s%ld.%02ld C, RH raw 0x%04lX = %ld.%02ld %%, interrupt pin %d;"
                      " %lu good, %lu failed, configuration lost %lu", (unsigned long)t_raw, t < 0 ? "-" : "",
                 (long)(ta / 100), (long)(ta % 100), (unsigned long)rh_raw, (long)(out->rh_c100 / 100),
                 (long)(out->rh_c100 % 100),
                 s_int_pin == SIOT_PIN_NONE ? -1 : gpio_get_level((gpio_num_t)s_int_pin),
                 (unsigned long)s_reads_ok, (unsigned long)s_reads_failed, (unsigned long)s_config_lost);
    }
#endif
    return true;
}

esp_err_t hdc2080_arm(uint8_t th_code)
{
    if (!s_found) return ESP_ERR_INVALID_STATE;
    if (th_code == s_th_code) return ESP_OK;
    const esp_err_t err = reg_write(REG_TH, th_code);
    if (err == ESP_OK) s_th_code = th_code;
    return err;
}

uint8_t hdc2080_int_status(void)
{
    if (!s_found) return 0;
    uint8_t status = 0;
    const esp_err_t err = reg_read(REG_INT_STATUS, &status, 1);
    return err == ESP_OK ? status : 0;
}

#endif /* !CONFIG_SIOT_SENSOR_MOCK */
