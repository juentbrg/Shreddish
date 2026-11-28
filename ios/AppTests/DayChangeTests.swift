import Foundation
import Observation
import ShreddishCore
import Testing
@testable import Shreddish

/// Horloge réglable : passage de minuit simulé.
final class MovableClock: AppClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    let calendar: Calendar

    init(_ date: Date, calendar: Calendar = .current) {
        current = date
        self.calendar = calendar
    }

    var now: Date { lock.withLock { current } }

    func advance(hours: Double) { lock.withLock { current = current.addingTimeInterval(hours * 3600) } }
}

/// Changement de jour : `today` suit l'horloge, les vues abonnées sont prévenues (bouton « + », jour visible).
@MainActor
struct DayChangeTests {
    @Test func midnightRefreshNotifiesObservers() {
        let calendar = Calendar.current
        let saturday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28))!
        let evening = calendar.date(bySettingHour: 23, minute: 50, second: 0, of: saturday)!
        let clock = MovableClock(evening, calendar: calendar)
        let model = AppModel(clock: clock, keyStore: InMemoryKeyStore(key: "sk"), transport: UITestAITransport(), isUITest: true)
        #expect(model.today == LocalDay(year: 2026, month: 11, day: 28))

        let notified = Flag()
        withObservationTracking { _ = model.today } onChange: { notified.set() }
        model.refreshDay()
        #expect(!notified.value, "même jour : aucune mise à jour")

        clock.advance(hours: 0.25)
        model.refreshDay()
        #expect(notified.value)
        #expect(model.today == LocalDay(year: 2026, month: 11, day: 29))
    }
}

/// Drapeau partagé entre fils.
final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false
    var value: Bool { lock.withLock { raised } }
    func set() { lock.withLock { raised = true } }
}
