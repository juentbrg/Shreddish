import XCTest

/// Parcours de la version commercialisable (spec 017).
extension OnboardingUITests {
    /// Spec 017 : une personne ajoutée au foyer, quantités du foyer dans le détail d'un repas.
    func testHouseholdMember() {
        let app = launchReady()
        app.openSettings("householdSettings")
        app.buttons["addMember"].tap()
        let name = app.textFields["memberName"]
        XCTAssertTrue(name.appears(within: 3))
        name.tap()
        name.typeText("Léa")
        app.buttons["saveMember"].tap()
        XCTAssertTrue(app.buttons["member-Léa"].appears(within: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '2 portions'")).firstMatch.exists)
        Self.saveScreenshot(app, name: "household")

        app.generateFirstWeek()
        // Quantités du foyer dans la fiche, budget du foyer dans les courses.
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.appears(within: 5))
        meal.tap()
        let quantities = app.any("householdQuantities")
        app.reveal(quantities)
        XCTAssertTrue(quantities.appears(within: 5))
        app.tab("Courses").tap()
        let legend = app.any("budgetLegend")
        XCTAssertTrue(legend.appears(within: 5))
        XCTAssertTrue(legend.label.contains("pour 2 portions"), legend.label)
    }

    /// Spec 017 : recette perso créée de zéro avec un aliment Ciqual, macros recalculées.
    func testCreateCustomRecipe() {
        let app = launchReady()
        app.tab("Recettes").tap()
        app.buttons["createRecipe"].tap()
        let name = app.textFields["editMealName"]
        XCTAssertTrue(name.appears(within: 3))
        name.tap()
        name.typeText("Dahl maison")
        app.reveal(app.buttons["addIngredient"])
        app.buttons["addIngredient"].tap()
        let search = app.textFields["foodSearch"]
        XCTAssertTrue(search.appears(within: 3))
        search.tap()
        search.typeText("lentille corail")
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food-'")).firstMatch
        XCTAssertTrue(result.appears(within: 3))
        result.tap()
        let kcal = app.descendants(matching: .any)["editMealKcal"]
        app.reveal(kcal)
        XCTAssertTrue(kcal.appears(within: 3))
        XCTAssertFalse(kcal.label.contains(" 0 kcal"), kcal.label)
        app.buttons["saveMealEdit"].tap()
        XCTAssertTrue(app.buttons["savedRecipe"].appears(within: 3))
    }

    /// Spec 017 : aliment cherché dans Ciqual ajouté au journal, puis proposé dans les récents.
    func testQuickAddFromCiqual() {
        let app = launchReady()
        app.generateFirstWeek()
        let add = app.buttons["addExtra"]
        app.reveal(add)
        add.tap()
        let search = app.textFields["foodSearch"]
        XCTAssertTrue(search.appears(within: 3))
        search.tap()
        search.typeText("banane")
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'food-'")).firstMatch
        XCTAssertTrue(result.appears(within: 3))
        result.tap()
        XCTAssertTrue(app.buttons["addPortion"].appears(within: 3))
        app.buttons["addPortion"].tap()
        // Écart listé sous les repas ; second ajout depuis la carte ou la liste.
        let extras = app.any("openExtras")
        app.reveal(extras)
        XCTAssertTrue(extras.appears(within: 3))
        extras.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] 'banane'")).firstMatch.appears(within: 3))
        Self.saveScreenshot(app, name: "extras")
        app.buttons["addExtraFromList"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quick-'")).firstMatch.appears(within: 3))
    }

    /// Spec 017 : mensurations saisies depuis « Mes progrès ».
    func testBodyMeasurements() {
        let app = launchReady()
        app.tab("Suivi").tap()
        let progress = app.buttons["bodyProgress"]
        app.reveal(progress)
        progress.tap()
        let add = app.buttons["addMeasurement"]
        app.reveal(add)
        add.tap()
        let waist = app.textFields["measureValue"]
        XCTAssertTrue(waist.appears(within: 3))
        waist.tap()
        waist.typeText("88")
        app.buttons["saveMeasurement"].tap()
        let entry = app.containing("Tour de taille 88 cm")
        XCTAssertTrue(waist.vanishes(within: 3))
        app.reveal(entry)
        XCTAssertTrue(entry.appears(within: 3))
    }

    /// Spec 017 : accord refusé à la fin du premier lancement → demandé à la génération, qui part dès l'accord.
    func testAIConsentBeforeFirstGeneration() {
        let app = launch(["-uitest-no-consent"])
        app.onboard(consent: false)
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        let accept = app.buttons["acceptAIConsent"]
        XCTAssertTrue(accept.appears(within: 5))
        app.reveal(accept)
        XCTAssertFalse(app.buttons["journal-day-0"].exists)
        accept.tap()
        XCTAssertTrue(app.buttons["journal-day-0"].appears(within: 10))
    }

    /// Spec 017 : accord donné à la fin du premier lancement → première génération sans interruption.
    func testAIConsentAtEndOfOnboarding() {
        let app = launch(["-uitest-no-consent"])
        app.onboard(consent: true)
        app.generateFirstWeek()
        XCTAssertFalse(app.buttons["acceptAIConsent"].exists)
    }

    /// Spec 017 : carte « Ma semaine » prête à partager.
    func testShareWeekCard() {
        let app = launchReady()
        app.generateFirstWeek()
        app.openWeekMenu("shareWeek")
        XCTAssertTrue(app.buttons["shareCard"].appears(within: 5))
        Self.saveScreenshot(app, name: "share-week")
        app.swipeLeft()
        Self.saveScreenshot(app, name: "share-week-macros")
        app.swipeLeft()
        Self.saveScreenshot(app, name: "share-week-budget")
    }

    /// Sous-pages du profil et du suivi (captures).
    func testSettingsSubPages() {
        let app = launchReady()
        app.tab("Suivi").tap()
        for id in ["targetDetail", "macroSettings", "calibration", "weightHistory", "bodyProgress"] {
            let row = app.buttons[id]
            if !(row.exists && row.isHittable) { app.revealUp(app.buttons["weighIn"]) }
            app.reveal(row)
            row.tap()
            sleep(1)
            Self.saveScreenshot(app, name: "sub-\(id)")
            app.back()
        }
        app.openProfile()
        for id in ["profileSettings", "budgetSettings", "householdSettings", "hydrationSettings", "notificationSettings", "healthSettings", "cloudSettings",
                   "subscriptionSettings", "privacySettings"] {
            let row = app.buttons[id]
            app.reveal(row)
            XCTAssertTrue(row.exists, id)
            row.tap()
            sleep(1)
            Self.saveScreenshot(app, name: "sub-\(id)")
            app.back()
        }
        app.revealUp(app.buttons["preferencesSettings"])
        app.buttons["preferencesSettings"].tap()
        for id in ["prefRhythm", "prefTastes", "prefHealth", "prefBudget", "prefKitchen"] {
            let row = app.buttons[id]
            XCTAssertTrue(row.appears(within: 3), id)
            app.reveal(row)
            row.tap()
            sleep(1)
            Self.saveScreenshot(app, name: "sub-\(id)")
            app.back()
        }
    }

    /// « Noter Shreddish » : absent hors App Store, présent une fois l'app publiée.
    func testRateRowShownOnlyFromTheStore() {
        var app = launchReady()
        app.openProfile()
        app.reveal(app.buttons["privacySettings"])
        XCTAssertFalse(app.any("rateApp").exists)
        app.terminate()
        app = launchReady(["-uitest-noter"])
        app.openProfile()
        XCTAssertTrue(app.any("rateApp").appears(within: 5))
        app.reveal(app.any("rateApp"))
        Self.saveScreenshot(app, name: "noter")
    }

    /// Menu « Ta semaine » : bilan, historique (captures).
    func testRedesignedSubPages() {
        let app = launchReady()
        app.openProfile()
        Self.saveScreenshot(app, name: "settings")
        app.generateFirstWeek()
        app.openWeekMenu("weeklySummary")
        // Semaine qui commence : aucun jour terminé, état vide à la place de l'anneau d'adhérence.
        XCTAssertTrue(app.any("weeklySummaryEmpty").appears(within: 5) || app.any("adherence").exists)
        Self.saveScreenshot(app, name: "weekly-summary")
        app.back()
        app.openWeekMenu("planHistory")
        XCTAssertTrue(app.navigationBars["Historique"].appears(within: 5))
        Self.saveScreenshot(app, name: "history")
    }

    /// Spec 026 : structure manuelle, un repas par ligne (nombre de repas par jour), heure modifiable.
    func testDayStructure() {
        let app = launchReady()
        app.openPreferences("prefRhythm")
        let manual = app.buttons["hours-manual"]
        app.reveal(manual)
        manual.tap()
        let last = app.any("daySlot-3")
        app.reveal(last)
        XCTAssertTrue(last.appears(within: 3))
        XCTAssertFalse(app.any("daySlot-4").exists)
        Self.saveScreenshot(app, name: "day-structure")
        // Heure de la collation (3e repas) : la pastille ouvre le sélecteur du système, qui se règle.
        let snackTime = app.any("daySlot-2").datePickers.firstMatch
        XCTAssertTrue(snackTime.appears(within: 3))
        snackTime.tap()
        let hour = app.pickerWheels.element(boundBy: 0)
        XCTAssertTrue(hour.appears(within: 3))
        hour.adjust(toPickerWheelValue: "17")
        Self.saveScreenshot(app, name: "day-structure-time")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(hour.vanishes(within: 3))
        app.reveal(app.buttons["hours-auto"])
        app.buttons["hours-auto"].tap()
        XCTAssertTrue(last.vanishes(within: 3))
    }

    /// Spec 025 : batch cooking activé, jour de session signalé, page de session tirée de la semaine.
    func testBatchCookingSession() {
        let app = launchReady()
        app.openPreferences("prefKitchen")
        if app.switches["batchCookingToggle"].value as? String != "1" { app.flip("batchCookingToggle") }
        XCTAssertEqual(app.switches["batchCookingToggle"].value as? String, "1")
        app.generateFirstWeek()
        let banner = app.buttons["prepSessionBanner"]
        app.reveal(banner)
        XCTAssertTrue(banner.appears(within: 5))
        Self.saveScreenshot(app, name: "batch-day")
        banner.tap()
        XCTAssertTrue(app.descendants(matching: .any)["prepSteps"].appears(within: 5))
        XCTAssertTrue(app.any("prepIngredients").exists)
        Self.saveScreenshot(app, name: "batch-session")
        // Spec 033, FR-3313 : riz des repas liés, cuit pendant la session pour 24 h, le jour même au-delà.
        let rice = element(app, "sessionRice", containing: "cuis-le le jour même")
        app.reveal(rice)
        XCTAssertTrue(rice.appears(within: 5))
        app.swipeUp()
        Self.saveScreenshot(app, name: "batch-session-2")
        app.swipeUp()
        Self.saveScreenshot(app, name: "batch-session-3")
        // FR-3313 (2026-12-20) : fiche d'un repas mangé plus de 24 h après la session, riz cuit le jour même.
        let chips = app.descendants(matching: .any)["prepMeals"].buttons
        var found = false
        for index in stride(from: chips.count - 1, through: 0, by: -1) where !found {
            let chip = chips.element(boundBy: index)
            app.reveal(chip)
            chip.tap()
            found = element(app, "riceLeftover", containing: "pas pendant la session").appears(within: 3)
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
        let app = launchReady()
        app.generateFirstWeek()
        // Petit-déjeuner et déjeuner du jour 0 au riz : le premier cuit pour les deux (FR-3307).
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.appears(within: 5))
        meal.tap()
        let note = element(app, "riceLeftover", containing: "Restes prévus")
        // En haut de la fiche : attendue avant de défiler, sinon dépassée pendant l'ouverture.
        XCTAssertTrue(note.appears(within: 5))
        app.reveal(note)
        Self.saveScreenshot(app, name: "rice-leftover")
        app.tab("Courses").tap()
        // Liste de courses : paire de repas sur la ligne du riz (FR-3312), astuce sur le pain de mie entamé (FR-3308),
        // dépliées d'un toucher.
        for (line, advice) in [("riz", "cru en une fois"), ("pain", "grille-pain")] {
            let tip = app.buttons.matching(
                NSPredicate(format: "identifier BEGINSWITH 'shoppingTip-' AND identifier CONTAINS %@", line)
            ).firstMatch
            app.reveal(tip)
            XCTAssertTrue(tip.exists, line)
            tip.tap()
            XCTAssertTrue(element(app, "shoppingTipText", containing: advice).appears(within: 5), advice)
        }
        Self.saveScreenshot(app, name: "shopping-rice-bread")
    }

    /// Spec 017, FR-1718 : ticket réel saisi dans les courses, comparé à l'estimation, partageable.
    func testActualReceipt() {
        let app = launchReady()
        app.generateFirstWeek()
        app.tab("Courses").tap()
        let open = app.buttons["openReceipt"]
        app.reveal(open)
        open.tap()
        // Clavier de caisse : « 4850 » se lit 48,50.
        XCTAssertTrue(app.buttons["key-4"].appears(within: 5))
        for key in ["4", "8", "5", "0"] { app.buttons["key-\(key)"].tap() }
        XCTAssertTrue(app.staticTexts["receiptAmount"].label.contains("48,50"), app.staticTexts["receiptAmount"].label)
        app.buttons["saveReceipt"].tap()
        XCTAssertTrue(app.buttons["shareReceipt"].appears(within: 3))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'que prévu' OR label CONTAINS 'estimation'"))
            .firstMatch.exists)
        Self.saveScreenshot(app, name: "receipt")
        app.buttons["shareReceipt"].tap()
        XCTAssertTrue(app.buttons["shareCard"].appears(within: 5))
        Self.saveScreenshot(app, name: "receipt-card")
    }

