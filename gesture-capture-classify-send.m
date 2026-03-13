// gesture-capture-classify-send: Realtime gesture detector that sends keystrokes to foreground app
// Keystrokes are per-app: looks up the frontmost application's bundle ID and dispatches
// to the matching AppKeymap entry, falling back to the default keymap.
//
// Foreground app detection uses NSWorkspace notifications + CGWindowList fallback
// so that workspace (Space) switches are detected immediately, before the user clicks.
//
// Usage: gesture-capture-classify-send
// Build: make gesture-capture-classify-send

#include "gesture-runtime.h"

// ---------------------------------------------------------------------------
// macOS virtual keycodes
// ---------------------------------------------------------------------------
#define kVK_ANSI_A        0
#define kVK_ANSI_B       11
#define kVK_ANSI_C        8
#define kVK_ANSI_D        2
#define kVK_ANSI_E       14
#define kVK_ANSI_F        3
#define kVK_ANSI_G        5
#define kVK_ANSI_H        4
#define kVK_ANSI_I       34
#define kVK_ANSI_J       38
#define kVK_ANSI_K       40
#define kVK_ANSI_L       37
#define kVK_ANSI_M       46
#define kVK_ANSI_N       45
#define kVK_ANSI_O       31
#define kVK_ANSI_P       35
#define kVK_ANSI_Q       12
#define kVK_ANSI_R       15
#define kVK_ANSI_S        1
#define kVK_ANSI_T       17
#define kVK_ANSI_U       32
#define kVK_ANSI_V        9
#define kVK_ANSI_W       13
#define kVK_ANSI_X        7
#define kVK_ANSI_Y       16
#define kVK_ANSI_Z        6
#define kVK_ANSI_1       18
#define kVK_ANSI_2       19
#define kVK_ANSI_3       20
#define kVK_ANSI_4       21
#define kVK_ANSI_5       23
#define kVK_ANSI_6       22
#define kVK_ANSI_7       26
#define kVK_ANSI_8       28
#define kVK_ANSI_9       25
#define kVK_ANSI_0       29
#define kVK_ANSI_LeftBracket  33
#define kVK_ANSI_RightBracket 30
#define kVK_Tab           48
#define kVK_PageUp       116
#define kVK_PageDown     121

// ---------------------------------------------------------------------------
// Per-gesture key binding
// ---------------------------------------------------------------------------
typedef struct {
    CGKeyCode    keycode;
    CGEventFlags flags;
} KeyBinding;

// One binding per gesture type.  Index by GestureType enum value.
// A keycode of 0xFFFF means "no binding / skip".
#define NO_KEY 0xFFFF
#define GESTURE_COUNT 6  // GESTURE_TIPTAP_LEFT(1) … GESTURE_3F_CLICK_SWIPE_UP(5), +1 for indexing

typedef struct {
    const char  *bundle_id;   // NULL = default (fallback)
    KeyBinding   bindings[GESTURE_COUNT];
} AppKeymap;

// ---------------------------------------------------------------------------
// Keymap table — edit here to add/change per-app bindings
// ---------------------------------------------------------------------------
// Order: [TIPTAP_LEFT, TIPTAP_RIGHT, 3F_SWIPE_UP, 3F_SWIPE_DOWN, 3F_CLICK_SWIPE_UP]
//
static const AppKeymap g_keymaps[] = {
    {
        .bundle_id = NULL,
        .bindings = {
            [GESTURE_TIPTAP_LEFT]       = { kVK_Tab, kCGEventFlagMaskControl | kCGEventFlagMaskShift },
            [GESTURE_TIPTAP_RIGHT]      = { kVK_Tab, kCGEventFlagMaskControl },
            [GESTURE_3F_SWIPE_UP]       = { kVK_ANSI_T,   kCGEventFlagMaskCommand },
            [GESTURE_3F_SWIPE_DOWN]     = { kVK_ANSI_W,   kCGEventFlagMaskCommand },
            [GESTURE_3F_CLICK_SWIPE_UP] = { kVK_ANSI_T,   kCGEventFlagMaskCommand | kCGEventFlagMaskShift },
        }
    },
    {
        .bundle_id = "org.mozilla.firefox",
        .bindings = {
            [GESTURE_TIPTAP_LEFT]       = { kVK_PageUp,   kCGEventFlagMaskControl },
            [GESTURE_TIPTAP_RIGHT]      = { kVK_PageDown,  kCGEventFlagMaskControl },
            [GESTURE_3F_SWIPE_UP]       = { kVK_ANSI_T,   kCGEventFlagMaskCommand },
            [GESTURE_3F_SWIPE_DOWN]     = { kVK_ANSI_W,   kCGEventFlagMaskCommand },
            [GESTURE_3F_CLICK_SWIPE_UP] = { kVK_ANSI_T,   kCGEventFlagMaskCommand | kCGEventFlagMaskShift },
        }
    },
    {
        .bundle_id = "com.googlecode.iterm2",
        .bindings = {
            [GESTURE_TIPTAP_LEFT]       = { kVK_ANSI_LeftBracket,  kCGEventFlagMaskCommand | kCGEventFlagMaskShift },
            [GESTURE_TIPTAP_RIGHT]      = { kVK_ANSI_RightBracket, kCGEventFlagMaskCommand | kCGEventFlagMaskShift },
            [GESTURE_3F_SWIPE_UP]       = { kVK_ANSI_T, kCGEventFlagMaskCommand },
            [GESTURE_3F_SWIPE_DOWN]     = { kVK_ANSI_W, kCGEventFlagMaskCommand },
            [GESTURE_3F_CLICK_SWIPE_UP] = { kVK_ANSI_Z, kCGEventFlagMaskCommand },
        }
    },
};

