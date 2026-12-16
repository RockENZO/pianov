//
//  pianovTests.swift
//  pianovTests
//
//  Created by Rock on 7/9/2024.
//

import Foundation
import SwiftUI
import Testing
@testable import pianov

@MainActor
struct pianovTests {

    @Test func bundledSongLoadsFromTheAppBundle() throws {
        let model = PianoViewModel()
        try model.loadMidiFile(named: "Mark-Northam-Married-Life-From-Up")
        #expect(model.notes.count == 810)
        #expect(model.keyboardLayout.range == 38...108)
    }

    /// Renders the keyboard 10 s into the song. CI saves the PNG so the layout can be looked at.
    @Test func rendersTheKeyboard() throws {
        let model = PianoViewModel()
        try model.loadMidiFile(named: "Mark-Northam-Married-Life-From-Up")
        model.seek(to: 10)
        #expect(!model.activePitches.isEmpty)

        let renderer = ImageRenderer(content: KeyboardView(layout: model.keyboardLayout,
                                                           activePitches: model.activePitches)
            .padding(8)
            .background(Color(white: 0.92)))
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        #expect(abs(image.size.width - CGFloat(model.keyboardLayout.totalWidth + 16)) < 1)

        if let directory = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"], let png = image.pngData() {
            try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
            try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("keyboard-10s.png"))
        }
    }
}
