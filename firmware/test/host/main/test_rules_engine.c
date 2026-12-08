/* The board's cause-and-effect engine (protocol §14.6, §14.10, §14.12, v3.18;
 * siot_coordinator's coord_fx.c): which rules an event fires, conditions,
 * outputs, the SOUND sent and sent again, holders and leases of "enquanto
 * durar", and what is reported to the tablet. A fake clock, a fake world. */
#include <string.h>

#include "unity.h"

#include "coord_fx.h"
#include "siot_safr.h"

/* ---- the world ---------------------------------------------------------------- */

static const uint8_t DET_A[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, 0xA1 }; /* detector, zone 1 */
static const uint8_t DET_B[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, 0xB1 }; /* detector, zone 2 */
static const uint8_t DET_N[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, 0xC1 }; /* detector, no zone */
static const uint8_t SIR_1[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, 0x51 }; /* siren, zone 1 */
static const uint8_t SIR_2[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, 0x52 }; /* siren, zone 2 */
static const uint8_t SIR_3[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, 0x53 }; /* siren, zone 2, battery */
static const uint8_t SIR_R[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, 0x5F }; /* siren, zone 1, retired */

#define ON_MAINS (COORD_FX_U_MAINS | COORD_FX_U_ONLINE)
#define N_UNITS 7
static coord_fx_unit_t s_units[N_UNITS];
static siot_safr_rule_t s_rules[SAFR_RULE_CAP];
static siot_safr_action_t s_actions[2];
static coord_fx_world_t s_w;
static coord_fx_t s_fx; /* ~12 KB: not on the test task's stack */
static uint16_t s_seq;

/* ---- what the engine sent ------------------------------------------------------ */

typedef struct { uint8_t mac[6]; uint8_t mode; uint16_t t; uint16_t id; bool again; } sound_t;
static sound_t s_sounds[64];
static size_t s_n_sounds;
static siot_safr_rule_event_t s_reports[16];
static size_t s_n_reports;
static uint16_t s_next_id;

static uint16_t io_sound(void *ctx, const uint8_t mac[6], uint8_t mode, uint16_t t, uint16_t msg_id)
{
    (void)ctx;
    const uint16_t id = msg_id ? msg_id : ++s_next_id;
    if (s_n_sounds < 64) {
        sound_t *s = &s_sounds[s_n_sounds++];
        memcpy(s->mac, mac, 6);
        s->mode = mode;
        s->t = t;
        s->id = id;
        s->again = msg_id != 0;
    }
    return id;
}

static void io_report(void *ctx, const siot_safr_rule_event_t *ev)
{
    (void)ctx;
    if (s_n_reports < 16) s_reports[s_n_reports++] = *ev;
}

static void sent_clear(void) { s_n_sounds = 0; s_n_reports = 0; }

/* The SOUNDs sent to `mac` since sent_clear(); `*last` = the last one. */
static size_t sounds_to(const uint8_t mac[6], sound_t *last)
{
    size_t n = 0;
    for (size_t i = 0; i < s_n_sounds; i++) {
        if (memcmp(s_sounds[i].mac, mac, 6) != 0) continue;
        n++;
        if (last) *last = s_sounds[i];
    }
    return n;
}

static bool listed(const siot_safr_rule_event_t *ev, const uint8_t mac[6])
{
    for (size_t i = 0; i < ev->count; i++) {
        if (memcmp(ev->macs[i], mac, 6) == 0) return true;
    }
    return false;
}

static void unit(size_t i, const uint8_t mac[6], uint16_t zone, uint8_t flags)
{
    memcpy(s_units[i].mac, mac, 6);
    s_units[i].zone_id = zone;
    s_units[i].flags = flags;
}

static void setup(void)
{
    const coord_fx_io_t io = { .sound = io_sound, .report = io_report };
    coord_fx_init(&s_fx, &io);
    unit(0, DET_A, 1, ON_MAINS);
    unit(1, DET_B, 2, ON_MAINS);
    unit(2, DET_N, 0, ON_MAINS);
    unit(3, SIR_1, 1, ON_MAINS | COORD_FX_U_SOUNDER);
    unit(4, SIR_2, 2, ON_MAINS | COORD_FX_U_SOUNDER);
    unit(5, SIR_3, 2, COORD_FX_U_ONLINE | COORD_FX_U_SOUNDER); /* battery */
    unit(6, SIR_R, 1, COORD_FX_U_MAINS | COORD_FX_U_SOUNDER | COORD_FX_U_RETIRED);
    memset(s_rules, 0, sizeof(s_rules));
    memset(s_actions, 0, sizeof(s_actions));
    s_actions[0] = (siot_safr_action_t){ .id = 16, .kind = 1, .mode = SAFR_SOUND_ALERT, .duration_s = 0, .name = "Aviso" };
    s_actions[1] = (siot_safr_action_t){ .id = 17, .kind = 1, .mode = SAFR_SOUND_CHIRP, .duration_s = 30, .name = "Bip" };
    s_w = (coord_fx_world_t){ .rules = s_rules, .n_rules = 0, .actions = s_actions, .n_actions = 2,
                              .units = s_units, .n_units = N_UNITS };
    s_seq = 100;
    s_next_id = 0;
    sent_clear();
}

/* Rule `id`: cause → one output selector, enabled. Appended (ascending ids in the tests). */
static siot_safr_rule_t *rule(uint16_t id, uint8_t cause_event, uint8_t mask, uint16_t action_id, uint8_t duration,
                              uint16_t seconds)
{
    siot_safr_rule_t *r = &s_rules[s_w.n_rules++];
    memset(r, 0, sizeof(*r));
    r->id = id;
    r->flags = SAFR_RULE_F_ENABLED;
    r->cause_event = cause_event;
    r->cause_mask = mask;
    siot_safr_selector_set_any(&r->cause);
    r->action_id = action_id;
    r->duration = duration;
    r->seconds = seconds;
    r->effect_count = 1;
    siot_safr_selector_set_any(&r->effects[0]);
    return r;
}

static void event(const uint8_t src[6], uint8_t type, uint8_t code, uint16_t dev_seq, int64_t t)
{
    uint8_t p[SAFR_EVENT_LEN] = { type, code };
    p[15] = (uint8_t)(dev_seq >> 8);
    p[16] = (uint8_t)dev_seq;
    coord_fx_event(&s_fx, &s_w, src, true, 1, p, t);
}

static void alarm(const uint8_t src[6], int64_t t) { event(src, SAFR_EVT_ALARM, SAFR_EC_SMOKE_ALARM, ++s_seq, t); }
static void limit_on(const uint8_t src[6], uint8_t code, int64_t t) { event(src, SAFR_EVT_ALERT, code, ++s_seq, t); }
static void limit_off(const uint8_t src[6], uint8_t code, int64_t t) { event(src, SAFR_EVT_OK, code, ++s_seq, t); }

/* A v3.18 mains unit's heartbeat: OUT_STATE present. */
static void beat(const uint8_t src[6], uint8_t out_state, int64_t t)
{
    coord_fx_heartbeat(&s_fx, src, true, 1, (int16_t)SAFR_NA_I16, SAFR_NA_U8, true, out_state, t);
}

