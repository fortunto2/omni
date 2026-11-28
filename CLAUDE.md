# Omni — always-on voice notebook (Mac + Omi-firmware wearable)

PUBLIC repo (github.com/fortunto2/omni). No personal names, paths, account ids or recordings in git.

## What works (measured 2026-11-28, moved here from fm1-lab/catch where it was prototyped)
- Hardware: Seeed XIAO nRF52840 Sense flashed with Omi DK1 1.0.4 via `firmware/flash.sh` (serial DFU, 1200-baud
  touch, no button). Advertises `Friend`; once Omi runs there is no USB serial.
- BLE: service 19B10000-E8F2-537E-4F6C-D104768A1214, audio 19B10001 (notify), codec 19B10002 (= 20, Opus 16 kHz,
  10 ms / 160-sample frames), battery 0x180F/0x2A19. Packet = uint16 LE counter, sub-index, frame bytes.
  589 frames in 6 s, 0 lost. macOS decodes Opus with AVAudioConverter (kAudioFormatOpus), no libopus needed.
- `OmniCore`: `OmiPacketizer` (pure), `OmiLink` (CoreBluetooth, auto-reconnect), `OpusDecoder`, `NoiseFloor` (pure),
  `Gate` (pure, from fm1-lab), `Recorder` (phrases = 10 dB over the floor, 1.5 s pre-roll, 6 s release; writes
  `<date>.wav` 16 kHz 16-bit + `.json`), `Server` (HTTP 127.0.0.1:9030: /status /notes /arm /record /stop /margin
  /delete). Tests: `make test`.

## To do (in order)
1. `Sources/omni/main.swift`: CLI `run | status | notes [N] | record | stop | arm on|off | margin DB | mcp`
   (copy the shape of fm1-lab/catch/Sources/fm1catch/{main,MCP}.swift: HTTP client + stdio JSON-RPC MCP).
2. `Sources/OmniApp`: SwiftUI app, toolbar segmented tabs (TabView renders nothing on macOS 27): **Now** (device,
   battery, live wave, recording state, margin slider, record button) and **Notes** (grid of cards: waveform,
   play, time, transcript text, delete, drag the wav out). Menu-bar extra. Pattern: fm1-lab/catch/Sources/CatchApp.
   Never block the recorder queue from the UI or HTTP: `snapshot()` is lock-based on purpose.
3. Transcription: local mlx-whisper (or WhisperKit) per finished note -> `<stem>.txt` + `text` in json; search.
4. Register the MCP in the user's tools; `make install`; README screenshots.

## Rules
- Swift: SwiftLint (`.swiftlint.yml`: short DSP-style names allowed). Sign with the Apple Development identity
  (Makefile `SIGN`) so the Bluetooth permission survives rebuilds.
- macOS is case-insensitive: never name two targets that differ only by case (`omni` vs `Omni` collided once).
