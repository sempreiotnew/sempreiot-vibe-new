/* Private: what a temperature / humidity backend gives siot_sensor.c. */
#pragma once

#include "siot_sensor.h"

esp_err_t hdc2080_init(void);          /* ESP_ERR_NOT_FOUND: this model has no sensor bus */
bool      hdc2080_present(void);
bool      hdc2080_read(siot_sensor_env_t *out);
esp_err_t hdc2080_arm(uint8_t th_code);
uint8_t   hdc2080_int_status(void);
int       hdc2080_int_pin(void);
void      hdc2080_use_drdy_wake(void);
void      hdc2080_dtr_get(siot_sensor_dtr_t *out);
esp_err_t hdc2080_dtr_release(uint8_t *status, int *level, int *mv);
void      hdc2080_dtr_sample(int *level, int *mv);
bool      hdc2080_dtr_config_ok(void);
esp_err_t hdc2080_dtr_hold_high(bool on);
void      hdc2080_dtr_trace_start(void);
void      hdc2080_dtr_trace_report(void);
