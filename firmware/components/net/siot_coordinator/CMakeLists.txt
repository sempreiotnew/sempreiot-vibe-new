# siot_coordinator — board side: root duties, device table, journal,
# INSTALLATION / DEVICE_TABLE, lifecycle commands, HEARTBEAT/TOPOLOGY shim
# (brief §8, installation-lifecycle-v1.md §3). From pocs/board/main/root_duties.c,
# installation_msg.c, board_state.h. Layer 2.
# On the linux host only the pure halves are built (test/host): the
# DEVICE_TABLE encoder (test_devtable.c; declared in src/coord_internal.h) and
# the cause-and-effect engine (src/coord_fx.c, test_rules_engine.c).
idf_build_get_property(target IDF_TARGET)
if(${target} STREQUAL "linux")
    idf_component_register(SRCS "src/coord_devtable.c" "src/coord_fx.c"
                           INCLUDE_DIRS "include" "src"
                           REQUIRES siot_safr siot_devtab siot_rules
                           PRIV_REQUIRES siot_util)
else()
    idf_component_register(SRCS "src/siot_coordinator.c" "src/coord_installation.c" "src/coord_devtable.c"
                                "src/coord_setup.c" "src/coord_admin.c" "src/coord_limits.c" "src/coord_fx.c" "src/coord_rules.c"
                           INCLUDE_DIRS "include"
                           PRIV_REQUIRES esp_timer siot_safr siot_util siot_evbus siot_config siot_identity siot_link
                                         siot_devtab siot_labels siot_limits siot_rules siot_survey siot_provisioning esp_system
                                         siot_board_def siot_version)
endif()
