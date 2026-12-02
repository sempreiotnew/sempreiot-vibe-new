/* siot_siren_logic — what a unit's sounder is doing, as pure logic (protocol
 * §14.13, v3.18): what a SOUND replaces and what it does not, the timed stop,
 * and the level of the output pin at any instant of a pattern.
 *
 * No hardware, no RTOS, no IDF header: the caller gives the time. RAM state
 * only — a restart starts silent. Modes are the SOUND MODEs of protocol §7.6
 * (0 off · 1 evacuate · 2 alert · 3 chirp). */
#pragma once

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SIOT_SIREN_OFF      0
#define SIOT_SIREN_EVACUATE 1
#define SIOT_SIREN_ALERT    2
#define SIOT_SIREN_CHIRP    3

/* Patterns, the pin active high. Evacuate is temporal-3 (NFPA 72 / ISO 8201):
 * three 0.5 s pulses 0.5 s apart, then 1.5 s off — a 4 s cycle. */
#define SIOT_SIREN_T3_ON_MS      500
#define SIOT_SIREN_T3_OFF_MS     500
#define SIOT_SIREN_T3_PAUSE_MS   1500
#define SIOT_SIREN_T3_CYCLE_MS   (3 * SIOT_SIREN_T3_ON_MS + 2 * SIOT_SIREN_T3_OFF_MS + SIOT_SIREN_T3_PAUSE_MS)
#define SIOT_SIREN_CHIRP_ON_MS   100
#define SIOT_SIREN_CHIRP_EVERY_MS 2000

typedef struct {
    uint8_t mode;      /* what it plays now */
    uint8_t timed;     /* 1 = until stop_ms; 0 = until told to stop */
    int64_t start_ms;  /* when the pattern began */
    int64_t stop_ms;
} siot_siren_t;

/* Silent. */
void siot_siren_reset(siot_siren_t *s);

typedef enum {
    SIOT_SIREN_KEPT = 0,  /* accepted; the mode playing is the one that was (ignored, or the same mode again) */
    SIOT_SIREN_CHANGED,   /* accepted; the mode playing changed (started, changed or stopped) */
    SIOT_SIREN_BAD,       /* a mode that does not exist: refused */
} siot_siren_res_t;

/* SOUND {mode, duration_s}: `duration_s` 0 = until told to stop. While it plays
 * evacuate until told to stop, another mode that is not "off" is accepted and
 * ignored; anything else replaces what was playing — "off" stops it, an
 * evacuation too. */
siot_siren_res_t siot_siren_sound(siot_siren_t *s, uint8_t mode, uint16_t duration_s, int64_t now_ms);

/* SILENCE / RESET. true when it was playing. */
bool siot_siren_stop(siot_siren_t *s);

/* Call often: true when a timed sound just ran out (it is silent now). */
bool siot_siren_tick(siot_siren_t *s, int64_t now_ms);

/* The output pin now: true = on. */
bool siot_siren_pin(const siot_siren_t *s, int64_t now_ms);

#ifdef __cplusplus
}
#endif
