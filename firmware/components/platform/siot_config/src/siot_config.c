#include "siot_config.h"

#include <string.h>

#include "esp_log.h"
#include "nvs.h"

static const char *TAG = "siot_config";

#define NVS_NS_INST "siot_inst"
/* BOOT_CTR lives apart from the code (2026-10-29): a factory reset, a remote
 * erase or a reflash erases "siot_inst", and a counter that restarted at 2
 * collided with the replay tables of every receiver that still held this
 * MAC's last (BOOT_CTR, MSG_CTR) from before — the first frames of the new
 * life were dropped as replays (lifecycle §5 L). Here it only ever grows. */
#define NVS_NS_SYS  "siot_sys"

static siot_installation_t s_code;
static bool     s_has_code;
static uint16_t s_boot_ctr;
static uint16_t s_dev_seq;

static esp_err_t open_ns(nvs_open_mode_t mode, nvs_handle_t *h)
{
    return nvs_open(NVS_NS_INST, mode, h);
}

static bool load_code(void)
{
    nvs_handle_t h;
    if (open_ns(NVS_READONLY, &h) != ESP_OK) return false;
    size_t len = sizeof(s_code);
    const esp_err_t err = nvs_get_blob(h, "code", &s_code, &len);
    nvs_close(h);
    if (err != ESP_OK || len != sizeof(s_code)) {
        memset(&s_code, 0, sizeof(s_code));
        return false;
    }
    return true;
}

/* boot_ctr ++ every boot, persisted before anything else runs (spec §3/§4).
 * Skips 0 and 1: 0 is "never booted", 1 is reserved for the spec's
 * deterministic vectors (brief §8). */
static esp_err_t bump_boot_ctr(void)
{
    nvs_handle_t sys;
    esp_err_t err = nvs_open(NVS_NS_SYS, NVS_READWRITE, &sys);
    if (err != ESP_OK) return err;

    uint16_t ctr = 0;
    err = nvs_get_u16(sys, "boot_ctr", &ctr);
    if (err == ESP_ERR_NVS_NOT_FOUND) {
        /* First boot of this firmware: continue from where the old place left
         * off (a unit updated over the air keeps its counter), else from 0. */
        nvs_handle_t old;
        if (open_ns(NVS_READONLY, &old) == ESP_OK) {
            if (nvs_get_u16(old, "boot_ctr", &ctr) != ESP_OK) ctr = 0;
            nvs_close(old);
        }
        err = ESP_OK;
    }
    if (err != ESP_OK) {
        nvs_close(sys);
        return err;
    }
    ctr = (uint16_t)(ctr + 1);
    if (ctr < 2) ctr = 2;
    err = nvs_set_u16(sys, "boot_ctr", ctr);
    if (err == ESP_OK) err = nvs_commit(sys);
    nvs_close(sys);
    if (err != ESP_OK) return err;
    s_boot_ctr = ctr;

    nvs_handle_t h;
    if (open_ns(NVS_READONLY, &h) == ESP_OK) {
        uint16_t seq = 0;
        if (nvs_get_u16(h, "dev_seq", &seq) == ESP_OK) s_dev_seq = seq;
        nvs_close(h);
    }
    return ESP_OK;
}

esp_err_t siot_config_init(void)
{
    memset(&s_code, 0, sizeof(s_code));
    s_dev_seq = 0;
    const esp_err_t err = bump_boot_ctr();
    if (err != ESP_OK) {
        ESP_LOGE(TAG, "boot_ctr: %s", esp_err_to_name(err));
        return err;
    }
    s_has_code = load_code();
    ESP_LOGI(TAG, "boot_ctr=%u dev_seq=%u code=%s", s_boot_ctr, s_dev_seq,
             s_has_code ? "present" : "none");
    return ESP_OK;
}

bool siot_config_has_code(void)
{
    return s_has_code;
}

const siot_installation_t *siot_config_code(void)
{
    return &s_code;
}

