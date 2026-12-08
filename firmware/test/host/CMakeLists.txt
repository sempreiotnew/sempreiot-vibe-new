# test/host — Unity tests for components/core on the ESP-IDF linux target.
#   idf.py --preview set-target linux && idf.py build && ./build/host_tests.elf
# MINIMAL_BUILD keeps the build to main + what it requires (unity, core, mbedtls).
cmake_minimum_required(VERSION 3.16)

list(APPEND EXTRA_COMPONENT_DIRS "${CMAKE_CURRENT_LIST_DIR}/../../components/core"
                                 "${CMAKE_CURRENT_LIST_DIR}/../../components/net"   # siot_provisioning: crypto only on linux
                                 "${CMAKE_CURRENT_LIST_DIR}/../../components/features/siot_sensing"   # the one feature with a pure-C half (the rules)
                                 "${CMAKE_CURRENT_LIST_DIR}/../../components/features/siot_sensing_limits"   # the user's limits as a unit judges them: pure C
                                 "${CMAKE_CURRENT_LIST_DIR}/../../components/platform/siot_limits"    # the board's limit table: pure-C half
                                 "${CMAKE_CURRENT_LIST_DIR}/../../components/platform/siot_rules"     # the board's rule and action tables: pure-C half
                                 "${CMAKE_CURRENT_LIST_DIR}/../../components/features/siot_siren"     # the sounder's state machine: pure-C half
                                 "${CMAKE_CURRENT_LIST_DIR}/../../components/platform/siot_devtab"    # header only (DEVICE_TABLE encoder)
                                 "${CMAKE_CURRENT_LIST_DIR}/../../components/platform/siot_config")   # header only

include($ENV{IDF_PATH}/tools/cmake/project.cmake)
idf_build_set_property(MINIMAL_BUILD ON)

# Apple clang >= 17 promotes -Wuninitialized-const-pointer to an error under
# IDF's -Werror inside IDF's OWN mbedtls/library/x509_crt.c (X.509 parsing is
# hardwired on in esp_config.h, so it cannot be excluded). Keep it a warning on
# macOS hosts; GCC on Linux CI ignores the unknown -Wno-error= spelling.
if(APPLE)
    idf_build_set_property(COMPILE_OPTIONS "-Wno-error=uninitialized-const-pointer" APPEND)
endif()
project(host_tests)
