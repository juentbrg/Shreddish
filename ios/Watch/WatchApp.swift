import SwiftUI
import WatchKit

/// Apple Watch (spec 017, FR-1711) : repas du jour, mangé / sauté, pesée rapide. Données de l'iPhone.
@main
struct ShreddishWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            root.environment(delegate.store)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { delegate.store.refreshDay() }
        }
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        // Capture de la fiche App Store : pesée ouverte.
        if ProcessInfo.processInfo.arguments.contains("-demo-pesee") {
            NavigationStack { WeightEntryView(start: 78.4) }
        } else {
            TodayView()
        }
        #else
        TodayView()
        #endif
    }
}

/// Réveils en arrière-plan : journée envoyée par l'iPhone pour les complications (spec 036).
@MainActor
final class WatchDelegate: NSObject, WKApplicationDelegate {
    let store = WatchStore()

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if let wake = task as? WKWatchConnectivityRefreshBackgroundTask {
                store.hold(wake)
            } else {
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}
