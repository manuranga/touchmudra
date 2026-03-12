// gesture-capture-classify: Realtime trackpad gesture detector
// Detects: 3-FINGER-SWIPE-UP, 3-FINGER-SWIPE-DOWN, 3-FINGER-CLICK-SWIPE-UP, TIPTAP-LEFT, TIPTAP-RIGHT
// Usage: gesture-capture-classify
//
// Build: make gesture-capture-classify

#include "gesture-detector.h"

static void print_gesture(GestureType gesture, void *ctx) {
    printf("%s\n", gesture_name(gesture));
    fflush(stdout);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        GestureDetector d;
        detector_init(&d, print_gesture, NULL);

        if (!detector_start(&d)) return 1;

        fprintf(stderr, "gesture-capture-classify running. Ctrl-C to stop.\n");
        fprintf(stderr, "Detecting: 3-FINGER-SWIPE-UP, 3-FINGER-SWIPE-DOWN, 3-FINGER-CLICK-SWIPE-UP, TIPTAP-LEFT, TIPTAP-RIGHT\n");

        detector_run(&d);
        detector_stop(&d);

        fprintf(stderr, "\nStopped.\n");
        return 0;
    }
}
