#include "siot_limits.h"

#include <string.h>

#include "esp_log.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "nvs.h"

static const char *TAG = "siot_limits";

#define LIMITS_KEY "tab"

static siot_limits_table_t s_tab;
static uint8_t s_blob[SIOT_LIMITS_BLOB_MAX]; /* lock held while used */
static SemaphoreHandle_t s_lock;

/* lock held */
static esp_err_t persist(void)
{
    const size_t len = siot_limits_blob_encode(&s_tab, s_blob);
    nvs_handle_t h;
    esp_err_t err = nvs_open(SIOT_LIMITS_NS, NVS_READWRITE, &h);
    if (err != ESP_OK) return err;
    err = nvs_set_blob(h, LIMITS_KEY, s_blob, len);
    if (err == ESP_OK) err = nvs_commit(h);
    nvs_close(h);
    if (err != ESP_OK) ESP_LOGW(TAG, "persist: %s", esp_err_to_name(err));
    return err;
}

esp_err_t siot_limits_init(void)
{
    if (s_lock == NULL) s_lock = xSemaphoreCreateMutex();
    if (s_lock == NULL) return ESP_ERR_NO_MEM;
    xSemaphoreTake(s_lock, portMAX_DELAY);
    memset(&s_tab, 0, sizeof(s_tab));
    nvs_handle_t h;
    esp_err_t err = nvs_open(SIOT_LIMITS_NS, NVS_READONLY, &h);
    if (err == ESP_ERR_NVS_NOT_FOUND) {
        xSemaphoreGive(s_lock);
        ESP_LOGI(TAG, "no limits");
        return ESP_OK;
    }
    if (err != ESP_OK) {
        xSemaphoreGive(s_lock);
        return err;
    }
    size_t len = sizeof(s_blob);
    err = nvs_get_blob(h, LIMITS_KEY, s_blob, &len);
    nvs_close(h);
    if (err == ESP_OK && !siot_limits_blob_decode(s_blob, len, &s_tab)) err = ESP_ERR_INVALID_VERSION;
    if (err != ESP_OK && err != ESP_ERR_NVS_NOT_FOUND) {
        ESP_LOGW(TAG, "limit table unreadable (%s): dropped, the tablet sends it again", esp_err_to_name(err));
        memset(&s_tab, 0, sizeof(s_tab));
    }
    ESP_LOGI(TAG, "loaded %u entr%s, rev %u", (unsigned)s_tab.count, s_tab.count == 1 ? "y" : "ies", s_tab.rev);
    xSemaphoreGive(s_lock);
    return ESP_OK;
}

esp_err_t siot_limits_set(const siot_safr_limit_t *l, bool *changed_out)
{
    if (changed_out) *changed_out = false;
    if (l == NULL) return ESP_ERR_INVALID_ARG;
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const siot_limits_res_t r = siot_limits_table_set(&s_tab, l);
    esp_err_t err;
    switch (r) {
    case SIOT_LIMITS_OK:
        if (changed_out) *changed_out = true;
        err = persist();
        break;
    case SIOT_LIMITS_UNCHANGED: err = ESP_OK; break;
    case SIOT_LIMITS_FULL:      err = ESP_ERR_NO_MEM; break;
    default:                    err = ESP_ERR_INVALID_ARG; break;
    }
    xSemaphoreGive(s_lock);
    return err;
}

esp_err_t siot_limits_del(uint8_t scope, const uint8_t ref[SAFR_LIMIT_REF_LEN])
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const siot_limits_res_t r = siot_limits_table_del(&s_tab, scope, ref);
    const esp_err_t err = r == SIOT_LIMITS_OK ? persist() : ESP_ERR_NOT_FOUND;
    xSemaphoreGive(s_lock);
    return err;
}

size_t siot_limits_snapshot(siot_safr_limit_t *out, size_t max, uint16_t *rev_out)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const size_t n = s_tab.count < max ? s_tab.count : max;
    memcpy(out, s_tab.items, n * sizeof(out[0]));
    if (rev_out) *rev_out = s_tab.rev;
    xSemaphoreGive(s_lock);
    return n;
}

uint16_t siot_limits_rev(void)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const uint16_t rev = s_tab.rev;
    xSemaphoreGive(s_lock);
    return rev;
}

siot_safr_limit_values_t siot_limits_effective(const uint8_t mac[6], uint16_t zone_id, uint16_t *rev_out)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const siot_safr_limit_values_t v = siot_limits_table_effective(&s_tab, mac, zone_id);
    if (rev_out) *rev_out = s_tab.rev;
    xSemaphoreGive(s_lock);
    return v;
}

bool siot_limits_has_unit(const uint8_t mac[6])
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const bool has = siot_limits_table_find(&s_tab, SAFR_LIMIT_SCOPE_UNIT, mac) >= 0;
    xSemaphoreGive(s_lock);
    return has;
}

bool siot_limits_zone_used(uint16_t zone_id)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const bool used = siot_limits_table_zone_used(&s_tab, zone_id);
    xSemaphoreGive(s_lock);
    return used;
}

esp_err_t siot_limits_erase_all(void)
{
    nvs_handle_t h;
    esp_err_t err = nvs_open(SIOT_LIMITS_NS, NVS_READWRITE, &h);
    if (err == ESP_ERR_NVS_NOT_FOUND) return ESP_OK;
    if (err != ESP_OK) return err;
    err = nvs_erase_all(h);
    if (err == ESP_OK) err = nvs_commit(h);
    nvs_close(h);
    if (s_lock) {
        xSemaphoreTake(s_lock, portMAX_DELAY);
        memset(&s_tab, 0, sizeof(s_tab));
        xSemaphoreGive(s_lock);
    }
    return err;
}
