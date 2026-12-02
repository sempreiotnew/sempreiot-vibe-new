/* Sensor limits on the board (protocol §15.1 / §15.4, v3.17): the board's
 * limit table (siot_limits_table — caps, order, REV), a unit's effective
 * limits (its own entry, else its zone's, else none), what a unit is sent for
 * its CAPS, and the NVS blob. */
#include <string.h>

#include "unity.h"

#include "siot_limits_table.h"
#include "siot_safr.h"

static siot_limits_table_t s_t; /* ~3 KB: not on the test task's stack */

static siot_safr_limit_t zone_entry(uint16_t zone_id, uint8_t flags, int16_t tmin, int16_t tmax, uint8_t hmin,
                                    uint8_t hmax)
{
    siot_safr_limit_t l = { .scope = SAFR_LIMIT_SCOPE_ZONE, .v = { flags, tmin, tmax, hmin, hmax } };
    siot_safr_limit_zone_ref(l.ref, zone_id);
    return l;
}

static siot_safr_limit_t unit_entry(const uint8_t mac[6], uint8_t flags, int16_t tmin, int16_t tmax, uint8_t hmin,
                                    uint8_t hmax)
{
    siot_safr_limit_t l = { .scope = SAFR_LIMIT_SCOPE_UNIT, .v = { flags, tmin, tmax, hmin, hmax } };
    memcpy(l.ref, mac, 6);
    return l;
}

static const uint8_t MAC_A[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, 0x0A };
static const uint8_t MAC_B[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, 0x0B };

TEST_CASE("limits board: set, replace, REV and the (scope, ref) order", "[limits][board]")
{
    memset(&s_t, 0, sizeof(s_t));
    siot_safr_limit_t l = unit_entry(MAC_B, SAFR_LIMIT_F_TEMP, 100, 300, 0, 0);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_set(&s_t, &l));
    l = zone_entry(7, SAFR_LIMIT_F_HUM, 0, 0, 20, 70);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_set(&s_t, &l));
    l = zone_entry(2, SAFR_LIMIT_F_TEMP, 150, 250, 0, 0);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_set(&s_t, &l));
    l = unit_entry(MAC_A, 0, 0, 0, 0, 0);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_set(&s_t, &l));
    TEST_ASSERT_EQUAL(4, s_t.count);
    TEST_ASSERT_EQUAL(4, s_t.rev);
    /* zones first by id, then units by MAC */
    TEST_ASSERT_EQUAL(2, siot_safr_limit_ref_zone(s_t.items[0].ref));
    TEST_ASSERT_EQUAL(7, siot_safr_limit_ref_zone(s_t.items[1].ref));
    TEST_ASSERT_EQUAL_HEX8_ARRAY(MAC_A, s_t.items[2].ref, 6);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(MAC_B, s_t.items[3].ref, 6);

    /* the same values again: nothing changes, REV kept */
    l = zone_entry(2, SAFR_LIMIT_F_TEMP, 150, 250, 0, 0);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_UNCHANGED, siot_limits_table_set(&s_t, &l));
    TEST_ASSERT_EQUAL(4, s_t.rev);
    /* a replace: one entry still, REV + 1 */
    l = zone_entry(2, SAFR_LIMIT_F_TEMP, 160, 250, 0, 0);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_set(&s_t, &l));
    TEST_ASSERT_EQUAL(4, s_t.count);
    TEST_ASSERT_EQUAL(5, s_t.rev);
    TEST_ASSERT_EQUAL(160, s_t.items[0].v.t_min_x10);

    /* refused: zone 0, a bad scope, a value out of range */
    l = zone_entry(0, 0, 0, 0, 0, 0);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_BAD, siot_limits_table_set(&s_t, &l));
    l = unit_entry(MAC_A, 0, 0, 0, 0, 0);
    l.scope = 3;
    TEST_ASSERT_EQUAL(SIOT_LIMITS_BAD, siot_limits_table_set(&s_t, &l));
    l = unit_entry(MAC_A, SAFR_LIMIT_F_TEMP, 100, 560, 0, 0);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_BAD, siot_limits_table_set(&s_t, &l));
    TEST_ASSERT_EQUAL(5, s_t.rev);

    /* delete */
    uint8_t ref[SAFR_LIMIT_REF_LEN];
    siot_safr_limit_zone_ref(ref, 7);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_del(&s_t, SAFR_LIMIT_SCOPE_ZONE, ref));
    TEST_ASSERT_EQUAL(3, s_t.count);
    TEST_ASSERT_EQUAL(6, s_t.rev);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_NOT_FOUND, siot_limits_table_del(&s_t, SAFR_LIMIT_SCOPE_ZONE, ref));
    TEST_ASSERT_EQUAL(6, s_t.rev);
    TEST_ASSERT_FALSE(siot_limits_table_zone_used(&s_t, 7));
    TEST_ASSERT_TRUE(siot_limits_table_zone_used(&s_t, 2));
    TEST_ASSERT_FALSE(siot_limits_table_zone_used(&s_t, SAFR_LABEL_ID_NONE));

    /* an entry with both pairs off limits nothing: it does not hold its zone in place */
    l = zone_entry(9, 0, 100, 250, 20, 70);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_set(&s_t, &l));
    TEST_ASSERT_FALSE(siot_limits_table_zone_used(&s_t, 9));
    l = zone_entry(9, SAFR_LIMIT_F_TEMP, 100, 250, 20, 70);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_set(&s_t, &l));
    TEST_ASSERT_TRUE(siot_limits_table_zone_used(&s_t, 9));
}

