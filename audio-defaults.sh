#!/bin/bash

INPUT_DEVICE="Samson C01U Pro Mic"
OUTPUT_DEVICE="FiiO K11 R2R"
SWITCH=/opt/homebrew/bin/SwitchAudioSource
POLL_INTERVAL=5

notify() {
    local subtitle="$1"
    local msg="$2"
    osascript -e "display notification \"${msg}\" with title \"Audio Defaults\" subtitle \"${subtitle}\""
}

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"
}

log "Started — watching for '$INPUT_DEVICE' (input) and '$OUTPUT_DEVICE' (output)"

while true; do
    available=$("$SWITCH" -a 2>/dev/null)
    current_input=$("$SWITCH" -t input -c 2>/dev/null)
    current_output=$("$SWITCH" -t output -c 2>/dev/null)

    if echo "$available" | grep -qF "$INPUT_DEVICE"; then
        if [ "$current_input" != "$INPUT_DEVICE" ]; then
            if "$SWITCH" -t input -s "$INPUT_DEVICE" 2>/dev/null; then
                log "Input set to: $INPUT_DEVICE"
                notify "Input" "Set to $INPUT_DEVICE"
            fi
        fi
    fi

    if echo "$available" | grep -qF "$OUTPUT_DEVICE"; then
        if [ "$current_output" != "$OUTPUT_DEVICE" ]; then
            if "$SWITCH" -t output -s "$OUTPUT_DEVICE" 2>/dev/null; then
                log "Output set to: $OUTPUT_DEVICE"
                notify "Output" "Set to $OUTPUT_DEVICE"
            fi
        fi
    fi

    sleep "$POLL_INTERVAL"
done
