# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A macOS launchd service that auto-selects preferred default input/output audio devices the moment they appear (e.g., when a USB mic or DAC is plugged in) and pins their volume to max. Location-independent: `install.sh` and `uninstall.sh` resolve their own directory via `BASH_SOURCE`, and the Swift binary resolves `config.json` relative to its own executable path. Clone anywhere and run.

## Build / install / run

```bash
./install.sh      # compile Swift, prompt for input+output device, write config.json, load LaunchAgent
./uninstall.sh    # unload LaunchAgent, remove binary + plist (prompts for config/logs)
swiftc audio-defaults.swift -o audio-defaults   # compile only
./audio-defaults --list-inputs   # enumerate input devices (used by install.sh)
./audio-defaults --list-outputs  # enumerate output devices
```

After editing `config.json` (lives next to the binary), apply without reinstall:

```bash
launchctl kickstart -k gui/$UID/com.maanu.audio-defaults
tail -f ~/Library/Logs/audio-defaults.log
launchctl unload ~/Library/LaunchAgents/com.maanu.audio-defaults.plist   # stop
```

No test suite. No linter. Single Swift file, two bash scripts.

## Architecture

- `audio-defaults.swift` — the daemon. Uses CoreAudio directly (no third-party deps). On launch: reads `config.json` from the binary's own directory (resolved via `Bundle.main.executablePath`) as `{input, output}` device names, applies defaults for any matching device already present, then registers an `AudioObjectAddPropertyListenerBlock` on `kAudioHardwarePropertyDevices` so device add/remove fires `handleChange`. Diff against `previousInputs`/`previousOutputs` sets — only newly-added devices trigger `apply()`, so the user can still manually switch defaults without the daemon fighting them. The initial pass uses `initial: true` to treat every connected device as "added".
- `apply()` calls `setDefault()` (sets system default) then `setVolumeMax()` which iterates elements 0…8 setting `kAudioDevicePropertyVolumeScalar = 1.0` on any settable element — covers both master-element and per-channel volume devices.
- `install.sh` — compiles, prompts interactively over `/dev/tty`, writes `config.json` via inline python3, generates the LaunchAgent plist with `RunAtLoad` + `KeepAlive`, and loads it. Logs to `~/Library/Logs/audio-defaults.log`.
- `audio-defaults.sh` — **legacy**. Predecessor that polls `SwitchAudioSource` (Homebrew) every 5s with hardcoded device names. Superseded by the Swift daemon; kept for reference. Don't extend it.

## Key constraints

- `SCRIPT_DIR` in `install.sh`/`uninstall.sh` is derived from `BASH_SOURCE` (the script's own directory). The Swift binary resolves `config.json` via `Bundle.main.executablePath`. Everything is anchored to the repo's checkout location — no `~/scripts/` assumption.
- The plist label `com.maanu.audio-defaults` is duplicated across `install.sh` and `uninstall.sh` — keep them in sync.
- Device matching is by exact name string (`getName($0) == name`). Renaming a device in Audio MIDI Setup will silently stop matching.
