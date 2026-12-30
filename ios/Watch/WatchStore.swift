import Foundation
import Observation
import WatchConnectivity
import WatchKit
import WidgetKit

/// Journée reçue de l'iPhone (gardée hors ligne, partagée avec les complications) et actions renvoyées.
@MainActor
@Observable
final class WatchStore: NSObject {
    /// Dernier envoi de l'iPhone, jours suivants compris (spec 036).
    private var day: WatchDay?
    private var todayKey = WatchDay.key(of: .now, calendar: .current)
    private let session: WCSession? = WCSession.isSupported() ? .default : nil
    @ObservationIgnored private let glances = GlanceStore()
    /// Réveils du système tenus ouverts tant que l'envoi de l'iPhone n'est pas arrivé.
    @ObservationIgnored private var wakes: [WKWatchConnectivityRefreshBackgroundTask] = []

    override init() {
        super.init()
        day = glances.read()
        // Journée de démonstration (captures, simulateur sans iPhone) ; Debug seulement (spec 032 S-11).
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") { store(Self.demo) }
        #endif
        session?.delegate = self
        session?.activate()
    }

    /// Journée d'aujourd'hui : reçue ce jour, ou d'avance un jour précédent.
    var today: WatchDay? { day?.rolled(to: todayKey) }

    /// Retour dans l'app : jour peut-être changé.
    func refreshDay() {
        let key = WatchDay.key(of: .now, calendar: .current)
        if key != todayKey { todayKey = key }
    }

    /// Réveil en arrière-plan : fini une fois la journée reçue.
    func hold(_ wake: WKWatchConnectivityRefreshBackgroundTask) {
        wakes.append(wake)
        finishWakes()
    }

    private func finishWakes() {
        guard let session, session.activationState == .activated, !session.hasContentPending else { return }
        for wake in wakes { wake.setTaskCompletedWithSnapshot(false) }
        wakes = []
    }

    #if DEBUG
    static var demo: WatchDay {
        let key = WatchDay.key(of: .now, calendar: .current)
        return WatchDay(
            dayKey: key,
            meals: [
                .init(dayKey: key, order: 0, time: "08:00", typeLabel: "Petit-déjeuner", name: "Porridge", kcal: 567, proteinG: 43,
                      status: "eaten", type: "breakfast", arts: ["avoine", "blanc", "banane"]),
                .init(dayKey: key, order: 1, time: "12:30", typeLabel: "Déjeuner", name: "Poulet, riz et brocolis", kcal: 425, proteinG: 46,
                      status: "planned", type: "lunch", arts: ["poulet", "riz", "brocoli"]),
                .init(dayKey: key, order: 2, time: "17:00", typeLabel: "Collation", name: "Skyr et amandes", kcal: 427, proteinG: 32,
                      status: "planned", type: "snack", arts: ["skyr", "amandes", "pomme"]),
                .init(dayKey: key, order: 3, time: "20:00", typeLabel: "Dîner", name: "Omelette", kcal: 400, proteinG: 39,
                      status: "planned", type: "dinner", arts: ["oeuf", "patate", "oignon"]),
            ],
            targetKcal: 1819, targetProteinG: 160, eatenKcal: 567, eatenProteinG: 43, lastWeightKg: 78.4,
            weighedToday: false, updatedAt: .now
        )
    }
    #endif

    func setStatus(_ meal: WatchDay.Meal, _ status: String) {
        let newStatus = meal.status == status ? "planned" : status
        update { day in
            guard let index = day.meals.firstIndex(where: { $0.id == meal.id }) else { return }
            let sign = newStatus == "eaten" ? 1 : (meal.status == "eaten" ? -1 : 0)
            day.eatenKcal += sign * meal.kcal
            day.eatenProteinG += sign * meal.proteinG
            day.meals[index].status = newStatus
        }
        send(.mealStatus(dayKey: meal.dayKey, order: meal.order, status: newStatus))
    }

    func logWeight(_ kg: Double) {
        update { day in
            day.lastWeightKg = kg
            day.weighedToday = true
        }
        send(.weight(kg: kg, dayKey: today?.dayKey))
    }

    private func update(_ change: (inout WatchDay) -> Void) {
        guard var current = today else { return }
        change(&current)
        store(current)
    }

    private func store(_ new: WatchDay) {
        day = new
        if glances.write(new) { WidgetCenter.shared.reloadAllTimelines() }
    }

    /// Envoi de l'iPhone, gardé seulement s'il est plus récent : l'ancien, relu à chaque lancement, effacerait un repas
    /// coché sur la montre et pas encore transmis.
    private func receive(_ new: WatchDay?) {
        if let new, new.updatedAt > day?.updatedAt ?? .distantPast { store(new) }
        refreshDay()
        finishWakes()
    }

    /// Message direct si l'iPhone est joignable, sinon file d'attente livrée plus tard.
    private func send(_ action: WatchAction) {
        guard let session else { return }
        if session.isReachable {
            session.sendMessage(action.encoded(), replyHandler: nil) { _ in session.transferUserInfo(action.encoded()) }
        } else {
            session.transferUserInfo(action.encoded())
        }
    }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        let day = WatchDay.decode(session.receivedApplicationContext)
        Task { @MainActor in self.receive(day) }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let day = WatchDay.decode(context)
        Task { @MainActor in self.receive(day) }
    }

    /// Envoi prioritaire quand une complication est sur le cadran.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let day = WatchDay.decode(userInfo)
        Task { @MainActor in self.receive(day) }
    }
}
