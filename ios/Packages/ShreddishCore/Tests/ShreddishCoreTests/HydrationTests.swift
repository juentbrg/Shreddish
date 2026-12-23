// Lecture du fichier de cas partagés JSON : formes connues, conversions forcées voulues (échec = test rouge).
// swiftlint:disable force_cast
import Foundation
import Testing
@testable import ShreddishCore

/// Spec 034 : hydratation. Cas partagés avec Android (`shared/fixtures/hydration_cases.json`).
struct HydrationTests {
    static func minutes(_ text: Any?) -> Int? {
        guard let text = text as? String else { return nil }
        let parts = text.split(separator: ":").compactMap { Int($0) }
        return parts[0] * 60 + parts[1]
    }

    static func clock(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }

    @Test func sharedGoals() throws {
        let file = try SharedRulesTests.fixture("hydration_cases")
        for case let item as [String: Any] in try #require(file["goal"] as? [Any]) {
            let goal = HydrationGoal.dailyMl(
                weightKg: item["weight_kg"] as? Double, trainingMinutes: (item["training_minutes"] as? Int) ?? 0,
                extraActiveKcal: (item["extra_active_kcal"] as? Int) ?? 0, manualMl: item["manual_ml"] as? Int
            )
            #expect(goal == item["expected"] as! Int, "\(item["label"]!)")
        }
    }

    @Test func sharedCheckpoints() throws {
        let file = try SharedRulesTests.fixture("hydration_cases")
        for case let item as [String: Any] in try #require(file["checkpoints"] as? [Any]) {
            let window = HydrationWindow(startMinutes: Self.minutes(item["start"])!, endMinutes: Self.minutes(item["end"])!)
            let points = HydrationPlan.checkpoints(goalMl: item["goal_ml"] as! Int, window: window)
            let expected = (item["expected"] as! [[Any]]).map { "\($0[0] as! String)=\($0[1] as! Int)" }
            #expect(points.map { "\(Self.clock($0.minutes))=\($0.ml)" } == expected, "\(item["label"]!)")
        }
        for case let item as [String: Any] in try #require(file["expected_at"] as? [Any]) {
            let window = HydrationWindow(startMinutes: Self.minutes(item["start"])!, endMinutes: Self.minutes(item["end"])!)
            let ml = HydrationPlan.expectedMl(at: Self.minutes(item["at"])!, goalMl: item["goal_ml"] as! Int, window: window)
            #expect(ml == item["expected"] as! Int, "\(item["label"]!)")
        }
    }

    @Test func sharedReminders() throws {
        let file = try SharedRulesTests.fixture("hydration_cases")
        for case let item as [String: Any] in try #require(file["reminders"] as? [Any]) {
            let raw = item["settings"] as! [String: Any]
            var settings = HydrationSettings()
            settings.enabled = true
            settings.mode = HydrationReminderMode(rawValue: raw["mode"] as! String)!
            settings.wakeStartMinutes = Self.minutes(raw["start"])!
            settings.wakeEndMinutes = Self.minutes(raw["end"])!
            settings.glassMl = raw["glass_ml"] as! Int
            if let interval = raw["interval_minutes"] as? Int { settings.intervalMinutes = interval }
            let times = HydrationPlan.reminderMinutes(
                settings: settings, goalMl: item["goal_ml"] as! Int, drunkMl: item["drunk_ml"] as! Int,
                nowMinutes: Self.minutes(item["now"]), mealMinutes: ((item["meals"] as? [String]) ?? []).compactMap(Self.minutes),
                snoozedUntil: Self.minutes(item["snoozed_until"])
            )
            #expect(times.map(Self.clock) == item["expected"] as! [String], "\(item["label"]!)")
        }
    }

    @Test func settingsDecodeOlderData() throws {
        let decoded = try JSONDecoder().decode(HydrationSettings.self, from: Data(#"{"enabled":true}"#.utf8))
        #expect(decoded.enabled)
        #expect(decoded.mode == .smart)
        #expect(decoded.glassMl == 250)
        #expect(decoded.manualGoalMl == nil)
        #expect(HydrationSettings().enabled == false)
    }

    @Test func windowKeepsTwoHours() {
        var settings = HydrationSettings()
        settings.wakeStartMinutes = 21 * 60
        settings.wakeEndMinutes = 20 * 60
        #expect(settings.window.endMinutes - settings.window.startMinutes >= 120)
    }
}
