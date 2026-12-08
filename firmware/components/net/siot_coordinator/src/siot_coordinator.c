#include "siot_coordinator.h"

#include <string.h>

#include "esp_check.h"
#include "esp_log.h"
#include "esp_system.h"
#include "esp_timer.h"
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "freertos/task.h"

#include "coord_internal.h"
#include "siot_board_def.h"
#include "siot_config.h"
#include "siot_devtab.h"
#include "siot_evbus.h"
#include "siot_identity.h"
#include "siot_labels.h"
#include "siot_limits.h"
#include "siot_link.h"
#include "siot_rules.h"
#include "siot_safr.h"
#include "siot_survey.h"
#include "siot_util.h"
#include "siot_version.h"

static const char *TAG = "siot_coord";

#define HEARTBEAT_INTERVAL_MS 15000
#define TOPOLOGY_INTERVAL_MS  60000
#define TOPOLOGY_MAX_CHILDREN    26 /* 14 + 7·26 = 196 ≤ SAFR_MAX_PAYLOAD */
#define JOURNAL_CAP              64 /* RAM ring (spec §8); flash-persisted in step 4 */
#define STEP_MS                 250

typedef struct { uint32_t jrn_seq; uint8_t mac[6]; uint8_t payload[SAFR_EVENT_LEN]; } journal_entry_t;

static SemaphoreHandle_t s_lock;
static journal_entry_t s_journal[JOURNAL_CAP];
static uint32_t        s_journal_top;             /* highest JRN_SEQ, 0 = none */
static siot_link_kind_t s_rx_kind;                /* which link the frame being dispatched came from */
static siot_devtab_entry_t s_snap[SIOT_DEVTAB_CAP]; /* snapshot buffer — lock held while used */

/* The unit currently bridging the mesh to us: SRC of the last uplink
 * HEARTBEAT with LAYER 1 / TOPOLOGY with ROLE root (lock held). When its TCP
 * session drops we know it is gone ~5 s after the fact — 45 s before the
 * silence rule would say so — and tell the tablet at once (spec §9.2). */
static uint8_t s_root_mac[6];
static bool    s_root_known;

static int64_t now_ms(void) { return esp_timer_get_time() / 1000; }
static void emit_heartbeat(void);

/* Wall clock: the board's own clock comes from TIME_SYNC (brief §8 item 12,
 * not wired yet) — first_seen stays 0 until then. */
static uint32_t epoch_now(void) { return 0; }

/* ---- TX: everything the board originates goes to the tablet ------------ */

/* The one frame that is not a COMMAND and still goes down: the ACK of a
 * unit's OTA_RESULT (§13.4). Set around that send, under s_tx_mesh_lock. */
static bool s_tx_to_mesh;
static SemaphoreHandle_t s_tx_mesh_lock;

/* ROOT_YIELD (spec §7.6, blueprint §4): the one frame that does not go down
 * the root's session — it goes to a unit attached to the board that is NOT
 * the root, on that unit's own session, which the link layer holds
 * (link_mesh_board.c). The link layer asks for the frame; it is built like
 * every other one (siot_safr_send: this board's counters, the installation
 * key) and caught here on its way out instead of being sent. */
static struct {
    uint8_t *out;
    size_t   cap;
    size_t   len;
    uint16_t msg_id;
    bool     armed;
} s_yield;

static size_t build_root_yield(const uint8_t root_mac[6], uint8_t *out, size_t cap)
{
    uint8_t p[2 + 6] = {SAFR_CMD_ROOT_YIELD, 6};
    memcpy(&p[2], root_mac, 6);
    s_yield.out = out;
    s_yield.cap = cap;
    s_yield.len = 0;
    s_yield.msg_id = siot_safr_next_msg_id();
    s_yield.armed = true;
    /* Broadcast: the unit that receives it is the one on that session, and
     * only a unit at level 1 acts on it. No ACK asked: the session ends. */
    const esp_err_t err = siot_safr_send(SAFR_BCAST_MAC, SAFR_MSG_COMMAND, s_yield.msg_id, 0, p, sizeof(p));
    s_yield.armed = false;
    if (err != ESP_OK) ESP_LOGW(TAG, "ROOT_YIELD not built: %s", esp_err_to_name(err));
    return err == ESP_OK ? s_yield.len : 0;
}

static void tx_sink(const uint8_t *frame, size_t len, const uint8_t dst_mac[6], void *ctx)
{
    (void)ctx;
    if (siot_survey_tx(frame, len, dst_mac)) return; /* PARENT_OFFER: ESP-NOW, not a link */
    if (s_yield.armed && frame[4] == SAFR_MSG_COMMAND && siot_get_u16(&frame[5]) == s_yield.msg_id) {
        if (len <= s_yield.cap) {
            memcpy(s_yield.out, frame, len);
            s_yield.len = len;
        }
        return; /* the link layer sends it, on the session of the unit it is for */
    }
    /* COMMANDs the board originates (TEST tap, pending SET_DEVICE /
     * DECOMMISSION) go downlink into the mesh. Everything else it originates
     * (HEARTBEAT, TOPOLOGY, ACK, INSTALLATION, DEVICE_TABLE, EVENT_LOG_DATA)
     * reports up to the tablet. Relayed frames do not pass through here. */
    const siot_link_kind_t kind = (frame[4] == SAFR_MSG_COMMAND || s_tx_to_mesh) ? SIOT_LINK_MESH
                                                                                   : SIOT_LINK_SERIAL;
    if (siot_link_send(kind, dst_mac, frame, len) == ESP_OK) {
        const siot_evt_frame_t ev = {.msg_type = frame[4]};
        siot_evbus_post(SIOT_EVT_SAFR_TX, &ev, sizeof(ev)); /* blue pulse on transmit */
    }
    /* The board's own HEARTBEAT is ALSO broadcast down the mesh (spec §7.3,
     * §9.3): it is the one downlink frame every node hears every 15 s with or
     * without a tablet, so a joined node learns the board is behind the mesh
     * (LED online, board-silence detection) instead of waiting for the
     * tablet's LINK_CHECK or a TEST tap. No root connected: nothing to do. */
    if (frame[4] == SAFR_MSG_HEARTBEAT) {
        const esp_err_t err = siot_link_send(SIOT_LINK_MESH, dst_mac, frame, len);
        if (err != ESP_OK && err != ESP_ERR_INVALID_STATE) {
            ESP_LOGD(TAG, "heartbeat downlink: %s", esp_err_to_name(err));
        }
    }
}

/* TEST button (system reference §3.5 row 5.3): broadcast a COMMAND TEST into
 * the mesh so every node raises its own MANUAL_TEST (a site-wide walk test).
 * The board raises no event of its own; the nodes' MANUAL_TEST frames flow
 * back up and are journaled + forwarded to the tablet. No F_ACK_REQ: the
 * MANUAL_TEST events are the confirmation, not a per-node command ACK. */
static void on_button(siot_evt_id_t id, const void *data, void *ctx)
{
    (void)data; (void)ctx;
    if (id != SIOT_EVT_BUTTON_TAP) return; /* double tap: coord_admin.c */
    const uint8_t payload[2] = {SAFR_CMD_TEST, 0x00}; /* CMD, ARG_LEN = 0 */
    ESP_LOGW(TAG, "TEST tap -> broadcast COMMAND TEST to all nodes");
    siot_safr_set_level(0);
    siot_safr_send(SAFR_BCAST_MAC, SAFR_MSG_COMMAND, siot_safr_next_msg_id(), 0, payload, sizeof(payload));
}

/* A relayed frame (uplink to the tablet, downlink into the mesh): blue pulse + log. */
static void relay(siot_link_kind_t to, const uint8_t *raw, size_t raw_len)
{
    const esp_err_t err = siot_link_send(to, &raw[15], raw, raw_len);
    if (err == ESP_OK) {
        const siot_evt_frame_t ev = {.msg_type = raw[4]};
        siot_evbus_post(SIOT_EVT_SAFR_TX, &ev, sizeof(ev));
    } else {
        ESP_LOGW(TAG, "relay type 0x%02X to %s failed: %s", raw[4],
                 to == SIOT_LINK_MESH ? "mesh (no root connected?)" : "tablet", esp_err_to_name(err));
    }
}

static void send_to_tablet(uint8_t msg_type, const uint8_t dst[6], uint8_t flags,
                           const uint8_t *payload, size_t plen)
{
    siot_safr_send(dst, msg_type, siot_safr_next_msg_id(), flags, payload, plen);
}

