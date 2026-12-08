/* Cause and effect on the board (protocol §14, v3.18): the tablet's commands
 * on the rule table and the action table (SET_RULE / DEL_RULE / GET_RULES,
 * SET_ACTION / DEL_ACTION / GET_ACTIONS), and the engine's place in the
 * coordinator — what it is fed and where it runs.
 *
 * The decisions are coord_fx.c (pure, host-tested). Here: the link rx tasks
 * only QUEUE what the engine must see (an EVENT, a HEARTBEAT, an ACK, a
 * SILENCE / RESET passing through, a changed rule, TIME_SYNC) — the rx path
 * never waits for a rule. The coordinator's own task takes the queue, runs the
 * engine and sends what it decides: SOUND into the mesh, RULE_EVENT to the
 * tablet. Fire alarms have a queue of their own and are taken first (§14.6
 * item 4). The engine's state is that task's alone.
 *
 * Works with no tablet: the tables are the board's (siot_rules, NVS). Island
 * units (§14.6 item 7) are reached through the tablet's tunnel, which is the
 * tablet's side: the board sends their SOUND into the mesh like every other. */
#include <string.h>

#include "esp_log.h"
#include "freertos/FreeRTOS.h"
#include "freertos/queue.h"
#include "freertos/semphr.h"

#include "coord_fx.h"
#include "coord_internal.h"
#include "siot_coordinator.h"
#include "siot_devtab.h"
#include "siot_identity.h"
#include "siot_labels.h"
#include "siot_rules.h"
#include "siot_safr.h"
#include "siot_util.h"

static const char *TAG = "siot_rules_fx";

#define Q_FIRE_LEN 16
#define Q_LEN      64

typedef enum { IN_EVENT, IN_HEARTBEAT, IN_ACK, IN_QUIET, IN_REARM, IN_RULE_CHANGED, IN_TIME_SYNC } in_kind_t;

typedef struct {
    uint8_t  kind;      /* in_kind_t */
    uint8_t  mains;
    uint8_t  has_out;
    uint8_t  byte;      /* HEARTBEAT: OUT_STATE · ACK: STATUS · TIME_SYNC: TZ_OFFSET_QH */
    uint8_t  humidity;
    uint8_t  mac[6];
    uint16_t boot_ctr;
    uint16_t word;      /* HEARTBEAT: TEMP · ACK: ACKED_MSG_ID · RULE_CHANGED: RULE_ID */
    uint32_t epoch;
    uint8_t  event[SAFR_EVENT_LEN];
} in_msg_t;

static QueueHandle_t     s_q_fire, s_q;
static SemaphoreHandle_t s_work;

/* The coordinator task's alone. */
static coord_fx_t         s_fx;
static siot_safr_rule_t   s_rules[SAFR_RULE_CAP];
static siot_safr_action_t s_actions[SAFR_ACTION_CAP];
static coord_fx_unit_t    s_units[COORD_FX_UNITS_MAX];
/* The serial rx task's alone (the table pages for the tablet). */
static siot_safr_rule_t   s_tab_rules[SAFR_RULE_CAP];
static siot_safr_action_t s_tab_actions[SAFR_ACTION_CAP];

static const char *mode_name(uint8_t mode)
{
    switch (mode) {
    case SAFR_SOUND_OFF:      return "off";
    case SAFR_SOUND_EVACUATE: return "evacuate";
    case SAFR_SOUND_ALERT:    return "alert";
    case SAFR_SOUND_CHIRP:    return "chirp";
    default:                  return "?";
    }
}

/* ---- the engine's two ways out ----------------------------------------------- */

static uint16_t io_sound(void *ctx, const uint8_t mac[6], uint8_t mode, uint16_t t, uint16_t msg_id)
{
    (void)ctx;
    uint8_t args[SAFR_SOUND_LEN];
    siot_safr_sound_encode(args, mode, t);
    const uint16_t id = coord_command_unit_id(mac, SAFR_CMD_SOUND, args, sizeof(args), msg_id);
    char mac_s[SIOT_MAC_STR_LEN];
    ESP_LOGW(TAG, "SOUND {%s, %u s} -> %s (id %u%s)", mode_name(mode), t, siot_mac_to_str(mac, mac_s), id,
             msg_id ? ", again" : "");
    return id;
}

