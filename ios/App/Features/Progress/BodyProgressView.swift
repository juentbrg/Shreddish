import PhotosUI
import ShreddishCore
import SwiftData
import SwiftUI

extension MonthlyReport {
    /// Bilan des 30 derniers jours depuis la base. Tous les plannings, un seul exemplaire par jour (jour régénéré gardé
    /// aussi dans l'historique).
    static func make(
        today: LocalDay, weights: [WeightEntry], measurements: [BodyMeasurement], plans: [WeeklyPlan]
    ) -> MonthlyReport {
        make(
            today: today, weights: weights.map(\.point), measurements: measurements.map { (day: $0.day, waist: $0.waistCm) },
            meals: trackedMeals(plans: plans, through: today)
        )
    }
}

/// Suivi des progrès (spec 017, FR-1708) : bilan des 30 derniers jours, photos privées, mensurations.
struct BodyProgressView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.dayKey) var weights: [WeightEntry]
    @Query(sort: \BodyMeasurement.dayKey, order: .reverse) var measurements: [BodyMeasurement]
    @Query(sort: \ProgressPhoto.dayKey) var photos: [ProgressPhoto]
    @Query var plans: [WeeklyPlan]
    @Query var profiles: [Profile]
    @State private var addingMeasurement = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var photoFailed = false
    /// Photo comparée à la dernière ; la première par défaut.
    @State private var comparedID: PersistentIdentifier?
    @State private var deletingPhoto: ProgressPhoto?
    @State private var choosingShare = false
    @State private var shared: ProgressShare?
    @State private var isEditing = false

    private var report: MonthlyReport { .make(today: model.today, weights: weights, measurements: measurements, plans: plans) }

    var body: some View {
        SubPage("Mes progrès", subtitle: String(localized: "30 derniers jours"), art: "metre", spacing: 26) {
            figures
            photosSection
            measurementsSection
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { choosingShare = true } label: { BarLabel(title: "Partager", icon: "share") }
                    .tint(Theme.ink)
                    .accessibilityIdentifier("shareProgress")
            }
        }
        .sheet(isPresented: $addingMeasurement) { MeasurementSheet(last: measurements) }
        .sheet(isPresented: $choosingShare) {
            ShareProgressSheet(hasPhotos: photos.count > 1) { choice in
                Task {
                    // Carte ouverte une fois la feuille de choix partie.
                    try? await Task.sleep(for: .milliseconds(350))
                    shared = choice
                }
            }
        }
        .sheet(item: $shared) { choice in
            ShareCardSheet(title: String(localized: "Mes progrès"), card: ProgressShareCard(
                report: report, goal: profiles.first?.goal, today: model.today,
                before: choice == .photos ? shot(compared) : nil, after: choice == .photos ? shot(photos.last) : nil,
                showNumbers: choice == .numbers
            ))
        }
        .onChange(of: pickedPhoto) { Task { await savePhoto() } }
        .sheet(item: $deletingPhoto) { photo in
            ConfirmSheet(
                glyph: .icon("trash"), title: Text("Supprimer cette photo ?"), message: Text("Irréversible."), confirm: "Supprimer",
                confirmID: "confirmDeletePhoto"
            ) {
                withAnimation(Motion.snappy) { context.delete(photo) }
                try? context.save()
            }
        }
    }

    private var compared: ProgressPhoto? { photos.dropLast().first { $0.persistentModelID == comparedID } ?? photos.first }

    private func shot(_ photo: ProgressPhoto?) -> ShareShot? {
        guard let photo, let image = photo.imageData.flatMap(UIImage.init(data:)) else { return nil }
        return ShareShot(image: image, day: LocalDay(key: photo.dayKey))
    }

    // MARK: Bilan

    private var figures: some View {
        let report = report
        return HStack(spacing: 12) {
            figure("Poids", value: report.weightChange.map { "\(Format.signed($0, digits: 1)) kg" } ?? String(localized: "\(report.weighIns) pesées"))
            figure("Tour de taille", value: report.waistChange.map { "\(Format.signed($0, digits: 1)) cm" } ?? "—")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func figure(_ title: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
            Text(verbatim: value).font(Theme.display(29, .heavy, relativeTo: .title)).tracking(-0.7).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .marketCard(padding: 16)
        .accessibilityElement(children: .combine)
    }

    // MARK: Photos

    private var photosSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Photos") {
                HStack(spacing: 5) { Ico("lock", size: 16); Text("Privées") }.font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
            }
            if let first = compared {
                HStack(spacing: 12) {
                    photoTile(first, label: photos.count > 1 ? "Avant" : nil, fill: Theme.well)
                    if photos.count > 1, let last = photos.last { photoTile(last, label: "Maintenant", fill: Theme.leaf.soft) }
                }
            }
            if photos.count > 2 { photoStrip }
            if photoFailed {
                NoticeCard(palette: Theme.action, icon: "alert", message: String(localized: """
                    Photo illisible ou pas encore téléchargée d'iCloud. Ouvre-la dans Photos, puis réessaie.
                    """), dismiss: { withAnimation(Motion.snappy) { photoFailed = false } })
            }
            PhotosPicker(selection: $pickedPhoto, matching: .images) { IconText("Ajouter une photo", icon: "cam") }
                .buttonStyle(.market(.card))
                .accessibilityIdentifier("addProgressPhoto")
            NoteText("""
                Privées : gardées sur ton appareil (et sa sauvegarde iCloud si elle est activée), jamais envoyées à \
                l'IA. Même lumière et même pose à chaque fois.
                """)
                .padding(.horizontal, 4)
        }
    }

    private func photoTile(_ photo: ProgressPhoto, label: LocalizedStringKey?, fill: Color) -> some View {
        fill
            .overlay {
                if let data = photo.imageData, let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFill() }
            }
            .frame(height: 230)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(alignment: .topLeading) { if let label { caption(Text(label)) } }
            .overlay(alignment: .bottomLeading) { caption(Text(Format.shortDate(photo.day))) }
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .contextMenu {
                Button("Supprimer la photo", systemImage: "trash", role: .destructive) { deletingPhoto = photo }
            }
            .accessibilityElement()
            .accessibilityLabel("Photo du \(Format.day(photo.day, calendar: model.clock.calendar))")
    }

    /// Toutes les photos sauf la dernière : toucher pour comparer, appui long pour supprimer.
    private var photoStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(photos.dropLast()) { photo in
                    let isOn = photo.persistentModelID == compared?.persistentModelID
                    Button { withAnimation(Motion.snappy) { comparedID = photo.persistentModelID } } label: {
                        VStack(spacing: 4) {
                            Theme.well
                                .overlay {
                                    if let data = photo.imageData, let image = UIImage(data: data) {
                                        Image(uiImage: image).resizable().scaledToFill()
                                    }
                                }
                                .frame(width: 62, height: 82)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay {
                                    if isOn { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent, lineWidth: 3) }
                                }
                            Text(Format.shortDate(photo.day)).font(Theme.text(.caption)).foregroundStyle(Theme.muted)
                        }
                    }
                    .buttonStyle(PressableStyle())
                    .contextMenu {
                        Button("Supprimer la photo", systemImage: "trash", role: .destructive) { deletingPhoto = photo }
                    }
                    .accessibilityLabel("Photo du \(Format.day(photo.day, calendar: model.clock.calendar))")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -20)
    }

    private func caption(_ text: Text) -> some View {
        text.font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).frame(minHeight: 30).background(Theme.card, in: Capsule()).padding(10)
    }

    private func savePhoto() async {
        guard let item = pickedPhoto else { return }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
            pickedPhoto = nil
            withAnimation(Motion.snappy) { photoFailed = true }
            return
        }
        photoFailed = false
        // Réduite à 1600 px : assez pour comparer, légère pour iCloud.
        let jpeg = image.scaled(maxSide: 1600).jpegData(compressionQuality: 0.8) ?? data
        context.insert(ProgressPhoto(day: model.today, pose: "front", imageData: jpeg, createdAt: model.clock.now))
        try? context.save()
        pickedPhoto = nil
    }

    // MARK: Mensurations

    private var measurementsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Mensurations") {
                if let last = measurements.first { NoteText(Format.shortDate(last.day)) }
            }
            let known = Measure.allCases.filter { measure in measurements.contains { measure.value($0) != nil } }
            if !known.isEmpty {
                RowCard { ForEach(known, id: \.self) { latest($0) } }
            }
            Button { addingMeasurement = true } label: { IconText("Ajouter des mensurations", icon: "plus") }
                .buttonStyle(.market)
                .accessibilityIdentifier("addMeasurement")
            NoteText("Le matin, au même endroit, ruban à plat. Une fois par semaine suffit.").padding(.horizontal, 4)
            if !measurements.isEmpty { history }
        }
    }

    /// Dernière valeur et écart avec la précédente.
    private func latest(_ measure: Measure) -> some View {
        let values = measurements.compactMap(measure.value)
        return HStack(spacing: 10) {
            Text(measure.label).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
            if values.count > 1, abs(values[0] - values[1]) >= 0.05 {
                Text(verbatim: Format.signed(values[0] - values[1], digits: 1)).font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.muted)
            }
            Text(verbatim: "\(Format.number(values[0])) cm").font(Theme.display(19, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
        }
        .frame(minHeight: 54)
        .accessibilityElement(children: .combine)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHead("Historique", size: 21) {
                Button(isEditing ? "Terminé" : "Modifier") { withAnimation(Motion.snappy) { isEditing.toggle() } }
                    .font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.accent).frame(minHeight: 44)
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("editMeasurements")
            }
            RowCard {
                ForEach(measurements) { entry in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Format.day(entry.day, calendar: model.clock.calendar)).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                            NoteText(Self.summary(entry))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        if isEditing {
                            RoundButton("Supprimer", icon: "trash", kind: .clear, tint: Theme.radishInk) {
                                withAnimation(Motion.snappy) { context.delete(entry) }
                                try? context.save()
                            }
                            .padding(.trailing, -12)
                        }
                    }
                    .padding(.vertical, 10)
                }
            }
        }
        .padding(.top, 10)
    }

    static func summary(_ entry: BodyMeasurement) -> String {
        let parts: [(String, Double?)] = [
            (String(localized: "Tour de taille"), entry.waistCm), (String(localized: "Hanches"), entry.hipsCm),
            (String(localized: "Poitrine"), entry.chestCm), (String(localized: "Bras"), entry.armCm),
            (String(localized: "Cuisse"), entry.thighCm),
        ]
        return parts.compactMap { label, value in value.map { "\(label) \(Format.number($0)) cm" } }.joined(separator: " · ")
    }
}

