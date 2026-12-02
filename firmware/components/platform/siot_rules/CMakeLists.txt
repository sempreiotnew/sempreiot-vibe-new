# siot_rules — the board's cause-and-effect tables (protocol §14, v3.18): the
# rules (at most 32) and the user's actions (at most 16; the built-in actions 1
# and 2 are code, never stored), each with a REV that increments on every
# change, two NVS blobs in namespace "siot_rules" of the ordinary "nvs"
# partition. Layer 1 (platform), board only.
#
#   src/rules_table.c   the tables themselves (insert, delete, order, who uses
#                       a zone or an action, the NVS blob layouts): pure C, no
#                       IDF header — the only file compiled on the linux target,
#                       covered by test/host (test_rules_board.c).
#   src/siot_rules.c    the board's copy: mutex + NVS.
idf_build_get_property(target IDF_TARGET)
if(${target} STREQUAL "linux")
    idf_component_register(SRCS "src/rules_table.c"
                           INCLUDE_DIRS "include"
                           REQUIRES siot_safr)
else()
    idf_component_register(SRCS "src/rules_table.c" "src/siot_rules.c"
                           INCLUDE_DIRS "include"
                           REQUIRES siot_safr
                           PRIV_REQUIRES nvs_flash)
endif()