TEST_CASE("limits board: caps of 64 zones and 120 units", "[limits][board]")
{
    memset(&s_t, 0, sizeof(s_t));
    for (uint16_t z = 1; z <= SAFR_LIMIT_ZONE_CAP; z++) {
        const siot_safr_limit_t l = zone_entry(z, 0, 0, 0, 0, 0);
        TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_set(&s_t, &l));
    }
    siot_safr_limit_t l = zone_entry(SAFR_LIMIT_ZONE_CAP + 1, 0, 0, 0, 0, 0);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_FULL, siot_limits_table_set(&s_t, &l));
    /* the units have their own cap */
    uint8_t mac[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, 0x00 };
    for (int i = 0; i < SAFR_LIMIT_UNIT_CAP; i++) {
        mac[5] = (uint8_t)i;
        l = unit_entry(mac, 0, 0, 0, 0, 0);
        TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_set(&s_t, &l));
    }
    mac[5] = 0xF0;
    l = unit_entry(mac, 0, 0, 0, 0, 0);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_FULL, siot_limits_table_set(&s_t, &l));
    /* replacing an existing entry still works when full */
    mac[5] = 3;
    l = unit_entry(mac, SAFR_LIMIT_F_HUM, 0, 0, 30, 60);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_set(&s_t, &l));
    TEST_ASSERT_EQUAL(SIOT_LIMITS_CAP, s_t.count);
}

TEST_CASE("limits board: effective = the unit's entry, else its zone's, else none", "[limits][board]")
{
    memset(&s_t, 0, sizeof(s_t));
    siot_safr_limit_t l = zone_entry(5, SAFR_LIMIT_F_TEMP | SAFR_LIMIT_F_HUM, 100, 300, 20, 70);
    siot_limits_table_set(&s_t, &l);

    /* in zone 5, no entry of its own: the zone's */
    siot_safr_limit_values_t v = siot_limits_table_effective(&s_t, MAC_A, 5);
    TEST_ASSERT_EQUAL_HEX8(SAFR_LIMIT_F_TEMP | SAFR_LIMIT_F_HUM, v.flags);
    TEST_ASSERT_EQUAL(100, v.t_min_x10);
    TEST_ASSERT_EQUAL(70, v.h_max);
    /* another zone, no zone, a zone with no entry: none */
    v = siot_limits_table_effective(&s_t, MAC_A, 6);
    TEST_ASSERT_EQUAL_HEX8(0, v.flags);
    TEST_ASSERT_EQUAL(0, v.t_max_x10);
    v = siot_limits_table_effective(&s_t, MAC_A, SAFR_LABEL_ID_NONE);
    TEST_ASSERT_EQUAL_HEX8(0, v.flags);

    /* its own entry wins, even one with both pairs off (an override "no limits") */
    l = unit_entry(MAC_A, 0, 120, 280, 25, 65);
    siot_limits_table_set(&s_t, &l);
    v = siot_limits_table_effective(&s_t, MAC_A, 5);
    TEST_ASSERT_EQUAL_HEX8(0, v.flags);
    TEST_ASSERT_EQUAL(120, v.t_min_x10); /* the numbers the user typed are kept */
    /* ... and in any zone */
    v = siot_limits_table_effective(&s_t, MAC_A, SAFR_LABEL_ID_NONE);
    TEST_ASSERT_EQUAL(280, v.t_max_x10);
    /* the other unit of the zone still follows the zone */
    v = siot_limits_table_effective(&s_t, MAC_B, 5);
    TEST_ASSERT_EQUAL(300, v.t_max_x10);

    /* DEL of its entry: it follows its zone again */
    TEST_ASSERT_EQUAL(SIOT_LIMITS_OK, siot_limits_table_del(&s_t, SAFR_LIMIT_SCOPE_UNIT, MAC_A));
    v = siot_limits_table_effective(&s_t, MAC_A, 5);
    TEST_ASSERT_EQUAL_HEX8(SAFR_LIMIT_F_TEMP | SAFR_LIMIT_F_HUM, v.flags);
}

