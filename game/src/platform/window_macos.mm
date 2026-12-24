#include "window.hpp"
#include "system.hpp"
#include <algorithm>
#include <array>
#include <cmath>
#include <fstream>
#include <utility>
#import <Cocoa/Cocoa.h>
#import <QuartzCore/CAMetalLayer.h>

@class HLView, HLKeeper;

namespace battle {
std::vector<Input> events;
bool open = true;

namespace {
constexpr CGFloat smallest[]{640, 360};
constexpr NSInteger crestSide = 256;
// Pixels per point. Light rays walk through voxels in software on a Mac, which is too slow for each pixel of
// a Retina display. Everything below follows the scale of the layer, so another number works as well.
constexpr CGFloat density = 1;

int keyFor(unichar letter) {
  if (letter >= 'a' && letter <= 'z')
    return letter - 'a' + 'A';
  if ((letter >= 'A' && letter <= 'Z') || (letter >= '0' && letter <= '9'))
    return letter;
  switch (letter) {
    case ';': return Key::Semicolon;
    case '=': case '+': return Key::Plus;
    case ',': return Key::Comma;
    case '-': return Key::Minus;
    case '.': return Key::Period;
    case '/': return Key::Slash;
    case '`': return Key::Grave;
    case '[': return Key::LeftBracket;
    case '\\': return Key::Backslash;
    case ']': return Key::RightBracket;
    case '\'': return Key::Quote;
    default: return 0;
  }
}
// Every Mac keyboard numbers its keys by their place, so these hold for all layouts.
int keyWithoutLetter(unsigned short code) {
  switch (code) {
    case 0x33: return Key::Backspace;
    case 0x30: return Key::Tab;
    case 0x24: case 0x4c: return Key::Enter;
    case 0x35: return Key::Escape;
    case 0x31: return Key::Space;
    case 0x74: return Key::PageUp;
    case 0x79: return Key::PageDown;
    case 0x77: return Key::End;
    case 0x73: return Key::Home;
    case 0x7b: return Key::Left;
    case 0x7e: return Key::Up;
    case 0x7c: return Key::Right;
    case 0x7d: return Key::Down;
    case 0x72: return Key::Insert;
    case 0x75: return Key::Delete;
    case 0x52: return Key::Pad0;
    case 0x53: return Key::Pad0 + 1;
    case 0x54: return Key::Pad0 + 2;
    case 0x55: return Key::Pad0 + 3;
    case 0x56: return Key::Pad0 + 4;
    case 0x57: return Key::Pad0 + 5;
    case 0x58: return Key::Pad0 + 6;
    case 0x59: return Key::Pad0 + 7;
    case 0x5b: return Key::Pad0 + 8;
    case 0x5c: return Key::Pad0 + 9;
    case 0x45: return Key::PadAdd;
    case 0x4e: return Key::PadSubtract;
    case 0x7a: return Key::F1;
    case 0x78: return Key::F2;
    case 0x63: return Key::F3;
    case 0x76: return Key::F4;
    case 0x60: return Key::F5;
    case 0x61: return Key::F6;
    case 0x62: return Key::F7;
    case 0x64: return Key::F8;
    case 0x65: return Key::F9;
    case 0x6d: return Key::F10;
    case 0x67: return Key::F11;
    case 0x6f: return Key::F12;
    default: return 0;
  }
}
// Letters and signs follow the chosen layout. Digits go by their place, because some layouts need Shift for
// them, and so do the keys of a layout without Latin letters.
int keyOf(NSEvent* event) {
  constexpr std::string_view places = "ASDFHGZXCV BQWERYT123465=97-80]OU[IP LJ'K;\\,/NM.  `";
  const unsigned short code = event.keyCode;
  if (const int key = keyWithoutLetter(code))
    return key;
  const int place = code < places.size() ? keyFor(static_cast<unsigned char>(places[code])) : 0;
  if (place >= '0' && place <= '9')
    return place;
  NSString* letters = [event charactersByApplyingModifiers:0];
  const int key = letters.length ? keyFor([letters characterAtIndex:0]) : 0;
  return key ? key : place;
}
// Command does what Control does on other systems. Both work.
constexpr NSEventModifierFlags control = NSEventModifierFlagControl | NSEventModifierFlagCommand;
int modifiers(NSEventModifierFlags flags) {
  return (flags & NSEventModifierFlagShift ? Held::Shift : 0) | (flags & control ? Held::Control : 0);
}
NSString* words(std::string_view text) {
  return [[NSString alloc] initWithBytes:text.data() length:text.size() encoding:NSUTF8StringEncoding] ?: @"";
}
NSImage* crest() {
  NSBitmapImageRep* picture = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nullptr
                                                                      pixelsWide:crestSide
                                                                      pixelsHigh:crestSide
                                                                   bitsPerSample:8
                                                                 samplesPerPixel:4
                                                                        hasAlpha:YES
                                                                        isPlanar:NO
                                                                  colorSpaceName:NSDeviceRGBColorSpace
                                                                    bitmapFormat:NSBitmapFormatAlphaNonpremultiplied
                                                                     bytesPerRow:crestSide * 4
                                                                    bitsPerPixel:32];
  std::ifstream in(platform::installDirectory() / "art" / "crest.rgba", std::ios::binary);
  if (!picture || !in.read(reinterpret_cast<char*>(picture.bitmapData), crestSide * crestSide * 4))
    return nil;
  NSImage* image = [[NSImage alloc] initWithSize:NSMakeSize(crestSide, crestSide)];
  [image addRepresentation:picture];
  return image;
}
NSMenu* menuBar() {
  NSMenu* bar = [[NSMenu alloc] init];
  const auto add = [&](NSString* title) {
    NSMenu* menu = [[NSMenu alloc] initWithTitle:title];
    [bar addItemWithTitle:title action:nil keyEquivalent:@""].submenu = menu;
    return menu;
  };
  NSMenu* program = add(@"Hearth & Levy");
  [program addItemWithTitle:@"Hide Hearth & Levy" action:@selector(hide:) keyEquivalent:@"h"];
  [program addItem:[NSMenuItem separatorItem]];
  [program addItemWithTitle:@"Quit Hearth & Levy" action:@selector(terminate:) keyEquivalent:@"q"];
  NSMenu* window = add(@"Window");
  [window addItemWithTitle:@"Minimise" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
  [window addItemWithTitle:@"Enter Full Screen" action:@selector(toggleFullScreen:) keyEquivalent:@"f"].keyEquivalentModifierMask =
      NSEventModifierFlagControl | NSEventModifierFlagCommand;
  return bar;
}
}  // namespace

struct Window::Native {
  NSWindow* window = nil;
  HLView* view = nil;
  HLKeeper* keeper = nil;
  NSTimer* timer = nil;
  id<NSObject> activity = nil;
  std::function<void()> work;
  Extent plain{}, wanted{};  // the ordinary size, and one to take after fullscreen
  NSPoint pointer{};
  CGFloat travel = 0;  // of the fingers since the last whole notch
  int buttons = 0;
  std::array<bool, 3> pressed{};
  bool hidden = false, covered = false, captured = false;
  // Of fullscreen: what is, what the game asked for, whether the system is on the way there, whether this is the
  // first request, and whether the window behind it is maximised.
  bool full = false, asked = false, moving = false, first = false, wide = false;

