# Touch Mudra

Custom macOS trackpad gesture detection using the MultitouchSupport framework.

## Gestures

- **TIPTAP-LEFT / TIPTAP-RIGHT** — hold one finger, tap with another to its left or right
- **3-FINGER-SWIPE-UP / DOWN** — three-finger vertical swipe
- **3-FINGER-CLICK-SWIPE-UP** — three-finger swipe up while clicking

## Build

    make

Binaries are output to `dist/`.

## Tools

| Binary                | Purpose                                                                    |
| --------------------- | -------------------------------------------------------------------------- |
| `tm-capture`          | Stream raw touch frames as JSONL to stdout                                 |
| `tm-classify`         | Classify a JSONL touch stream from stdin                                   |
| `tm-capture-classify` | Same as `tm-capture \| tm-classify` but without JSONL in between           |
| `touchmudra`          | Do above then send keystrokes (e.g. tiptap → Ctrl+PageUp/Down)            |

```sh
# Save a recording, classify later
tm-capture -t 10s > recording.jsonl
cat recording.jsonl | tm-classify

# Verbose (with line numbers)
cat recording.jsonl | tm-classify -v

# Machine-readable JSON output, this is what we use for tests
cat recording.jsonl | tm-classify --json -v
```

## Architecture

```dot
  digraph TouchMudra {
    rankdir=TB;
    node [shape=box];

    mt_types [label="tm-mt-types.h (MTTouch struct, typedefs)"];
    mt_load [label="tm-mt-load.h (MT framework loading, now_seconds)"];
    jsonl [label="tm-jsonl.h (JSONL format)"];
    engine [label="tm-engine.h (detection algorithm, pure)"];
    runtime [label="tm-runtime.h (callbacks, run loop, globals)"];

    classify [label="tm-classify.m"];
    capture [label="tm-capture.m"];
    capture_classify [label="tm-capture-classify.m"];
    touchmudra [label="touchmudra.m"];

    mt_types -> mt_load;
    mt_types -> jsonl;
    mt_types -> engine;

    jsonl  -> capture;
    mt_load -> capture;

    jsonl   -> classify;
    engine  -> classify;

    engine  -> runtime;
    mt_load -> runtime;

    runtime -> capture_classify;
    runtime -> touchmudra;
  }
```

## Test

    make test

Runs `node test.js` — for each `data/*.jsonl` recording, pipes it through `tm-classify --json -v` and compares against the matching `data/*.json` expectation file.
