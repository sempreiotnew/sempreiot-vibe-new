# siot_sensing_leaf — the battery unit's side of the user's limits (protocol
# §15.5 / §15.7): it states its sensors in NAME_ANNOUNCE, takes SET_LIMITS from
# its parent's mailbox, judges one reading at each 60 s wake and raises the
# limit events through the unit's outbox. Layer 4 (features). Leaf image only.
#
# Plugged into siot_leafcore through siot_leafcore_set_sensing, the way
# siot_ota_leaf plugs into siot_leafcore_set_ota. The judging itself is
# siot_sensing_limits (pure C, host-tested).
idf_component_register(SRCS "src/siot_sensing_leaf.c"
                       INCLUDE_DIRS "include"
                       PRIV_REQUIRES nvs_flash siot_leafcore siot_sensing_limits siot_sensor siot_safr)