/* Every pending SOUND is ACKed OK. */
static void ack_all(void)
{
    for (size_t i = 0; i < s_n_sounds; i++) coord_fx_ack(&s_fx, s_sounds[i].mac, s_sounds[i].id, SAFR_ACK_OK);
}

/* ---- tests --------------------------------------------------------------------- */

TEST_CASE("fx: who has a sounder", "[rules][fx]")
{
    TEST_ASSERT_TRUE(coord_fx_has_sounder(SAFR_CAP_SOUNDER, 0x0205));
    TEST_ASSERT_TRUE(coord_fx_has_sounder(SAFR_CAP_SOUNDER | SAFR_CAP_TEMPERATURE, 0));
    TEST_ASSERT_FALSE(coord_fx_has_sounder(SAFR_CAP_TEMPERATURE | SAFR_CAP_HUMIDITY, 0x02FF)); /* it states CAPS: no bit 3 */
    TEST_ASSERT_TRUE(coord_fx_has_sounder(0, 0x0201));  /* states no CAPS: the siren */
    TEST_ASSERT_TRUE(coord_fx_has_sounder(0, 0x02FF));  /* … and the bench devkit */
    TEST_ASSERT_FALSE(coord_fx_has_sounder(0, 0x0204));
    TEST_ASSERT_FALSE(coord_fx_has_sounder(0, 0x03FF));
    TEST_ASSERT_FALSE(coord_fx_has_sounder(0, 0));
}

TEST_CASE("fx: the floor — a fire with no enabled fire rule sounds every sounder", "[rules][fx]")
{
    setup();
    /* a limit rule and a DISABLED fire rule are not "an enabled fire rule" */
    rule(3, SAFR_CAUSE_LIMIT, 0x0F, SAFR_ACTION_ALERT, SAFR_DUR_AS_ACTION, 0);
    rule(4, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0)->flags = 0;
    alarm(DET_N, 1000);
    sound_t s;
    TEST_ASSERT_EQUAL(3, s_n_sounds); /* the three sounders that are not retired, battery included */
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, s.mode);
    TEST_ASSERT_EQUAL(0, s.t);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_2, NULL));
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_3, NULL));
    TEST_ASSERT_EQUAL(0, sounds_to(SIR_R, NULL));
    TEST_ASSERT_EQUAL(0, sounds_to(DET_A, NULL));
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(SAFR_RULE_ID_FLOOR, s_reports[0].rule_id);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_FIRED, s_reports[0].what);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(DET_N, s_reports[0].cause_mac, 6);
    TEST_ASSERT_EQUAL(SAFR_EC_SMOKE_ALARM, s_reports[0].event_code);
    TEST_ASSERT_EQUAL(SAFR_ACTION_EVACUATE, s_reports[0].action_id);
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, s_reports[0].mode);
    TEST_ASSERT_EQUAL(0, s_reports[0].t);
    TEST_ASSERT_EQUAL(3, s_reports[0].count);
    TEST_ASSERT_TRUE(listed(&s_reports[0], SIR_3));

    /* with one enabled fire rule the rules alone decide: an alarm it does not cover sounds nothing */
    setup();
    siot_safr_selector_set_zone(&rule(4, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0)->cause, 1);
    alarm(DET_B, 1000); /* zone 2 */
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, s_n_reports);
    alarm(DET_A, 2000); /* zone 1 */
    TEST_ASSERT_EQUAL(3, s_n_sounds);
    TEST_ASSERT_EQUAL(4, s_reports[0].rule_id);
}

TEST_CASE("fx: a siren's own alarm (SOUNDER_ON) is an effect, never a cause", "[rules][fx]")
{
    /* v3.19 §14.13: a sounding siren is a unit in ALARM; that alarm starts nothing */
    setup();
    event(SIR_1, SAFR_EVT_ALARM, SAFR_EC_SOUNDER_ON, ++s_seq, 1000); /* no fire rule: not the floor either */
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, s_n_reports);

    setup();
    rule(4, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0); /* fire anywhere → every sounder */
    event(SIR_1, SAFR_EVT_ALARM, SAFR_EC_SOUNDER_ON, ++s_seq, 1000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, s_n_reports);
    alarm(DET_A, 2000); /* a real fire still does */
    TEST_ASSERT_EQUAL(3, s_n_sounds);
}

TEST_CASE("fx: a rearmed siren sounds again while its cause is still there", "[rules][fx]")
{
    /* §14.10 item 10 — a limit warning still raised: the rule starts again, for the rearmed unit only */
    setup();
    siot_safr_selector_set_unit(&rule(1, SAFR_CAUSE_LIMIT, 0x0F, SAFR_ACTION_ALERT, SAFR_DUR_TIMED, 60)->effects[0], SIR_1);
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 1000);
    sound_t s;
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(60, s.t);
    sent_clear();
    coord_fx_rearm(&s_fx, SIR_1, 70000);
    TEST_ASSERT_FALSE(coord_fx_recheck_due(&s_fx, 70000 + COORD_FX_RECHECK_MS - 1));
    TEST_ASSERT_TRUE(coord_fx_recheck_due(&s_fx, 70000 + COORD_FX_RECHECK_MS));
    coord_fx_recheck(&s_fx, &s_w, 75000);
    TEST_ASSERT_FALSE(coord_fx_recheck_due(&s_fx, 80000));
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, s.mode);
    TEST_ASSERT_EQUAL(60, s.t);
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_FIRED, s_reports[0].what);
    TEST_ASSERT_EQUAL(SAFR_EC_TEMP_HIGH, s_reports[0].event_code);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(DET_A, s_reports[0].cause_mac, 6);

    /* a SILENCE judges nothing again */
    sent_clear();
    coord_fx_quiet(&s_fx, SIR_1);
    TEST_ASSERT_FALSE(coord_fx_recheck_due(&s_fx, 200000));

    /* the warning ended (its heartbeat says so): the rearmed siren stays silent, and nothing is reported */
    beat(DET_A, 0x00, 210000);
    coord_fx_rearm(&s_fx, SIR_1, 220000);
    coord_fx_recheck(&s_fx, &s_w, 225000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, s_n_reports);

    /* fire, the floor: a siren rearmed while the detector is still in alarm evacuates again — it alone */
    setup();
    alarm(DET_A, 1000);
    TEST_ASSERT_EQUAL(3, s_n_sounds);
    sent_clear();
    coord_fx_rearm(&s_fx, SIR_1, 10000);
    coord_fx_recheck(&s_fx, &s_w, 15000);
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, s.mode);
    TEST_ASSERT_EQUAL(0, s.t);
    TEST_ASSERT_EQUAL(SAFR_RULE_ID_FLOOR, s_reports[0].rule_id);

    /* Rearmar tudo: one RESET per unit, the siren's before the detector's — judged after the last one */
    sent_clear();
    coord_fx_rearm(&s_fx, SIR_1, 20000);
    coord_fx_rearm(&s_fx, SIR_2, 20100);
    coord_fx_rearm(&s_fx, SIR_3, 20200);
    coord_fx_rearm(&s_fx, DET_A, 22000);
    TEST_ASSERT_FALSE(coord_fx_recheck_due(&s_fx, 20000 + COORD_FX_RECHECK_MS));
    TEST_ASSERT_TRUE(coord_fx_recheck_due(&s_fx, 22000 + COORD_FX_RECHECK_MS));
    coord_fx_recheck(&s_fx, &s_w, 27000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, s_n_reports);
    TEST_ASSERT_EQUAL(0, coord_fx_forever_mode(&s_fx, SIR_1));

    /* a re-announcement of the alarm that was rearmed does not make it a cause again */
    event(DET_A, SAFR_EVT_ALARM, SAFR_EC_SMOKE_ALARM, s_seq, 30000);
    coord_fx_rearm(&s_fx, SIR_1, 40000);
    coord_fx_recheck(&s_fx, &s_w, 45000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
}