static void send_ack(uint16_t acked_msg_id, uint8_t status, uint8_t detail, const uint8_t dst[6])
{
    uint8_t p[4] = {(uint8_t)(acked_msg_id >> 8), (uint8_t)acked_msg_id, status, detail};
    send_to_tablet(SAFR_MSG_ACK, dst, 0, p, sizeof(p));
}

/* A COMMAND the board itself originates into the mesh (pending rename /
 * decommission, lifecycle §3.2). ACK_REQ so the node confirms. */
static void originate_command(const uint8_t dst[6], uint8_t cmd, const uint8_t *args, size_t alen)
{
    uint8_t p[2 + SAFR_MAX_PAYLOAD];
    if (alen > SAFR_MAX_PAYLOAD - 2) return;
    p[0] = cmd;
    p[1] = (uint8_t)alen;
    if (alen) memcpy(&p[2], args, alen);
    siot_safr_set_level(0);
    siot_safr_send(dst, SAFR_MSG_COMMAND, siot_safr_next_msg_id(), SAFR_F_ACK_REQ, p, 2 + alen);
}

/* SET_DEVICE ARGS for a unit: mac ‖ name; the zone slot is reserved since v3.8
 * (length 0 — zone and endereçamento are board-only ids, spec §7.6 / §14.1). */
static size_t build_set_device_args(const siot_devtab_entry_t *e, uint8_t *out)
{
    const size_t n_len = strnlen(e->name, SIOT_NAME_MAX_LEN);
    size_t off = 0;
    memcpy(&out[off], e->mac, 6);
    off += 6;
    out[off++] = (uint8_t)n_len;
    memcpy(&out[off], e->name, n_len);
    off += n_len;
    out[off++] = 0;
    return off;
}

/* The unit just spoke: push whatever the operator queued for it while it was
 * away. One shot per sighting; the node's ACK / NAME_ANNOUNCE confirms. */
static void push_pending(const uint8_t mac[6], uint8_t flags, int64_t t)
{
    if (!(flags & (SIOT_DEV_F_PENDING_RENAME | SIOT_DEV_F_PENDING_DECOMMISSION))) return;
    siot_devtab_entry_t e;
    if (!siot_devtab_get(mac, t, &e)) return;
    char mac_s[SIOT_MAC_STR_LEN];
    if (flags & SIOT_DEV_F_PENDING_DECOMMISSION) {
        ESP_LOGW(TAG, "pending DECOMMISSION -> %s", siot_mac_to_str(mac, mac_s));
        originate_command(mac, SAFR_CMD_DECOMMISSION, mac, 6);
        siot_devtab_clear_flags(mac, SIOT_DEV_F_PENDING_DECOMMISSION);
        return; /* a unit being wiped needs no rename */
    }
    if (flags & SIOT_DEV_F_PENDING_RENAME) {
        uint8_t args[6 + 1 + SIOT_NAME_MAX_LEN + 1];
        const size_t alen = build_set_device_args(&e, args);
        ESP_LOGI(TAG, "pending SET_DEVICE -> %s (%s)", siot_mac_to_str(mac, mac_s), e.name);
        originate_command(mac, SAFR_CMD_SET_DEVICE, args, alen);
        siot_devtab_clear_flags(mac, SIOT_DEV_F_PENDING_RENAME);
    }
}

/* ---- journal (spec §8) — lock held ---------------------------------------- */

static void journal_append(const uint8_t mac[6], const uint8_t payload[SAFR_EVENT_LEN])
{
    journal_entry_t *j = &s_journal[s_journal_top % JOURNAL_CAP];
    j->jrn_seq = ++s_journal_top;
    memcpy(j->mac, mac, 6);
    memcpy(j->payload, payload, SAFR_EVENT_LEN);
}

/* EVENT_LOG_REQ → EVENT_LOG_DATA (spec §7.8 / §7.9). */
static void send_journal(uint32_t since_seq, uint8_t max_count, const uint8_t dst[6])
{
    if (max_count == 0 || max_count > SAFR_LOG_BATCH_DEF) max_count = SAFR_LOG_BATCH_DEF;
    const uint32_t oldest = s_journal_top > JOURNAL_CAP ? s_journal_top - JOURNAL_CAP + 1 : 1;
    uint32_t seq = since_seq + 1 < oldest ? oldest : since_seq + 1;
    uint8_t p[SAFR_LOG_DATA_LEN];

    if (seq > s_journal_top) { /* nothing newer */
        memset(p, 0, sizeof(p));
        siot_put_u32(&p[0], s_journal_top);
        p[4] = SAFR_LOG_F_LAST | SAFR_LOG_F_EMPTY;
        send_to_tablet(SAFR_MSG_EVENT_LOG_DATA, dst, 0, p, sizeof(p));
        return;
    }
    for (uint8_t sent = 0; seq <= s_journal_top && sent < max_count; seq++, sent++) {
        const journal_entry_t *j = &s_journal[(seq - 1) % JOURNAL_CAP];
        siot_put_u32(&p[0], j->jrn_seq);
        p[4] = (seq == s_journal_top || sent == max_count - 1) ? SAFR_LOG_F_LAST : 0;
        memcpy(&p[5], j->mac, 6);
        memcpy(&p[11], j->payload, SAFR_EVENT_LEN);
        send_to_tablet(SAFR_MSG_EVENT_LOG_DATA, dst, 0, p, sizeof(p));
    }
}

/* ---- INSTALLATION / DEVICE_TABLE replies — lock held ----------------------- */

static void send_installation(const uint8_t dst[6], int64_t t)
{
    uint8_t p[SAFR_MAX_PAYLOAD];
    xSemaphoreTake(s_lock, portMAX_DELAY); /* s_snap is shared with emit_topology */
    const size_t n = siot_devtab_snapshot(s_snap, SIOT_DEVTAB_CAP, t);
    const size_t plen = coord_installation_encode(siot_config_code(), s_snap, n, p);
    xSemaphoreGive(s_lock);
    send_to_tablet(SAFR_MSG_INSTALLATION, dst, 0, p, plen);
}

/* ---- firmware update: frames for siot_ota_board (protocol §13) ------------ */

static siot_coordinator_ota_cb_t s_ota_cb;
static void *s_ota_ctx;

void siot_coordinator_set_ota_sink(siot_coordinator_ota_cb_t cb, void *ctx)
{
    s_ota_cb = cb;
    s_ota_ctx = ctx;
}

void siot_coordinator_send_to_tablet(uint8_t msg_type, uint8_t flags, const uint8_t *payload, size_t len)
{
    send_to_tablet(msg_type, SAFR_CENTRAL_MAC, flags, payload, len);
}

void siot_coordinator_ack_tablet(uint16_t acked_msg_id, uint8_t status, uint8_t detail)
{
    send_ack(acked_msg_id, status, detail, SAFR_CENTRAL_MAC);
}

bool siot_coordinator_alarm_recent(void) { return coord_admin_alarm_recent(); }

static siot_coordinator_ota_cb_t s_ota_up_cb;
static void *s_ota_up_ctx;

void siot_coordinator_set_ota_uplink_sink(siot_coordinator_ota_cb_t cb, void *ctx)
{
    s_ota_up_cb = cb;
    s_ota_up_ctx = ctx;
}

uint16_t coord_command_unit_id(const uint8_t mac[6], uint8_t cmd, const uint8_t *args, size_t alen, uint16_t msg_id)
{
    uint8_t p[SAFR_MAX_PAYLOAD];
    if (alen > SAFR_MAX_PAYLOAD - 2) return 0;
    p[0] = cmd;
    p[1] = (uint8_t)alen;
    if (alen) memcpy(&p[2], args, alen);
    const uint16_t id = msg_id ? msg_id : siot_safr_next_msg_id();
    siot_safr_set_level(0);
    siot_safr_send(mac, SAFR_MSG_COMMAND, id, SAFR_F_ACK_REQ, p, 2 + alen);
    return id;
}

uint16_t siot_coordinator_command_unit(const uint8_t mac[6], uint8_t cmd, const uint8_t *args, size_t alen)
{
    return coord_command_unit_id(mac, cmd, args, alen, 0);
}

/* The device table as the cause-and-effect engine sees it (coord_fx.h). */
size_t coord_units_view(coord_fx_unit_t *out, size_t max, int64_t t)
{
    xSemaphoreTake(s_lock, portMAX_DELAY); /* s_snap is shared */
    size_t n = siot_devtab_snapshot(s_snap, SIOT_DEVTAB_CAP, t);
    if (n > max) n = max;
    for (size_t i = 0; i < n; i++) {
        const siot_devtab_entry_t *e = &s_snap[i];
        memcpy(out[i].mac, e->mac, 6);
        out[i].zone_id = e->zone_id;
        out[i].flags = (uint8_t)((coord_fx_has_sounder(e->caps, e->product) ? COORD_FX_U_SOUNDER : 0) |
                                 (e->role != SAFR_ROLE_LEAF ? COORD_FX_U_MAINS : 0) |
                                 (e->state == SIOT_DEV_ONLINE ? COORD_FX_U_ONLINE : 0) |
                                 (e->state == SIOT_DEV_RETIRED ? COORD_FX_U_RETIRED : 0));
    }
    xSemaphoreGive(s_lock);
    return n;
}