  void post(Signal event, int key, Point at = {}) { events.push_back({event, key, at}); }
  CGFloat scale() const;
  Point spot(NSPoint place) const;
  void key(NSEvent* event, bool down);
  void modify(NSEventModifierFlags flags);
  void button(Signal event, int which, bool down, NSEvent* cause);
  void move(NSEvent* event);
  void wheel(NSEvent* event);
  void lost();
  void settle();
  void leave(bool entering);
  void arrive(bool now, bool failed);
  void place(Extent area);
};
}  // namespace battle

// Draws nothing itself. The engine fills its layer.
@interface HLView : NSView
@property(nonatomic) battle::Window::Native* owner;
@end

// Hears about the window and the program.
@interface HLKeeper : NSObject <NSApplicationDelegate, NSWindowDelegate>
@property(nonatomic) battle::Window::Native* owner;
@end

@implementation HLView
- (instancetype)initWithFrame:(NSRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.wantsLayer = YES;
    self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawDuringViewResize;
  }
  return self;
}
- (CALayer*)makeBackingLayer { return [CAMetalLayer layer]; }
- (BOOL)wantsUpdateLayer { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent*)event { return YES; }
- (void)viewDidChangeBackingProperties {
  [super viewDidChangeBackingProperties];
  self.layer.contentsScale = battle::density;
}
- (void)keyDown:(NSEvent*)event { self.owner->key(event, true); }
- (void)keyUp:(NSEvent*)event { self.owner->key(event, false); }
- (void)flagsChanged:(NSEvent*)event { self.owner->modify(event.modifierFlags); }
- (void)mouseDown:(NSEvent*)event { self.owner->button(battle::Signal::LeftDown, battle::Held::Left, true, event); }
- (void)mouseUp:(NSEvent*)event { self.owner->button(battle::Signal::LeftUp, battle::Held::Left, false, event); }
- (void)rightMouseDown:(NSEvent*)event { self.owner->button(battle::Signal::RightDown, battle::Held::Right, true, event); }
- (void)rightMouseUp:(NSEvent*)event { self.owner->button(battle::Signal::RightUp, battle::Held::Right, false, event); }
- (void)otherMouseDown:(NSEvent*)event {
  if (event.buttonNumber == 2)
    self.owner->button(battle::Signal::MiddleDown, battle::Held::Middle, true, event);
}
- (void)otherMouseUp:(NSEvent*)event {
  if (event.buttonNumber == 2)
    self.owner->button(battle::Signal::MiddleUp, battle::Held::Middle, false, event);
}
- (void)mouseMoved:(NSEvent*)event { self.owner->move(event); }
- (void)mouseDragged:(NSEvent*)event { self.owner->move(event); }
- (void)rightMouseDragged:(NSEvent*)event { self.owner->move(event); }
- (void)otherMouseDragged:(NSEvent*)event { self.owner->move(event); }
- (void)scrollWheel:(NSEvent*)event { self.owner->wheel(event); }
@end