static void io_report(void *ctx, const siot_safr_rule_event_t *ev)
{
    (void)ctx;
    static const char *const what[] = {"?", "fired", "ended", "a condition was false", "no output found"};
    uint8_t p[SAFR_RULE_EVT_HDR_LEN + 6 * SAFR_RULE_EVT_MACS_MAX];
    const size_t len = siot_safr_rule_event_encode(p, ev);
    char mac_s[SIOT_MAC_STR_LEN];
    ESP_LOGW(TAG, "rule %u %s: cause %s code 0x%02X, action %u, %s %u s, %u unit(s) listed", ev->rule_id,
             ev->what <= SAFR_RULE_EVT_NO_OUTPUT ? what[ev->what] : what[0], siot_mac_to_str(ev->cause_mac, mac_s),
             ev->event_code, ev->action_id, mode_name(ev->mode), ev->t, ev->count);
    siot_coordinator_send_to_tablet(SAFR_MSG_RULE_EVENT, 0, p, len); /* no F_ACK_REQ: a lost one is a missing line */
}

/* ---- in: the link rx tasks (never block) -------------------------------------- */

static void post(QueueHandle_t q, const in_msg_t *m)
{
    if (q == NULL) return;
    if (xQueueSend(q, m, 0) != pdTRUE) {
        if (m->kind == IN_EVENT) ESP_LOGE(TAG, "engine queue full: an EVENT was not judged");
        return;
    }
    xSemaphoreGive(s_work);
}

void coord_rules_on_uplink(const siot_safr_frame_t *f, int64_t now_ms)
{
    in_msg_t m = {0};
    memcpy(m.mac, f->src_mac, 6);
    m.boot_ctr = f->boot_ctr;
    if (f->msg_type == SAFR_MSG_EVENT && f->payload_len == SAFR_EVENT_LEN) {
        m.kind = IN_EVENT;
        memcpy(m.event, f->payload, SAFR_EVENT_LEN);
    } else if (f->msg_type == SAFR_MSG_HEARTBEAT && f->payload_len >= 20) {
        m.kind = IN_HEARTBEAT;
        m.word = siot_get_u16(&f->payload[10]);
        m.humidity = f->payload_len >= 24 ? f->payload[23] : SAFR_NA_U8;
        m.has_out = f->payload_len > SAFR_HB_OUT_STATE_OFF; /* read only when it is present (§7.3) */
        m.byte = m.has_out ? f->payload[SAFR_HB_OUT_STATE_OFF] : 0;
    } else if (f->msg_type == SAFR_MSG_ACK && f->payload_len >= 4 && siot_mac_eq(f->dst_mac, siot_identity_get()->mac)) {
        /* an ACK of a frame of the BOARD's: the tablet's commands have MSG_IDs of their own */
        m.kind = IN_ACK;
        m.word = siot_get_u16(&f->payload[0]);
        m.byte = f->payload[2];
    } else {
        return;
    }
    siot_devtab_entry_t e;
    m.mains = !(siot_devtab_get(f->src_mac, now_ms, &e) && e.role == SAFR_ROLE_LEAF);
    post(m.kind == IN_EVENT && m.event[0] == SAFR_EVT_ALARM ? s_q_fire : s_q, &m);
}

void coord_rules_on_quiet(const uint8_t dst[6], bool reset)
{
    in_msg_t m = {.kind = reset ? IN_REARM : IN_QUIET};
    memcpy(m.mac, dst, 6);
    post(s_q, &m);
}

void coord_rules_on_time_sync(uint32_t epoch, int8_t tz_qh)
{
    const in_msg_t m = {.kind = IN_TIME_SYNC, .epoch = epoch, .byte = (uint8_t)tz_qh};
    post(s_q, &m);
}

