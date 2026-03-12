# gesture-tool

Custom macOS trackpad gesture detection using the MultitouchSupport framework.

## Gestures

- **TIPTAP-LEFT / TIPTAP-RIGHT** — hold one finger, tap with another to its left or right
- **3-FINGER-SWIPE-UP / DOWN** — three-finger vertical swipe
- **3-FINGER-CLICK-SWIPE-UP** — three-finger swipe up while clicking

## Build

    make

Binaries are output to `dist/`.

## Tools

| Binary                          | Purpose                                                                    |
| ------------------------------- | -------------------------------------------------------------------------- |
| `gesture-capture`               | Stream raw touch frames as JSONL to stdout                                 |
| `gesture-classify`              | Classify a JSONL touch stream from stdin                                   |
| `gesture-capture-classify`      | Same as `gesture-capture \| gesture-classify` but without JSONL in between |
| `gesture-capture-classify-send` | Do above then send keystrokes (e.g. tiptap → Ctrl+PageUp/Down)             |

```sh
# Save a recording, classify later
gesture-capture -t 10s > recording.jsonl
cat recording.jsonl | gesture-classify

# Verbose (with line numbers)
cat recording.jsonl | gesture-classify -v

# Machine-readable JSON output, this is what we use for tests
cat recording.jsonl | gesture-classify --json -v
```

## Architecture

```dot
digraph GestureTool {
  rankdir=TB;
  node [shape=box];

  mt_types [label="gesture-mt-types.h (MTTouch struct, typedefs)"];
  mt_load [label="gesture-mt-load.h (MT framework loading, now_seconds)"];
  jsonl [label="gesture-jsonl.h (JSONL format: write / replay)"];
  engine [label="gesture-engine.h (detection algorithm, types, analysis)"];
  runtime [label="gesture-runtime.h (callbacks, run loop, globals)"];

  classify [label="gesture-classify.m (engine.h + jsonl.h = offline replay)"];
  capture [label="gesture-capture.m (mt-load.h + jsonl.h = raw JSONL output)"];
  capture_classify [label="gesture-capture-classify.m"];
  capture_classify_send [label="gesture-capture-classify-send.m"];

  mt_types -> mt_load;
  mt_types -> jsonl;

  mt_load -> engine;
  jsonl  -> engine;
  jsonl  -> capture;

  engine  -> runtime;
  engine  -> classify;

  runtime -> capture_classify;
  runtime -> capture_classify_send;
}
```

## Test

    make test

Runs `node test.js` — for each `data/*.jsonl` recording, pipes it through `gesture-classify --json -v` and compares against the matching `data/*.json` expectation file.