void siot_coordinator_ack_unit(const uint8_t mac[6], uint16_t acked_msg_id, uint8_t status, uint8_t detail)
{
    const uint8_t p[4] = {(uint8_t)(acked_msg_id >> 8), (uint8_t)acked_msg_id, status, detail};
    xSemaphoreTake(s_tx_mesh_lock, portMAX_DELAY);
    s_tx_to_mesh = true;
    siot_safr_send(mac, SAFR_MSG_ACK, siot_safr_next_msg_id(), 0, p, sizeof(p));
    s_tx_to_mesh = false;
    xSemaphoreGive(s_tx_mesh_lock);
}

bool siot_coordinator_root(uint8_t mac[6])
{
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const bool known = s_root_known;
    if (known) memcpy(mac, s_root_mac, 6);
    xSemaphoreGive(s_lock);
    return known;
}

static bool is_ota_command(const siot_safr_frame_t *f)
{
    return f->msg_type == SAFR_MSG_COMMAND && f->payload_len >= 1 &&
           f->payload[0] >= SAFR_CMD_OTA_BAUD && f->payload[0] <= SAFR_CMD_OTA_CONTROL;
}

static bool is_ota_push(const siot_safr_frame_t *f)
{
    return f->msg_type >= SAFR_MSG_OTA_PUSH_BEGIN && f->msg_type <= SAFR_MSG_OTA_PUSH_END;
}

/* The endereçamento a unit typed at setup rides its NAME_ANNOUNCE (spec §7.11
 * ADDRESS, ≤ 16 bytes) and the phone's /enroll list. The board turns the name
 * into a label id (spec §14.1): an existing endereçamento of that exact name,
 * else a new one (next free id, when there is room), and gives it to the unit
 * only while the unit has none — the tablet's SET_DEVICE_IDS always wins.
 * Returns true when something changed (a label created, or the unit's id set):
 * the caller tells the tablet. Safe before siot_coordinator_start(). */
static void send_label_table(uint8_t kind, uint8_t page, const uint8_t dst[6]);

bool siot_coordinator_adopt_address(const uint8_t mac[6], const char *address)
{
    if (address == NULL || address[0] == '\0') return false;
    bool changed = false;
    uint16_t id = siot_labels_find(SAFR_LABEL_ADDRESS, address);
    if (id == SAFR_LABEL_ID_NONE) {
        id = siot_labels_next_id(SAFR_LABEL_ADDRESS);
        if (siot_labels_set(SAFR_LABEL_ADDRESS, id, address) != ESP_OK) {
            ESP_LOGW(TAG, "endereçamento \"%s\" not created (table full or bad name)", address);
            return false;
        }
        ESP_LOGI(TAG, "endereçamento \"%s\" created as id %u", address, id);
        if (s_lock) send_label_table(SAFR_LABEL_ADDRESS, 0, SAFR_CENTRAL_MAC);
        changed = true;
    }
    if (siot_devtab_set_address_if_unset(mac, id) == ESP_OK) {
        char mac_s[SIOT_MAC_STR_LEN];
        ESP_LOGI(TAG, "%s -> endereçamento \"%s\" (id %u)", siot_mac_to_str(mac, mac_s), address, id);
        changed = true;
    }
    return changed;
}

/* The board's own identity (spec §7.11, v3.5): it is not an entry of its own
 * device table, so it tells the tablet what it is and what it runs with the
 * same frame every unit uses. ROLE 0xFF: the board has no mesh role. */
static void send_board_announce(const uint8_t dst[6]);
void siot_coordinator_announce_board(void) { send_board_announce(SAFR_CENTRAL_MAC); }

static void send_board_announce(const uint8_t dst[6])
{
    const siot_installation_t *code = siot_config_code();
    uint8_t p[1 + SIOT_NAME_MAX_LEN + 1 + 1 + SAFR_PRODUCT_MAX_LEN];
    const uint8_t name_len = (uint8_t)strnlen(code->name, SIOT_NAME_MAX_LEN);
    size_t off = 0;
    p[off++] = name_len;
    memcpy(&p[off], code->name, name_len); off += name_len;
    p[off++] = 0; /* zone slot reserved since v3.8 (spec §7.11) */
    p[off++] = SIOT_DEV_ROLE_UNKNOWN;
    off += siot_safr_put_product(&p[off], siot_board_def_product(), siot_board_def()->hw_rev,
                                 siot_version_string());
    send_to_tablet(SAFR_MSG_NAME_ANNOUNCE, dst, 0, p, off);
}

/* The layout the tablet on the link understands: set by its last
 * GET_DEVICE_TABLE (format byte: 0 = v3.2 entries, 1 = + product (v3.5),
 * 2 = + label ids and link (v3.8), 3 = + CAPS (v3.17)) and used for the
 * unsolicited push too. A pre-v3.5 tablet never sends the byte and keeps
 * getting the v3.2 entries. */
static uint8_t s_dt_format;

static void send_device_table(uint8_t page, const uint8_t dst[6], int64_t t)
{
    uint8_t p[SAFR_MAX_PAYLOAD];
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const uint8_t fmt = s_dt_format;
    const size_t n = siot_devtab_snapshot(s_snap, SIOT_DEVTAB_CAP, t);
    uint8_t pages = 0;
    if (page != 0) {
        const size_t plen = coord_devtable_encode_page(s_snap, n, t, page, fmt, &pages, p);
        xSemaphoreGive(s_lock);
        if (plen) send_to_tablet(SAFR_MSG_DEVICE_TABLE, dst, 0, p, plen);
        return;
    }
    coord_devtable_encode_page(s_snap, n, t, 1, fmt, &pages, p);
    for (uint8_t i = 1; i <= pages; i++) {
        const size_t plen = coord_devtable_encode_page(s_snap, n, t, i, fmt, NULL, p);
        if (plen) send_to_tablet(SAFR_MSG_DEVICE_TABLE, dst, 0, p, plen);
    }
    xSemaphoreGive(s_lock);
}

/* The DEVICE_TABLE pages that hold these units, each page once, unasked
 * (spec §15.4: PENDING_LIMITS changed — "enviando aos detectores" /
 * "confirmado pelo detector" on the tablet). */
static void push_device_table_pages(const uint8_t (*macs)[6], size_t n_macs, int64_t t)
{
    if (n_macs == 0) return;
    uint8_t want[32] = {0}; /* one bit per page number */
    uint8_t p[SAFR_MAX_PAYLOAD];
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const uint8_t fmt = s_dt_format;
    const size_t n = siot_devtab_snapshot(s_snap, SIOT_DEVTAB_CAP, t);
    for (size_t k = 0; k < n_macs; k++) {
        for (size_t i = 0; i < n; i++) {
            if (!siot_mac_eq(s_snap[i].mac, macs[k])) continue;
            const uint8_t pg = coord_devtable_page_of(s_snap, n, fmt, i);
            if (pg) want[pg >> 3] |= (uint8_t)(1u << (pg & 7));
            break;
        }
    }
    for (unsigned pg = 1; pg <= 255; pg++) {
        if (!(want[pg >> 3] & (1u << (pg & 7)))) continue;
        const size_t plen = coord_devtable_encode_page(s_snap, n, t, (uint8_t)pg, fmt, NULL, p);
        if (plen) send_to_tablet(SAFR_MSG_DEVICE_TABLE, SAFR_BCAST_MAC, 0, p, plen);
    }
    xSemaphoreGive(s_lock);
}

static void push_device_table_page_of(const uint8_t mac[6], int64_t t)
{
    uint8_t one[1][6];
    memcpy(one[0], mac, 6);
    push_device_table_pages((const uint8_t (*)[6])one, 1, t);
}

/* SET_LIMIT / DEL_LIMIT (spec §15.4): every unit whose effective limits the
 * entry decides — the unit itself, or the units of the zone that have no entry
 * of their own — is sent SET_LIMITS (or marked to be), and the DEVICE_TABLE
 * pages of the units whose PENDING_LIMITS changed go to the tablet. `also`
 * (may be NULL) = a unit whose page goes too (an entry just created). Runs in
 * the serial rx task (serialised by s_rx_lock): the static list is safe. */
static uint8_t s_affected[SIOT_DEVTAB_CAP][6];

