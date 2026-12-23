import Foundation

// Regression checks for the MIDI parser, keyboard geometry and playback clock.
// Built with swiftc on macOS by tests/test-piano.sh; no simulator needed.

struct TestFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

func check(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw TestFailure(message()) }
}

func close(_ a: Double, _ b: Double, tolerance: Double = 1e-6) -> Bool { abs(a - b) <= tolerance }

/// Builds a Standard MIDI File from raw track bodies.
func smf(format: UInt16 = 1, division: UInt16 = 480, tracks: [[UInt8]]) -> Data {
    func be(_ value: Int, _ count: Int) -> [UInt8] { (0..<count).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }
    var bytes: [UInt8] = Array("MThd".utf8)
    bytes += be(6, 4)
    bytes += be(Int(format), 2)
    bytes += be(tracks.count, 2)
    bytes += be(Int(division), 2)
    for track in tracks {
        bytes += Array("MTrk".utf8)
        bytes += be(track.count, 4)
        bytes += track
    }
    return Data(bytes)
}

let endOfTrack: [UInt8] = [0x00, 0xFF, 0x2F, 0x00]

func expectError(_ expected: MidiFileError, _ data: Data, _ label: String) throws {
    do {
        _ = try MidiFileParser.notes(from: data)
        throw TestFailure("\(label): parsed without error")
    } catch let error as MidiFileError {
        try check(error == expected, "\(label): got \(error), expected \(expected)")
    }
}

@main
struct PianoTests {
    static func main() throws {
        let tests: [(String, () throws -> Void)] = [
            ("bundled song parses like the reference reader", bundledSong),
            ("running status and velocity-0 note off", runningStatus),
            ("tempo changes in a separate track", tempoMap),
            ("overlapping notes pair first in, first out", overlappingNotes),
            ("same-tick events keep file order within a track", sameTickOrder),
            ("meta, SysEx and unknown chunks are skipped", skippedEvents),
            ("channel 10 percussion does not light piano keys", percussion),
            ("invalid files are rejected", invalidFiles),
            ("keyboard keys line up with the gaps", keyboardLayout),
            ("practice playback preserves song time across speed and seek changes", practiceSpeed),
            ("loop boundaries, overshoot, pause and reset", practiceLoop),
            ("playback clock starts once, pauses and ends", playback),
            ("picked files load, and a bad pick keeps the current song", pickedFile),
        ]
        var failures = 0
        for (name, test) in tests {
            do {
                try test()
                print("PASS \(name)")
            } catch {
                failures += 1
                print("FAIL \(name): \(error)")
            }
        }
        if failures > 0 { exit(1) }
    }

    static func bundledSong() throws {
        let url = URL(fileURLWithPath: "Mark-Northam-Married-Life-From-Up.mid")
        let notes = try MidiFileParser.notes(from: Data(contentsOf: url))
        // Values from an independent Python reader of the same file (format 1, 2 tracks,
        // 480 ticks per quarter, tempo 342857 us then 599999 us from tick 126720).
        try check(notes.count == 810, "note count \(notes.count)")
        try check(notes.map(\.pitch).min() == 38 && notes.map(\.pitch).max() == 108, "pitch range")
        try check(notes[0].pitch == 53 && notes[0].startTime == 0 && close(notes[0].duration, 0.32499986458333), "first note \(notes[0])")
        let end = notes.map(\.endTime).max() ?? 0
        try check(close(end, 164.22287515208, tolerance: 1e-4), "song end \(end)")
    }

    static func runningStatus() throws {
        // Note On C4, then (running status) E4, then C4 velocity 0 and E4 velocity 0.
        let track: [UInt8] = [0x00, 0x90, 60, 100, 0x00, 64, 90, 0x83, 0x60, 60, 0, 0x00, 64, 0] + endOfTrack
        let notes = try MidiFileParser.notes(from: smf(format: 0, tracks: [track]))
        try check(notes.map(\.pitch) == [60, 64], "pitches \(notes.map(\.pitch))")
        // 480 ticks at the default 120 BPM is half a second.
        try check(notes.allSatisfy { $0.startTime == 0 && close($0.duration, 0.5) }, "durations \(notes)")
    }

