#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_PATH="$SCRIPT_DIR/audio-defaults.swift"
BINARY_PATH="$SCRIPT_DIR/audio-defaults"
CONFIG_PATH="$SCRIPT_DIR/config.json"
PLIST_LABEL="com.maanu.audio-defaults"
PLIST_PATH="$HOME/Library/LaunchAgents/${PLIST_LABEL}.plist"
LOG_PATH="$HOME/Library/Logs/audio-defaults.log"

echo "==> Installing audio-defaults service"

# Require Swift compiler
if ! command -v swiftc &>/dev/null; then
    echo "Error: swiftc not found. Install Xcode Command Line Tools: xcode-select --install" >&2
    exit 1
fi

# Require source file
if [ ! -f "$SOURCE_PATH" ]; then
    echo "Error: source file not found at $SOURCE_PATH" >&2
    exit 1
fi

# Create directories
mkdir -p "$HOME/Library/LaunchAgents"
mkdir -p "$HOME/Library/Logs"

# Compile
echo "==> Compiling..."
swiftc "$SOURCE_PATH" -o "$BINARY_PATH"
echo "==> Binary compiled: $BINARY_PATH"

# Pick a device interactively from a newline-separated list.
# Args: <prompt label> <newline-separated devices>
# Echoes the chosen name on stdout.
pick_device() {
    local label="$1"
    local devices="$2"
    local count
    count=$(printf '%s\n' "$devices" | grep -c .)

    if [ "$count" -eq 0 ]; then
        echo "Error: no $label devices found" >&2
        exit 1
    fi

    echo "" >&2
    echo "Available $label devices:" >&2
    printf '%s\n' "$devices" | awk '{ printf "  [%d] %s\n", NR, $0 }' >&2

    local choice
    while true; do
        read -r -p "Select default $label device [1-${count}]: " choice </dev/tty
        if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "$count" ]; then
            printf '%s\n' "$devices" | sed -n "${choice}p"
            return
        fi
        echo "Invalid choice." >&2
    done
}

# Enumerate devices via the compiled binary
INPUT_DEVICES=$("$BINARY_PATH" --list-inputs)
OUTPUT_DEVICES=$("$BINARY_PATH" --list-outputs)

INPUT_DEVICE=$(pick_device "input" "$INPUT_DEVICES")
OUTPUT_DEVICE=$(pick_device "output" "$OUTPUT_DEVICES")

# Write config.json
python3 -c "
import json, sys
json.dump({'input': sys.argv[1], 'output': sys.argv[2]}, open(sys.argv[3], 'w'), indent=2)
open(sys.argv[3], 'a').write('\n')
" "$INPUT_DEVICE" "$OUTPUT_DEVICE" "$CONFIG_PATH"

echo ""
echo "==> Wrote config: $CONFIG_PATH"
echo "    input:  $INPUT_DEVICE"
echo "    output: $OUTPUT_DEVICE"

# Write the launchd plist
cat > "$PLIST_PATH" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${PLIST_LABEL}</string>

    <key>ProgramArguments</key>
    <array>
        <string>${BINARY_PATH}</string>
    </array>

    <key>RunAtLoad</key>
    <true/>

    <key>KeepAlive</key>
    <true/>

    <key>StandardOutPath</key>
    <string>${LOG_PATH}</string>

    <key>StandardErrorPath</key>
    <string>${LOG_PATH}</string>
</dict>
</plist>
PLIST

echo "==> Plist written to: $PLIST_PATH"

# Unload first if already running (clean re-install)
if launchctl list | grep -q "$PLIST_LABEL" 2>/dev/null; then
    echo "==> Stopping existing service..."
    launchctl unload "$PLIST_PATH" 2>/dev/null || true
fi

launchctl load "$PLIST_PATH"
echo "==> Service loaded and running"
echo ""
echo "    Config:  $CONFIG_PATH (edit + 'launchctl kickstart -k gui/\$UID/$PLIST_LABEL' to apply)"
echo "    Logs:    tail -f $LOG_PATH"
echo "    Stop:    launchctl unload $PLIST_PATH"
echo "    Restart: $SCRIPT_DIR/uninstall.sh && $SCRIPT_DIR/install.sh"
