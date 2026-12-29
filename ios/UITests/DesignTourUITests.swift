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
        if target.appears(within: timeout) {
            app.reveal(target)
            target.tap()
        }
    }

    /// Feuille refermée par son bouton (« Annuler », « Fermer » ou « Plus tard »).
    private func closeSheet() {
        let close = app.buttons.matching(NSPredicate(format: "label IN {'Annuler', 'Fermer', 'Plus tard'}")).firstMatch
        if close.appears(within: 2) { close.tap() }
        Thread.sleep(forTimeInterval: 0.6)
    }

    private func scrollDown(_ times: Int = 1) { for _ in 0..<times { app.swipeUp(velocity: .slow) } }

    func testTour() {
        shot("01-welcome")
        app.buttons["acceptDisclaimer"].tap()
        shot("02-goal")
        app.nextStep(then: app.textFields["height"])
        app.fillBody()
        shot("02-body")
        app.nextStep(then: app.any("activity-sedentary"))
        shot("02-activity")
        app.nextStep(then: app.any("sessions"))
        shot("02-sport")
        app.nextStep(then: app.buttons["computeTargets"])
        shot("02-shopping")
        app.nextStep("computeTargets", then: app.any("targetKcal"))
        shot("03-targets", wait: 1.5)
        app.reveal(app.buttons["seeTracking"])
        shot("04-targets-bottom")
        app.buttons["seeTracking"].tap()

        app.tab("Repas").tap()
        shot("05-week-empty")
        app.buttons["generateWeek"].tap()
        shot("06-new-week")
        app.buttons["startGeneration"].tap()
        shot("07-generation", wait: 1.2)
        XCTAssertTrue(app.buttons["journal-day-0"].appears(within: 15))
        shot("08-week-day", wait: 1.5)
        scrollDown(2)
        shot("09-week-middle")
        scrollDown(3)
        shot("10-week-bottom")
        for _ in 0..<6 { app.swipeDown() }

        let meal = app.meal("Poulet")
        if meal.appears(within: 3) {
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
        closeSheet()

        app.tab("Repas").tap()
        shot("15-journal", wait: 1.2)
        scrollDown(2)
        shot("16-journal-bottom")
        app.openWeekMenu("weeklySummary")
        shot("17-weekly-summary", wait: 1.2)
        app.back()

        app.tab("Courses").tap()
        shot("18-shopping", wait: 1.2)
        scrollDown(2)
        shot("19-shopping-middle")
        scrollDown(4)
        shot("20-shopping-bottom")

        app.tab("Recettes").tap()
        shot("21-recipes", wait: 1)

        app.tab("Suivi").tap()
        shot("22-tracking", wait: 1)
        tapIfExists("weighIn")
        shot("23-weight", wait: 1)
        closeSheet()
        tapIfExists("bodyProgress")
        shot("24-progress", wait: 1)
        app.back()
        tapIfExists("calibration")
        shot("25-calibration", wait: 1)
        app.back()
        app.openProfile()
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
        app.onboard()
        app.generateFirstWeek()
        Thread.sleep(forTimeInterval: 1.5)

        app.openWeekMenu("shareWeek")
        shot("30-share-week", wait: 1.5)
        closeSheet()
        app.openWeekMenu("planHistory")
        shot("31-history", wait: 1.2)
        app.back()

        tapIfExists("addExtra")
        shot("32-quick-add", wait: 1.5)
        closeSheet()

        app.tab("Suivi").tap()
        tapIfExists("bodyProgress")
        tapIfExists("addMeasurement")
        shot("33-measurement", wait: 1.2)
        closeSheet()
        app.back()

        app.openProfile()
        tapIfExists("householdSettings")
        shot("34-household", wait: 1)
        tapIfExists("addMember")
        shot("35-member", wait: 1.2)
        closeSheet()
        app.back()
        tapIfExists("notificationSettings")
        shot("36-notifications", wait: 1)
        app.back()
        scrollDown(1)
        tapIfExists("subscriptionSettings")
        shot("37-subscription", wait: 1.2)
        tapIfExists("openPaywall")
        shot("38-paywall", wait: 1.5)
        closeSheet()
        app.back()
        tapIfExists("privacySettings")
        shot("39-privacy", wait: 1)
    }
}