static void limits_follow_up(uint8_t scope, const uint8_t ref[SAFR_LIMIT_REF_LEN], const uint8_t *also, int64_t t)
{
    size_t n = 0;
    if (scope == SAFR_LIMIT_SCOPE_UNIT) {
        memcpy(s_affected[n++], ref, 6);
    } else {
        n = siot_devtab_macs_in_zone(siot_safr_limit_ref_zone(ref), s_affected, SIOT_DEVTAB_CAP);
    }
    size_t changed = 0;
    for (size_t i = 0; i < n; i++) {
        if (scope == SAFR_LIMIT_SCOPE_ZONE && siot_limits_has_unit(s_affected[i])) continue; /* its own entry wins */
        if (coord_limits_refresh(s_affected[i], t) || (also && siot_mac_eq(also, s_affected[i]))) {
            if (changed != i) memcpy(s_affected[changed], s_affected[i], 6);
            changed++;
        }
    }
    push_device_table_pages((const uint8_t (*)[6])s_affected, changed, t);
}

/* LABEL_TABLE (spec §14.2): the pages of one kind (`page` 0 = all), or of
 * both kinds when `kind` is 0. */
static void send_label_table(uint8_t kind, uint8_t page, const uint8_t dst[6])
{
    if (kind == 0) {
        send_label_table(SAFR_LABEL_ZONE, page, dst);
        send_label_table(SAFR_LABEL_ADDRESS, page, dst);
        return;
    }
    siot_safr_label_t labels[SAFR_LABEL_CAP];
    uint16_t rev = 0;
    const size_t n = siot_labels_snapshot(kind, labels, SAFR_LABEL_CAP, &rev);
    uint8_t p[SAFR_MAX_PAYLOAD];
    uint8_t pages = 0;
    if (page != 0) {
        const size_t plen = siot_safr_label_table_encode(p, kind, rev, labels, n, page, &pages);
        if (plen) send_to_tablet(SAFR_MSG_LABEL_TABLE, dst, 0, p, plen);
        return;
    }
    siot_safr_label_table_encode(p, kind, rev, labels, n, 1, &pages);
    for (uint8_t i = 1; i <= pages; i++) {
        const size_t plen = siot_safr_label_table_encode(p, kind, rev, labels, n, i, NULL);
        if (plen) send_to_tablet(SAFR_MSG_LABEL_TABLE, dst, 0, p, plen);
    }
}

/* ---- uplink (mesh → tablet) ------------------------------------------------ */

static uint8_t role_hint(const siot_safr_frame_t *f)
{
    if (f->msg_type == SAFR_MSG_TOPOLOGY && f->payload_len >= 5) return f->payload[4];
    if (f->msg_type == SAFR_MSG_NAME_ANNOUNCE && f->payload_len >= 2) {
        const size_t n = f->payload[0];
        if (1 + n < f->payload_len) {
            const size_t z = f->payload[1 + n];
            const size_t role_off = 2 + n + z;
            if (role_off < f->payload_len) return f->payload[role_off];
        }
    }
    return SIOT_DEV_ROLE_UNKNOWN;
}

static void adopt_name_announce(const siot_safr_frame_t *f, uint8_t role)
{
    if (f->payload_len < 2) return;
    const size_t n = f->payload[0];
    if (n > SIOT_NAME_MAX_LEN || 1 + n >= f->payload_len) return;
    const size_t z = f->payload[1 + n];
    if (z > SIOT_ZONE_MAX_LEN || 2 + n + z > f->payload_len) return;
    char name[SIOT_NAME_MAX_LEN + 1], address[SIOT_ZONE_MAX_LEN + 1];
    memcpy(name, &f->payload[1], n);
    name[n] = '\0';
    memcpy(address, &f->payload[2 + n], z);
    address[z] = '\0';
    siot_devtab_entry_t before;
    const bool known = siot_devtab_get(f->src_mac, now_ms(), &before);
    siot_devtab_announce(f->src_mac, name, role);
    if (siot_coordinator_adopt_address(f->src_mac, address)) {
        send_device_table(0, SAFR_BCAST_MAC, now_ms()); /* the tablet sees it now, not at its next sync */
    }

    /* v3.5: PRODUCT ‖ HW_REV ‖ FW after the ROLE byte. Absent on older units. */
    const size_t ext = 2 + n + z + 1;
    if (ext < f->payload_len) {
        uint16_t product;
        uint8_t hw_rev;
        char fw[SAFR_FW_MAX_LEN + 1];
        const size_t used = siot_safr_get_product(&f->payload[ext], f->payload_len - ext, &product, &hw_rev, fw);
        if (used) {
            siot_devtab_set_product(f->src_mac, product, hw_rev, fw);
            /* v3.17: CAPS after FW, read only when both bytes are there. */
            const size_t caps_off = ext + used;
            if (caps_off + SAFR_CAPS_LEN <= f->payload_len) {
                siot_devtab_set_caps(f->src_mac, siot_get_u16(&f->payload[caps_off]));
            }
        }
    }

    /* v3.17 §15.4: every NAME_ANNOUNCE (a mains unit's boot, a battery unit's
     * bind) gets the unit its limits again — it repairs a replaced or
     * reflashed unit. Only a unit with a sensor (CAPS).
     * §15.7: a battery unit also says its name every ~10 min as insurance
     * (§12.9). That one changes nothing and must not cost it a mailbox frame
     * and the tablet a "pending" every 10 minutes: an announce from a battery
     * unit that was ONLINE, has confirmed its limits and says the same CAPS
     * and firmware as before sends nothing. One that was missing, is new,
     * changed image or sensors, or still owes its ACK is sent them. */
    const int64_t t = now_ms();
    siot_devtab_entry_t after;
    const bool repeat = role == SAFR_ROLE_LEAF && known && before.state == SIOT_DEV_ONLINE &&
                        !(before.flags & SIOT_DEV_F_PENDING_LIMITS) && siot_devtab_get(f->src_mac, t, &after) &&
                        after.caps == before.caps && strcmp(after.fw, before.fw) == 0;
    if (!repeat && coord_limits_refresh(f->src_mac, t)) push_device_table_page_of(f->src_mac, t);
}

static void handle_uplink(const siot_safr_frame_t *f, const uint8_t *raw, size_t raw_len, bool dup)
{
    const int64_t t = now_ms();
    uint8_t flags = 0;
    const uint8_t role = role_hint(f);
    /* Discovery (lifecycle §3.2): runs after CCM, so a spoofed header cannot
     * touch the table. A retired MAC is dropped here: not journaled, not
     * relayed, not counted. */
    if (siot_devtab_touch(f->src_mac, t, epoch_now(), role, &flags)) {
        char mac_s[SIOT_MAC_STR_LEN];
        ESP_LOGD(TAG, "retired unit %s still transmitting: dropped", siot_mac_to_str(f->src_mac, mac_s));
        return;
    }
    if (!dup && f->msg_type == SAFR_MSG_NAME_ANNOUNCE) adopt_name_announce(f, role);
    /* Its place in the mesh, for the rollout's order (deepest first, root last). */
    if (f->msg_type == SAFR_MSG_HEARTBEAT && f->payload_len >= 20) {
        siot_devtab_set_layer(f->src_mac, f->payload[19]);
    } else if (f->msg_type == SAFR_MSG_TOPOLOGY && f->payload_len >= 6) {
        siot_devtab_set_layer(f->src_mac, f->payload[5]);
    }

    xSemaphoreTake(s_lock, portMAX_DELAY);
    if ((f->msg_type == SAFR_MSG_HEARTBEAT && f->payload_len >= 20 && f->payload[19] == 1) ||
        (f->msg_type == SAFR_MSG_TOPOLOGY && f->payload_len >= 6 && f->payload[4] == SAFR_ROLE_ROOT &&
         f->payload[5] == 1)) {
        memcpy(s_root_mac, f->src_mac, 6);
        s_root_known = true;
    }
    if (!dup && f->msg_type == SAFR_MSG_EVENT && f->payload_len == SAFR_EVENT_LEN) {
        journal_append(f->src_mac, f->payload);
        if (f->payload[0] == SAFR_EVT_ALARM) coord_admin_note_alarm(); /* no admin window mid-alarm */
    }
    xSemaphoreGive(s_lock);
    /* Forwarded unchanged, fast retries included: the tablet ACKs every time. */
    relay(SIOT_LINK_SERIAL, raw, raw_len);
    if (s_ota_up_cb && (f->msg_type == SAFR_MSG_OTA_STATUS || f->msg_type == SAFR_MSG_OTA_RESULT ||
                        f->msg_type == SAFR_MSG_ACK)) {
        s_ota_up_cb(f, dup, s_ota_up_ctx); /* the rollout (§13.4) */
    }
    if (!dup) push_pending(f->src_mac, flags, t);
    if (!dup) {
        /* v3.17 §15.4: the unit's ACK of its SET_LIMITS clears PENDING_LIMITS;
         * while it is set, any frame of the unit sends them again (≤ 1/min). */
        bool limits_changed = false;
        if (f->msg_type == SAFR_MSG_ACK && f->payload_len >= 4) {
            limits_changed = coord_limits_on_ack(f->src_mac, siot_get_u16(&f->payload[0]), f->payload[2],
                                                 f->payload[3], t);
        }
        if (!limits_changed && (flags & SIOT_DEV_F_PENDING_LIMITS)) limits_changed = coord_limits_heard(f->src_mac, t);
        if (limits_changed) push_device_table_page_of(f->src_mac, t);
        /* v3.18 §14.6: after latching and journaling, the rules — queued for
         * the coordinator's task, never judged in this rx path. */
        coord_rules_on_uplink(f, t);
    }
}

