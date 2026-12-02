/* Rules, actions and the sounder on the wire (protocol §14.3, §14.4, §14.11,
 * §14.12, §7.6 SOUND — v3.18): the RULE record with every refusal of §14.3,
 * the cross-check vector shared with the tablet app, the RULE_TABLE and
 * ACTION_TABLE pages, the ACTION record, RULE_EVENT and SOUND. */
#include <string.h>

#include "unity.h"

#include "siot_safr.h"
#include "test_support.h"

static const uint8_t MAC_1[6] = { 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x01 };
static const uint8_t MAC_2[6] = { 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02 };

/* The cross-check vector: the app's encoder must give the same 68 bytes. */
static const char VECTOR_HEX[] =
    "0004" "01" "02" "01" "02000300000000" "0010" "02" "0000" "02"
    "02000300000000" "01AABBCCDDEE01" "00000000000000" "00000000000000"
    "02" "01043801E07F00000000" "02AABBCCDDEE0211012C" "00";

static siot_safr_rule_t vector_rule(void)
{
    siot_safr_rule_t r;
    memset(&r, 0, sizeof(r));
    r.id = 4;
    r.flags = SAFR_RULE_F_ENABLED;
    r.cause_event = SAFR_CAUSE_LIMIT;
    r.cause_mask = 0x01;
    siot_safr_selector_set_zone(&r.cause, 3);
    r.action_id = 16;
    r.duration = SAFR_DUR_WHILE;
    r.seconds = 0;
    r.effect_count = 2;
    siot_safr_selector_set_zone(&r.effects[0], 3);
    siot_safr_selector_set_unit(&r.effects[1], MAC_1);
    r.cond_count = 2;
    r.conds[0].type = SAFR_COND_TIME; /* 18:00 → 08:00, every day */
    r.conds[0].from_min = 18 * 60;
    r.conds[0].to_min = 8 * 60;
    r.conds[0].days = 0x7F;
    r.conds[1].type = SAFR_COND_READING; /* unit …:02 temperature above 30.0 °C */
    memcpy(r.conds[1].mac, MAC_2, 6);
    r.conds[1].sensor = SAFR_COND_SENSOR_TEMP;
    r.conds[1].op = SAFR_COND_OP_ABOVE;
    r.conds[1].value = 300;
    return r;
}

/* A plain valid fire rule: everywhere → evacuate every output. */
static siot_safr_rule_t fire_rule(uint16_t id)
{
    siot_safr_rule_t r;
    memset(&r, 0, sizeof(r));
    r.id = id;
    r.flags = SAFR_RULE_F_ENABLED;
    r.cause_event = SAFR_CAUSE_FIRE;
    siot_safr_selector_set_any(&r.cause);
    r.action_id = SAFR_ACTION_EVACUATE;
    r.duration = SAFR_DUR_AS_ACTION;
    r.effect_count = 1;
    siot_safr_selector_set_any(&r.effects[0]);
    return r;
}

TEST_CASE("rules: the cross-check vector, byte for byte", "[safr][rules]")
{
    uint8_t want[SAFR_RULE_LEN + 4], got[SAFR_RULE_LEN];
    TEST_ASSERT_EQUAL(SAFR_RULE_LEN, ts_unhex(VECTOR_HEX, want, sizeof(want)));
    const siot_safr_rule_t r = vector_rule();
    TEST_ASSERT_TRUE(siot_safr_rule_valid(&r));
    siot_safr_rule_put(got, &r);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(want, got, SAFR_RULE_LEN);

    /* and back: the same rule, the same bytes */
    siot_safr_rule_t back;
    TEST_ASSERT_TRUE(siot_safr_set_rule_decode(want, SAFR_RULE_LEN, &back));
    TEST_ASSERT_EQUAL(4, back.id);
    TEST_ASSERT_EQUAL(SAFR_CAUSE_LIMIT, back.cause_event);
    TEST_ASSERT_EQUAL_HEX8(0x01, back.cause_mask);
    TEST_ASSERT_EQUAL(3, siot_safr_selector_zone(&back.cause));
    TEST_ASSERT_EQUAL(16, back.action_id);
    TEST_ASSERT_EQUAL(SAFR_DUR_WHILE, back.duration);
    TEST_ASSERT_EQUAL(2, back.effect_count);
    TEST_ASSERT_EQUAL(SAFR_SEL_UNIT, back.effects[1].kind);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(MAC_1, back.effects[1].ref, 6);
    TEST_ASSERT_EQUAL(2, back.cond_count);
    TEST_ASSERT_EQUAL(1080, back.conds[0].from_min);
    TEST_ASSERT_EQUAL(480, back.conds[0].to_min);
    TEST_ASSERT_EQUAL_HEX8(0x7F, back.conds[0].days);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(MAC_2, back.conds[1].mac, 6);
    TEST_ASSERT_EQUAL(SAFR_COND_SENSOR_TEMP, back.conds[1].sensor);
    TEST_ASSERT_EQUAL(SAFR_COND_OP_ABOVE, back.conds[1].op);
    TEST_ASSERT_EQUAL(300, back.conds[1].value);
    siot_safr_rule_put(got, &back);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(want, got, SAFR_RULE_LEN);

    /* SET_RULE ARGS is exactly one record */
    TEST_ASSERT_FALSE(siot_safr_set_rule_decode(want, SAFR_RULE_LEN - 1, &back));
    memset(&want[SAFR_RULE_LEN], 0, 4);
    TEST_ASSERT_FALSE(siot_safr_set_rule_decode(want, SAFR_RULE_LEN + 1, &back));
}

