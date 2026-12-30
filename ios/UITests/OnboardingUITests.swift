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

    /// Premier lancement déjà passé (homme 30 ans, 180 cm, 80 kg, sèche) : l'app s'ouvre sur l'onglet Repas.
    func launchReady(_ extra: [String] = []) -> XCUIApplication {
        let app = launch(["-uitest-profile"] + extra)
        XCTAssertTrue(app.buttons["openProfile"].firstMatch.appears(within: 10))
        return app
    }

    /// US1 : avertissement → une question par page → cible 1819 kcal (homme 30 ans, 180 cm, 80 kg, sèche ; défauts
    /// spec 002 : bureau, 3 séances de 60 min modérées), puis onglet Suivi.
    func testOnboardingShowsReferenceTargets() {
        let app = launch()
        app.onboard(leave: false)
        let target = app.any("targetKcal")
        let counted = NSPredicate { _, _ in (target.value as? String ?? "").filter(\.isNumber).hasPrefix("1819") }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: counted, object: nil)], timeout: 5), .completed,
            "Cible affichée : \(target.value ?? "")"
        )
        Self.saveScreenshot(app, name: "target-reveal")
        // Calcul et sources ouverts depuis la première cible, comme annoncé dans les notes de revue.
        app.reveal(app.buttons["targetSources"])
        app.buttons["targetSources"].tap()
        XCTAssertTrue(app.staticTexts["Métabolisme de base"].firstMatch.appears(within: 5))
        Self.saveScreenshot(app, name: "target-sources")
        app.reveal(app.buttons["calculationSources"])
        app.buttons["calculationSources"].tap()
        let wishnofsky = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Wishnofsky'")).firstMatch
        app.reveal(wishnofsky)
        XCTAssertTrue(wishnofsky.exists)
        Self.saveScreenshot(app, name: "target-sources-links")
        app.buttons["closeTargetSources"].tap()
        XCTAssertTrue(app.buttons["closeTargetSources"].waitForNonExistence(timeout: 5))
        // Première semaine proposée dans la foulée : feuille « Planifier » ouverte sur l'onglet Repas.
        app.reveal(app.buttons["composeFirstWeek"])
        app.buttons["composeFirstWeek"].tap()
        XCTAssertTrue(app.buttons["startGeneration"].appears(within: 5))
    }

    /// Maintien : cible égale à la dépense (2273 kcal, même profil), objectif repris dans le Suivi.
    func testMaintainTargetsMatchExpenditure() {
        let app = launch()
        app.onboard(goal: "maintain", leave: false)
        let target = app.any("targetKcal")
        let counted = NSPredicate { _, _ in (target.value as? String ?? "").filter(\.isNumber).hasPrefix("2273") }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: counted, object: nil)], timeout: 5), .completed,
            "Cible affichée : \(target.value ?? "")"
        )
        app.reveal(app.buttons["seeTracking"])
        app.buttons["seeTracking"].tap()
        XCTAssertTrue(app.staticTexts["Maintien"].firstMatch.appears(within: 5))
        Self.saveScreenshot(app, name: "maintain-tracking")
    }

    /// US1 : taille hors bornes refusée ; retour à la question précédente sans perdre la saisie.
    func testOutOfRangeHeightIsRejected() {
        let app = launch()
        app.buttons["acceptDisclaimer"].tap()
        XCTAssertTrue(app.buttons["goal-cut"].appears(within: 5))
        app.nextStep(then: app.textFields["height"])
        app.fillBody(height: "30")
        let next = app.buttons["profileNext"]
        app.reveal(next)
        XCTAssertTrue(app.any("validationError").appears(within: 3))
        XCTAssertFalse(next.isEnabled)
        app.fillBody(weight: nil)
        XCTAssertTrue(app.any("validationError").vanishes(within: 3))
        app.buttons["onboardingBack"].tap()
        XCTAssertTrue(app.buttons["goal-cut"].appears(within: 5))
        app.nextStep(then: app.textFields["height"])
        XCTAssertEqual(app.textFields["height"].value as? String, "180")
    }

    /// Sans accès à l'IA dans le build : génération indisponible, jamais de clé à saisir ni de clé mentionnée (spec 009).
    func testWithoutKeyShowsServiceUnavailable() {
        let app = launchReady(["-uitest-no-key"])
        app.tab("Repas").tap()
        XCTAssertTrue(app.any("aiUnavailable").appears(within: 5))
        XCTAssertFalse(app.buttons["generateWeek"].exists)
    }

    /// US2 + US5 : génération simulée → 7 jours, liste de courses remplie.
    func testGenerateWeekThenShoppingList() {
        let app = launchReady()
        app.generateFirstWeek()
        app.tab("Courses").tap()
        XCTAssertTrue(app.descendants(matching: .any)["weekCost"].appears(within: 5))
        // Stock en bouton sous le budget, plus de carte ni d'icône en haut (spec 027, FR-2725).
        XCTAssertTrue(app.buttons["manageStock"].exists)
        Self.saveScreenshot(app, name: "shopping-top")
        // Spec 018 : article coché (déjà chez soi) retiré du reste à acheter.
        let remaining = app.descendants(matching: .any)["remainingCost"]
        XCTAssertTrue(remaining.appears(within: 5))
        let before = remaining.label
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'shopping-'")).firstMatch
        app.reveal(item)
        item.tap()
        let changed = NSPredicate { _, _ in remaining.label != before }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 3), .completed)
        Self.saveScreenshot(app, name: "shopping-remaining")
        // Comptoir du bas plein : le toucher ne coche pas l'article caché derrière.
        let counted = remaining.label
        remaining.tap()
        XCTAssertFalse(app.any("shoppingTipText").appears(within: 1))
        XCTAssertEqual(remaining.label, counted)
        // Spec 019 : tout coché → valider les courses, liste figée, rouvrable.
        var guardCount = 0
        while !app.buttons["validateShopping"].exists && guardCount < 40 {
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'shopping-'")).allElementsBoundByIndex
                .first { !$0.isSelected && $0.isHittable && $0.frame.midY < remaining.frame.minY - 20 }
            if let row { row.tap() } else { app.swipeUp() }
            guardCount += 1
        }
        Self.saveScreenshot(app, name: "shopping-loop-end")
        let validate = app.buttons["validateShopping"]
        XCTAssertTrue(validate.appears(within: 3))
        app.reveal(validate)
        Self.saveScreenshot(app, name: "shopping-validate")
        validate.tap()
        let reopen = app.buttons["reopenShopping"]
        XCTAssertTrue(reopen.appears(within: 5))
        Self.saveScreenshot(app, name: "shopping-validated")
        // Rouvrir demande confirmation, les coches restent.
        reopen.tap()
        XCTAssertTrue(app.buttons["confirmReopen"].appears(within: 3))
        app.buttons["confirmReopen"].tap()
        XCTAssertTrue(app.buttons["validateShopping"].appears(within: 5))
    }

    /// Étapes de recette : glisser vers la gauche passe à l'étape suivante, vers la droite revient.
    func testRecipeStepsSwipe() {
        let app = launchReady()
        app.generateFirstWeek()
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.appears(within: 5))
        meal.tap()
        let cooking = app.buttons["cookingMode"]
        app.reveal(cooking)
        XCTAssertTrue(cooking.appears(within: 15))
        Self.saveScreenshot(app, name: "meal-detail")
        app.buttons["recipeTab-steps"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["recipeSteps"].appears(within: 3))
        Self.saveScreenshot(app, name: "meal-steps")
        app.buttons["recipeTab-nutrition"].tap()
        Self.saveScreenshot(app, name: "meal-nutrition")
        app.buttons["recipeTab-ingredients"].tap()
        cooking.tap()
        let card = app.descendants(matching: .any)["currentStep"]
        XCTAssertTrue(card.appears(within: 5))
        XCTAssertTrue(app.containing("Étape 1 sur 4").appears(within: 2))
        Self.saveScreenshot(app, name: "cooking-mode")
        card.swipeLeft()
        XCTAssertTrue(app.containing("Étape 2 sur 4").appears(within: 2))
        app.descendants(matching: .any)["currentStep"].swipeRight()
        XCTAssertTrue(app.containing("Étape 1 sur 4").appears(within: 2))
    }

    /// Spec 017 : écran d'achat en trois niveaux, un seul « Code promo App Store », aucun code
    /// d'invitation ; conditions et confidentialité en pied.
    func testPaywallSingleCodeEntry() {
        let app = launchReady()
        app.openSettings("subscriptionSettings")
        app.buttons["openPaywall"].tap()
        XCTAssertTrue(app.buttons["closePaywall"].appears(within: 5))
        Thread.sleep(forTimeInterval: 2)
        Self.saveScreenshot(app, name: "paywall-top")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 0.6)
        Self.saveScreenshot(app, name: "paywall-bottom")
        app.reveal(app.buttons["paywallCode"])
        XCTAssertTrue(app.buttons["paywallCode"].appears(within: 3))
        XCTAssertTrue(app.buttons["restorePurchases"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["paywallLegal"].exists)
        XCTAssertFalse(app.buttons["inviteFromPaywall"].exists)
    }

    /// Spec 007 : valeurs d'un complément selon sa nature (whey à macros, créatine en dose).
    func testSupplementProteinPerServing() {
        let app = launchReady()
        app.openPreferences("prefHealth")
        let add = app.buttons["addSupplement"]
        app.reveal(add)
        add.tap()
        let whey = app.buttons["suggestion-Whey"]
        XCTAssertTrue(whey.appears(within: 3))
        whey.tap()
        // Valeurs demandées dans la foulée de l'ajout.
        XCTAssertTrue(app.textFields["servingSize"].appears(within: 5))
        for (field, value) in [
            ("servingSize", "30"), ("kcalPerServing", "118"), ("proteinPerServing", "24"), ("carbsPerServing", "2"), ("fatPerServing", "2"),
        ] {
            let element = app.textFields[field]
            app.reveal(element)
            element.tap()
            element.typeText(value)
        }
        app.buttons["keyboardDone"].tap()
        app.buttons["Fermer"].firstMatch.tap()
        let summary = app.buttons["item-Whey"]
        XCTAssertTrue(summary.appears(within: 3))
        // Espaces insécables entre nombre et unité (français) : comparées comme des espaces.
        let plain = summary.label.replacingOccurrences(of: "\u{00A0}", with: " ")
        XCTAssertTrue(plain.contains("Dose de 30 g · 118 kcal · P 24 g · G 2 g · L 2 g"), summary.label)

        // Créatine : dose simple, pas de protéines par dose.
        app.reveal(add)
        add.tap()
        let creatine = app.buttons["suggestion-Créatine"]
        XCTAssertTrue(creatine.appears(within: 3))
        creatine.tap()
        let dose = app.textFields["doseAmount"]
        XCTAssertTrue(dose.appears(within: 5))
        XCTAssertFalse(app.textFields["proteinPerServing"].exists)
        dose.tap()
        dose.typeText("5")
        app.buttons["keyboardDone"].tap()
        app.buttons["Fermer"].firstMatch.tap()
        let creatineItem = app.buttons["item-Créatine"]
        XCTAssertTrue(creatineItem.appears(within: 3))
        XCTAssertTrue(creatineItem.label.contains("5 g par prise, 1 fois par jour"), creatineItem.label)
    }

    /// Semaine générée avec une alerte de budget (courses simulées au-dessus du plafond) : affichée à la fin de la
    /// génération avec son avertissement (spec 027, FR-2703b), la semaine en cours juste avant, inchangée.
    func assertUpcomingWeekShownWithBudgetAlert(_ app: XCUIApplication) {
        let status = app.staticTexts["weekStatus"]
        XCTAssertTrue(app.staticTexts["Semaine à venir"].appears(within: 15))
        XCTAssertEqual(status.label, "Semaine à venir")
        XCTAssertFalse(app.buttons["journal-day-0"].exists)
        let alerts = app.buttons["openAlerts"]
        XCTAssertTrue(alerts.appears(within: 3))
        XCTAssertTrue(alerts.label.contains("Courses estimées"), alerts.label)
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(app.staticTexts["Semaine en cours"].appears(within: 3))
        // Aller-retour par les flèches du sélecteur ; fin sur la semaine en cours.
        let next = app.buttons["nextWeek"]
        XCTAssertTrue(next.appears(within: 5) && next.isEnabled)
        next.tap()
        XCTAssertTrue(app.staticTexts["Semaine à venir"].appears(within: 3))
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(app.staticTexts["Semaine en cours"].appears(within: 3))
    }

    /// Spec 006 : une semaine à venir se planifie sans remplacer celle en cours.
    func testPlanUpcomingWeek() {
        let app = launchReady()
        app.generateFirstWeek()
        app.openWeekMenu("newWeek")
        let tomorrow = app.buttons["Demain"].firstMatch
        XCTAssertTrue(tomorrow.appears(within: 3))
        tomorrow.tap()
        app.buttons["startGeneration"].tap()
        // Semaine simulée au-dessus du plafond : montrée avec son alerte.
        assertUpcomingWeekShownWithBudgetAlert(app)
    }

    /// La semaine suivante se planifie depuis le bouton sous le planning, sans toucher à la semaine en cours.
    func testPlanNextWeekFromButton() {
        let app = launchReady()
        app.generateFirstWeek()
        let next = app.buttons["planNextWeek"]
        app.reveal(next)
        // Pas de débordement horizontal de la semaine.
        XCTAssertLessThanOrEqual(next.frame.maxX, app.windows.firstMatch.frame.maxX)
        next.tap()
        let following = app.buttons["Suite du planning"].firstMatch
        XCTAssertTrue(following.appears(within: 3))
        XCTAssertTrue(following.isSelected)
        app.buttons["startGeneration"].tap()
        // Semaine simulée au-dessus du plafond : montrée avec son alerte.
        assertUpcomingWeekShownWithBudgetAlert(app)
        XCTAssertFalse(app.buttons["planNextWeek"].exists)
    }

    /// Spec 014 : un repas sauvegardé se retrouve dans Recettes et se replace dans la semaine suivante.
    func testSaveRecipeAndPlanItNextWeek() {
        let app = launchReady()
        app.generateFirstWeek()
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.appears(within: 5))
        meal.tap()
        XCTAssertTrue(app.buttons["cookingMode"].appears(within: 15))
        let save = app.buttons["saveRecipe"]
        XCTAssertTrue(save.appears(within: 3))
        save.tap()
        XCTAssertTrue(app.buttons["Retirer des recettes"].appears(within: 3))

        app.tab("Recettes").tap()
        let saved = app.buttons["savedRecipe"].firstMatch
        XCTAssertTrue(saved.appears(within: 3))
        saved.tap()
        app.flip("queueRecipe")
        XCTAssertEqual(app.switches["queueRecipe"].value as? String, "1")

        app.tab("Repas").tap()
        // Onglet resté sur la fiche du repas : retour à la semaine.
        app.back()
        let next = app.buttons["planNextWeek"]
        app.reveal(next)
        next.tap()
        let pick = app.buttons["pickRecipe"].firstMatch
        app.reveal(pick)
        XCTAssertTrue(pick.isSelected)
        app.buttons["startGeneration"].tap()
        // Recette replacée : semaine suivante au-dessus du plafond, montrée avec son alerte.
        assertUpcomingWeekShownWithBudgetAlert(app)
    }

    /// Onglet Suivi (FR-018g) : pesée par « Me peser », recalcul remis à plus tard, historique ; bilan de la semaine
    /// une fois un planning créé.
    func testWeighInFromTracking() {
        let app = launchReady()
        app.tab("Suivi").tap()
        app.buttons["weighIn"].tap()
        let input = app.textFields["weightInput"]
        XCTAssertTrue(input.appears(within: 5))
        input.tap()
        input.typeText("79,5")
        app.buttons["saveWeight"].tap()
        // Cible de demain face à celle d'aujourd'hui, dans la même feuille ; refusée, elle n'est plus proposée.
        XCTAssertTrue(app.buttons["recalcTargets"].appears(within: 5))
        Self.saveScreenshot(app, name: "recalc-sheet")
        app.buttons["Plus tard"].firstMatch.tap()
        XCTAssertTrue(app.buttons["weighIn"].appears(within: 5))
        XCTAssertFalse(app.buttons["recalcTargetsCard"].exists)
        let history = app.buttons["weightHistory"]
        app.reveal(history)
        history.tap()
        XCTAssertTrue(app.containing("79,5 kg").appears(within: 3))
        app.back()
        XCTAssertFalse(app.buttons["weekReview"].exists)
        app.generateFirstWeek()
        app.tab("Suivi").tap()
        Self.saveScreenshot(app, name: "tracking")
        let review = app.buttons["weekReview"]
        app.reveal(review)
        Self.saveScreenshot(app, name: "tracking-bottom")
        review.tap()
        XCTAssertTrue(app.navigationBars["Bilan"].appears(within: 3))
    }

    /// Pesée oubliée (FR-016b) : hier choisi dans le calendrier, sans recalcul.
    func testWeighInForAPastDay() {
        let app = launchReady()
        app.tab("Suivi").tap()
        app.buttons["weighIn"].tap()
        let day = app.buttons["weightDay"]
        XCTAssertTrue(day.appears(within: 5))
        XCTAssertTrue(day.label.contains("Aujourd'hui"), day.label)
        day.tap()
        XCTAssertTrue(app.any("monthCalendar").appears(within: 3))
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: .now) ?? .now
        if !calendar.isDate(yesterday, equalTo: .now, toGranularity: .month) { app.buttons["previousMonth"].tap() }
        let parts = calendar.dateComponents([.year, .month, .day], from: yesterday)
        let key = (parts.year ?? 0) * 10000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
        let cell = app.buttons["month-\(key)"]
        XCTAssertTrue(cell.appears(within: 3), "\(key)")
        cell.tap()
        XCTAssertTrue(cell.isSelected)
        Self.saveScreenshot(app, name: "weight-day-picker")
        app.buttons["confirmWeightDay"].tap()
        let input = app.textFields["weightInput"]
        XCTAssertTrue(input.appears(within: 3))
        XCTAssertFalse(day.label.contains("Aujourd'hui"), day.label)
        input.tap()
        input.typeText("81,3")
        Self.saveScreenshot(app, name: "weight-past-day")
        app.buttons["saveWeight"].tap()
        // Le profil garde le poids d'aujourd'hui : feuille refermée, pas de recalcul.
        XCTAssertTrue(input.vanishes(within: 5))
        XCTAssertFalse(app.buttons["recalcTargets"].exists)
        let history = app.buttons["weightHistory"]
        app.reveal(history)
        history.tap()
        let entry = app.containing("81,3 kg")
        app.reveal(entry)
        XCTAssertTrue(entry.appears(within: 3))
        Self.saveScreenshot(app, name: "weight-history")
    }

    /// Spec 004 : le planning courant se supprime depuis le menu, après confirmation.
    func testDeleteCurrentPlan() {
        let app = launchReady()
        app.generateFirstWeek()
        app.openWeekMenu("deletePlan")
        let confirm = app.buttons["confirmDeletePlan"]
        XCTAssertTrue(confirm.appears(within: 3))
        confirm.tap()
        XCTAssertTrue(app.buttons["generateWeek"].appears(within: 5))
    }

    /// Spec 003 : équipement coché puis décoché, budget au montant rapide.
    func testEquipmentSuggestionAndBudgetPreset() {
        let app = launchReady()
        app.openPreferences("prefBudget")
        let preset = app.buttons["budgetPreset-80"]
        app.reveal(preset)
        preset.tap()
        XCTAssertEqual(app.textFields["weeklyBudget"].value as? String, "80")
        app.back()

        let kitchen = app.buttons["prefKitchen"]
        XCTAssertTrue(kitchen.appears(within: 3))
        app.reveal(kitchen)
        kitchen.tap()
        let airfryer = app.buttons["equipment-Airfryer"]
        app.reveal(airfryer)
        XCTAssertFalse(airfryer.isSelected)
        airfryer.tap()
        XCTAssertTrue(airfryer.isSelected)
        airfryer.tap()
        XCTAssertFalse(airfryer.isSelected)
    }

    /// Spec 015 : jeûne intermittent 12:00-19:30, repas de la semaine générée recalés dans la fenêtre.
    func testIntermittentFastingKeepsMealsInWindow() {
        let app = launchReady()
        app.openPreferences("prefRhythm")
        app.flip("fastingToggle")
        // Fenêtre dite dans la ligne même.
        XCTAssertTrue(app.containing("16 h 30 de jeûne").appears(within: 3))

        app.generateFirstWeek()
        XCTAssertTrue(app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS '12:00'")).firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS '08:00'")).firstMatch.exists)
    }

    /// Spec 016 : chaque rappel se règle dans Réglages → Notifications.
    func testNotificationSettings() {
        let app = launchReady()
        app.openSettings("notificationSettings")
        let meals = app.switches["mealReminders"]
        XCTAssertTrue(meals.appears(within: 3))
        if (meals.value as? String) != "1" { app.flip("mealReminders") }
        // Avance choisie seulement quand le rappel est actif.
        let lead = app.buttons["mealLead"]
        XCTAssertTrue(lead.appears(within: 3))
        app.flip("mealReminders")
        XCTAssertTrue(lead.vanishes(within: 3))
        app.flip("mealReminders")
        XCTAssertTrue(lead.appears(within: 3))
        lead.tap()
        app.buttons["lead-30"].tap()
        // Espace insécable entre nombre et unité.
        XCTAssertTrue(app.containing("30\u{00A0}min avant").appears(within: 3))
    }
}
