#include "gta4_init.h"
#include "theft4_touch_input.h"

namespace {

constexpr uint32_t kPadUserIndexOffset = 3412;
constexpr uint32_t kPrimaryUserIndex = 0;

uint32_t ResolvePlayerPad(const PPCContext& parent, uint8_t* base,
                          uint32_t controller) {
  PPCContext nested = parent;
  nested.r3.u32 = controller;
  __imp__sub_823CF688(nested, base);
  return nested.r3.u32;
}

void ObserveVehicleTick(const PPCContext& ctx, uint8_t* base,
                        theft4_touch_context_mode mode) {
  const uint32_t vehicle = ctx.r3.u32;
  const uint32_t controller = ctx.r4.u32;
  if (!vehicle || !controller) return;
  const uint32_t pad = ResolvePlayerPad(ctx, base, controller);
  if (pad && REX_LOAD_U32(pad + kPadUserIndexOffset) == kPrimaryUserIndex) {
    theft4_touch_notify_vehicle_tick(mode);
  }
}

}  // namespace

extern "C" void sub_82643870(PPCContext& ctx, uint8_t* base) {
  ObserveVehicleTick(ctx, base, THEFT4_TOUCH_CTX_VEHICLE_AUTO);
  __imp__sub_82643870(ctx, base);
}

extern "C" void sub_82647DD0(PPCContext& ctx, uint8_t* base) {
  ObserveVehicleTick(ctx, base, THEFT4_TOUCH_CTX_VEHICLE_BIKE);
  __imp__sub_82647DD0(ctx, base);
}

extern "C" void sub_82664450(PPCContext& ctx, uint8_t* base) {
  ObserveVehicleTick(ctx, base, THEFT4_TOUCH_CTX_VEHICLE_BOAT);
  __imp__sub_82664450(ctx, base);
}

extern "C" void sub_822ABEE0(PPCContext& ctx, uint8_t* base) {
  ObserveVehicleTick(ctx, base, THEFT4_TOUCH_CTX_VEHICLE_HELI);
  __imp__sub_822ABEE0(ctx, base);
}
