#include "siot_rules.h"

#include <string.h>

#include "esp_log.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "nvs.h"

static const char *TAG = "siot_rules";

#define RULES_KEY   "rules"
#define ACTIONS_KEY "actions"

static siot_rules_table_t   s_rules;
static siot_actions_table_t s_actions;
static uint8_t s_blob[SIOT_RULES_BLOB_MAX]; /* lock held while used; the larger of the two blobs */
static SemaphoreHandle_t s_lock;

_Static_assert(SIOT_RULES_BLOB_MAX >= SIOT_ACTIONS_BLOB_MAX, "one buffer for both blobs");

/* lock held: s_blob[0..len) → the key */
static esp_err_t persist(const char *key, size_t len)
{
    nvs_handle_t h;
    esp_err_t err = nvs_open(SIOT_RULES_NS, NVS_READWRITE, &h);
    if (err != ESP_OK) return err;
    err = nvs_set_blob(h, key, s_blob, len);
    if (err == ESP_OK) err = nvs_commit(h);
    nvs_close(h);
    if (err != ESP_OK) ESP_LOGW(TAG, "persist %s: %s", key, esp_err_to_name(err));
    return err;
}

static esp_err_t persist_rules(void) { return persist(RULES_KEY, siot_rules_blob_encode(&s_rules, s_blob)); }
static esp_err_t persist_actions(void) { return persist(ACTIONS_KEY, siot_actions_blob_encode(&s_actions, s_blob)); }

esp_err_t siot_rules_init(void)
{
    if (s_lock == NULL) s_lock = xSemaphoreCreateMutex();
    if (s_lock == NULL) return ESP_ERR_NO_MEM;
    xSemaphoreTake(s_lock, portMAX_DELAY);
    memset(&s_rules, 0, sizeof(s_rules));
    memset(&s_actions, 0, sizeof(s_actions));
    nvs_handle_t h;
    esp_err_t err = nvs_open(SIOT_RULES_NS, NVS_READONLY, &h);
    if (err == ESP_ERR_NVS_NOT_FOUND) {
        xSemaphoreGive(s_lock);
        ESP_LOGI(TAG, "no rules, no user actions");
        return ESP_OK;
    }
    if (err != ESP_OK) {
        xSemaphoreGive(s_lock);
        return err;
    }
    size_t len = sizeof(s_blob);
    err = nvs_get_blob(h, RULES_KEY, s_blob, &len);
    if (err == ESP_OK && !siot_rules_blob_decode(s_blob, len, &s_rules)) err = ESP_ERR_INVALID_VERSION;
    if (err != ESP_OK && err != ESP_ERR_NVS_NOT_FOUND) {
        ESP_LOGW(TAG, "rule table unreadable (%s): dropped, the tablet sends it again", esp_err_to_name(err));
        memset(&s_rules, 0, sizeof(s_rules));
    }
    len = sizeof(s_blob);
    err = nvs_get_blob(h, ACTIONS_KEY, s_blob, &len);
    if (err == ESP_OK && !siot_actions_blob_decode(s_blob, len, &s_actions)) err = ESP_ERR_INVALID_VERSION;
    if (err != ESP_OK && err != ESP_ERR_NVS_NOT_FOUND) {
        ESP_LOGW(TAG, "action table unreadable (%s): dropped, the tablet sends it again", esp_err_to_name(err));
        memset(&s_actions, 0, sizeof(s_actions));
    }
    nvs_close(h);
    ESP_LOGI(TAG, "loaded %u rule(s) rev %u, %u user action(s) rev %u", (unsigned)s_rules.count, s_rules.rev,
             (unsigned)s_actions.count, s_actions.rev);
    xSemaphoreGive(s_lock);
    return ESP_OK;
}

static esp_err_t err_of(siot_rules_res_t r)
{
    switch (r) {
    case SIOT_RULES_OK:
    case SIOT_RULES_UNCHANGED: return ESP_OK;
    case SIOT_RULES_FULL:      return ESP_ERR_NO_MEM;
    case SIOT_RULES_NOT_FOUND: return ESP_ERR_NOT_FOUND;
    case SIOT_RULES_BUILT_IN:  return ESP_ERR_NOT_ALLOWED;
    default:                   return ESP_ERR_INVALID_ARG;
    }
}

/* A table that could not be written is put back as it was: what the board
 * runs, what it shows and what it has in flash stay one thing. A full
 * partition reads as a full table (DETAIL 0x02). */
static esp_err_t persist_err(esp_err_t err)
{
    return err == ESP_ERR_NVS_NOT_ENOUGH_SPACE ? ESP_ERR_NO_MEM : err;
}

