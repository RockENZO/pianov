import Foundation

/// One note from a MIDI file, timed in seconds from the start of the song.
struct Note: Identifiable, Equatable {
    let id = UUID()
    let pitch: Int  // MIDI note number
    let startTime: Double
    let duration: Double

    var endTime: Double { startTime + duration }

    static func == (lhs: Note, rhs: Note) -> Bool {
        lhs.pitch == rhs.pitch && lhs.startTime == rhs.startTime && lhs.duration == rhs.duration
    }
}

enum MidiFileError: LocalizedError, Equatable {
    case notStandardMidiFile
    case unsupportedTimeDivision
    case unsupportedFormat(Int)
    case truncated(String)
    case malformed(String)
    case noNotes
    case onlyPercussion

    var errorDescription: String? {
        switch self {
        case .notStandardMidiFile:
            return "This is not a Standard MIDI File (missing MThd header)."
        case .unsupportedFormat(let format):
            return "MIDI format \(format) (independent sequences) is not supported; use format 0 or 1."
        case .unsupportedTimeDivision:
            return "SMPTE time division is not supported; the file must use ticks per quarter note."
        case .truncated(let context):
            return "The MIDI file ends early while reading \(context)."
        case .malformed(let context):
            return "The MIDI file is malformed: \(context)."
        case .noNotes:
            return "No notes found in the MIDI file."
        case .onlyPercussion:
            return "This MIDI file only has percussion (channel 10), which has no piano keys to show."
        }
    }
}

/// Reads Standard MIDI Files (format 0 and 1) into timed notes.
///
/// Handles the MThd/MTrk chunk structure, delta times before every event, running status,
/// meta and SysEx events, and tempo changes from any track. Note On with velocity 0 counts as
/// Note Off. Notes are paired within their own track in file order, so a release written
/// before a press on the same tick ends the earlier note, and a zero-length note stays zero
/// length. Overlapping notes on the same channel and pitch are paired first in, first out.
/// Channel 10 is left out: General MIDI reserves it for percussion, where a note number picks
/// a drum, not a pitch.
/// Format 2 files hold independent sequences with their own tempo maps and are rejected.
enum MidiFileParser {
    /// MIDI channel 10, numbered from zero as in a status byte.
    private static let percussionChannel = 9

    static func notes(from data: Data) throws -> [Note] {
        let bytes = [UInt8](data)
        guard bytes.count >= 8, Array(bytes[0..<4]) == Array("MThd".utf8) else {
            throw MidiFileError.notStandardMidiFile
        }
        var header = ByteReader(bytes, from: 4)
        let headerLength = try header.uint(4, "the header length")
        guard headerLength >= 6, headerLength <= bytes.count - 8 else {
            throw MidiFileError.truncated("the header")
        }
        let format = try header.uint(2, "the file format")
        guard format <= 1 else { throw MidiFileError.unsupportedFormat(format) }
        let trackCount = try header.uint(2, "the track count")
        let division = try header.uint(2, "the time division")
        guard division & 0x8000 == 0 else { throw MidiFileError.unsupportedTimeDivision }
        guard division > 0 else { throw MidiFileError.malformed("zero ticks per quarter note") }

        var events: [NoteEvent] = []
        var tempoChanges: [TempoChange] = []
        var lastTick = 0
        var chunkOffset = 8 + headerLength
        var tracksRead = 0
        while tracksRead < trackCount {
            guard bytes.count - chunkOffset >= 8 else { throw MidiFileError.truncated("track \(tracksRead + 1)") }
            let chunkID = Array(bytes[chunkOffset..<chunkOffset + 4])
            var lengthReader = ByteReader(bytes, from: chunkOffset + 4)
            let length = try lengthReader.uint(4, "a chunk length")
            let start = chunkOffset + 8
            guard length <= bytes.count - start else { throw MidiFileError.truncated("track \(tracksRead + 1)") }
            chunkOffset = start + length
            // Unknown chunk types must be skipped (SMF 1.0, section 2).
            guard chunkID == Array("MTrk".utf8) else { continue }
            var track = ByteReader(bytes, from: start, to: start + length)
            let endTick = try parseTrack(&track, index: tracksRead, events: &events, tempoChanges: &tempoChanges)
            lastTick = max(lastTick, endTick)
            tracksRead += 1
        }

        let tempoMap = TempoMap(changes: tempoChanges, ticksPerQuarter: division)
        // Events are already in file order: track by track, each track in tick order.
        var open: [Int: [Int]] = [:]  // (track << 12 | channel << 8 | pitch) -> start ticks, oldest first
        var notes: [Note] = []
        func appendNote(pitch: Int, from startTick: Int, to endTick: Int) {
            let start = tempoMap.seconds(atTick: startTick)
            notes.append(Note(pitch: pitch, startTime: start, duration: tempoMap.seconds(atTick: endTick) - start))
        }
        for event in events where event.channel != percussionChannel {
            let key = event.track << 12 | event.channel << 8 | event.pitch
            if event.isOn {
                open[key, default: []].append(event.tick)
            } else if var starts = open[key], !starts.isEmpty {
                let startTick = starts.removeFirst()
                open[key] = starts
                appendNote(pitch: event.pitch, from: startTick, to: event.tick)
            }
        }
        // Notes never released end with the last track.
        for (key, starts) in open {
            for startTick in starts { appendNote(pitch: key & 0xFF, from: startTick, to: lastTick) }
        }

        guard !notes.isEmpty else {
            let hasPercussion = events.contains { $0.isOn && $0.channel == percussionChannel }
            throw hasPercussion ? MidiFileError.onlyPercussion : MidiFileError.noNotes
        }
        return notes.sorted { ($0.startTime, $0.pitch) < ($1.startTime, $1.pitch) }
    }

