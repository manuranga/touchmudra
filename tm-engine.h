// tm-engine.h: Multitouch gesture detection types and logic
// Used by tm-capture-classify, touchmudra (via tm-runtime.h), and tm-classify

#ifndef TM_ENGINE_H
#define TM_ENGINE_H

#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#include <signal.h>
#include <math.h>

#include "tm-mt-types.h"

// --- Finger tracking ---

#define MAX_FINGERS 16
#define MAX_FRAMES 256

typedef struct {
    double time;
    float norm_x, norm_y;
    float vel_x, vel_y;
    float size;
    float density;
    int state;
    int num_touches;    // total touches in frame (including hover)
    int num_touching;   // only touching fingers (state 3/4)
} FingerFrame;

typedef struct {
    int id;
    int active;
    int frame_count;
    FingerFrame frames[MAX_FRAMES];
} FingerSegment;

typedef struct {
    double duration;
    float max_vel;
    float mean_size;
    float mean_density;
    float displacement;
    float disp_x, disp_y;
    float avg_x, avg_y;
    int frame_count;
    int max_concurrent;
} SegmentStats;

// --- Gesture types ---

typedef enum {
    GESTURE_TIPTAP_LEFT = 1,
    GESTURE_TIPTAP_RIGHT,
    GESTURE_3F_SWIPE_UP,
    GESTURE_3F_SWIPE_DOWN,
    GESTURE_3F_CLICK_SWIPE_UP,
} GestureType;

static const char *gesture_name(GestureType g) {
    switch (g) {
        case GESTURE_TIPTAP_LEFT:        return "TIPTAP-LEFT";
        case GESTURE_TIPTAP_RIGHT:       return "TIPTAP-RIGHT";
        case GESTURE_3F_SWIPE_UP:        return "3-FINGER-SWIPE-UP";
        case GESTURE_3F_SWIPE_DOWN:      return "3-FINGER-SWIPE-DOWN";
        case GESTURE_3F_CLICK_SWIPE_UP:  return "3-FINGER-CLICK-SWIPE-UP";
    }
}

// --- Callback type for gesture events ---
typedef void (*GestureCallback)(GestureType gesture, void *context);

// --- Detector state ---

typedef struct {
    FingerSegment fingers[MAX_FINGERS];
    volatile sig_atomic_t running;
    volatile int mouse_down;
    volatile int click_during_3finger;
    volatile int three_finger_active;
    double last_gesture_time;
    double start_time;
    FingerSegment completed[16];
    int completed_count;
    double current_time;  // set by touch_callback or offline replay
    int current_line;     // set by jsonl_replay, 1-based input line number
    GestureCallback callback;
    void *callback_context;
    CFMachPortRef event_tap;
} GestureDetector;

#define GESTURE_COOLDOWN 0.3
#define COMPLETED_BUF_SIZE 16
// Ignore tiptap fingers within this fraction of the left/right trackpad edge.
// Catches accidental thumb/palm grazes; real tiptaps stay above ~0.20.
#define TIPTAP_EDGE_MARGIN 0.06f
// Right-handed users tap at a slight angle; correct by rotating the
// tap-hold vector 30° clockwise so a "horizontal" tap reads as pure-x.
#define TIPTAP_ANGLE_RIGHT_HANDED_CORRECTION_DEG 30.0f
#define TIPTAP_ANGLE_RIGHT_HANDED_CORRECTION_RAD (TIPTAP_ANGLE_RIGHT_HANDED_CORRECTION_DEG * (float)M_PI / 180.0f)
// Maximum distance between hold and tap fingers (normalized coords).
// Derived from test data max (0.386) + 20% buffer.
#define TIPTAP_MAX_DIST 0.464f
// Minimum size to classify a touch as a palm (excluded from finger counts).
#define PALM_MIN_SIZE 1.5f

