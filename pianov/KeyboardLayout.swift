import Foundation

/// One key on the drawn keyboard. `x` is the key's leading edge in points.
struct PianoKey: Identifiable, Equatable {
    let midiNote: Int
    let isBlack: Bool
    let x: Double
    let width: Double

    var id: Int { midiNote }
}

/// Positions piano keys for a range of MIDI notes.
///
/// White keys sit side by side. Each black key is centred on the boundary between the two
/// white keys around it, so the black keys line up with the gaps like on a real piano.
struct KeyboardLayout: Equatable {
    static let defaultRange = 60...72  // C4 to C5

    let range: ClosedRange<Int>
    let whiteKeys: [PianoKey]
    let blackKeys: [PianoKey]
    let totalWidth: Double

    /// A keyboard that covers every pitch given, widened so it starts and ends on a white key.
    init(covering pitches: [Int], whiteKeyWidth: Double = 24, blackKeyWidth: Double = 15) {
        var low = pitches.min() ?? Self.defaultRange.lowerBound
        var high = pitches.max() ?? Self.defaultRange.upperBound
        low = max(0, low)
        high = min(127, max(high, low))
        if Self.isBlack(low) { low -= 1 }  // a black key always has a white key below it
        if Self.isBlack(high) { high += 1 }  // and above it, within 0...127
        self.init(range: low...high, whiteKeyWidth: whiteKeyWidth, blackKeyWidth: blackKeyWidth)
    }

    init(range: ClosedRange<Int>, whiteKeyWidth: Double = 24, blackKeyWidth: Double = 15) {
        self.range = range
        var whites: [PianoKey] = []
        var blacks: [PianoKey] = []
        for note in range {
            let boundary = Double(whites.count) * whiteKeyWidth
            if Self.isBlack(note) {
                blacks.append(PianoKey(midiNote: note, isBlack: true, x: boundary - blackKeyWidth / 2, width: blackKeyWidth))
            } else {
                whites.append(PianoKey(midiNote: note, isBlack: false, x: boundary, width: whiteKeyWidth))
            }
        }
        whiteKeys = whites
        blackKeys = blacks
        totalWidth = Double(whites.count) * whiteKeyWidth
    }

    static func isBlack(_ midiNote: Int) -> Bool {
        [1, 3, 6, 8, 10].contains(((midiNote % 12) + 12) % 12)
    }
}
