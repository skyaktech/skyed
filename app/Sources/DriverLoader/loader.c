#include <CoreFoundation/CoreFoundation.h>

void skyed_start_driver(void);
void skyed_notify_voice_over(CFDictionaryRef);

__attribute__((constructor)) static void load(void) { skyed_start_driver(); }

// Other programs only hear announcements with the Accessibility permission. So this makes macOS call
// `post` instead of the function that sends them.
void NSAccessibilityPostNotificationWithUserInfo(CFTypeRef, CFStringRef, CFDictionaryRef);

static void post(CFTypeRef element, CFStringRef name, CFDictionaryRef info) {
  if (info) skyed_notify_voice_over(info);
  NSAccessibilityPostNotificationWithUserInfo(element, name, info);
}

__attribute__((used, section("__DATA,__interpose"))) static const struct {
  const void *new, *old;
} interpose = {post, NSAccessibilityPostNotificationWithUserInfo};
