# Thin app: app_main() wires components in the boot order of brief §3, then
# hands the wake to siot_leafcore. No logic here.
idf_component_register(SRCS "app_main.c"
                       PRIV_REQUIRES nvs_flash esp_system esp_timer
                                     siot_version siot_evbus siot_safr
                                     siot_board_def siot_identity siot_config
                                     siot_ui_led siot_ui_button siot_leafcore
                                     siot_ota_leaf siot_sensor siot_sensing_leaf)
