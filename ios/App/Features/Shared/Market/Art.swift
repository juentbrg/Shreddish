import ShreddishCore
import SwiftUI
import UIKit

/// Dessins vectoriels tracés une fois par taille, puis réutilisés tels quels par toutes les pages : retracés à chaque affichage et à
/// chaque image d'une animation, ils faisaient l'essentiel du calcul.
@MainActor
enum Drawings {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 48 << 20
        return cache
    }()

    /// Dessin centré dans un carré de `side` points.
    static func image(_ name: String, side: CGFloat, scale: CGFloat) -> UIImage {
        let pixels = max(1, (side * scale).rounded(.up)), key = "\(name)|\(pixels)|\(scale)" as NSString
        if let known = cache.object(forKey: key) { return known }
        guard let vector = UIImage(named: name), vector.size.width > 0, vector.size.height > 0 else { return UIImage() }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let box = CGSize(width: pixels / scale, height: pixels / scale)
        let fit = min(box.width / vector.size.width, box.height / vector.size.height)
        let size = CGSize(width: vector.size.width * fit, height: vector.size.height * fit)
        let image = UIGraphicsImageRenderer(size: box, format: format).image { _ in
            vector.draw(in: CGRect(origin: CGPoint(x: (box.width - size.width) / 2, y: (box.height - size.height) / 2), size: size))
        }.withRenderingMode(vector.renderingMode)
        cache.setObject(image, forKey: key, cost: Int(pixels * pixels) * 4)
        return image
    }
}

/// Dessin d'un aliment ou d'un objet du marché (`shared/illustrations/food`, spec 035). Décoratif : jamais lu.
struct FoodImage: View {
    let name: String
    var size: CGFloat = 44
    @Environment(\.displayScale) private var displayScale

    init(_ name: String, size: CGFloat = 44) {
        self.name = name
        self.size = size
    }

    var body: some View {
        Image(uiImage: Drawings.image("Food/\(name)", side: size, scale: displayScale))
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Pictogramme au trait (`shared/illustrations/icon`), teinté par `foregroundStyle` ; suit la taille de texte.
struct Ico: View {
    let name: String
    var size: CGFloat = 22
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @Environment(\.displayScale) private var displayScale

    init(_ name: String, size: CGFloat = 22) {
        self.name = name
        self.size = size
    }

    var body: some View {
        let side = size * min(max(scale, 1), 1.5)
        Image(uiImage: Drawings.image("Ico/\(name)", side: side, scale: displayScale))
            .resizable()
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

/// Tuile carrée colorée avec un dessin ou un pictogramme.
struct ArtTile: View {
    enum Glyph {
        case food(String)
        case icon(String)
    }

    let glyph: Glyph
    var palette: MacroPalette = Theme.budget
    var size: CGFloat = 44

    var body: some View {
        Group {
            switch glyph {
            case .food(let name): FoodImage(name, size: size * 0.72)
            case .icon(let name): Ico(name, size: size * 0.5).foregroundStyle(palette.ink)
            }
        }
        .frame(width: size, height: size)
        .background(palette.soft, in: RoundedRectangle(cornerRadius: size * 0.34, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Deux aliments qui se chevauchent (repas, recette).
struct PairArt: View {
    let arts: [String]
    var size: CGFloat = 54

    var body: some View {
        ZStack {
            if arts.count < 2 {
                FoodImage(arts.first ?? "plat", size: size * 0.66)
            } else {
                FoodImage(arts[0], size: size * 0.6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(size * 0.07)
                FoodImage(arts[1], size: size * 0.56)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(size * 0.05)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Tuile d'un repas : ses deux aliments principaux sur la teinte du moment.
struct MealArtTile: View {
    let type: MealType
    let arts: [String]
    var size: CGFloat = 54

    var body: some View {
        PairArt(arts: arts, size: size)
            .background(type.palette.soft, in: RoundedRectangle(cornerRadius: size * 0.34, style: .continuous))
    }
}

extension Meal {
    /// Dessins du repas (`FoodArt`), les plus lourds d'abord. Lecture mémorisée : une carte est redessinée souvent.
    @MainActor func arts(_ limit: Int = 3) -> [String] {
        ArtMemo.shared.arts(name: name, data: ingredientsData, limit: limit) { ingredients }
    }
}

extension SavedRecipe {
    @MainActor func arts(_ limit: Int = 3) -> [String] {
        ArtMemo.shared.arts(name: name, data: ingredientsData, limit: limit) { dto.ingredients }
    }
}

/// Dessins déjà calculés, par contenu d'ingrédients.
@MainActor
final class ArtMemo {
    static let shared = ArtMemo()
    private var values: [Int: [String]] = [:]

    func arts(name: String, data: Data, limit: Int, ingredients: () -> [IngredientDTO]) -> [String] {
        var hasher = Hasher()
        hasher.combine(name)
        hasher.combine(data)
        hasher.combine(limit)
        let key = hasher.finalize()
        if let known = values[key] { return known }
        let arts = FoodArt.meal(name: name, ingredients: ingredients(), limit: limit)
        if values.count > 2000 { values.removeAll() }
        values[key] = arts
        return arts
    }
}

/// Nom dessiné de l'app (spec 040), rose et tranché ; lu « Shreddish ».
struct Wordmark: View {
    var height: CGFloat = 40

    var body: some View {
        Image("Wordmark").resizable().scaledToFit().frame(height: height).accessibilityLabel(Text(verbatim: "Shreddish"))
    }
}

extension MealType {
    /// Teinte du moment : jaune, vert, orange, prune.
    var palette: MacroPalette {
        switch self {
        case .breakfast: Theme.carbs
        case .lunch: Theme.leaf
        case .snack: Theme.protein
        case .dinner: Theme.plum
        }
    }
}

extension Theme {
    /// Réussite, déjeuner.
    static let leaf = MacroPalette(soft: successSoft, ink: success, bar: Color(light: 0x3B9157, dark: 0x6CC084))
    /// Action, alerte.
    static let action = MacroPalette(soft: radishSoft, ink: radishInk, bar: accent)
    /// Budget, écarts, conseils.
    static let budget = MacroPalette(soft: wheat, ink: wheatInk, bar: carbs.bar)
    /// Creux neutre : contrôles, pistes, boutons calmes.
    static let neutral = MacroPalette(soft: well, ink: ink, bar: muted)
    static let well = Color(light: 0xEDE7DA, dark: 0x2A2E2B)
    /// Segment choisi : plus clair que le creux, la nuit aussi.
    static let segment = Color(light: 0xFFFFFF, dark: 0x4A514C)
    /// Vague du verre d'eau.
    static let wave = Color(light: 0x6FA3DC, dark: 0x38648F)
    /// Coche posée : assez foncée pour un trait blanc.
    static let check = Color(hex: 0x2E7A46)
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

extension MealType {
    /// Libellé court pour un choix sur une ligne.
    var shortLabel: String { self == .breakfast ? String(localized: "Petit-déj") : label }
}
