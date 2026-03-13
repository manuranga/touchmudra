// gesture-capture: Stream raw multitouch trackpad events as JSONL to stdout
// Usage: gesture-capture [-t <duration>]
// Example: gesture-capture -t 10s > recording.jsonl
//          gesture-capture | gesture-classify
//
// Build: make gesture-capture

#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#include <signal.h>
#include <unistd.h>
#include <fcntl.h>

#include "gesture-jsonl.h"  // shared JSONL serialization (brings in gesture-mt-types.h)
#include "gesture-mt-load.h"  // shared MT framework loading + now_seconds

static volatile sig_atomic_t g_running = 1;
static double g_start_time = 0;
static double g_timeout = 0; // 0 = no timeout
static CFMachPortRef g_event_tap = NULL;

// Both callbacks run on the main run loop thread — no locking needed.

static void touch_callback(MTDeviceRef device, MTTouch *touches, int numTouches, double timestamp, int frame) {
    if (!g_running) return;

    double wall_time = now_seconds();
    double elapsed = wall_time - g_start_time;

    if (g_timeout > 0 && elapsed >= g_timeout) {
        g_running = 0;
        CFRunLoopStop(CFRunLoopGetMain());
        return;
    }

    uint64_t device_id = 0;
    MTDeviceGetDeviceID(device, &device_id);
    jsonl_write_touch_frame(stdout, wall_time, elapsed, timestamp, frame,
                            device_id, touches, numTouches);
    fflush(stdout);
}

static CGEventRef cg_event_callback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *refcon) {
    if (!g_running) return event;

    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        if (g_event_tap) CGEventTapEnable(g_event_tap, true);
        return event;
    }

    if (!event) return NULL;

    double wall_time = now_seconds();
    double elapsed = wall_time - g_start_time;

    const char *event_type_name = "unknown";
    switch (type) {
        case kCGEventLeftMouseDown:   event_type_name = "left_mouse_down";   break;
        case kCGEventLeftMouseUp:     event_type_name = "left_mouse_up";     break;
        case kCGEventRightMouseDown:  event_type_name = "right_mouse_down";  break;
        case kCGEventRightMouseUp:    event_type_name = "right_mouse_up";    break;
        case kCGEventMouseMoved:      event_type_name = "mouse_moved";       break;
        case kCGEventLeftMouseDragged:  event_type_name = "left_mouse_dragged";  break;
        case kCGEventRightMouseDragged: event_type_name = "right_mouse_dragged"; break;
        case kCGEventScrollWheel:     event_type_name = "scroll_wheel";      break;
        case kCGEventOtherMouseDown:  event_type_name = "other_mouse_down";  break;
        case kCGEventOtherMouseUp:    event_type_name = "other_mouse_up";    break;
        case kCGEventOtherMouseDragged: event_type_name = "other_mouse_dragged"; break;
        case 29: event_type_name = "gesture_begin";  break;
        case 30: event_type_name = "gesture_update"; break;
        case 31: event_type_name = "gesture_end";    break;
        default: break;
    }

    CGPoint location = CGEventGetLocation(event);
    int64_t scroll_dx = CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis2);
    int64_t scroll_dy = CGEventGetIntegerValueField(event, kCGScrollWheelEventDeltaAxis1);
    double scroll_dx_pt = CGEventGetDoubleValueField(event, kCGScrollWheelEventPointDeltaAxis2);
    double scroll_dy_pt = CGEventGetDoubleValueField(event, kCGScrollWheelEventPointDeltaAxis1);
    double scroll_dx_fixed = CGEventGetDoubleValueField(event, kCGScrollWheelEventFixedPtDeltaAxis2);
    double scroll_dy_fixed = CGEventGetDoubleValueField(event, kCGScrollWheelEventFixedPtDeltaAxis1);
    int64_t scroll_phase = CGEventGetIntegerValueField(event, 99);
    int64_t momentum_phase = CGEventGetIntegerValueField(event, 123);
    int64_t scroll_count = CGEventGetIntegerValueField(event, 100);
    CGEventFlags flags = CGEventGetFlags(event);
    int64_t button = CGEventGetIntegerValueField(event, kCGMouseEventButtonNumber);
    int64_t click_count = CGEventGetIntegerValueField(event, kCGMouseEventClickState);
    double pressure = CGEventGetDoubleValueField(event, kCGMouseEventPressure);
    double gesture_value = CGEventGetDoubleValueField(event, 113);
    int64_t gesture_type_field = CGEventGetIntegerValueField(event, 110);

    fprintf(stdout,
        "{\"type\":\"cg_event\",\"wall_time\":%.6f,\"elapsed\":%.6f,"
        "\"event_type\":\"%s\",\"event_type_id\":%d,"
        "\"location_x\":%.2f,\"location_y\":%.2f,"
        "\"flags\":%llu,\"button\":%lld,\"click_count\":%lld,\"pressure\":%.6f,"
        "\"scroll_dx\":%lld,\"scroll_dy\":%lld,"
        "\"scroll_dx_pt\":%.4f,\"scroll_dy_pt\":%.4f,"
        "\"scroll_dx_fixed\":%.6f,\"scroll_dy_fixed\":%.6f,"
        "\"scroll_phase\":%lld,\"momentum_phase\":%lld,\"scroll_count\":%lld,"
        "\"gesture_value\":%.6f,\"gesture_subtype\":%lld}\n",
        wall_time, elapsed,
        event_type_name, (int)type,
        location.x, location.y,
        (unsigned long long)flags, button, click_count, pressure,
        scroll_dx, scroll_dy,
        scroll_dx_pt, scroll_dy_pt,
        scroll_dx_fixed, scroll_dy_fixed,
        scroll_phase, momentum_phase, scroll_count,
        gesture_value, gesture_type_field);
    fflush(stdout);

    return event;
}

