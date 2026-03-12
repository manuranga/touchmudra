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

| Binary            | Purpose                                                         |
| ----------------- | --------------------------------------------------------------- |
| `gesture-detect`  | Print detected gestures to stdout in real time                  |
| `gesture-send`    | Detect gestures and send keystrokes (tiptap → Ctrl+PageUp/Down) |
| `gesture-log`     | Stream raw touch frames as JSONL to stdout                      |
| `gesture-classify`| Classify a JSONL touch stream from stdin                        |

`gesture-log` and `gesture-classify` follow Unix conventions — compose them with pipes and redirects:

    # Live pipeline
    dist/gesture-log | dist/gesture-classify

    # Save a recording, classify later
    dist/gesture-log -t 10s > recording.jsonl
    cat recording.jsonl | dist/gesture-classify

    # Verbose (with timestamps)
    cat recording.jsonl | dist/gesture-classify -v

    # Machine-readable JSON output
    cat recording.jsonl | dist/gesture-classify --json

`gesture-send` is a single integrated tool with no JSON intermediary, for low-latency use.

## Architecture

```
                        gesture-mt-types.h
                       (MTTouch struct, typedefs)
                      /          |            \
                     /           |             \
          gesture-common.h   gesture-jsonl.h    gesture-log.m
         (detection logic,   (JSONL format:     (standalone,
          types, analysis)    write / replay)    own MT loading)
              |    \              |     \             |
              |     \______  ____|      |             |
              |            \/           |             |
        gesture-detector.h    gesture-classify.m      |
       (live MT lifecycle:    includes common.h       |
        init, start, run,     then jsonl.h gets:      |
        stop, callbacks,      - detector_flush()      |
        framework loading)    - jsonl_replay()        |
           /        \                                 |
          /          \                                |
  gesture-detect.m  gesture-send.m                    |
                                                      |
                                       jsonl.h without common.h gets:
                                       - touch_state_name()
                                       - jsonl_write_touch_frame()
```

### Header dependency graph

```
gesture-mt-types.h          (no deps)
       ^
       |
gesture-common.h            (types, finger tracking, gesture classification)
       ^
       |
gesture-detector.h          (adds: MT framework, callbacks, run loop)
       ^
      / \
     /   \
gesture-detect.m   gesture-send.m

gesture-common.h + gesture-jsonl.h --> gesture-classify.m
                   gesture-jsonl.h --> gesture-log.m
```

### Data flow

```
Trackpad hardware
       |
       v
MultitouchSupport.framework
       |
       +----> gesture-log ----JSONL----> gesture-classify
       |       (record)      (pipe/file)  (offline replay)
       |
       +----> gesture-detect              (print gestures)
       |
       +----> gesture-send                (send keystrokes)
```

## Test

    make test

Runs `test.js` — for each `data/*.jsonl` recording, pipes it through `gesture-classify --json` and compares the detected gesture set against the matching `data/*.json` expectation file.