static void post_rule_changed(uint16_t rule_id)
{
    const in_msg_t m = {.kind = IN_RULE_CHANGED, .word = rule_id};
    post(s_q, &m);
}

/* ---- the coordinator's task --------------------------------------------------- */

static void take(const in_msg_t *m, int64_t now_ms)
{
    switch (m->kind) {
    case IN_EVENT: {
        const coord_fx_world_t w = {
            .rules = s_rules,
            .n_rules = siot_rules_snapshot(s_rules, SAFR_RULE_CAP, NULL),
            .actions = s_actions,
            .n_actions = siot_actions_snapshot(s_actions, SAFR_ACTION_CAP, NULL),
            .units = s_units,
            .n_units = coord_units_view(s_units, COORD_FX_UNITS_MAX, now_ms),
        };
        coord_fx_event(&s_fx, &w, m->mac, m->mains, m->boot_ctr, m->event, now_ms);
        break;
    }
    case IN_HEARTBEAT:
        coord_fx_heartbeat(&s_fx, m->mac, m->mains, m->boot_ctr, (int16_t)m->word, m->humidity, m->has_out, m->byte,
                           now_ms);
        break;
    case IN_ACK:
        coord_fx_ack(&s_fx, m->mac, m->word, m->byte);
        break;
    case IN_QUIET:
        coord_fx_quiet(&s_fx, m->mac);
        break;
    case IN_REARM:
        coord_fx_rearm(&s_fx, m->mac, now_ms);
        break;
    case IN_RULE_CHANGED: {
        coord_fx_rule_changed(&s_fx, m->word, now_ms);
        /* §14.10 item 11: the rule as it now is, against what is active now. */
        const coord_fx_world_t w = {
            .rules = s_rules,
            .n_rules = siot_rules_snapshot(s_rules, SAFR_RULE_CAP, NULL),
            .actions = s_actions,
            .n_actions = siot_actions_snapshot(s_actions, SAFR_ACTION_CAP, NULL),
            .units = s_units,
            .n_units = coord_units_view(s_units, COORD_FX_UNITS_MAX, now_ms),
        };
        coord_fx_rule_rejudge(&s_fx, &w, m->word, now_ms);
        break;
    }
    case IN_TIME_SYNC:
        coord_fx_time_sync(&s_fx, m->epoch, (int8_t)m->byte, now_ms);
        break;
    default:
        break;
    }
}

void coord_rules_run(int64_t now_ms)
{
    if (s_q == NULL) return;
    in_msg_t m;
    for (;;) { /* fire first, and again before every other message */
        if (xQueueReceive(s_q_fire, &m, 0) != pdTRUE && xQueueReceive(s_q, &m, 0) != pdTRUE) break;
        take(&m, now_ms);
    }
    coord_fx_tick(&s_fx, now_ms);
    if (coord_fx_recheck_due(&s_fx, now_ms)) { /* §14.10 item 10: a rearmed unit whose cause is still there */
        const coord_fx_world_t w = {
            .rules = s_rules,
            .n_rules = siot_rules_snapshot(s_rules, SAFR_RULE_CAP, NULL),
            .actions = s_actions,
            .n_actions = siot_actions_snapshot(s_actions, SAFR_ACTION_CAP, NULL),
            .units = s_units,
            .n_units = coord_units_view(s_units, COORD_FX_UNITS_MAX, now_ms),
        };
        coord_fx_recheck(&s_fx, &w, now_ms);
    }
    if (coord_fx_scan_due(&s_fx, now_ms)) {
        const coord_fx_world_t w = {.units = s_units, .n_units = coord_units_view(s_units, COORD_FX_UNITS_MAX, now_ms)};
        coord_fx_scan(&s_fx, &w, now_ms);
    }
}

void coord_rules_wait(uint32_t ms)
{
    if (s_work == NULL) {
        vTaskDelay(pdMS_TO_TICKS(ms));
        return;
    }
    xSemaphoreTake(s_work, pdMS_TO_TICKS(ms));
}

