import XCTest

/// Journal après coup (2026-12-20, FR-018c/d) : semaine finie hier (`-uitest-past-week`), repas de la veille sautés
/// d'un coup, annulation, puis jour toujours atteignable une fois la semaine suivante créée.
extension OnboardingUITests {
    func testSkipRemainingMealsOfAPastDay() {
        let app = launch(["-uitest-past-week"])
        onboard(app)
        app.tab("Repas").tap()
        // Aucun planning ne contient aujourd'hui : jour libre affiché, sans repas (FR-018e).
        let free = app.buttons["journal-day-0"]
        XCTAssertTrue(free.waitForExistence(timeout: 5))
        XCTAssertTrue(free.isSelected)
        XCTAssertFalse(app.staticTexts["Repas du jour"].exists)
        XCTAssertTrue(app.buttons["addExtra"].exists)
        Self.saveScreenshot(app, name: "journal-free-day")
        let yesterday = app.buttons["journal-day--1"]
        yesterday.tap()
        XCTAssertTrue(yesterday.isSelected)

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
        revealUp(app.buttons["generateWeek"], in: app)
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["generateWeek"].waitForNonExistence(timeout: 15))
        let today = app.buttons["journal-day-0"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        // Semaine créée : retour à aujourd'hui, avec ses repas, plus de jour libre.
        XCTAssertTrue(today.isSelected)
        XCTAssertTrue(app.staticTexts["Repas du jour"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["skipRemaining"].exists)
        let previous = app.buttons["journal-day--1"]
        XCTAssertFalse(previous.exists)
        // Barre de semaine : la semaine d'avant s'ouvre sur son dernier jour, la veille.
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(previous.waitForExistence(timeout: 3))
        XCTAssertTrue(previous.isSelected)
        XCTAssertFalse(today.exists)
        let replanned = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remettre à prévu'"))
        XCTAssertTrue(replanned.firstMatch.waitForExistence(timeout: 3))
        XCTAssertEqual(replanned.count, 4)
        XCTAssertFalse(app.buttons["skipRemaining"].exists)
        Self.saveScreenshot(app, name: "journal-past-day")
        app.buttons["nextWeek"].tap()
        XCTAssertTrue(today.waitForExistence(timeout: 3))
        XCTAssertTrue(today.isSelected)
    }

    /// Onglet Repas (FR-018f) : aujourd'hui se coche, le nom ouvre la recette ; demain aussi ; la vue semaine liste les jours et mène au jour touché.
    func testMealsDayAndWeekViews() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        Self.saveScreenshot(app, name: "meals-today")
        let eat = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mangé' AND label CONTAINS ':'"))
        XCTAssertTrue(eat.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(eat.count, 4)
        eat.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["1 sur 4 cochés"].waitForExistence(timeout: 3))
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.waitForExistence(timeout: 3))
        meal.tap()
        XCTAssertTrue(app.buttons["cookingMode"].waitForExistence(timeout: 15))
        app.back()

        let tomorrow = app.buttons["journal-day-1"]
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 5))
        tomorrow.tap()
        XCTAssertTrue(app.staticTexts["Au menu"].waitForExistence(timeout: 3))
        // Repas à venir : cochable à l'avance.
        XCTAssertEqual(eat.count, 4)
        let first = eat.firstMatch
        reveal(first, in: app)
        first.tap()
        Self.saveScreenshot(app, name: "meals-tomorrow-checked")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remettre à prévu'")).firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["regenerateDay"].exists)
        XCTAssertTrue(app.buttons["addExtra"].exists)
        Self.saveScreenshot(app, name: "meals-tomorrow")

        app.showMeals("Semaine")
        XCTAssertEqual(app.staticTexts["weekStatus"].label, "Semaine en cours")
        XCTAssertTrue(app.buttons["weekDay-0"].label.contains("aujourd'hui"), app.buttons["weekDay-0"].label)
        Self.saveScreenshot(app, name: "meals-week")
        let third = app.buttons["weekDay-2"]
        reveal(third, in: app)
        third.tap()
        XCTAssertTrue(app.buttons["journal-day-2"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["journal-day-2"].isSelected)
    }

    /// Captures en allemand, très grande police (rien de coupé dans la vue jour et la vue semaine).
    func testMealsInGermanAtLargeText() {
        let app = launch(["-AppleLanguages", "(de)", "-AppleLocale", "de_DE",
                          "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        app.buttons["acceptDisclaimer"].tap()
        // Clavier fermé entre les champs : il couvre le suivant à cette taille.
        for (field, value) in [("height", "180"), ("weight", "80")] {
            let input = app.textFields[field]
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            reveal(input, in: app)
            // Libellé au-dessus de la saisie à cette taille : toucher la saisie, en bas à droite.
            input.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.8)).tap()
            input.typeText(value)
            app.buttons["keyboardDone"].tap()
        }
        for id in ["profileNext", "computeTargets"] {
            let button = app.buttons[id]
            for _ in 0..<15 where !(button.exists && button.isHittable) { app.swipeUp() }
            button.tap()
        }
        app.tab("Mahlzeiten").tap()
        let generate = app.buttons["generateWeek"]
        reveal(generate, in: app)
        generate.tap()
        reveal(app.buttons["startGeneration"], in: app)
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 15))
        Self.saveScreenshot(app, name: "meals-de-large")
        app.swipeUp()
        Self.saveScreenshot(app, name: "meals-de-large-2")
        // Grande police : sélecteur en menu.
        app.swipeDown()
        app.buttons.matching(NSPredicate(format: "identifier == 'mealsMode' OR label == 'Tag'")).firstMatch.tap()
        app.buttons["Woche"].firstMatch.tap()
        XCTAssertTrue(app.buttons["weekDay-0"].waitForExistence(timeout: 5))
        reveal(app.buttons["weekDay-0"], in: app)
        Self.saveScreenshot(app, name: "meals-de-large-week")
    }
}