/* ---- downlink (tablet → board / mesh) -------------------------------------- */

static bool parse_set_device(const uint8_t *a, size_t alen, uint8_t mac[6],
                             char name[SIOT_NAME_MAX_LEN + 1], char zone[SIOT_ZONE_MAX_LEN + 1])
{
    if (alen < 8) return false;
    memcpy(mac, a, 6);
    const size_t n = a[6];
    if (n > SIOT_NAME_MAX_LEN || 7 + n >= alen) return false;
    const size_t z = a[7 + n];
    if (z > SIOT_ZONE_MAX_LEN || 8 + n + z != alen) return false;
    memcpy(name, &a[7], n);
    name[n] = '\0';
    memcpy(zone, &a[8 + n], z);
    zone[z] = '\0';
    return true;
}

static bool is_online(const uint8_t mac[6], int64_t t)
{
    siot_devtab_entry_t e;
    return siot_devtab_get(mac, t, &e) && e.state == SIOT_DEV_ONLINE;
}

static uint8_t detail_for(esp_err_t err)
{
    switch (err) {
    case ESP_OK:                return SAFR_ACK_D_NONE;
    case ESP_ERR_NOT_FOUND:     return SAFR_ACK_D_UNKNOWN_MAC;
    case ESP_ERR_NO_MEM:        return SAFR_ACK_D_TABLE_FULL;
    case ESP_ERR_INVALID_STATE: return SAFR_ACK_D_NOT_RETIRED;
    default:                    return SAFR_ACK_D_REFUSED;
    }
}

/* v3.2 lifecycle commands (spec §7.6, lifecycle §3.2). Returns true when the
 * command was consumed here (board-only, or refused); false = legacy path. */