/* One byte (or two) of a valid record changed: refused. */
static void refused(const siot_safr_rule_t *base, size_t off, uint8_t v, const char *why)
{
    uint8_t p[SAFR_RULE_LEN];
    siot_safr_rule_t out;
    siot_safr_rule_put(p, base);
    TEST_ASSERT_TRUE_MESSAGE(siot_safr_rule_get(p, sizeof(p), &out), "the base record must be valid");
    p[off] = v;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_get(p, sizeof(p), &out), why);
}

TEST_CASE("rules: every refusal of §14.3", "[safr][rules]")
{
    const siot_safr_rule_t limit = vector_rule();
    const siot_safr_rule_t fire = fire_rule(9);
    siot_safr_rule_t r, out;
    uint8_t p[SAFR_RULE_LEN];
    TEST_ASSERT_TRUE(siot_safr_rule_valid(&fire));

    /* the lines of the record */
    r = fire; r.id = 0;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "RULE_ID 0");
    refused(&fire, 2, 0x03, "FLAGS bits 1-7 must be 0");
    refused(&fire, 2, 0x80, "FLAGS bit 7");
    refused(&fire, 3, 0, "CAUSE_EVENT 0");
    refused(&fire, 3, SAFR_CAUSE_BUTTON, "CAUSE_EVENT BUTTON is reserved");
    refused(&fire, 3, 4, "CAUSE_EVENT 4");
    refused(&limit, 4, 0x00, "LIMIT with CAUSE_MASK 0");
    refused(&limit, 4, 0x10, "LIMIT with a CAUSE_MASK bit above 3");
    refused(&limit, 5, 3, "cause selector KIND 3");
    refused(&fire, 6, 0x01, "KIND 0 with a non-zero REF");
    refused(&limit, 7, 0x00, "zone selector with ZONE_ID 0"); /* 0x0003 → 0x0000 */
    refused(&limit, 11, 0x01, "zone selector with non-zero padding");
    refused(&fire, 14, 3, "DURATION 3");
    refused(&fire, 16, 0x05, "SECONDS without TIMED");
    refused(&fire, 17, 0, "EFFECT_COUNT 0");
    refused(&fire, 17, 5, "EFFECT_COUNT 5");
    refused(&fire, 25, 0x01, "an unused effect slot that is not zero");
    refused(&limit, 18, 7, "an effect selector of an unknown KIND");
    refused(&limit, 46, 3, "COND_COUNT 3");
    refused(&limit, 46, 1, "an unused condition slot that is not zero");
    refused(&fire, 67, 1, "the last byte must be 0");

    /* TIMED: 1–3600 seconds */
    r = fire; r.duration = SAFR_DUR_TIMED; r.seconds = 0;
    TEST_ASSERT_FALSE(siot_safr_rule_valid(&r));
    r.seconds = 3601;
    TEST_ASSERT_FALSE(siot_safr_rule_valid(&r));
    r.seconds = 3600;
    TEST_ASSERT_TRUE(siot_safr_rule_valid(&r));
    r.seconds = 1;
    TEST_ASSERT_TRUE(siot_safr_rule_valid(&r));

    /* TIME condition */
    refused(&limit, 47, 3, "condition TYPE 3");
    refused(&limit, 47, 0, "condition TYPE 0 in a counted slot");
    r = limit; r.conds[0].from_min = 1440;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "FROM_MIN 1440");
    r = limit; r.conds[0].to_min = 1440;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "TO_MIN 1440");
    r = limit; r.conds[0].to_min = r.conds[0].from_min;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "FROM = TO");
    r = limit; r.conds[0].days = 0;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "DAYS 0");
    r = limit; r.conds[0].days = 0x80;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "DAYS bit 7");
    refused(&limit, 47 + 6, 1, "TIME: the 4 padding bytes must be 0");
    r = limit; r.conds[0].from_min = 0; r.conds[0].to_min = 1439; r.conds[0].days = 0x01;
    TEST_ASSERT_TRUE(siot_safr_rule_valid(&r));

    /* READING condition */
    r = limit; r.conds[1].sensor = 0;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "READING sensor 0");
    r = limit; r.conds[1].sensor = 3;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "READING sensor 3");
    r = limit; r.conds[1].op = 0;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "READING comparison 0");
    r = limit; r.conds[1].op = 3;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "READING comparison 3");
    r = limit; r.conds[1].sensor = SAFR_COND_SENSOR_HUM; r.conds[1].op = SAFR_COND_OP_BELOW; r.conds[1].value = -5;
    TEST_ASSERT_TRUE(siot_safr_rule_valid(&r));
    siot_safr_rule_put(p, &r);
    TEST_ASSERT_EQUAL_HEX8(0x22, p[47 + 10 + 7]);
    TEST_ASSERT_TRUE(siot_safr_rule_get(p, sizeof(p), &out));
    TEST_ASSERT_EQUAL(-5, out.conds[1].value);

    /* a fire evacuation is never delayed, narrowed by time or ended by itself */
    r = fire; r.duration = SAFR_DUR_WHILE;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "FIRE with WHILE");
    r = fire; r.cond_count = 1; r.conds[0] = limit.conds[0];
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "FIRE with a condition");
    r = fire; r.cause_mask = 0x01;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "FIRE with a CAUSE_MASK");
    /* the temporal-3 pattern is reserved to fire */
    r = limit; r.action_id = SAFR_ACTION_EVACUATE;
    TEST_ASSERT_FALSE_MESSAGE(siot_safr_rule_valid(&r), "action 1 on a rule that is not FIRE");
    r = limit; r.action_id = SAFR_ACTION_ALERT;
    TEST_ASSERT_TRUE(siot_safr_rule_valid(&r));

    /* a disabled rule, a unit cause, four outputs: all fine */
    r = fire; r.flags = 0; r.effect_count = 4;
    siot_safr_selector_set_unit(&r.cause, MAC_1);
    siot_safr_selector_set_unit(&r.effects[0], MAC_1);
    siot_safr_selector_set_unit(&r.effects[1], MAC_2);
    siot_safr_selector_set_zone(&r.effects[2], 0xFFFF);
    siot_safr_selector_set_any(&r.effects[3]);
    TEST_ASSERT_TRUE(siot_safr_rule_valid(&r));
    siot_safr_rule_put(p, &r);
    TEST_ASSERT_TRUE(siot_safr_rule_get(p, sizeof(p), &out));
    TEST_ASSERT_EQUAL(0xFFFF, siot_safr_selector_zone(&out.effects[2]));
    TEST_ASSERT_FALSE(siot_safr_rule_get(p, SAFR_RULE_LEN - 1, &out));
}

