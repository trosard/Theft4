#include "theft4_touch_input.h"
#include <algorithm>
#include <atomic>
#include <mutex>

namespace {
std::mutex mutex;
theft4_touch_pad touch{}, previous{};
uint32_t packet = 0;

// Wait ~18 world physics ticks (~0.6s at 30 Hz) before leaving vehicle HUD
// so brief frame transitions or cutscenes do not flicker the layout.
constexpr uint64_t kVehicleHysteresisTicks = 18;
std::atomic<uint64_t> g_world_tick{0};
std::atomic<uint64_t> g_last_vehicle_tick{0};
std::atomic<int> g_last_vehicle_kind{THEFT4_TOUCH_CTX_VEHICLE_AUTO};
std::atomic<int> g_menu_active{0};

std::atomic<uint32_t> g_rumble_packed{0};
std::atomic<uint32_t> g_rumble_last_polled{0};

bool Equal(theft4_touch_pad a, theft4_touch_pad b) {
    return a.buttons == b.buttons && a.left_trigger == b.left_trigger &&
        a.right_trigger == b.right_trigger && a.lx == b.lx && a.ly == b.ly &&
        a.rx == b.rx && a.ry == b.ry;
}
void MergeStick(int16_t tx, int16_t ty, int16_t &px, int16_t &py) {
    // Choose a whole stick vector, never synthesize a diagonal from two devices.
    const auto magnitude = [](int16_t x, int16_t y) {
        return int64_t(x) * x + int64_t(y) * y;
    };
    if (magnitude(tx, ty) > magnitude(px, py)) { px = tx; py = ty; }
}
}
void theft4_touch_store(theft4_touch_pad state) {
    std::lock_guard lock(mutex);
    touch = state;
}
void theft4_touch_reset(void) { theft4_touch_store({}); }
uint32_t theft4_touch_merge(theft4_touch_pad *physical) {
    std::lock_guard lock(mutex);
    physical->buttons |= touch.buttons;
    physical->left_trigger = std::max(physical->left_trigger, touch.left_trigger);
    physical->right_trigger = std::max(physical->right_trigger, touch.right_trigger);
    MergeStick(touch.lx, touch.ly, physical->lx, physical->ly);
    MergeStick(touch.rx, touch.ry, physical->rx, physical->ry);
    if (!Equal(*physical, previous)) { ++packet; previous = *physical; }
    return packet;
}

void theft4_touch_notify_vehicle_tick(theft4_touch_context_mode vehicle_mode) {
    if (vehicle_mode < THEFT4_TOUCH_CTX_VEHICLE_AUTO ||
        vehicle_mode > THEFT4_TOUCH_CTX_VEHICLE_HELI) {
        vehicle_mode = THEFT4_TOUCH_CTX_VEHICLE_AUTO;
    }
    g_last_vehicle_kind.store(static_cast<int>(vehicle_mode), std::memory_order_relaxed);
    const uint64_t world = g_world_tick.load(std::memory_order_relaxed);
    g_last_vehicle_tick.store(world + 1, std::memory_order_release);
}

void theft4_touch_notify_world_tick(int frontend_or_menu_active) {
    if (!frontend_or_menu_active) {
        g_world_tick.fetch_add(1, std::memory_order_relaxed);
    }
    g_menu_active.store(frontend_or_menu_active ? 1 : 0, std::memory_order_release);
}

theft4_touch_context_mode theft4_touch_get_context(void) {
    if (g_menu_active.load(std::memory_order_acquire) != 0) {
        return THEFT4_TOUCH_CTX_MENU;
    }
    const uint64_t last_vehicle = g_last_vehicle_tick.load(std::memory_order_acquire);
    if (last_vehicle > 0) {
        const uint64_t world = g_world_tick.load(std::memory_order_relaxed);
        if (world <= last_vehicle || (world - last_vehicle) <= kVehicleHysteresisTicks) {
            return static_cast<theft4_touch_context_mode>(
                g_last_vehicle_kind.load(std::memory_order_relaxed));
        }
    }
    return THEFT4_TOUCH_CTX_ON_FOOT;
}

void theft4_touch_reset_context(void) {
    g_world_tick.store(0, std::memory_order_relaxed);
    g_last_vehicle_tick.store(0, std::memory_order_release);
    g_last_vehicle_kind.store(THEFT4_TOUCH_CTX_VEHICLE_AUTO, std::memory_order_relaxed);
    g_menu_active.store(0, std::memory_order_release);
    g_rumble_packed.store(0, std::memory_order_release);
    g_rumble_last_polled.store(0, std::memory_order_relaxed);
}

void theft4_touch_publish_rumble(uint16_t left_motor, uint16_t right_motor) {
    const uint32_t packed = (uint32_t(left_motor) << 16) | uint32_t(right_motor);
    g_rumble_packed.store(packed, std::memory_order_release);
}

int theft4_touch_poll_rumble(uint16_t *out_left_motor, uint16_t *out_right_motor) {
    const uint32_t packed = g_rumble_packed.load(std::memory_order_acquire);
    const uint32_t prev = g_rumble_last_polled.exchange(packed, std::memory_order_relaxed);
    if (out_left_motor) {
        *out_left_motor = static_cast<uint16_t>(packed >> 16);
    }
    if (out_right_motor) {
        *out_right_motor = static_cast<uint16_t>(packed & 0xFFFFu);
    }
    return (packed != 0 || packed != prev) ? 1 : 0;
}