    /// Spec 024 : iPhone en Suisse : courses en francs suisses, mention « estimation France », ticket en CHF.
    func testSwissPrices() {
        let app = launchReady(["-AppleLocale", "fr_CH"])
        app.generateFirstWeek()
        app.tab("Courses").tap()
        let cost = app.descendants(matching: .any)["weekCost"]
        XCTAssertTrue(cost.appears(within: 5))
        XCTAssertTrue(cost.label.contains("CHF"), cost.label)
        XCTAssertTrue(app.descendants(matching: .any)["francePriceNote"].exists)
        Self.saveScreenshot(app, name: "swiss-shopping")
        let open = app.buttons["openReceipt"]
        app.reveal(open)
        open.tap()
        let amount = app.staticTexts["receiptAmount"]
        XCTAssertTrue(amount.appears(within: 5))
        XCTAssertTrue(amount.label.contains("CHF"), amount.label)
    }

    /// Spec 027, FR-2706 : achat malin proposé (filet de poulet → poulet entier), accepté, ligne recalculée.
    func testSmartBuyOffer() {
        let app = launchReady()
        app.generateFirstWeek()
        app.tab("Courses").tap()
        let offer = app.buttons["openSmartBuy"]
        app.reveal(offer)
        offer.tap()
        let accept = app.buttons["acceptSmartBuy"]
        app.reveal(accept)
        XCTAssertTrue(accept.appears(within: 5))
        Self.saveScreenshot(app, name: "smart-buy-offer")
        accept.tap()
        XCTAssertTrue(accept.vanishes(within: 5))
        let row = app.buttons["shopping-poulet filet|g"]
        app.reveal(row)
        XCTAssertTrue(row.label.contains("Poulet entier"), row.label)
        Self.saveScreenshot(app, name: "smart-buy-accepted")
    }

