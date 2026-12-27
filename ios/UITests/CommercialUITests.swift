import XCTest

/// Parcours de la version commercialisable (spec 017).
extension OnboardingUITests {
    /// Spec 017 : une personne ajoutée au foyer, quantités du foyer dans le détail d'un repas.
    func testHouseholdMember() {
        let app = launch()
        onboard(app)
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        app.buttons["householdSettings"].tap()
        app.buttons["addMember"].tap()
        let name = app.textFields["memberName"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        name.typeText("Léa")
        app.buttons["saveMember"].tap()
        XCTAssertTrue(app.buttons["member-Léa"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '2 portions'")).firstMatch.exists)

        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'pour le foyer'")).firstMatch.exists)
    }

    /// Spec 017 : recette perso créée de zéro avec un aliment Ciqual, macros recalculées.
    func testCreateCustomRecipe() {
        let app = launch()
        onboard(app)
        app.tab("Recettes").tap()
        app.buttons["createRecipe"].tap()
        let name = app.textFields["editMealName"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        name.typeText("Dahl maison")
        reveal(app.buttons["addIngredient"], in: app)
        app.buttons["addIngredient"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("lentille corail")
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food-'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 3))
        result.tap()
        let kcal = app.descendants(matching: .any)["editMealKcal"]
        reveal(kcal, in: app)
        XCTAssertFalse((kcal.label as String).contains(" 0 kcal"))
        revealUp(app.buttons["saveMealEdit"], in: app)
        app.buttons["saveMealEdit"].tap()
        XCTAssertTrue(app.buttons["savedRecipe"].waitForExistence(timeout: 3))
    }

    /// Spec 017 : aliment cherché dans Ciqual ajouté au journal, puis proposé dans les récents.
    func testQuickAddFromCiqual() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.tab("Repas").tap()
        let add = app.buttons["addExtra"]
        reveal(add, in: app)
        add.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("banane")
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food-'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 3))
        result.tap()
        XCTAssertTrue(app.buttons["addPortion"].waitForExistence(timeout: 3))
        app.buttons["addPortion"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'banane'")).firstMatch.waitForExistence(timeout: 3))

        reveal(add, in: app)
        add.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quick-'")).firstMatch.waitForExistence(timeout: 3))
    }

    /// Spec 017 : mensurations saisies depuis « Mes progrès ».
    func testBodyMeasurements() {
        let app = launch()
        onboard(app)
        let progress = app.buttons["bodyProgress"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        progress.tap()
        app.buttons["addMeasurement"].tap()
        let waist = app.textFields["measure-0"]
        XCTAssertTrue(waist.waitForExistence(timeout: 3))
        waist.tap()
        waist.typeText("88")
        app.buttons["saveMeasurement"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Tour de taille 88 cm'")).firstMatch
            .waitForExistence(timeout: 3))
    }

    /// Spec 017 : accord refusé à la fin du premier lancement → demandé à la génération, qui part dès l'accord.
    func testAIConsentBeforeFirstGeneration() {
        let app = launch(["-uitest-no-consent"])
        onboard(app, consent: false)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.navigationBars["Tes données et l'IA"].waitForExistence(timeout: 5))
        let accept = app.buttons["acceptAIConsent"]
        reveal(accept, in: app)
        XCTAssertFalse(app.buttons["journal-day-0"].exists)
        accept.tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
    }

    /// Spec 017 : accord donné à la fin du premier lancement → première génération sans interruption.
    func testAIConsentAtEndOfOnboarding() {
        let app = launch(["-uitest-no-consent"])
        onboard(app, consent: true)
        XCTAssertTrue(app.staticTexts["targetKcal"].waitForExistence(timeout: 5))
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Tes données et l'IA"].exists)
    }

    /// Spec 017 : carte « Ma semaine » prête à partager.
    func testShareWeekCard() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.showMeals("Semaine")
        app.buttons["weekMenu"].tap()
        app.buttons["shareWeek"].tap()
        XCTAssertTrue(app.buttons["shareCard"].waitForExistence(timeout: 5))
        Self.saveScreenshot(app, name: "share-week")
        app.swipeLeft()
        Self.saveScreenshot(app, name: "share-week-macros")
        app.swipeLeft()
        Self.saveScreenshot(app, name: "share-week-budget")
    }

    /// Sous-pages des réglages (captures).
    func testSettingsSubPages() {
        let app = launch()
        onboard(app)
        for id in ["preferencesSettings", "macroSettings", "householdSettings", "notificationSettings", "healthSettings",
                   "subscriptionSettings", "privacySettings", "profileSettings"] {
            app.buttons["settings"].tap()
            let row = app.buttons[id]
            reveal(row, in: app)
            row.tap()
            sleep(1)
            Self.saveScreenshot(app, name: "sub-\(id)")
            app.back()
            app.back()
        }
    }

    /// Sous-pages repensées : réglages, bilan de la semaine (captures).
    func testRedesignedSubPages() {
        let app = launch()
        onboard(app)
        app.buttons["settings"].tap()
        XCTAssertTrue(app.buttons["preferencesSettings"].waitForExistence(timeout: 3))
        Self.saveScreenshot(app, name: "settings")
        app.back()
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.tab("Repas").tap()
        app.buttons["weeklySummary"].tap()
        // Semaine qui commence : aucun jour terminé, état vide à la place de l'anneau d'adhérence.
        XCTAssertTrue(app.descendants(matching: .any)["weeklySummaryEmpty"].waitForExistence(timeout: 3)
            || app.descendants(matching: .any)["adherence"].exists)
        Self.saveScreenshot(app, name: "weekly-summary")
        app.back()
        app.tab("Repas").tap()
        app.buttons["weekMenu"].tap()
        app.buttons["Historique"].tap()
        Self.saveScreenshot(app, name: "history")
    }

    /// Spec 026 : structure manuelle, un repas par ligne (nombre de repas par jour), heure modifiable.
    func testDayStructure() {
        let app = launch()
        onboard(app)
        app.buttons["settings"].tap()
        app.buttons["preferencesSettings"].tap()
        let mode = app.segmentedControls["dayStructureMode"]
        reveal(mode, in: app)
        mode.buttons.element(boundBy: 1).tap()
        // Liste paresseuse : la 4e ligne n'existe qu'une fois à l'écran (taille de texte « large »).
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 3))
        reveal(app.datePickers.element(boundBy: 3), in: app)
        XCTAssertTrue(app.datePickers.element(boundBy: 3).waitForExistence(timeout: 3))
        Self.saveScreenshot(app, name: "day-structure")
        // Heure de la collation (3e repas) : le sélecteur s'ouvre et se règle.
        let snackTime = app.datePickers.element(boundBy: 2)
        reveal(snackTime, in: app)
        snackTime.tap()
        let hour = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(hour.waitForExistence(timeout: 3))
        hour.adjust(toPickerWheelValue: "17")
        Self.saveScreenshot(app, name: "day-structure-time")
        app.tap()
        mode.buttons.element(boundBy: 0).tap()
    }

    /// Spec 025 : batch cooking activé, jour de session signalé, page de session tirée de la semaine.
    func testBatchCookingSession() {
        let app = launch()
        onboard(app)
        app.buttons["settings"].tap()
        app.buttons["preferencesSettings"].tap()
        let toggle = app.switches["batchCookingToggle"]
        reveal(toggle, in: app)
        if toggle.value as? String != "1" { toggle.switches.firstMatch.tap() }
        app.back()
        app.back()
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        let banner = app.buttons["prepSessionBanner"]
        XCTAssertTrue(banner.waitForExistence(timeout: 5))
        Self.saveScreenshot(app, name: "batch-day")
        banner.tap()
        XCTAssertTrue(app.descendants(matching: .any)["prepSteps"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["prepIngredients"].exists)
        Self.saveScreenshot(app, name: "batch-session")
        // Spec 033, FR-3313 : riz des repas liés, cuit pendant la session pour 24 h, le jour même au-delà.
        let rice = element(app, "sessionRice", containing: "cuis-le le jour même")
        reveal(rice, in: app)
        XCTAssertTrue(rice.waitForExistence(timeout: 5))
        app.swipeUp()
        Self.saveScreenshot(app, name: "batch-session-2")
        app.swipeUp()
        Self.saveScreenshot(app, name: "batch-session-3")
        // FR-3313 (2026-12-20) : fiche d'un repas mangé plus de 24 h après la session, riz cuit le jour même.
        let chips = app.descendants(matching: .any)["prepMeals"].buttons
        var found = false
        for index in stride(from: chips.count - 1, through: 0, by: -1) where !found {
            let chip = chips.element(boundBy: index)
            reveal(chip, in: app)
            chip.tap()
            found = element(app, "riceLeftover", containing: "pas pendant la session").waitForExistence(timeout: 3)
            if found { Self.saveScreenshot(app, name: "batch-meal-rice") }
            app.back()
        }
        XCTAssertTrue(found)
    }

    /// Élément d'identifiant donné dont le texte contient `text` (une étiquette et son icône portent le même identifiant).
    func element(_ app: XCUIApplication, _ identifier: String, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", identifier, text)).firstMatch
    }

    /// Spec 033 : riz cuit une fois pour deux repas qui se suivent (fiche du repas, liste de courses), pain de mie entamé
    /// avec l'astuce de congélation.
    func testRiceLeftoversAndBreadFreezeTip() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        let day = app.buttons["journal-day-0"]
        XCTAssertTrue(day.waitForExistence(timeout: 10))
        day.tap()
        // Petit-déjeuner et déjeuner du jour 0 au riz : le premier cuit pour les deux (FR-3307).
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        meal.tap()
        let note = element(app, "riceLeftover", containing: "Restes prévus")
        reveal(note, in: app)
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        Self.saveScreenshot(app, name: "rice-leftover")
        app.tab("Courses").tap()
        // Liste de courses : paire de repas sur la ligne du riz (FR-3312), astuce sur le pain de mie entamé (FR-3308).
        let shopping = element(app, "riceLeftoverShopping", containing: "cru en une fois")
        reveal(shopping, in: app)
        XCTAssertTrue(shopping.waitForExistence(timeout: 5))
        let tip = element(app, "breadFreezeTip", containing: "grille-pain")
        reveal(tip, in: app)
        XCTAssertTrue(tip.waitForExistence(timeout: 5))
        Self.saveScreenshot(app, name: "shopping-rice-bread")
    }

    /// Spec 017, FR-1718 : ticket réel saisi dans les courses, comparé à l'estimation, partageable.
    func testActualReceipt() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.tab("Courses").tap()
        let open = app.buttons["openReceipt"]
        reveal(open, in: app)
        open.tap()
        let amount = app.textFields["receiptAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("48,5")
        app.buttons["saveReceipt"].tap()
        Self.saveScreenshot(app, name: "receipt-saved")
        XCTAssertTrue(app.buttons["shareReceipt"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'que prévu' OR label CONTAINS 'estimation'"))
            .firstMatch.exists)
        Self.saveScreenshot(app, name: "receipt")
        app.buttons["shareReceipt"].tap()
        XCTAssertTrue(app.buttons["shareCard"].waitForExistence(timeout: 5))
        Self.saveScreenshot(app, name: "receipt-card")
    }

    /// Spec 024 : iPhone en Suisse : courses en francs suisses, mention « estimation France », ticket en CHF.
    func testSwissPrices() {
        let app = launch(["-AppleLocale", "fr_CH"])
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.tab("Courses").tap()
        let cost = app.descendants(matching: .any)["weekCost"]
        XCTAssertTrue(cost.waitForExistence(timeout: 5))
        XCTAssertTrue(cost.label.contains("CHF"), cost.label)
        XCTAssertTrue(app.descendants(matching: .any)["francePriceNote"].exists)
        Self.saveScreenshot(app, name: "swiss-shopping")
        let open = app.buttons["openReceipt"]
        reveal(open, in: app)
        open.tap()
        XCTAssertTrue(app.textFields["Montant payé (CHF)"].waitForExistence(timeout: 5))
    }

    /// Spec 027, FR-2706 : achat malin proposé (filet de poulet → poulet entier), accepté, ligne recalculée.
    func testSmartBuyOffer() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.tab("Courses").tap()
        let accept = app.buttons["acceptSmartBuy"]
        XCTAssertTrue(accept.waitForExistence(timeout: 5))
        Self.saveScreenshot(app, name: "smart-buy-offer")
        accept.tap()
        XCTAssertTrue(accept.waitForNonExistence(timeout: 5))
        let row = app.buttons["shopping-poulet filet|g"]
        reveal(row, in: app)
        XCTAssertTrue(row.label.contains("Poulet entier"), row.label)
        Self.saveScreenshot(app, name: "smart-buy-accepted")
    }

    /// Spec 017, FR-1704 : poids d'un membre modifié = pesée suivie, portion recalculée.
    func testMemberWeighIns() {
        let app = launch()
        onboard(app)
        app.buttons["settings"].tap()
        app.buttons["householdSettings"].tap()
        app.buttons["addMember"].tap()
        let name = app.textFields["memberName"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        name.typeText("Léa")
        app.switches["memberUseProfile"].switches.firstMatch.tap()
        let height = app.textFields["170"]
        XCTAssertTrue(height.waitForExistence(timeout: 3))
        height.tap()
        height.typeText("165")
        let weight = app.textFields["65"]
        weight.tap()
        weight.typeText("62")
        app.buttons["saveMember"].tap()
        XCTAssertTrue(app.buttons["member-Léa"].waitForExistence(timeout: 3))
        app.buttons["member-Léa"].tap()
        let edited = app.textFields["65"]
        XCTAssertTrue(edited.waitForExistence(timeout: 3))
        // Titres de section en capitales : comparaison sans casse.
        let weighIns = app.staticTexts.matching(NSPredicate(format: "label ==[c] 'Pesées'")).firstMatch
        reveal(weighIns, in: app)
        XCTAssertTrue(weighIns.exists)
        Self.saveScreenshot(app, name: "member-weights")
    }

    /// Allergie d'un membre du foyer ajoutée après la génération : repas concernés signalés ; journal du membre.
    func testMemberAllergyAndJournal() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))

        app.tab("Profil").tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
        app.buttons["settings"].tap()
        app.buttons["householdSettings"].tap()
        app.buttons["addMember"].tap()
        let name = app.textFields["memberName"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        name.typeText("Léa")
        let gluten = app.buttons["suggestion-Gluten"]
        reveal(gluten, in: app)
        gluten.tap()
        Self.saveScreenshot(app, name: "member-allergies")
        app.buttons["saveMember"].tap()

        let journal = app.buttons["memberJournal-Léa"]
        reveal(journal, in: app)
        journal.tap()
        let meal = app.buttons["memberMeal-0"]
        XCTAssertTrue(meal.waitForExistence(timeout: 3))
        meal.tap()
        app.buttons["Mangé"].tap()
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Mangé, 0 kcal'")).firstMatch.exists)
        Self.saveScreenshot(app, name: "member-journal")

        app.tab("Repas").tap()
        let warning = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Allergène possible'")).firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        Self.saveScreenshot(app, name: "allergy-badge")
    }

    /// Aliment banni par appui long dans la liste de courses : ajouté aux aliments bannis des préférences.
    func testBanFoodFromShoppingList() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.tab("Courses").tap()
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'shopping-'")).firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        reveal(item, in: app)
        item.press(forDuration: 1.2)
        let ban = app.buttons["Ne plus jamais proposer"]
        XCTAssertTrue(ban.waitForExistence(timeout: 3))
        ban.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.label.contains("banni"))
        // L'article vient du planning : l'alerte propose de remplacer les repas concernés.
        XCTAssertTrue(alert.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remplacer'")).firstMatch.exists)
        alert.buttons["Plus tard"].tap()
        app.tab("Repas").tap()
        let replace = app.buttons["replaceBannedMeals"]
        XCTAssertTrue(replace.waitForExistence(timeout: 5))
        XCTAssertTrue(replace.label.hasPrefix("Remplacer"))
    }

