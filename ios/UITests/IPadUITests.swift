import XCTest

/// iPad (spec 021 FR-2117) : onglets, rotation sans perte de saisie ni de navigation, feuilles, fiche repas sur deux
/// colonnes. Sautés sur iPhone. Captures dans `SHOTS_DIR` (portrait et paysage), langue `IPAD_LANG` (français par défaut).
final class IPadUITests: XCTestCase {
    private var app: XCUIApplication!

    @MainActor
    override func setUp() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad seulement")
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    override func tearDown() async throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: Parcours vérifiés

    /// Saisie du premier lancement gardée à la rotation, puis les quatre onglets et le profil dans les deux sens.
    @MainActor
    func testTabsAndRotationKeepTypedProfile() {
        launch()
        app.buttons["acceptDisclaimer"].tap()
        XCTAssertTrue(app.buttons["goal-cut"].appears(within: 5))
        app.nextStep(then: app.textFields["height"])
        app.fillBody(weight: nil)
        rotate(.landscapeLeft)
        XCTAssertEqual(app.textFields["height"].value as? String, "180")
        app.fillBody(height: nil)
        app.nextStep(then: app.any("activity-sedentary"))
        app.nextStep(then: app.any("sessions"))
        app.nextStep(then: app.buttons["computeTargets"])
        app.nextStep("computeTargets", then: app.any("targetKcal"))
        app.reveal(app.buttons["seeTracking"])
        app.buttons["seeTracking"].tap()
        for tab in ["Repas", "Courses", "Recettes", "Suivi"] {
            app.tab(tab).tap()
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                rotate(orientation)
                XCTAssertTrue(app.tab(tab).isSelected, tab)
                XCTAssertEqual(app.any("tabBar").buttons.count, 6, tab)
            }
        }
        // Profil ouvert depuis la barre latérale, gardé à la rotation.
        app.openProfile()
        rotate(.portrait)
        XCTAssertTrue(app.buttons["preferencesSettings"].appears(within: 5))
    }

    /// Feuille de planification : période choisie gardée à la rotation, génération lancée en paysage.
    @MainActor
    func testPlanSheetKeepsChoiceOnRotation() {
        launch(["-uitest-profile"])
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        let tomorrow = app.buttons["Demain"].firstMatch
        XCTAssertTrue(tomorrow.appears(within: 3))
        tomorrow.tap()
        XCTAssertTrue(tomorrow.isSelected)
        rotate(.landscapeLeft)
        XCTAssertTrue(tomorrow.appears(within: 3))
        XCTAssertTrue(tomorrow.isSelected)
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.staticTexts["Semaine à venir"].appears(within: 15))
        XCTAssertEqual(app.staticTexts["weekStatus"].label, "Semaine à venir")
    }

    /// Fiche repas : ouverte à la rotation, ingrédients et étapes côte à côte en paysage, coches gardées.
    @MainActor
    func testMealDetailColumnsSurviveRotation() {
        launch(["-uitest-profile"])
        app.generateFirstWeek()
        openMeal()
        rotate(.landscapeLeft)
        let steps = app.descendants(matching: .any)["recipeSteps"].firstMatch
        XCTAssertTrue(steps.appears(within: 15))
        XCTAssertFalse(app.buttons["recipeTab-steps"].exists)
        let ingredient = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Huile de colza'")).firstMatch
        XCTAssertTrue(ingredient.appears(within: 3))
        XCTAssertLessThan(ingredient.frame.maxX, steps.frame.minX)
        ingredient.tap()
        XCTAssertTrue(ingredient.isSelected)
        rotate(.portrait)
        XCTAssertTrue(ingredient.appears(within: 3))
        XCTAssertTrue(ingredient.isSelected)
        rotate(.landscapeLeft)
        XCTAssertTrue(ingredient.isSelected)

        // Mode cuisine : l'étape en cours reste la même à la rotation.
        app.buttons["cookingMode"].tap()
        XCTAssertTrue(app.containing("Étape 1 sur 4").appears(within: 3))
        app.buttons["nextStep"].tap()
        XCTAssertTrue(app.containing("Étape 2 sur 4").appears(within: 3))
        rotate(.portrait)
        XCTAssertTrue(app.containing("Étape 2 sur 4").appears(within: 3))
        app.buttons["closeCookingMode"].tap()
        app.back()
        XCTAssertTrue(app.buttons["journal-day-0"].appears(within: 5))
    }

    /// Feuilles de partage du système : bulle ancrée sur iPad (liste de courses depuis un menu, carte de la semaine).
    @MainActor
    func testShareSheetsOpen() {
        launch(["-uitest-profile"])
        app.generateFirstWeek()
        app.openWeekMenu("shareWeek")
        let card = app.buttons["shareCard"]
        XCTAssertTrue(card.appears(within: 5))
        XCTAssertTrue(card.isHittable)
        card.tap()
        let sheet = app.descendants(matching: .any)["ActivityListView"].firstMatch
        XCTAssertTrue(sheet.appears(within: 10))
        shot("30-share-card")
        dismissPopover()
        closeSheet()
        tab(1)
        app.buttons["shareShoppingList"].tap()
        XCTAssertTrue(app.buttons["shareAsText"].appears(within: 3))
        app.buttons["shareAsText"].tap()
        XCTAssertTrue(sheet.appears(within: 10))
        shot("31-share-list")
    }

    /// Fenêtre rétrécie à la poignée (Stage Manager, fenêtres) : disposition étroite, planning et saisie gardés, puis
    /// fenêtre agrandie. Sauté si le simulateur n'a pas les fenêtres redimensionnables.
    @MainActor
    func testNarrowWindow() throws {
        launch(["-uitest-profile"])
        app.generateFirstWeek()
        openMeal()
        rotate(.landscapeLeft)
        XCTAssertTrue(app.descendants(matching: .any)["recipeSteps"].firstMatch.appears(within: 15))
        let full = app.windows.firstMatch.frame.width
        dragWindowCorner(toWidth: 400)
        // Taille gardée par le système : plein écran rendu aux tests suivants, même après un échec.
        addTeardownBlock { @MainActor in self.zoomIfNarrow(below: full) }
        let narrow = app.windows.firstMatch.frame.width
        try XCTSkipUnless(narrow < full * 0.7, "fenêtre non redimensionnable (\(narrow) sur \(full))")
        // Même fiche, de nouveau en onglets.
        XCTAssertTrue(app.buttons["recipeTab-steps"].appears(within: 5))
        shot("40-narrow-meal")
        app.back()
        XCTAssertTrue(app.buttons["journal-day-0"].appears(within: 5))
        shot("41-narrow-week")
        for (index, name) in ["43-narrow-shopping", "44-narrow-recipes", "45-narrow-tracking"].enumerated() {
            tab(index + 1)
            shot(name)
        }
        app.openProfile()
        shot("46-narrow-settings")
        zoomIfNarrow(below: full)
        shot("47-zoomed")
        XCTAssertGreaterThan(app.windows.firstMatch.frame.width, narrow * 1.5)
        XCTAssertTrue(app.buttons["preferencesSettings"].exists)
    }

    // MARK: Tour des écrans

    /// Une capture par écran, en portrait et en paysage.
    @MainActor
    func testTour() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SHOTS_DIR"] == nil, "captures seulement avec SHOTS_DIR")
        continueAfterFailure = true
        launch(["-uitest-past-week"])
        shots("01-welcome")
        app.buttons["acceptDisclaimer"].tap()
        shots("02-goal")
        app.nextStep(then: app.textFields["height"])
        shots("02-body")
        app.fillBody()
        app.nextStep(then: app.any("activity-sedentary"))
        shots("03-activity")
        app.nextStep(then: app.any("sessions"))
        shots("03-sport")
        app.nextStep(then: app.buttons["computeTargets"])
        shots("03-shopping")
        app.nextStep("computeTargets", then: app.any("targetKcal"))
        shots("04-targets", wait: 2)
        app.reveal(app.buttons["seeTracking"])
        app.buttons["seeTracking"].tap()
        tab(0)
        shots("05-journal-past")
        app.buttons["generateWeek"].tap()
        shots("06-new-week")
        app.buttons["startGeneration"].tap()
        shot("07-generation", wait: 1.2)
        XCTAssertTrue(app.buttons["journal-day-0"].appears(within: 15))
        shots("08-week", wait: 1.5)
        openMeal()
        _ = app.buttons["cookingMode"].appears(within: 15)
        shots("09-meal", wait: 1.2)
        app.buttons["saveRecipe"].tap()
        app.buttons["cookingMode"].tap()
        shots("10-cooking")
        app.buttons["closeCookingMode"].tap()
        open("replaceMeal", "11-replace")
        closeSheet()
        app.back()
        open("regenerateDay", "12-regenerate")
        closeSheet()
        openWeekMenuShot()
        open("shareWeek", "13-share-week")
        closeSheet()
        openWeekMenuShot()
        open("deletePlan", "14-delete-sheet")
        closeSheet()

        shots("15-journal")
        open("addExtra", "16-quick-add")
        closeSheet()
        tab(1)
        shots("17-shopping")
        open("shareShoppingList", "18-shopping-menu")
        closeSheet()
        tab(2)
        shots("19-recipes")
        app.buttons["savedRecipe"].firstMatch.press(forDuration: 1.2)
        let remove = app.buttons.matching(NSPredicate(format: "label IN {'Retirer des recettes', 'Aus Rezepten entfernen'}")).firstMatch
        if remove.appears(within: 3) {
            remove.tap()
            shots("20-remove-sheet")
            closeSheet()
        }
        app.buttons["createRecipe"].tap()
        shots("21-new-recipe")
        closeSheet()
        tab(3)
        shots("22-tracking")
        for _ in 0..<4 where !app.buttons["bodyProgress"].isHittable { app.swipeUp() }
        app.buttons["bodyProgress"].tap()
        shots("22-progress")
        app.back()
        app.openProfile()
        shots("23-settings")
        open("healthSettings", "24-health")
        app.back()
        open("preferencesSettings", "25-preferences")
        app.back()
        open("householdSettings", "26-household")
        app.back()
        open("subscriptionSettings", "27-subscription")
        app.buttons["openPaywall"].tap()
        shots("28-paywall", wait: 2)
    }

    // MARK: Aides

    @MainActor
    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        let language = ProcessInfo.processInfo.environment["IPAD_LANG"] ?? ""
        app.launchArguments = ["-uitest"] + extra
            + (language.isEmpty ? [] : ["-AppleLanguages", "(\(language))", "-AppleLocale", "de_DE"])
        app.launch()
    }

    @MainActor
    private func rotate(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let window = app.windows.firstMatch
        let turned = NSPredicate { _, _ in (window.frame.width > window.frame.height) == orientation.isLandscape }
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: turned, object: nil)], timeout: 5)
        Thread.sleep(forTimeInterval: 0.6)
    }

    /// Double toucher sur la barre de titre : la fenêtre reprend tout l'écran.
    @MainActor
    private func zoomIfNarrow(below full: CGFloat) {
        guard app.windows.firstMatch.frame.width < full * 0.9 else { return }
        app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).doubleTap()
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Poignée en bas à droite de la fenêtre (pleine au départ), glissée jusqu'à la largeur demandée.
    @MainActor
    private func dragWindowCorner(toWidth width: CGFloat) {
        let corner = app.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -12, dy: -12))
        let target = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: width, dy: -30))
        corner.press(forDuration: 0.2, thenDragTo: target, withVelocity: .default, thenHoldForDuration: 0.5)
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Menu « Ta semaine », une fois ses tuiles en place.
    @MainActor
    private func openWeekMenuShot() {
        app.revealUp(app.buttons["weekMenu"])
        app.buttons["weekMenu"].tap()
        XCTAssertTrue(app.buttons["shareWeek"].appears(within: 3))
    }

    @MainActor
    private func openMeal() {
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.appears(within: 5))
        meal.tap()
    }

    /// Onglet par son rang, dans la langue du parcours.
    @MainActor
    private func tab(_ index: Int) {
        let german = ProcessInfo.processInfo.environment["IPAD_LANG"] == "de"
        let names = german ? ["Mahlzeiten", "Einkauf", "Rezepte", "Verlauf"] : ["Repas", "Courses", "Recettes", "Suivi"]
        app.tab(names[index]).tap()
        Thread.sleep(forTimeInterval: 0.5)
    }

    @MainActor
    private func open(_ id: String, _ name: String) {
        let target = app.descendants(matching: .any)[id].firstMatch
        for _ in 0..<5 where !(target.appears(within: 1) && target.isHittable) { app.swipeUp() }
        target.tap()
        shots(name, wait: 1.2)
    }

    /// Feuille fermée par son bouton de gauche.
    @MainActor
    private func closeSheet() {
        let close = app.buttons.matching(NSPredicate(format: "label IN {'Annuler', 'Fermer', 'Abbrechen', 'Schließen'}")).firstMatch
        if close.appears(within: 2) { close.tap() }
        Thread.sleep(forTimeInterval: 0.8)
    }

    @MainActor
    private func dismissPopover() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.6)).tap()
        Thread.sleep(forTimeInterval: 0.6)
    }

    @MainActor
    private func shot(_ name: String, wait: TimeInterval = 0.8) {
        Thread.sleep(forTimeInterval: wait)
        guard let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        // Écran redressé : la capture de l'app est couchée et coupée en paysage.
        let screen = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let upright = UIGraphicsImageRenderer(size: screen.size, format: format).image { _ in screen.draw(at: .zero) }
        try? upright.pngData()?.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }

    @MainActor
    private func shots(_ name: String, wait: TimeInterval = 0.8) {
        shot("\(name)-p", wait: wait)
        rotate(.landscapeLeft)
        shot("\(name)-l", wait: 0.4)
        rotate(.portrait)
    }
}
