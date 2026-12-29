#if DEBUG
import QuartzCore
import ShreddishCore
import SwiftData
import SwiftUI
import UIKit

/// Mesure de fluidité (`-mesure onglets,menu,defile,repas`) : l'app parcourt ses écrans seule et écrit, par parcours, les
/// images en retard et le temps de calcul du fil principal. Aucune donnée modifiée, sauf `repas` (démo seulement).
struct FrameProbe: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content.task {
            guard let runs = DemoData.argument("-mesure")?.split(separator: ",").map(String.init) else { return }
            try? await Task.sleep(for: .seconds(4))
            for run in runs { await measure(run) }
            print("MESURE fin")
            fflush(stdout)
        }
    }

    private func measure(_ run: String) async {
        let recorder = FrameRecorder()
        recorder.start()
        switch run {
        case "onglets", "onglets2":
            for tab in [AppModel.Tab.shopping, .recipes, .tracking, .meals] {
                model.select(tab)
                try? await Task.sleep(for: .milliseconds(900))
                print("MESURE   \(tab) : pire image \(Int(recorder.lap())) ms")
            }
        case "menu":
            for _ in 0..<2 {
                model.isAddMenuOpen = true
                try? await Task.sleep(for: .milliseconds(900))
                model.isAddMenuOpen = false
                try? await Task.sleep(for: .milliseconds(500))
            }
        case "defile":
            await scroll()
        case "defile-courses":
            model.select(.shopping)
            try? await Task.sleep(for: .milliseconds(1200))
            recorder.start()
            await scroll()
        case "couches":
            for tab in AppModel.Tab.allCases {
                model.select(tab)
                try? await Task.sleep(for: .milliseconds(1200))
                print("MESURE   \(tab) : \(Self.shadows())")
            }
        case "repas" where model.isUITest:
            let plans = (try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? []
            let day = PlanStore.journalDays(plans, today: model.today).first { $0.day == model.today }
            for meal in day?.sortedMeals ?? [] {
                meal.setStatus(.eaten, at: model.clock.now)
                try? await Task.sleep(for: .milliseconds(1000))
            }
        case "repos":
            try? await Task.sleep(for: .seconds(3))
        default: break
        }
        print("MESURE \(run) : \(recorder.stop())")
        fflush(stdout)
    }

    /// Défilement régulier de la page affichée, aller et retour, image par image.
    private func scroll() async {
        guard let view = Self.scrollView(in: UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first)
        else { return }
        let top = -view.adjustedContentInset.top
        let bottom = max(top, view.contentSize.height + view.adjustedContentInset.bottom - view.bounds.height)
        let start = CACurrentMediaTime(), length = 3.0
        while true {
            let part = (CACurrentMediaTime() - start) / length
            guard part < 1 else { break }
            view.contentOffset.y = top + (bottom - top) * (1 - abs(1 - 2 * part))
            try? await Task.sleep(for: .milliseconds(8))
        }
        view.contentOffset.y = top
    }

    /// Ombres et découpes de l'écran affiché ; sans contour connu, le système les recalcule d'après le contenu, à chaque image.
    private static func shadows() -> String {
        var total = 0, costly = 0, masks = 0, layers = 0
        func visit(_ layer: CALayer) {
            guard !layer.isHidden, layer.opacity > 0 else { return }
            layers += 1
            if layer.shadowOpacity > 0 {
                total += 1
                if layer.shadowPath == nil, layer.value(forKey: "shadowPathIsBounds") as? Bool != true { costly += 1 }
            }
            if layer.mask != nil || (layer.masksToBounds && layer.cornerRadius > 0) { masks += 1 }
            layer.sublayers?.forEach(visit)
        }
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first.map { visit($0.layer) }
        return "\(layers) couches, \(total) ombres dont \(costly) sans contour, \(masks) découpes"
    }

    private static func scrollView(in view: UIView?) -> UIScrollView? {
        guard let view, !view.isHidden else { return nil }
        if let found = view as? UIScrollView, found.window != nil, found.contentSize.height > found.bounds.height, found.bounds.height > 300 {
            return found
        }
        for child in view.subviews.reversed() { if let found = scrollView(in: child) { return found } }
        return nil
    }
}

/// Images du fil principal : un rappel par image attendue ; un écart de plus d'une image et demie est un retard.
@MainActor
private final class FrameRecorder: NSObject {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var gaps: [Double] = []
    private var lapped = 0
    private var cpu = 0.0
    private var began: CFTimeInterval = 0

    func start() {
        link?.invalidate()
        (last, gaps, lapped) = (0, [], 0)
        cpu = Self.threadTime()
        began = CACurrentMediaTime()
        link = CADisplayLink(target: self, selector: #selector(tick))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        link?.add(to: .main, forMode: .common)
    }

    /// Pire écart depuis le dernier relevé.
    func lap() -> Double {
        defer { lapped = gaps.count }
        return gaps.dropFirst(lapped).max() ?? 0
    }

    func stop() -> String {
        link?.invalidate()
        let busy = Self.threadTime() - cpu, wall = CACurrentMediaTime() - began
        let late = gaps.filter { $0 > 25 }
        let lost = late.reduce(0) { $0 + $1 - 16.7 }
        return String(
            format: "%d images, %d en retard (%.0f ms perdus, pire %.0f ms), fil principal %.0f ms sur %.0f",
            gaps.count, late.count, lost, gaps.max() ?? 0, busy, wall * 1000
        )
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        if last > 0 { gaps.append((now - last) * 1000) }
        last = now
    }

    /// Temps de calcul du fil principal, en millisecondes.
    private static func threadTime() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000 }
}
#endif