static SegmentStats analyze_segment(FingerSegment *seg) {
    SegmentStats s = {0};
    if (seg->frame_count < 2) return s;

    FingerFrame *first = &seg->frames[0];
    FingerFrame *last = &seg->frames[seg->frame_count - 1];

    s.duration = last->time - first->time;
    s.frame_count = seg->frame_count;
    s.disp_x = last->norm_x - first->norm_x;
    s.disp_y = last->norm_y - first->norm_y;
    s.displacement = sqrtf(s.disp_x * s.disp_x + s.disp_y * s.disp_y);

    float sum_size = 0, sum_density = 0, sum_x = 0, sum_y = 0;
    for (int i = 0; i < seg->frame_count; i++) {
        FingerFrame *f = &seg->frames[i];
        float vel = sqrtf(f->vel_x * f->vel_x + f->vel_y * f->vel_y);
        if (vel > s.max_vel) s.max_vel = vel;
        sum_size += f->size;
        sum_density += f->density;
        sum_x += f->norm_x;
        sum_y += f->norm_y;
        if (f->num_touching > s.max_concurrent) s.max_concurrent = f->num_touching;
    }
    s.mean_size = sum_size / seg->frame_count;
    s.mean_density = sum_density / seg->frame_count;
    s.avg_x = sum_x / seg->frame_count;
    s.avg_y = sum_y / seg->frame_count;

    return s;
}

static FingerSegment *detector_find_finger(GestureDetector *d, int id) {
    for (int i = 0; i < MAX_FINGERS; i++) {
        if (d->fingers[i].active && d->fingers[i].id == id)
            return &d->fingers[i];
    }
    return NULL;
}

static FingerSegment *detector_alloc_finger(GestureDetector *d, int id) {
    for (int i = 0; i < MAX_FINGERS; i++) {
        if (!d->fingers[i].active) {
            d->fingers[i].id = id;
            d->fingers[i].active = 1;
            d->fingers[i].frame_count = 0;
            return &d->fingers[i];
        }
    }
    return NULL;
}

static void detector_emit(GestureDetector *d, GestureType gesture) {
    d->last_gesture_time = d->current_time;
    if (d->callback) d->callback(gesture, d->callback_context);
}

// Phase 1: Detect tiptap on new contact or make_touch transition.
// is_new=1: finger just appeared (on_contact path — hold must have been alone)
// is_new=0: tracked finger transitioned to state 3 (make_touch path — hold must
//           have been the only touching finger continuously for >= 0.5s)
static void detector_check_tiptap_on_touch(GestureDetector *d, MTTouch *tap_touch, int is_new) {
    if (d->current_time - d->last_gesture_time < GESTURE_COOLDOWN) return;
    if (is_new && tap_touch->state < 3) return;
    if (tap_touch->size <= 0.25) return;
    if (tap_touch->density <= 0.4) return;

    float tap_x = tap_touch->normalized.position.x;
    if (tap_x < TIPTAP_EDGE_MARGIN || tap_x > 1.0f - TIPTAP_EDGE_MARGIN) return;

    // Reject make_touch if the finger hovered for too many frames first.
    // A real tiptap arrives suddenly; a scroll finger descends gradually.
    if (!is_new) {
        FingerSegment *tap_seg = detector_find_finger(d, tap_touch->identifier);
        if (tap_seg && tap_seg->frame_count > 2) return;
    }

    for (int i = 0; i < MAX_FINGERS; i++) {
        if (!d->fingers[i].active) continue;
        if (d->fingers[i].id == tap_touch->identifier) continue;
        if (d->fingers[i].frame_count < 2) continue;

        SegmentStats hold = analyze_segment(&d->fingers[i]);
        if (hold.mean_size >= 2.0) continue;
        if (hold.avg_x < TIPTAP_EDGE_MARGIN || hold.avg_x > 1.0f - TIPTAP_EDGE_MARGIN) continue;

        if (is_new) {
            if (hold.duration < 0.15) continue;
            if (hold.max_concurrent != 1) continue;
        } else {
            if (hold.displacement >= 0.05) continue;
            FingerFrame *last_f = &d->fingers[i].frames[d->fingers[i].frame_count - 1];
            if (last_f->num_touching != 1) continue;
            double alone_start = last_f->time;
            for (int j = d->fingers[i].frame_count - 2; j >= 0; j--) {
                if (d->fingers[i].frames[j].num_touching != 1) break;
                alone_start = d->fingers[i].frames[j].time;
            }
            if (d->current_time - alone_start < 0.5) continue;
        }

        float dx = tap_touch->normalized.position.x - hold.avg_x;
        float dy = tap_touch->normalized.position.y - hold.avg_y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 0.03 && dist < TIPTAP_MAX_DIST) {
            float angle = atan2f(dy, dx) - TIPTAP_ANGLE_RIGHT_HANDED_CORRECTION_RAD;
            if (angle > -M_PI/3 && angle < M_PI/3)
                detector_emit(d, GESTURE_TIPTAP_RIGHT);
            else if (fabsf(angle) > 2*M_PI/3)
                detector_emit(d, GESTURE_TIPTAP_LEFT);
        }
        return;
    }
}