TEST_CASE("fx: match — everywhere, one unit, one zone; the limit's bit; once per DEV_SEQ", "[rules][fx]")
{
    setup();
    siot_safr_rule_t *r_unit = rule(1, SAFR_CAUSE_LIMIT, 0x01, 16, SAFR_DUR_TIMED, 10);
    siot_safr_selector_set_unit(&r_unit->cause, DET_B);
    siot_safr_selector_set_unit(&r_unit->effects[0], SIR_1);
    siot_safr_rule_t *r_zone = rule(2, SAFR_CAUSE_LIMIT, 0x04, 16, SAFR_DUR_TIMED, 20);
    siot_safr_selector_set_zone(&r_zone->cause, 1);
    siot_safr_selector_set_unit(&r_zone->effects[0], SIR_2);

    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 1000); /* zone 1, bit 0: rule 1 is for DET_B, rule 2 wants bit 2 */
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, s_n_reports);
    limit_on(DET_A, SAFR_EC_HUM_HIGH, 2000); /* zone 1, bit 2: rule 2 */
    sound_t s;
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_2, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, s.mode);
    TEST_ASSERT_EQUAL(20, s.t); /* TIMED: the rule's seconds, whatever the action says */
    TEST_ASSERT_EQUAL(2, s_reports[0].rule_id);
    TEST_ASSERT_EQUAL(SAFR_EC_HUM_HIGH, s_reports[0].event_code);
    TEST_ASSERT_EQUAL(16, s_reports[0].action_id);
    TEST_ASSERT_EQUAL(20, s_reports[0].t);
    sent_clear();
    limit_on(DET_B, SAFR_EC_TEMP_HIGH, 3000); /* rule 1, by MAC */
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(10, s.t);
    sent_clear();
    limit_on(DET_N, SAFR_EC_HUM_HIGH, 4000); /* a unit with no zone matches no zone rule */
    TEST_ASSERT_EQUAL(0, s_n_sounds);

    /* a re-announcement — the same (SRC_MAC, DEV_SEQ) — never fires a rule again */
    event(DET_B, SAFR_EVT_ALERT, SAFR_EC_TEMP_HIGH, 777, 5000);
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    event(DET_B, SAFR_EVT_ALERT, SAFR_EC_TEMP_HIGH, 777, 6000);
    event(DET_B, SAFR_EVT_ALERT, SAFR_EC_TEMP_HIGH, 777, 66000);
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    event(DET_A, SAFR_EVT_ALERT, SAFR_EC_HUM_HIGH, 777, 67000); /* another unit's 777 is another event */
    TEST_ASSERT_EQUAL(2, s_n_sounds);
    event(DET_B, SAFR_EVT_ALERT, SAFR_EC_TEMP_HIGH, 778, 68000); /* a new one */
    TEST_ASSERT_EQUAL(3, s_n_sounds);
    /* an alarm stays latched for hours and is re-announced every 60 s: never again, however many
     * other events came in between */
    sent_clear();
    event(DET_N, SAFR_EVT_ALARM, SAFR_EC_HEAT_ALARM, 4242, 70000); /* no enabled fire rule: the floor */
    TEST_ASSERT_EQUAL(3, s_n_sounds);
    for (uint16_t i = 0; i < COORD_FX_SEEN_MAX + 10; i++) limit_on(DET_A, SAFR_EC_TEMP_LOW, 71000 + i); /* no rule takes it */
    sent_clear();
    event(DET_N, SAFR_EVT_ALARM, SAFR_EC_HEAT_ALARM, 4242, 130000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, s_n_reports);
    event(DET_N, SAFR_EVT_ALARM, SAFR_EC_HEAT_ALARM, 4243, 131000); /* a NEW alarm of that unit */
    TEST_ASSERT_EQUAL(3, s_n_sounds);
    /* events that are not a cause: TROUBLE, MANUAL_TEST, RESTORE */
    sent_clear();
    event(DET_B, SAFR_EVT_TROUBLE, SAFR_EC_SENSOR_FAULT, 900, 69000);
    event(DET_B, SAFR_EVT_ALERT, SAFR_EC_MANUAL_TEST, 901, 69000);
    event(DET_B, SAFR_EVT_OK, SAFR_EC_RESTORE, 902, 69000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, s_n_reports);
}

TEST_CASE("fx: outputs — zone, unit, everywhere; each unit once; none found", "[rules][fx]")
{
    setup();
    siot_safr_rule_t *r = rule(1, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0);
    r->effect_count = 3;
    siot_safr_selector_set_zone(&r->effects[0], 2);    /* SIR_2, SIR_3 */
    siot_safr_selector_set_unit(&r->effects[1], SIR_2); /* again: once */
    siot_safr_selector_set_unit(&r->effects[2], DET_A); /* no sounder: left out */
    alarm(DET_A, 1000);
    TEST_ASSERT_EQUAL(2, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_2, NULL));
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_3, NULL));
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(2, s_reports[0].count);

    /* zone 1: its only siren in service is SIR_1 (SIR_R is retired) */
    setup();
    r = rule(1, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0);
    siot_safr_selector_set_zone(&r->effects[0], 1);
    alarm(DET_A, 1000);
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, NULL));

    /* nothing behind the selectors: reported, nothing sent */
    setup();
    r = rule(7, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0);
    r->effect_count = 2;
    siot_safr_selector_set_unit(&r->effects[0], SIR_R);
    siot_safr_selector_set_zone(&r->effects[1], 9);
    alarm(DET_A, 1000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(7, s_reports[0].rule_id);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_NO_OUTPUT, s_reports[0].what);
    TEST_ASSERT_EQUAL(0, s_reports[0].mode);
    TEST_ASSERT_EQUAL(0, s_reports[0].count);

    /* an action that no longer exists: the rule is kept, never fired */
    setup();
    rule(8, SAFR_CAUSE_FIRE, 0, 99, SAFR_DUR_AS_ACTION, 0);
    alarm(DET_A, 1000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, s_n_reports);
}

