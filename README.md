# Omni

An always-on voice notebook for the Mac. Wear a $16 Seeed XIAO nRF52840 Sense running the open
[Omi](https://github.com/BasedHardware/omi) firmware; Omni receives its microphone over Bluetooth, cuts what you say
into phrases and keeps them as WAV files on your Mac. No cloud, no account, no phone app.

- **Phrases, not hours of silence.** Omni follows the room's noise floor and keeps only what stands out of it, with a
  second and a half before the first word.
- **Local.** Opus is decoded by macOS itself; notes land in `~/Documents/Omni/` as `<date>.wav` + `.json`.
- **Scriptable.** A CLI, an MCP server for agents, and a JSON API on `127.0.0.1:9030`.

## Hardware

1. Seeed XIAO nRF52840 **Sense** (the one with the microphone). A 150-300 mAh LiPo makes it wearable.
2. `make flash`: downloads Omi DK1 1.0.4, checks its sha256 and writes it over USB. No button needed.
3. It advertises as `Friend`. Omni finds it and reconnects whenever it comes back in range.

## Build

`make install` puts `Omni.app` in `~/Applications` and `omni` in `~/.local/bin` (Swift 5.10+, macOS 14+).

Status: early. The recorder core works on real hardware; the app, CLI and transcription are being written.

Omi firmware: BasedHardware/omi, MIT.
