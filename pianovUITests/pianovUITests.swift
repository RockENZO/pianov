//
//  pianovUITests.swift
//  pianovUITests
//
//  Created by Rock on 7/9/2024.
//

import XCTest

final class pianovUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testPractice() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 15))
        XCTAssertEqual(app.staticTexts["songTitle"].label, "Mark-Northam-Married-Life-From-Up")
        XCTAssertTrue(app.buttons["openMidiFile"].isEnabled)
        app.buttons["Pause"].tap()
        app.buttons["Stop"].tap()
        app.buttons["Set A"].tap()
        XCTAssertFalse(app.buttons["Set B"].isEnabled)
        app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.3)
        XCTAssertTrue(app.buttons["Set B"].isEnabled)
        app.buttons["Set B"].tap()
        XCTAssertTrue(app.staticTexts["loopStatus"].label.hasPrefix("Looping"))
        XCTAssertTrue(app.buttons["Play"].exists)
        app.segmentedControls.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.segmentedControls.buttons.element(boundBy: 0).isSelected)
        app.buttons["Play"].tap()
        app.buttons["Clear"].tap()
        XCTAssertFalse(app.buttons["Clear"].isEnabled)
        XCTAssertTrue(app.buttons["Pause"].exists)
    }

    @MainActor
    func testLaunchPerformance() throws {
        if #available(macOS 10.15, iOS 13.0, tvOS 13.0, watchOS 7.0, *) {
            // This measures how long it takes to launch your application.
            measure(metrics: [XCTApplicationLaunchMetric()]) {
                XCUIApplication().launch()
            }
        }
    }
}
