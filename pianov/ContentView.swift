import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var viewModel = PianoViewModel()
    @State private var errorMessage: String?
    @State private var isImporting = false

    var body: some View {
        ScrollView {
            player
        }
    }

    private var player: some View {
        VStack(spacing: 20) {
            Text("Piano Visualization")
                .font(.largeTitle.bold())

            if !viewModel.songTitle.isEmpty {
                Text(viewModel.songTitle)
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal)
                    .accessibilityIdentifier("songTitle")
            }

            if viewModel.notes.isEmpty {
                Text(errorMessage == nil ? "Loading…" : "No notes loaded")
                    .foregroundColor(.secondary)
            } else {
                PianoView(viewModel: viewModel)
                    .frame(height: 174)

                Text("\(Self.clock(viewModel.currentTime)) / \(Self.clock(viewModel.duration))")
                    .font(.body.monospacedDigit())
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 12) {
                Button(viewModel.isPlaying ? "Pause" : "Play") {
                    if viewModel.isPlaying { viewModel.pause() } else { viewModel.start() }
                }
                .buttonStyle(.borderedProminent)
                Button("Stop") {
                    viewModel.stop()
                }
                .buttonStyle(.bordered)
            }
            .disabled(viewModel.duration <= 0)

            Button("Open MIDI File…") {
                isImporting = true
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("openMidiFile")
            .accessibilityHint("Choose a Standard MIDI File to show instead of the current song")

            if viewModel.duration > 0 {
                PracticeControls(model: viewModel)
                    .frame(maxWidth: 520)
                    .padding(.horizontal)
            }

            if let errorMessage = errorMessage {
                Text(errorMessage)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical)
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.midi]) { result in
            openPickedFile(result)
        }
        .onAppear {
            guard viewModel.notes.isEmpty else { return }
            do {
                try viewModel.loadMidiFile(named: "Mark-Northam-Married-Life-From-Up")
                viewModel.start()  // Automatically start the visualization
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        .onDisappear {
            viewModel.pause()
        }
    }

    private func openPickedFile(_ result: Result<URL, Error>) {
        do {
            try viewModel.loadMidiFile(at: result.get())
            errorMessage = nil
        } catch CocoaError.userCancelled {
            return
        } catch {
            let kept = viewModel.notes.isEmpty ? "" : " The current song is still loaded."
            errorMessage = "Couldn't open that file. \(error.localizedDescription)\(kept)"
        }
    }

    private static func clock(_ seconds: Double) -> String {
        let whole = Int(seconds)
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}

private struct PracticeControls: View {
    @ObservedObject var model: PianoViewModel
    @State private var resumeAfterDrag = false

    var body: some View {
        VStack(spacing: 14) {
            Slider(value: Binding(get: { model.currentTime }, set: { model.seek(to: $0) }),
                   in: 0...model.duration, onEditingChanged: { editing in
                if editing {
                    resumeAfterDrag = model.isPlaying
                    model.pause()
                } else {
                    if resumeAfterDrag && model.currentTime < model.duration { model.start() }
                    resumeAfterDrag = false
                }
            })
            .accessibilityLabel("Song position")
            .accessibilityValue(timestamp(model.currentTime))

            Picker("Playback speed", selection: Binding(get: { model.speed }, set: { model.setSpeed($0) })) {
                ForEach(PianoViewModel.speeds, id: \.self) { speed in
                    Text(String(format: "%g×", speed)).tag(speed)
                }
            }
            .pickerStyle(.segmented)

            ViewThatFits(in: .horizontal) {
                HStack { markers }.fixedSize()
                VStack { markers }
            }
            .buttonStyle(.bordered)

            Text(loopStatus)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("loopStatus")
        }
    }

    @ViewBuilder private var markers: some View {
        Button("Set A") { model.markStart() }
            .disabled(model.currentTime >= model.duration)
            .accessibilityHint("Mark the beginning of the passage")
        Button("Set B") { model.markEnd() }
            .disabled(!model.canMarkEnd)
            .accessibilityHint("Repeat from A to the current position")
        Button("Clear") { model.clearLoop() }
            .disabled(model.practiceLoop == .off)
            .accessibilityHint("Remove both loop markers")
    }

    private var loopStatus: String {
        switch model.practiceLoop {
        case .off:
            return "Set A and B to repeat a passage."
        case let .marking(start):
            return "A at \(timestamp(start)). Move forward to set B."
        case let .repeating(range):
            return "Looping \(timestamp(range.lowerBound)) to \(timestamp(range.upperBound))"
        }
    }

    private func timestamp(_ seconds: Double) -> String {
        let tenths = Int(seconds * 10)
        return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
    }
}
