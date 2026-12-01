import XCTest

final class PathLabLayoutTests: XCTestCase {
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        if alert.waitForExistence(timeout: 3) {
            for title in ["Allow While Using App", "Allow Once", "Allow"] {
                if alert.buttons[title].exists {
                    alert.buttons[title].tap()
                    break
                }
            }
        }
        XCTAssertTrue(app.textFields["pathlab.search"].waitForExistence(timeout: 20), "Map home did not appear")
        return app
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testCompactMapHome() {
        let app = launchApp()
        let dock = app.descendants(matching: .any).matching(identifier: "pathlab.dock").firstMatch
        XCTAssertTrue(dock.waitForExistence(timeout: 10))
        XCTAssertLessThanOrEqual(dock.frame.width, 60, "Map dock expanded horizontally")
        let favorite = app.buttons["pathlab.dock.favorites"]
        XCTAssertTrue(favorite.exists)
        XCTAssertGreaterThanOrEqual(favorite.frame.height, 44)
        XCTAssertGreaterThan(dock.frame.midX, app.frame.midX)
        XCTAssertTrue(app.buttons["pathlab.mode.fixed"].exists)
        let toggle = app.buttons["pathlab.details.toggle"]
        XCTAssertTrue(toggle.exists)
        capture(app, "01-home-compact")
        toggle.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "pathlab.details.content").firstMatch.waitForExistence(timeout: 5))
        capture(app, "02-home-expanded")
        toggle.tap()
        XCTAssertTrue(app.buttons["pathlab.mode.route"].exists)
        app.buttons["pathlab.mode.route"].tap()
        XCTAssertTrue(app.buttons["pathlab.mode.joystick"].waitForExistence(timeout: 5))
        capture(app, "03-route")
        app.buttons["pathlab.mode.joystick"].tap()
        XCTAssertTrue(app.buttons["pathlab.mode.fixed"].waitForExistence(timeout: 5))
        capture(app, "04-joystick")
        app.buttons["pathlab.mode.fixed"].tap()
        XCTAssertTrue(app.buttons["pathlab.details.toggle"].waitForExistence(timeout: 5))
    }

    func testSearchFocusAndCancel() {
        let app = launchApp()
        let field = app.textFields["pathlab.search"]
        field.tap()
        let cancel = app.buttons["pathlab.search.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        capture(app, "05-search")
        cancel.tap()
        XCTAssertTrue(app.buttons["pathlab.details.toggle"].waitForExistence(timeout: 5))
    }
}
