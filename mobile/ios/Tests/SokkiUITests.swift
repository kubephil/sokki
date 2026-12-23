// The app and its keyboard on a simulator, the way a person uses them:
//   scripts/test.sh            everything
// Without a microphone: scripts/test.sh puts a spoken WAV into the shared
// folder, which debug builds of the keyboard hear instead (Voice.swift).
// SPDX-License-Identifier: GPL-3.0-only

import XCTest

final class SokkiUITests: XCTestCase {
    let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "permissions") { alert in
            for title in ["Allow", "OK", "Allow While Using App"] where alert.buttons[title].exists {
                alert.buttons[title].tap()
                return true
            }
            return false
        }
    }

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func tab(_ name: String) {
        let t = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssert(t.waitForExistence(timeout: 30), "no tab \(name)")
        t.tap()
    }

    func test1_recordsAMeeting() {
        app.launch()
        tab("Meeting")
        shot("meeting")
        app.buttons["Start recording"].tap()
        let stop = app.buttons["Stop recording"]
        if !stop.waitForExistence(timeout: 5) {
            app.tap() // lets the interruption monitor answer
        }
        XCTAssert(stop.waitForExistence(timeout: 20))
        // On with another app in front.
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.activate()
        XCTAssert(stop.waitForExistence(timeout: 10))
        sleep(1) // the way back is animated
        shot("recording")
        stop.tap()
        XCTAssert(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Connect your Mac for a transcript'"))
            .firstMatch.waitForExistence(timeout: 10))
        shot("recorded")
    }

    /// Settings › Apps › Sokki › Keyboards: Sokki and Full Access on.
    func test2_turnsOnTheKeyboard() {
        app.launch()
        tab("Dictate")
        shot("setup")
        let step = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Turn on the Sokki keyboard'")).firstMatch
        if step.waitForExistence(timeout: 5) {
            step.tap()
            let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
            let keyboards = settings.descendants(matching: .any).matching(NSPredicate(format: "label == 'Keyboards'")).firstMatch
            if !keyboards.waitForExistence(timeout: 5) {
                // The simulator's Settings gets the link to Sokki's page and
                // stays on its first page: go there by hand.
                for name in ["Apps", "Sokki"] {
                    let row = settings.buttons[name].firstMatch
                    for _ in 0..<8 where !(row.exists && row.isHittable) { settings.swipeUp() }
                    XCTAssert(row.exists, "no \(name) in Settings")
                    row.tap()
                }
            }
            XCTAssert(keyboards.waitForExistence(timeout: 20))
            keyboards.tap()
            for name in ["Sokki", "Allow Full Access"] {
                let s = settings.switches[name].firstMatch
                XCTAssert(s.waitForExistence(timeout: 10), "no switch \(name)")
                if s.value as? String == "0" {
                    s.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
                    let allow = settings.alerts.buttons["Allow"]
                    if allow.waitForExistence(timeout: 3) { allow.tap() }
                }
                XCTAssertEqual(s.value as? String, "1", name)
            }
            shot("settings")
            app.activate()
        }
        XCTAssert(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Turned on'")).firstMatch
            .waitForExistence(timeout: 10) || app.staticTexts["Sokki keyboard is on"].exists)
    }

    /// The field in the app's setup card, with the Sokki keyboard under it.
    private func openKeyboard() -> XCUIElement {
        app.launch()
        tab("Dictate")
        let field = app.textViews.firstMatch
        XCTAssert(field.waitForExistence(timeout: 10))
        field.tap()
        let mic = app.buttons["Dictate"].firstMatch
        for _ in 0..<5 where !app.keys["Space"].waitForExistence(timeout: 3) || !mic.exists {
            let next = app.buttons["Next keyboard"].exists ? app.buttons["Next keyboard"] : app.buttons["Emoji"]
            if next.exists { next.tap() }
            // iOS explains the globe key once, over the keys.
            let tip = app.buttons["Continue"]
            if tip.waitForExistence(timeout: 1) { tip.tap() }
        }
        XCTAssert(app.keys["Space"].exists, "the Sokki keyboard didn't come up")
        return field
    }

    private func type(_ text: String) {
        for c in text {
            let name = c == " " ? "Space" : String(c)
            let key = app.keys[name].exists ? app.keys[name] : app.keys[name.uppercased()]
            key.tap()
        }
    }

    func test3_typesAndFixesTypos() {
        let field = openKeyboard()
        shot("keyboard")
        type("das ist nciht ")
        XCTAssertEqual(field.value as? String, "Das ist nicht ")
        // Delete right after a fix puts back what was typed, and keeps it.
        app.keys["Delete"].tap()
        XCTAssertEqual(field.value as? String, "Das ist nciht ")
        type("und nciht ")
        XCTAssertEqual(field.value as? String, "Das ist nciht und nciht ")
        app.keys["a"].press(forDuration: 1)
        shot("typed")
        app.keys["Delete"].press(forDuration: 5)
        app.keys["Numbers"].tap()
        shot("numbers")
        // In a light app; iOS stays with the keyboard used last.
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        settings.searchFields.firstMatch.tap()
        XCTAssert(settings.keys["Space"].waitForExistence(timeout: 10))
        sleep(1)
        shot("keyboard light")
    }

    func test4_dictates() throws {
        let field = openKeyboard()
        app.buttons["Dictate"].firstMatch.tap()
        XCTAssert(app.buttons["Stop dictating"].waitForExistence(timeout: 5))
        sleep(2)
        shot("dictating")
        // The model may load for the first time, on the simulator's CPU.
        let done = NSPredicate { _, _ in self.app.buttons["Dictate"].firstMatch.isEnabled && !self.app.buttons["Stop dictating"].exists }
        wait(for: [expectation(for: done, evaluatedWith: nil)], timeout: 180)
        shot("dictated")
        let text = (field.value as? String ?? "").lowercased()
        XCTAssert(text.contains("meeting"), "heard: \(text)")
    }
}
