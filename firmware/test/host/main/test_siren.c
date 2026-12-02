/* The sounder on the unit (protocol §14.13, v3.18): what a SOUND replaces and
 * what it does not, the timed stop, SILENCE / RESET, and the three patterns. */
#include "unity.h"

#include "siot_siren_logic.h"

TEST_CASE("siren: starts silent; SOUND starts, replaces, stops", "[siren]")
{
    siot_siren_t s;
    siot_siren_reset(&s);
    TEST_ASSERT_EQUAL(SIOT_SIREN_OFF, s.mode);
    TEST_ASSERT_FALSE(siot_siren_pin(&s, 0));
    TEST_ASSERT_FALSE(siot_siren_stop(&s)); /* SILENCE while silent: nothing changes */
    TEST_ASSERT_EQUAL(SIOT_SIREN_KEPT, siot_siren_sound(&s, SIOT_SIREN_OFF, 0, 0));

    TEST_ASSERT_EQUAL(SIOT_SIREN_CHANGED, siot_siren_sound(&s, SIOT_SIREN_ALERT, 0, 1000));
    TEST_ASSERT_EQUAL(SIOT_SIREN_ALERT, s.mode);
    /* another mode replaces it; the same mode again changes nothing that is reported */
    TEST_ASSERT_EQUAL(SIOT_SIREN_CHANGED, siot_siren_sound(&s, SIOT_SIREN_CHIRP, 5, 2000));
    TEST_ASSERT_EQUAL(SIOT_SIREN_CHIRP, s.mode);
    TEST_ASSERT_EQUAL(SIOT_SIREN_KEPT, siot_siren_sound(&s, SIOT_SIREN_CHIRP, 5, 3000));
    TEST_ASSERT_EQUAL(SIOT_SIREN_CHANGED, siot_siren_sound(&s, SIOT_SIREN_EVACUATE, 30, 4000)); /* a timed evacuation */
    TEST_ASSERT_EQUAL(SIOT_SIREN_CHANGED, siot_siren_sound(&s, SIOT_SIREN_ALERT, 0, 5000)); /* … is replaced like any other */
    TEST_ASSERT_EQUAL(SIOT_SIREN_ALERT, s.mode);
    /* SOUND {0, …} stops it */
    TEST_ASSERT_EQUAL(SIOT_SIREN_CHANGED, siot_siren_sound(&s, SIOT_SIREN_OFF, 77, 6000));
    TEST_ASSERT_EQUAL(SIOT_SIREN_OFF, s.mode);
    /* a mode that does not exist */
    TEST_ASSERT_EQUAL(SIOT_SIREN_BAD, siot_siren_sound(&s, 4, 0, 7000));
    TEST_ASSERT_EQUAL(SIOT_SIREN_OFF, s.mode);
}

TEST_CASE("siren: an evacuation until the rearme ignores every other mode, and only a stop ends it", "[siren]")
{
    siot_siren_t s;
    siot_siren_reset(&s);
    TEST_ASSERT_EQUAL(SIOT_SIREN_CHANGED, siot_siren_sound(&s, SIOT_SIREN_EVACUATE, 0, 0));
    /* accepted (ACK OK) and ignored */
    TEST_ASSERT_EQUAL(SIOT_SIREN_KEPT, siot_siren_sound(&s, SIOT_SIREN_ALERT, 0, 100));
    TEST_ASSERT_EQUAL(SIOT_SIREN_KEPT, siot_siren_sound(&s, SIOT_SIREN_ALERT, 120, 200));
    TEST_ASSERT_EQUAL(SIOT_SIREN_KEPT, siot_siren_sound(&s, SIOT_SIREN_CHIRP, 5, 300));
    TEST_ASSERT_EQUAL(SIOT_SIREN_EVACUATE, s.mode);
    TEST_ASSERT_EQUAL(0, s.timed);
    TEST_ASSERT_EQUAL(0, s.start_ms); /* the pattern was not restarted either */
    TEST_ASSERT_FALSE(siot_siren_tick(&s, 10 * 3600 * 1000)); /* hours later: still evacuating */
    TEST_ASSERT_EQUAL(SIOT_SIREN_EVACUATE, s.mode);
    /* SOUND {0} stops an evacuation too: the board is the one that never sends it */
    TEST_ASSERT_EQUAL(SIOT_SIREN_CHANGED, siot_siren_sound(&s, SIOT_SIREN_OFF, 0, 400));
    TEST_ASSERT_EQUAL(SIOT_SIREN_OFF, s.mode);
    /* SILENCE / RESET stop it */
    siot_siren_sound(&s, SIOT_SIREN_EVACUATE, 0, 500);
    TEST_ASSERT_TRUE(siot_siren_stop(&s));
    TEST_ASSERT_EQUAL(SIOT_SIREN_OFF, s.mode);
    /* silenced, it sounds again on a new SOUND */
    TEST_ASSERT_EQUAL(SIOT_SIREN_CHANGED, siot_siren_sound(&s, SIOT_SIREN_EVACUATE, 0, 600));
}

