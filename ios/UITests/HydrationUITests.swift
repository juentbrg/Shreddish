import XCTest

/// Hydratation (spec 034) : désactivée par défaut, activée dans les réglages, un verre ajouté au journal.
extension OnboardingUITests {
    func testHydrationAddGlass() {
        let app = launch()
        onboard(app)
        app.tab("Journal").tap()
        XCTAssertFalse(app.otherElements["hydrationCard"].exists)
        XCTAssertFalse(app.buttons["hydrationAddGlass"].exists)

        app.tab("Profil").tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        let row = app.buttons["hydrationSettings"]
        reveal(row, in: app)
        row.tap()
        let toggle = app.switches["hydrationToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.switches.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["hydrationAutoGoal"].waitForExistence(timeout: 3))
        Self.saveScreenshot(app, name: "hydration-settings")
        app.back()
        app.back()

        app.tab("Journal").tap()
        let add = app.buttons["hydrationAddGlass"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        let progress = app.descendants(matching: .any)["hydrationProgress"]
        XCTAssertTrue(progress.label.hasPrefix("0 ml"), progress.label)
        add.tap()
        XCTAssertTrue(app.buttons["hydrationUndo"].waitForExistence(timeout: 3))
        let after = app.descendants(matching: .any)["hydrationProgress"]
        XCTAssertTrue(after.label.hasPrefix("250 ml"), after.label)
        Self.saveScreenshot(app, name: "hydration-journal")
        app.buttons["hydrationUndo"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["hydrationProgress"].label.hasPrefix("0 ml"))
    }
}