// Phase 2: Detect tiptap on finger disappearance (fallback for tiptap-after-swipe).
static void detector_check_tiptap_on_lift(GestureDetector *d, FingerSegment *completed) {
    if (d->current_time - d->last_gesture_time < GESTURE_COOLDOWN) return;

    SegmentStats tap = analyze_segment(completed);

    if (tap.duration < 0.020 || tap.duration > 0.150) return;
    if (tap.max_vel >= 3.0) return;
    if (tap.displacement >= 0.05) return;
    if (tap.max_concurrent < 2) return;
    if (tap.mean_size <= 0.25) return;
    if (tap.mean_density <= 0.4) return;

    // Ignore taps near left/right edge
    if (tap.avg_x < TIPTAP_EDGE_MARGIN || tap.avg_x > 1.0f - TIPTAP_EDGE_MARGIN) return;

    for (int i = 0; i < MAX_FINGERS; i++) {
        if (!d->fingers[i].active) continue;
        if (d->fingers[i].id == completed->id) continue;

        SegmentStats hold = analyze_segment(&d->fingers[i]);
        if (hold.mean_size >= 2.0) continue;
        if (hold.avg_x < TIPTAP_EDGE_MARGIN || hold.avg_x > 1.0f - TIPTAP_EDGE_MARGIN) continue;
        if (hold.duration <= tap.duration) continue;

        // Hold must have been the only touching finger for >= 0.15s
        double alone_dur = 0;
        for (int j = 1; j < d->fingers[i].frame_count; j++) {
            if (d->fingers[i].frames[j].num_touching == 1 &&
                d->fingers[i].frames[j - 1].num_touching == 1) {
                alone_dur += d->fingers[i].frames[j].time - d->fingers[i].frames[j - 1].time;
            }
        }
        if (alone_dur < 0.15) continue;

        float dx = tap.avg_x - hold.avg_x;
        float dy = tap.avg_y - hold.avg_y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 0.03 && dist < TIPTAP_MAX_DIST) {
            float angle = atan2f(dy, dx) - TIPTAP_ANGLE_RIGHT_HANDED_CORRECTION_RAD;
            if (angle > -M_PI/3 && angle < M_PI/3)
                detector_emit(d, GESTURE_TIPTAP_RIGHT);
            else if (fabsf(angle) > 2*M_PI/3)
                detector_emit(d, GESTURE_TIPTAP_LEFT);
        }
        return;
    }
}

static void detector_add_completed(GestureDetector *d, FingerSegment *seg) {
    if (d->completed_count < COMPLETED_BUF_SIZE) {
        d->completed[d->completed_count++] = *seg;
    }
}