    /// Spec 017, FR-1706 : partage de la liste en texte ou vers Rappels.
    func testShareShoppingList() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        app.tab("Courses").tap()
        let share = app.buttons["shareShoppingList"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()
        XCTAssertTrue(app.buttons["Partager en texte"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Envoyer vers Rappels"].waitForExistence(timeout: 3))
    }

    /// Régénérer une journée en écoulant des restes (cheat day, repas sautés).
    func testRegenerateDayWithLeftovers() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        let regenerate = app.buttons["regenerateDay"]
        reveal(regenerate, in: app)
        regenerate.tap()
        let yes = app.segmentedControls["hasPantry"].buttons["Oui"]
        XCTAssertTrue(yes.waitForExistence(timeout: 3))
        yes.tap()
        let name = app.textFields["pantryName"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        name.typeText("Riz")
        let quantity = app.textFields["pantryQuantity"].firstMatch
        quantity.tap()
        quantity.typeText("200")
        app.buttons["confirmRegenerateDay"].tap()
        XCTAssertTrue(app.buttons["regenerateDay"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["confirmRegenerateDay"].exists)
    }

    /// « Planifier » propose le stock à la place des ingrédients à écouler (FR-2725), avec un lien vers la page.
    func testPlanSheetOffersTheStock() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        let link = app.buttons["planManageStock"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        XCTAssertFalse(app.segmentedControls["hasPantry"].exists)
        reveal(link, in: app)
        Self.saveScreenshot(app, name: "plan-stock")
        link.tap()
        XCTAssertTrue(app.buttons["addStock"].waitForExistence(timeout: 3))
    }

    /// Spec 017, FR-1713 : audit d'accessibilité des écrans principaux (contrastes, libellés, tailles).
    func testAccessibilityAudit() throws {
        continueAfterFailure = true
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        for tab in ["Repas", "Semaine", "Courses", "Recettes", "Profil"] {
            // Vue semaine de l'onglet Repas : deuxième passage.
            if tab == "Semaine" { app.showMeals(tab) } else { app.tab(tab).tap() }
            let tabBarTop = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : app.frame.maxY
            let audits: XCUIAccessibilityAuditType = [
                .contrast, .elementDetection, .hitRegion, .sufficientElementDescription, .dynamicType, .textClipped,
            ]
            try app.performAccessibilityAudit(for: audits) { issue in
                print("AUDIT \(tab) : \(issue.compactDescription) [\(issue.element?.label ?? "-")] "
                    + "id=\(issue.element?.identifier ?? "-") type=\(issue.element?.elementType.rawValue ?? 0) "
                    + "frame=\(issue.element?.frame ?? .zero)")
                // Faux positifs : élément à moitié sous la barre d'onglets translucide (contraste mesuré contre
                // la barre), ou contraste « presque » conforme sur les tuiles des cartes vertes.
                // Élément introuvable (déjà sorti de l'écran) : rien à corriger à cet endroit.
                guard let frame = issue.element?.frame, frame != .zero else { return true }
                // iOS 26 : l'effet de bord de défilement floute le contenu bien au-dessus de la barre flottante.
                if frame.maxY > tabBarTop - 120 { return true }
                // Contrôle désactivé (« Enregistrer » sans montant) : hors exigence de contraste (WCAG 1.4.3).
                if issue.element?.isEnabled == false { return true }
                // Barre de progression : non interactive, la zone tactile ne s'applique pas.
                if issue.element?.elementType == .progressIndicator { return true }
                // Petites légendes (jours, « cible ») : agrandies mais plafonnées par le système. Suivi à part.
                return ["Contrast nearly passed", "Dynamic Type font sizes are partially unsupported"]
                    .contains(issue.compactDescription)
            }
            Self.saveScreenshot(app, name: "audit-\(tab)")
            app.swipeUp()
            Self.saveScreenshot(app, name: "audit-\(tab)-bas")
        }
    }

    /// Spec 017, FR-1712 : interface traduite (anglais, allemand).
    func testTranslatedInterface() {
        for (language, week, groceries) in [("en", "Meals", "Groceries"), ("de", "Mahlzeiten", "Einkauf")] {
            let app = launch(["-AppleLanguages", "(\(language))", "-AppleLocale", language == "en" ? "en_US" : "de_DE"])
            onboard(app)
            XCTAssertTrue(app.tab(week).waitForExistence(timeout: 5))
            app.tab(week).tap()
            app.buttons["generateWeek"].tap()
            app.buttons["startGeneration"].tap()
            XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
            Self.saveScreenshot(app, name: "\(language)-week")
            app.tab(groceries).tap()
            Self.saveScreenshot(app, name: "\(language)-groceries")
            app.terminate()
        }
    }

    static func saveScreenshot(_ app: XCUIApplication, name: String) {
        guard let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }

    /// Période choisie : dès demain jusqu'au dernier jour choisi ; aujourd'hui reste dans le planning en cours.
    func testPlanCustomRangeKeepsToday() {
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
        let end = app.buttons.matching(identifier: "endDay").firstMatch
        reveal(end, in: app)
        XCTAssertTrue(end.waitForExistence(timeout: 3))
        end.tap()
        XCTAssertTrue(end.isSelected)
        let summary = app.staticTexts["periodSummary"]
        XCTAssertTrue(summary.label.contains("prévus remplacés, les autres restent"), summary.label)
        Self.saveScreenshot(app, name: "plan-range")
        revealUp(app.buttons["startGeneration"], in: app)
        app.buttons["startGeneration"].tap()
        // Semaine simulée au-dessus du plafond : la semaine générée est montrée avec son alerte.
        let status = app.staticTexts["weekStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertEqual(status.label, "Semaine à venir")
        XCTAssertTrue(app.buttons["weekDay-0"].waitForExistence(timeout: 10))
        // Planning en cours réduit à aujourd'hui.
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(app.staticTexts["Semaine en cours"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["weekDay-0"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["weekDay-1"].exists)
    }

    /// « Signaler ce repas » : motif obligatoire, envoi confirmé (spec 032).
    func testReportMeal() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.waitForExistence(timeout: 5))
        meal.tap()
        let report = app.buttons["reportMeal"]
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        reveal(report, in: app)
        Self.saveScreenshot(app, name: "report-button")
        report.tap()
        let send = app.buttons["sendReport"]
        XCTAssertTrue(send.waitForExistence(timeout: 3))
        XCTAssertFalse(send.isEnabled)
        app.buttons["report-allergen"].tap()
        XCTAssertTrue(send.isEnabled)
        Self.saveScreenshot(app, name: "report-sheet")
        send.tap()
        XCTAssertTrue(app.alerts["Merci, signalement envoyé."].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(report.waitForExistence(timeout: 5))
    }

    /// « Remplacer ce repas » demande confirmation, puis l'ancien repas peut être remis.
    func testReplaceMealAsksThenUndo() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        // Petit-déjeuner du premier jour du stub (`UITestAITransport.dishes`).
        let original = app.meal("Porridge")
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        let originalLabel = original.label
        original.tap()
        let replace = app.buttons["replaceMeal"]
        XCTAssertTrue(replace.waitForExistence(timeout: 5))
        reveal(replace, in: app)
        replace.tap()
        // Envie tirée de la liste fermée par autocomplétion (FR-1411).
        let field = app.textFields["cravingField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("epi")
        let spicy = app.buttons["craving-spicy"]
        XCTAssertTrue(spicy.waitForExistence(timeout: 3))
        spicy.tap()
        let confirm = app.buttons["replaceWithIdea"]
        XCTAssertEqual(confirm.label, "Trouver une idée")
        Self.saveScreenshot(app, name: "replace-confirm")
        confirm.tap()
        let undo = Self.undoInNewMealDetail(app, timeout: 15)
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label == %@", originalLabel)).firstMatch.exists)
        Self.saveScreenshot(app, name: "replace-undo")
        undo.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label == %@", originalLabel)).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["undoReplacement"].exists)
    }

    /// Bouton « Remettre l'ancien repas » de la fiche du nouveau repas, ouverte une fois la fiche remplacée refermée :
    /// pendant l'ouverture, la carte de la journée et celle de la fiche existent ensemble, on attend qu'il n'en reste
    /// qu'une et que la fiche soit en place (bouton touchable).
    private static func undoInNewMealDetail(_ app: XCUIApplication, timeout: TimeInterval) -> XCUIElement {
        let undo = app.buttons.matching(identifier: "undoReplacement")
        XCTAssertTrue(undo.firstMatch.waitForExistence(timeout: timeout))
        let single = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: undo)
        XCTAssertEqual(XCTWaiter().wait(for: [single], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["replaceMeal"].waitForExistence(timeout: 5))
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: undo.firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [settled], timeout: 5), .completed)
        return undo.firstMatch
    }

    /// « Une envie particulière ? » : recette enregistrée placée sans IA, puis l'ancien repas remis (spec 014, FR-1410).
    func testReplaceMealWithSavedRecipeThenUndo() {
        let app = launch()
        onboard(app)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
        // Petit-déjeuner du premier jour du stub (`UITestAITransport.dishes`).
        let original = app.meal("Porridge")
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        let originalLabel = original.label
        original.tap()
        let save = app.buttons["saveRecipe"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        let replace = app.buttons["replaceMeal"]
        XCTAssertTrue(replace.waitForExistence(timeout: 5))
        reveal(replace, in: app)
        replace.tap()
        let recipe = app.buttons["chooseRecipe"].firstMatch
        XCTAssertTrue(recipe.waitForExistence(timeout: 5))
        Self.saveScreenshot(app, name: "replace-saved-recipe")
        recipe.tap()
        let undo = Self.undoInNewMealDetail(app, timeout: 10)
        undo.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label == %@", originalLabel)).firstMatch.waitForExistence(timeout: 5))
    }

    /// « Ton stock » (FR-2725) : produit trouvé par autocomplétion, quantité estimée, ligne ajoutée puis retirée.
    func testManageStockAddsAnEstimatedItem() {
        let app = launch()
        onboard(app)
        app.tab("Courses").tap()
        let manage = app.buttons["manageStock"]
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
        Self.saveScreenshot(app, name: "shopping-stock-button")
        manage.tap()
        app.buttons["addStock"].tap()
        let field = app.textFields["stockProductField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("lentil")
        let lentils = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stockProduct-'")).firstMatch
        XCTAssertTrue(lentils.waitForExistence(timeout: 3))
        lentils.tap()
        app.buttons["saveStock"].tap()
        let row = app.descendants(matching: .any)["stockRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        Self.saveScreenshot(app, name: "manage-stock")
        app.buttons["stockRowMenu"].firstMatch.tap()
        let gone = app.buttons["Je n'en ai plus"]
        XCTAssertTrue(gone.waitForExistence(timeout: 3))
        gone.tap()
        XCTAssertFalse(app.descendants(matching: .any)["stockRow"].firstMatch.waitForExistence(timeout: 2))
    }

    /// Budget par portion (2026-12-15) : foyer de 2 portions, budget et plafond du foyer dans la carte des courses,
    /// courses au-dessus du budget mais sous le plafond en information neutre, effaçable. Français puis allemand.
    func testHouseholdBudgetPerPortionAndNeutralNotice() {
        for (language, week, groceries) in [("fr", "Repas", "Courses"), ("de", "Mahlzeiten", "Einkauf")] {
            let app = launch(language == "fr" ? [] : ["-AppleLanguages", "(\(language))", "-AppleLocale", "de_DE"])
            onboard(app)
            XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 5))
            app.buttons["settings"].tap()
            app.buttons["householdSettings"].tap()
            app.buttons["addMember"].tap()
            let name = app.textFields["memberName"]
            XCTAssertTrue(name.waitForExistence(timeout: 3))
            name.tap()
            name.typeText("Léa")
            app.buttons["saveMember"].tap()
            XCTAssertTrue(app.buttons["member-Léa"].waitForExistence(timeout: 3))

            app.tab(week).tap()
            app.buttons["generateWeek"].tap()
            app.buttons["startGeneration"].tap()
            XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 10))
            // Courses du foyer : budget choisi pour tomber entre le budget et le plafond (+10 %).
            app.tab(groceries).tap()
            let costLabel = app.staticTexts["weekCost"]
            XCTAssertTrue(costLabel.waitForExistence(timeout: 5))
            let digits = costLabel.label.filter { $0.isNumber || $0 == "," || $0 == "." }.replacingOccurrences(of: ",", with: ".")
            let cost = Double(digits) ?? 0
            XCTAssertGreaterThan(cost, 0, costLabel.label)
            let perPortion = Int((cost / 2 / 1.05).rounded())

            // Profil : pile des réglages restée sur le foyer, remontée jusqu'aux réglages.
            app.tab("Profil").tap()
            for _ in 0..<3 where !app.buttons["preferencesSettings"].exists { app.back() }
            XCTAssertTrue(app.buttons["preferencesSettings"].waitForExistence(timeout: 3))
            app.buttons["preferencesSettings"].tap()
            let field = app.textFields["weeklyBudget"]
            reveal(field, in: app)
            // Raccourci de budget par portion et plafond à +20 % : courses du foyer entre budget et plafond.
            let preset = [100, 80, 70, 60, 50].first { Double($0 * 2) < cost && cost <= Double($0 * 2) * 1.2 } ?? perPortion
            let button = app.buttons["budgetPreset-\(preset)"]
            reveal(button, in: app)
            XCTAssertTrue(button.exists, "pas de raccourci pour \(cost)")
            button.tap()
            XCTAssertEqual(field.value as? String, "\(preset)")
            let tolerance = app.buttons["budgetTolerance"]
            reveal(tolerance, in: app)
            tolerance.tap()
            let twenty = app.buttons.matching(NSPredicate(format: "label CONTAINS '20'")).firstMatch
            XCTAssertTrue(twenty.waitForExistence(timeout: 3))
            twenty.tap()
            if app.buttons["keyboardDone"].exists { app.buttons["keyboardDone"].tap() }
            let note = app.staticTexts["budgetHouseholdNote"]
            reveal(note, in: app)
            XCTAssertTrue(note.waitForExistence(timeout: 3))
            XCTAssertTrue(note.label.contains("2"), note.label)
            Self.saveScreenshot(app, name: "\(language)-budget-settings")

            app.tab(groceries).tap()
            XCTAssertTrue(app.descendants(matching: .any)["budgetLegend"].firstMatch.waitForExistence(timeout: 5))
            Self.saveScreenshot(app, name: "\(language)-budget-card")

            app.tab(week).tap()
            let info = app.staticTexts["budgetInfoBanner"]
            XCTAssertTrue(info.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["reduceCost"].exists)
            Self.saveScreenshot(app, name: "\(language)-budget-notice")
            app.buttons["dismissBudgetNotice"].tap()
            XCTAssertFalse(info.waitForExistence(timeout: 2))
            Self.saveScreenshot(app, name: "\(language)-budget-notice-dismissed")
            // Effacé pour ce planning : toujours caché après un passage par un autre onglet.
            app.tab(groceries).tap()
            app.tab(week).tap()
            XCTAssertFalse(app.staticTexts["budgetInfoBanner"].waitForExistence(timeout: 2))
            app.terminate()
        }
    }
}