TEST_CASE("fx: how long — the action's own time, TIMED, WHILE; two rules on one unit", "[rules][fx]")
{
    setup();
    sound_t s;
    /* AS_ACTION: a user action with a time; a user action until the rearme */
    siot_safr_selector_set_unit(&rule(1, SAFR_CAUSE_LIMIT, 0x01, 17, SAFR_DUR_AS_ACTION, 0)->effects[0], SIR_1);
    siot_safr_selector_set_unit(&rule(2, SAFR_CAUSE_LIMIT, 0x02, 16, SAFR_DUR_AS_ACTION, 0)->effects[0], SIR_2);
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 1000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_CHIRP, s.mode);
    TEST_ASSERT_EQUAL(30, s.t);
    limit_on(DET_A, SAFR_EC_TEMP_LOW, 2000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_2, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, s.mode);
    TEST_ASSERT_EQUAL(0, s.t);
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, coord_fx_forever_mode(&s_fx, SIR_2));
    TEST_ASSERT_EQUAL(0, coord_fx_forever_mode(&s_fx, SIR_1));

    /* a limit: two rules reach SIR_1 on the same event — the lower RULE_ID wins, both report */
    setup();
    siot_safr_selector_set_unit(&rule(5, SAFR_CAUSE_LIMIT, 0x0F, 17, SAFR_DUR_TIMED, 9)->effects[0], SIR_1);
    rule(6, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_TIMED, 50); /* every output */
    limit_on(DET_A, SAFR_EC_HUM_LOW, 1000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_CHIRP, s.mode);
    TEST_ASSERT_EQUAL(9, s.t);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_2, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, s.mode);
    TEST_ASSERT_EQUAL(50, s.t);
    TEST_ASSERT_EQUAL(2, s_n_reports);
    TEST_ASSERT_EQUAL(5, s_reports[0].rule_id);
    TEST_ASSERT_EQUAL(1, s_reports[0].count);
    TEST_ASSERT_TRUE(listed(&s_reports[0], SIR_1));
    TEST_ASSERT_EQUAL(6, s_reports[1].rule_id);
    TEST_ASSERT_FALSE(listed(&s_reports[1], SIR_1)); /* rule 6 sent to the others only */
    TEST_ASSERT_EQUAL(2, s_reports[1].count);

    /* a fire: the evacuation wins over a lower RULE_ID */
    setup();
    siot_safr_selector_set_unit(&rule(5, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_ALERT, SAFR_DUR_AS_ACTION, 0)->effects[0], SIR_1);
    rule(6, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0);
    alarm(DET_A, 1000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, s.mode);
    TEST_ASSERT_EQUAL(2, s_n_reports);
    TEST_ASSERT_EQUAL(0, s_reports[0].count); /* rule 5 fired, and lost its only output to the evacuation */
    TEST_ASSERT_EQUAL(3, s_reports[1].count);
}

TEST_CASE("fx: SOUND is sent again every 2 s, up to 3 times, until the unit's ACK", "[rules][fx]")
{
    setup();
    siot_safr_selector_set_unit(&rule(1, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0)->effects[0], SIR_1);
    siot_safr_selector_set_unit(&s_rules[0].effects[0], SIR_1);
    s_rules[0].effect_count = 2;
    siot_safr_selector_set_unit(&s_rules[0].effects[1], SIR_2);
    alarm(DET_A, 0);
    TEST_ASSERT_EQUAL(2, s_n_sounds);
    const uint16_t id1 = s_sounds[0].id;
    TEST_ASSERT_FALSE(s_sounds[0].again);
    coord_fx_ack(&s_fx, SIR_2, s_sounds[1].id, SAFR_ACK_OK); /* SIR_2 answers; SIR_1 does not */
    coord_fx_tick(&s_fx, 1999);
    TEST_ASSERT_EQUAL(2, s_n_sounds);
    coord_fx_tick(&s_fx, 2000);
    TEST_ASSERT_EQUAL(3, s_n_sounds);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(SIR_1, s_sounds[2].mac, 6);
    TEST_ASSERT_TRUE(s_sounds[2].again);
    TEST_ASSERT_EQUAL(id1, s_sounds[2].id); /* the same transmission: the unit processes it once */
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, s_sounds[2].mode);
    coord_fx_tick(&s_fx, 4000);
    coord_fx_tick(&s_fx, 6000);
    TEST_ASSERT_EQUAL(5, s_n_sounds);
    coord_fx_tick(&s_fx, 8000); /* three times were sent again: no more */
    coord_fx_tick(&s_fx, 20000);
    TEST_ASSERT_EQUAL(5, s_n_sounds);

    /* an ACK ends it at once; an ACK of something else does not */
    setup();
    siot_safr_selector_set_unit(&rule(1, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0)->effects[0], SIR_1);
    alarm(DET_A, 0);
    coord_fx_ack(&s_fx, SIR_1, (uint16_t)(s_sounds[0].id + 5), SAFR_ACK_OK);
    coord_fx_tick(&s_fx, 2000);
    TEST_ASSERT_EQUAL(2, s_n_sounds);
    coord_fx_ack(&s_fx, SIR_1, s_sounds[0].id, SAFR_ACK_OK);
    coord_fx_tick(&s_fx, 4000);
    coord_fx_tick(&s_fx, 6000);
    TEST_ASSERT_EQUAL(2, s_n_sounds);
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_1));

    /* a unit that refuses (no sounder, DETAIL 0x09): the board drives nothing there */
    setup();
    siot_safr_selector_set_unit(&rule(1, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0)->effects[0], SIR_1);
    alarm(DET_A, 0);
    coord_fx_ack(&s_fx, SIR_1, s_sounds[0].id, SAFR_ACK_ERROR);
    TEST_ASSERT_EQUAL(0, coord_fx_forever_mode(&s_fx, SIR_1));
    coord_fx_tick(&s_fx, 2000);
    TEST_ASSERT_EQUAL(1, s_n_sounds);
}

TEST_CASE("fx: conditions — TIME needs TIME_SYNC, the local day and minute", "[rules][fx]")
{
    setup();
    siot_safr_cond_t night = { .type = SAFR_COND_TIME, .from_min = 18 * 60, .to_min = 8 * 60, .days = 0x7F };
    /* no TIME_SYNC since the board started: false */
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &night, 5000));

    /* 2026-12-01 was a Tuesday. 2026-12-01 00:00:00 UTC = 1796083200. */
    const uint32_t tue_00utc = 1796083200u;
    const int8_t brt = -12; /* UTC−3 in quarter-hours */
    /* 21:30 UTC = 18:30 local: inside 18:00 → 08:00 */
    coord_fx_time_sync(&s_fx, tue_00utc + 21 * 3600 + 1800, brt, 10000);
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &night, 10000));
    /* the board's clock runs: 14 h later it is 08:30 local — outside */
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &night, 10000 + 13 * 3600 * 1000));  /* 07:30 */
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &night, 10000 + 14 * 3600 * 1000)); /* 08:30 */
    /* the edges: FROM is in, TO is out */
    coord_fx_time_sync(&s_fx, tue_00utc + 21 * 3600, brt, 0); /* 18:00 local */
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &night, 0));
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &night, -1000)); /* 17:59:59 */
    coord_fx_time_sync(&s_fx, tue_00utc + 11 * 3600, brt, 0); /* 08:00 local */
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &night, 0));

    /* a window inside one day, 09:00 → 17:00 */
    siot_safr_cond_t office = { .type = SAFR_COND_TIME, .from_min = 9 * 60, .to_min = 17 * 60, .days = 0x7F };
    coord_fx_time_sync(&s_fx, tue_00utc + 15 * 3600, brt, 0); /* 12:00 local */
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &office, 0));
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &night, 0));
    /* the day of the event, local: Tuesday is bit 1 */
    office.days = 0x02;
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &office, 0));
    office.days = (uint8_t)(0x7F & ~0x02);
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &office, 0));
    /* 01:00 UTC Tuesday is 22:00 Monday local: the local day counts */
    coord_fx_time_sync(&s_fx, tue_00utc + 3600, brt, 0);
    night.days = 0x01; /* Monday */
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &night, 0));
    night.days = 0x02;
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &night, 0));
    /* Sunday is bit 6: 2026-12-06 */
    coord_fx_time_sync(&s_fx, tue_00utc + 5 * 86400 + 15 * 3600, brt, 0);
    office.days = 0x40;
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &office, 0));
}

