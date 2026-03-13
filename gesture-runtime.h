// gesture-runtime.h: Live multitouch detector lifecycle
// Provides detector_init, detector_start, detector_run, detector_stop
// plus multitouch framework loading, touch/CGEvent callbacks, and signal handling.
// Used by gesture-capture-classify and gesture-capture-classify-send.

#ifndef GESTURE_RUNTIME_H
#define GESTURE_RUNTIME_H

#include "gesture-engine.h"
#include "gesture-mt-load.h"

// --- Global detector pointer (for C callbacks) ---

static GestureDetector *g_detector = NULL;

// --- Touch callback ---

static void touch_callback(MTDeviceRef device, MTTouch *touches, int numTouches, double timestamp, int frame) {
    GestureDetector *d = g_detector;
    if (!d || !d->running) return;

    double now = now_seconds();
    d->current_time = now - d->start_time;
    detector_process_frame(d, touches, numTouches);
}

// --- CGEvent callback ---

static CGEventRef cg_event_callback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *refcon) {
    GestureDetector *d = g_detector;
    if (!d) return event;

    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (d->event_tap) CGEventTapEnable(d->event_tap, true);
        return event;
    }

    switch (type) {
        case kCGEventLeftMouseDown:
        case kCGEventRightMouseDown:
        case kCGEventOtherMouseDown:
            d->mouse_down = 1;
            if (d->three_finger_active) d->click_during_3finger = 1;
            break;
        case kCGEventLeftMouseUp:
        case kCGEventRightMouseUp:
        case kCGEventOtherMouseUp:
            d->mouse_down = 0;
            break;
        default:
            break;
    }
    return event;
}

// --- Initialization and run loop ---

static void detector_init(GestureDetector *d, GestureCallback cb, void *ctx) {
    memset(d, 0, sizeof(*d));
    d->running = 1;
    d->callback = cb;
    d->callback_context = ctx;
    d->start_time = now_seconds();
    g_detector = d;
}

static void signal_handler(int sig) {
    if (g_detector) g_detector->running = 0;
    CFRunLoopStop(CFRunLoopGetMain());
}

static int detector_start(GestureDetector *d) {
    if (!load_multitouch_framework()) {
        fprintf(stderr, "Cannot load MultitouchSupport framework.\n");
        return 0;
    }

    signal(SIGINT, signal_handler);
    signal(SIGTERM, signal_handler);

    CFArrayRef devices = MTDeviceCreateList();
    CFIndex device_count = CFArrayGetCount(devices);
    fprintf(stderr, "Found %ld multitouch device(s)\n", (long)device_count);

    for (CFIndex i = 0; i < device_count; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(devices, i);
        MTRegisterContactFrameCallback(device, touch_callback);
        MTDeviceStart(device, 0);
    }

    // CGEvent tap for click detection
    CGEventMask event_mask =
        CGEventMaskBit(kCGEventLeftMouseDown) |
        CGEventMaskBit(kCGEventLeftMouseUp) |
        CGEventMaskBit(kCGEventRightMouseDown) |
        CGEventMaskBit(kCGEventRightMouseUp) |
        CGEventMaskBit(kCGEventOtherMouseDown) |
        CGEventMaskBit(kCGEventOtherMouseUp);

    d->event_tap = CGEventTapCreate(
        kCGSessionEventTap,
        kCGHeadInsertEventTap,
        kCGEventTapOptionListenOnly,
        event_mask,
        cg_event_callback,
        NULL);

    if (d->event_tap) {
        CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, d->event_tap, 0);
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CGEventTapEnable(d->event_tap, true);
        CFRelease(source);
    } else {
        fprintf(stderr, "WARNING: No CGEvent tap (no click detection). Grant Accessibility access.\n");
    }

    return 1;
}

static void detector_run(GestureDetector *d) {
    while (d->running) {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);
    }
}

static void detector_stop(GestureDetector *d) {
    CFArrayRef devices = MTDeviceCreateList();
    CFIndex device_count = CFArrayGetCount(devices);
    for (CFIndex i = 0; i < device_count; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(devices, i);
        MTDeviceStop(device);
    }
    if (d->event_tap) {
        CGEventTapEnable(d->event_tap, false);
        CFRelease(d->event_tap);
    }
}

#endif // GESTURE_RUNTIME_H
