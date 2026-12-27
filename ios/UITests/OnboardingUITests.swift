import XCTest

/// Parcours par user story, IA bouchonnée (`-uitest` : store en mémoire, transport simulé).
final class OnboardingUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest"] + extra
        app.launch()
        return app
    }

    /// Ferme le clavier puis fait défiler jusqu'à l'élément (formulaire plus long que l'écran).
    func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        if app.buttons["keyboardDone"].exists { app.buttons["keyboardDone"].tap() }
        var attempts = 0
        while !(element.exists && element.isHittable) && attempts < 8 {
            app.swipeUp()
            attempts += 1
        }
    }

    /// Bouton de barre d'outils d'une feuille, masqué après défilement sur grand écran : remonte jusqu'à lui.
    func revealUp(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<5 where !element.exists { app.swipeDown() }
    }

    /// `consent` : réponse à l'étape d'accord OpenAI, montrée seulement sans accord (`-uitest-no-consent`).
    func onboard(_ app: XCUIApplication, consent: Bool? = nil) {
        app.buttons["acceptDisclaimer"].tap()
        let height = app.textFields["height"]
        XCTAssertTrue(height.waitForExistence(timeout: 5))
        height.tap()
        height.typeText("180")
        let weight = app.textFields["weight"]
        weight.tap()
        weight.typeText("80")
        let next = app.buttons["profileNext"]
        reveal(next, in: app)
        next.tap()
        // Étape courses (FR-2721) : budget, magasin et façon de manger, réglages par défaut.
        let compute = app.buttons["computeTargets"]
        XCTAssertTrue(compute.waitForExistence(timeout: 5))
        reveal(compute, in: app)
        compute.tap()
        if let consent {
            // Bas de liste : créé seulement une fois défilé.
            XCTAssertTrue(app.navigationBars["Tes données et l'IA"].waitForExistence(timeout: 5))
            let button = app.buttons[consent ? "acceptAIConsent" : "declineAIConsent"]
            reveal(button, in: app)
            button.tap()
        }
    }

    /// US1 : disclaimer → profil → cibles 1819 kcal (homme 30 ans, 180 cm, 80 kg, sèche ; défauts
    /// spec 002 : bureau, 3 séances de 60 min modérées).
    func testOnboardingShowsReferenceTargets() {
        let app = launch()
        onboard(app)
        let target = app.staticTexts["targetKcal"]
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        let digits = target.label.filter(\.isNumber)
        XCTAssertTrue(digits.hasPrefix("1819"), "Cible affichée : \(target.label)")
    }

    /// US1 : taille hors bornes refusée.
    func testOutOfRangeHeightIsRejected() {
        let app = launch()
        app.buttons["acceptDisclaimer"].tap()
        let height = app.textFields["height"]
        XCTAssertTrue(height.waitForExistence(timeout: 5))
        height.tap()
        height.typeText("30")
        let weight = app.textFields["weight"]
        weight.tap()
        weight.typeText("80")
        let next = app.buttons["profileNext"]
        reveal(next, in: app)
        XCTAssertTrue(app.staticTexts["validationError"].waitForExistence(timeout: 3)
            || app.otherElements["validationError"].exists)
        XCTAssertFalse(next.isEnabled)
    }

    /// Sans accès à l'IA dans le build : génération indisponible, jamais de clé à saisir ni de clé mentionnée (spec 009).
    func testWithoutKeyShowsServiceUnavailable() {
        let app = launch(["-uitest-no-key"])
        onboard(app)
        app.tab("Repas").tap()
        XCTAssertTrue(app.staticTexts["aiUnavailable"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["generateWeek"].exists)
    }

    /// US2 + US5 : génération simulée → 7 jours, liste de courses remplie.
    func testGenerateWeekThenShoppingList() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        let generate = app.buttons["generateWeek"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        generate.tap()
        let start = app.buttons["startGeneration"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.tab("Courses").tap()
        XCTAssertTrue(app.descendants(matching: .any)["weekCost"].waitForExistence(timeout: 5))
        // Stock en bouton sous le budget, plus de carte ni d'icône en haut (spec 027, FR-2725).
        XCTAssertTrue(app.buttons["manageStock"].exists)
        Self.saveScreenshot(app, name: "shopping-top")
        // Spec 018 : article coché (déjà chez soi) retiré du reste à acheter.
        let remaining = app.descendants(matching: .any)["remainingCost"]
        XCTAssertTrue(remaining.waitForExistence(timeout: 5))
        let before = remaining.label
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'shopping-'")).firstMatch
        reveal(item, in: app)
        item.tap()
        let changed = NSPredicate { _, _ in remaining.label != before }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 3), .completed)
        Self.saveScreenshot(app, name: "shopping-remaining")
        // Spec 019 : tout coché → valider les courses, liste figée, rouvrable.
        var guardCount = 0
        while !app.buttons["validateShopping"].exists && guardCount < 40 {
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'shopping-'")).allElementsBoundByIndex
                .first { !$0.isSelected && $0.isHittable }
            if let row { row.tap() } else { app.swipeUp() }
            guardCount += 1
        }
        Self.saveScreenshot(app, name: "shopping-loop-end")
        let validate = app.buttons["validateShopping"]
        XCTAssertTrue(validate.waitForExistence(timeout: 3))
        reveal(validate, in: app)
        Self.saveScreenshot(app, name: "shopping-validate")
        validate.tap()
        XCTAssertTrue(app.buttons["reopenShopping"].waitForExistence(timeout: 3))
        Self.saveScreenshot(app, name: "shopping-validated")
    }

    /// Étapes de recette : glisser vers la gauche passe à l'étape suivante, vers la droite revient.
    func testRecipeStepsSwipe() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        let start = app.buttons["startGeneration"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        let day = app.buttons["journal-day-0"]
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        day.tap()
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        meal.tap()
        let cooking = app.buttons["cookingMode"]
        reveal(cooking, in: app)
        XCTAssertTrue(cooking.waitForExistence(timeout: 15))
        Self.saveScreenshot(app, name: "meal-detail")
        app.buttons["recipeTab-steps"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["recipeSteps"].waitForExistence(timeout: 3))
        Self.saveScreenshot(app, name: "meal-steps")
        app.buttons["recipeTab-nutrition"].tap()
        Self.saveScreenshot(app, name: "meal-nutrition")
        app.buttons["recipeTab-ingredients"].tap()
        cooking.tap()
        let card = app.descendants(matching: .any)["currentStep"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Étape 1 sur 4"].waitForExistence(timeout: 2))
        Self.saveScreenshot(app, name: "cooking-mode")
        card.swipeLeft()
        XCTAssertTrue(app.staticTexts["Étape 2 sur 4"].waitForExistence(timeout: 2))
        app.descendants(matching: .any)["currentStep"].swipeRight()
        XCTAssertTrue(app.staticTexts["Étape 1 sur 4"].waitForExistence(timeout: 2))
    }

    /// Spec 017 : écran d'achat en trois niveaux, un seul « Code promo App Store », aucun code
    /// d'invitation ; conditions et confidentialité en pied.
    func testPaywallSingleCodeEntry() {
        let app = launch()
        onboard(app)
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        let subscription = app.buttons["subscriptionSettings"]
        reveal(subscription, in: app)
        subscription.tap()
        app.buttons["openPaywall"].tap()
        XCTAssertTrue(app.buttons["Plus tard"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 2)
        Self.saveScreenshot(app, name: "paywall-top")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 0.6)
        Self.saveScreenshot(app, name: "paywall-bottom")
        XCTAssertTrue(app.buttons["paywallCode"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["restorePurchases"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["paywallLegal"].exists)
        XCTAssertFalse(app.buttons["inviteFromPaywall"].exists)
    }

    /// Spec 007 : valeurs d'un complément selon sa nature (whey à macros, créatine en dose).
    func testSupplementProteinPerServing() {
        let app = launch()
        onboard(app)
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        app.buttons["preferencesSettings"].tap()
        let whey = app.buttons["suggestion-Whey"]
        reveal(whey, in: app)
        whey.tap()
        let item = app.buttons["item-Whey"]
        reveal(item, in: app)
        item.tap()
        let serving = app.textFields["servingSize"]
        XCTAssertTrue(serving.waitForExistence(timeout: 3))
        serving.tap()
        serving.typeText("30")
        for (field, value) in [("kcalPerServing", "118"), ("proteinPerServing", "24"), ("carbsPerServing", "2"), ("fatPerServing", "2")] {
            let element = app.textFields[field]
            reveal(element, in: app)
            element.tap()
            element.typeText(value)
        }
        app.buttons["keyboardDone"].tap()
        app.back()
        let summary = app.buttons["item-Whey"]
        XCTAssertTrue(summary.waitForExistence(timeout: 3))
        // Espaces insécables entre nombre et unité (français) : comparées comme des espaces.
        let plain = summary.label.replacingOccurrences(of: "\u{00A0}", with: " ")
        XCTAssertTrue(plain.contains("Dose de 30 g · 118 kcal · P 24 g · G 2 g · L 2 g"), summary.label)

        // Créatine : dose simple, pas de protéines par dose.
        let creatine = app.buttons["suggestion-Créatine"]
        reveal(creatine, in: app)
        creatine.tap()
        let creatineItem = app.buttons["item-Créatine"]
        reveal(creatineItem, in: app)
        creatineItem.tap()
        let dose = app.textFields["doseAmount"]
        XCTAssertTrue(dose.waitForExistence(timeout: 3))
        XCTAssertFalse(app.textFields["proteinPerServing"].exists)
        dose.tap()
        dose.typeText("5")
        app.buttons["keyboardDone"].tap()
        app.back()
        XCTAssertTrue(creatineItem.waitForExistence(timeout: 3))
        XCTAssertTrue(creatineItem.label.contains("5 g par prise, 1 fois par jour"), creatineItem.label)
    }

    /// Semaine générée avec une alerte de budget (courses simulées au-dessus du plafond) : affichée à la fin de la
    /// génération avec son avertissement (spec 027, FR-2703b), la semaine en cours juste avant, inchangée.
    func assertUpcomingWeekShownWithBudgetAlert(_ app: XCUIApplication) {
        let status = app.staticTexts["weekStatus"]
        XCTAssertTrue(app.staticTexts["Semaine à venir"].waitForExistence(timeout: 15))
        XCTAssertEqual(status.label, "Semaine à venir")
        XCTAssertFalse(app.buttons["journal-day-0"].exists)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Courses estimées'")).firstMatch
            .waitForExistence(timeout: 3))
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(app.staticTexts["Semaine en cours"].waitForExistence(timeout: 3))
        // Aller-retour par les flèches du sélecteur ; fin sur la semaine en cours.
        let next = app.buttons["nextWeek"]
        XCTAssertTrue(next.waitForExistence(timeout: 5) && next.isEnabled)
        next.tap()
        XCTAssertTrue(app.staticTexts["Semaine à venir"].waitForExistence(timeout: 3))
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(app.staticTexts["Semaine en cours"].waitForExistence(timeout: 3))
    }

    /// Spec 006 : une semaine à venir se planifie sans remplacer celle en cours.
    func testPlanUpcomingWeek() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.buttons["weekMenu"].tap()
        app.buttons["newWeek"].tap()
        let tomorrow = app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Demain'")).firstMatch
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 3))
        tomorrow.tap()
        app.buttons["startGeneration"].tap()
        // Semaine simulée au-dessus du plafond : montrée avec son alerte.
        assertUpcomingWeekShownWithBudgetAlert(app)
    }

    /// La semaine suivante se planifie depuis le bouton sous le planning, sans toucher à la semaine en cours.
    func testPlanNextWeekFromButton() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.showMeals("Semaine")
        let next = app.buttons["planNextWeek"]
        for _ in 0..<5 where !next.isHittable { app.swipeUp() }
        // Pas de débordement horizontal de la semaine.
        XCTAssertLessThanOrEqual(next.frame.maxX, app.windows.firstMatch.frame.maxX)
        next.tap()
        let following = app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Suite du planning'")).firstMatch
        XCTAssertTrue(following.waitForExistence(timeout: 3))
        XCTAssertTrue(following.isSelected)
        app.buttons["startGeneration"].tap()
        // Semaine simulée au-dessus du plafond : montrée avec son alerte.
        assertUpcomingWeekShownWithBudgetAlert(app)
        XCTAssertFalse(app.buttons["planNextWeek"].exists)
    }

    /// Spec 014 : un repas sauvegardé se retrouve dans Recettes et se replace dans la semaine suivante.
    func testSaveRecipeAndPlanItNextWeek() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        let day = app.buttons["journal-day-0"]
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        day.tap()
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        meal.tap()
        XCTAssertTrue(app.buttons["cookingMode"].waitForExistence(timeout: 15))
        let save = app.buttons["saveRecipe"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        save.tap()
        XCTAssertTrue(app.buttons["Retirer des recettes"].waitForExistence(timeout: 3))

        app.tab("Recettes").tap()
        let saved = app.buttons["savedRecipe"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 3))
        saved.tap()
        let queue = app.switches["queueRecipe"]
        XCTAssertTrue(queue.waitForExistence(timeout: 3))
        queue.switches.firstMatch.tap()
        XCTAssertEqual(queue.value as? String, "1")

        app.tab("Repas").tap()
        // Retour du détail du repas à la semaine.
        app.back()
        app.showMeals("Semaine")
        let next = app.buttons["planNextWeek"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        for _ in 0..<5 where !next.isHittable { app.swipeUp() }
        next.tap()
        let pick = app.buttons["pickRecipe"].firstMatch
        for _ in 0..<5 where !(pick.exists && pick.isHittable) { app.swipeUp() }
        XCTAssertTrue(pick.isSelected)
        revealUp(app.buttons["startGeneration"], in: app)
        app.buttons["startGeneration"].tap()
        // Recette replacée : semaine suivante au-dessus du plafond, montrée avec son alerte.
        assertUpcomingWeekShownWithBudgetAlert(app)
    }

    /// Pesée depuis le profil, courbe et historique un écran plus loin.
    func testWeighInFromProfile() {
        let app = launch()
        onboard(app)
        app.tab("Profil").tap()
        XCTAssertTrue(app.staticTexts["targetKcal"].waitForExistence(timeout: 5))
        app.buttons["editProfile"].firstMatch.tap()
        let input = app.textFields["weightInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("79,5")
        app.buttons["saveWeight"].tap()
        XCTAssertTrue(app.buttons["recalcTargets"].waitForExistence(timeout: 3))
        app.buttons["Plus tard"].tap()
        app.buttons["weightHistory"].tap()
        let entry = app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS '79,5 kg'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 3))
    }

    /// Pesée oubliée (FR-016b) : hier choisi dans le calendrier, sans recalcul, puis retour à aujourd'hui.
    func testWeighInForAPastDay() {
        let app = launch()
        onboard(app)
        app.tab("Profil").tap()
        XCTAssertTrue(app.staticTexts["targetKcal"].waitForExistence(timeout: 5))
        app.buttons["editProfile"].firstMatch.tap()
        XCTAssertTrue(app.textFields["Poids du jour (kg)"].waitForExistence(timeout: 5))
        let picker = app.datePickers["weightDate"]
        XCTAssertTrue(picker.exists)
        picker.buttons.firstMatch.tap()
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: .now) ?? .now
        if !calendar.isDate(yesterday, equalTo: .now, toGranularity: .month) {
            app.buttons["DatePicker.PreviousMonth"].firstMatch.tap()
        }
        let label = yesterday.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR")).weekday(.wide).day().month(.wide))
        let cell = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 3), label)
        cell.tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        let input = app.textFields["Poids (kg)"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        input.tap()
        input.typeText("81,3")
        Self.saveScreenshot(app, name: "weight-past-day")
        app.buttons["saveWeight"].tap()
        XCTAssertTrue(app.textFields["Poids du jour (kg)"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["recalcTargets"].exists)
        app.buttons["weightHistory"].tap()
        let entry = app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS '81,3 kg'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 3))
        Self.saveScreenshot(app, name: "weight-history")
    }

    /// Spec 004 : le planning courant se supprime depuis le menu, après confirmation.
    func testDeleteCurrentPlan() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        let generate = app.buttons["generateWeek"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        generate.tap()
        let start = app.buttons["startGeneration"]
        XCTAssertTrue(start.waitForExistence(timeout: 3))
        start.tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.showMeals("Semaine")
        app.buttons["weekMenu"].tap()
        app.buttons["deletePlan"].tap()
        let confirm = app.buttons["Supprimer le planning"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.buttons["generateWeek"].waitForExistence(timeout: 5))
    }

    /// Spec 003 : suggestion d'équipement ajoutée puis supprimée, budget au montant rapide.
    func testEquipmentSuggestionAndBudgetPreset() {
        let app = launch()
        onboard(app)
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        app.buttons["preferencesSettings"].tap()

        let preset = app.buttons["budgetPreset-80"]
        reveal(preset, in: app)
        preset.tap()
        XCTAssertEqual(app.textFields["weeklyBudget"].value as? String, "80")

        let suggestion = app.buttons["suggestion-Airfryer"]
        reveal(suggestion, in: app)
        suggestion.tap()
        let remove = app.buttons["Supprimer Airfryer"]
        XCTAssertTrue(remove.waitForExistence(timeout: 3))
        remove.tap()
        XCTAssertFalse(app.buttons["Supprimer Airfryer"].exists)
        XCTAssertTrue(app.buttons["suggestion-Airfryer"].exists)
    }

    /// Spec 015 : jeûne intermittent 12:00-19:30, repas de la semaine générée recalés dans la fenêtre.
    func testIntermittentFastingKeepsMealsInWindow() {
        let app = launch()
        onboard(app)
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        app.buttons["preferencesSettings"].tap()
        let toggle = app.switches["fastingToggle"]
        reveal(toggle, in: app)
        toggle.switches.firstMatch.tap()
        // Note de la fenêtre sous la section : amenée à l'écran seulement si besoin (un balayage fixe la faisait
        // sortir par le haut selon la position du réglage).
        let note = app.staticTexts.containing(NSPredicate(format: "label CONTAINS '16 h 30 de jeûne'")).firstMatch
        reveal(note, in: app)
        XCTAssertTrue(note.waitForExistence(timeout: 3))

        app.tab("Repas").tap()
        let generate = app.buttons["generateWeek"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        generate.tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS '12:00'")).firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS '08:00'")).firstMatch.exists)
    }

    /// Spec 016 : chaque rappel se règle dans Réglages → Notifications.
    func testNotificationSettings() {
        let app = launch()
        onboard(app)
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        app.buttons["notificationSettings"].tap()
        let meals = app.switches["mealReminders"]
        XCTAssertTrue(meals.waitForExistence(timeout: 3))
        if (meals.value as? String) != "1" { meals.switches.firstMatch.tap() }
        XCTAssertTrue(app.buttons["Moment"].exists || app.staticTexts["Moment"].exists)
        meals.switches.firstMatch.tap()
        XCTAssertFalse(app.buttons["Moment"].exists || app.staticTexts["Moment"].exists)
        meals.switches.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Rappel de pesée"].exists)
    }
}

extension XCUIApplication {
    /// Onglet : barre du bas sur iPhone, barre latérale sans `TabBar` sur grand écran (iPhone Duo).
    func tab(_ label: String) -> XCUIElement {
        let bar = tabBars.buttons[label]
        return bar.exists ? bar : buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// Repas du jour ou de la page affichée, par son nom : ouvre la recette (le rond à cocher porte aussi le nom).
    func meal(_ name: String) -> XCUIElement {
        buttons.matching(NSPredicate(format: "identifier == 'openMeal' AND label CONTAINS %@", name)).firstMatch
    }

    /// Vue de l'onglet Repas : « Jour » ou « Semaine ».
    func showMeals(_ mode: String) {
        let segment = segmentedControls["mealsMode"].buttons[mode]
        XCTAssertTrue(segment.waitForExistence(timeout: 5), mode)
        segment.tap()
    }

    /// Retour : barre de navigation sur iPhone, colonne latérale sur grand écran.
    func back() {
        let bar = navigationBars.buttons.firstMatch
        (bar.exists ? bar : buttons["BackButton"]).tap()
    }
}
