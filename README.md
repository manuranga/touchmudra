# gesture-tool

Custom macOS trackpad gesture detection using the private MultitouchSupport framework.

## Gestures

- **TIPTAP-LEFT / TIPTAP-RIGHT** — hold one finger, tap with another to its left or right
- **3-FINGER-SWIPE-UP / DOWN** — three-finger vertical swipe
- **3-FINGER-CLICK-SWIPE-UP** — three-finger swipe up while clicking

## Build

    make

Binaries are output to `dist/`.

## Tools

| Binary                          | Purpose                                                        |
| ------------------------------- | -------------------------------------------------------------- | ---------------------------------------------- |
| `gesture-capture`               | Stream raw touch frames as JSONL to stdout                     |
| `gesture-classify`              | Classify a JSONL touch stream from stdin                       |
| `gesture-capture-classify`      | Same as `gesture-capture                                       | gesture-classify` but without JSONL in between |
| `gesture-capture-classify-send` | Do above then send keystrokes (e.g. tiptap → Ctrl+PageUp/Down) |

    # Save a recording, classify later
    gesture-capture -t 10s > recording.jsonl
    cat recording.jsonl | gesture-classify

    # Verbose (with line numbers)
    cat recording.jsonl | gesture-classify -v

    # Machine-readable JSON output, this is what we use for tests
    cat recording.jsonl | gesture-classify --json -v

## Architecture

```
              gesture-mt-types.h
             (MTTouch struct, typedefs)
              /              \
             /                \
    gesture-mt-load.h      gesture-jsonl.h
   (MT framework loading,  (JSONL format:
    now_seconds)            write / replay)
      /          \            |         \
     /            \           |          \
gesture-common.h   \         |       gesture-capture.m
(detection logic,   \        |
 types, analysis)    \       |
     |                \      |
gesture-detector.h          gesture-classify.m
(live MT lifecycle:          includes common.h
 init, start, run,          then jsonl.h gets:
 stop, callbacks)           - detector_flush()
    /        \              - jsonl_replay()
   /          \
gesture-capture-   gesture-capture-
classify.m     classify-send.m
```

### Header dependency graph

```
gesture-mt-types.h          (no deps)
       ^
       |
gesture-mt-load.h           (MT framework dlopen, now_seconds)
       ^
      / \
     /   \
gesture-common.h            (types, finger tracking, gesture classification)
     ^                               |
     |                          gesture-capture.m (uses mt-load directly)
gesture-detector.h          (adds: callbacks, run loop)
       ^
      / \
     /   \
gesture-capture-classify.m   gesture-capture-classify-send.m

gesture-common.h + gesture-jsonl.h --> gesture-classify.m
gesture-mt-load.h + gesture-jsonl.h --> gesture-capture.m
```

### Data flow

```
Trackpad hardware
       |
       v
MultitouchSupport.framework
       |
       +----> gesture-capture ----JSONL----> gesture-classify
       |       (record)      (pipe/file)  (offline replay)
       |
       +----> gesture-capture-classify         (print gestures)
       |
       +----> gesture-capture-classify-send   (send keystrokes)
```

## Test

    make test

Runs `node test.js` — for each `data/*.jsonl` recording, pipes it through `gesture-classify --json -v` and compares against the matching `data/*.json` expectation file.