TEST_CASE("siren: a timed sound stops by itself; a lease renewed in time never stops", "[siren]")
{
    siot_siren_t s;
    siot_siren_reset(&s);
    siot_siren_sound(&s, SIOT_SIREN_ALERT, 120, 0);
    TEST_ASSERT_FALSE(siot_siren_tick(&s, 119999));
    TEST_ASSERT_EQUAL(SIOT_SIREN_ALERT, s.mode);
    /* the board's renewal at 60 s: the same mode again, a new 120 s */
    TEST_ASSERT_EQUAL(SIOT_SIREN_KEPT, siot_siren_sound(&s, SIOT_SIREN_ALERT, 120, 60000));
    TEST_ASSERT_FALSE(siot_siren_tick(&s, 120000));
    TEST_ASSERT_FALSE(siot_siren_tick(&s, 179999));
    /* no renewal (the board died, or the stop was lost): it ends by itself */
    TEST_ASSERT_TRUE(siot_siren_tick(&s, 180000));
    TEST_ASSERT_EQUAL(SIOT_SIREN_OFF, s.mode);
    TEST_ASSERT_FALSE(siot_siren_tick(&s, 180050)); /* reported once */
    TEST_ASSERT_FALSE(siot_siren_pin(&s, 180050));
}

TEST_CASE("siren: the patterns on the pin", "[siren]")
{
    siot_siren_t s;
    siot_siren_reset(&s);
    /* evacuate — temporal-3: 0.5 s on, 0.5 s off, three pulses, then 1.5 s off; a 4 s cycle */
    siot_siren_sound(&s, SIOT_SIREN_EVACUATE, 0, 10000);
    static const struct { int at; bool on; } t3[] = {
        { 0, true }, { 499, true }, { 500, false }, { 999, false }, { 1000, true }, { 1499, true }, { 1500, false },
        { 2000, true }, { 2499, true }, { 2500, false }, { 3000, false }, { 3999, false }, { 4000, true }, { 4500, false },
        { 5000, true }, { 6000, true }, { 6500, false }, { 7999, false }, { 8000, true },
    };
    for (unsigned i = 0; i < sizeof(t3) / sizeof(t3[0]); i++) {
        TEST_ASSERT_EQUAL_MESSAGE(t3[i].on, siot_siren_pin(&s, 10000 + t3[i].at), "temporal-3");
    }
    TEST_ASSERT_EQUAL(4000, SIOT_SIREN_T3_CYCLE_MS);
    /* alert: on */
    siot_siren_stop(&s);
    siot_siren_sound(&s, SIOT_SIREN_ALERT, 0, 0);
    TEST_ASSERT_TRUE(siot_siren_pin(&s, 0));
    TEST_ASSERT_TRUE(siot_siren_pin(&s, 123456));
    /* chirp: 0.1 s on every 2 s */
    siot_siren_sound(&s, SIOT_SIREN_CHIRP, 0, 1000);
    TEST_ASSERT_TRUE(siot_siren_pin(&s, 1000));
    TEST_ASSERT_TRUE(siot_siren_pin(&s, 1099));
    TEST_ASSERT_FALSE(siot_siren_pin(&s, 1100));
    TEST_ASSERT_FALSE(siot_siren_pin(&s, 2999));
    TEST_ASSERT_TRUE(siot_siren_pin(&s, 3000));
    TEST_ASSERT_FALSE(siot_siren_pin(&s, 3100));
}
