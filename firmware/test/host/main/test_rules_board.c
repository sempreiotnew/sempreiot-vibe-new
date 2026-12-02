/* Cause and effect on the board (protocol §14.3, §14.11, v3.18): the rule
 * table and the action table (siot_rules_table — caps, order, REV, who uses a
 * zone or an action, the built-in actions) and their NVS blobs. */
#include <string.h>

#include "unity.h"

#include "siot_rules_table.h"
#include "siot_safr.h"

static siot_rules_table_t   s_r, s_r2; /* ~2.5 KB each: not on the test task's stack */
static siot_actions_table_t s_a, s_a2;
static uint8_t s_blob[SIOT_RULES_BLOB_MAX];

static siot_safr_rule_t fire_rule(uint16_t id, uint16_t cause_zone, uint16_t effect_zone, uint16_t action_id)
{
    siot_safr_rule_t r;
    memset(&r, 0, sizeof(r));
    r.id = id;
    r.flags = SAFR_RULE_F_ENABLED;
    r.cause_event = SAFR_CAUSE_FIRE;
    if (cause_zone) siot_safr_selector_set_zone(&r.cause, cause_zone);
    else siot_safr_selector_set_any(&r.cause);
    r.action_id = action_id;
    r.effect_count = 1;
    if (effect_zone) siot_safr_selector_set_zone(&r.effects[0], effect_zone);
    else siot_safr_selector_set_any(&r.effects[0]);
    return r;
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

TEST_CASE("rules board: set, replace, REV, ascending RULE_ID, delete", "[rules][board]")
{
    memset(&s_r, 0, sizeof(s_r));
    siot_safr_rule_t r = fire_rule(30, 0, 0, SAFR_ACTION_EVACUATE);
    TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_rules_table_set(&s_r, &r));
    r = fire_rule(4, 2, 5, SAFR_ACTION_ALERT);
    TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_rules_table_set(&s_r, &r));
    r = fire_rule(17, 0, 9, 16);
    TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_rules_table_set(&s_r, &r));
    TEST_ASSERT_EQUAL(3, s_r.count);
    TEST_ASSERT_EQUAL(3, s_r.rev);
    TEST_ASSERT_EQUAL(4, s_r.items[0].id);
    TEST_ASSERT_EQUAL(17, s_r.items[1].id);
    TEST_ASSERT_EQUAL(30, s_r.items[2].id);
    TEST_ASSERT_EQUAL(1, siot_rules_table_find(&s_r, 17));
    TEST_ASSERT_EQUAL(-1, siot_rules_table_find(&s_r, 18));

    /* the same record again: REV kept; a change: one entry still, REV + 1 */
    TEST_ASSERT_EQUAL(SIOT_RULES_UNCHANGED, siot_rules_table_set(&s_r, &r));
    TEST_ASSERT_EQUAL(3, s_r.rev);
    r.flags = 0; /* disabled */
    TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_rules_table_set(&s_r, &r));
    TEST_ASSERT_EQUAL(3, s_r.count);
    TEST_ASSERT_EQUAL(4, s_r.rev);
    TEST_ASSERT_EQUAL(0, s_r.items[1].flags);

    /* refused: what §14.3 refuses */
    r = fire_rule(0, 0, 0, SAFR_ACTION_EVACUATE);
    TEST_ASSERT_EQUAL(SIOT_RULES_BAD, siot_rules_table_set(&s_r, &r));
    r = fire_rule(5, 0, 0, SAFR_ACTION_EVACUATE);
    r.duration = SAFR_DUR_WHILE;
    TEST_ASSERT_EQUAL(SIOT_RULES_BAD, siot_rules_table_set(&s_r, &r));
    TEST_ASSERT_EQUAL(4, s_r.rev);

    /* who uses a zone, who uses an action */
    TEST_ASSERT_TRUE(siot_rules_table_zone_used(&s_r, 2));  /* a cause */
    TEST_ASSERT_TRUE(siot_rules_table_zone_used(&s_r, 5));  /* an output */
    TEST_ASSERT_TRUE(siot_rules_table_zone_used(&s_r, 9));  /* of a disabled rule too */
    TEST_ASSERT_FALSE(siot_rules_table_zone_used(&s_r, 3));
    TEST_ASSERT_FALSE(siot_rules_table_zone_used(&s_r, 0));
    TEST_ASSERT_TRUE(siot_rules_table_action_used(&s_r, 16));
    TEST_ASSERT_TRUE(siot_rules_table_action_used(&s_r, SAFR_ACTION_ALERT));
    TEST_ASSERT_FALSE(siot_rules_table_action_used(&s_r, 17));

    TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_rules_table_del(&s_r, 4));
    TEST_ASSERT_EQUAL(2, s_r.count);
    TEST_ASSERT_EQUAL(5, s_r.rev);
    TEST_ASSERT_EQUAL(17, s_r.items[0].id);
    TEST_ASSERT_FALSE(siot_rules_table_zone_used(&s_r, 2));
    TEST_ASSERT_EQUAL(SIOT_RULES_NOT_FOUND, siot_rules_table_del(&s_r, 4));
    TEST_ASSERT_EQUAL(5, s_r.rev);
}

