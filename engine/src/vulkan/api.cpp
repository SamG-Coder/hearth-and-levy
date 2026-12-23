#include "vulkan/api.hpp"

#ifndef _WIN32
#include <dlfcn.h>
#endif
#ifdef __APPLE__
#include <cstdlib>
#include <string>
#endif

#include "base/error.hpp"

namespace iso::vk {

#ifdef __APPLE__
// macOS has no Vulkan of its own. MoltenVK translates it to Metal, alone or behind the loader of the SDK, which
// also knows the validation layer. A copy beside this library comes before one that is installed.
static void* openDriver() {
  const char* sdk = std::getenv("VULKAN_SDK");
  const std::string chosen = sdk && *sdk ? std::string(sdk) + "/lib/libvulkan.1.dylib" : "";
  for (const char* path : {chosen.c_str(), "@loader_path/libMoltenVK.dylib", "/usr/local/lib/libvulkan.1.dylib",
                           "/opt/homebrew/lib/libvulkan.1.dylib", "/opt/homebrew/lib/libMoltenVK.dylib"})
    if (void* const driver = *path ? dlopen(path, RTLD_NOW | RTLD_LOCAL) : nullptr) return driver;
  return nullptr;
}
#endif

void loadGlobal() {
  if (vkGetInstanceProcAddr) return;
#ifdef _WIN32
  const HMODULE driver = LoadLibraryExA("vulkan-1.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (!driver) fail(ISO_ERROR_DEVICE, "This computer has no Vulkan driver (vulkan-1.dll is missing)");
  void* const entry = reinterpret_cast<void*>(GetProcAddress(driver, "vkGetInstanceProcAddr"));
#elif defined(__APPLE__)
  void* const driver = openDriver();
  if (!driver) fail(ISO_ERROR_DEVICE, "This computer has no Vulkan driver (libMoltenVK.dylib is missing)");
  void* const entry = dlsym(driver, "vkGetInstanceProcAddr");
#else
  void* const driver = dlopen("libvulkan.so.1", RTLD_NOW | RTLD_LOCAL);
  if (!driver) fail(ISO_ERROR_DEVICE, "This computer has no Vulkan loader (libvulkan.so.1 is missing)");
  void* const entry = dlsym(driver, "vkGetInstanceProcAddr");
#endif
  vkGetInstanceProcAddr = reinterpret_cast<PFN_vkGetInstanceProcAddr>(entry);
#define LOAD(name) name = reinterpret_cast<PFN_##name>(vkGetInstanceProcAddr(nullptr, #name));
  ISO_VK_GLOBAL(LOAD)
#undef LOAD
}

void loadInstance(VkInstance instance) {
#define LOAD(name) name = reinterpret_cast<PFN_##name>(vkGetInstanceProcAddr(instance, #name));
#define LOAD_NEEDED(name) LOAD(name) if (!name) fail(ISO_ERROR_DEVICE, "The Vulkan driver lacks {}", #name);
  ISO_VK_INSTANCE(LOAD_NEEDED)
  ISO_VK_INSTANCE_OPTIONAL(LOAD)
  ISO_VK_PLATFORM(LOAD)
#undef LOAD_NEEDED
#undef LOAD
}

void loadDevice(VkDevice device) {
#define LOAD(name) name = reinterpret_cast<PFN_##name>(vkGetDeviceProcAddr(device, #name));
#define LOAD_NEEDED(name) LOAD(name) if (!name) fail(ISO_ERROR_DEVICE, "The Vulkan driver lacks {}", #name);
  ISO_VK_DEVICE(LOAD_NEEDED)
  ISO_VK_DEVICE_OPTIONAL(LOAD)
#undef LOAD_NEEDED
#undef LOAD
}

}  // namespace iso::vk
