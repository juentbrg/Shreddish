import XCTest

/// Gestes communs aux parcours : premier lancement, onglets, profil, préférences, première semaine.
extension XCUIApplication {
    private static let tabs = [
        "Repas": "tab-meals", "Meals": "tab-meals", "Mahlzeiten": "tab-meals",
        "Courses": "tab-shopping", "Groceries": "tab-shopping", "Einkauf": "tab-shopping",
        "Recettes": "tab-recipes", "Rezepte": "tab-recipes",
        "Suivi": "tab-tracking", "Verlauf": "tab-tracking",
    ]

    /// Élément d'identifiant donné, quel que soit son type.
    func any(_ identifier: String) -> XCUIElement { descendants(matching: .any)[identifier].firstMatch }

    /// Élément dont le texte lu contient `text`.
    func containing(_ text: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Onglet, par son nom dans la langue du test. Barre du bas masquée dans les sous-pages : retour à la page de l'onglet.
    func tab(_ name: String) -> XCUIElement {
        let item = buttons[Self.tabs[name] ?? name].firstMatch
        for _ in 0..<4 where !item.appears(within: 1) { back() }
        return item
    }

    /// Profil et réglages : icône de l'en-tête (iPhone) ou de la barre latérale (iPad).
    func openProfile() {
        let button = buttons["openProfile"].firstMatch
        for _ in 0..<4 where !button.appears(within: 1) { back() }
        for _ in 0..<4 where !button.isHittable { swipeDown() }
        button.tap()
        XCTAssertTrue(buttons["preferencesSettings"].appears(within: 5))
        // Page en place : la barre d'onglets n'est plus touchable (iPhone).
        if UIDevice.current.userInterfaceIdiom == .phone { _ = any("tabBar").vanishes(within: 3) }
    }

    /// Ligne du profil.
    func openSettings(_ identifier: String) {
        openProfile()
        reveal(buttons[identifier])
        buttons[identifier].tap()
    }

    /// Page des préférences repas : prefRhythm, prefTastes, prefHealth, prefBudget, prefKitchen.
    func openPreferences(_ page: String) {
        openSettings("preferencesSettings")
        XCTAssertTrue(buttons[page].appears(within: 3))
        reveal(buttons[page])
        buttons[page].tap()
    }

    /// Repas du jour ou de la page affichée, par son nom : ouvre la recette (le rond à cocher porte aussi le nom).
    func meal(_ name: String) -> XCUIElement {
        buttons.matching(NSPredicate(format: "identifier == 'openMeal' AND label CONTAINS %@", name)).firstMatch
    }

    /// Retour : barre de navigation sur iPhone, colonne latérale sur grand écran.
    func back() {
        let bar = navigationBars.buttons.firstMatch
        if bar.exists { bar.tap() } else if buttons["BackButton"].exists { buttons["BackButton"].tap() }
    }

    /// Ferme le clavier puis fait défiler jusqu'à l'élément (page plus longue que l'écran).
    func reveal(_ element: XCUIElement) {
        // Clavier déjà en train de se fermer : le bouton disparaît seul.
        let done = buttons["keyboardDone"].firstMatch
        if done.exists, !done.vanishes(within: 0.7) { done.tap() }
        for _ in 0..<10 where !(element.exists && element.isHittable) { swipeUp() }
        // Derrière la barre d'onglets, ou dépassant à peine dessous : dit touchable, mais le toucher se perdrait. Barre latérale
        // de l'iPad : à côté de la page, jamais concernée.
        let bar = any("tabBar")
        if bar.exists, element.exists, element.frame.maxY > bar.frame.minY, element.frame.minX < bar.frame.maxX,
           element.frame.maxX > bar.frame.minX {
            coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).press(
                forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            )
        }
    }

    /// Même chose vers le haut de la page.
    func revealUp(_ element: XCUIElement) {
        for _ in 0..<8 where !(element.exists && element.isHittable) { swipeDown() }
    }

    /// Interrupteur : le bouton est à droite de sa ligne.
    func flip(_ identifier: String) {
        let row = switches[identifier]
        XCTAssertTrue(row.appears(within: 3), identifier)
        reveal(row)
        let knob = row.switches.firstMatch
        if knob.exists { knob.tap() } else { row.tap() }
    }

    /// Taille et poids de l'étape « corps ».
    func fillBody(height: String? = "180", weight: String? = "80") {
        for (identifier, value) in [("height", height), ("weight", weight)] {
            guard let value else { continue }
            let field = textFields[identifier]
            XCTAssertTrue(field.appears(within: 5))
            reveal(field)
            field.tap()
            field.typeText(value)
        }
        if buttons["keyboardDone"].exists { buttons["keyboardDone"].tap() }
    }

    /// Étape suivante du premier lancement : bouton du bas, puis page suivante en place.
    func nextStep(_ identifier: String = "profileNext", then element: XCUIElement) {
        let button = buttons[identifier]
        XCTAssertTrue(button.appears(within: 5), identifier)
        reveal(button)
        button.tap()
        XCTAssertTrue(element.appears(within: 5), "après \(identifier)")
    }

    /// Premier lancement, une question par page. `consent` : réponse à l'accord OpenAI, demandé seulement sans accord
    /// (`-uitest-no-consent`). `leave` : quitte la révélation de la cible pour l'onglet Suivi. `goal` : objectif choisi, sèche par défaut.
    func onboard(goal: String? = nil, consent: Bool? = nil, leave: Bool = true) {
        buttons["acceptDisclaimer"].tap()
        XCTAssertTrue(buttons["goal-cut"].appears(within: 5))
        if let goal { buttons["goal-\(goal)"].tap() }
        nextStep(then: textFields["height"])
        fillBody()
        nextStep(then: any("activity-sedentary"))
        nextStep(then: any("sessions"))
        nextStep(then: buttons["computeTargets"])
        reveal(buttons["computeTargets"])
        buttons["computeTargets"].tap()
        if let consent {
            let button = buttons[consent ? "acceptAIConsent" : "declineAIConsent"]
            XCTAssertTrue(button.appears(within: 5))
            reveal(button)
            button.tap()
        }
        XCTAssertTrue(any("targetKcal").appears(within: 5))
        guard leave else { return }
        reveal(buttons["seeTracking"])
        buttons["seeTracking"].tap()
        XCTAssertTrue(buttons["weighIn"].appears(within: 5))
    }

    /// Première semaine, générée par le transport simulé.
    func generateFirstWeek(_ meals: String = "Repas") {
        tab(meals).tap()
        let generate = buttons["generateWeek"]
        XCTAssertTrue(generate.appears(within: 5))
        reveal(generate)
        generate.tap()
        startGeneration()
        XCTAssertTrue(buttons["journal-day-0"].appears(within: 15))
    }

    func startGeneration() {
        let start = buttons["startGeneration"]
        XCTAssertTrue(start.appears(within: 5))
        start.tap()
    }

    /// Menu « Ta semaine » : bilan, planifier, partager, historique, supprimer.
    func openWeekMenu(_ option: String) {
        let menu = buttons["weekMenu"]
        XCTAssertTrue(menu.appears(within: 5))
        revealUp(menu)
        menu.tap()
        XCTAssertTrue(buttons[option].appears(within: 3), option)
        buttons[option].tap()
    }
}

extension XCUIElement {
    /// Présent tout de suite, sinon attendu (`waitForExistence` prend au moins une seconde, même déjà à l'écran).
    func appears(within timeout: TimeInterval) -> Bool { exists || waitForExistence(timeout: timeout) }

    func vanishes(within timeout: TimeInterval) -> Bool { !exists || waitForNonExistence(timeout: timeout) }
}