TEST_CASE("rules: DEL_RULE ARGS and RULE_TABLE pages of 2", "[safr][rules]")
{
    uint16_t id = 0;
    const uint8_t del[2] = { 0x01, 0x02 };
    TEST_ASSERT_TRUE(siot_safr_del_rule_decode(del, 2, &id));
    TEST_ASSERT_EQUAL_HEX16(0x0102, id);
    TEST_ASSERT_FALSE(siot_safr_del_rule_decode(del, 1, &id));
    TEST_ASSERT_FALSE(siot_safr_del_rule_decode(del, 3, &id));
    const uint8_t zero[2] = { 0, 0 };
    TEST_ASSERT_FALSE(siot_safr_del_rule_decode(zero, 2, &id));

    static siot_safr_rule_t rules[5];
    for (int i = 0; i < 5; i++) rules[i] = fire_rule((uint16_t)(10 + i));
    uint8_t p[SAFR_MAX_PAYLOAD];
    uint8_t pages = 0;

    /* an empty table is one page, TOTAL 0, COUNT 0 */
    size_t n = siot_safr_rule_table_encode(p, 7, rules, 0, 1, &pages);
    TEST_ASSERT_EQUAL(7, n);
    TEST_ASSERT_EQUAL(1, pages);
    const uint8_t empty[7] = { 1, 1, 0, 0, 0, 7, 0 };
    TEST_ASSERT_EQUAL_HEX8_ARRAY(empty, p, 7);

    n = siot_safr_rule_table_encode(p, 0x0102, rules, 5, 1, &pages);
    TEST_ASSERT_EQUAL(3, pages);
    TEST_ASSERT_EQUAL(7 + 2 * SAFR_RULE_LEN, n);
    TEST_ASSERT_TRUE(n <= SAFR_MAX_PAYLOAD);
    const uint8_t hdr[7] = { 1, 3, 0, 5, 0x01, 0x02, 2 };
    TEST_ASSERT_EQUAL_HEX8_ARRAY(hdr, p, 7);
    siot_safr_rule_t r;
    TEST_ASSERT_TRUE(siot_safr_rule_get(&p[7], SAFR_RULE_LEN, &r));
    TEST_ASSERT_EQUAL(10, r.id);
    TEST_ASSERT_TRUE(siot_safr_rule_get(&p[7 + SAFR_RULE_LEN], SAFR_RULE_LEN, &r));
    TEST_ASSERT_EQUAL(11, r.id);
    n = siot_safr_rule_table_encode(p, 0x0102, rules, 5, 3, NULL);
    TEST_ASSERT_EQUAL(7 + SAFR_RULE_LEN, n);
    TEST_ASSERT_EQUAL(3, p[0]);
    TEST_ASSERT_EQUAL(1, p[6]);
    TEST_ASSERT_TRUE(siot_safr_rule_get(&p[7], SAFR_RULE_LEN, &r));
    TEST_ASSERT_EQUAL(14, r.id);
    TEST_ASSERT_EQUAL(0, siot_safr_rule_table_encode(p, 1, rules, 5, 0, NULL));
    TEST_ASSERT_EQUAL(0, siot_safr_rule_table_encode(p, 1, rules, 5, 4, NULL));
    /* the full table: 32 rules, 16 pages */
    siot_safr_rule_table_encode(p, 1, rules, SAFR_RULE_CAP, 1, &pages);
    TEST_ASSERT_EQUAL(16, pages);
}

