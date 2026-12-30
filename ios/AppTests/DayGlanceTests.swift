import Foundation
import ShreddishCore
import Testing
@testable import Shreddish

/// Widgets et complications (spec 036) : prochain repas, reste du jour, passage de minuit, fichier partagé.
struct DayGlanceTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()

    private func meal(_ day: Int, _ order: Int, _ status: String = "planned") -> WatchDay.Meal {
        .init(dayKey: day, order: order, time: "12:30", typeLabel: "Déjeuner", name: "Plat \(order)", kcal: 500, proteinG: 40, status: status)
    }

    private func day(_ key: Int, meals: [WatchDay.Meal] = [], target: Int = 2000, eaten: Int = 0, upcoming: [WatchDay]? = nil) -> WatchDay {
        WatchDay(
            dayKey: key, meals: meals, targetKcal: target, targetProteinG: 150, eatenKcal: eaten, eatenProteinG: 40, lastWeightKg: 80,
            weighedToday: false, updatedAt: .distantPast, upcoming: upcoming
        )
    }

    @Test func nextMealIsTheFirstUnticked() {
        let glance = DayGlance(day(20_261_230, meals: [meal(20_261_230, 0, "eaten"), meal(20_261_230, 1, "skipped"), meal(20_261_230, 2)]))
        #expect(glance.next?.order == 2)
        #expect(DayGlance(day(20_261_230, meals: [meal(20_261_230, 0, "eaten")])).next == nil)
    }

    @Test(arguments: [
        (2000, 0, DayGlance.Balance.left(2000)), (2000, 1949, .left(51)), (2000, 1950, .onTarget), (2000, 2024, .onTarget),
        (2000, 2050, .onTarget), (2000, 2051, .over(51)), (0, 300, .unknown),
    ])
    func balanceFollowsTheAppTolerance(target: Int, eaten: Int, expected: DayGlance.Balance) {
        #expect(DayGlance(day(20_261_230, target: target, eaten: eaten)).balance == expected)
        #expect((expected == .onTarget) == Totals.isOnTarget(eatenKcal: Double(eaten), targetKcal: Double(target)))
    }

    @Test func toleranceMatchesTheCore() {
        #expect(Double(DayGlance.toleranceKcal) == Totals.dayToleranceKcal)
    }

    @Test func proteinNeverGoesNegative() {
        var over = day(20_261_230)
        over.eatenProteinG = 200
        #expect(DayGlance(over).proteinLeftG == 0)
        #expect(DayGlance(day(20_261_230)).proteinLeftG == 110)
    }

    /// Minuit, changement d'année et d'heure compris : jour suivant connu d'avance, puis « Ouvre Shreddish ».
    @Test func stepsCrossMidnight() throws {
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 21, minute: 15)))
        let stored = day(20_261_230, eaten: 1500, upcoming: [day(20_261_231), day(20_270_101, target: 1800)])
        let steps = GlanceStep.steps(from: stored, now: now, calendar: calendar)
        #expect(steps.map { $0.glance?.dayKey } == [20_261_230, 20_261_231, 20_270_101, nil])
        #expect(steps.first?.date == now)
        #expect(steps.dropFirst().allSatisfy { calendar.startOfDay(for: $0.date) == $0.date })
        #expect(steps[2].glance?.targetKcal == 1800)
    }

    @Test func staleOrMissingDataAsksToOpenTheApp() throws {
        let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 20)))
        #expect(GlanceStep.steps(from: day(20_261_230), now: now, calendar: calendar).map(\.glance) == [nil])
        #expect(GlanceStep.steps(from: nil, now: now, calendar: calendar).map(\.glance) == [nil])
    }

    @Test func rollingKeepsLaterDaysAndTheLastWeight() {
        let stored = day(20_261_230, upcoming: [day(20_261_231), day(20_270_101)])
        let next = stored.rolled(to: 20_261_231)
        #expect(next?.upcoming?.map(\.dayKey) == [20_270_101])
        #expect(next?.lastWeightKg == 80)
        #expect(stored.rolled(to: 20_270_105) == nil)
    }

    /// Envoi d'une version d'avant (sans jours suivants) : toujours lu.
    @Test func olderPayloadStillDecodes() throws {
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(day(20_261_230))) as? [String: Any])
        object["upcoming"] = nil
        let decoded = try JSONDecoder().decode(WatchDay.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.upcoming == nil)
        #expect(decoded.dayKey == 20_261_230)
    }

    @Test func linksRoundTrip() throws {
        #expect(GlanceLink(try #require(GlanceLink.url(meal: meal(20_261_230, 2)))) == .meal(dayKey: 20_261_230, order: 2))
        #expect(GlanceLink(try #require(GlanceLink.url(meal: nil))) == .today)
        for bad in ["https://meal/1/2", "shreddish://meal/1", "shreddish://meal/a/b", "shreddish://autre"] {
            #expect(GlanceLink(try #require(URL(string: bad))) == nil)
        }
    }

    @Test func storeWritesOnlyRealChanges() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = GlanceStore(folder: folder)
        #expect(store.read() == nil)
        #expect(store.write(day(20_261_230)))
        var later = day(20_261_230)
        later.updatedAt = .now
        #expect(!store.write(later), "seule l'heure change")
        #expect(store.write(day(20_261_230, eaten: 500)))
        #expect(store.read()?.eatenKcal == 500)
        #expect(store.clear())
        #expect(store.read() == nil)
        #expect(!store.clear())
        #expect(!GlanceStore(folder: nil).write(day(20_261_230)))
    }
}
