/* coord_fx — the board's cause-and-effect engine as pure logic (protocol
 * §14.6, §14.10, §14.12, v3.18): which rules an event fires, their conditions,
 * the units their outputs resolve to, the SOUND each one is sent (and sent
 * again until its ACK), who is holding an output of an "enquanto durar" rule,
 * the lease that keeps it on and the stop that ends it.
 *
 * No IDF header, no RTOS, no NVS: the caller (coord_rules.c, in the
 * coordinator's task) feeds it what the board hears and a view of the tables;
 * what it decides leaves through two callbacks. test/host drives it with a
 * fake clock (test_rules_engine.c). Not thread-safe: one task only. */
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "siot_devtab.h"
#include "siot_safr.h"

#ifdef __cplusplus
extern "C" {
#endif

#define COORD_FX_UNITS_MAX   SIOT_DEVTAB_CAP
#define COORD_FX_HOLDERS_MAX 256  /* (effect unit, RULE_ID, cause MAC); past it an effect is not held: its lease runs out */
#define COORD_FX_SEEN_MAX    64   /* (SRC_MAC, DEV_SEQ) of the last events judged; a unit's last ALARM is kept with the unit too */

#define COORD_FX_RESEND_MS   2000   /* §14.6 item 4: SOUND again every 2 s … */
#define COORD_FX_RESENDS     3      /* … up to 3 times, until the unit's ACK */
#define COORD_FX_READING_MS  120000 /* §14.6 item 2: a reading older than this is no reading */
#define COORD_FX_SCAN_MS     1000   /* how often the holders are checked against the device table */
#define COORD_FX_END_BEATS   2      /* §14.10: the bit clear in two consecutive HEARTBEATs */
#define COORD_FX_RECHECK_MS  5000   /* §14.10 item 10: after a RESET, when the causes still active start again */

/* A unit as the engine sees it: built from the device table on every call. */
#define COORD_FX_U_SOUNDER 0x01 /* has a sounder (coord_fx_has_sounder) */
#define COORD_FX_U_MAINS   0x02 /* mains-powered (not a battery unit) */
#define COORD_FX_U_ONLINE  0x04
#define COORD_FX_U_RETIRED 0x08
typedef struct {
    uint8_t  mac[6];
    uint16_t zone_id; /* SAFR_LABEL_ID_NONE = none */
    uint8_t  flags;   /* COORD_FX_U_* */
} coord_fx_unit_t;

/* The tables as they are now (snapshots; the engine keeps no pointer). */
typedef struct {
    const siot_safr_rule_t   *rules;   /* ascending RULE_ID */
    size_t                    n_rules;
    const siot_safr_action_t *actions; /* the user's; the built-in ones are code */
    size_t                    n_actions;
    const coord_fx_unit_t    *units;
    size_t                    n_units;
} coord_fx_world_t;

typedef struct {
    /* SOUND {mode, t} to one unit, F_ACK_REQ. `msg_id` 0 = a new transmission:
     * returns its MSG_ID. Otherwise the same transmission again (same MSG_ID). */
    uint16_t (*sound)(void *ctx, const uint8_t mac[6], uint8_t mode, uint16_t t, uint16_t msg_id);
    /* RULE_EVENT (§14.12) for the tablet. */
    void (*report)(void *ctx, const siot_safr_rule_event_t *ev);
    void *ctx;
} coord_fx_io_t;

/* What the engine keeps about one unit (RAM only: a board restart forgets it,
 * and every lease then runs out by itself). */
typedef struct {
    uint8_t  mac[6];
    uint8_t  used;
    uint8_t  flags;         /* FX_S_* (coord_fx.c) */
    int16_t  temp_x10;      /* its last HEARTBEAT: TEMP, HUMIDITY, when */
    uint8_t  humidity;
    uint8_t  forever_mode;  /* the board drives it with SOUND {mode, 0}: no stop, no lease until SILENCE / RESET */
    uint8_t  silent_beats;  /* HEARTBEATs in a row that say its sounder is silent while forever_mode is set */
    uint8_t  tx_mode;       /* the SOUND waiting for its ACK */
    uint8_t  tx_resends;
    uint8_t  warn;          /* as a cause: its active limit warnings (OUT_STATE bits 0–3; its events without one) */
    uint8_t  fire_code;     /* as a cause: the EVENT_CODE of the ALARM it is in (FX_S_ALARM) */
    uint16_t tx_t;
    uint16_t tx_id;
    uint16_t boot_ctr;
    uint16_t fire_seq;      /* DEV_SEQ of its last ALARM judged: the one it re-announces every 60 s */
    int64_t  reading_ms;
    int64_t  tx_next_ms;
    int64_t  lease_next_ms; /* when its lease is sent again; 0 = it holds none */
} coord_fx_slot_t;

typedef struct {
    uint8_t  used;      /* 0 free · 1 holding · 2 ending (inside one call) */
    uint8_t  bits;      /* the cause's OUT_STATE bits (0–3) that still hold */
    uint8_t  miss;      /* two bits per cause bit: HEARTBEATs in a row that showed it clear */
    uint8_t  mode;      /* the SOUND MODE of the rule's action when it started */
    uint8_t  end_code;  /* EVENT_CODE reported when it ends */
    uint8_t  cause[6];
    uint16_t rule_id;
    uint16_t action_id;
    uint16_t effect;    /* index of the effect unit's slot */
} coord_fx_holder_t;

typedef struct {
    coord_fx_io_t     io;
    coord_fx_slot_t   slots[COORD_FX_UNITS_MAX];
    coord_fx_holder_t holders[COORD_FX_HOLDERS_MAX];
    size_t            n_holders;
    struct { uint8_t mac[6]; uint16_t dev_seq; } seen[COORD_FX_SEEN_MAX];
    size_t            seen_next, seen_count;
    /* the board's clock: the last TIME_SYNC (§7.7) */
    bool              has_time;
    uint32_t          epoch;
    int8_t            tz_qh;
    int64_t           time_ref_ms;
    int64_t           next_scan_ms;
    int64_t           recheck_ms; /* when the units a RESET rearmed are judged again; 0 = none waits */
    /* scratch of one event: per unit of the world, the rules that reach it and the one that won */
    uint32_t          hit[COORD_FX_UNITS_MAX];
    struct { uint8_t rule; uint8_t mode; uint16_t t; uint8_t sent; } win[COORD_FX_UNITS_MAX];
} coord_fx_t;

void coord_fx_init(coord_fx_t *fx, const coord_fx_io_t *io);

/* §14.6 item 3: CAPS bit 3, or — a unit that states no CAPS — PRODUCT 0x0201
 * (the siren) or 0x02FF (the bench devkit). */
bool coord_fx_has_sounder(uint16_t caps, uint16_t product);

/* TIME_SYNC from the tablet (§7.7): the board's local time from now on. */
void coord_fx_time_sync(coord_fx_t *fx, uint32_t epoch, int8_t tz_qh, int64_t now_ms);

/* One condition, now (§14.6 item 2). TIME: false before the first TIME_SYNC.
 * READING: false when that unit's last HEARTBEAT is older than 120 s or the
 * value is n/a. */
bool coord_fx_cond_holds(const coord_fx_t *fx, const siot_safr_cond_t *c, int64_t now_ms);

/* An authenticated EVENT from a unit (not a duplicate frame), after the board
 * journaled it. `payload` = the 17 bytes of §7.1; `boot_ctr` = the frame's.
 * `mains` = the sender is mains-powered. */
void coord_fx_event(coord_fx_t *fx, const coord_fx_world_t *w, const uint8_t src[6], bool mains, uint16_t boot_ctr,
                    const uint8_t *payload, int64_t now_ms);

/* A unit's HEARTBEAT: TEMP / HUMIDITY for the READING conditions, and — when
 * the frame carries OUT_STATE (`has_out`) — the state the board reads again
 * (§14.10 item 7). */
void coord_fx_heartbeat(coord_fx_t *fx, const uint8_t src[6], bool mains, uint16_t boot_ctr, int16_t temp_x10,
                        uint8_t humidity, bool has_out, uint8_t out_state, int64_t now_ms);

/* A unit's ACK (it may answer a SOUND of ours). */
void coord_fx_ack(coord_fx_t *fx, const uint8_t src[6], uint16_t acked_msg_id, uint8_t status);

/* SILENCE passed through the board for `dst` (broadcast = every
 * unit; a RESET: coord_fx_rearm): its holders and leases are dropped and nothing more is sent to it
 * until a new start. */
void coord_fx_quiet(coord_fx_t *fx, const uint8_t dst[6]);

/* RESET passed through the board for `dst` (broadcast = every unit), §14.10
 * item 10: what coord_fx_quiet does; the unit is no longer a FIRE cause; and
 * COORD_FX_RECHECK_MS after the last RESET the causes that are still active
 * (a unit still in alarm, a limit warning still raised) start their rules
 * again — for the rearmed units only. coord_fx_recheck_due says when; the
 * caller then builds the whole world and calls coord_fx_recheck. */
void coord_fx_rearm(coord_fx_t *fx, const uint8_t dst[6], int64_t now_ms);
bool coord_fx_recheck_due(const coord_fx_t *fx, int64_t now_ms);
void coord_fx_recheck(coord_fx_t *fx, const coord_fx_world_t *w, int64_t now_ms);

/* The rule was replaced, disabled or deleted: its holders are dropped, and an
 * output nobody holds any more is stopped. */
void coord_fx_rule_changed(coord_fx_t *fx, uint16_t rule_id, int64_t now_ms);

/* After coord_fx_rule_changed, with the table as it now is (§14.10 item 11):
 * the rule — when it is still there and enabled — is judged against the
 * causes that are active now (a unit still in alarm, a limit warning still
 * raised), as their event would have: it does not wait for the next one.
 * That rule alone: no other rule starts again, and the floor is not judged. */
void coord_fx_rule_rejudge(coord_fx_t *fx, const coord_fx_world_t *w, uint16_t rule_id, int64_t now_ms);

/* Every tick: SOUNDs not yet ACKed go again, leases are renewed. */
void coord_fx_tick(coord_fx_t *fx, int64_t now_ms);

/* true about once a second while anything is held: the caller then builds the
 * units of the world and calls coord_fx_scan — a cause unit that went offline,
 * was retired or forgotten ends what it holds; an effect unit that was retired
 * is let go. */
bool coord_fx_scan_due(const coord_fx_t *fx, int64_t now_ms);
void coord_fx_scan(coord_fx_t *fx, const coord_fx_world_t *w, int64_t now_ms);

/* For the tests and the log. */
size_t  coord_fx_holder_count(const coord_fx_t *fx);
size_t  coord_fx_holders_of(const coord_fx_t *fx, const uint8_t effect[6]);
uint8_t coord_fx_forever_mode(const coord_fx_t *fx, const uint8_t mac[6]);

#ifdef __cplusplus
}
#endif
