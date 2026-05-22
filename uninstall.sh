#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLIST_LABEL="com.maanu.audio-defaults"
PLIST_PATH="$HOME/Library/LaunchAgents/${PLIST_LABEL}.plist"
LOG_PATH="$HOME/Library/Logs/audio-defaults.log"

echo "==> Uninstalling audio-defaults service"

# Unload the service
if launchctl list | grep -q "$PLIST_LABEL" 2>/dev/null; then
    launchctl unload "$PLIST_PATH" 2>/dev/null && echo "==> Service stopped"
else
    echo "==> Service was not running"
fi

# Remove plist
if [ -f "$PLIST_PATH" ]; then
    rm "$PLIST_PATH" && echo "==> Removed: $PLIST_PATH"
fi

# Remove compiled binary
if [ -f "$SCRIPT_DIR/audio-defaults" ]; then
    rm "$SCRIPT_DIR/audio-defaults" && echo "==> Removed: $SCRIPT_DIR/audio-defaults"
fi

# Offer to remove config
if [ -f "$SCRIPT_DIR/config.json" ]; then
    read -r -p "==> Remove config file at $SCRIPT_DIR/config.json? [y/N] " answer
    if [[ "$answer" =~ ^[Yy]$ ]]; then
        rm "$SCRIPT_DIR/config.json" && echo "==> Removed: $SCRIPT_DIR/config.json"
    fi
fi

# Offer to remove logs
if [ -f "$LOG_PATH" ]; then
    read -r -p "==> Remove log file at $LOG_PATH? [y/N] " answer
    if [[ "$answer" =~ ^[Yy]$ ]]; then
        rm "$LOG_PATH" && echo "==> Removed: $LOG_PATH"
    fi
fi

echo "==> Done"