    static func tempoMap() throws {
        // Conductor track: 1,000,000 us per quarter from tick 0, then 250,000 us from tick 960.
        let conductor: [UInt8] = [0x00, 0xFF, 0x51, 0x03, 0x0F, 0x42, 0x40,
                                  0x87, 0x40, 0xFF, 0x51, 0x03, 0x03, 0xD0, 0x90] + endOfTrack
        // Note from tick 480 to tick 1440: 1.0 s at the slow tempo, then 0.25 s at the fast one.
        let music: [UInt8] = [0x83, 0x60, 0x91, 67, 80, 0x87, 0x40, 0x81, 67, 0] + endOfTrack
        let notes = try MidiFileParser.notes(from: smf(tracks: [conductor, music]))
        try check(notes.count == 1, "count \(notes.count)")
        try check(close(notes[0].startTime, 1.0) && close(notes[0].duration, 1.25), "timing \(notes[0])")
    }

    static func overlappingNotes() throws {
        // Two presses of the same key before any release, then two releases.
        let track: [UInt8] = [0x00, 0x90, 60, 100, 0x83, 0x60, 0x90, 60, 100,
                              0x83, 0x60, 0x80, 60, 0, 0x83, 0x60, 0x80, 60, 0] + endOfTrack
        let notes = try MidiFileParser.notes(from: smf(format: 0, tracks: [track]))
        try check(notes.count == 2, "count \(notes.count)")
        try check(close(notes[0].startTime, 0) && close(notes[0].duration, 1.0), "first \(notes[0])")
        try check(close(notes[1].startTime, 0.5) && close(notes[1].duration, 1.0), "second \(notes[1])")
    }

    static func sameTickOrder() throws {
        // Zero-length C4 (press then release on tick 0), then E4 from 0 to 960.
        let zeroLength: [UInt8] = [0x00, 0x90, 60, 100, 0x00, 0x80, 60, 0, 0x00, 0x90, 64, 100,
                                   0x87, 0x40, 0x80, 64, 0] + endOfTrack
        let notes = try MidiFileParser.notes(from: smf(format: 0, tracks: [zeroLength]))
        try check(notes.map(\.pitch) == [60, 64], "pitches \(notes.map(\.pitch))")
        try check(notes[0].duration == 0 && close(notes[1].duration, 1.0), "durations \(notes)")

        // Repeated key: release of the first C4 and press of the second on the same tick (480).
        let repeated: [UInt8] = [0x00, 0x90, 60, 100, 0x83, 0x60, 0x80, 60, 0, 0x00, 0x90, 60, 100,
                                 0x83, 0x60, 0x80, 60, 0] + endOfTrack
        let again = try MidiFileParser.notes(from: smf(format: 0, tracks: [repeated]))
        try check(again.count == 2 && again.allSatisfy { close($0.duration, 0.5) }, "repeated \(again)")
        try check(close(again[1].startTime, 0.5), "second press \(again[1])")
    }

    static func skippedEvents() throws {
        var bytes = [UInt8](smf(format: 0, tracks: []))
        bytes[11] = 1  // one MTrk, preceded by an unknown chunk below
        bytes += Array("XFIH".utf8)
        bytes += [0, 0, 0, 2, 0xAA, 0xBB]
        var track: [UInt8] = [0x00, 0xFF, 0x03, 0x04]  // track name
        track += Array("Lead".utf8)
        track += [0x00, 0xF0, 0x03, 0x7E, 0x09, 0xF7]  // SysEx
        track += [0x00, 0xC0, 0x05]  // program change: one data byte
        track += [0x00, 0x90, 72, 64, 0x83, 0x60, 0x80, 72, 0]
        track += endOfTrack
        bytes += Array("MTrk".utf8)
        bytes += [0, 0, 0, UInt8(track.count)]
        bytes += track
        let notes = try MidiFileParser.notes(from: Data(bytes))
        try check(notes.map(\.pitch) == [72] && close(notes[0].duration, 0.5), "notes \(notes)")
    }

    static func percussion() throws {
        // C4 on channel 1, then a kick (36) and crash (49) on channel 10 that ring longer.
        let piano: [UInt8] = [0x00, 0x90, 60, 100, 0x83, 0x60, 0x80, 60, 0] + endOfTrack
        let drums: [UInt8] = [0x00, 0x99, 36, 100, 0x00, 49, 100, 0x87, 0x40, 0x89, 36, 0, 0x00, 49, 0] + endOfTrack
        let notes = try MidiFileParser.notes(from: smf(tracks: [piano, drums]))
        try check(notes.map(\.pitch) == [60] && close(notes[0].duration, 0.5), "notes \(notes)")
        try check(KeyboardLayout(covering: notes.map(\.pitch)).range == 60...60, "keyboard widened for drums")
        // Channel 9 and channel 11 are ordinary instruments.
        for channel in [UInt8(8), 10] {
            let track: [UInt8] = [0x00, 0x90 | channel, 60, 100, 0x83, 0x60, 0x80 | channel, 60, 0] + endOfTrack
            try check(try MidiFileParser.notes(from: smf(tracks: [track])).count == 1, "channel \(channel + 1) dropped")
        }
        try expectError(.onlyPercussion, smf(tracks: [drums]), "drums only")
    }