@implementation HLKeeper
// The game saves what it has to and ends by itself. The system would stop it on the spot.
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication*)sender {
  battle::open = false;
  return NSTerminateCancel;
}
- (BOOL)applicationSupportsSecureRestorableState:(NSApplication*)app { return YES; }
- (BOOL)windowShouldClose:(NSWindow*)sender {
  battle::open = false;
  return NO;
}
- (void)windowDidResignKey:(NSNotification*)notification { self.owner->lost(); }
// Not each step of a drag, or of the animation that maximises a window.
- (void)windowDidEndLiveResize:(NSNotification*)notification { self.owner->settle(); }
- (void)windowDidChangeOcclusionState:(NSNotification*)notification {
  self.owner->covered = !(self.owner->window.occlusionState & NSWindowOcclusionStateVisible);
}
- (void)windowWillEnterFullScreen:(NSNotification*)notification { self.owner->leave(true); }
- (void)windowDidEnterFullScreen:(NSNotification*)notification { self.owner->arrive(true, false); }
- (void)windowDidFailToEnterFullScreen:(NSWindow*)window { self.owner->arrive(false, true); }
- (void)windowWillExitFullScreen:(NSNotification*)notification { self.owner->leave(false); }
- (void)windowDidExitFullScreen:(NSNotification*)notification { self.owner->arrive(false, false); }
- (void)windowDidFailToExitFullScreen:(NSWindow*)window { self.owner->arrive(true, true); }
@end

