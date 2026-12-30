import XCTest

/// Journal après coup (2026-12-20, FR-018c/d) : semaine finie hier (`-uitest-past-week`), repas de la veille sautés
/// d'un coup, annulation, puis jour toujours atteignable une fois la semaine suivante créée.
extension OnboardingUITests {
    func testSkipRemainingMealsOfAPastDay() {
        let app = launchReady(["-uitest-past-week"])
        app.tab("Repas").tap()
        // Aucun planning ne contient aujourd'hui : jour libre affiché, sans repas (FR-018e).
        let free = app.buttons["journal-day-0"]
        XCTAssertTrue(free.appears(within: 5))
        XCTAssertTrue(free.isSelected)
        XCTAssertFalse(app.any("checkedMeals").exists)
        XCTAssertTrue(app.buttons["addExtra"].exists)
        Self.saveScreenshot(app, name: "journal-free-day")
        let yesterday = app.buttons["journal-day--1"]
        yesterday.tap()
        XCTAssertTrue(yesterday.isSelected)

        let skip = app.buttons["skipRemaining"]
        app.reveal(skip)
        skip.tap()
        let undo = app.buttons["undoSkipRemaining"]
        XCTAssertTrue(undo.appears(within: 3))
        XCTAssertTrue(app.containing("4 repas marqués comme sautés.").exists)
        Self.saveScreenshot(app, name: "journal-skip-remaining")
        undo.tap()
        XCTAssertTrue(skip.appears(within: 3))
        skip.tap()
        XCTAssertTrue(undo.appears(within: 3))

        // Semaine suivante créée dès aujourd'hui : la veille reste atteignable, ses repas restent sautés.
        app.revealUp(app.buttons["generateWeek"])
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["generateWeek"].vanishes(within: 15))
        let today = app.buttons["journal-day-0"]
        XCTAssertTrue(today.appears(within: 5))
        // Semaine créée : retour à aujourd'hui, avec ses repas, plus de jour libre.
        XCTAssertTrue(today.isSelected)
        XCTAssertTrue(app.any("checkedMeals").appears(within: 3))
        XCTAssertFalse(app.buttons["skipRemaining"].exists)
        let previous = app.buttons["journal-day--1"]
        XCTAssertFalse(previous.exists)
        // Barre de semaine : la semaine d'avant s'ouvre sur son dernier jour, la veille.
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(previous.appears(within: 3))
        XCTAssertTrue(previous.isSelected)
        XCTAssertFalse(today.exists)
        let replanned = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remettre à prévu'"))
        XCTAssertTrue(replanned.firstMatch.appears(within: 3))
        XCTAssertEqual(replanned.count, 4)
        XCTAssertFalse(app.buttons["skipRemaining"].exists)
        Self.saveScreenshot(app, name: "journal-past-day")
        app.buttons["nextWeek"].tap()
        XCTAssertTrue(today.appears(within: 3))
        XCTAssertTrue(today.isSelected)
    }

    /// Onglet Repas (FR-018f) : aujourd'hui se coche, le nom ouvre la recette ; demain aussi ; chiffres de la
    /// semaine dessous.
    func testMealsTodayAndTomorrow() {
        let app = launchReady()
        app.generateFirstWeek()
        Self.saveScreenshot(app, name: "meals-today")
        let eat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mangé' AND label CONTAINS ':'"))
        XCTAssertTrue(eat.firstMatch.appears(within: 5))
        XCTAssertEqual(eat.count, 4)
        eat.firstMatch.tap()
        XCTAssertEqual(app.any("checkedMeals").label, "1 sur 4 cochés")
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.appears(within: 3))
        meal.tap()
        XCTAssertTrue(app.buttons["cookingMode"].appears(within: 15))
        app.back()

        let tomorrow = app.buttons["journal-day-1"]
        XCTAssertTrue(tomorrow.appears(within: 5))
        tomorrow.tap()
        XCTAssertTrue(app.staticTexts["Au menu"].appears(within: 3))
        // Repas à venir : cochable à l'avance.
        XCTAssertEqual(eat.count, 4)
        let first = eat.firstMatch
        app.reveal(first)
        first.tap()
        Self.saveScreenshot(app, name: "meals-tomorrow-checked")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remettre à prévu'")).firstMatch.appears(within: 3))
        XCTAssertTrue(app.buttons["regenerateDay"].exists)
        XCTAssertTrue(app.buttons["addExtra"].exists)
        Self.saveScreenshot(app, name: "meals-tomorrow")

        XCTAssertEqual(app.staticTexts["weekStatus"].label, "Semaine en cours")
        // Chiffres de la semaine et suite à planifier, sous le jour.
        let next = app.buttons["planNextWeek"]
        app.reveal(next)
        XCTAssertTrue(app.staticTexts["La semaine"].exists || app.staticTexts["Ta semaine"].exists)
        Self.saveScreenshot(app, name: "meals-footer")
    }

    /// Captures en allemand, très grande police (rien de coupé du jour aux chiffres de la semaine).
    func testMealsInGermanAtLargeText() {
        let app = launch(["-AppleLanguages", "(de)", "-AppleLocale", "de_DE",
                          "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        app.onboard()
        app.generateFirstWeek("Mahlzeiten")
        Self.saveScreenshot(app, name: "meals-de-large")
        app.swipeUp()
        Self.saveScreenshot(app, name: "meals-de-large-2")
        app.reveal(app.buttons["planNextWeek"])
        Self.saveScreenshot(app, name: "meals-de-large-footer")
    }
}