    /// Returns the tick at which the track ends.
    private static func parseTrack(_ reader: inout ByteReader, index: Int,
                                   events: inout [NoteEvent], tempoChanges: inout [TempoChange]) throws -> Int {
        var tick = 0
        var runningStatus: UInt8?
        while !reader.isAtEnd {
            tick += try reader.variableLength("a delta time")
            var status = try reader.peek("an event")
            if status == 0xFF {
                reader.offset += 1
                let type = try reader.byte("a meta event type")
                let length = try reader.variableLength("a meta event length")
                if type == 0x51 && length == 3 {
                    let microseconds = try reader.uint(3, "a tempo")
                    tempoChanges.append(TempoChange(tick: tick, microsecondsPerQuarter: microseconds))
                } else {
                    try reader.skip(length, "a meta event")
                }
                if type == 0x2F { return tick }  // End of Track
                continue
            }
            if status == 0xF0 || status == 0xF7 {
                reader.offset += 1
                let length = try reader.variableLength("a SysEx length")
                try reader.skip(length, "a SysEx event")
                continue
            }
            if status & 0x80 != 0 {
                guard status < 0xF0 else {
                    throw MidiFileError.malformed("unexpected status byte 0x\(String(status, radix: 16, uppercase: true)) in track \(index + 1)")
                }
                reader.offset += 1
                runningStatus = status
            } else if let previous = runningStatus {
                status = previous
            } else {
                throw MidiFileError.malformed("data byte without a running status in track \(index + 1)")
            }

            let kind = status >> 4
            let first = try reader.byte("event data")
            var second: UInt8 = 0
            if kind != 0xC && kind != 0xD {
                second = try reader.byte("event data")
            }
            if kind == 0x9 || kind == 0x8 {
                let isOn = kind == 0x9 && second > 0
                events.append(NoteEvent(tick: tick, isOn: isOn, channel: Int(status & 0x0F),
                                        pitch: Int(first & 0x7F), track: index))
            }
        }
        return tick
    }
}

private struct NoteEvent {
    let tick: Int
    let isOn: Bool
    let channel: Int
    let pitch: Int
    let track: Int
}

private struct TempoChange {
    let tick: Int
    let microsecondsPerQuarter: Int
}

/// Converts ticks to seconds across tempo changes. The default tempo is 120 BPM.
private struct TempoMap {
    private struct Segment {
        let tick: Int
        let seconds: Double
        let microsecondsPerQuarter: Int
    }

    private var segments: [Segment]
    private let ticksPerQuarter: Double

    init(changes: [TempoChange], ticksPerQuarter: Int) {
        self.ticksPerQuarter = Double(ticksPerQuarter)
        segments = [Segment(tick: 0, seconds: 0, microsecondsPerQuarter: 500_000)]
        // Stable by tick: with two changes on one tick, the later one in file order wins.
        let ordered = changes.enumerated().sorted { ($0.element.tick, $0.offset) < ($1.element.tick, $1.offset) }
        for change in ordered.map(\.element) {
            let last = segments[segments.count - 1]
            let seconds = last.seconds + Double(change.tick - last.tick) * Double(last.microsecondsPerQuarter)
                / self.ticksPerQuarter / 1_000_000
            if change.tick == last.tick {
                segments[segments.count - 1] = Segment(tick: last.tick, seconds: last.seconds,
                                                       microsecondsPerQuarter: change.microsecondsPerQuarter)
            } else {
                segments.append(Segment(tick: change.tick, seconds: seconds,
                                        microsecondsPerQuarter: change.microsecondsPerQuarter))
            }
        }
    }

    func seconds(atTick tick: Int) -> Double {
        let segment = segments.last { $0.tick <= tick } ?? segments[0]
        return segment.seconds + Double(tick - segment.tick) * Double(segment.microsecondsPerQuarter)
            / ticksPerQuarter / 1_000_000
    }
}

private struct ByteReader {
    let bytes: [UInt8]
    var offset: Int
    let end: Int

    init(_ bytes: [UInt8], from offset: Int, to end: Int? = nil) {
        self.bytes = bytes
        self.offset = offset
        self.end = end ?? bytes.count
    }

    var isAtEnd: Bool { offset >= end }

    func peek(_ context: String) throws -> UInt8 {
        guard offset < end else { throw MidiFileError.truncated(context) }
        return bytes[offset]
    }

    mutating func byte(_ context: String) throws -> UInt8 {
        let value = try peek(context)
        offset += 1
        return value
    }

    mutating func uint(_ count: Int, _ context: String) throws -> Int {
        var value = 0
        for _ in 0..<count {
            let next = try byte(context)
            value = value << 8 | Int(next)
        }
        return value
    }

    mutating func variableLength(_ context: String) throws -> Int {
        var value = 0
        for _ in 0..<4 {
            let next = try byte(context)
            value = value << 7 | Int(next & 0x7F)
            if next & 0x80 == 0 { return value }
        }
        throw MidiFileError.malformed("\(context) is longer than four bytes")
    }

    mutating func skip(_ count: Int, _ context: String) throws {
        guard count <= end - offset else { throw MidiFileError.truncated(context) }
        offset += count
    }
}
