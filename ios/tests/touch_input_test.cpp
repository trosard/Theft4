#include "theft4_touch_input.h"
#include <cassert>
#include <cstdio>

int main() {
    theft4_touch_reset();
    theft4_touch_pad pad{};
    auto initial = theft4_touch_merge(&pad);
    assert(pad.buttons == 0 && pad.lx == 0);
    theft4_touch_store({0x1000, 255, 0, 30000, 0, 0, -32767});
    pad = {0x2000, 0, 128, 0, 2000, 32000, 0};
    auto pressed = theft4_touch_merge(&pad);
    assert(pressed != initial && pad.buttons == 0x3000);
    assert(pad.left_trigger == 255 && pad.right_trigger == 128);
    assert(pad.lx == 30000 && pad.ly == 0 && pad.rx == 0 && pad.ry == -32767);
    pad = {0x2000, 0, 128, 0, 2000, 32000, 0};
    assert(theft4_touch_merge(&pad) == pressed);
    theft4_touch_reset(); // Hide/background/cancel must not release physical input.
    pad = {0x2000, 0, 128, 0, 2000, 32000, 0};
    auto released = theft4_touch_merge(&pad);
    assert(released != pressed && pad.buttons == 0x2000 && pad.left_trigger == 0);
    assert(pad.lx == 0 && pad.ly == 2000 && pad.rx == 32000 && pad.ry == 0);
    theft4_touch_store({0, 0, 0, 32767, 32767, 0, 0});
    pad = {0, 0, 0, -32768, -32768, 0, 0}; // squared magnitude cannot overflow.
    theft4_touch_merge(&pad);
    assert(pad.lx == -32768 && pad.ly == -32768);
    theft4_touch_reset();
    pad = {};
    theft4_touch_merge(&pad);
    assert(pad.buttons == 0 && pad.lx == 0 && pad.ry == 0);

    // Analog pedal mid-range trigger merging
    theft4_touch_store({0, 96, 175, -16000, 0, 0, 0});
    pad = {0, 40, 200, 0, 0, 0, 0};
    theft4_touch_merge(&pad);
    assert(pad.left_trigger == 96 && pad.right_trigger == 200 && pad.lx == -16000);
    theft4_touch_reset();

    // Context detection & 18-tick vehicle hysteresis + menu override
    theft4_touch_reset_context();
    assert(theft4_touch_get_context() == THEFT4_TOUCH_CTX_ON_FOOT);
    theft4_touch_notify_vehicle_tick(THEFT4_TOUCH_CTX_VEHICLE_AUTO);
    assert(theft4_touch_get_context() == THEFT4_TOUCH_CTX_VEHICLE_AUTO);
    for (int i = 0; i < 10; ++i) {
        theft4_touch_notify_world_tick(0);
    }
    assert(theft4_touch_get_context() == THEFT4_TOUCH_CTX_VEHICLE_AUTO);
    theft4_touch_notify_world_tick(1); // Menu opens -> switches to Menu immediately
    assert(theft4_touch_get_context() == THEFT4_TOUCH_CTX_MENU);
    theft4_touch_notify_world_tick(0); // Menu closes -> resumes vehicle within hysteresis
    assert(theft4_touch_get_context() == THEFT4_TOUCH_CTX_VEHICLE_AUTO);
    for (int i = 0; i < 20; ++i) {
        theft4_touch_notify_world_tick(0);
    }
    assert(theft4_touch_get_context() == THEFT4_TOUCH_CTX_ON_FOOT);
    theft4_touch_notify_vehicle_tick(THEFT4_TOUCH_CTX_VEHICLE_HELI);
    assert(theft4_touch_get_context() == THEFT4_TOUCH_CTX_VEHICLE_HELI);
    theft4_touch_notify_vehicle_tick(THEFT4_TOUCH_CTX_VEHICLE_BOAT);
    assert(theft4_touch_get_context() == THEFT4_TOUCH_CTX_VEHICLE_BOAT);

    // Rumble haptics bridge
    uint16_t left_m = 0, right_m = 0;
    assert(theft4_touch_poll_rumble(&left_m, &right_m) == 0);
    theft4_touch_publish_rumble(42000, 18000);
    assert(theft4_touch_poll_rumble(&left_m, &right_m) == 1);
    assert(left_m == 42000 && right_m == 18000);
    theft4_touch_publish_rumble(0, 0);
    assert(theft4_touch_poll_rumble(&left_m, &right_m) == 1); // zero transition reported once
    assert(left_m == 0 && right_m == 0);
    assert(theft4_touch_poll_rumble(&left_m, &right_m) == 0);

    puts("touch input merge/release/packet/context/rumble tests passed");
}