esp_err_t coord_rules_init(void)
{
    if (s_q != NULL) return ESP_OK;
    const coord_fx_io_t io = {.sound = io_sound, .report = io_report};
    coord_fx_init(&s_fx, &io);
    s_work = xSemaphoreCreateBinary();
    s_q_fire = xQueueCreate(Q_FIRE_LEN, sizeof(in_msg_t));
    s_q = xQueueCreate(Q_LEN, sizeof(in_msg_t));
    if (s_work == NULL || s_q_fire == NULL || s_q == NULL) return ESP_ERR_NO_MEM;
    return ESP_OK;
}

/* ---- the tablet's commands (serial rx task) ----------------------------------- */

static void ack(const siot_safr_frame_t *f, uint8_t status, uint8_t detail)
{
    const uint8_t p[4] = {(uint8_t)(f->msg_id >> 8), (uint8_t)f->msg_id, status, detail};
    siot_safr_send(f->src_mac, SAFR_MSG_ACK, siot_safr_next_msg_id(), 0, p, sizeof(p));
}

static void ack_err(const siot_safr_frame_t *f, esp_err_t err)
{
    uint8_t detail;
    switch (err) {
    case ESP_OK:                detail = SAFR_ACK_D_NONE; break;
    case ESP_ERR_NO_MEM:        detail = SAFR_ACK_D_TABLE_FULL; break;
    case ESP_ERR_NOT_FOUND:     detail = SAFR_ACK_D_UNKNOWN_ID; break;
    case ESP_ERR_NOT_ALLOWED:   detail = SAFR_ACK_D_REFUSED; break;
    case ESP_ERR_INVALID_ARG:   detail = SAFR_ACK_D_BAD_ARGS; break;
    default:                    detail = SAFR_ACK_D_REFUSED; break; /* the table was not written (NVS) */
    }
    ack(f, err == ESP_OK ? SAFR_ACK_OK : SAFR_ACK_ERROR, detail);
}

/* RULE_TABLE (§14.4) / ACTION_TABLE (§14.11) pages to `dst` (`page` 0 = all). */
static void send_rule_table(uint8_t page, const uint8_t dst[6])
{
    uint16_t rev = 0;
    const size_t n = siot_rules_snapshot(s_tab_rules, SAFR_RULE_CAP, &rev);
    uint8_t p[SAFR_MAX_PAYLOAD];
    uint8_t pages = 0;
    siot_safr_rule_table_encode(p, rev, s_tab_rules, n, 1, &pages);
    for (unsigned i = page ? page : 1; i <= (page ? page : pages); i++) {
        const size_t plen = siot_safr_rule_table_encode(p, rev, s_tab_rules, n, (uint8_t)i, NULL);
        if (plen) siot_safr_send(dst, SAFR_MSG_RULE_TABLE, siot_safr_next_msg_id(), 0, p, plen);
    }
}

static void send_action_table(uint8_t page, const uint8_t dst[6])
{
    uint16_t rev = 0;
    const size_t n = siot_actions_snapshot(s_tab_actions, SAFR_ACTION_CAP, &rev);
    uint8_t p[SAFR_MAX_PAYLOAD];
    uint8_t pages = 0;
    siot_safr_action_table_encode(p, rev, s_tab_actions, n, 1, &pages);
    for (unsigned i = page ? page : 1; i <= (page ? page : pages); i++) {
        const size_t plen = siot_safr_action_table_encode(p, rev, s_tab_actions, n, (uint8_t)i, NULL);
        if (plen) siot_safr_send(dst, SAFR_MSG_ACTION_TABLE, siot_safr_next_msg_id(), 0, p, plen);
    }
}

static bool zone_known(const siot_safr_selector_t *s)
{
    return s->kind != SAFR_SEL_ZONE || siot_labels_exists(SAFR_LABEL_ZONE, siot_safr_selector_zone(s));
}