TEST_CASE("limits board: what a unit is sent for its CAPS", "[limits][board]")
{
    const siot_safr_limit_values_t both = { SAFR_LIMIT_F_TEMP | SAFR_LIMIT_F_HUM, 100, 300, 20, 70 };
    siot_safr_limit_values_t v = siot_limits_for_caps(both, SAFR_CAP_TEMPERATURE | SAFR_CAP_HUMIDITY);
    TEST_ASSERT_EQUAL_HEX8(SAFR_LIMIT_F_TEMP | SAFR_LIMIT_F_HUM, v.flags);
    v = siot_limits_for_caps(both, SAFR_CAP_TEMPERATURE | SAFR_CAP_SMOKE);
    TEST_ASSERT_EQUAL_HEX8(SAFR_LIMIT_F_TEMP, v.flags);
    TEST_ASSERT_EQUAL(20, v.h_min); /* numbers kept, the flag says */
    v = siot_limits_for_caps(both, SAFR_CAP_HUMIDITY);
    TEST_ASSERT_EQUAL_HEX8(SAFR_LIMIT_F_HUM, v.flags);
    v = siot_limits_for_caps(both, 0);
    TEST_ASSERT_EQUAL_HEX8(0, v.flags);

    TEST_ASSERT_TRUE(siot_limits_caps_take_limits(SAFR_CAP_TEMPERATURE));
    TEST_ASSERT_TRUE(siot_limits_caps_take_limits(SAFR_CAP_HUMIDITY | SAFR_CAP_SOUNDER));
    TEST_ASSERT_FALSE(siot_limits_caps_take_limits(0)); /* never stated */
    TEST_ASSERT_FALSE(siot_limits_caps_take_limits(SAFR_CAP_SMOKE | SAFR_CAP_SOUNDER));
}

TEST_CASE("limits board: NVS blob round trip, another version dropped", "[limits][board]")
{
    memset(&s_t, 0, sizeof(s_t));
    siot_safr_limit_t l = zone_entry(3, SAFR_LIMIT_F_TEMP, -50, 250, 0, 0);
    siot_limits_table_set(&s_t, &l);
    l = unit_entry(MAC_B, SAFR_LIMIT_F_HUM, 0, 0, 30, 60);
    siot_limits_table_set(&s_t, &l);
    s_t.rev = 0x1234;

    static uint8_t blob[SIOT_LIMITS_BLOB_MAX];
    const size_t len = siot_limits_blob_encode(&s_t, blob);
    TEST_ASSERT_EQUAL(4 + 2 * SAFR_LIMIT_REC_LEN, len);
    TEST_ASSERT_EQUAL(SIOT_LIMITS_BLOB_VER, blob[0]);
    TEST_ASSERT_EQUAL_HEX8(0x12, blob[1]);
    TEST_ASSERT_EQUAL_HEX8(0x34, blob[2]);
    TEST_ASSERT_EQUAL(2, blob[3]);

    static siot_limits_table_t back;
    TEST_ASSERT_TRUE(siot_limits_blob_decode(blob, len, &back));
    TEST_ASSERT_EQUAL(2, back.count);
    TEST_ASSERT_EQUAL_HEX16(0x1234, back.rev);
    TEST_ASSERT_EQUAL(-50, back.items[0].v.t_min_x10);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(MAC_B, back.items[1].ref, 6);

    TEST_ASSERT_FALSE(siot_limits_blob_decode(blob, len - 1, &back)); /* short */
    TEST_ASSERT_EQUAL(0, back.count);
    blob[0] = SIOT_LIMITS_BLOB_VER + 1;
    TEST_ASSERT_FALSE(siot_limits_blob_decode(blob, len, &back)); /* another version */
    blob[0] = SIOT_LIMITS_BLOB_VER;
    blob[4 + 8] = 0x7F; /* T_MIN of the first record far out of range */
    TEST_ASSERT_FALSE(siot_limits_blob_decode(blob, len, &back));
}