TEST_CASE("rules board: 32 rules, then full; the blob round trip", "[rules][board]")
{
    memset(&s_r, 0, sizeof(s_r));
    for (uint16_t i = 0; i < SAFR_RULE_CAP; i++) {
        const siot_safr_rule_t r = fire_rule((uint16_t)(1000 - i), (uint16_t)(i + 1), 0, SAFR_ACTION_EVACUATE);
        TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_rules_table_set(&s_r, &r));
    }
    siot_safr_rule_t r = fire_rule(5000, 0, 0, SAFR_ACTION_EVACUATE);
    TEST_ASSERT_EQUAL(SIOT_RULES_FULL, siot_rules_table_set(&s_r, &r));
    r = fire_rule(1000, 0, 7, SAFR_ACTION_ALERT); /* replacing one still works */
    TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_rules_table_set(&s_r, &r));
    TEST_ASSERT_EQUAL(SAFR_RULE_CAP, s_r.count);
    TEST_ASSERT_EQUAL(SAFR_RULE_CAP + 1, s_r.rev);
    for (size_t i = 1; i < s_r.count; i++) TEST_ASSERT_TRUE(s_r.items[i - 1].id < s_r.items[i].id);

    const size_t len = siot_rules_blob_encode(&s_r, s_blob);
    TEST_ASSERT_EQUAL(4 + SAFR_RULE_CAP * SAFR_RULE_LEN, len); /* 2180 bytes: the worst case in NVS */
    TEST_ASSERT_EQUAL(SIOT_RULES_BLOB_MAX, len);
    TEST_ASSERT_TRUE(siot_rules_blob_decode(s_blob, len, &s_r2));
    TEST_ASSERT_EQUAL(s_r.count, s_r2.count);
    TEST_ASSERT_EQUAL(s_r.rev, s_r2.rev);
    for (size_t i = 0; i < s_r.count; i++) {
        uint8_t a[SAFR_RULE_LEN], b[SAFR_RULE_LEN];
        siot_safr_rule_put(a, &s_r.items[i]);
        siot_safr_rule_put(b, &s_r2.items[i]);
        TEST_ASSERT_EQUAL_HEX8_ARRAY(a, b, SAFR_RULE_LEN);
    }
    /* another version, a wrong length, a record that is not valid: dropped whole */
    s_blob[0] = SIOT_RULES_BLOB_VER + 1;
    TEST_ASSERT_FALSE(siot_rules_blob_decode(s_blob, len, &s_r2));
    TEST_ASSERT_EQUAL(0, s_r2.count);
    s_blob[0] = SIOT_RULES_BLOB_VER;
    TEST_ASSERT_FALSE(siot_rules_blob_decode(s_blob, len - 1, &s_r2));
    s_blob[4 + 3] = SAFR_CAUSE_BUTTON; /* CAUSE_EVENT of the first rule */
    TEST_ASSERT_FALSE(siot_rules_blob_decode(s_blob, len, &s_r2));
    TEST_ASSERT_EQUAL(0, s_r2.count);
    /* an empty table */
    memset(&s_r, 0, sizeof(s_r));
    s_r.rev = 9;
    TEST_ASSERT_EQUAL(4, siot_rules_blob_encode(&s_r, s_blob));
    TEST_ASSERT_TRUE(siot_rules_blob_decode(s_blob, 4, &s_r2));
    TEST_ASSERT_EQUAL(9, s_r2.rev);
}