    static func invalidFiles() throws {
        try expectError(.notStandardMidiFile, Data([0x90, 60, 100, 0]), "raw event bytes")
        try expectError(.unsupportedTimeDivision, smf(division: 0xE728, tracks: [endOfTrack]), "SMPTE division")
        try expectError(.unsupportedFormat(2), smf(format: 2, tracks: [endOfTrack]), "format 2")
        try expectError(.noNotes, smf(tracks: [endOfTrack]), "no notes")
        try expectError(.truncated("track 1"), smf(tracks: [[0x00, 0x90]]).dropLast(1), "short track chunk")
        try expectError(.truncated("event data"), smf(tracks: [[0x00, 0x90, 60]]), "event cut short")
        try expectError(.malformed("data byte without a running status in track 1"),
                        smf(tracks: [[0x00, 60, 100] + endOfTrack]), "no running status")
    }

    static func keyboardLayout() throws {
        let layout = KeyboardLayout(covering: [61, 70], whiteKeyWidth: 20, blackKeyWidth: 10)
        // C#4 widens down to C4 and A#4 widens up to B4.
        try check(layout.range == 60...71, "range \(layout.range)")
        try check(layout.whiteKeys.map(\.midiNote) == [60, 62, 64, 65, 67, 69, 71], "white keys")
        try check(layout.blackKeys.map(\.midiNote) == [61, 63, 66, 68, 70], "black keys")
        try check(layout.whiteKeys.map(\.x) == [0, 20, 40, 60, 80, 100, 120], "white x")
        // Each black key is centred on the boundary between its neighbouring white keys.
        try check(layout.blackKeys.map(\.x) == [15, 35, 75, 95, 115], "black x \(layout.blackKeys.map(\.x))")
        try check(layout.totalWidth == 140, "width \(layout.totalWidth)")
        try check(KeyboardLayout(covering: []).range == KeyboardLayout.defaultRange, "default range")
        try check(KeyboardLayout(covering: [21, 108]).whiteKeys.count == 52, "88-key piano has 52 white keys")
    }

    static func practiceSpeed() throws {
        let model = PianoViewModel()
        let song = try Data(contentsOf: URL(fileURLWithPath: "Mark-Northam-Married-Life-From-Up.mid"))
        try model.load(midiData: song)
        let zero = Date(timeIntervalSinceReferenceDate: 1000)
        model.start(at: zero)
        model.setSpeed(0.5, at: zero + 2)
        try check(close(model.currentTime, 2), "lost elapsed time on rate change")
        model.advance(to: zero + 4)
        try check(close(model.currentTime, 3), "half speed")
        model.seek(to: 20, at: zero + 4)
        model.advance(to: zero + 6)
        try check(close(model.currentTime, 21), "seek at half speed")
        model.setSpeed(.nan)
        model.seek(to: .infinity)
        try check(model.speed == 0.5 && model.currentTime == 21, "invalid values")
        model.pause()
        model.setSpeed(1.25)
        model.start(at: zero + 10)
        model.advance(to: zero + 12)
        try check(close(model.currentTime, 23.5), "resume at new speed")
        model.advance(to: zero + 200)
        try check(!model.isPlaying && model.currentTime == model.duration, "end at faster speed")
        model.markStart()
        try check(model.practiceLoop == .off, "no passage begins at song end")
        try model.load(midiData: song)
        try check(model.currentTime == 0 && model.speed == 1, "fresh load")
    }

