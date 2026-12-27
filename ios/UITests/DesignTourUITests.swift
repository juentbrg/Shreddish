import XCTest

/// Tour des écrans pour comparer le design avec Android : une capture par écran dans `SHOTS_DIR`
/// (`TEST_RUNNER_SHOTS_DIR=… xcodebuild test -only-testing:UITests/DesignTourUITests`). Sans `SHOTS_DIR` : parcours seul.
final class DesignTourUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uitest"]
        app.launch()
    }

    private func shot(_ name: String, wait: TimeInterval = 0.8) {
        Thread.sleep(forTimeInterval: wait)
        OnboardingUITests.saveScreenshot(app, name: name)
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    private func tapIfExists(_ id: String, timeout: TimeInterval = 3) {
        let target = element(id)
        if target.waitForExistence(timeout: timeout) { target.tap() }
    }

    private func scrollDown(_ times: Int = 1) { for _ in 0..<times { app.swipeUp(velocity: .slow) } }

    func testTour() {
        shot("01-welcome")
        app.buttons["acceptDisclaimer"].tap()
        shot("02-profile-form")
        let height = app.textFields["height"]
        height.tap()
        height.typeText("180")
        let weight = app.textFields["weight"]
        weight.tap()
        weight.typeText("80")
        if app.buttons["keyboardDone"].exists { app.buttons["keyboardDone"].tap() }
        for _ in 0..<6 where !app.buttons["profileNext"].isHittable { app.swipeUp() }
        app.buttons["profileNext"].tap()
        for _ in 0..<6 where !app.buttons["computeTargets"].isHittable { app.swipeUp() }
        app.buttons["computeTargets"].tap()
        shot("03-targets", wait: 1.5)
        scrollDown(2)
        shot("04-targets-bottom")

        app.tab("Repas").tap()
        shot("05-week-empty")
        app.buttons["generateWeek"].tap()
        shot("06-new-week")
        app.buttons["startGeneration"].tap()
        shot("07-generation", wait: 1.2)
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 15))
        shot("08-week-day", wait: 1.5)
        scrollDown(2)
        shot("09-week-middle")
        scrollDown(3)
        shot("10-week-bottom")
        for _ in 0..<6 { app.swipeDown() }

        let meal = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Poulet'")).firstMatch
        if meal.waitForExistence(timeout: 3) {
            meal.tap()
            shot("11-meal-detail", wait: 1.5)
            scrollDown(1)
            shot("12-meal-detail-scrolled")
            tapIfExists("recipeTab-steps", timeout: 1)
            shot("13-meal-steps")
            app.back()
        }
        tapIfExists("regenerateDay", timeout: 2)
        shot("14-regenerate-day")
        if app.buttons["Annuler"].exists { app.buttons["Annuler"].tap() } else { app.swipeDown(velocity: .fast) }

        app.tab("Repas").tap()
        shot("15-journal", wait: 1.2)
        scrollDown(2)
        shot("16-journal-bottom")
        tapIfExists("weeklySummary", timeout: 2)
        shot("17-weekly-summary", wait: 1.2)
        if app.navigationBars.buttons.firstMatch.exists { app.back() }

        app.tab("Courses").tap()
        shot("18-shopping", wait: 1.2)
        scrollDown(2)
        shot("19-shopping-middle")
        scrollDown(4)
        shot("20-shopping-bottom")

        app.tab("Recettes").tap()
        shot("21-recipes", wait: 1)

        app.tab("Profil").tap()
        shot("22-profile", wait: 1)
        tapIfExists("weighIn")
        shot("23-weight", wait: 1)
        if app.navigationBars.buttons.firstMatch.exists { app.back() } else { app.swipeDown(velocity: .fast) }
        tapIfExists("bodyProgress")
        shot("24-progress", wait: 1)
        if app.navigationBars.buttons.firstMatch.exists { app.back() }
        tapIfExists("calibration")
        shot("25-calibration", wait: 1)
        if app.navigationBars.buttons.firstMatch.exists { app.back() }
        tapIfExists("settings")
        shot("26-settings", wait: 1)
        scrollDown(2)
        shot("27-settings-bottom")
        for _ in 0..<3 { app.swipeDown() }
        tapIfExists("preferencesSettings", timeout: 2)
        shot("28-preferences", wait: 1)
        scrollDown(3)
        shot("29-preferences-bottom")
    }

    /// Second parcours : feuilles et écrans secondaires (foyer, notifications, abonnement, ajout rapide, historique…).
    func testTourSecondary() {
        app.buttons["acceptDisclaimer"].tap()
        let height = app.textFields["height"]
        height.tap()
        height.typeText("180")
        let weight = app.textFields["weight"]
        weight.tap()
        weight.typeText("80")
        if app.buttons["keyboardDone"].exists { app.buttons["keyboardDone"].tap() }
        for _ in 0..<6 where !app.buttons["profileNext"].isHittable { app.swipeUp() }
        app.buttons["profileNext"].tap()
        for _ in 0..<6 where !app.buttons["computeTargets"].isHittable { app.swipeUp() }
        app.buttons["computeTargets"].tap()
        app.tab("Repas").tap()
        app.buttons["generateWeek"].tap()
        app.buttons["startGeneration"].tap()
        XCTAssertTrue(app.buttons["journal-day-0"].waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1.5)

        app.showMeals("Semaine")
        shot("29b-week-overview")
        tapIfExists("weekMenu")
        tapIfExists("shareWeek", timeout: 2)
        shot("30-share-week", wait: 1.5)
        if app.buttons["Fermer"].exists { app.buttons["Fermer"].tap() } else { app.swipeDown(velocity: .fast) }
        tapIfExists("weekMenu")
        if app.buttons["Historique"].waitForExistence(timeout: 2) { app.buttons["Historique"].tap() }
        shot("31-history", wait: 1.2)
        if app.navigationBars.buttons.firstMatch.exists { app.back() }

        app.showMeals("Jour")
        tapIfExists("addExtra")
        shot("32-quick-add", wait: 1.5)
        if app.buttons["Annuler"].exists { app.buttons["Annuler"].tap() } else { app.swipeDown(velocity: .fast) }

        app.tab("Profil").tap()
        tapIfExists("bodyProgress")
        tapIfExists("addMeasurement")
        shot("33-measurement", wait: 1.2)
        if app.buttons["Annuler"].exists { app.buttons["Annuler"].tap() } else { app.swipeDown(velocity: .fast) }
        if app.navigationBars.buttons.firstMatch.exists { app.back() }

        tapIfExists("settings")
        tapIfExists("householdSettings")
        shot("34-household", wait: 1)
        tapIfExists("addMember")
        shot("35-member", wait: 1.2)
        if app.buttons["Annuler"].exists { app.buttons["Annuler"].tap() } else { app.swipeDown(velocity: .fast) }
        if app.navigationBars.buttons.firstMatch.exists { app.back() }
        tapIfExists("notificationSettings")
        shot("36-notifications", wait: 1)
        if app.navigationBars.buttons.firstMatch.exists { app.back() }
        scrollDown(1)
        tapIfExists("subscriptionSettings")
        shot("37-subscription", wait: 1.2)
        tapIfExists("openPaywall")
        shot("38-paywall", wait: 1.5)
        if app.buttons["Plus tard"].exists { app.buttons["Plus tard"].tap() } else { app.swipeDown(velocity: .fast) }
        if app.navigationBars.buttons.firstMatch.exists { app.back() }
        tapIfExists("privacySettings")
        shot("39-privacy", wait: 1)
    }

    /// Objectif du formulaire de profil (segments longs) sur l'écran courant.
    func testProfileFormGoal() {
        app.buttons["acceptDisclaimer"].tap()
        for _ in 0..<4 { app.swipeUp() }
        shot("40-profile-goal", wait: 1)
    }
}