TEST_CASE("fx: conditions — READING from the last heartbeat, false when old or n/a; reported, not fired", "[rules][fx]")
{
    setup();
    siot_safr_cond_t hot = { .type = SAFR_COND_READING, .sensor = SAFR_COND_SENSOR_TEMP, .op = SAFR_COND_OP_ABOVE, .value = 300 };
    memcpy(hot.mac, DET_B, 6);
    siot_safr_cond_t dry = { .type = SAFR_COND_READING, .sensor = SAFR_COND_SENSOR_HUM, .op = SAFR_COND_OP_BELOW, .value = 30 };
    memcpy(dry.mac, DET_B, 6);
    /* never heard: false */
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &hot, 1000));
    coord_fx_heartbeat(&s_fx, DET_B, true, 1, 301, 29, false, 0, 1000); /* a 24-byte heartbeat: the reading counts */
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &hot, 1000));
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &dry, 1000));
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &hot, 1000 + 120000));
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &hot, 1000 + 120001)); /* older than 120 s */
    coord_fx_heartbeat(&s_fx, DET_B, true, 1, 300, 30, false, 0, 200000); /* exactly the value: neither above nor below */
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &hot, 200000));
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &dry, 200000));
    coord_fx_heartbeat(&s_fx, DET_B, true, 1, (int16_t)SAFR_NA_I16, SAFR_NA_U8, false, 0, 210000); /* n/a */
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &hot, 210000));
    TEST_ASSERT_FALSE(coord_fx_cond_holds(&s_fx, &dry, 210000));
    siot_safr_cond_t cold = hot;
    cold.op = SAFR_COND_OP_BELOW;
    cold.value = -50;
    coord_fx_heartbeat(&s_fx, DET_B, true, 1, -51, 50, false, 0, 220000);
    TEST_ASSERT_TRUE(coord_fx_cond_holds(&s_fx, &cold, 220000));

    /* in a rule: all must hold; a rule that matched with a false condition is reported, not fired */
    siot_safr_rule_t *r = rule(4, SAFR_CAUSE_LIMIT, 0x01, 16, SAFR_DUR_TIMED, 15);
    r->cond_count = 2;
    r->conds[0] = hot;
    r->conds[1] = (siot_safr_cond_t){ .type = SAFR_COND_TIME, .from_min = 0, .to_min = 1439, .days = 0x7F };
    coord_fx_heartbeat(&s_fx, DET_B, true, 1, 310, 50, false, 0, 300000);
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 300000); /* hot holds; no TIME_SYNC: the TIME condition is false */
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(4, s_reports[0].rule_id);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_COND_FALSE, s_reports[0].what);
    TEST_ASSERT_EQUAL(16, s_reports[0].action_id);
    TEST_ASSERT_EQUAL(0, s_reports[0].mode);
    TEST_ASSERT_EQUAL(0, s_reports[0].count);
    sent_clear();
    coord_fx_time_sync(&s_fx, 1796083200u + 12 * 3600, 0, 300000);
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 301000); /* both hold now */
    TEST_ASSERT_EQUAL(3, s_n_sounds);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_FIRED, s_reports[0].what);
    sent_clear();
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 301000 + 121000); /* the reading went stale */
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_COND_FALSE, s_reports[0].what);
}

TEST_CASE("fx: WHILE — a lease, renewed every 60 s; mains outputs only; stopped at the end", "[rules][fx]")
{
    setup();
    rule(4, SAFR_CAUSE_LIMIT, 0x01, 16, SAFR_DUR_WHILE, 0); /* every output */
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 0);
    sound_t s;
    TEST_ASSERT_EQUAL(2, s_n_sounds); /* SIR_1 and SIR_2: the battery siren is left out, the retired one too */
    TEST_ASSERT_EQUAL(0, sounds_to(SIR_3, NULL));
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, s.mode);
    TEST_ASSERT_EQUAL(SAFR_LEASE_S, s.t); /* never an open-ended "on" */
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_FIRED, s_reports[0].what);
    TEST_ASSERT_EQUAL(SAFR_LEASE_S, s_reports[0].t);
    TEST_ASSERT_EQUAL(2, coord_fx_holder_count(&s_fx));
    TEST_ASSERT_EQUAL(0, coord_fx_forever_mode(&s_fx, SIR_1));
    ack_all();

    /* renewed before it runs out, for as long as it is held */
    sent_clear();
    coord_fx_tick(&s_fx, 59999);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    coord_fx_tick(&s_fx, 60000);
    TEST_ASSERT_EQUAL(2, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, s.mode);
    TEST_ASSERT_EQUAL(SAFR_LEASE_S, s.t);
    TEST_ASSERT_FALSE(s.again); /* a new transmission */
    ack_all();
    sent_clear();
    coord_fx_tick(&s_fx, 119000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    coord_fx_tick(&s_fx, 120000);
    TEST_ASSERT_EQUAL(2, s_n_sounds);
    ack_all();

    /* the end: the OK with the same code from the same unit — the stop at once, one report */
    sent_clear();
    limit_off(DET_B, SAFR_EC_TEMP_HIGH, 130000); /* another unit's end: nothing */
    limit_off(DET_A, SAFR_EC_HUM_HIGH, 130000);  /* another code: nothing */
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(2, coord_fx_holder_count(&s_fx));
    limit_off(DET_A, SAFR_EC_TEMP_HIGH, 131000);
    TEST_ASSERT_EQUAL(2, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);
    TEST_ASSERT_EQUAL(0, s.t);
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(4, s_reports[0].rule_id);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_ENDED, s_reports[0].what);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(DET_A, s_reports[0].cause_mac, 6);
    TEST_ASSERT_EQUAL(SAFR_EC_TEMP_HIGH, s_reports[0].event_code);
    TEST_ASSERT_EQUAL(16, s_reports[0].action_id);
    TEST_ASSERT_EQUAL(0, s_reports[0].mode);
    TEST_ASSERT_EQUAL(2, s_reports[0].count);
    TEST_ASSERT_TRUE(listed(&s_reports[0], SIR_1) && listed(&s_reports[0], SIR_2));
    ack_all();
    /* and no lease after it */
    sent_clear();
    coord_fx_tick(&s_fx, 200000);
    coord_fx_tick(&s_fx, 400000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
}

