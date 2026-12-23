# pianov

A SwiftUI iPhone/iPad app that reads a MIDI file and lights up the piano keys as the song plays.
It shows the notes; it does not make sound.

## What it does

- Parses Standard MIDI Files (format 0 and 1; format 2 is rejected) in `pianov/MidiFile.swift`: header and track
  chunks, delta times, running status, meta and SysEx events, and tempo changes from any track.
  Note On with velocity 0 counts as Note Off; notes pair within their track in file order.
  SMPTE time division is not supported.
- Leaves out channel 10, which General MIDI reserves for percussion: its note numbers pick drums,
  not piano keys. A file with only percussion is rejected with that reason.
- Sizes the keyboard to the song's pitch range (`pianov/KeyboardLayout.swift`) and scrolls it
  sideways when it is wider than the screen. Black keys sit on the gaps between white keys.
- Plays on a wall-clock timer with Play/Pause and Stop, and stops at the end of the song.

The app loads `Mark-Northam-Married-Life-From-Up.mid` from the bundle on launch (810 notes,
D2 to C8, about 2:44).

## Open your own MIDI file

Tap **Open MIDI File…** and choose a `.mid` file in the Files picker (on the device, in iCloud
Drive or from another file provider). The file name appears under the title. The new song starts
paused at 0:00 at 1× with no loop. If the file can't be read or isn't a supported MIDI file, the
app shows the reason and keeps the current song, position, speed and loop.

## Practice a passage

Pause and drag the song position slider to the beginning of a passage. Tap **Set A**,
move forward, then tap **Set B**. The playhead returns to A. Tap **Play** to repeat
the passage. You can also mark both points while playing.

- Choose 0.5×, 0.75×, 1× or 1.25×. The clock and markers always show song time.
- B must be later than A. Playback includes A and wraps at B, keeping the time
  past B even if a timer callback arrives late.
- **Pause** keeps the loop. **Clear** continues from the current position.
  Moving the slider outside the loop clears it. **Stop** clears both markers
  and rewinds, keeping your speed until the next song load.

## Build and run

Open `pianov.xcodeproj` in Xcode 16 or later and run the `pianov` scheme on an iOS 18 simulator
or device.

## Tests

```bash
bash tests/test-piano.sh   # macOS with Swift: parser, keyboard layout and playback checks
xcodebuild -project pianov.xcodeproj -scheme pianov \
  -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO test
```

The project has no package dependencies. CI (`.github/workflows/ci.yml`) runs the Swift checks and simulator tests, including the practice controls, on `macos-15` and uploads a rendered keyboard image
(`keyboard-snapshot` artifact) from the simulator test. The expected note count, pitch range and
timings for the bundled song come from an independent Python reading of the same file.

## Limitations

- No audio output.
- Drums that a file puts on another channel (a GS or XG setting) still show as piano notes.
- Picked songs aren't remembered. Each launch opens the bundled song again.
- The bundled MIDI file is a third-party arrangement of a film score. Its licence is not
  recorded in this repository.
