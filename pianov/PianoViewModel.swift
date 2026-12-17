import Combine
import Foundation

final class PianoViewModel: ObservableObject {
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var notes: [Note] = []
    @Published private(set) var keyboardLayout = KeyboardLayout(covering: [])
    @Published private(set) var isPlaying = false
    /// The loaded song's file name without its extension.
    @Published private(set) var songTitle = ""

    static let speeds = [0.5, 0.75, 1.0, 1.25]
    @Published private(set) var speed = 1.0

    enum PracticeLoop: Equatable {
        case off
        case marking(Double)
        case repeating(Range<Double>)
    }
    @Published private(set) var practiceLoop = PracticeLoop.off

    /// When the song ends: the release of its last note.
    private(set) var duration: Double = 0

    private var timer: Timer?
    // Map a wall-clock instant to song seconds. Rebase after a seek or speed change.
    private var anchor: (date: Date, position: Double)?

    deinit {
        timer?.invalidate()
    }

    func loadMidiFile(named fileName: String, bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: fileName, withExtension: "mid") else {
            throw NSError(domain: "PianoViewModel", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Unable to find \(fileName).mid in the app bundle"])
        }
        try load(midiData: Data(contentsOf: url), title: fileName)
    }

    /// Loads a file the user picked, such as one from the Files app. The URL may be
    /// security-scoped. If the file cannot be read or parsed, the current song stays loaded.
    func loadMidiFile(at url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        try load(midiData: Data(contentsOf: url), title: url.deletingPathExtension().lastPathComponent)
    }

    /// Replaces the song only after `midiData` parses. Rewinds, clears the loop and resets the speed.
    func load(midiData: Data, title: String = "") throws {
        let parsed = try MidiFileParser.notes(from: midiData)
        stop()
        speed = 1
        songTitle = title
        notes = parsed
        duration = parsed.map(\.endTime).max() ?? 0
        keyboardLayout = KeyboardLayout(covering: parsed.map(\.pitch))
    }

    /// Starts or resumes playback. Calling it while already playing does nothing.
    func start(at now: Date = Date()) {
        guard !isPlaying, duration > 0 else { return }
        if currentTime >= duration { currentTime = 0 }
        anchor = (now, currentTime)
        isPlaying = true
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.advance(to: Date())
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Pauses playback and keeps the position.
    func pause() {
        timer?.invalidate()
        timer = nil
        anchor = nil
        isPlaying = false
    }

    /// Stops playback and rewinds to the start.
    func stop() {
        pause()
        clearLoop()
        currentTime = 0
    }

    /// Moves the playhead to the time elapsed since playback started; pauses at the end.
    func advance(to now: Date) {
        guard isPlaying, let anchor else { return }
        let position = anchor.position + max(0, now.timeIntervalSince(anchor.date)) * speed
        if case let .repeating(range) = practiceLoop, position >= range.upperBound {
            // Keep overshoot even when the timer misses several complete repetitions.
            let length = range.upperBound - range.lowerBound
            currentTime = range.lowerBound + (position - range.lowerBound).truncatingRemainder(dividingBy: length)
        } else if position >= duration {
            currentTime = duration
            pause()
        } else {
            currentTime = position
        }
    }

    func setSpeed(_ value: Double, at now: Date = Date()) {
        guard Self.speeds.contains(value), value != speed else { return }
        advance(to: now)
        speed = value
        if isPlaying { anchor = (now, currentTime) }
    }

    func seek(to time: Double, at now: Date = Date()) {
        guard time.isFinite else { return }
        currentTime = min(max(0, time), duration)
        if case let .repeating(range) = practiceLoop, !range.contains(currentTime) {
            clearLoop(at: now)
        }
        if isPlaying { anchor = (now, currentTime) }
    }

    func markStart(at now: Date = Date()) {
        guard currentTime < duration else { return }
        if isPlaying { anchor = (now, currentTime) }
        practiceLoop = .marking(currentTime)
    }

    var canMarkEnd: Bool {
        guard case let .marking(start) = practiceLoop else { return false }
        return currentTime > start
    }

    func markEnd(at now: Date = Date()) {
        guard case let .marking(start) = practiceLoop, canMarkEnd else { return }
        practiceLoop = .repeating(start..<currentTime)
        seek(to: start, at: now)
    }

    func clearLoop(at now: Date = Date()) {
        practiceLoop = .off
        if isPlaying { anchor = (now, currentTime) }
    }

    func isNoteActive(_ note: Note) -> Bool {
        currentTime >= note.startTime && currentTime < note.endTime
    }

    /// Pitches sounding at the current time.
    var activePitches: Set<Int> {
        Set(notes.filter { isNoteActive($0) }.map(\.pitch))
    }
}
