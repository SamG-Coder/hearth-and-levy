#include "system.hpp"
#include <cstdint>
#include <format>
#import <Cocoa/Cocoa.h>
#include <mach-o/dyld.h>

namespace battle::platform {
namespace {
NSString* words(std::string_view text) {
  return [[NSString alloc] initWithBytes:text.data() length:text.size() encoding:NSUTF8StringEncoding] ?: @"";
}
}  // namespace

std::filesystem::path installDirectory() {
  static const auto folder = [] {
    uint32_t size = 0;
    _NSGetExecutablePath(nullptr, &size);
    std::string path(size, '\0');
    _NSGetExecutablePath(path.data(), &size);
    return std::filesystem::canonical(path.c_str()).parent_path();
  }();
  return folder;
}
std::filesystem::path userDirectory() {
  @autoreleasepool {
    NSString* folder = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    return folder ? std::filesystem::path(folder.fileSystemRepresentation) / "HearthAndLevy" : std::filesystem::path{};
  }
}
void alert(std::string_view title, std::string_view text) {
  @autoreleasepool {
    // The system shows this one itself, so it also appears when the game has no window.
    CFOptionFlags answer = 0;
    CFUserNotificationDisplayAlert(0, kCFUserNotificationStopAlertLevel, nullptr, nullptr, nullptr, (__bridge CFStringRef)words(title),
                                   (__bridge CFStringRef)words(text), nullptr, nullptr, nullptr, &answer);
  }
}
bool reveal(const std::filesystem::path& folder) {
  @autoreleasepool {
    return [NSWorkspace.sharedWorkspace openURL:[NSURL fileURLWithPath:words(folder.string()) isDirectory:YES]];
  }
}
std::string systemName() {
  @autoreleasepool {
    const NSOperatingSystemVersion version = NSProcessInfo.processInfo.operatingSystemVersion;
    return std::format("macOS {}.{}.{}", version.majorVersion, version.minorVersion, version.patchVersion);
  }
}
}  // namespace battle::platform