TEST_CASE("fx: holders — two causes holding one output release it at the last end", "[rules][fx]")
{
    setup();
    /* rule 4: zone 1 → SIR_1; rule 5: zone 2 → SIR_1 and SIR_2 */
    siot_safr_rule_t *r4 = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_zone(&r4->cause, 1);
    siot_safr_selector_set_unit(&r4->effects[0], SIR_1);
    siot_safr_rule_t *r5 = rule(5, SAFR_CAUSE_LIMIT, 0x0F, 17, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_zone(&r5->cause, 2);
    r5->effect_count = 2;
    siot_safr_selector_set_unit(&r5->effects[0], SIR_1);
    siot_safr_selector_set_unit(&r5->effects[1], SIR_2);

    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 0);    /* zone 1 */
    limit_on(DET_B, SAFR_EC_HUM_HIGH, 1000);  /* zone 2 */
    ack_all();
    TEST_ASSERT_EQUAL(2, coord_fx_holders_of(&s_fx, SIR_1));
    TEST_ASSERT_EQUAL(1, coord_fx_holders_of(&s_fx, SIR_2));

    /* zone 1 ends: SIR_1 is still held by zone 2 — no stop; its lease becomes rule 5's mode, now */
    sent_clear();
    limit_off(DET_A, SAFR_EC_TEMP_HIGH, 5000);
    sound_t s;
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_CHIRP, s.mode);
    TEST_ASSERT_EQUAL(SAFR_LEASE_S, s.t);
    TEST_ASSERT_EQUAL(1, coord_fx_holders_of(&s_fx, SIR_1));
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(4, s_reports[0].rule_id);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_ENDED, s_reports[0].what);
    ack_all();
    /* still renewed */
    sent_clear();
    coord_fx_tick(&s_fx, 65000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_LEASE_S, s.t);
    ack_all();

    /* the last end: now the stop, to both */
    sent_clear();
    limit_off(DET_B, SAFR_EC_HUM_HIGH, 70000);
    TEST_ASSERT_EQUAL(2, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_2, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));

    /* one rule, two units of its zone causing: held until the last of them ends */
    setup();
    r4 = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r4->effects[0], SIR_1);
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 0);
    limit_on(DET_B, SAFR_EC_TEMP_HIGH, 0);
    TEST_ASSERT_EQUAL(2, coord_fx_holders_of(&s_fx, SIR_1)); /* (rule 4, DET_A) and (rule 4, DET_B) */
    sent_clear();
    limit_off(DET_A, SAFR_EC_TEMP_HIGH, 1000);
    TEST_ASSERT_EQUAL(0, s_n_sounds); /* the same mode still holds it: nothing to send */
    limit_off(DET_B, SAFR_EC_TEMP_HIGH, 2000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);

    /* one unit, two warnings under one rule: held until both have ended */
    setup();
    r4 = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r4->effects[0], SIR_1);
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 0);
    limit_on(DET_A, SAFR_EC_HUM_LOW, 0);
    TEST_ASSERT_EQUAL(1, coord_fx_holders_of(&s_fx, SIR_1));
    sent_clear();
    limit_off(DET_A, SAFR_EC_TEMP_HIGH, 1000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, s_n_reports);
    limit_off(DET_A, SAFR_EC_HUM_LOW, 2000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);
    TEST_ASSERT_EQUAL(SAFR_EC_HUM_LOW, s_reports[0].event_code);
}

TEST_CASE("fx: SILENCE / RESET through the board drop holders and leases, and send nothing", "[rules][fx]")
{
    setup();
    rule(4, SAFR_CAUSE_LIMIT, 0x01, 16, SAFR_DUR_WHILE, 0);
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 0);
    ack_all();
    TEST_ASSERT_EQUAL(2, coord_fx_holder_count(&s_fx));
    sent_clear();
    coord_fx_quiet(&s_fx, SIR_1); /* to one unit */
    TEST_ASSERT_EQUAL(0, coord_fx_holders_of(&s_fx, SIR_1));
    TEST_ASSERT_EQUAL(1, coord_fx_holders_of(&s_fx, SIR_2));
    TEST_ASSERT_EQUAL(0, s_n_sounds); /* relayed as always; the unit stops by itself */
    coord_fx_tick(&s_fx, 60000);
    TEST_ASSERT_EQUAL(0, sounds_to(SIR_1, NULL)); /* nothing more for it … */
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_2, NULL));
    ack_all();
    sent_clear();
    limit_off(DET_A, SAFR_EC_TEMP_HIGH, 61000);
    TEST_ASSERT_EQUAL(0, sounds_to(SIR_1, NULL)); /* … not even the stop */
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_2, NULL));
    /* … until a NEW start */
    sent_clear();
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 70000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, NULL));
    ack_all();

    /* broadcast = all; a SOUND not ACKed yet is not sent again either */
    sent_clear();
    limit_on(DET_B, SAFR_EC_TEMP_HIGH, 80000); /* not ACKed */
    static const uint8_t bcast[6] = { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };
    coord_fx_quiet(&s_fx, bcast);
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));
    sent_clear();
    coord_fx_tick(&s_fx, 82000);
    coord_fx_tick(&s_fx, 200000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);

    /* an evacuation: the rearme ends what the board drives */
    setup();
    alarm(DET_A, 0); /* the floor */
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_1));
    coord_fx_quiet(&s_fx, bcast);
    TEST_ASSERT_EQUAL(0, coord_fx_forever_mode(&s_fx, SIR_1));
}

TEST_CASE("fx: a lost end is repaired by two heartbeats that no longer show the warning", "[rules][fx]")
{
    setup();
    siot_safr_rule_t *r = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_1);
    limit_on(DET_A, SAFR_EC_TEMP_LOW, 0); /* bit 1 */
    ack_all();
    sent_clear();
    beat(DET_A, 0x02, 5000);  /* still active */
    beat(DET_A, 0x00, 20000); /* clear once: not yet */
    TEST_ASSERT_EQUAL(1, coord_fx_holder_count(&s_fx));
    beat(DET_A, 0x02, 35000); /* back: the count starts over */
    beat(DET_A, 0x00, 50000);
    TEST_ASSERT_EQUAL(1, coord_fx_holder_count(&s_fx));
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    beat(DET_B, 0x00, 51000); /* another unit's heartbeat says nothing about DET_A */
    coord_fx_heartbeat(&s_fx, DET_A, true, 1, 250, 40, false, 0, 52000); /* a 24-byte heartbeat says nothing either */
    TEST_ASSERT_EQUAL(1, coord_fx_holder_count(&s_fx));
    beat(DET_A, 0x01, 65000); /* another warning is active, this one is clear: twice in a row → ended */
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));
    sound_t s;
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_ENDED, s_reports[0].what);
    TEST_ASSERT_EQUAL(SAFR_EC_TEMP_LOW, s_reports[0].event_code);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(DET_A, s_reports[0].cause_mac, 6);
}

