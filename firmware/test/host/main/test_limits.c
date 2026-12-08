/* Sensor limits (protocol §15, v3.17): the LIMIT record, LIMIT_TABLE pages,
 * the SET_LIMIT / DEL_LIMIT / SET_LIMITS ARGS (siot_safr), and the unit's
 * evaluation (siot_sensing_limits). Byte layouts asserted against §15. */
#include <string.h>

#include "unity.h"

#include "siot_safr.h"
#include "siot_sensing_limits.h"

static siot_safr_limit_values_t vals(uint8_t flags, int16_t tmin, int16_t tmax, uint8_t hmin, uint8_t hmax)
{
    siot_safr_limit_values_t v = { flags, tmin, tmax, hmin, hmax };
    return v;
}

/* ---- codec ---------------------------------------------------------------- */

TEST_CASE("limits: value ranges of §15.2", "[safr][limits]")
{
    siot_safr_limit_values_t v = vals(SAFR_LIMIT_F_TEMP | SAFR_LIMIT_F_HUM, 180, 300, 20, 70);
    TEST_ASSERT_TRUE(siot_safr_limit_values_valid(&v));
    v = vals(SAFR_LIMIT_F_TEMP, -200, 550, 0, 0);   /* the extremes; humidity off, unchecked */
    TEST_ASSERT_TRUE(siot_safr_limit_values_valid(&v));
    v = vals(SAFR_LIMIT_F_TEMP, 100, 551, 0, 0);    /* above 55.0 */
    TEST_ASSERT_FALSE(siot_safr_limit_values_valid(&v));
    v = vals(SAFR_LIMIT_F_TEMP, -201, 300, 0, 0);   /* below -20.0 */
    TEST_ASSERT_FALSE(siot_safr_limit_values_valid(&v));
    v = vals(SAFR_LIMIT_F_TEMP, 290, 300, 0, 0);    /* less than 2.0 apart */
    TEST_ASSERT_FALSE(siot_safr_limit_values_valid(&v));
    v = vals(SAFR_LIMIT_F_TEMP, 280, 300, 0, 0);    /* exactly 2.0 apart */
    TEST_ASSERT_TRUE(siot_safr_limit_values_valid(&v));
    v = vals(SAFR_LIMIT_F_HUM, 0, 0, 4, 70);        /* humidity below 5 */
    TEST_ASSERT_FALSE(siot_safr_limit_values_valid(&v));
    v = vals(SAFR_LIMIT_F_HUM, 0, 0, 30, 96);       /* humidity above 95 */
    TEST_ASSERT_FALSE(siot_safr_limit_values_valid(&v));
    v = vals(SAFR_LIMIT_F_HUM, 0, 0, 61, 70);       /* less than 10 apart */
    TEST_ASSERT_FALSE(siot_safr_limit_values_valid(&v));
    v = vals(0x04, 0, 0, 0, 0);                     /* unknown flag bit */
    TEST_ASSERT_FALSE(siot_safr_limit_values_valid(&v));
}

