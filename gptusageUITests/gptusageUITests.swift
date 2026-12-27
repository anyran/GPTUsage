//
//  gptusageUITests.swift
//  gptusageUITests
//
import Testing
import XCUIAutomation

@MainActor
struct gptusageUITests {
    let app = XCUIApplication()

    init() {
        // UI tests must launch the application that they test.
        // The production app starts as a menu-bar utility, so explicitly open
        // the dashboard for the UI test process.
        app.launchArguments = ["--open-dashboard"]
        app.launch()
    }

    @Test func example() {
        // Use APIs like `#expect(...)` to check expected conditions.

        // XCUIAutomation Documentation
        // https://developer.apple.com/documentation/xcuiautomation

        // Swift Testing Documentation
        // https://developer.apple.com/documentation/testing
    }

}
