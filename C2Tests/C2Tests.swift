import XCTest

/** The real app on a simulated iPhone, against test/pretend.mjs */
final class C2Tests: XCTestCase {
    let app = XCUIApplication()
    func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    func see(_ text: String, _ wait: TimeInterval = 20) {
        let any = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(any.waitForExistence(timeout: wait), "Can't see: \(text)")
    }
    func pair(_ code: String) {
        app.open(URL(string: "c2://pair?u=http%3A%2F%2F127.0.0.1%3A8022&c=\(code)")!)
        let yes = app.alerts.buttons["Connect"]
        XCTAssertTrue(yes.waitForExistence(timeout: 15))
        yes.tap()
    }
    @MainActor func testEverything() async throws {
        continueAfterFailure = false
        app.launch()
        see("Connect to your laptop"); shot("1-pair")
        pair("wrong"); see("That code is old"); shot("2-old-code")
        pair("123456"); see("Pretend laptop"); see("Pressed 0"); shot("3-paired")
        app.webViews.buttons["Yes"].firstMatch.tap()
        see("Pressed 1")
        let box = app.webViews.textViews.firstMatch
        box.tap()
        box.typeText("Half a thought")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        // The box has to sit above the keyboard, not under it
        XCTAssertLessThanOrEqual(box.frame.maxY, app.keyboards.firstMatch.frame.minY + 1)
        shot("4-keyboard")
        // The laptop goes to sleep and wakes up, and the words are still there
        _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8022/away")!)
        see("Can't reach your laptop"); XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5)); shot("5-away")
        XCTAssertTrue(app.staticTexts["Can't reach your laptop"].waitForNonExistence(timeout: 40))
        see("Pretend laptop"); shot("6-back")
        XCTAssertEqual(box.value as? String, "Half a thought")
        // Still paired after a restart
        app.terminate(); app.launch()
        see("Pressed 1"); shot("7-restart")
    }
}
