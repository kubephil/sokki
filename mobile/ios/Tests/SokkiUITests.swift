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
        let mic = app.buttons["sokki mic"]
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

    func test4_dictates() {
        dictate(into: openKeyboard(), shots: "dictat")
    }

    /// A native text field: the app's page is a web view.
    func test5_dictatesInAnotherApp() {
        _ = openKeyboard() // iOS stays with the keyboard used last
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        let field = settings.searchFields.firstMatch
        field.tap()
        dictate(into: field, in: settings, shots: "search dictat")
    }

    /// Plays `sokki_test.wav` (scripts/test.sh): five sentences with a pause
    /// between them, each with a word of its own. A word stays once the
    /// next one has begun.
    private func dictate(into field: XCUIElement, in app: XCUIApplication? = nil, shots: String) {
        let app = app ?? self.app
        let words = ["meeting", "garden", "kitchen", "holidays", "garage"]
        let mic = app.buttons["sokki mic"]
        XCTAssert(mic.waitForExistence(timeout: 10))
        mic.tap()
        XCTAssert(app.buttons["Stop dictating"].waitForExistence(timeout: 5))
        sleep(2)
        shot(shots + "ing")
        // The model may load for the first time, on the simulator's CPU.
        let end = Date(timeIntervalSinceNow: 180)
        while !(mic.isEnabled && mic.label == "Dictate"), Date() < end {
            check(field, words)
            usleep(300_000)
        }
        shot(shots + "ed")
        let text = check(field, words)
        for word in words {
            XCTAssertEqual(text.components(separatedBy: word).count, 2, "\(word) once in: \(text)")
        }
    }

    /// No gap before the last of `words` that is there, and all in order.
    @discardableResult
    private func check(_ field: XCUIElement, _ words: [String]) -> String {
        let text = (field.value as? String ?? "").lowercased()
        let at = words.map { text.range(of: $0)?.lowerBound }
        let begun = at.prefix((at.lastIndex { $0 != nil } ?? -1) + 1)
        XCTAssert(!begun.contains { $0 == nil }, "lost words: \(text)")
        XCTAssertEqual(begun.compactMap { $0 }, begun.compactMap { $0 }.sorted(), "wrong order: \(text)")
        return text
    }
}