static siot_safr_action_t action(uint16_t id, uint8_t mode, uint16_t duration_s, const char *name)
{
    siot_safr_action_t a;
    memset(&a, 0, sizeof(a));
    a.id = id;
    a.kind = SAFR_ACTION_KIND_SOUNDER;
    a.mode = mode;
    a.duration_s = duration_s;
    strncpy(a.name, name, SAFR_ACTION_NAME_MAX);
    return a;
}

TEST_CASE("rules: ACTION record, SET_ACTION / DEL_ACTION ARGS", "[safr][rules]")
{
    uint8_t p[SAFR_ACTION_MAX_LEN + 2];
    siot_safr_action_t a = action(16, SAFR_SOUND_ALERT, 120, "Aviso 2 min"), out;
    size_t n = siot_safr_action_put(p, &a);
    TEST_ASSERT_EQUAL(7 + 11, n);
    const uint8_t want[] = { 0x00, 0x10, 0x01, 0x02, 0x00, 0x78, 11, 'A', 'v', 'i', 's', 'o', ' ', '2', ' ', 'm', 'i', 'n' };
    TEST_ASSERT_EQUAL_HEX8_ARRAY(want, p, sizeof(want));
    TEST_ASSERT_TRUE(siot_safr_set_action_decode(p, n, &out));
    TEST_ASSERT_EQUAL(16, out.id);
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, out.mode);
    TEST_ASSERT_EQUAL(120, out.duration_s);
    TEST_ASSERT_EQUAL_STRING("Aviso 2 min", out.name);
    /* exactly one record */
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, n - 1, &out));
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, n + 1, &out));
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, 6, &out));

    /* a 32-byte name, until the rearme */
    a = action(0xFFFF, SAFR_SOUND_CHIRP, 0, "12345678901234567890123456789012");
    n = siot_safr_action_put(p, &a);
    TEST_ASSERT_EQUAL(SAFR_ACTION_MAX_LEN, n);
    TEST_ASSERT_TRUE(siot_safr_set_action_decode(p, n, &out));
    TEST_ASSERT_EQUAL_STRING("12345678901234567890123456789012", out.name);

    /* refused: KIND, MODE, DURATION_S, the name */
    a = action(16, SAFR_SOUND_ALERT, 60, "x");
    n = siot_safr_action_put(p, &a);
    p[2] = 2; /* relay: reserved */
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, n, &out));
    p[2] = 0;
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, n, &out));
    p[2] = 1;
    p[3] = SAFR_SOUND_EVACUATE; /* never 1 */
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, n, &out));
    p[3] = SAFR_SOUND_OFF;
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, n, &out));
    p[3] = 4;
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, n, &out));
    p[3] = SAFR_SOUND_CHIRP;
    TEST_ASSERT_TRUE(siot_safr_set_action_decode(p, n, &out));
    p[4] = 0x0E; p[5] = 0x11; /* 3601 */
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, n, &out));
    p[5] = 0x10; /* 3600 */
    TEST_ASSERT_TRUE(siot_safr_set_action_decode(p, n, &out));
    p[6] = 0; /* an empty name */
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, 7, &out));
    p[6] = 33;
    memset(&p[7], 'a', 33);
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, 7 + 33, &out));
    p[6] = 2; p[7] = 'a'; p[8] = 0; /* a zero byte inside the name */
    TEST_ASSERT_FALSE(siot_safr_set_action_decode(p, 9, &out));

    uint16_t id = 0;
    const uint8_t del[2] = { 0x00, 0x11 };
    TEST_ASSERT_TRUE(siot_safr_del_action_decode(del, 2, &id));
    TEST_ASSERT_EQUAL(17, id);
    TEST_ASSERT_FALSE(siot_safr_del_action_decode(del, 1, &id));
    TEST_ASSERT_FALSE(siot_safr_del_action_decode(del, 3, &id));
}