TEST_CASE("limits: LIMIT record layout, zone and unit", "[safr][limits]")
{
    siot_safr_limit_t l = { .scope = SAFR_LIMIT_SCOPE_ZONE, .v = vals(SAFR_LIMIT_F_TEMP, -15, 300, 20, 70) };
    siot_safr_limit_zone_ref(l.ref, 0x0102);
    uint8_t p[SAFR_LIMIT_REC_LEN];
    siot_safr_limit_put(p, &l);
    static const uint8_t want[SAFR_LIMIT_REC_LEN] = {
        0x01, 0x01, 0x02, 0, 0, 0, 0, /* SCOPE zone, ZONE_ID 0x0102 + 4 zeros */
        0x01,                         /* FLAGS TEMP_ON */
        0xFF, 0xF1, 0x01, 0x2C,       /* T_MIN -1.5 °C, T_MAX 30.0 °C */
        20, 70,
    };
    TEST_ASSERT_EQUAL_HEX8_ARRAY(want, p, SAFR_LIMIT_REC_LEN);

    siot_safr_limit_t back;
    TEST_ASSERT_TRUE(siot_safr_set_limit_decode(p, sizeof(p), &back));
    TEST_ASSERT_EQUAL(0x0102, siot_safr_limit_ref_zone(back.ref));
    TEST_ASSERT_EQUAL(-15, back.v.t_min_x10);
    TEST_ASSERT_EQUAL(300, back.v.t_max_x10);

    /* zone 0, non-zero padding, a bad scope, a wrong length: refused */
    p[1] = 0; p[2] = 0;
    TEST_ASSERT_FALSE(siot_safr_set_limit_decode(p, sizeof(p), &back));
    p[2] = 1; p[6] = 9;
    TEST_ASSERT_FALSE(siot_safr_set_limit_decode(p, sizeof(p), &back));
    p[6] = 0; p[0] = 3;
    TEST_ASSERT_FALSE(siot_safr_set_limit_decode(p, sizeof(p), &back));
    p[0] = SAFR_LIMIT_SCOPE_ZONE;
    TEST_ASSERT_FALSE(siot_safr_set_limit_decode(p, sizeof(p) - 1, &back));

    /* a unit's MAC is taken as it is */
    static const uint8_t mac[6] = { 0xAA, 0xBB, 0xCC, 0x00, 0x00, 0x00 };
    siot_safr_limit_t u = { .scope = SAFR_LIMIT_SCOPE_UNIT, .v = vals(SAFR_LIMIT_F_HUM, 0, 0, 30, 60) };
    memcpy(u.ref, mac, 6);
    siot_safr_limit_put(p, &u);
    TEST_ASSERT_TRUE(siot_safr_set_limit_decode(p, sizeof(p), &back));
    TEST_ASSERT_EQUAL_HEX8_ARRAY(mac, back.ref, 6);

    uint8_t scope, ref[6];
    uint8_t del[7] = { SAFR_LIMIT_SCOPE_UNIT, 0xAA, 0xBB, 0xCC, 0, 0, 0 };
    TEST_ASSERT_TRUE(siot_safr_del_limit_decode(del, sizeof(del), &scope, ref));
    TEST_ASSERT_EQUAL(SAFR_LIMIT_SCOPE_UNIT, scope);
    TEST_ASSERT_FALSE(siot_safr_del_limit_decode(del, 6, &scope, ref));
}

TEST_CASE("limits: LIMIT_TABLE pages of 13", "[safr][limits]")
{
    siot_safr_limit_t ls[14];
    for (int i = 0; i < 14; i++) {
        ls[i].scope = SAFR_LIMIT_SCOPE_ZONE;
        siot_safr_limit_zone_ref(ls[i].ref, (uint16_t)(i + 1));
        ls[i].v = vals(SAFR_LIMIT_F_TEMP, 100, 300, 0, 0);
    }
    uint8_t p[SAFR_MAX_PAYLOAD];
    uint8_t pages = 0;
    size_t n = siot_safr_limit_table_encode(p, 0x0007, ls, 14, 1, &pages);
    TEST_ASSERT_EQUAL(2, pages);
    /* PAGE ‖ PAGE_COUNT ‖ TOTAL u16 ‖ REV u16 ‖ COUNT */
    TEST_ASSERT_EQUAL(1, p[0]);
    TEST_ASSERT_EQUAL(2, p[1]);
    TEST_ASSERT_EQUAL(0, p[2]);
    TEST_ASSERT_EQUAL(14, p[3]);
    TEST_ASSERT_EQUAL(0, p[4]);
    TEST_ASSERT_EQUAL(7, p[5]);
    TEST_ASSERT_EQUAL(13, p[6]);
    TEST_ASSERT_EQUAL(7 + 13 * SAFR_LIMIT_REC_LEN, n);
    TEST_ASSERT_TRUE(n <= SAFR_MAX_PAYLOAD);
    n = siot_safr_limit_table_encode(p, 7, ls, 14, 2, NULL);
    TEST_ASSERT_EQUAL(1, p[6]);
    TEST_ASSERT_EQUAL(7 + SAFR_LIMIT_REC_LEN, n);
    TEST_ASSERT_EQUAL(14, siot_safr_limit_ref_zone(&p[8]));
    TEST_ASSERT_EQUAL(0, siot_safr_limit_table_encode(p, 7, ls, 14, 3, NULL));

    /* empty: one page, TOTAL 0, COUNT 0 */
    n = siot_safr_limit_table_encode(p, 0, ls, 0, 1, &pages);
    TEST_ASSERT_EQUAL(1, pages);
    TEST_ASSERT_EQUAL(7, n);
    TEST_ASSERT_EQUAL(0, p[6]);
}

