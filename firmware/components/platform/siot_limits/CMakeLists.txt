# siot_limits — the board's sensor-limit table (protocol §15, v3.17): one entry
# per zone (the default of its units) and one per unit (an override), a REV
# that increments on every change, one NVS blob in namespace "siot_limits" of
# the ordinary "nvs" partition. Layer 1 (platform), board only.
#
#   src/limits_table.c   the table itself (insert, delete, the effective
#                        lookup, the NVS blob layout): pure C, no IDF header —
#                        the only file compiled on the linux target, covered by
#                        test/host (test_limits_board.c).
#   src/siot_limits.c    the board's copy: mutex + NVS.
idf_build_get_property(target IDF_TARGET)
if(${target} STREQUAL "linux")
    idf_component_register(SRCS "src/limits_table.c"
                           INCLUDE_DIRS "include"
                           REQUIRES siot_safr)
else()
    idf_component_register(SRCS "src/limits_table.c" "src/siot_limits.c"
                           INCLUDE_DIRS "include"
                           REQUIRES siot_safr
                           PRIV_REQUIRES nvs_flash)
endif()
