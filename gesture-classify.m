// gesture-classify: Classify gestures from a JSONL touch stream on stdin
// Usage: gesture-classify [-v] [--json]
//
//   gesture-capture | gesture-classify
//   gesture-capture -t 5s | gesture-classify
//   cat recording.jsonl | gesture-classify
//   cat recording.jsonl | gesture-classify --json
//
// Build: make gesture-classify

#include "gesture-engine.h"
#include "gesture-jsonl.h"

static int g_verbose = 0;
static int g_json = 0;

#define MAX_GESTURES 256
static const char *g_gesture_names[MAX_GESTURES];
static int g_gesture_lines[MAX_GESTURES];
static int g_gesture_count = 0;

static void print_gesture_cb(GestureType gesture, void *ctx) {
    GestureDetector *d = (GestureDetector *)ctx;
    if (g_json) {
        if (g_gesture_count < MAX_GESTURES) {
            g_gesture_names[g_gesture_count] = gesture_name(gesture);
            g_gesture_lines[g_gesture_count] = d->current_line;
            g_gesture_count++;
        }
    } else if (g_verbose) {
        printf("L%d %s\n", d->current_line, gesture_name(gesture));
        fflush(stdout);
    } else {
        printf("%s\n", gesture_name(gesture));
        fflush(stdout);
    }
}

static void classify_stream(FILE *in) {
    GestureDetector d;
    memset(&d, 0, sizeof(d));
    d.running = 1;
    d.callback = print_gesture_cb;
    d.callback_context = &d;
    jsonl_replay(in, &d);

    if (g_json) {
        printf("[");
        for (int i = 0; i < g_gesture_count; i++) {
            if (i > 0) printf(",");
            if (g_verbose)
                printf("{\"gesture\":\"%s\",\"line\":%d}",
                       g_gesture_names[i], g_gesture_lines[i]);
            else
                printf("{\"gesture\":\"%s\"}",
                       g_gesture_names[i]);
        }
        printf("]\n");
        fflush(stdout);
    }
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        for (int i = 1; i < argc; i++) {
            if (strcmp(argv[i], "--verbose") == 0 || strcmp(argv[i], "-v") == 0) {
                g_verbose = 1;
            } else if (strcmp(argv[i], "--json") == 0) {
                g_json = 1;
            } else {
                fprintf(stderr, "Unknown option: %s\n", argv[i]);
                fprintf(stderr, "Usage: %s [-v] [--json]\n", argv[0]);
                return 1;
            }
        }

        classify_stream(stdin);

        return 0;
    }
}
