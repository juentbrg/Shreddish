import Foundation
import ShreddishCore
import SwiftUI

/// Formats d'affichage dans la langue de l'appareil.
enum Format {
    /// Langue et région de l'appareil (spec 017, FR-1712).
    static var locale: Locale { .autoupdatingCurrent }

    static func kcal(_ value: Double) -> String {
        "\(printable(Int(value.rounded()).formatted(.number.locale(locale)))) kcal"
    }

    /// Espace fine insécable (milliers en français, « 36 % ») absente de DM Sans : sans glyphe, elle disparaissait
    /// (« 1842 kcal »). Remplacée par l'espace insécable, présente dans les deux polices.
    static func printable(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: "\u{00A0}")
    }

    static func grams(_ value: Double) -> String {
        "\(Int(value.rounded())) g"
    }

    /// « P 30 g · G 40 g · L 12 g » dans la langue de l'appareil (« E · KH · F » en allemand), comme `MacroLine`.
    static func macros(protein: String, carbs: String, fat: String) -> String {
        String(localized: "P \(protein) · G \(carbs) · L \(fat)")
    }

    /// Coût calculé par l'app (euros France, table Open Prices), converti dans la devise de l'utilisateur
    /// et recalé sur ses tickets (spec 024).
    @MainActor
    static func cost(_ franceAmount: Double) -> String {
        money(Prices.shared.level.local(franceAmount))
    }

    /// Montant déjà dans la devise de l'utilisateur : budget, ticket payé, comparaison de tickets.
    /// `whole` : sans centimes (raccourcis et bornes du budget).
    @MainActor
    static func money(_ localAmount: Double, whole: Bool = false) -> String {
        let style = FloatingPointFormatStyle<Double>.Currency(code: Prices.shared.level.region.currency).locale(locale)
        return printable(whole ? localAmount.formatted(style.precision(.fractionLength(0))) : localAmount.formatted(style))
    }

    /// Symbole de la devise de l'utilisateur (€, CHF).
    @MainActor
    static var currencySymbol: String {
        let code = Prices.shared.level.region.currency
        return code == "EUR" ? "€" : code
    }

    /// Symbole avant le montant dans la langue de l'appareil (« €60 » en anglais, « 60 € » en français) : champs de
    /// saisie alignés sur `money`.
    @MainActor
    static var currencyLeads: Bool {
        !(money(1, whole: true).first?.isNumber ?? true)
    }

    /// Prix France pas encore recalés hors de France : mention « estimation France » (spec 017, FR-1712).
    @MainActor
    static var pricesAreForeign: Bool {
        let level = Prices.shared.level
        return level.region.code != "FR" && level.region.code != "MC" && !level.isCalibrated
    }

    /// `signed` : signe écrit sauf pour zéro (« +5 % », « 0 % »). Vrai signe moins (U+2212) partout : « −20 % ».
    static func percent(_ value: Double, signed: Bool = false) -> String {
        let style = FloatingPointFormatStyle<Double>.Percent.percent.locale(locale).precision(.fractionLength(0))
        let text = signed ? value.formatted(style.sign(strategy: .always(includingZero: false))) : value.formatted(style)
        return minus(printable(text))
    }

    /// Écart signé collé au nombre : « +120 », « −455 », « 0 » (jamais « + 0 » ni « - 455 »).
    static func signed(_ value: Double, digits: Int = 0) -> String {
        let text = number(abs(value), digits: digits)
        guard text.contains(where: { $0.isNumber && $0 != "0" }) else { return text }
        return (value < 0 ? "\u{2212}" : "+") + text
    }

    /// Signe moins typographique (U+2212) à la place du trait d'union des formats système.
    static func minus(_ text: String) -> String {
        text.replacingOccurrences(of: "-", with: "\u{2212}")
    }

    /// Parts entières qui totalisent 100 % (plus grand reste) : jamais « 36 + 30 + 33 = 99 % ». Toutes nulles si rien.
    static func percentShares(_ values: [Double]) -> [Int] {
        let total = values.reduce(0, +)
        guard total > 0 else { return values.map { _ in 0 } }
        let exact = values.map { $0 / total * 100 }
        var shares = exact.map { Int($0.rounded(.down)) }
        let missing = 100 - shares.reduce(0, +)
        // Point manquant donné aux plus grands restes (à égalité, au premier).
        let order = exact.indices.sorted { exact[$0] - Double(shares[$0]) > exact[$1] - Double(shares[$1]) }
        for index in order.prefix(missing) { shares[index] += 1 }
        return shares
    }

    static func number(_ value: Double, digits: Int = 1) -> String {
        printable(value.formatted(.number.locale(locale).precision(.fractionLength(0...digits))))
    }

    /// Eau bue (spec 034) : « 1 250 ml ».
    static func ml(_ value: Int) -> String { "\(number(Double(value), digits: 0)) ml" }

    /// Eau en litres : « 1,25 L ».
    static func liters(_ ml: Int) -> String { "\(number(Double(ml) / 1000, digits: 2)) L" }

    /// Part courte : « ½ », « ¾ ».
    static func shortFraction(_ value: Double) -> String {
        switch value {
        case ..<0.3: "¼"
        case ..<0.6: "½"
        case ..<0.9: "¾"
        default: "1"
        }
    }

    /// Heure murale depuis des minutes après minuit : « 14:30 ».
    static func clock(minutes: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minutes / 60 % 24, minute: minutes % 60, second: 0, of: .now) ?? .now
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    }

    static func quantity(_ value: Double, unit: MeasureUnit) -> String {
        switch unit {
        case .g: value >= 1000 ? String(localized: "\(number(value / 1000, digits: 2)) kg") : "\(Int(value.rounded())) g"
        case .ml: value >= 1000 ? String(localized: "\(number(value / 1000, digits: 2)) l") : "\(Int(value.rounded())) ml"
        case .piece: String(localized: "× \(number(value))")
        }
    }

    /// Part d'un fruit ou légume : « ½ pièce », « 1 pièce », « 1 ½ pièce ».
    static func pieces(_ count: Double) -> String {
        let whole = Int(count)
        let half = count - Double(whole) >= 0.5
        let text = whole == 0 ? "½" : half ? "\(whole) ½" : "\(whole)"
        return String(localized: "\(text) pièce")
    }

    /// Paquets à acheter : « 2 × 400 g », « 1 × 1 kg + 1 × 500 g », « 1 × 12 », en vrac « 2 pièces en vrac (~220 g) »,
    /// ou la quantité au détail (specs 013, 020 et 027).
    static func packing(_ packing: Packing, quantity: Double, unit: MeasureUnit) -> String {
        if let pieces = packing.loosePieces {
            let weight = Self.quantity(packing.bought, unit: unit)
            return pieces == 1
                ? String(localized: "1 pièce en vrac (~\(weight))")
                : String(localized: "\(pieces) pièces en vrac (~\(weight))")
        }
        guard !packing.packs.isEmpty else { return Self.quantity(quantity, unit: unit) }
        return packing.packs.map { part in
            let pack = unit == .piece ? number(part.size) : Self.quantity(part.size, unit: unit)
            return String(localized: "\(part.count) × \(pack)")
        }.joined(separator: " + ")
    }

    /// `inSentence` : casse de la langue (« mardi » en français, « Tuesday » en anglais, « Dienstag » en allemand),
    /// sans majuscule forcée.
    static func day(_ day: LocalDay, calendar: Calendar, style: Date.FormatStyle? = nil, inSentence: Bool = false) -> String {
        let date = day.startDate(calendar: calendar)
        let format = style ?? Date.FormatStyle(date: .omitted, time: .omitted).weekday(.wide).day().month(.abbreviated)
        let text = date.formatted(format.locale(locale))
        return inSentence ? text : text.capitalizedFirst
    }

    /// « Jeu » pour le sélecteur de jours.
    static func weekdayShort(_ day: LocalDay) -> String {
        day.startDate(calendar: frenchCalendar)
            .formatted(Date.FormatStyle(date: .omitted, time: .omitted).weekday(.abbreviated).locale(locale))
            .replacingOccurrences(of: ".", with: "")
            .capitalizedFirst
    }

    /// « jeudi 12 novembre ».
    static func weekdayLong(_ day: LocalDay) -> String {
        day.startDate(calendar: frenchCalendar)
            .formatted(Date.FormatStyle(date: .omitted, time: .omitted).weekday(.wide).day().month(.wide).locale(locale))
    }

    /// « 15 nov. »
    static func shortDate(_ day: LocalDay) -> String {
        day.startDate(calendar: frenchCalendar)
            .formatted(Date.FormatStyle(date: .omitted, time: .omitted).day().month(.abbreviated).locale(locale))
    }

    /// Prochain jour de la semaine (1 = dimanche … 7 = samedi), strictement après `day`.
    static func next(weekday: Int, after day: LocalDay) -> LocalDay {
        let current = frenchCalendar.component(.weekday, from: day.startDate(calendar: frenchCalendar))
        let delta = (weekday - current + 7) % 7
        return day.adding(days: delta == 0 ? 7 : delta)
    }

    private static var frenchCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        return calendar
    }

    /// Plage courte, règle unique des dates d'une semaine (QA 2026-12-14) : « 12–18 déc. », « 28 nov. – 4 déc. »,
    /// « Dec 12 – 18 » (intervalle de la langue). Le jour en toutes lettres reste pour les phrases.
    static func shortRange(_ start: LocalDay, _ end: LocalDay) -> String {
        let calendar = frenchCalendar
        // À cheval sur deux années, le système ajoute l'année aux deux dates : « 29 déc. – 4 janv. » suffit.
        if start.year != end.year {
            let day = Date.FormatStyle(date: .omitted, time: .omitted).day().month(.abbreviated).locale(locale)
            return [start, end].map { $0.startDate(calendar: calendar).formatted(day) }.joined(separator: " – ")
        }
        let style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .day().month(.abbreviated)
        return (start.startDate(calendar: calendar)..<end.startDate(calendar: calendar)).formatted(style)
    }

    static func shortRange(_ plan: WeeklyPlan) -> String {
        shortRange(plan.startDay, plan.endDay)
    }

    /// Part d'un repas mangé : « Mangé en entier », « Mangé aux ¾ ».
    static func fraction(_ value: Double) -> String {
        switch value {
        case 0.75: String(localized: "Mangé aux ¾")
        case 0.5: String(localized: "Mangé à moitié")
        case 0.25: String(localized: "Mangé au ¼")
        default: String(localized: "Mangé en entier")
        }
    }

    /// « 1 portion », « 2,75 portions ».
    static func portion(_ value: Double) -> String {
        let count = number(value, digits: 2)
        return value > 1 ? String(localized: "\(count) portions") : String(localized: "\(count) portion")
    }

    /// « 19:30 » depuis des minutes après minuit.
    static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60 % 24, minutes % 60)
    }

    /// « 16 h 30 », « 16 h ».
    /// Durée courte : « 45 min », « 1 h 20 ».
    static func shortDuration(_ minutes: Int) -> String {
        minutes < 60 ? String(localized: "\(minutes) min") : duration(minutes)
    }

    /// Jour de la semaine en toutes lettres, minuscule : « lundi ».
    static func weekdayName(_ day: LocalDay) -> String {
        day.startDate(calendar: frenchCalendar).formatted(Date.FormatStyle(date: .omitted, time: .omitted).weekday(.wide).locale(locale))
    }

    static func duration(_ minutes: Int) -> String {
        minutes % 60 == 0 ? String(localized: "\(minutes / 60) h") : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }

    /// Analyse un nombre saisi avec virgule ou point.
    static func parse(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Libellés

extension Sex {
    var label: String { self == .male ? String(localized: "Homme") : String(localized: "Femme") }
}

extension ActivityLevel {
    var label: String {
        switch self {
        case .sedentary: String(localized: "Sédentaire")
        case .light: String(localized: "Légèrement actif")
        case .moderate: String(localized: "Modérément actif")
        case .active: String(localized: "Actif")
        case .veryActive: String(localized: "Très actif")
        }
    }

    var detail: String {
        switch self {
        case .sedentary: String(localized: "Bureau, peu ou pas de sport")
        case .light: String(localized: "Sport 1 à 3 fois par semaine")
        case .moderate: String(localized: "Sport 3 à 5 fois par semaine")
        case .active: String(localized: "Sport 6 à 7 fois par semaine")
        case .veryActive: String(localized: "Sport intense quotidien ou métier physique")
        }
    }
}

extension DailyActivity {
    var label: String {
        switch self {
        case .sedentary: String(localized: "Sédentaire")
        case .light: String(localized: "Peu actif")
        case .active: String(localized: "Actif")
        case .veryActive: String(localized: "Très actif")
        }
    }

    var detail: String {
        switch self {
        case .sedentary: String(localized: "Bureau, moins de 5 000 pas.")
        case .light: String(localized: "5 000 à 7 500 pas.")
        case .active: String(localized: "7 500 à 10 000 pas, ou souvent debout.")
        case .veryActive: String(localized: "Plus de 10 000 pas, ou métier physique.")
        }
    }
}

extension TrainingIntensity {
    var label: String {
        switch self {
        case .light: String(localized: "Légère")
        case .moderate: String(localized: "Modérée")
        case .intense: String(localized: "Intense")
        }
    }

    var detail: String {
        switch self {
        case .light: String(localized: "Yoga, mobilité, muscu légère.")
        case .moderate: String(localized: "Muscu classique, vélo, course tranquille.")
        case .intense: String(localized: "Muscu à l'échec, escalade, HIIT, combat.")
        }
    }
}

extension Diet {
    var label: String {
        switch self {
        case .vegetarian: String(localized: "Végétarien")
        case .vegan: String(localized: "Vegan")
        case .pescatarian: String(localized: "Pescétarien")
        case .halal: String(localized: "Halal")
        case .kosher: String(localized: "Casher")
        case .glutenFree: String(localized: "Sans gluten")
        case .lactoseFree: String(localized: "Sans lactose")
        }
    }
}

extension Goal {
    var label: String {
        switch self {
        case .cut: String(localized: "Sèche")
        case .bulk: String(localized: "Prise de masse")
        case .recomp: String(localized: "Recomposition")
        }
    }
}

extension MealType {
    var label: String {
        switch self {
        case .breakfast: String(localized: "Petit-déjeuner")
        case .lunch: String(localized: "Déjeuner")
        case .dinner: String(localized: "Dîner")
        case .snack: String(localized: "Collation")
        }
    }

    var symbol: String {
        switch self {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .dinner: "moon.stars"
        case .snack: "carrot"
        }
    }
}

extension Aisle {
    var label: String {
        switch self {
        case .fruitsLegumes: String(localized: "Fruits et légumes")
        case .viandePoisson: String(localized: "Viande et poisson")
        case .cremerie: String(localized: "Crèmerie")
        case .epicerie: String(localized: "Épicerie")
        case .surgeles: String(localized: "Surgelés")
        case .boulangerie: String(localized: "Boulangerie")
        case .autre: String(localized: "Autre")
        }
    }
}

// MARK: - Composants

/// Ligne kcal + macros compacte.
struct MacroLine: View {
    let macros: MacroTotals

    var body: some View {
        let protein = Format.grams(macros.proteinG)
        let carbs = Format.grams(macros.carbsG)
        let fat = Format.grams(macros.fatG)
        Text("\(Format.kcal(macros.kcal)) · P \(protein) · G \(carbs) · L \(fat)")
            .font(Theme.text(.footnote))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(
                "\(Format.kcal(macros.kcal)), protéines \(protein), glucides \(carbs), lipides \(fat)"
            )
    }
}

/// Badge d'avertissement (hors cible, hors budget).
struct WarningBadge: View {
    let text: String
    var systemImage = "exclamationmark.triangle.fill"

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(Theme.text(.caption, .semibold))
            .foregroundStyle(Theme.tomatoInk)
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.tomatoSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Avertissements de la dernière génération, sur toute la largeur ; action proposée (« Réduire le coût »).
struct WarningBanner: View {
    let text: String
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?
    /// Bouton fermer (bandeau du budget, 2026-12-15) ; `nil` : pas effaçable.
    var dismiss: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Label(text, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.text(.subheadline, .semibold))
                    .foregroundStyle(Theme.tomatoInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let dismiss { BannerCloseButton(action: dismiss, tint: Theme.tomatoInk) }
            }
            if let actionTitle, let action {
                Button(actionTitle, systemImage: "arrow.triangle.2.circlepath", action: action)
                    .buttonStyle(PillButtonStyle())
                    .accessibilityIdentifier("reduceCost")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tomatoSoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Information au ton neutre, effaçable (courses un peu au-dessus du budget mais sous le plafond, 2026-12-15) :
/// jamais en tomate, réservée aux alertes.
struct InfoBanner: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Label(text, systemImage: "info.circle.fill")
                .font(Theme.text(.subheadline))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("budgetInfoBanner")
            BannerCloseButton(action: dismiss, tint: Theme.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sky, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Croix d'un bandeau effaçable, cible de 44 points, libellé lu par VoiceOver.
private struct BannerCloseButton: View {
    let action: () -> Void
    let tint: Color

    var body: some View {
        Button(String(localized: "Masquer ce message"), systemImage: "xmark", action: action)
            .labelStyle(.iconOnly)
            .font(Theme.text(.subheadline, .semibold))
            .foregroundStyle(tint)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .buttonStyle(.plain)
            .accessibilityIdentifier("dismissBudgetNotice")
    }
}

/// Comparaison valeur / cible avec barre de progression.
struct TargetGauge: View {
    let title: String
    let value: Double
    let target: Double
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(LocalizedStringKey(title)).font(Theme.text(.subheadline))
                Spacer()
                Text("\(format(value)) / \(format(target))")
                    .font(Theme.text(.subheadline).monospacedDigit())
                    .foregroundStyle(Theme.muted)
            }
            let over = target > 0 && abs(value - target) / target > Totals.offTargetThreshold && value > target
            ProgressView(value: min(value, target * 1.5), total: max(target, 1))
                .tint(over ? Theme.tomato : Theme.success)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Bouton de suppression visible sur une ligne (en plus du balayage).
struct DeleteRowButton: View {
    /// Libellé lu par VoiceOver, phrase entière (« Supprimer la pesée »).
    let accessibility: String
    let action: () -> Void

    init(label: String, action: @escaping () -> Void) {
        self.init(accessibility: String(localized: "Supprimer \(label)"), action: action)
    }

    init(accessibility: String, action: @escaping () -> Void) {
        self.accessibility = accessibility
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill")
                .font(.title3)
                .foregroundStyle(Theme.tomato)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(accessibility)
    }
}

// MARK: - Clavier

extension View {
    /// Bouton « OK » au-dessus du clavier numérique (pas de touche retour sur le pavé décimal).
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .accessibilityIdentifier("keyboardDone")
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }
}