TEST_CASE("limits: SET_LIMITS ARGS", "[safr][limits]")
{
    const siot_safr_limit_values_t v = vals(SAFR_LIMIT_F_TEMP | SAFR_LIMIT_F_HUM, 180, 280, 20, 70);
    uint8_t a[SAFR_SET_LIMITS_LEN];
    siot_safr_set_limits_encode(a, 0x0203, &v);
    static const uint8_t want[SAFR_SET_LIMITS_LEN] = { 0x02, 0x03, 0x03, 0x00, 0xB4, 0x01, 0x18, 20, 70 };
    TEST_ASSERT_EQUAL_HEX8_ARRAY(want, a, SAFR_SET_LIMITS_LEN);
    uint16_t rev = 0;
    siot_safr_limit_values_t b;
    TEST_ASSERT_TRUE(siot_safr_set_limits_decode(a, sizeof(a), &rev, &b));
    TEST_ASSERT_EQUAL(0x0203, rev);
    TEST_ASSERT_EQUAL(280, b.t_max_x10);
    TEST_ASSERT_FALSE(siot_safr_set_limits_decode(a, sizeof(a) - 1, &rev, &b));
    a[8] = 99; /* humidity max out of range */
    TEST_ASSERT_FALSE(siot_safr_set_limits_decode(a, sizeof(a), &rev, &b));
    /* no limits at all is a valid message */
    const siot_safr_limit_values_t none = vals(0, 0, 0, 0, 0);
    siot_safr_set_limits_encode(a, 1, &none);
    TEST_ASSERT_TRUE(siot_safr_set_limits_decode(a, sizeof(a), &rev, &b));
    TEST_ASSERT_EQUAL(0, b.flags);
}

/* ---- evaluation on the unit (§15.5) ---------------------------------------- */

#define RH 4500 /* 45 % */

static siot_limits_cfg_t cfg(uint8_t flags, int16_t tmin, int16_t tmax, uint8_t hmin, uint8_t hmax)
{
    siot_limits_cfg_t c = { flags, tmin, tmax, hmin, hmax };
    return c;
}

/* n mains samples at one reading; every action seen, OR-ed. */
static uint32_t hold(siot_sensing_limits_t *l, int n, int32_t t, int32_t rh)
{
    uint32_t act = 0;
    for (int i = 0; i < n; i++) act |= siot_sensing_limits_sample(l, false, true, false, t, rh);
    return act;
}

TEST_CASE("limits: temperature high raises on the 10th sample, clears 1.0 C inside", "[sensing][limits]")
{
    siot_sensing_limits_t l;
    siot_sensing_limits_init(&l, false);
    const siot_limits_cfg_t c = cfg(SIOT_LIMIT_F_TEMP, 180, 300, 0, 0);
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_set(&l, &c));

    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 20, 3000, RH));        /* 30.0 is not above 30.0 */
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 9, 3001, RH));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_TEMP_HIGH), hold(&l, 1, 3001, RH));
    TEST_ASSERT_TRUE(siot_sensing_limits_active(&l, SIOT_LIMIT_TEMP_HIGH));
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 30, 3100, RH));        /* nothing more while it lasts */

    /* 29.01 is inside but not by 1.0 C: the warning stays */
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 30, 2901, RH));
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 9, 2900, RH));
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 1, 3001, RH));         /* one hot sample starts the count over */
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 9, 2900, RH));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_TEMP_HIGH), hold(&l, 1, 2900, RH));
    TEST_ASSERT_FALSE(siot_sensing_limits_active(&l, SIOT_LIMIT_TEMP_HIGH));
}