static bool handle_lifecycle_command(const siot_safr_frame_t *f, const uint8_t *raw, size_t raw_len, bool dup)
{
    const uint8_t cmd = f->payload[0];
    const size_t alen = f->payload_len >= 2 ? f->payload[1] : 0;
    const uint8_t *a = &f->payload[2];
    if (f->payload_len < 2 + alen) {
        send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS, f->src_mac);
        return true;
    }
    const int64_t t = now_ms();
    const uint8_t *board_mac = siot_identity_get()->mac;
    char mac_s[SIOT_MAC_STR_LEN];

    switch (cmd) {
    case SAFR_CMD_GET_INSTALLATION:
        send_installation(f->src_mac, t); /* the reply is the confirmation */
        return true;

    case SAFR_CMD_GET_DEVICE_TABLE:
        s_dt_format = alen >= 2 && a[1] <= 3 ? a[1] : 0; /* format byte; absent = v3.2 entries */
        send_device_table(alen >= 1 ? a[0] : 0, f->src_mac, t);
        if (s_dt_format >= 1) send_board_announce(f->src_mac); /* a v3.5 tablet: and this is me */
        if (s_dt_format >= 2) send_label_table(0, 0, f->src_mac);  /* v3.8: the names behind the ids */
        return true;

    case SAFR_CMD_SET_DEVICE: {
        uint8_t mac[6];
        char name[SIOT_NAME_MAX_LEN + 1], zone[SIOT_ZONE_MAX_LEN + 1];
        if (!parse_set_device(a, alen, mac, name, zone) || !siot_mac_eq(mac, f->dst_mac)) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS, f->src_mac);
            return true;
        }
        (void)zone; /* reserved slot since v3.8 (spec §7.6) */
        const bool online = is_online(mac, t);
        const esp_err_t err = dup ? ESP_OK : siot_devtab_set_name(mac, name, online);
        ESP_LOGI(TAG, "SET_DEVICE %s -> %s (%s)", siot_mac_to_str(mac, mac_s), name,
                 online ? "online, relayed" : "offline, pending");
        send_ack(f->msg_id, err == ESP_OK ? SAFR_ACK_OK : SAFR_ACK_ERROR, detail_for(err), f->src_mac);
        if (err == ESP_OK && !dup) {
            relay(SIOT_LINK_MESH, raw, raw_len); /* the node ACKs + re-announces */
            if (online) siot_devtab_clear_flags(mac, SIOT_DEV_F_PENDING_RENAME);
        }
        return true;
    }

    case SAFR_CMD_SET_DEVICE_IDS: { /* v3.8 §14.1: board-only, never relayed */
        uint8_t mac[6];
        uint16_t zone_id, address_id;
        if (!siot_safr_set_device_ids_decode(a, alen, mac, &zone_id, &address_id) ||
            siot_mac_is_bcast(mac) || siot_mac_eq(mac, board_mac)) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, alen != 10 ? SAFR_ACK_D_BAD_ARGS : SAFR_ACK_D_REFUSED, f->src_mac);
            return true;
        }
        if (!siot_labels_exists(SAFR_LABEL_ZONE, zone_id) || !siot_labels_exists(SAFR_LABEL_ADDRESS, address_id)) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_UNKNOWN_ID, f->src_mac);
            return true;
        }
        siot_devtab_entry_t before;
        const uint16_t zone_before = siot_devtab_get(mac, t, &before) ? before.zone_id : SAFR_LABEL_ID_NONE;
        const esp_err_t err = dup ? ESP_OK : siot_devtab_set_ids(mac, zone_id, address_id);
        ESP_LOGI(TAG, "SET_DEVICE_IDS %s -> zone %u, address %u", siot_mac_to_str(mac, mac_s), zone_id, address_id);
        send_ack(f->msg_id, err == ESP_OK ? SAFR_ACK_OK : SAFR_ACK_ERROR, detail_for(err), f->src_mac);
        /* v3.17 §15.4: a new zone is new effective limits, unless the unit
         * has an entry of its own. */
        if (err == ESP_OK && !dup && zone_before != zone_id && !siot_limits_has_unit(mac) &&
            coord_limits_refresh(mac, t)) {
            push_device_table_page_of(mac, t);
        }
        return true;
    }

    case SAFR_CMD_SET_LABEL: { /* v3.8 §14.2: board-only */
        uint8_t kind;
        uint16_t id;
        char name[SAFR_LABEL_NAME_MAX + 1];
        if (!siot_safr_set_label_decode(a, alen, &kind, &id, name)) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS, f->src_mac);
            return true;
        }
        const esp_err_t err = dup ? ESP_OK : siot_labels_set(kind, id, name);
        ESP_LOGI(TAG, "SET_LABEL kind %u id %u \"%s\": %s", kind, id, name, esp_err_to_name(err));
        send_ack(f->msg_id, err == ESP_OK ? SAFR_ACK_OK : SAFR_ACK_ERROR,
                 err == ESP_ERR_NO_MEM ? SAFR_ACK_D_TABLE_FULL : detail_for(err), f->src_mac);
        if (err == ESP_OK) send_label_table(kind, 0, f->src_mac); /* the table as the board holds it */
        return true;
    }

    case SAFR_CMD_DEL_LABEL: { /* v3.8: board-only; refused while referenced */
        uint8_t kind;
        uint16_t id;
        if (!siot_safr_del_label_decode(a, alen, &kind, &id)) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS, f->src_mac);
            return true;
        }
        if (siot_devtab_uses_label(kind, id) ||
            (kind == SAFR_LABEL_ZONE && (siot_limits_zone_used(id) || siot_rules_zone_used(id)))) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_IN_USE, f->src_mac);
            return true;
        }
        const esp_err_t err = dup ? ESP_OK : siot_labels_del(kind, id);
        /* The removed units that still carried it carry none from now on. */
        const size_t cleared = (err == ESP_OK && !dup) ? siot_devtab_clear_label(kind, id) : 0;
        if (err == ESP_OK && !dup && kind == SAFR_LABEL_ZONE) {
            /* Its limit entry, if one was left, had both pairs off (or the
             * delete was refused above): it goes with the zone. */
            uint8_t zref[SAFR_LIMIT_REF_LEN];
            siot_safr_limit_zone_ref(zref, id);
            if (siot_limits_del(SAFR_LIMIT_SCOPE_ZONE, zref) == ESP_OK) coord_limits_send_table(0, f->src_mac);
        }
        ESP_LOGI(TAG, "DEL_LABEL kind %u id %u: %s (%u removed unit%s let go of it)", kind, id, esp_err_to_name(err),
                 (unsigned)cleared, cleared == 1 ? "" : "s");
        send_ack(f->msg_id, err == ESP_OK ? SAFR_ACK_OK : SAFR_ACK_ERROR,
                 err == ESP_ERR_NOT_FOUND ? SAFR_ACK_D_UNKNOWN_ID : detail_for(err), f->src_mac);
        if (err == ESP_OK) send_label_table(kind, 0, f->src_mac);
        return true;
    }

    case SAFR_CMD_GET_LABELS: /* v3.8: board-only; the reply is the confirmation */
        if (alen >= 1 && a[0] != 0 && a[0] != SAFR_LABEL_ZONE && a[0] != SAFR_LABEL_ADDRESS) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS, f->src_mac);
            return true;
        }
        send_label_table(alen >= 1 ? a[0] : 0, alen >= 2 ? a[1] : 0, f->src_mac);
        return true;

    case SAFR_CMD_SET_LIMIT: { /* v3.17 §15.3: board-only, never relayed */
        siot_safr_limit_t l;
        if (!siot_safr_set_limit_decode(a, alen, &l)) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS, f->src_mac);
            return true;
        }
        if (l.scope == SAFR_LIMIT_SCOPE_UNIT && (siot_mac_is_bcast(l.ref) || siot_mac_eq(l.ref, board_mac))) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_REFUSED, f->src_mac);
            return true;
        }
        if (l.scope == SAFR_LIMIT_SCOPE_ZONE && !siot_labels_exists(SAFR_LABEL_ZONE, siot_safr_limit_ref_zone(l.ref))) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_UNKNOWN_ID, f->src_mac);
            return true;
        }
        esp_err_t err = ESP_OK;
        bool created = false;
        if (!dup) {
            if (l.scope == SAFR_LIMIT_SCOPE_UNIT) { /* unknown unit: a new `expected` entry, as SET_DEVICE */
                siot_devtab_entry_t e;
                created = !siot_devtab_get(l.ref, t, &e);
                if (created) err = siot_devtab_hint(l.ref, "");
            }
            if (err == ESP_OK) err = siot_limits_set(&l, NULL);
        }
        ESP_LOGI(TAG, "SET_LIMIT scope %u %s flags 0x%02X: %s", l.scope,
                 l.scope == SAFR_LIMIT_SCOPE_UNIT ? siot_mac_to_str(l.ref, mac_s) : "zone", l.v.flags,
                 esp_err_to_name(err));
        send_ack(f->msg_id, err == ESP_OK ? SAFR_ACK_OK : SAFR_ACK_ERROR,
                 err == ESP_ERR_NO_MEM        ? SAFR_ACK_D_TABLE_FULL
                 : err == ESP_ERR_INVALID_ARG ? SAFR_ACK_D_BAD_ARGS
                                              : detail_for(err),
                 f->src_mac);
        if (err == ESP_OK) coord_limits_send_table(0, f->src_mac); /* every page: the table as the board holds it */
        if (err == ESP_OK && !dup) limits_follow_up(l.scope, l.ref, created ? l.ref : NULL, t);
        return true;
    }

    case SAFR_CMD_DEL_LIMIT: { /* v3.17: board-only; the unit then follows its zone again */
        uint8_t scope;
        uint8_t ref[SAFR_LIMIT_REF_LEN];
        if (!siot_safr_del_limit_decode(a, alen, &scope, ref)) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_BAD_ARGS, f->src_mac);
            return true;
        }
        const esp_err_t err = dup ? ESP_OK : siot_limits_del(scope, ref);
        ESP_LOGI(TAG, "DEL_LIMIT scope %u %s: %s", scope,
                 scope == SAFR_LIMIT_SCOPE_UNIT ? siot_mac_to_str(ref, mac_s) : "zone", esp_err_to_name(err));
        send_ack(f->msg_id, err == ESP_OK ? SAFR_ACK_OK : SAFR_ACK_ERROR,
                 err == ESP_ERR_NOT_FOUND ? SAFR_ACK_D_UNKNOWN_ID : detail_for(err), f->src_mac);
        if (err == ESP_OK) coord_limits_send_table(0, f->src_mac);
        if (err == ESP_OK && !dup) limits_follow_up(scope, ref, NULL, t);
        return true;
    }

    case SAFR_CMD_SET_LIMITS: /* v3.17 §15.4: only the board originates it, from its table */
        ESP_LOGW(TAG, "SET_LIMITS from the tablet refused: limits go through SET_LIMIT (§15.3)");
        send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_REFUSED, f->src_mac);
        return true;

    case SAFR_CMD_GET_LIMITS: /* v3.17: board-only; the reply is the confirmation */
        coord_limits_send_table(alen >= 1 ? a[0] : 0, f->src_mac);
        return true;

    case SAFR_CMD_SET_RULE: /* v3.18 §14: board-only, never relayed (coord_rules.c) */
    case SAFR_CMD_DEL_RULE:
    case SAFR_CMD_GET_RULES:
    case SAFR_CMD_SET_ACTION:
    case SAFR_CMD_DEL_ACTION:
    case SAFR_CMD_GET_ACTIONS:
        return coord_rules_command(f, cmd, a, alen, dup);

    case SAFR_CMD_RETIRE_DEVICE:
    case SAFR_CMD_UNRETIRE_DEVICE:
    case SAFR_CMD_FORGET_DEVICE: {
        if (alen != 6 || siot_mac_eq(a, board_mac) || siot_mac_is_bcast(a)) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, alen != 6 ? SAFR_ACK_D_BAD_ARGS : SAFR_ACK_D_REFUSED, f->src_mac);
            return true;
        }
        esp_err_t err = ESP_OK;
        if (!dup) {
            err = cmd == SAFR_CMD_RETIRE_DEVICE   ? siot_devtab_retire(a, false)
                : cmd == SAFR_CMD_UNRETIRE_DEVICE ? siot_devtab_unretire(a)
                                                  : siot_devtab_forget(a);
        }
        ESP_LOGI(TAG, "cmd 0x%02X %s: %s", cmd, siot_mac_to_str(a, mac_s), esp_err_to_name(err));
        send_ack(f->msg_id, err == ESP_OK ? SAFR_ACK_OK : SAFR_ACK_ERROR, detail_for(err), f->src_mac);
        return true;
    }

    case SAFR_CMD_REPLACE_DEVICE: {
        if (alen != 12 || siot_mac_eq(a, board_mac) || siot_mac_eq(&a[6], board_mac) ||
            siot_mac_is_bcast(a) || siot_mac_is_bcast(&a[6]) || siot_mac_eq(a, &a[6])) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, alen != 12 ? SAFR_ACK_D_BAD_ARGS : SAFR_ACK_D_REFUSED, f->src_mac);
            return true;
        }
        bool old_online = false;
        const esp_err_t err = dup ? ESP_OK : siot_devtab_replace(a, &a[6], t, &old_online);
        send_ack(f->msg_id, err == ESP_OK ? SAFR_ACK_OK : SAFR_ACK_ERROR, detail_for(err), f->src_mac);
        if (err == ESP_OK && !dup) {
            char new_s[SIOT_MAC_STR_LEN];
            ESP_LOGW(TAG, "REPLACE %s -> %s (old %s)", siot_mac_to_str(a, mac_s), siot_mac_to_str(&a[6], new_s),
                     old_online ? "online: decommissioning" : "offline: retired");
            if (old_online) {
                originate_command(a, SAFR_CMD_DECOMMISSION, a, 6);
                siot_devtab_clear_flags(a, SIOT_DEV_F_PENDING_DECOMMISSION);
            }
            if (is_online(&a[6], t)) {
                siot_devtab_entry_t e;
                if (siot_devtab_get(&a[6], t, &e)) {
                    uint8_t args[6 + 1 + SIOT_NAME_MAX_LEN + 1];
                    originate_command(&a[6], SAFR_CMD_SET_DEVICE, args, build_set_device_args(&e, args));
                    siot_devtab_clear_flags(&a[6], SIOT_DEV_F_PENDING_RENAME);
                }
            }
        }
        return true;
    }

    case SAFR_CMD_DECOMMISSION: {
        /* Never broadcast, ARGS must equal DST, never the board itself. */
        if (alen != 6 || !siot_mac_eq(a, f->dst_mac) || siot_mac_is_bcast(a) || siot_mac_eq(a, board_mac)) {
            send_ack(f->msg_id, SAFR_ACK_ERROR, alen != 6 ? SAFR_ACK_D_BAD_ARGS : SAFR_ACK_D_REFUSED, f->src_mac);
            return true;
        }
        const bool online = is_online(a, t);
        const esp_err_t err = dup ? ESP_OK : siot_devtab_retire(a, !online);
        ESP_LOGW(TAG, "DECOMMISSION %s (%s)", siot_mac_to_str(a, mac_s), online ? "relayed" : "pending");
        send_ack(f->msg_id, err == ESP_OK ? SAFR_ACK_OK : SAFR_ACK_ERROR, detail_for(err), f->src_mac);
        if (err == ESP_OK && !dup) relay(SIOT_LINK_MESH, raw, raw_len);
        return true;
    }

    case SAFR_CMD_SET_INSTALLATION:
    case SAFR_CMD_GET_CODE:
        /* Setup channel only (spec §3.1): on the installation key they are refused. */
        send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_REFUSED, f->src_mac);
        return true;

    default:
        return false;
    }
}

