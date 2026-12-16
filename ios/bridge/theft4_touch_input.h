#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
// Host-endian snapshot. The Xbox bridge performs guest-endian conversion.
typedef struct theft4_touch_pad {
    uint16_t buttons;
    uint8_t left_trigger, right_trigger;
    int16_t lx, ly, rx, ry;
} theft4_touch_pad;

typedef enum theft4_touch_context_mode {
    THEFT4_TOUCH_CTX_ON_FOOT = 0,
    THEFT4_TOUCH_CTX_VEHICLE_AUTO = 1,
    THEFT4_TOUCH_CTX_VEHICLE_BIKE = 2,
    THEFT4_TOUCH_CTX_VEHICLE_BOAT = 3,
    THEFT4_TOUCH_CTX_VEHICLE_HELI = 4,
    THEFT4_TOUCH_CTX_MENU = 5
} theft4_touch_context_mode;

void theft4_touch_store(theft4_touch_pad state);
void theft4_touch_reset(void);
// Merge user-0 physical input with touch; returns a coherent packet number.
uint32_t theft4_touch_merge(theft4_touch_pad *physical);

// Lock-free gameplay context tracking (vehicle type vs on-foot vs frontend menu).
void theft4_touch_notify_vehicle_tick(theft4_touch_context_mode vehicle_mode);
void theft4_touch_notify_world_tick(int frontend_or_menu_active);
theft4_touch_context_mode theft4_touch_get_context(void);
void theft4_touch_reset_context(void);

// Lock-free Xbox 360 vibration -> iOS UIKit haptics bridge.
void theft4_touch_publish_rumble(uint16_t left_motor, uint16_t right_motor);
int theft4_touch_poll_rumble(uint16_t *out_left_motor, uint16_t *out_right_motor);
#ifdef __cplusplus
}
#endif