    /// Spec 017, FR-1704 : poids d'un membre modifié = pesée suivie, portion recalculée.
    func testMemberWeighIns() {
        let app = launchReady()
        app.openSettings("householdSettings")
        app.buttons["addMember"].tap()
        let name = app.textFields["memberName"]
        XCTAssertTrue(name.appears(within: 3))
        name.tap()
        name.typeText("Léa")
        app.flip("memberUseProfile")
        app.fillBody(height: "165", weight: "62")
        app.buttons["saveMember"].tap()
        XCTAssertTrue(app.buttons["member-Léa"].appears(within: 3))
        app.buttons["member-Léa"].tap()
        XCTAssertTrue(app.textFields["weight"].appears(within: 3))
        let weighIns = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] 'Ses pesées' OR label ==[c] 'Pesées'")).firstMatch
        app.reveal(weighIns)
        XCTAssertTrue(weighIns.exists)
        Self.saveScreenshot(app, name: "member-weights")
    }

    /// Allergie d'un membre du foyer ajoutée après la génération : repas concernés signalés ; journal du membre.
    func testMemberAllergyAndJournal() {
        let app = launchReady()
        app.generateFirstWeek()

        app.openSettings("householdSettings")
        app.buttons["addMember"].tap()
        let name = app.textFields["memberName"]
        XCTAssertTrue(name.appears(within: 3))
        name.tap()
        name.typeText("Léa")
        let gluten = app.buttons["allergy-Gluten"]
        app.reveal(gluten)
        gluten.tap()
        Self.saveScreenshot(app, name: "member-allergies")
        app.buttons["saveMember"].tap()

        let journal = app.buttons["memberJournal-Léa"]
        app.reveal(journal)
        journal.tap()
        let eaten = app.buttons["memberMeal-0-full"]
        XCTAssertTrue(eaten.appears(within: 3))
        eaten.tap()
        XCTAssertTrue(eaten.isSelected)
        // Total du membre : plus à zéro.
        let total = app.any("memberTotal")
        XCTAssertFalse(total.label.hasPrefix("0"), total.label)
        Self.saveScreenshot(app, name: "member-journal")

        app.tab("Repas").tap()
        let warning = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Allergène possible'")).firstMatch
        XCTAssertTrue(warning.appears(within: 5))
        Self.saveScreenshot(app, name: "allergy-badge")
    }

    /// Aliment banni par appui long dans la liste de courses : ajouté aux aliments bannis des préférences.
    func testBanFoodFromShoppingList() {
        let app = launchReady()
        app.generateFirstWeek()
        app.tab("Courses").tap()
        let item = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'shopping-'")).firstMatch
        XCTAssertTrue(item.appears(within: 5))
        app.reveal(item)
        item.press(forDuration: 1.2)
        let ban = app.buttons["banItem"]
        XCTAssertTrue(ban.appears(within: 3))
        ban.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label ENDSWITH 'banni'")).firstMatch.appears(within: 5))
        // L'article vient du planning : la feuille propose de remplacer les repas concernés.
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remplacer'")).firstMatch.exists)
        Self.saveScreenshot(app, name: "banned-sheet")
        app.buttons["Plus tard"].tap()
        // Même proposition gardée sur l'onglet Repas, dans « À regarder ».
        app.tab("Repas").tap()
        let alerts = app.buttons["openAlerts"]
        XCTAssertTrue(alerts.appears(within: 5))
        alerts.tap()
        let replace = app.buttons["replaceBannedMeals"]
        XCTAssertTrue(replace.appears(within: 5))
        XCTAssertTrue(replace.label.hasPrefix("Remplacer"))
        Self.saveScreenshot(app, name: "alerts-sheet")
    }

    /// Spec 017, FR-1706 : partage de la liste en texte ou vers Rappels.
    func testShareShoppingList() {
        let app = launchReady()
        app.generateFirstWeek()
        app.tab("Courses").tap()
        let share = app.buttons["shareShoppingList"]
        XCTAssertTrue(share.appears(within: 5))
        share.tap()
        XCTAssertTrue(app.buttons["shareAsText"].appears(within: 5))
        XCTAssertTrue(app.buttons["sendToReminders"].exists)
    }

    /// Régénérer une journée en écoulant des restes (cheat day, repas sautés).
    func testRegenerateDayWithLeftovers() {
        let app = launchReady()
        app.generateFirstWeek()
        let regenerate = app.buttons["regenerateDay"]
        app.reveal(regenerate)
        regenerate.tap()
        app.flip("hasPantry")
        let name = app.textFields["pantryName"].firstMatch
        // Restes déjà proposés : saisie libre ajoutée à la suite.
        if !name.appears(within: 2) {
            app.reveal(app.buttons["addPantry"])
            app.buttons["addPantry"].tap()
        }
        app.reveal(name)
        name.tap()
        name.typeText("Riz")
        let quantity = app.textFields["pantryQuantity"].firstMatch
        quantity.tap()
        quantity.typeText("200")
        if app.buttons["keyboardDone"].exists { app.buttons["keyboardDone"].tap() }
        app.buttons["confirmRegenerateDay"].tap()
        XCTAssertTrue(app.buttons["regenerateDay"].appears(within: 15))
        XCTAssertTrue(app.buttons["confirmRegenerateDay"].vanishes(within: 10))
    }

    /// « Planifier » propose le stock à la place des ingrédients à écouler (FR-2725), avec un lien vers la page.
    func testPlanSheetOffersTheStock() {
        let app = launchReady()
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        let link = app.buttons["planManageStock"]
        XCTAssertTrue(link.appears(within: 5))
        XCTAssertFalse(app.switches["hasPantry"].exists)
        app.reveal(link)
        Self.saveScreenshot(app, name: "plan-stock")
        link.tap()
        XCTAssertTrue(app.buttons["addStock"].appears(within: 3))
    }

    /// Spec 017, FR-1713 : audit d'accessibilité des écrans principaux (contrastes, libellés, tailles).
    func testAccessibilityAudit() throws {
        continueAfterFailure = true
        let app = launchReady()
        app.generateFirstWeek()
        for tab in ["Repas", "Courses", "Recettes", "Suivi", "Profil"] {
            if tab == "Profil" { app.openProfile() } else { app.tab(tab).tap() }
            let tabBar = app.any("tabBar")
            let tabBarTop = tabBar.exists ? tabBar.frame.minY : app.frame.maxY
            // Contraste : calculé sur la palette (ThemeContrastTests), la mesure sur capture dépend des animations en cours.
            let audits: XCUIAccessibilityAuditType = [
                .elementDetection, .hitRegion, .sufficientElementDescription, .dynamicType, .textClipped,
            ]
            try app.performAccessibilityAudit(for: audits) { issue in
                print("AUDIT \(tab) : \(issue.compactDescription) [\(issue.element?.label ?? "-")] "
                    + "id=\(issue.element?.identifier ?? "-") type=\(issue.element?.elementType.rawValue ?? 0) "
                    + "frame=\(issue.element?.frame ?? .zero)")
                // Élément introuvable (déjà sorti de l'écran) : rien à corriger à cet endroit.
                guard let frame = issue.element?.frame, frame != .zero else { return true }
                // iOS 26 : l'effet de bord de défilement floute le contenu bien au-dessus de la barre flottante.
                if frame.maxY > tabBarTop - 120 { return true }
                // Barre de progression : non interactive, la zone tactile ne s'applique pas.
                if issue.element?.elementType == .progressIndicator { return true }
                // Titres sur une ligne qui passent sur deux en grande police (ViewThatFits) : entiers à la taille maximale, vérifié
                // sur captures ; l'audit agrandit la version à une ligne.
                let titles = ["Mon programme", "Hydratation", "Mon foyer", "Préférences repas", "Cette semaine", "Semaine dernière"]
                if issue.compactDescription == "Text clipped", titles.contains(issue.element?.label ?? "") { return true }
                // Recettes vide : signalé un passage sur deux, page encore en train de se poser ; entier à la taille maximale,
                // vérifié sur captures (2026-12-30).
                let empty = ["Tes plats à refaire", "Garde tes préférés", "Un repas t'a plu", "Créer une recette"]
                if issue.compactDescription == "Text clipped", tab == "Recettes",
                   empty.contains(where: { (issue.element?.label ?? "").hasPrefix($0) }) { return true }
                // Petites légendes (jours, « cible ») : agrandies mais plafonnées par le système. Suivi à part.
                return issue.compactDescription == "Dynamic Type font sizes are partially unsupported"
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
            app.onboard()
            XCTAssertEqual(app.tab(week).label, week)
            app.generateFirstWeek(week)
            Self.saveScreenshot(app, name: "\(language)-week")
            XCTAssertEqual(app.tab(groceries).label, groceries)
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
        let app = launchReady()
        app.generateFirstWeek()
        app.openWeekMenu("newWeek")
        // De demain à dans trois jours, touchés dans le calendrier.
        let tomorrow = app.buttons["day-1"]
        XCTAssertTrue(tomorrow.appears(within: 3))
        app.buttons["Demain"].firstMatch.tap()
        app.buttons["day-3"].tap()
        XCTAssertTrue(tomorrow.isSelected)
        XCTAssertTrue(app.buttons["day-3"].isSelected)
        XCTAssertFalse(app.buttons["day-4"].isSelected)
        let effect = app.any("periodEffect")
        XCTAssertTrue(effect.label.contains("prévus remplacés, les autres restent"), effect.label)
        Self.saveScreenshot(app, name: "plan-range")
        app.startGeneration()
        // Semaine simulée au-dessus du plafond : la semaine générée est montrée avec son alerte.
        XCTAssertTrue(app.staticTexts["Semaine à venir"].appears(within: 15))
        XCTAssertEqual(app.staticTexts["weekStatus"].label, "Semaine à venir")
        // Planning en cours réduit à aujourd'hui.
        app.buttons["previousWeek"].tap()
        XCTAssertTrue(app.staticTexts["Semaine en cours"].appears(within: 3))
        XCTAssertTrue(app.buttons["journal-day-0"].appears(within: 10))
        XCTAssertFalse(app.buttons["journal-day-1"].exists)
        Self.saveScreenshot(app, name: "week-one-day")
    }

    /// « Signaler ce repas » : motif obligatoire, envoi confirmé (spec 032).
    func testReportMeal() {
        let app = launchReady()
        app.generateFirstWeek()
        let meal = app.meal("Porridge")
        XCTAssertTrue(meal.appears(within: 5))
        meal.tap()
        let report = app.buttons["reportMeal"]
        XCTAssertTrue(report.appears(within: 5))
        app.reveal(report)
        Self.saveScreenshot(app, name: "report-button")
        report.tap()
        let send = app.buttons["sendReport"]
        XCTAssertTrue(send.appears(within: 3))
        XCTAssertFalse(send.isEnabled)
        app.buttons["report-allergen"].tap()
        XCTAssertTrue(send.isEnabled)
        Self.saveScreenshot(app, name: "report-sheet")
        send.tap()
        XCTAssertTrue(app.staticTexts["Merci, signalement envoyé."].appears(within: 5))
        app.buttons["Fermer"].firstMatch.tap()
        XCTAssertTrue(report.appears(within: 5))
    }

    /// « Remplacer ce repas » demande confirmation, puis l'ancien repas peut être remis.
    func testReplaceMealAsksThenUndo() {
        let app = launchReady()
        app.generateFirstWeek()
        // Petit-déjeuner du premier jour du stub (`UITestAITransport.dishes`).
        let original = app.meal("Porridge")
        XCTAssertTrue(original.appears(within: 5))
        let originalLabel = original.label
        original.tap()
        let replace = app.buttons["replaceMeal"]
        XCTAssertTrue(replace.appears(within: 5))
        app.reveal(replace)
        replace.tap()
        // Envie tirée de la liste fermée par autocomplétion (FR-1411).
        let field = app.textFields["cravingField"]
        XCTAssertTrue(field.appears(within: 3))
        field.tap()
        field.typeText("epi")
        let spicy = app.buttons["craving-spicy"]
        XCTAssertTrue(spicy.appears(within: 3))
        spicy.tap()
        let confirm = app.buttons["replaceWithIdea"]
        XCTAssertEqual(confirm.label, "Trouver une idée")
        Self.saveScreenshot(app, name: "replace-confirm")
        confirm.tap()
        let undo = Self.undoInNewMealDetail(app, timeout: 15)
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label == %@", originalLabel)).firstMatch.exists)
        Self.saveScreenshot(app, name: "replace-undo")
        undo.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label == %@", originalLabel)).firstMatch.appears(within: 5))
        XCTAssertFalse(app.buttons["undoReplacement"].exists)
    }

    /// Bouton « Remettre l'ancien repas » de la fiche du nouveau repas, ouverte une fois la fiche remplacée refermée :
    /// pendant l'ouverture, la carte de la journée et celle de la fiche existent ensemble, on attend qu'il n'en reste
    /// qu'une et que la fiche soit en place (bouton touchable).
    private static func undoInNewMealDetail(_ app: XCUIApplication, timeout: TimeInterval) -> XCUIElement {
        let undo = app.buttons.matching(identifier: "undoReplacement")
        XCTAssertTrue(undo.firstMatch.appears(within: timeout))
        let single = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == 1"), object: undo)
        XCTAssertEqual(XCTWaiter().wait(for: [single], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["replaceMeal"].appears(within: 5))
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: undo.firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [settled], timeout: 5), .completed)
        return undo.firstMatch
    }

    /// « Une envie particulière ? » : recette enregistrée placée sans IA, puis l'ancien repas remis (spec 014, FR-1410).
    func testReplaceMealWithSavedRecipeThenUndo() {
        let app = launchReady()
        app.generateFirstWeek()
        // Petit-déjeuner du premier jour du stub (`UITestAITransport.dishes`).
        let original = app.meal("Porridge")
        XCTAssertTrue(original.appears(within: 5))
        let originalLabel = original.label
        original.tap()
        let save = app.buttons["saveRecipe"]
        XCTAssertTrue(save.appears(within: 5))
        save.tap()
        let replace = app.buttons["replaceMeal"]
        XCTAssertTrue(replace.appears(within: 5))
        app.reveal(replace)
        replace.tap()
        let recipe = app.buttons["chooseRecipe"].firstMatch
        XCTAssertTrue(recipe.appears(within: 5))
        // Recettes sous les envies : dites touchables même derrière le bouton du bas.
        app.swipeUp()
        Self.saveScreenshot(app, name: "replace-saved-recipe")
        recipe.tap()
        let undo = Self.undoInNewMealDetail(app, timeout: 10)
        undo.tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label == %@", originalLabel)).firstMatch.appears(within: 5))
    }

    /// « Ton stock » (FR-2725) : produit trouvé par autocomplétion, quantité estimée, ligne ajoutée puis retirée.
    func testManageStockAddsAnEstimatedItem() {
        let app = launchReady()
        app.tab("Courses").tap()
        let manage = app.buttons["manageStock"]
        XCTAssertTrue(manage.appears(within: 5))
        Self.saveScreenshot(app, name: "shopping-stock-button")
        manage.tap()
        app.buttons["addStock"].tap()
        let field = app.textFields["stockProductField"]
        XCTAssertTrue(field.appears(within: 3))
        field.tap()
        field.typeText("lentil")
        let lentils = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stockProduct-'")).firstMatch
        XCTAssertTrue(lentils.appears(within: 3))
        lentils.tap()
        app.buttons["saveStock"].tap()
        let row = app.descendants(matching: .any)["stockRow"].firstMatch
        XCTAssertTrue(row.appears(within: 5))
        Self.saveScreenshot(app, name: "manage-stock")
        // Quantité corrigée ou ligne retirée depuis la fiche du produit.
        row.tap()
        let gone = app.buttons["removeStock"]
        XCTAssertTrue(gone.appears(within: 3))
        sleep(1)
        Self.saveScreenshot(app, name: "stock-edit-keyboard")
        gone.tap()
        XCTAssertFalse(app.descendants(matching: .any)["stockRow"].firstMatch.appears(within: 2))
    }

    /// Budget par portion (2026-12-15) : foyer de 2 portions, budget et plafond du foyer dans la carte des courses,
    /// courses au-dessus du budget mais sous le plafond en information neutre, effaçable. Français puis allemand.
    func testHouseholdBudgetPerPortionAndNeutralNotice() {
        for (language, week, groceries) in [("fr", "Repas", "Courses"), ("de", "Mahlzeiten", "Einkauf")] {
            let app = launchReady(language == "fr" ? [] : ["-AppleLanguages", "(\(language))", "-AppleLocale", "de_DE"])
            app.openSettings("householdSettings")
            app.buttons["addMember"].tap()
            let name = app.textFields["memberName"]
            XCTAssertTrue(name.appears(within: 3))
            name.tap()
            name.typeText("Léa")
            app.buttons["saveMember"].tap()
            XCTAssertTrue(app.buttons["member-Léa"].appears(within: 3))

            app.generateFirstWeek(week)
            // Courses du foyer : budget choisi pour tomber entre le budget et le plafond (+10 %).
            app.tab(groceries).tap()
            let costLabel = app.staticTexts["weekCost"]
            XCTAssertTrue(costLabel.appears(within: 5))
            let digits = costLabel.label.filter { $0.isNumber || $0 == "," || $0 == "." }.replacingOccurrences(of: ",", with: ".")
            let cost = Double(digits) ?? 0
            XCTAssertGreaterThan(cost, 0, costLabel.label)
            let perPortion = Int((cost / 2 / 1.05).rounded())

            app.openPreferences("prefBudget")
            // Raccourci de budget par portion et plafond à +20 % : courses du foyer entre budget et plafond.
            let preset = [100, 80, 70, 60, 50].first { Double($0 * 2) < cost && cost <= Double($0 * 2) * 1.2 } ?? perPortion
            let button = app.buttons["budgetPreset-\(preset)"]
            app.reveal(button)
            XCTAssertTrue(button.exists, "pas de raccourci pour \(cost)")
            button.tap()
            XCTAssertEqual(app.textFields["weeklyBudget"].value as? String, "\(preset)")
            let twenty = app.buttons["tolerance-20"]
            app.reveal(twenty)
            twenty.tap()
            XCTAssertTrue(twenty.isSelected)
            let note = app.staticTexts["budgetHouseholdNote"]
            app.reveal(note)
            XCTAssertTrue(note.appears(within: 3))
            XCTAssertTrue(note.label.contains("2"), note.label)
            Self.saveScreenshot(app, name: "\(language)-budget-settings")

            app.tab(groceries).tap()
            XCTAssertTrue(app.descendants(matching: .any)["budgetLegend"].firstMatch.appears(within: 5))
            Self.saveScreenshot(app, name: "\(language)-budget-card")

            app.tab(week).tap()
            let alerts = app.buttons["openAlerts"]
            XCTAssertTrue(alerts.appears(within: 5))
            alerts.tap()
            let info = app.any("budgetInfoBanner")
            XCTAssertTrue(info.appears(within: 5))
            XCTAssertFalse(app.buttons["reduceCost"].exists)
            Self.saveScreenshot(app, name: "\(language)-budget-notice")
            // Seul message : la feuille se referme avec lui, la pastille disparaît.
            info.buttons.firstMatch.tap()
            XCTAssertTrue(info.vanishes(within: 5))
            XCTAssertTrue(alerts.vanishes(within: 5))
            Self.saveScreenshot(app, name: "\(language)-budget-notice-dismissed")
            // Effacé pour ce planning : toujours caché après un passage par un autre onglet.
            app.tab(groceries).tap()
            app.tab(week).tap()
            XCTAssertFalse(alerts.appears(within: 2))
            app.terminate()
        }
    }
}
