import SwiftUI

/// The song's keyboard, scrolling sideways when it is wider than the window.
struct PianoView: View {
    @ObservedObject var viewModel: PianoViewModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            KeyboardView(layout: viewModel.keyboardLayout, activePitches: viewModel.activePitches)
                .padding(.horizontal)
        }
    }
}

/// Draws a keyboard and highlights the keys being played.
struct KeyboardView: View {
    let layout: KeyboardLayout
    let activePitches: Set<Int>
    var whiteKeyHeight: CGFloat = 160
    var blackKeyHeight: CGFloat = 100

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(layout.whiteKeys) { key in
                RoundedRectangle(cornerRadius: 4)
                    .fill(activePitches.contains(key.midiNote) ? Color.accentColor : Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.black.opacity(0.6), lineWidth: 1))
                    .frame(width: CGFloat(key.width), height: whiteKeyHeight)
                    .offset(x: CGFloat(key.x))
            }
            ForEach(layout.blackKeys) { key in
                RoundedRectangle(cornerRadius: 3)
                    .fill(activePitches.contains(key.midiNote) ? Color.accentColor : Color.black)
                    .frame(width: CGFloat(key.width), height: blackKeyHeight)
                    .offset(x: CGFloat(key.x))
            }
        }
        .frame(width: CGFloat(layout.totalWidth), height: whiteKeyHeight, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Piano keyboard")
        .accessibilityValue(activePitches.isEmpty ? "No keys pressed" : "\(activePitches.count) keys pressed")
    }
}

struct PianoView_Previews: PreviewProvider {
    static var previews: some View {
        KeyboardView(layout: KeyboardLayout(range: 48...72), activePitches: [60, 64, 67, 70])
            .padding()
    }
}
