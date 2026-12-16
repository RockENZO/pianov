import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = PianoViewModel()
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 20) {
            Text("Piano Visualization")
                .font(.largeTitle.bold())

            if viewModel.notes.isEmpty {
                Text(errorMessage == nil ? "Loading…" : "No notes loaded")
                    .foregroundColor(.secondary)
            } else {
                PianoView(viewModel: viewModel)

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
            .disabled(viewModel.notes.isEmpty)

            if let errorMessage = errorMessage {
                Text(errorMessage)
                    .foregroundColor(.red)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical)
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