TEST_CASE("fx: a cause that restarted, went offline, was retired — and a rule that changed — end what they hold", "[rules][fx]")
{
    sound_t s;
    /* a new BOOT_CTR */
    setup();
    siot_safr_rule_t *r = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_1);
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 0); /* BOOT_CTR 1 */
    ack_all();
    sent_clear();
    coord_fx_heartbeat(&s_fx, DET_A, true, 2, 250, 40, true, 0x01, 5000); /* it restarted: whatever it says now */
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_ENDED, s_reports[0].what);
    /* a battery cause: every wake is a boot — its counter ends nothing */
    setup();
    r = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_1);
    uint8_t p[SAFR_EVENT_LEN] = { SAFR_EVT_ALERT, SAFR_EC_TEMP_HIGH };
    p[16] = 1;
    coord_fx_event(&s_fx, &s_w, DET_A, false, 10, p, 0);
    coord_fx_heartbeat(&s_fx, DET_A, false, 11, 250, 40, false, 0, 60000);
    coord_fx_heartbeat(&s_fx, DET_A, false, 12, 250, 40, false, 0, 120000);
    TEST_ASSERT_EQUAL(1, coord_fx_holder_count(&s_fx));

    /* offline (§9.2), by the device table */
    setup();
    r = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_1);
    limit_on(DET_A, SAFR_EC_HUM_HIGH, 0);
    ack_all();
    sent_clear();
    TEST_ASSERT_TRUE(coord_fx_scan_due(&s_fx, 1000));
    coord_fx_scan(&s_fx, &s_w, 1000);
    TEST_ASSERT_EQUAL(1, coord_fx_holder_count(&s_fx)); /* online: held */
    TEST_ASSERT_FALSE(coord_fx_scan_due(&s_fx, 1500));   /* about once a second */
    s_units[0].flags = COORD_FX_U_MAINS;                 /* DET_A: not online any more */
    TEST_ASSERT_TRUE(coord_fx_scan_due(&s_fx, 2000));
    coord_fx_scan(&s_fx, &s_w, 2000);
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_ENDED, s_reports[0].what);
    TEST_ASSERT_EQUAL(SAFR_EC_HUM_HIGH, s_reports[0].event_code);
    TEST_ASSERT_FALSE(coord_fx_scan_due(&s_fx, 10000)); /* nothing held: nothing to check */

    /* retired */
    setup();
    r = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_1);
    limit_on(DET_A, SAFR_EC_HUM_HIGH, 0);
    ack_all();
    sent_clear();
    s_units[0].flags = ON_MAINS | COORD_FX_U_RETIRED;
    coord_fx_scan(&s_fx, &s_w, 1000);
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);
    /* forgotten: no entry at all */
    setup();
    r = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_1);
    limit_on(DET_A, SAFR_EC_HUM_HIGH, 0);
    memset(s_units[0].mac, 0x11, 6);
    coord_fx_scan(&s_fx, &s_w, 1000);
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));
    /* a retired OUTPUT is let go: nothing is sent to it */
    setup();
    r = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_1);
    limit_on(DET_A, SAFR_EC_HUM_HIGH, 0);
    sent_clear();
    s_units[3].flags |= COORD_FX_U_RETIRED;
    coord_fx_scan(&s_fx, &s_w, 1000);
    coord_fx_tick(&s_fx, 2000);
    coord_fx_tick(&s_fx, 60000);
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));
    TEST_ASSERT_EQUAL(0, s_n_sounds);

    /* the rule was disabled, replaced or deleted: its holders go, the output stops; another rule's stay */
    setup();
    r = rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_1);
    r = rule(5, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_2);
    limit_on(DET_A, SAFR_EC_HUM_HIGH, 0);
    ack_all();
    sent_clear();
    coord_fx_rule_changed(&s_fx, 4, 1000);
    TEST_ASSERT_EQUAL(1, coord_fx_holder_count(&s_fx));
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);
    TEST_ASSERT_EQUAL(0, s_n_reports); /* the tablet did it: its RULE_TABLE says so */
    coord_fx_rule_changed(&s_fx, 99, 2000); /* a rule that holds nothing */
    TEST_ASSERT_EQUAL(1, s_n_sounds);
}

TEST_CASE("fx: an evacuation is never stopped or lessened by a WHILE end, a lease or a timed sound", "[rules][fx]")
{
    setup();
    sound_t s;
    rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0);  /* every output, while it lasts */
    rule(6, SAFR_CAUSE_LIMIT, 0x08, 17, SAFR_DUR_TIMED, 10); /* a timed chirp on HUM_LOW */
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 0);
    ack_all();
    TEST_ASSERT_EQUAL(2, coord_fx_holder_count(&s_fx));
    /* a fire: no enabled fire rule → the floor → the board drives every sounder until the rearme */
    sent_clear();
    alarm(DET_B, 10000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, s.mode);
    TEST_ASSERT_EQUAL(0, s.t);
    ack_all();
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_1));

    /* no lease while it evacuates */
    sent_clear();
    coord_fx_tick(&s_fx, 60000);
    coord_fx_tick(&s_fx, 120000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    /* a timed sound of another rule: not sent to it */
    limit_on(DET_A, SAFR_EC_HUM_LOW, 121000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    /* the WHILE cause ends: reported, and NO stop */
    sent_clear();
    limit_off(DET_A, SAFR_EC_TEMP_HIGH, 130000);
    limit_off(DET_A, SAFR_EC_HUM_LOW, 130000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_ENDED, s_reports[0].what);
    /* nor a new WHILE start, nor a rule that changed */
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 140000);
    coord_fx_rule_changed(&s_fx, 4, 141000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_1));

    /* a second alarm: the evacuation is given again (a new start) */
    alarm(DET_A, 150000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, s.mode);
    ack_all();

    /* the rearme passes through the board: from now on the rules reach the unit again */
    static const uint8_t bcast[6] = { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };
    coord_fx_quiet(&s_fx, bcast);
    sent_clear();
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 160000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, s.mode);
    TEST_ASSERT_EQUAL(SAFR_LEASE_S, s.t);

    /* an "alerta contínuo" until the rearme gives way to an evacuation, never the other way round */
    setup();
    siot_safr_selector_set_unit(&rule(2, SAFR_CAUSE_LIMIT, 0x01, SAFR_ACTION_ALERT, SAFR_DUR_AS_ACTION, 0)->effects[0], SIR_1);
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 0);
    ack_all();
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, coord_fx_forever_mode(&s_fx, SIR_1));
    sent_clear();
    alarm(DET_A, 1000); /* the floor */
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, s.mode);
    ack_all();
    sent_clear();
    limit_on(DET_B, SAFR_EC_TEMP_HIGH, 2000); /* the alert rule again, from another unit */
    TEST_ASSERT_EQUAL(0, sounds_to(SIR_1, NULL));
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_1));
}

