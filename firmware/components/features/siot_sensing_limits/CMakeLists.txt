# siot_sensing_limits — the user's temperature / humidity limits as judged by a
# unit (protocol §15.5): pure C, no IDF header, covered by test/host
# (test_limits.c). Layer 4 (features).
#
# A component of its own because both kinds of unit use it and they share
# nothing else: the mains unit through siot_sensing (1 s samples, siot_netcore),
# the battery unit through siot_sensing_leaf (60 s wakes, siot_leafcore).
idf_component_register(SRCS "src/sensing_limits.c"
                       INCLUDE_DIRS "include")
