# pianov

A SwiftUI iPhone/iPad app that reads a MIDI file and lights up the piano keys as the song plays.
It shows the notes; it does not make sound.

## What it does

- Parses Standard MIDI Files (format 0 and 1; format 2 is rejected) in `pianov/MidiFile.swift`: header and track
  chunks, delta times, running status, meta and SysEx events, and tempo changes from any track.
  Note On with velocity 0 counts as Note Off; notes pair within their track in file order.
  SMPTE time division is not supported.
- Sizes the keyboard to the song's pitch range (`pianov/KeyboardLayout.swift`) and scrolls it
  sideways when it is wider than the screen. Black keys sit on the gaps between white keys.
- Plays on a wall-clock timer with Play/Pause and Stop, and stops at the end of the song.

The app loads `Mark-Northam-Married-Life-From-Up.mid` from the bundle on launch (810 notes,
D2 to C8, about 2:44).

## Build and run

Open `pianov.xcodeproj` in Xcode 16 or later and run the `pianov` scheme on an iOS 18 simulator
or device.

## Tests

```bash
bash tests/test-piano.sh   # macOS with Swift: parser, keyboard layout and playback checks
xcodebuild -project pianov.xcodeproj -scheme pianov \
  -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO test
```

The project has no package dependencies. CI (`.github/workflows/ci.yml`) runs both on `macos-15` and uploads a rendered keyboard image
(`keyboard-snapshot` artifact) from the simulator test. The expected note count, pitch range and
timings for the bundled song come from an independent Python reading of the same file.

## Limitations

- No audio output, and no file picker: the bundled song is the only input.
- The bundled MIDI file is a third-party arrangement of a film score. Its licence is not
  recorded in this repository.