bool coord_rules_command(const siot_safr_frame_t *f, uint8_t cmd, const uint8_t *a, size_t alen, bool dup)
{
    switch (cmd) {
    case SAFR_CMD_SET_RULE: { /* board-only, never relayed */
        siot_safr_rule_t r;
        if (!siot_safr_set_rule_decode(a, alen, &r)) { /* anything §14.3 does not allow */
            ack(f, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS);
            return true;
        }
        bool known = zone_known(&r.cause) && siot_actions_exists(r.action_id);
        for (size_t i = 0; i < r.effect_count; i++) known = known && zone_known(&r.effects[i]);
        if (!known) { /* a unit MAC the board does not know is stored as sent (§14.6) */
            ack(f, SAFR_ACK_ERROR, SAFR_ACK_D_UNKNOWN_ID);
            return true;
        }
        bool changed = false;
        const esp_err_t err = dup ? ESP_OK : siot_rules_set(&r, &changed);
        ESP_LOGI(TAG, "SET_RULE %u (%s, cause %u, action %u, duration %u, %u output(s), %u condition(s)): %s", r.id,
                 (r.flags & SAFR_RULE_F_ENABLED) ? "enabled" : "disabled", r.cause_event, r.action_id, r.duration,
                 r.effect_count, r.cond_count, esp_err_to_name(err));
        ack_err(f, err);
        if (err == ESP_OK) send_rule_table(0, f->src_mac); /* every page: the table as the board holds it */
        if (err == ESP_OK && changed) post_rule_changed(r.id); /* the holders of the rule it replaced (§14.10) */
        return true;
    }
    case SAFR_CMD_DEL_RULE: {
        uint16_t id;
        if (!siot_safr_del_rule_decode(a, alen, &id)) {
            ack(f, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS);
            return true;
        }
        const esp_err_t err = dup ? ESP_OK : siot_rules_del(id);
        ESP_LOGI(TAG, "DEL_RULE %u: %s", id, esp_err_to_name(err));
        ack_err(f, err);
        if (err == ESP_OK) send_rule_table(0, f->src_mac);
        if (err == ESP_OK && !dup) post_rule_changed(id);
        return true;
    }
    case SAFR_CMD_GET_RULES: /* the reply is the confirmation */
        send_rule_table(alen >= 1 ? a[0] : 0, f->src_mac);
        return true;

    case SAFR_CMD_SET_ACTION: {
        siot_safr_action_t act;
        if (alen >= 2 && siot_get_u16(a) < SAFR_ACTION_USER_MIN) { /* the built-in actions are never changed */
            ack(f, SAFR_ACK_ERROR, SAFR_ACK_D_REFUSED);
            return true;
        }
        if (!siot_safr_set_action_decode(a, alen, &act)) { /* a bad KIND / MODE / name */
            ack(f, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS);
            return true;
        }
        const esp_err_t err = dup ? ESP_OK : siot_actions_set(&act, NULL);
        ESP_LOGI(TAG, "SET_ACTION %u \"%s\" (%s, %u s): %s", act.id, act.name, mode_name(act.mode), act.duration_s,
                 esp_err_to_name(err));
        ack_err(f, err);
        if (err == ESP_OK) send_action_table(0, f->src_mac);
        return true;
    }
    case SAFR_CMD_DEL_ACTION: {
        uint16_t id;
        if (!siot_safr_del_action_decode(a, alen, &id)) {
            ack(f, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS);
            return true;
        }
        if (id < SAFR_ACTION_USER_MIN) {
            ack(f, SAFR_ACK_ERROR, SAFR_ACK_D_REFUSED);
            return true;
        }
        if (siot_rules_action_used(id)) { /* while a rule names it */
            ack(f, SAFR_ACK_ERROR, SAFR_ACK_D_IN_USE);
            return true;
        }
        const esp_err_t err = dup ? ESP_OK : siot_actions_del(id);
        ESP_LOGI(TAG, "DEL_ACTION %u: %s", id, esp_err_to_name(err));
        ack_err(f, err);
        if (err == ESP_OK) send_action_table(0, f->src_mac);
        return true;
    }
    case SAFR_CMD_GET_ACTIONS:
        send_action_table(alen >= 1 ? a[0] : 0, f->src_mac);
        return true;

    default:
        return false;
    }
}
