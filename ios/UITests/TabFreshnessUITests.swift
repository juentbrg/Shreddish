import XCTest

/// Onglets gardés prêts (spec 035, FR-3514) : une page déjà ouverte suit ce qui change ailleurs.
extension OnboardingUITests {
    func testOpenedTabsFollowChanges() {
        let app = launch(["-uitest-demo"])
        XCTAssertTrue(app.buttons["servedEaten"].appears(within: 15))
        for name in ["Courses", "Recettes", "Suivi", "Repas"] { app.tab(name).tap() }
        app.tab("Suivi").tap()
        XCTAssertTrue(app.any("scaleDial").appears(within: 5))
        XCTAssertFalse(dial(app).contains("77,1"), dial(app))

        // Repas mangé : retiré des courses, compté dans le suivi.
        app.tab("Courses").tap()
        XCTAssertTrue(app.buttons["manageStock"].appears(within: 5))
        let removed = app.any("loggedMealsRemoved"), removedBefore = removed.exists ? removed.label : ""
        app.tab("Repas").tap()
        let eaten = app.buttons["servedEaten"]
        app.reveal(eaten)
        eaten.tap()
        XCTAssertTrue(app.any("checkedMeals").label.hasPrefix("1 "), app.any("checkedMeals").label)
        app.tab("Courses").tap()
        XCTAssertTrue(changes(removed, from: removedBefore))

        // Stock complété : compte de la tuile refait au retour.
        let stock = app.buttons["manageStock"], stockBefore = stock.label
        stock.tap()
        app.buttons["addStock"].tap()
        let field = app.textFields["stockProductField"]
        XCTAssertTrue(field.appears(within: 3))
        field.tap()
        field.typeText("lentil")
        let lentils = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stockProduct-'")).firstMatch
        XCTAssertTrue(lentils.appears(within: 3))
        lentils.tap()
        app.buttons["saveStock"].tap()
        XCTAssertTrue(app.any("stockRow").appears(within: 5))
        app.back()
        XCTAssertTrue(changes(stock, from: stockBefore))

        // Pesée depuis « + », sur Courses : cadran du suivi à jour.
        app.buttons["addMenu"].tap()
        app.buttons["add-weigh"].tap()
        let input = app.textFields["weightInput"]
        XCTAssertTrue(input.appears(within: 5))
        input.tap()
        input.typeText("77,1")
        app.buttons["saveWeight"].tap()
        let later = app.buttons["Plus tard"].firstMatch
        if later.appears(within: 3) { later.tap() }
        app.tab("Suivi").tap()
        XCTAssertTrue(dial(app).contains("77,1"), dial(app))
    }

    /// Mode sombre pendant l'usage : pages, barre et vague déjà affichées changent de couleurs.
    func testAppearanceChangesWhileOpen() {
        let app = launch(["-uitest-demo"])
        XCTAssertTrue(app.buttons["servedEaten"].appears(within: 15))
        for name in ["Courses", "Recettes", "Suivi", "Repas"] { app.tab(name).tap() }
        for (style, suffix) in [(XCUIDevice.Appearance.dark, "dark"), (.light, "light")] {
            XCUIDevice.shared.appearance = style
            sleep(1)
            for name in ["Repas", "Courses", "Recettes", "Suivi"] {
                app.tab(name).tap()
                Self.saveScreenshot(app, name: "live-\(suffix)-\(name)")
            }
            app.tab("Repas").tap()
            app.reveal(app.buttons["hydrationAddGlass"])
            Self.saveScreenshot(app, name: "live-\(suffix)-eau")
            for _ in 0..<4 { app.swipeDown() }
        }
    }

    private func dial(_ app: XCUIApplication) -> String { app.any("scaleDial").value as? String ?? "" }

    private func changes(_ element: XCUIElement, from old: String) -> Bool {
        let changed = NSPredicate { _, _ in element.exists && element.label != old }
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 6) == .completed
    }
}
