import Combine
import Foundation

final class PianoViewModel: ObservableObject {
    @Published private(set) var currentTime: Double = 0
    @Published private(set) var notes: [Note] = []
    @Published private(set) var keyboardLayout = KeyboardLayout(covering: [])
    @Published private(set) var isPlaying = false

    /// When the song ends: the release of its last note.
    private(set) var duration: Double = 0

    private var timer: Timer?
    /// The wall-clock moment that corresponds to `currentTime == 0` while playing.
    private var playbackOrigin: Date?

    deinit {
        timer?.invalidate()
    }

    func loadMidiFile(named fileName: String, bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: fileName, withExtension: "mid") else {
            throw NSError(domain: "PianoViewModel", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Unable to find \(fileName).mid in the app bundle"])
        }
        try load(midiData: Data(contentsOf: url))
    }

    func load(midiData: Data) throws {
        let parsed = try MidiFileParser.notes(from: midiData)
        stop()
        notes = parsed
        duration = parsed.map(\.endTime).max() ?? 0
        keyboardLayout = KeyboardLayout(covering: parsed.map(\.pitch))
    }

    /// Starts or resumes playback. Calling it while already playing does nothing.
    func start(at now: Date = Date()) {
        guard !isPlaying, !notes.isEmpty else { return }
        if currentTime >= duration { currentTime = 0 }
        playbackOrigin = now.addingTimeInterval(-currentTime)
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
        playbackOrigin = nil
        isPlaying = false
    }

    /// Stops playback and rewinds to the start.
    func stop() {
        pause()
        currentTime = 0
    }

    /// Moves the playhead to the time elapsed since playback started; pauses at the end.
    func advance(to now: Date) {
        guard isPlaying, let origin = playbackOrigin else { return }
        let elapsed = max(0, now.timeIntervalSince(origin))
        if elapsed >= duration {
            currentTime = duration
            pause()
        } else {
            currentTime = elapsed
        }
    }

    func seek(to time: Double) {
        currentTime = min(max(0, time), duration)
        if isPlaying { playbackOrigin = Date().addingTimeInterval(-currentTime) }
    }

    func isNoteActive(_ note: Note) -> Bool {
        currentTime >= note.startTime && currentTime < note.endTime
    }

    /// Pitches sounding at the current time.
    var activePitches: Set<Int> {
        Set(notes.filter { isNoteActive($0) }.map(\.pitch))
    }
}