TEST_CASE("fx: the unit's own word — a restarted siren is driven again; a silent one is not believed driven", "[rules][fx]")
{
    setup();
    sound_t s;
    alarm(DET_A, 0); /* the floor */
    ack_all();
    /* its heartbeats say "evacuating": nothing changes */
    beat(SIR_1, (uint8_t)(SAFR_SOUND_EVACUATE << SAFR_OUT_SOUND_SHIFT), 1000);
    beat(SIR_1, (uint8_t)(SAFR_SOUND_EVACUATE << SAFR_OUT_SOUND_SHIFT), 16000);
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_1));
    /* it restarted (a new BOOT_CTR) and came back silent: the evacuation is sent again */
    sent_clear();
    coord_fx_heartbeat(&s_fx, SIR_1, true, 2, (int16_t)SAFR_NA_I16, SAFR_NA_U8, true, 0, 20000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, s.mode);
    TEST_ASSERT_EQUAL(0, s.t);
    TEST_ASSERT_FALSE(s.again);
    ack_all();

    /* silent in two heartbeats in a row after its ACK (somebody stopped it): the board drives nothing there */
    coord_fx_heartbeat(&s_fx, SIR_1, true, 2, (int16_t)SAFR_NA_I16, SAFR_NA_U8, true, 0, 30000);
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_1));
    coord_fx_heartbeat(&s_fx, SIR_1, true, 2, (int16_t)SAFR_NA_I16, SAFR_NA_U8, true, 0, 45000);
    TEST_ASSERT_EQUAL(0, coord_fx_forever_mode(&s_fx, SIR_1));
    /* the board restarted in the middle of an alarm and remembers nothing: a unit that says it is
     * evacuating is taken as driven — no lease, no stop — until it says "silent" twice */
    setup();
    siot_safr_selector_set_unit(&rule(4, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_WHILE, 0)->effects[0], SIR_1);
    beat(SIR_1, (uint8_t)(SAFR_SOUND_EVACUATE << SAFR_OUT_SOUND_SHIFT), 1000);
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_1));
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 2000);
    limit_off(DET_A, SAFR_EC_TEMP_HIGH, 3000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    beat(SIR_1, (uint8_t)(SAFR_SOUND_ALERT << SAFR_OUT_SOUND_SHIFT), 16000); /* an alert is not adopted … */
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_1)); /* … and "not silent" keeps the view */
    beat(SIR_1, 0, 31000);
    beat(SIR_1, 0, 46000);
    TEST_ASSERT_EQUAL(0, coord_fx_forever_mode(&s_fx, SIR_1));
    limit_on(DET_A, SAFR_EC_TEMP_HIGH, 47000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, s.mode);
    setup();
    beat(SIR_1, (uint8_t)(SAFR_SOUND_ALERT << SAFR_OUT_SOUND_SHIFT), 1000);
    beat(SIR_1, (uint8_t)(SAFR_SOUND_CHIRP << SAFR_OUT_SOUND_SHIFT), 16000);
    TEST_ASSERT_EQUAL(0, coord_fx_forever_mode(&s_fx, SIR_1));

    /* SIR_2's heartbeats carry no OUT_STATE (an older unit): it says nothing, the board's view stays */
    alarm(DET_A, 50000);
    coord_fx_heartbeat(&s_fx, SIR_2, true, 1, (int16_t)SAFR_NA_I16, SAFR_NA_U8, false, 0, 46000);
    coord_fx_heartbeat(&s_fx, SIR_2, true, 1, (int16_t)SAFR_NA_I16, SAFR_NA_U8, false, 0, 61000);
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_2));
}

TEST_CASE("fx: a rule saved while its cause is already there starts now — that rule alone", "[rules][fx]")
{
    /* §14.10 item 11 */
    setup();
    siot_safr_selector_set_unit(&rule(3, SAFR_CAUSE_LIMIT, 0x0F, 16, SAFR_DUR_TIMED, 60)->effects[0], SIR_2);
    limit_on(DET_A, SAFR_EC_HUM_HIGH, 1000);
    sound_t s;
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_2, &s));
    ack_all();
    sent_clear();

    /* a new rule, "umidade alta" only, saved with the warning already raised */
    siot_safr_rule_t *r = rule(4, SAFR_CAUSE_LIMIT, 0x04, 16, SAFR_DUR_WHILE, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_1);
    coord_fx_rule_changed(&s_fx, 4, 2000);
    coord_fx_rule_rejudge(&s_fx, &s_w, 4, 2000);
    TEST_ASSERT_EQUAL(1, s_n_sounds); /* rule 3's timed sound is not given again */
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, s.mode);
    TEST_ASSERT_EQUAL(SAFR_LEASE_S, s.t);
    TEST_ASSERT_EQUAL(1, coord_fx_holder_count(&s_fx));
    TEST_ASSERT_EQUAL(1, s_n_reports);
    TEST_ASSERT_EQUAL(4, s_reports[0].rule_id);
    TEST_ASSERT_EQUAL(SAFR_RULE_EVT_FIRED, s_reports[0].what);
    TEST_ASSERT_EQUAL(SAFR_EC_HUM_HIGH, s_reports[0].event_code);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(DET_A, s_reports[0].cause_mac, 6);
    ack_all();

    /* edited to "umidade baixa" only: what it held is stopped, and it does not start */
    sent_clear();
    r->cause_mask = 0x08;
    coord_fx_rule_changed(&s_fx, 4, 3000);
    coord_fx_rule_rejudge(&s_fx, &s_w, 4, 3000);
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_OFF, s.mode);
    TEST_ASSERT_EQUAL(0, coord_fx_holder_count(&s_fx));
    ack_all();

    /* back to "alta" but switched off, then a rule that is not in the table: nothing */
    sent_clear();
    r->cause_mask = 0x04;
    r->flags = 0;
    coord_fx_rule_rejudge(&s_fx, &s_w, 4, 4000);
    coord_fx_rule_rejudge(&s_fx, &s_w, 99, 4000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);

    /* switched on after the warning ended (the unit's heartbeat says so): nothing */
    r->flags = SAFR_RULE_F_ENABLED;
    beat(DET_A, 0x00, 5000);
    coord_fx_rule_rejudge(&s_fx, &s_w, 4, 6000);
    TEST_ASSERT_EQUAL(0, s_n_sounds);
    /* raised again in its heartbeat: now it starts */
    beat(DET_A, 0x04, 7000);
    coord_fx_rule_rejudge(&s_fx, &s_w, 4, 8000);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_1, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, s.mode);

    /* fire: a fire rule edited while a detector is still in alarm reaches its new output; no floor */
    setup();
    r = rule(1, SAFR_CAUSE_FIRE, 0, SAFR_ACTION_EVACUATE, SAFR_DUR_AS_ACTION, 0);
    siot_safr_selector_set_unit(&r->effects[0], SIR_1);
    alarm(DET_A, 1000);
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    ack_all();
    sent_clear();
    siot_safr_selector_set_unit(&r->effects[0], SIR_2);
    coord_fx_rule_changed(&s_fx, 1, 2000);
    coord_fx_rule_rejudge(&s_fx, &s_w, 1, 2000);
    TEST_ASSERT_EQUAL(1, s_n_sounds);
    TEST_ASSERT_EQUAL(1, sounds_to(SIR_2, &s));
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, s.mode);
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, coord_fx_forever_mode(&s_fx, SIR_1)); /* nothing lessens an evacuation */
}