TEST_CASE("actions board: the built-in ones are code; 16 user actions; REV; the blob", "[rules][board]")
{
    memset(&s_a, 0, sizeof(s_a));
    uint8_t mode = 0;
    uint16_t dur = 99;
    /* built in, never stored: 1 evacuate, 2 alert, both until the rearme */
    TEST_ASSERT_TRUE(siot_actions_table_lookup(&s_a, SAFR_ACTION_EVACUATE, &mode, &dur));
    TEST_ASSERT_EQUAL(SAFR_SOUND_EVACUATE, mode);
    TEST_ASSERT_EQUAL(0, dur);
    TEST_ASSERT_TRUE(siot_actions_table_lookup(&s_a, SAFR_ACTION_ALERT, &mode, &dur));
    TEST_ASSERT_EQUAL(SAFR_SOUND_ALERT, mode);
    TEST_ASSERT_EQUAL(0, dur);
    for (uint16_t id = 3; id < SAFR_ACTION_USER_MIN; id++) TEST_ASSERT_FALSE(siot_actions_table_lookup(&s_a, id, NULL, NULL));
    TEST_ASSERT_FALSE(siot_actions_table_lookup(&s_a, 0, NULL, NULL));
    TEST_ASSERT_FALSE(siot_actions_table_lookup(&s_a, 16, NULL, NULL));

    siot_safr_action_t a = action(20, SAFR_SOUND_CHIRP, 30, "Bip 30 s");
    TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_actions_table_set(&s_a, &a));
    a = action(16, SAFR_SOUND_ALERT, 0, "Aviso");
    TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_actions_table_set(&s_a, &a));
    TEST_ASSERT_EQUAL(2, s_a.count);
    TEST_ASSERT_EQUAL(2, s_a.rev);
    TEST_ASSERT_EQUAL(16, s_a.items[0].id);
    TEST_ASSERT_EQUAL(20, s_a.items[1].id);
    TEST_ASSERT_TRUE(siot_actions_table_lookup(&s_a, 20, &mode, &dur));
    TEST_ASSERT_EQUAL(SAFR_SOUND_CHIRP, mode);
    TEST_ASSERT_EQUAL(30, dur);
    TEST_ASSERT_EQUAL(SIOT_RULES_UNCHANGED, siot_actions_table_set(&s_a, &a));
    TEST_ASSERT_EQUAL(2, s_a.rev);
    a = action(16, SAFR_SOUND_ALERT, 120, "Aviso 2 min"); /* replace */
    TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_actions_table_set(&s_a, &a));
    TEST_ASSERT_EQUAL(2, s_a.count);
    TEST_ASSERT_EQUAL(3, s_a.rev);

    /* the built-in ids are never stored, changed or deleted */
    a = action(SAFR_ACTION_EVACUATE, SAFR_SOUND_ALERT, 0, "x");
    TEST_ASSERT_EQUAL(SIOT_RULES_BUILT_IN, siot_actions_table_set(&s_a, &a));
    a = action(15, SAFR_SOUND_ALERT, 0, "x");
    TEST_ASSERT_EQUAL(SIOT_RULES_BUILT_IN, siot_actions_table_set(&s_a, &a));
    TEST_ASSERT_EQUAL(SIOT_RULES_BUILT_IN, siot_actions_table_del(&s_a, SAFR_ACTION_ALERT));
    /* refused: evacuate as a user action, an empty name, a bad kind */
    a = action(30, SAFR_SOUND_EVACUATE, 0, "x");
    TEST_ASSERT_EQUAL(SIOT_RULES_BAD, siot_actions_table_set(&s_a, &a));
    a = action(30, SAFR_SOUND_ALERT, 0, "");
    TEST_ASSERT_EQUAL(SIOT_RULES_BAD, siot_actions_table_set(&s_a, &a));
    a = action(30, SAFR_SOUND_ALERT, 3601, "x");
    TEST_ASSERT_EQUAL(SIOT_RULES_BAD, siot_actions_table_set(&s_a, &a));
    a = action(30, SAFR_SOUND_ALERT, 0, "x");
    a.kind = 2;
    TEST_ASSERT_EQUAL(SIOT_RULES_BAD, siot_actions_table_set(&s_a, &a));
    TEST_ASSERT_EQUAL(3, s_a.rev);

    TEST_ASSERT_EQUAL(SIOT_RULES_NOT_FOUND, siot_actions_table_del(&s_a, 99));
    TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_actions_table_del(&s_a, 20));
    TEST_ASSERT_EQUAL(1, s_a.count);
    TEST_ASSERT_EQUAL(4, s_a.rev);

    /* the cap, with the longest names: the worst case in NVS */
    memset(&s_a, 0, sizeof(s_a));
    for (uint16_t i = 0; i < SAFR_ACTION_CAP; i++) {
        a = action((uint16_t)(100 - i), SAFR_SOUND_ALERT, 60, "12345678901234567890123456789012");
        TEST_ASSERT_EQUAL(SIOT_RULES_OK, siot_actions_table_set(&s_a, &a));
    }
    a = action(500, SAFR_SOUND_ALERT, 60, "one more");
    TEST_ASSERT_EQUAL(SIOT_RULES_FULL, siot_actions_table_set(&s_a, &a));
    const size_t len = siot_actions_blob_encode(&s_a, s_blob);
    TEST_ASSERT_EQUAL(4 + SAFR_ACTION_CAP * SAFR_ACTION_MAX_LEN, len); /* 628 bytes */
    TEST_ASSERT_TRUE(siot_actions_blob_decode(s_blob, len, &s_a2));
    TEST_ASSERT_EQUAL(SAFR_ACTION_CAP, s_a2.count);
    TEST_ASSERT_EQUAL(s_a.rev, s_a2.rev);
    TEST_ASSERT_EQUAL(85, s_a2.items[0].id);
    TEST_ASSERT_EQUAL_STRING("12345678901234567890123456789012", s_a2.items[15].name);
    TEST_ASSERT_FALSE(siot_actions_blob_decode(s_blob, len - 1, &s_a2));
    TEST_ASSERT_EQUAL(0, s_a2.count);
    s_blob[0] = SIOT_ACTIONS_BLOB_VER + 1;
    TEST_ASSERT_FALSE(siot_actions_blob_decode(s_blob, len, &s_a2));
    s_blob[0] = SIOT_ACTIONS_BLOB_VER;
    s_blob[4] = 0; s_blob[5] = 2; /* the first record becomes a built-in id */
    TEST_ASSERT_FALSE(siot_actions_blob_decode(s_blob, len, &s_a2));
}
