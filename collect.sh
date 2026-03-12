#!/bin/bash
set -e

DIR="$(cd "$(dirname "$0")" && pwd)"
DATA="$DIR/data"
LOG="$DIR/gesture-capture"
DURATION="${1:-10s}"

mkdir -p "$DATA"

collect() {
    local name="$1"
    local prompt="$2"
    local file="$DATA/$name.jsonl"

    echo ""
    echo "=== $name ==="
    echo "$prompt"
    echo ""
    echo "Recording starts in 3 seconds... (duration: $DURATION)"
    sleep 3
    echo ">>> RECORDING NOW <<<"
    "$LOG" "$file" -t "$DURATION"
    lines=$(wc -l < "$file")
    echo "<<< DONE ($lines events) >>>"
    echo ""
    sleep 1
}

echo "Gesture data collection"
echo "Duration per recording: $DURATION"
echo "Output: $DATA/"
echo ""

# Tiptap positive examples
collect "tiptap-slow" \
    "Do SLOW tiptaps: rest one finger, tap with the other. Repeat several times."

collect "tiptap-fast" \
    "Do FAST tiptaps: rest one finger, quick tap with the other. Repeat several times."

collect "tiptap-after-swipe" \
    "Do tiptaps AT THE END of a 2-finger swipe: swipe with 2 fingers, then without lifting one, tap with the other."

# Negative examples - things that should NOT be tiptaps
collect "two-finger-swipe-slow" \
    "Do SLOW 2-finger swipes (up/down/left/right). No tiptaps."

collect "two-finger-swipe-fast" \
    "Do FAST 2-finger swipes with ABRUPT stops. Lift both fingers quickly. This is the edge case."

collect "two-finger-swipe-flick" \
    "Do fast 2-finger FLICK swipes where fingers lift at slightly different times. NO tiptaps."

collect "three-finger-swipe" \
    "Do 3-finger swipes (up/down/left/right). No tiptaps."

collect "idle-touch" \
    "Rest fingers on trackpad, do light touches, move cursor around. Normal usage, no gestures."

collect "single-tap" \
    "Do single-finger taps and clicks. No multi-finger gestures."

collect "pinch-zoom" \
    "Do pinch-to-zoom and rotate gestures. No tiptaps."

echo ""
echo "=== Collection complete ==="
echo "Files in $DATA/:"
ls -lh "$DATA"/*.jsonl