static const int g_keymap_count = sizeof(g_keymaps) / sizeof(g_keymaps[0]);

// ---------------------------------------------------------------------------
// Foreground app tracking (Option 3: notifications + CGWindowList fallback)
// ---------------------------------------------------------------------------
static NSString *g_current_bundle_id = nil;

static void set_current_bundle_id(NSString *bid) {
    if (bid == g_current_bundle_id) return;
    [g_current_bundle_id release];
    g_current_bundle_id = [bid copy];
}

// Query the window server for the topmost normal-layer window's owning app.
static NSString *frontmost_from_window_list(void) {
    CFArrayRef list = CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements,
        kCGNullWindowID);
    if (!list) return nil;

    NSString *result = nil;
    for (NSDictionary *info in (__bridge NSArray *)list) {
        int layer = [info[(__bridge id)kCGWindowLayer] intValue];
        if (layer == 0) {
            pid_t pid = [info[(__bridge id)kCGWindowOwnerPID] intValue];
            NSRunningApplication *app =
                [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
            result = app.bundleIdentifier;
            break;
        }
    }
    CFRelease(list);
    return result;
}

static void setup_app_tracking(void) {
    // Seed with current frontmost app
    NSRunningApplication *front = [[NSWorkspace sharedWorkspace] frontmostApplication];
    if (front) set_current_bundle_id(front.bundleIdentifier);

    NSNotificationCenter *wsnc = [[NSWorkspace sharedWorkspace] notificationCenter];

    // Normal app activation (click, Cmd+Tab, etc.)
    [wsnc addObserverForName:NSWorkspaceDidActivateApplicationNotification
                      object:nil queue:nil
                  usingBlock:^(NSNotification *note) {
        NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
        if (app.bundleIdentifier) {
            set_current_bundle_id(app.bundleIdentifier);
            fprintf(stderr, "[app] %s\n", g_current_bundle_id.UTF8String);
        }
    }];

    // Space / workspace switch — re-query immediately via CGWindowList
    [wsnc addObserverForName:NSWorkspaceActiveSpaceDidChangeNotification
                      object:nil queue:nil
                  usingBlock:^(NSNotification *note) {
        NSString *bid = frontmost_from_window_list();
        if (bid) {
            set_current_bundle_id(bid);
            fprintf(stderr, "[space] %s\n", g_current_bundle_id.UTF8String);
        }
    }];
}

// ---------------------------------------------------------------------------
// Keymap lookup
// ---------------------------------------------------------------------------
static const KeyBinding *lookup_binding(GestureType gesture) {
    if (gesture < GESTURE_TIPTAP_LEFT || gesture >= GESTURE_COUNT) return NULL;

    // Search for app-specific keymap
    if (g_current_bundle_id) {
        for (int i = 0; i < g_keymap_count; i++) {
            if (g_keymaps[i].bundle_id &&
                [g_current_bundle_id isEqualToString:
                    [NSString stringWithUTF8String:g_keymaps[i].bundle_id]]) {
                return &g_keymaps[i].bindings[gesture];
            }
        }
    }

    // Fall back to default (bundle_id == NULL)
    for (int i = 0; i < g_keymap_count; i++) {
        if (g_keymaps[i].bundle_id == NULL)
            return &g_keymaps[i].bindings[gesture];
    }
    return NULL;
}

// ---------------------------------------------------------------------------
// Send keystroke
// ---------------------------------------------------------------------------
static void send_key(CGKeyCode keycode, CGEventFlags flags) {
    CGEventRef down = CGEventCreateKeyboardEvent(NULL, keycode, true);
    CGEventRef up   = CGEventCreateKeyboardEvent(NULL, keycode, false);
    CGEventSetFlags(down, flags);
    CGEventSetFlags(up, flags);
    CGEventPost(kCGHIDEventTap, down);
    CGEventPost(kCGHIDEventTap, up);
    CFRelease(down);
    CFRelease(up);
}

// ---------------------------------------------------------------------------
// Gesture callback
// ---------------------------------------------------------------------------
static void on_gesture(GestureType gesture, void *ctx) {
    const char *app = g_current_bundle_id ? g_current_bundle_id.UTF8String : "(unknown)";
    fprintf(stderr, "%s [%s]\n", gesture_name(gesture), app);

    const KeyBinding *kb = lookup_binding(gesture);
    if (!kb || kb->keycode == NO_KEY) return;

    send_key(kb->keycode, kb->flags);
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------
int main(int argc, const char *argv[]) {
    @autoreleasepool {
        GestureDetector d;
        detector_init(&d, on_gesture, NULL);

        if (!detector_start(&d)) return 1;

        setup_app_tracking();

        fprintf(stderr, "gesture-capture-classify-send running. Ctrl-C to stop.\n");
        fprintf(stderr, "Per-app keymaps loaded (%d entries, first is default).\n", g_keymap_count);

        detector_run(&d);
        detector_stop(&d);

        fprintf(stderr, "\nStopped.\n");
        return 0;
    }
}
