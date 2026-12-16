#include <vulkan/vulkan.h>

// Used only when building the pure Direct Metal iOS app without external
// MoltenVK static archives. Direct Metal never invokes VulkanInstance::Create().
extern "C" VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL
vkGetInstanceProcAddr(VkInstance, const char*) {
  return nullptr;
}

extern "C" VKAPI_ATTR void VKAPI_CALL
vkDestroyInstance(VkInstance, const VkAllocationCallbacks*) {}
