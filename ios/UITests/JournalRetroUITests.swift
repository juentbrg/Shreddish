import XCTest

/// Journal après coup (2026-12-20, FR-018c/d) : semaine finie hier (`-uitest-past-week`), repas de la veille sautés
/// d'un coup, annulation, puis jour toujours atteignable une fois la semaine suivante créée.
extension OnboardingUITests {
    func testSkipRemainingMealsOfAPastDay() {
        let app = launch(["-uitest-past-week"])
        onboard(app)
        app.tab("Journal").tap()
        // Aucun planning ne contient aujourd'hui : dernier jour passé affiché.
        let yesterday = app.buttons["journal-day--1"]
        XCTAssertTrue(yesterday.waitForExistence(timeout: 5))
        XCTAssertTrue(yesterday.isSelected)
        XCTAssertTrue(app.buttons["journal-day--7"].exists)

        let skip = app.buttons["skipRemaining"]
        reveal(skip, in: app)
        skip.tap()
        let undo = app.buttons["undoSkipRemaining"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["4 repas marqués comme sautés."].exists)
        Self.saveScreenshot(app, name: "journal-skip-remaining")
        undo.tap()
        XCTAssertTrue(skip.waitForExistence(timeout: 3))
        skip.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 3))

        // Semaine suivante créée dès aujourd'hui : la veille reste atteignable, ses repas restent sautés.
        app.tab("Semaine").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["day-0"].waitForExistence(timeout: 10))
        app.tab("Journal").tap()
        let today = app.buttons["journal-day-0"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        XCTAssertTrue(today.isSelected)
        XCTAssertFalse(app.buttons["skipRemaining"].exists)
        let previous = app.buttons["journal-day--1"]
        XCTAssertTrue(previous.waitForExistence(timeout: 3))
        previous.tap()
        XCTAssertTrue(previous.isSelected)
        let replanned = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remettre à prévu'"))
        XCTAssertTrue(replanned.firstMatch.waitForExistence(timeout: 3))
        XCTAssertEqual(replanned.count, 4)
        XCTAssertFalse(app.buttons["skipRemaining"].exists)
        Self.saveScreenshot(app, name: "journal-past-day")
    }
}
