import ShreddishCore
import SwiftData
import SwiftUI

@main
struct ShreddishApp: App {
    @State private var model: AppModel
    private let container: ModelContainer
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system

    init() {
        let model = AppModel.live()
        _model = State(initialValue: model)
        container = ModelContainerFactory.make(inMemory: model.isUITest)
        model.notifications.attach(model: model, container: container)
        model.watch.attach(model: model, container: container)
        Theme.applyAppearance()
        // Catalogues Ciqual et prix chargés hors du fil principal (≈ 0,1 s), avant le premier calcul.
        Task.detached(priority: .utility) {
            _ = FoodCatalog.shared
            _ = PriceCatalog.shared
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.accent)
                .font(Theme.text())
                .foregroundStyle(Theme.ink)
                .preferredColorScheme(appearance.colorScheme)
                #if DEBUG
                .overlay {
                    if ProcessInfo.processInfo.arguments.contains("-previewGeneration") { WeekGenerationPreview() }
                }
                #endif
                .onAppear { appearance.apply() }
                .onChange(of: appearance) { _, new in new.apply() }
        }
        .modelContainer(container)
    }
}