TEST_CASE("rules: ACTION_TABLE pages of 4, never over 202 bytes", "[safr][rules]")
{
    static siot_safr_action_t acts[SAFR_ACTION_CAP];
    for (int i = 0; i < SAFR_ACTION_CAP; i++) {
        acts[i] = action((uint16_t)(16 + i), SAFR_SOUND_ALERT, 0, "12345678901234567890123456789012");
    }
    uint8_t p[SAFR_MAX_PAYLOAD];
    uint8_t pages = 0;
    size_t n = siot_safr_action_table_encode(p, 3, acts, 0, 1, &pages);
    TEST_ASSERT_EQUAL(7, n);
    TEST_ASSERT_EQUAL(1, pages);
    const uint8_t empty[7] = { 1, 1, 0, 0, 0, 3, 0 };
    TEST_ASSERT_EQUAL_HEX8_ARRAY(empty, p, 7);

    n = siot_safr_action_table_encode(p, 0x0203, acts, SAFR_ACTION_CAP, 1, &pages);
    TEST_ASSERT_EQUAL(4, pages);
    TEST_ASSERT_EQUAL(7 + 4 * SAFR_ACTION_MAX_LEN, n); /* 163: the worst page */
    TEST_ASSERT_TRUE(n <= SAFR_MAX_PAYLOAD);
    const uint8_t hdr[7] = { 1, 4, 0, 16, 0x02, 0x03, 4 };
    TEST_ASSERT_EQUAL_HEX8_ARRAY(hdr, p, 7);
    size_t off = 7;
    for (int i = 0; i < 4; i++) {
        siot_safr_action_t a;
        const size_t used = siot_safr_action_get(&p[off], n - off, &a);
        TEST_ASSERT_EQUAL(SAFR_ACTION_MAX_LEN, used);
        TEST_ASSERT_EQUAL(16 + i, a.id);
        off += used;
    }
    TEST_ASSERT_EQUAL(n, off);
    /* 5 short actions: 4 + 1 */
    for (int i = 0; i < 5; i++) acts[i] = action((uint16_t)(20 + i), SAFR_SOUND_CHIRP, 5, "ab");
    n = siot_safr_action_table_encode(p, 1, acts, 5, 2, &pages);
    TEST_ASSERT_EQUAL(2, pages);
    TEST_ASSERT_EQUAL(7 + 9, n);
    TEST_ASSERT_EQUAL(1, p[6]);
    TEST_ASSERT_EQUAL(0, siot_safr_action_table_encode(p, 1, acts, 5, 3, NULL));
    TEST_ASSERT_EQUAL(0, siot_safr_action_table_encode(p, 1, acts, 5, 0, NULL));
}

