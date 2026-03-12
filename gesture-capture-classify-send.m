// gesture-capture-classify-send: Realtime gesture detector that sends keystrokes to foreground app
// TIPTAP-LEFT  -> Ctrl+PageUp   (previous tab)
// TIPTAP-RIGHT -> Ctrl+PageDown (next tab)
// 3-FINGER-SWIPE-DOWN -> Cmd+W  (close tab)
// 3-FINGER-SWIPE-UP   -> Cmd+T  (new tab)
// 3-FINGER-CLICK-SWIPE-UP -> Cmd+Shift+T (reopen closed tab)
//
// Usage: gesture-capture-classify-send
// Build: make gesture-capture-classify-send

#include "gesture-detector.h"

static void send_key(CGKeyCode keycode, CGEventFlags flags) {
    CGEventRef down = CGEventCreateKeyboardEvent(NULL, keycode, true);
    CGEventRef up = CGEventCreateKeyboardEvent(NULL, keycode, false);
    CGEventSetFlags(down, flags);
    CGEventSetFlags(up, flags);
    CGEventPost(kCGHIDEventTap, down);
    CGEventPost(kCGHIDEventTap, up);
    CFRelease(down);
    CFRelease(up);
}

// macOS virtual keycodes
#define kVK_PageUp   116
#define kVK_PageDown 121
#define kVK_ANSI_W   13
#define kVK_ANSI_T   17

static void on_gesture(GestureType gesture, void *ctx) {
    fprintf(stderr, "%s\n", gesture_name(gesture));

    switch (gesture) {
        case GESTURE_TIPTAP_LEFT:
            // Ctrl+PageUp = previous tab
            send_key(kVK_PageUp, kCGEventFlagMaskControl);
            break;
        case GESTURE_TIPTAP_RIGHT:
            // Ctrl+PageDown = next tab
            send_key(kVK_PageDown, kCGEventFlagMaskControl);
            break;
        case GESTURE_3F_SWIPE_DOWN:
            // Cmd+W = close tab
            send_key(kVK_ANSI_W, kCGEventFlagMaskCommand);
            break;
        case GESTURE_3F_SWIPE_UP:
            // Cmd+T = new tab
            send_key(kVK_ANSI_T, kCGEventFlagMaskCommand);
            break;
        case GESTURE_3F_CLICK_SWIPE_UP:
            // Cmd+Shift+T = reopen closed tab
            send_key(kVK_ANSI_T, kCGEventFlagMaskCommand | kCGEventFlagMaskShift);
            break;
        default:
            break;
    }
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        GestureDetector d;
        detector_init(&d, on_gesture, NULL);

        if (!detector_start(&d)) return 1;

        fprintf(stderr, "gesture-capture-classify-send running. Ctrl-C to stop.\n");
        fprintf(stderr, "TIPTAP-LEFT -> Ctrl+PageUp, TIPTAP-RIGHT -> Ctrl+PageDown\n");
        fprintf(stderr, "3F-SWIPE-DOWN -> Cmd+W, 3F-SWIPE-UP -> Cmd+T, 3F-CLICK-SWIPE-UP -> Cmd+Shift+T\n");

        detector_run(&d);
        detector_stop(&d);

        fprintf(stderr, "\nStopped.\n");
        return 0;
    }
}