    static func practiceLoop() throws {
        let model = PianoViewModel()
        try model.load(midiData: Data(contentsOf: URL(fileURLWithPath: "Mark-Northam-Married-Life-From-Up.mid")))
        let zero = Date(timeIntervalSinceReferenceDate: 1000)
        model.seek(to: 2)
        model.markStart()
        model.markEnd()
        model.seek(to: 1)
        model.markEnd()
        try check(!model.canMarkEnd && model.practiceLoop == .marking(2), "reject empty or reversed range")
        model.seek(to: 5)
        model.markEnd()
        try check(!model.isPlaying && model.currentTime == 2, "paused loop starts at A")
        model.start(at: zero)
        model.advance(to: zero + 3)
        try check(model.currentTime == 2, "B is exclusive")
        model.advance(to: zero + 301)
        try check(model.currentTime == 3 && model.isPlaying, "delayed frame beyond song duration")
        model.setSpeed(0.5, at: zero + 301)
        model.advance(to: zero + 306)
        try check(model.currentTime == 2.5, "rate change inside loop")
        model.clearLoop(at: zero + 306)
        model.advance(to: zero + 308)
        try check(model.currentTime == 3.5, "clear continues from visible position")
        model.markStart(at: zero + 308)
        model.advance(to: zero + 310)
        model.markEnd(at: zero + 310)
        try check(model.isPlaying && model.currentTime == 3.5, "live markers")
        model.seek(to: 4, at: zero + 310)
        try check(model.practiceLoop == .repeating(3.5..<4.5), "inside seek")
        model.seek(to: 4.5, at: zero + 310)
        try check(model.practiceLoop == .off, "seek to B exits loop")
        model.markStart(at: zero + 310)
        model.stop()
        try check(model.currentTime == 0 && model.practiceLoop == .off && model.speed == 0.5, "stop")
    }

    static func playback() throws {
        let model = PianoViewModel()
        try model.load(midiData: Data(contentsOf: URL(fileURLWithPath: "Mark-Northam-Married-Life-From-Up.mid")))
        try check(model.keyboardLayout.range == 38...108, "keyboard range \(model.keyboardLayout.range)")
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        model.start(at: t0)
        model.start(at: t0.addingTimeInterval(5))  // a second Play must not restart or double the clock
        model.advance(to: t0.addingTimeInterval(1))
        try check(close(model.currentTime, 1), "time after 1 s \(model.currentTime)")
        try check(model.activePitches == Set(model.notes.filter { $0.startTime <= 1 && 1 < $0.endTime }.map(\.pitch)),
                  "active pitches")
        model.pause()
        model.advance(to: t0.addingTimeInterval(30))
        try check(close(model.currentTime, 1) && !model.isPlaying, "pause keeps position")
        model.start(at: t0.addingTimeInterval(30))
        model.advance(to: t0.addingTimeInterval(30 + model.duration))
        try check(model.currentTime == model.duration && !model.isPlaying, "playback stops at the end")
        model.stop()
        try check(model.currentTime == 0, "stop rewinds")
    }

    static func pickedFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("pianov-picked-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let model = PianoViewModel()
        try model.loadMidiFile(at: URL(fileURLWithPath: "Mark-Northam-Married-Life-From-Up.mid"))
        try check(model.notes.count == 810 && model.songTitle == "Mark-Northam-Married-Life-From-Up",
                  "bundled file by URL: \(model.notes.count) \(model.songTitle)")
        model.setSpeed(0.5)
        model.seek(to: 10)
        model.markStart()

        // A file that is not MIDI, then a missing file: both fail and change nothing.
        let notMidi = directory.appendingPathComponent("notes.mid")
        try Data("not a midi file".utf8).write(to: notMidi)
        for url in [notMidi, directory.appendingPathComponent("missing.mid")] {
            let loaded = (try? model.loadMidiFile(at: url)) != nil
            try check(!loaded, "\(url.lastPathComponent) loaded without error")
            try check(model.notes.count == 810 && model.songTitle == "Mark-Northam-Married-Life-From-Up"
                      && model.currentTime == 10 && model.speed == 0.5 && model.practiceLoop == .marking(10),
                      "\(url.lastPathComponent) changed the loaded song")
        }

        // A valid pick replaces the song and starts it fresh.
        let scale = directory.appendingPathComponent("Two notes.mid")
        try smf(format: 0, tracks: [[0x00, 0x90, 60, 100, 0x83, 0x60, 0x80, 60, 0,
                                     0x00, 0x90, 62, 100, 0x83, 0x60, 0x80, 62, 0] + endOfTrack]).write(to: scale)
        try model.loadMidiFile(at: scale)
        try check(model.notes.map(\.pitch) == [60, 62] && close(model.duration, 1.0), "picked notes \(model.notes)")
        try check(model.songTitle == "Two notes" && model.currentTime == 0 && model.speed == 1
                  && model.practiceLoop == .off && !model.isPlaying, "picked song state")
    }
}