namespace battle {
CGFloat Window::Native::scale() const { return view.layer.contentsScale; }
Point Window::Native::spot(NSPoint place) const {
  // Cocoa counts from the bottom.
  const NSPoint at = [view convertPoint:place fromView:nil];
  return {float(at.x * scale()), float((view.bounds.size.height - at.y) * scale())};
}
void Window::Native::key(NSEvent* event, bool down) {
  const int id = keyOf(event);
  const NSEventModifierFlags flags = event.modifierFlags;
  const bool side = (flags & NSEventModifierFlagOption) && ((id >= '1' && id <= '4') || id == Key::Enter);
  if (id && !(down && event.isARepeat))
    post(side ? down ? Signal::AltDown : Signal::AltUp : down ? Signal::KeyDown : Signal::KeyUp, id);
  if (!down || side || (flags & control))
    return;
  NSString* letters = event.characters;
  const unichar letter = letters.length ? [letters characterAtIndex:0] : 0;
  switch (letter) {
    case 0x7f: return post(Signal::Text, Key::Backspace);
    case 0x03: return post(Signal::Text, Key::Enter);  // of the keypad
    case 0x19: return post(Signal::Text, Key::Tab);    // with Shift
    default:
      if (letter && letter < 0x7f)
        post(Signal::Text, letter);
  }
}
void Window::Native::modify(NSEventModifierFlags flags) {
  const std::array<std::pair<int, NSEventModifierFlags>, 3> keys{
      {{Key::Shift, NSEventModifierFlagShift}, {Key::Control, control}, {Key::Alt, NSEventModifierFlagOption}}};
  for (size_t i = 0; i < keys.size(); ++i)
    if (const bool now = (flags & keys[i].second) != 0; now != std::exchange(pressed[i], now))
      post(now ? Signal::KeyDown : Signal::KeyUp, keys[i].first);
}
void Window::Native::button(Signal event, int which, bool down, NSEvent* cause) {
  buttons = down ? buttons | which : buttons & ~which;
  post(event, buttons | modifiers(cause.modifierFlags), spot(cause.locationInWindow));
}
void Window::Native::move(NSEvent* event) {
  if (captured) {
    if (event.deltaX || event.deltaY)
      post(Signal::Look, 0, {float(event.deltaX), float(event.deltaY)});
    return;
  }
  if (event.type == NSEventTypeMouseMoved)
    buttons = 0;  // no button is down, even if its release went elsewhere
  post(Signal::Move, buttons | modifiers(event.modifierFlags), spot(event.locationInWindow));
}
void Window::Native::wheel(NSEvent* event) {
  const CGFloat moved = event.scrollingDeltaY;
  if (!event.hasPreciseScrollingDeltas) {
    if (moved)
      post(Signal::Wheel, moved > 0 ? wheelNotch : -wheelNotch);
    return;
  }
  // Fingers on a trackpad have no notches. What rolls on after they have left would zoom too far.
  constexpr CGFloat notch = 30;
  if (event.momentumPhase != NSEventPhaseNone)
    return;
  if (event.phase == NSEventPhaseBegan)
    travel = 0;
  for (travel += moved; std::abs(travel) >= notch; travel -= std::copysign(notch, travel))
    post(Signal::Wheel, travel > 0 ? wheelNotch : -wheelNotch);
}
void Window::Native::lost() {
  pressed = {};
  buttons = 0;
  post(Signal::FocusLost, 0);
}
void Window::Native::settle() {
  if (full || moving || (!hidden && window.isZoomed))
    return;
  const NSSize area = view.bounds.size;
  plain = {int(area.width * scale()), int(area.height * scale())};
}
// The way into fullscreen and back takes the system a moment. Whatever is asked for meanwhile comes after it.
void Window::Native::leave(bool entering) {
  if (asked == full)
    asked = entering;  // the player used the button of the window
  if (entering)
    wide = window.isZoomed;
  moving = true;
}
void Window::Native::arrive(bool now, bool failed) {
  full = now;
  moving = false;
  // A program that starts from a fullscreen terminal is refused until the system has shown its desktop.
  first = first && failed;
  if (failed && !first)
    asked = now;
  if (asked != full)
    return [window performSelector:@selector(toggleFullScreen:) withObject:nil afterDelay:failed ? .5 : 0];
  if (full)
    return;
  if (const Extent area = std::exchange(wanted, {}); area.w > 0)
    place(area);
  settle();
}
void Window::Native::place(Extent area) {
  const NSRect content = NSMakeRect(0, 0, area.w / scale(), area.h / scale());
  if (hidden)
    return [window setContentSize:content.size];
  // Keep the title bar and every edge within reach.
  const NSRect now = window.frame, room = (window.screen ?: NSScreen.mainScreen).visibleFrame;
  NSRect frame = [window frameRectForContentRect:content];
  frame.size.width = std::min(frame.size.width, room.size.width);
  frame.size.height = std::min(frame.size.height, room.size.height);
  frame.origin.x = std::clamp(NSMinX(now), NSMinX(room), NSMaxX(room) - frame.size.width);
  frame.origin.y = std::clamp(NSMaxY(now) - frame.size.height, NSMinY(room), NSMaxY(room) - frame.size.height);
  [window setFrame:frame display:YES];
}

Window::Window(const Options& options) : native(std::make_unique<Native>()) {
  @autoreleasepool {
    auto& n = *native;
    n.hidden = options.hidden;
    n.keeper = [[HLKeeper alloc] init];
    n.keeper.owner = &n;
    // The program has no application bundle that would tell the system all this.
    NSApplication* app = NSApplication.sharedApplication;
    app.delegate = n.keeper;
    [app setActivationPolicy:n.hidden ? NSApplicationActivationPolicyAccessory : NSApplicationActivationPolicyRegular];
    if (!n.hidden) {
      app.mainMenu = menuBar();
      app.applicationIconImage = crest();
      NSWindow.allowsAutomaticWindowTabbing = NO;
      // A held letter repeats instead of offering its accents.
      [NSUserDefaults.standardUserDefaults registerDefaults:@{@"ApplePressAndHoldEnabled" : @NO}];
    }
    [app finishLaunching];

    const NSWindowStyleMask style = n.hidden ? NSWindowStyleMaskBorderless
                                             : NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                   NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
    NSRect area = NSMakeRect(0, 0, options.w > 0 ? options.w / density : 1600, options.h > 0 ? options.h / density : 900);
    if (!n.hidden) {
      const NSSize room = [NSWindow contentRectForFrameRect:NSScreen.mainScreen.visibleFrame styleMask:style].size;
      area.size.width = std::max(smallest[0], std::min(area.size.width, room.width));
      area.size.height = std::max(smallest[1], std::min(area.size.height, room.height));
    }
    n.window = [[NSWindow alloc] initWithContentRect:area styleMask:style backing:NSBackingStoreBuffered defer:NO];
    n.window.releasedWhenClosed = NO;
    n.window.restorable = NO;
    n.window.backgroundColor = NSColor.blackColor;
    n.window.acceptsMouseMovedEvents = YES;
    n.window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    n.view = [[HLView alloc] initWithFrame:area];
    n.view.owner = &n;
    n.window.contentView = n.view;
    n.view.layer.contentsScale = density;
    [n.window makeFirstResponder:n.view];
    n.settle();
    title("Hearth & Levy");
    // Without this the system slows a game down that is out of sight, and with it everyone in its match.
    n.activity = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep reason:@"Match"];
    if (n.hidden) {
      n.window.alphaValue = 0;
      [n.window orderBack:nil];
      return;
    }
    n.window.contentMinSize = NSMakeSize(smallest[0], smallest[1]);
    n.window.delegate = n.keeper;
    // Menus and borders keep the program in a loop of their own.
    Native* const held = &n;
    n.timer = [NSTimer timerWithTimeInterval:.015
                                     repeats:YES
                                       block:^(NSTimer*) {
                                         if (held->work)
                                           held->work();
                                       }];
    [NSRunLoop.currentRunLoop addTimer:n.timer forMode:NSEventTrackingRunLoopMode];
    [n.window center];
    [n.window makeKeyAndOrderFront:nil];
    [app activateIgnoringOtherApps:YES];
    if ((n.first = options.fullscreen))
      fullscreen(true);
    else if (options.maximised && !n.window.isZoomed)  // one that already fills the screen would shrink
      [n.window zoom:nil];
  }
}
Window::~Window() {
  @autoreleasepool {
    auto& n = *native;
    look(false);
    [n.timer invalidate];
    [NSProcessInfo.processInfo endActivity:n.activity];
    n.window.delegate = nil;
    NSApplication.sharedApplication.delegate = nil;
    [n.window close];
  }
}
void* Window::surface() const { return (__bridge void*)native->view.layer; }
Window::Extent Window::size() const {
  @autoreleasepool {
    const auto& n = *native;
    if (n.window.isMiniaturized)
      return {};
    const NSSize area = n.view.bounds.size;
    return {int(area.width * n.scale()), int(area.height * n.scale())};
  }
}
Window::Extent Window::restored() const { return native->plain; }
Window::Extent Window::display() const {
  @autoreleasepool {
    const auto& n = *native;
    const NSSize area = (n.window.screen ?: NSScreen.mainScreen).frame.size;
    return {int(area.width * n.scale()), int(area.height * n.scale())};
  }
}
// Metal waits up to a second for each picture of a window that nothing can be seen of. A host must not.
bool Window::minimised() const { return !native->hidden && (native->covered || native->window.isMiniaturized); }
bool Window::maximised() const {
  const auto& n = *native;
  return n.full || n.moving ? n.wide : !n.hidden && n.window.isZoomed;
}
bool Window::fullscreen() const { return native->full; }
bool Window::focused() const { return native->window.isKeyWindow; }
void Window::fullscreen(bool on) {
  @autoreleasepool {
    auto& n = *native;
    n.asked = on;
    if (n.moving)
      return;
    [NSObject cancelPreviousPerformRequestsWithTarget:n.window selector:@selector(toggleFullScreen:) object:nil];
    if (n.full == on)
      return;
    if (!n.hidden)
      return [n.window toggleFullScreen:nil];
    n.full = on;
    n.place(on ? display() : n.plain);
  }
}
void Window::resize(int w, int h) {
  @autoreleasepool {
    auto& n = *native;
    n.wanted = {w, h};
    fullscreen(false);
    if (n.full || n.moving)
      return;
    n.place(std::exchange(n.wanted, {}));
    n.settle();
  }
}
void Window::title(std::string_view text) {
  @autoreleasepool {
    native->window.title = words(text);
  }
}
bool Window::look(bool on) {
  @autoreleasepool {
    auto& n = *native;
    if (n.captured == on || (on && !focused()))
      return true;
    const auto put = [](NSPoint place) {
      // Quartz counts from the top of the first screen.
      CGWarpMouseCursorPosition(CGPointMake(place.x, NSMaxY(NSScreen.screens.firstObject.frame) - place.y));
    };
    if (on) {
      n.pointer = NSEvent.mouseLocation;
      // Clicks still go to whatever is under the hidden pointer.
      put(NSMakePoint(NSMidX(n.window.frame), NSMidY(n.window.frame)));
      [NSCursor hide];
    } else {
      put(n.pointer);
      [NSCursor unhide];
    }
    CGAssociateMouseAndMouseCursorPosition(!on);
    n.captured = on;
    return true;
  }
}
std::optional<Point> Window::pointer() const {
  @autoreleasepool {
    const auto& n = *native;
    // At the top edge of a fullscreen window the menu bar comes down. The pointer still counts as inside.
    if (n.captured || !focused())
      return {};
    const Point at = n.spot(n.window.mouseLocationOutsideOfEventStream);
    const Extent area = size();
    if (at.x < 0 || at.z < 0 || at.x >= float(area.w) || at.z >= float(area.h))
      return {};
    return at;
  }
}
void Window::confine(bool) {}  // macOS offers no public way, so the pointer moves on to the next screen
std::string Window::clipboard() const {
  @autoreleasepool {
    NSString* text = [NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
    return text ? text.UTF8String : "";
  }
}
void Window::clipboard(std::string_view text) {
  @autoreleasepool {
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard setString:words(text) forType:NSPasteboardTypeString];
  }
}
void Window::whileHeld(std::function<void()> work) { native->work = std::move(work); }
void Window::send(Signal event, int key, Point at) {
  @autoreleasepool {
    auto& n = *native;
    const auto mouse = [&](NSEventType type) {
      return [NSEvent mouseEventWithType:type
                                location:NSMakePoint(at.x / n.scale(), n.view.bounds.size.height - at.z / n.scale())
                           modifierFlags:(key & Held::Shift ? NSEventModifierFlagShift : 0) |
                                         (key & Held::Control ? NSEventModifierFlagControl : 0)
                               timestamp:0
                            windowNumber:n.window.windowNumber
                                 context:nil
                             eventNumber:0
                              clickCount:1
                                pressure:1];
    };
    const auto press = [&](bool down, NSEventModifierFlags flags) {
      // Find the key that this keyboard layout uses.
      for (unsigned short code = 0; code < 128; ++code) {
        NSEvent* made = [NSEvent keyEventWithType:down ? NSEventTypeKeyDown : NSEventTypeKeyUp
                                         location:NSZeroPoint
                                    modifierFlags:flags
                                        timestamp:0
                                     windowNumber:n.window.windowNumber
                                          context:nil
                                       characters:@""
                      charactersIgnoringModifiers:@""
                                        isARepeat:NO
                                          keyCode:code];
        if (keyOf(made) == key)
          return n.key(made, down);
      }
      // A key that this keyboard lacks, or Shift and its neighbours, which are no events of their own.
      n.post(flags ? down ? Signal::AltDown : Signal::AltUp : down ? Signal::KeyDown : Signal::KeyUp, key);
    };
    switch (event) {
      case Signal::KeyDown: return press(true, 0);
      case Signal::KeyUp: return press(false, 0);
      case Signal::AltDown: return press(true, NSEventModifierFlagOption);
      case Signal::AltUp: return press(false, NSEventModifierFlagOption);
      case Signal::Move: return n.move(mouse(key & Held::Left ? NSEventTypeLeftMouseDragged : NSEventTypeMouseMoved));
      case Signal::LeftDown: return [n.view mouseDown:mouse(NSEventTypeLeftMouseDown)];
      case Signal::LeftUp: return [n.view mouseUp:mouse(NSEventTypeLeftMouseUp)];
      case Signal::RightDown: return [n.view rightMouseDown:mouse(NSEventTypeRightMouseDown)];
      case Signal::RightUp: return [n.view rightMouseUp:mouse(NSEventTypeRightMouseUp)];
      case Signal::FocusLost: return n.lost();
      case Signal::Text:
      case Signal::Look:
      case Signal::Wheel:
      case Signal::MiddleDown:
      case Signal::MiddleUp: return n.post(event, key, at);
    }
  }
}
void pump() {
  if (!NSApp)
    return;
  @autoreleasepool {
    while (NSEvent* event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantPast inMode:NSDefaultRunLoopMode dequeue:YES]) {
      // The system keeps the release of a key to itself while Command is down.
      if (event.type == NSEventTypeKeyUp && (event.modifierFlags & NSEventModifierFlagCommand))
        [NSApp.keyWindow sendEvent:event];
      else
        [NSApp sendEvent:event];
    }
  }
}
}  // namespace battle
