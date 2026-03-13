// gesture-jsonl.h: Shared JSONL serialization and replay for gesture recordings.
//
// Available when gesture-engine.h has NOT been included (i.e. gesture-capture):
//   touch_state_name()        — human-readable touch state
//   jsonl_write_touch_frame() — serialize one MTTouch frame to a JSONL file
//
// Available when gesture-engine.h has been included first (i.e. gesture-classify):
//   jsonl_replay()            — replay a JSONL file through a GestureDetector
//
// This header is the single source of truth for the on-disk format.
// gesture-capture uses jsonl_write_touch_frame to record, gesture-classify uses
// jsonl_replay to play back, so both sides always stay in sync.

#ifndef GESTURE_JSONL_H
#define GESTURE_JSONL_H

#include "gesture-mt-types.h"
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>

#ifndef GESTURE_ENGINE_H

static const char *touch_state_name(int state) {
    switch (state) {
        case 0: return "not_tracking";
        case 1: return "start_in_range";
        case 2: return "hover_in_range";
        case 3: return "make_touch";
        case 4: return "touching";
        case 5: return "break_touch";
        case 6: return "linger_in_range";
        case 7: return "out_of_range";
        default: return "unknown";
    }
}

// Write one touch_frame line to a JSONL file.
// Caller is responsible for fflush if needed.
static void jsonl_write_touch_frame(FILE *out, double wall_time, double elapsed,
    double mt_timestamp, int frame_num, uint64_t device_id,
    MTTouch *touches, int numTouches)
{
    fprintf(out,
        "{\"type\":\"touch_frame\",\"wall_time\":%.6f,\"elapsed\":%.6f,"
        "\"mt_timestamp\":%.6f,\"frame\":%d,\"device_id\":%llu,"
        "\"num_touches\":%d,\"touches\":[",
        wall_time, elapsed, mt_timestamp, frame_num,
        (unsigned long long)device_id, numTouches);

    for (int i = 0; i < numTouches; i++) {
        MTTouch *t = &touches[i];
        if (i > 0) fprintf(out, ",");
        fprintf(out,
            "{\"id\":%d,\"finger_id\":%d,\"hand_id\":%d,"
            "\"state\":%d,\"state_name\":\"%s\","
            "\"norm_x\":%.6f,\"norm_y\":%.6f,"
            "\"norm_vel_x\":%.6f,\"norm_vel_y\":%.6f,"
            "\"abs_x\":%.6f,\"abs_y\":%.6f,"
            "\"abs_vel_x\":%.6f,\"abs_vel_y\":%.6f,"
            "\"size\":%.6f,\"angle\":%.6f,"
            "\"major_axis\":%.6f,\"minor_axis\":%.6f,"
            "\"density\":%.6f}",
            t->identifier, t->fingerID, t->handID,
            t->state, touch_state_name(t->state),
            t->normalized.position.x, t->normalized.position.y,
            t->normalized.velocity.x, t->normalized.velocity.y,
            t->absoluteVector.position.x, t->absoluteVector.position.y,
            t->absoluteVector.velocity.x, t->absoluteVector.velocity.y,
            t->size, t->angle,
            t->majorAxis, t->minorAxis,
            t->density);
    }

    fprintf(out, "]}\n");
}

#else // GESTURE_ENGINE_H — replay mode

// Flush remaining active fingers as completed
static void detector_flush(GestureDetector *d) {
    for (int i = 0; i < MAX_FINGERS; i++) {
        if (d->fingers[i].active && d->fingers[i].frame_count >= 2) {
            detector_add_completed(d, &d->fingers[i]);
        }
        d->fingers[i].active = 0;
    }
    if (d->completed_count >= 3) {
        detector_try_three_finger_swipe(d);
    }
}

// Replay all events from a JSONL stream through a GestureDetector.
// Reads line-by-line from `in` (stdin, or an open file) so it works both as
// a pipeline consumer and for recorded files.
// Handles touch_frame events and cg_event click events.
// Caller must initialize d (running=1, callback, etc.) before calling.
// Calls detector_flush() at end.
static void jsonl_replay(FILE *in, GestureDetector *d) {
    char buf[65536];
    int line_number = 0;
    while (fgets(buf, sizeof(buf), in)) {
        line_number++;
        d->current_line = line_number;
        @autoreleasepool {
            NSString *line = [NSString stringWithUTF8String:buf];
            if (!line) continue;
            line = [line stringByTrimmingCharactersInSet:
                    [NSCharacterSet newlineCharacterSet]];
            if (line.length == 0) continue;

            NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
            NSDictionary *event = [NSJSONSerialization JSONObjectWithData:data
                                                                  options:0
                                                                    error:nil];
            if (!event) continue;

            NSString *type = event[@"type"];

            if ([type isEqualToString:@"touch_frame"]) {
                NSArray *touchArray = event[@"touches"];
                int numTouches = (int)touchArray.count;

                MTTouch mtTouches[16];
                if (numTouches > 16) numTouches = 16;
                memset(mtTouches, 0, sizeof(mtTouches));

                for (int i = 0; i < numTouches; i++) {
                    NSDictionary *t = touchArray[i];
                    mtTouches[i].identifier = [t[@"id"] intValue];
                    mtTouches[i].state      = [t[@"state"] intValue];
                    mtTouches[i].normalized.position.x = [t[@"norm_x"] floatValue];
                    mtTouches[i].normalized.position.y = [t[@"norm_y"] floatValue];
                    mtTouches[i].normalized.velocity.x = [t[@"norm_vel_x"] floatValue];
                    mtTouches[i].normalized.velocity.y = [t[@"norm_vel_y"] floatValue];
                    mtTouches[i].size    = [t[@"size"] floatValue];
                    mtTouches[i].density = [t[@"density"] floatValue];
                }

                d->current_time = [event[@"elapsed"] doubleValue];
                detector_process_frame(d, mtTouches, numTouches);

            } else if ([type isEqualToString:@"cg_event"]) {
                NSString *eventType = event[@"event_type"];
                if ([eventType isEqualToString:@"left_mouse_down"] ||
                    [eventType isEqualToString:@"right_mouse_down"] ||
                    [eventType isEqualToString:@"other_mouse_down"]) {
                    d->mouse_down = 1;
                    if (d->three_finger_active) d->click_during_3finger = 1;
                } else if ([eventType isEqualToString:@"left_mouse_up"] ||
                           [eventType isEqualToString:@"right_mouse_up"] ||
                           [eventType isEqualToString:@"other_mouse_up"]) {
                    d->mouse_down = 0;
                }
            }
        }
    }

    detector_flush(d);
}

#endif // GESTURE_ENGINE_H

#endif // GESTURE_JSONL_H