esp_err_t siot_rules_set(const siot_safr_rule_t *r, bool *changed_out)
{
    if (changed_out) *changed_out = false;
    if (r == NULL) return ESP_ERR_INVALID_ARG;
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const int was_at = siot_rules_table_find(&s_rules, r->id);
    const uint16_t rev = s_rules.rev;
    siot_safr_rule_t before = {0};
    if (was_at >= 0) before = s_rules.items[was_at];
    const siot_rules_res_t res = siot_rules_table_set(&s_rules, r);
    esp_err_t err = err_of(res);
    if (res == SIOT_RULES_OK) {
        err = persist_err(persist_rules());
        if (err != ESP_OK) {
            if (was_at >= 0) s_rules.items[was_at] = before;
            else siot_rules_table_del(&s_rules, r->id);
            s_rules.rev = rev;
        } else if (changed_out) {
            *changed_out = true;
        }
    }
    xSemaphoreGive(s_lock);
    return err;
}

esp_err_t siot_rules_del(uint16_t id)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const int was_at = siot_rules_table_find(&s_rules, id);
    const uint16_t rev = s_rules.rev;
    siot_safr_rule_t before = {0};
    if (was_at >= 0) before = s_rules.items[was_at];
    const siot_rules_res_t res = siot_rules_table_del(&s_rules, id);
    esp_err_t err = err_of(res);
    if (res == SIOT_RULES_OK) {
        err = persist_err(persist_rules());
        if (err != ESP_OK) {
            siot_rules_table_set(&s_rules, &before);
            s_rules.rev = rev;
        }
    }
    xSemaphoreGive(s_lock);
    return err;
}

size_t siot_rules_snapshot(siot_safr_rule_t *out, size_t max, uint16_t *rev_out)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const size_t n = s_rules.count < max ? s_rules.count : max;
    memcpy(out, s_rules.items, n * sizeof(out[0]));
    if (rev_out) *rev_out = s_rules.rev;
    xSemaphoreGive(s_lock);
    return n;
}

bool siot_rules_zone_used(uint16_t zone_id)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const bool used = siot_rules_table_zone_used(&s_rules, zone_id);
    xSemaphoreGive(s_lock);
    return used;
}

bool siot_rules_action_used(uint16_t action_id)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const bool used = siot_rules_table_action_used(&s_rules, action_id);
    xSemaphoreGive(s_lock);
    return used;
}

esp_err_t siot_actions_set(const siot_safr_action_t *a, bool *changed_out)
{
    if (changed_out) *changed_out = false;
    if (a == NULL) return ESP_ERR_INVALID_ARG;
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const int was_at = siot_actions_table_find(&s_actions, a->id);
    const uint16_t rev = s_actions.rev;
    siot_safr_action_t before = {0};
    if (was_at >= 0) before = s_actions.items[was_at];
    const siot_rules_res_t res = siot_actions_table_set(&s_actions, a);
    esp_err_t err = err_of(res);
    if (res == SIOT_RULES_OK) {
        err = persist_err(persist_actions());
        if (err != ESP_OK) {
            if (was_at >= 0) s_actions.items[was_at] = before;
            else siot_actions_table_del(&s_actions, a->id);
            s_actions.rev = rev;
        } else if (changed_out) {
            *changed_out = true;
        }
    }
    xSemaphoreGive(s_lock);
    return err;
}

esp_err_t siot_actions_del(uint16_t id)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const int was_at = siot_actions_table_find(&s_actions, id);
    const uint16_t rev = s_actions.rev;
    siot_safr_action_t before = {0};
    if (was_at >= 0) before = s_actions.items[was_at];
    const siot_rules_res_t res = siot_actions_table_del(&s_actions, id);
    esp_err_t err = err_of(res);
    if (res == SIOT_RULES_OK) {
        err = persist_err(persist_actions());
        if (err != ESP_OK) {
            siot_actions_table_set(&s_actions, &before);
            s_actions.rev = rev;
        }
    }
    xSemaphoreGive(s_lock);
    return err;
}

size_t siot_actions_snapshot(siot_safr_action_t *out, size_t max, uint16_t *rev_out)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const size_t n = s_actions.count < max ? s_actions.count : max;
    memcpy(out, s_actions.items, n * sizeof(out[0]));
    if (rev_out) *rev_out = s_actions.rev;
    xSemaphoreGive(s_lock);
    return n;
}

bool siot_actions_exists(uint16_t id)
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const bool known = siot_actions_table_lookup(&s_actions, id, NULL, NULL);
    xSemaphoreGive(s_lock);
    return known;
}

esp_err_t siot_rules_erase_all(void)
{
    nvs_handle_t h;
    esp_err_t err = nvs_open(SIOT_RULES_NS, NVS_READWRITE, &h);
    if (err == ESP_ERR_NVS_NOT_FOUND) return ESP_OK;
    if (err != ESP_OK) return err;
    err = nvs_erase_all(h);
    if (err == ESP_OK) err = nvs_commit(h);
    nvs_close(h);
    if (s_lock) {
        xSemaphoreTake(s_lock, portMAX_DELAY);
        memset(&s_rules, 0, sizeof(s_rules));
        memset(&s_actions, 0, sizeof(s_actions));
        xSemaphoreGive(s_lock);
    }
    return err;
}
