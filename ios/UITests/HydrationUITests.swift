import XCTest

/// Hydratation (spec 034) : désactivée par défaut, activée dans les réglages, un verre ajouté au journal.
extension OnboardingUITests {
    func testHydrationAddGlass() {
        let app = launchReady()
        app.tab("Repas").tap()
        XCTAssertFalse(app.otherElements["hydrationCard"].exists)
        XCTAssertFalse(app.buttons["hydrationAddGlass"].exists)

        app.openSettings("hydrationSettings")
        let toggle = app.switches["hydrationToggle"]
        XCTAssertTrue(toggle.appears(within: 3))
        XCTAssertEqual(toggle.value as? String, "0")
        app.flip("hydrationToggle")
        XCTAssertTrue(app.descendants(matching: .any)["hydrationAutoGoal"].appears(within: 3))
        Self.saveScreenshot(app, name: "hydration-settings")
        app.back()

        app.tab("Repas").tap()
        let add = app.buttons["hydrationAddGlass"]
        app.reveal(add)
        XCTAssertTrue(add.appears(within: 5))
        let progress = app.descendants(matching: .any)["hydrationProgress"]
        XCTAssertTrue((progress.value as? String ?? "").hasPrefix("0"), "\(progress.value ?? "")")
        add.tap()
        XCTAssertTrue(app.buttons["hydrationUndo"].appears(within: 3))
        let drunk = { (app.any("hydrationProgress").value as? String ?? "").replacingOccurrences(of: "\u{00A0}", with: " ") }
        XCTAssertTrue(drunk().hasPrefix("250 ml"), drunk())
        Self.saveScreenshot(app, name: "hydration-journal")
        app.buttons["hydrationUndo"].tap()
        XCTAssertTrue(drunk().hasPrefix("0"), drunk())
    }
}