TEST_CASE("limits: low temperature and both humidity limits", "[sensing][limits]")
{
    siot_sensing_limits_t l;
    siot_sensing_limits_init(&l, false);
    const siot_limits_cfg_t c = cfg(SIOT_LIMIT_F_TEMP | SIOT_LIMIT_F_HUM, 180, 300, 20, 70);
    siot_sensing_limits_set(&l, &c);

    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_TEMP_LOW), hold(&l, 10, 1799, RH));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_TEMP_LOW), hold(&l, 10, 1900, RH));

    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_HUM_HIGH), hold(&l, 10, 2500, 7001));
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 10, 2500, 6701));      /* not 3 % inside yet */
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_HUM_HIGH), hold(&l, 10, 2500, 6700));

    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_HUM_LOW), hold(&l, 10, 2500, 1999));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_HUM_LOW), hold(&l, 10, 2500, 2300));
}

TEST_CASE("limits: a pair switched off is never judged", "[sensing][limits]")
{
    siot_sensing_limits_t l;
    siot_sensing_limits_init(&l, false);
    const siot_limits_cfg_t c = cfg(SIOT_LIMIT_F_HUM, 180, 300, 20, 70); /* temperature off */
    siot_sensing_limits_set(&l, &c);
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 30, 5000, RH));
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 30, -500, RH));
    /* no limits at all: nothing ever */
    siot_sensing_limits_init(&l, false);
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 30, 5000, 9900));
}

TEST_CASE("limits: a failed read, a sensor fault or an alarm suspend and restart the counts", "[sensing][limits]")
{
    siot_sensing_limits_t l;
    siot_sensing_limits_init(&l, false);
    const siot_limits_cfg_t c = cfg(SIOT_LIMIT_F_TEMP, 180, 300, 0, 0);
    siot_sensing_limits_set(&l, &c);
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 9, 3500, RH));
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_sample(&l, false, false, false, 0, 0));   /* failed read */
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 9, 3500, RH));
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_sample(&l, false, true, true, 3500, RH)); /* in alarm */
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 9, 3500, RH));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_TEMP_HIGH), hold(&l, 1, 3500, RH));
    /* suspended while active: the warning stays, nothing clears */
    for (int i = 0; i < 30; i++) {
        TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_sample(&l, false, true, true, 2000, RH));
    }
    TEST_ASSERT_TRUE(siot_sensing_limits_active(&l, SIOT_LIMIT_TEMP_HIGH));
}

TEST_CASE("limits: a changed limit ends its warning and is judged again from nothing", "[sensing][limits]")
{
    siot_sensing_limits_t l;
    siot_sensing_limits_init(&l, false);
    siot_limits_cfg_t c = cfg(SIOT_LIMIT_F_TEMP | SIOT_LIMIT_F_HUM, 180, 300, 20, 40);
    siot_sensing_limits_set(&l, &c);
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_TEMP_HIGH) | SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_HUM_HIGH),
                            hold(&l, 10, 3200, 5000));

    /* the same limits again (the board's resend after a boot): nothing moves, not even a count */
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 9, 2800, 5000)); /* 9 of the 10 that clear the temperature */
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_set(&l, &c));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_TEMP_HIGH), hold(&l, 1, 2800, 5000));
    TEST_ASSERT_TRUE(siot_sensing_limits_active(&l, SIOT_LIMIT_HUM_HIGH));

    /* the humidity max moved above the reading, by less than the 3 % margin: the warning ends at once */
    c = cfg(SIOT_LIMIT_F_TEMP | SIOT_LIMIT_F_HUM, 180, 300, 20, 52);
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_HUM_HIGH), siot_sensing_limits_set(&l, &c));
    TEST_ASSERT_FALSE(siot_sensing_limits_active(&l, SIOT_LIMIT_HUM_HIGH));
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 30, 2800, 5000));

    /* the max moved, the reading still above it: ended, then raised again as a new event */
    c = cfg(SIOT_LIMIT_F_TEMP | SIOT_LIMIT_F_HUM, 180, 300, 20, 40);
    siot_sensing_limits_set(&l, &c);
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_HUM_HIGH), hold(&l, 10, 2800, 5000));
    c = cfg(SIOT_LIMIT_F_TEMP | SIOT_LIMIT_F_HUM, 180, 300, 20, 45);
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_HUM_HIGH), siot_sensing_limits_set(&l, &c));
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 9, 2800, 5000));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_HUM_HIGH), hold(&l, 1, 2800, 5000));

    /* only the limit that changed: the minimum and the temperature pair moving leave "umidade alta" alone */
    c = cfg(SIOT_LIMIT_F_TEMP | SIOT_LIMIT_F_HUM, 150, 320, 10, 45);
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_set(&l, &c));
    TEST_ASSERT_TRUE(siot_sensing_limits_active(&l, SIOT_LIMIT_HUM_HIGH));

    /* the minimum moved above the reading: "umidade baixa" after ten readings, "alta" untouched until its max moves */
    c = cfg(SIOT_LIMIT_F_TEMP | SIOT_LIMIT_F_HUM, 150, 320, 60, 70);
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_HUM_HIGH), siot_sensing_limits_set(&l, &c));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_HUM_LOW), hold(&l, 10, 2800, 5000));

    /* switched off while active: ends at once; the numbers of a switched-off pair change nothing */
    c = cfg(SIOT_LIMIT_F_TEMP, 150, 320, 60, 70);
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_HUM_LOW), siot_sensing_limits_set(&l, &c));
    c = cfg(SIOT_LIMIT_F_TEMP, 150, 320, 30, 90);
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_set(&l, &c));
}