/* RESTART addressed to the board (spec §7.6 v3.10): the ACK went up the
 * serial link first. Runs in the esp_timer task, not the rx path. */
static esp_timer_handle_t s_restart_timer;

static void restart_cb(void *arg)
{
    (void)arg;
    ESP_LOGW(TAG, "RESTART: asked by the central — restarting");
    esp_restart();
}

static void handle_downlink(const siot_safr_frame_t *f, const uint8_t *raw, size_t raw_len, bool dup)
{
    if (is_ota_push(f) || is_ota_command(f)) { /* board only, never relayed (§13.3, §13.6) */
        if (s_ota_cb) s_ota_cb(f, dup, s_ota_ctx);
        /* DETAIL of an OTA message is a §13.7 REASON: 13 BUSY = "not now, not here" (the
         * general REFUSED is 0x05, which reads SHA_FAIL in that list). */
        else if (f->flags & SAFR_F_ACK_REQ) send_ack(f->msg_id, SAFR_ACK_ERROR, 13, f->src_mac);
        return;
    }
    if (f->msg_type == SAFR_MSG_COMMAND && f->payload_len >= 1 &&
        handle_lifecycle_command(f, raw, raw_len, dup)) {
        return;
    }
    switch (f->msg_type) {
    case SAFR_MSG_COMMAND:   /* every legacy device command */
        if (f->payload_len >= 1 && f->payload[0] == SAFR_CMD_RESTART) {
            /* Spec §7.6 v3.10: a plain restart of ONE unit, nothing erased.
             * Never broadcast. Addressed to the board: the board itself —
             * the ACK first, the restart 300 ms later, never relayed. To any
             * other unit: ACKed and relayed below, like every command. */
            if (siot_mac_is_bcast(f->dst_mac)) {
                send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_REFUSED, f->src_mac);
                return;
            }
            if (siot_mac_eq(f->dst_mac, siot_identity_get()->mac)) {
                if (s_restart_timer == NULL) {
                    const esp_timer_create_args_t targs = {.callback = restart_cb, .name = "restart"};
                    esp_timer_create(&targs, &s_restart_timer);
                }
                if (s_restart_timer == NULL) {
                    send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_REFUSED, f->src_mac);
                    return;
                }
                send_ack(f->msg_id, SAFR_ACK_OK, SAFR_ACK_D_NONE, f->src_mac);
                if (!dup) esp_timer_start_once(s_restart_timer, 300 * 1000);
                return;
            }
        }
        if (f->payload_len >= 1 && f->payload[0] == SAFR_CMD_ROOT_TAKE) {
            /* Spec §7.6 v3.11: the central chose ONE unit to be the root.
             * Never broadcast, never the board. The board remembers the
             * choice (when that unit dials, it takes the root and the old
             * root is told to yield — link_mesh_board.c), then ACKs and
             * relays the command below, like every command. */
            if (siot_mac_is_bcast(f->dst_mac) || siot_mac_eq(f->dst_mac, siot_identity_get()->mac)) {
                send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_REFUSED, f->src_mac);
                return;
            }
            siot_link_mesh_board_designate_root(f->dst_mac);
        }
        if (f->payload_len >= 1 && f->payload[0] == SAFR_CMD_SOUND && siot_mac_is_bcast(f->dst_mac)) {
            /* Spec §7.6 v3.18: SOUND is for ONE unit, never broadcast. */
            send_ack(f->msg_id, SAFR_ACK_ERROR, SAFR_ACK_D_REFUSED, f->src_mac);
            return;
        }
        if (!dup && f->payload_len >= 1 && (f->payload[0] == SAFR_CMD_SILENCE || f->payload[0] == SAFR_CMD_RESET)) {
            /* Spec §14.6: SILENCE / RESET passing through the board end what it
             * holds for the units they address (broadcast = all). Relayed below
             * as always; the units stop by themselves. */
            coord_rules_on_quiet(f->dst_mac, f->payload[0] == SAFR_CMD_RESET);
        }
        if (f->payload_len >= 1 && f->payload[0] == SAFR_CMD_LINK_CHECK) {
            /* Spec §9.3: supervision of the tablet → board direction — the
             * board is the "root" that answers it. Not relayed: every node
             * would ACK it every 30 s (a burst of N ACKs up the one serial
             * link), and nodes have their proof of the board from its own
             * HEARTBEAT going down every 15 s (§7.3). */
            send_ack(f->msg_id, SAFR_ACK_OK, SAFR_ACK_D_NONE, f->src_mac);
            return;
        }
        /* fall through */
    case SAFR_MSG_TIME_SYNC:
        if (f->msg_type == SAFR_MSG_TIME_SYNC && !dup && f->payload_len >= 5) {
            /* Spec §7.7 / §14.6: the board's local time for the TIME conditions. */
            coord_rules_on_time_sync(siot_get_u32(&f->payload[0]), (int8_t)f->payload[4]);
        }
        send_ack(f->msg_id, SAFR_ACK_OK, SAFR_ACK_D_NONE, f->src_mac); /* board ACKs every time */
        /* Relayed every time, the duplicates too (spec §9.1, v3.6): a
         * duplicate is the tablet's retransmission (same MSG_ID, fresh
         * MSG_CTR) for a unit whose own ACK has not come back — the first
         * copy was lost on a hop down the mesh, where every hop is one
         * broadcast with no retry. Nodes dedupe (process once, ACK every
         * time) and relay it onward likewise. Before, the board's own ACK
         * ended the tablet's retries and the one copy was all a unit got. */
        relay(SIOT_LINK_MESH, raw, raw_len); /* nodes ACK on their own */
        return;
    case SAFR_MSG_EVENT_LOG_REQ:
        if (f->payload_len >= 5) {
            xSemaphoreTake(s_lock, portMAX_DELAY);
            send_journal(siot_get_u32(&f->payload[0]), f->payload[4], f->src_mac);
            xSemaphoreGive(s_lock);
        }
        return;
    case SAFR_MSG_ACK:
        if (!dup) relay(SIOT_LINK_MESH, raw, raw_len); /* the §14 item 4 fix */
        return;
    default:
        return; /* unknown downlink type: dropped */
    }
}

static void on_frame(const siot_safr_frame_t *f, const uint8_t *raw, size_t raw_len, bool dup, void *ctx)
{
    (void)ctx;
    if (s_rx_kind == SIOT_LINK_MESH) {
        if (is_ota_push(f)) return; /* §13.3: a push comes from the tablet, never from the mesh */
        handle_uplink(f, raw, raw_len, dup);
    } else {
        handle_downlink(f, raw, raw_len, dup);
    }
}

/* Root TCP session (link_mesh_board.c). UP: a root just connected — send our
 * HEARTBEAT now, up and down, so the whole re-formed tree has its proof of
 * the board within a second and announces itself (netcore's pending
 * announce) instead of at the next 15 s tick. DOWN: the root we knew is
 * gone — mark it missing and push the device table to the tablet unasked. */
