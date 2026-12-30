import ShreddishCore
import SwiftData
import SwiftUI

@main
struct ShreddishApp: App {
    @State private var model: AppModel
    /// `nil` : base illisible, écran de reprise (spec 032 S-13).
    @State private var container: ModelContainer?
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system

    init() {
        let model = AppModel.live()
        _model = State(initialValue: model)
        _container = State(initialValue: Self.openStore(for: model))
        Theme.applyAppearance()
        // Catalogues Ciqual et prix chargés hors du fil principal (≈ 0,1 s), avant le premier calcul.
        Task.detached(priority: .utility) {
            _ = FoodCatalog.shared
            _ = PriceCatalog.shared
        }
    }

    /// Ouvre la base et y branche notifications et montre ; `nil` si elle ne s'ouvre pas.
    @MainActor
    private static func openStore(for model: AppModel) -> ModelContainer? {
        guard let container = try? ModelContainerFactory.make(inMemory: model.isUITest) else { return nil }
        model.notifications.attach(model: model, container: container)
        model.watch.attach(model: model, container: container)
        model.hydration.attach(model: model, container: container)
        model.cloud.attach(model: model, container: container)
        return container
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let container {
                    RootView().modelContainer(container)
                } else {
                    StoreErrorView { container = Self.openStore(for: model) }
                }
            }
                .environment(model)
                .tint(Theme.accent)
                .font(Theme.text())
                .foregroundStyle(Theme.ink)
                // Texte jusqu'à 235 % (200 % exigés, WCAG 1.4.4) ; au-delà, les mots longs seraient coupés.
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                .preferredColorScheme(appearance.colorScheme)
                #if DEBUG
                .overlay {
                    if ProcessInfo.processInfo.arguments.contains("-previewGeneration") { WeekGenerationPreview() }
                }
                #endif
                .onAppear { appearance.apply() }
                .onChange(of: appearance) { _, new in new.apply() }
        }
    }
}