TEST_CASE("limits: a battery unit judges two wakes in a row, never the 1 s samples", "[sensing][limits]")
{
    siot_sensing_limits_t l;
    siot_sensing_limits_init(&l, true);
    const siot_limits_cfg_t c = cfg(SIOT_LIMIT_F_TEMP, 180, 300, 0, 0);
    siot_sensing_limits_set(&l, &c);
    TEST_ASSERT_EQUAL_HEX32(0, hold(&l, 30, 3500, RH)); /* 1 s samples: ignored */
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_sample(&l, true, true, false, 3500, RH));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_TEMP_HIGH),
                            siot_sensing_limits_sample(&l, true, true, false, 3500, RH));
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_sample(&l, true, true, false, 2500, RH));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_TEMP_HIGH),
                            siot_sensing_limits_sample(&l, true, true, false, 2500, RH));
}

TEST_CASE("limits: a battery unit's humidity — two wakes, one lost read starts over, a changed limit is judged again",
          "[sensing][limits]")
{
    /* §15.7 */
    siot_sensing_limits_t l;
    siot_sensing_limits_init(&l, true);
    siot_limits_cfg_t c = cfg(SIOT_LIMIT_F_HUM, 0, 0, 30, 60);
    siot_sensing_limits_set(&l, &c);
    /* one wake above, one failed read, one above: the count started over */
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_sample(&l, true, true, false, 2500, 7000));
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_sample(&l, true, false, false, 0, 0));
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_sample(&l, true, true, false, 2500, 7000));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_HUM_HIGH),
                            siot_sensing_limits_sample(&l, true, true, false, 2500, 7000));
    /* the same limits from the mailbox again: nothing */
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_set(&l, &c));
    /* the maximum changed, the reading still above it: ended on that wake, raised again by the next two */
    c = cfg(SIOT_LIMIT_F_HUM, 0, 0, 30, 65);
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_HUM_HIGH), siot_sensing_limits_set(&l, &c));
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_sample(&l, true, true, false, 2500, 7000));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_HUM_HIGH),
                            siot_sensing_limits_sample(&l, true, true, false, 2500, 7000));
    /* the minimum: below it on two wakes */
    c = cfg(SIOT_LIMIT_F_HUM, 0, 0, 75, 90);
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_CLEAR(SIOT_LIMIT_HUM_HIGH), siot_sensing_limits_set(&l, &c));
    TEST_ASSERT_EQUAL_HEX32(0, siot_sensing_limits_sample(&l, true, true, false, 2500, 7000));
    TEST_ASSERT_EQUAL_HEX32(SIOT_LIMIT_ACT_RAISE(SIOT_LIMIT_HUM_LOW),
                            siot_sensing_limits_sample(&l, true, true, false, 2500, 7000));
}