TEST_CASE("rules: RULE_EVENT and SOUND ARGS", "[safr][rules]")
{
    siot_safr_rule_event_t ev, out;
    memset(&ev, 0, sizeof(ev));
    ev.rule_id = 4;
    ev.what = SAFR_RULE_EVT_FIRED;
    memcpy(ev.cause_mac, MAC_2, 6);
    ev.event_code = SAFR_EC_TEMP_HIGH;
    ev.action_id = 16;
    ev.mode = SAFR_SOUND_ALERT;
    ev.t = 120;
    ev.count = 2;
    memcpy(ev.macs[0], MAC_1, 6);
    memcpy(ev.macs[1], MAC_2, 6);
    uint8_t p[SAFR_RULE_EVT_HDR_LEN + 6 * SAFR_RULE_EVT_MACS_MAX];
    size_t n = siot_safr_rule_event_encode(p, &ev);
    TEST_ASSERT_EQUAL(16 + 12, n);
    const uint8_t want[] = { 0x00, 0x04, 0x01, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02, 0x0F, 0x00, 0x10, 0x02, 0x00, 0x78, 0x02,
                             0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x01, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0x02 };
    TEST_ASSERT_EQUAL_HEX8_ARRAY(want, p, sizeof(want));
    TEST_ASSERT_TRUE(siot_safr_rule_event_decode(p, n, &out));
    TEST_ASSERT_EQUAL(4, out.rule_id);
    TEST_ASSERT_EQUAL(120, out.t);
    TEST_ASSERT_EQUAL(2, out.count);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(MAC_2, out.macs[1], 6);
    TEST_ASSERT_FALSE(siot_safr_rule_event_decode(p, n - 1, &out));
    TEST_ASSERT_FALSE(siot_safr_rule_event_decode(p, 15, &out));
    /* the floor, nothing listed */
    memset(&ev, 0, sizeof(ev));
    ev.what = SAFR_RULE_EVT_NO_OUTPUT;
    n = siot_safr_rule_event_encode(p, &ev);
    TEST_ASSERT_EQUAL(16, n);
    TEST_ASSERT_TRUE(siot_safr_rule_event_decode(p, n, &out));
    TEST_ASSERT_EQUAL(SAFR_RULE_ID_FLOOR, out.rule_id);
    /* at most 16 units listed */
    ev.count = 20;
    n = siot_safr_rule_event_encode(p, &ev);
    TEST_ASSERT_EQUAL(16 + 6 * 16, n);
    TEST_ASSERT_EQUAL(16, p[15]);

    uint8_t a[SAFR_SOUND_LEN];
    uint8_t mode = 9;
    uint16_t t = 9;
    siot_safr_sound_encode(a, SAFR_SOUND_EVACUATE, 0);
    const uint8_t evac[3] = { 0x01, 0x00, 0x00 };
    TEST_ASSERT_EQUAL_HEX8_ARRAY(evac, a, 3);
    siot_safr_sound_encode(a, SAFR_SOUND_CHIRP, 0x0105);
    const uint8_t chirp[3] = { 0x03, 0x01, 0x05 };
    TEST_ASSERT_EQUAL_HEX8_ARRAY(chirp, a, 3);
    TEST_ASSERT_TRUE(siot_safr_sound_decode(a, 3, &mode, &t));
    TEST_ASSERT_EQUAL(SAFR_SOUND_CHIRP, mode);
    TEST_ASSERT_EQUAL(0x0105, t);
    TEST_ASSERT_FALSE(siot_safr_sound_decode(a, 2, &mode, &t));
    TEST_ASSERT_FALSE(siot_safr_sound_decode(a, 4, &mode, &t));
    a[0] = 4;
    TEST_ASSERT_FALSE(siot_safr_sound_decode(a, 3, &mode, &t));
}