esp_err_t siot_config_save_code(const siot_installation_t *inst)
{
    if (inst == NULL) return ESP_ERR_INVALID_ARG;
    nvs_handle_t h;
    esp_err_t err = open_ns(NVS_READWRITE, &h);
    if (err != ESP_OK) return err;
    err = nvs_set_blob(h, "code", inst, sizeof(*inst));
    if (err == ESP_OK) err = nvs_commit(h);
    nvs_close(h);
    if (err == ESP_OK) {
        s_code = *inst;
        s_has_code = true;
    }
    return err;
}

esp_err_t siot_config_save_enrolled(const siot_enrolled_entry_t *list, size_t count)
{
    if (count > SIOT_MAX_ENROLLED) count = SIOT_MAX_ENROLLED;
    nvs_handle_t h;
    esp_err_t err = open_ns(NVS_READWRITE, &h);
    if (err != ESP_OK) return err;
    err = nvs_set_u8(h, "enrolled_n", (uint8_t)count);
    if (err == ESP_OK && count > 0) {
        err = nvs_set_blob(h, "enrolled", list, count * sizeof(*list));
    }
    if (err == ESP_OK) err = nvs_commit(h);
    nvs_close(h);
    return err;
}

size_t siot_config_load_enrolled(siot_enrolled_entry_t *out, size_t max_count)
{
    nvs_handle_t h;
    if (open_ns(NVS_READONLY, &h) != ESP_OK) return 0;
    uint8_t n = 0;
    esp_err_t err = nvs_get_u8(h, "enrolled_n", &n);
    if (err != ESP_OK || n == 0) {
        nvs_close(h);
        return 0;
    }
    size_t count = n;
    if (count > max_count) count = max_count;
    size_t blob_len = count * sizeof(*out);
    err = nvs_get_blob(h, "enrolled", out, &blob_len);
    nvs_close(h);
    if (err != ESP_OK || blob_len != count * sizeof(*out)) return 0;
    return count;
}

uint16_t siot_config_boot_ctr(void)
{
    return s_boot_ctr;
}

uint16_t siot_config_dev_seq(void)
{
    return s_dev_seq;
}

uint16_t siot_config_dev_seq_next(void)
{
    uint16_t next = (uint16_t)(s_dev_seq + 1);
    if (next == 0) next = 1;
    nvs_handle_t h;
    if (open_ns(NVS_READWRITE, &h) == ESP_OK) {
        if (nvs_set_u16(h, "dev_seq", next) == ESP_OK) nvs_commit(h);
        nvs_close(h);
    }
    s_dev_seq = next;
    return next;
}

esp_err_t siot_config_factory_reset(void)
{
    nvs_handle_t h;
    esp_err_t err = open_ns(NVS_READWRITE, &h);
    if (err != ESP_OK) return err;
    err = nvs_erase_all(h);
    if (err == ESP_OK) err = nvs_commit(h);
    nvs_close(h);
    if (err == ESP_OK) {
        memset(&s_code, 0, sizeof(s_code));
        s_has_code = false;
    }
    /* Everything else that belongs to the site lives in its own namespace and
     * is wiped too, so a unit installed again starts empty (decided
     * 2026-12-01: data left behind would act on the new site). On the board:
     * the device table, the labels (zones, endereçamentos), the sensor limits,
     * the rules and the actions. On a unit: its own limits. A namespace an
     * image never wrote does not open: not an error. The names are the
     * owners' (siot_devtab.h, siot_labels.h, siot_limits.h, siot_rules.h,
     * siot_sensing.c) — this component sits below them and cannot include them. */
    static const char *const site_ns[] = {"siot_devtab", "siot_labels", "siot_limits", "siot_rules", "siot_sense"};
    for (size_t i = 0; i < sizeof(site_ns) / sizeof(site_ns[0]); i++) {
        nvs_handle_t d;
        if (nvs_open(site_ns[i], NVS_READWRITE, &d) != ESP_OK) continue;
        if (nvs_erase_all(d) != ESP_OK || nvs_commit(d) != ESP_OK) {
            ESP_LOGE(TAG, "factory reset: %s NOT erased", site_ns[i]);
            if (err == ESP_OK) err = ESP_FAIL;
        }
        nvs_close(d);
    }
    ESP_LOGW(TAG, "factory reset: %s erased (%s)", NVS_NS_INST, esp_err_to_name(err));
    return err;
}