static void signal_handler(int sig) {
    g_running = 0;
    CFRunLoopStop(CFRunLoopGetMain());
}

static double parse_duration(const char *s) {
    double val = 0;
    char unit = 's';
    if (sscanf(s, "%lf%c", &val, &unit) >= 1) {
        switch (unit) {
            case 'm': return val * 60.0;
            case 'h': return val * 3600.0;
            case 's': default: return val;
        }
    }
    return 0;
}

static void print_usage(const char *prog) {
    fprintf(stderr, "Usage: %s [-t <duration>]\n", prog);
    fprintf(stderr, "  -t <duration>  Stop after duration (e.g. 10s, 1m, 0.5m)\n");
    fprintf(stderr, "\nExamples:\n");
    fprintf(stderr, "  %s -t 10s > recording.jsonl\n", prog);
    fprintf(stderr, "  %s | gesture-classify\n", prog);
    fprintf(stderr, "\nRequires Accessibility permissions in System Settings.\n");
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        for (int i = 1; i < argc; i++) {
            if (strcmp(argv[i], "-t") == 0 && i + 1 < argc) {
                g_timeout = parse_duration(argv[++i]);
            } else if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
                print_usage(argv[0]);
                return 0;
            } else {
                fprintf(stderr, "Unknown option: %s\n", argv[i]);
                print_usage(argv[0]);
                return 1;
            }
        }

        g_start_time = now_seconds();

        signal(SIGINT, signal_handler);
        signal(SIGTERM, signal_handler);

        // Suppress MultitouchSupport framework debug output on stdout
        // (e.g. "*** Recognized (0x6f) family***") during framework init.
        int saved_stdout = dup(STDOUT_FILENO);
        int devnull = open("/dev/null", O_WRONLY);
        dup2(devnull, STDOUT_FILENO);
        close(devnull);

        if (!load_multitouch_framework()) {
            dup2(saved_stdout, STDOUT_FILENO);
            close(saved_stdout);
            fprintf(stderr, "Cannot proceed without MultitouchSupport framework.\n");
            return 1;
        }

        CFArrayRef devices = MTDeviceCreateList();
        CFIndex device_count = CFArrayGetCount(devices);
        fprintf(stderr, "Found %ld multitouch device(s)\n", (long)device_count);

        for (CFIndex i = 0; i < device_count; i++) {
            MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(devices, i);
            MTRegisterContactFrameCallback(device, touch_callback);
            MTDeviceStart(device, 0);
            int sw = 0, sh = 0;
            if (MTDeviceGetSensorSurfaceDimensions) MTDeviceGetSensorSurfaceDimensions(device, &sw, &sh);
            int builtin = MTDeviceIsBuiltIn ? MTDeviceIsBuiltIn(device) : -1;
            uint64_t dev_id = 0;
            MTDeviceGetDeviceID(device, &dev_id);
            fprintf(stderr, "  Device %ld: ID %llu, builtin=%d, surface=%dx%d\n",
                    (long)i, (unsigned long long)dev_id, builtin, sw, sh);
        }

        // Spin the run loop briefly so the framework finishes its lazy init
        // (which prints debug text to stdout) while stdout is still suppressed.
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);

        // Restore stdout after all MT framework init is done
        fflush(stdout);
        dup2(saved_stdout, STDOUT_FILENO);
        close(saved_stdout);

        // Write header metadata to stdout so recordings are self-describing
        fprintf(stdout, "{\"type\":\"meta\",\"wall_time\":%.6f,\"timeout\":%.1f}\n",
                g_start_time, g_timeout);
        fflush(stdout);

        CGEventMask event_mask =
            CGEventMaskBit(kCGEventLeftMouseDown) |
            CGEventMaskBit(kCGEventLeftMouseUp) |
            CGEventMaskBit(kCGEventRightMouseDown) |
            CGEventMaskBit(kCGEventRightMouseUp) |
            CGEventMaskBit(kCGEventScrollWheel) |
            CGEventMaskBit(kCGEventOtherMouseDown) |
            CGEventMaskBit(kCGEventOtherMouseUp) |
            CGEventMaskBit(29) |
            CGEventMaskBit(30) |
            CGEventMaskBit(31);

        g_event_tap = CGEventTapCreate(
            kCGSessionEventTap,
            kCGHeadInsertEventTap,
            kCGEventTapOptionListenOnly,
            event_mask,
            cg_event_callback,
            NULL);

        if (g_event_tap) {
            CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, g_event_tap, 0);
            CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
            CGEventTapEnable(g_event_tap, true);
            CFRelease(source);
            fprintf(stderr, "CGEvent tap active\n");
        } else {
            fprintf(stderr, "WARNING: Could not create CGEvent tap. Grant Accessibility access in System Settings.\n");
        }

        if (g_timeout > 0) {
            fprintf(stderr, "Streaming for %.1fs... (Ctrl-C to stop early)\n", g_timeout);
        } else {
            fprintf(stderr, "Streaming... (Ctrl-C to stop)\n");
        }

        while (g_running) {
            @autoreleasepool {
                CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);
            }
        }

        for (CFIndex i = 0; i < device_count; i++) {
            MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(devices, i);
            MTDeviceStop(device);
        }

        if (g_event_tap) {
            CGEventTapEnable(g_event_tap, false);
            CFRelease(g_event_tap);
        }

        double end_time = now_seconds();
        fprintf(stdout, "{\"type\":\"meta_end\",\"wall_time\":%.6f,\"duration\":%.6f}\n",
                end_time, end_time - g_start_time);
        fflush(stdout);
        fprintf(stderr, "Done. %.1fs recorded.\n", end_time - g_start_time);

        return 0;
    }
}
