# siot_siren — the sounder on a unit (protocol §14.13, v3.18): SOUND, SILENCE
# and RESET, what replaces what, the timed stop, the three patterns on the
# product's `sounder` pin, and its state in the HEARTBEAT (OUT_STATE bits 4–6).
# Layer 4 (features), node image; active only on a siren product.
#
#   src/siren_logic.c   the state machine and the patterns: pure C, no IDF
#                       header — the only file compiled on the linux target,
#                       covered by test/host (test_siren.c).
#   src/siot_siren.c    the unit's side: siot_netcore's sounder hook, the pin,
#                       the 50 ms timer.
set(srcs "src/siren_logic.c")
set(priv "")
if(NOT "${IDF_TARGET}" STREQUAL "linux")
    list(APPEND srcs "src/siot_siren.c")
    set(priv esp_timer siot_netcore siot_safr siot_board_def siot_hal_gpio siot_evbus)
endif()
idf_component_register(SRCS ${srcs}
                       INCLUDE_DIRS "include"
                       PRIV_REQUIRES ${priv})
