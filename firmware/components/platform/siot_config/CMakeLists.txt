# siot_config — runtime NVS namespace "siot_inst": the installation code,
# name/zone, enrolled list, boot_ctr, dev_seq. Layer 1.
# On the linux host only the header is exported (the name / zone lengths and
# the types siot_devtab's entry uses, test/host).
idf_build_get_property(target IDF_TARGET)
if(${target} STREQUAL "linux")
    idf_component_register(INCLUDE_DIRS "include")
else()
    idf_component_register(SRCS "src/siot_config.c"
                           INCLUDE_DIRS "include"
                           PRIV_REQUIRES nvs_flash)
endif()