/// Ce qui figure sur la carte partagée.
enum ProgressShare: String, Identifiable {
    case curve, numbers, photos
    var id: String { rawValue }
}

/// Choix de la carte à partager : courbe seule, chiffres ou photos.
private struct ShareProgressSheet: View {
    let hasPhotos: Bool
    let choose: (ProgressShare) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MarketSheet("Partager mes progrès") {
            RowCard {
                row(.curve, "Ma courbe seule", String(localized: "Sans échelle ni chiffre"), icon: "chart", palette: Theme.leaf)
                row(.numbers, "Avec mes chiffres", String(localized: "Poids et tour de taille"), icon: "target", palette: Theme.budget)
                if hasPhotos { row(.photos, "Avec mes photos", String(localized: "Avant et maintenant"), icon: "cam", palette: Theme.action) }
            }
            NoteText("Chiffres et photos n'apparaissent que si tu les choisis.").padding(.horizontal, 4)
        }
    }

    private func row(_ choice: ProgressShare, _ title: LocalizedStringKey, _ detail: String, icon: String, palette: MacroPalette) -> some View {
        Button {
            dismiss()
            choose(choice)
        } label: {
            MarketRow(title: Text(title), detail: detail) {
                Ico(icon, size: 21).foregroundStyle(palette.ink).frame(width: 42, height: 42)
                    .background(palette.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } trailing: { RowChevron() }
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("share-\(choice.rawValue)")
    }
}

extension UIImage {
    /// Image réduite pour que son plus grand côté fasse au plus `maxSide` points.
    func scaled(maxSide: CGFloat) -> UIImage {
        let ratio = min(1, maxSide / max(size.width, size.height))
        guard ratio < 1 else { return self }
        let target = CGSize(width: size.width * ratio, height: size.height * ratio)
        return UIGraphicsImageRenderer(size: target).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