static void on_link(siot_evt_id_t id, const void *data, void *ctx)
{
    (void)ctx;
    if (((const siot_evt_link_t *)data)->link_kind != SIOT_LINK_MESH) return;
    if (id == SIOT_EVT_LINK_UP) {
        emit_heartbeat();
        return;
    }
    uint8_t mac[6];
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const bool known = s_root_known;
    memcpy(mac, s_root_mac, 6);
    xSemaphoreGive(s_lock);
    if (!known) return;
    const int64_t t = now_ms();
    char mac_s[SIOT_MAC_STR_LEN];
    if (siot_devtab_mark_missing(mac, t) == ESP_OK) {
        ESP_LOGW(TAG, "root %s session dropped -> MISSING, pushing DEVICE_TABLE", siot_mac_to_str(mac, mac_s));
        send_device_table(0, SAFR_BCAST_MAC, t);
    }
}

/* Both links deliver here (their own tasks); the dispatcher is keyed by
 * MSG_TYPE only, so remember the link for the handler. Each link's rx runs
 * in its own task, so the pair (set kind, dispatch) is serialised by s_rx_lock. */
static SemaphoreHandle_t s_rx_lock;

static void on_link_rx(siot_link_kind_t kind, const uint8_t *frame, size_t len, void *ctx)
{
    (void)ctx;
    xSemaphoreTake(s_rx_lock, portMAX_DELAY);
    s_rx_kind = kind;
    const siot_safr_rx_result_t r = siot_safr_rx(frame, len);
    xSemaphoreGive(s_rx_lock);
    /* A byte-identical retransmission from the mesh (a node's custody retry
     * for a leaf EVENT whose ACK was lost, protocol §12.6) is a "replay" to
     * this board's RAM table but must still reach the tablet, which ACKs
     * every ack-required frame (spec §9.1); nothing here processes it twice. */
    if (r == SIOT_SAFR_RX_REPLAY && kind == SIOT_LINK_MESH) relay(SIOT_LINK_SERIAL, frame, len);
    /* Setup channel on USB (spec §3.1): SYSTEM_ID 0x0000 frames are foreign
     * to the installation key but may carry GET_CODE under the sticker key. */
    if (r == SIOT_SAFR_RX_FOREIGN && kind == SIOT_LINK_SERIAL && coord_setup_handle(frame, len, true)) return;
    char src[SIOT_MAC_STR_LEN];
    ESP_LOGI(TAG, "rx %s type 0x%02X id %u from %s: %d", kind == SIOT_LINK_MESH ? "mesh" : "tablet",
             frame[4], siot_get_u16(&frame[5]), siot_mac_to_str(&frame[9], src), (int)r);
    if (r == SIOT_SAFR_RX_OK || r == SIOT_SAFR_RX_DUPLICATE) {
        siot_evt_frame_t ev = {.msg_type = frame[4]};
        memcpy(ev.src_mac, &frame[9], 6);
        siot_evbus_post(SIOT_EVT_SAFR_RX, &ev, sizeof(ev));
        /* The first frame of the tablet after a boot: tell it what this board
         * is and runs (§7.11). After the board updated itself the tablet's
         * serial port never closed, so it will not ask — and this is how it
         * learns the new version (§13.3). */
        static bool s_announced_to_tablet;
        if (kind == SIOT_LINK_SERIAL && !s_announced_to_tablet && siot_mac_eq(&frame[9], SAFR_CENTRAL_MAC)) {
            s_announced_to_tablet = true;
            send_board_announce(SAFR_CENTRAL_MAC);
        }
    }
}

/* ---- HEARTBEAT / TOPOLOGY compatibility shim (brief §8) ------------------- */

static void emit_heartbeat(void)
{
    uint8_t p[20];
    siot_put_u32(&p[0], 0);                                /* wall clock: TIME_SYNC, step 4 */
    siot_put_u32(&p[4], (uint32_t)(esp_timer_get_time() / 1000000));
    p[8] = SAFR_PWR_AC_OK;
    p[9] = SAFR_NA_U8;
    siot_put_u16(&p[10], (uint16_t)SAFR_NA_I16);
    p[12] = (uint8_t)SAFR_NA_RSSI;
    memcpy(&p[13], SAFR_CENTRAL_MAC, 6);
    p[19] = 0; /* LAYER 0 */
    send_to_tablet(SAFR_MSG_HEARTBEAT, SAFR_BCAST_MAC, 0, p, sizeof(p));
}

static void emit_topology(int64_t t)
{
    uint8_t p[SAFR_MAX_PAYLOAD];
    siot_put_u32(&p[0], (uint32_t)(t / 1000));
    p[4] = SAFR_ROLE_ROOT;
    p[5] = 0;
    memcpy(&p[6], SAFR_CENTRAL_MAC, 6);
    p[12] = (uint8_t)SAFR_NA_RSSI;
    size_t off = 14;
    uint8_t count = 0;
    xSemaphoreTake(s_lock, portMAX_DELAY);
    const size_t n = siot_devtab_snapshot(s_snap, SIOT_DEVTAB_CAP, t);
    for (size_t i = 0; i < n && count < TOPOLOGY_MAX_CHILDREN; i++) {
        if (s_snap[i].state != SIOT_DEV_ONLINE) continue;
        memcpy(&p[off], s_snap[i].mac, 6);
        p[off + 6] = (uint8_t)SAFR_NA_RSSI; /* the board does not see mesh-internal RSSI */
        off += 7;
        count++;
    }
    xSemaphoreGive(s_lock);
    p[13] = count;
    send_to_tablet(SAFR_MSG_TOPOLOGY, SAFR_BCAST_MAC, 0, p, off);
}

static void coordinator_task(void *arg)
{
    (void)arg;
    int64_t next_hb_ms = 0, next_topo_ms = 0;
    for (;;) {
        const int64_t t = now_ms();
        if (t >= next_hb_ms) { emit_heartbeat(); next_hb_ms = t + HEARTBEAT_INTERVAL_MS; }
        if (t >= next_topo_ms) { emit_topology(t); next_topo_ms = t + TOPOLOGY_INTERVAL_MS; }
        coord_rules_run(now_ms());   /* cause and effect (spec §14.6, coord_rules.c) */
        coord_rules_wait(STEP_MS);   /* up to one step; at once when a link's rx task queued something */
    }
}

esp_err_t siot_coordinator_start(void)
{
    if (!siot_config_has_code() || !siot_identity_valid()) return ESP_ERR_INVALID_STATE;
    if (s_lock == NULL) s_lock = xSemaphoreCreateMutex();
    if (s_rx_lock == NULL) s_rx_lock = xSemaphoreCreateMutex();
    if (s_tx_mesh_lock == NULL) s_tx_mesh_lock = xSemaphoreCreateMutex();
    ESP_RETURN_ON_ERROR(coord_rules_init(), TAG, "cause-and-effect engine");
    ESP_LOGI(TAG, "device table: %u entr%s (cap %d)", (unsigned)siot_devtab_count(),
             siot_devtab_count() == 1 ? "y" : "ies", SIOT_DEVTAB_CAP);

    /* One handler for every type the links can carry; the link kind tells up from down. */
    for (uint8_t t = SAFR_MSG_EVENT; t <= SAFR_MSG_NAME_ANNOUNCE; t++) {
        const esp_err_t err = siot_safr_register(t, on_frame, NULL);
        if (err != ESP_OK) return err;
    }
    /* Everything else — the firmware update messages (§13) and whatever a
     * later revision adds: up from the mesh it is relayed to the tablet, down
     * from the tablet it is the board's or it is dropped. */
    siot_safr_register_default(on_frame, NULL);
    siot_safr_set_level(0);
    siot_safr_set_tx(tx_sink, NULL);
    siot_link_set_rx(on_link_rx, NULL);
    siot_link_mesh_board_set_root_yield(build_root_yield);
    esp_err_t err = siot_evbus_subscribe(SIOT_EVT_BUTTON_TAP, on_button, NULL, NULL);
    if (err != ESP_OK) return err;
    if ((err = siot_evbus_subscribe(SIOT_EVT_LINK_UP, on_link, NULL, NULL)) != ESP_OK) return err;
    if ((err = siot_evbus_subscribe(SIOT_EVT_LINK_DOWN, on_link, NULL, NULL)) != ESP_OK) return err;
    err = coord_admin_init(); /* double tap: admin window (lifecycle §11) */
    if (err != ESP_OK) return err;

    err = siot_link_start(SIOT_LINK_SERIAL);
    if (err != ESP_OK) return err;
    err = siot_link_start(SIOT_LINK_MESH);
    if (err != ESP_OK) return err;

    if (xTaskCreatePinnedToCore(coordinator_task, "coordinator", 6144, NULL, 14, NULL, 0) != pdPASS) {
        return ESP_ERR_NO_MEM;
    }
    const siot_evt_state_t ev = {.prev = SIOT_STATE_SETUP, .next = SIOT_STATE_ONLINE};
    siot_evbus_post(SIOT_EVT_STATE_CHANGED, &ev, sizeof(ev));
    return ESP_OK;
}