static void detector_try_three_finger_swipe(GestureDetector *d) {
    if (d->current_time - d->last_gesture_time < GESTURE_COOLDOWN) return;
    if (d->completed_count < 3) return;

    for (int start = d->completed_count - 3; start >= 0 && start >= d->completed_count - 6; start--) {
        for (int end = start + 2; end < d->completed_count && end < start + 4; end++) {
            if (end - start + 1 < 3) continue;

            float total_disp_y = 0;
            int valid = 1;
            double earliest_start = 1e18, latest_end = 0;
            double latest_start = 0, earliest_end = 1e18;
            int had_click = d->click_during_3finger;

            for (int i = start; i <= end && i < start + 3; i++) {
                SegmentStats s = analyze_segment(&d->completed[i]);
                if (s.max_concurrent < 3) { valid = 0; break; }
                if (s.displacement < 0.10) { valid = 0; break; }
                if (s.duration < 0.10 || s.duration > 2.0) { valid = 0; break; }

                total_disp_y += s.disp_y;
                double seg_start = d->completed[i].frames[0].time;
                double seg_end = d->completed[i].frames[d->completed[i].frame_count - 1].time;
                if (seg_start < earliest_start) earliest_start = seg_start;
                if (seg_start > latest_start) latest_start = seg_start;
                if (seg_end > latest_end) latest_end = seg_end;
                if (seg_end < earliest_end) earliest_end = seg_end;
            }

            if (!valid) continue;
            if (latest_end - earliest_start > 2.0) continue;
            if (latest_start >= earliest_end) continue;

            float avg_disp_y = total_disp_y / 3.0f;
            if (fabsf(avg_disp_y) > 0.20) {
                GestureType gesture;
                if (avg_disp_y > 0) {
                    gesture = had_click ? GESTURE_3F_CLICK_SWIPE_UP : GESTURE_3F_SWIPE_UP;
                } else {
                    gesture = GESTURE_3F_SWIPE_DOWN;
                }
                detector_emit(d, gesture);
                d->click_during_3finger = 0;
                d->completed_count = 0;
                return;
            }
        }
    }

    // Expire old completed segments
    double cutoff = d->current_time - 1.0;
    int new_count = 0;
    for (int i = 0; i < d->completed_count; i++) {
        double end_time = d->completed[i].frames[d->completed[i].frame_count - 1].time;
        if (end_time > cutoff) {
            if (new_count != i) d->completed[new_count] = d->completed[i];
            new_count++;
        }
    }
    d->completed_count = new_count;
}

// Core frame processing. Caller must set d->current_time before calling.
static void detector_process_frame(GestureDetector *d, MTTouch *touches, int numTouches) {
    int touching_count = 0;
    for (int i = 0; i < numTouches; i++) {
        if (touches[i].state == 3 || touches[i].state == 4) {
            float tx = touches[i].normalized.position.x;
            if (tx < TIPTAP_EDGE_MARGIN || tx > 1.0f - TIPTAP_EDGE_MARGIN)
                continue;
            if (touches[i].size >= PALM_MIN_SIZE)
                continue;
            touching_count++;
        }
    }

    if (touching_count >= 3) {
        if (!d->three_finger_active) {
            d->three_finger_active = 1;
            d->click_during_3finger = d->mouse_down;
        }
        if (d->mouse_down) d->click_during_3finger = 1;
    } else if (touching_count == 0) {
        d->three_finger_active = 0;
    }

    // Find disappeared fingers
    for (int i = 0; i < MAX_FINGERS; i++) {
        if (!d->fingers[i].active) continue;
        int found = 0;
        for (int j = 0; j < numTouches; j++) {
            if (touches[j].identifier == d->fingers[i].id) { found = 1; break; }
        }
        if (!found) {
            if (d->fingers[i].frame_count >= 2) {
                detector_check_tiptap_on_lift(d, &d->fingers[i]);
                detector_add_completed(d, &d->fingers[i]);
                detector_try_three_finger_swipe(d);
            }
            d->fingers[i].active = 0;
        }
    }

    // Phase 1: Check for tiptap on new contact or make_touch transition
    for (int i = 0; i < numTouches; i++) {
        MTTouch *t = &touches[i];
        int is_new = !detector_find_finger(d, t->identifier);
        if (is_new || t->state == 3)
            detector_check_tiptap_on_touch(d, t, is_new);
    }

    // Update/add present fingers
    for (int i = 0; i < numTouches; i++) {
        MTTouch *t = &touches[i];
        FingerSegment *seg = detector_find_finger(d, t->identifier);
        if (!seg) {
            seg = detector_alloc_finger(d, t->identifier);
            if (!seg) continue;
        }
        if (seg->frame_count < MAX_FRAMES) {
            FingerFrame *f = &seg->frames[seg->frame_count++];
            f->time = d->current_time;
            f->norm_x = t->normalized.position.x;
            f->norm_y = t->normalized.position.y;
            f->vel_x = t->normalized.velocity.x;
            f->vel_y = t->normalized.velocity.y;
            f->size = t->size;
            f->density = t->density;
            f->state = t->state;
            f->num_touches = numTouches;
            f->num_touching = touching_count;
        }
    }
}


#endif // TM_ENGINE_H
