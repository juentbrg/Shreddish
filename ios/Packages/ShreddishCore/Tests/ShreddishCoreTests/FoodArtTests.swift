import Foundation
import Testing
@testable import ShreddishCore

/// Dessin des aliments (spec 035) : chaque produit de la table de prix a un vrai dessin, jamais le repli.
struct FoodArtTests {
    static let files: Set<String> = {
        let folder = SharedRulesTests.root.appending(path: "illustrations/food")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path())) ?? []
        return Set(names.filter { $0.hasSuffix(".svg") }.map { String($0.dropLast(4)) })
    }()

    @Test func everyArtHasADrawing() {
        let used = Set(FoodArt.words.map(\.art)).union(Aisle.allCases.map { FoodArt.fallback($0) }).union(FoodArt.condiments)
        #expect(used.subtracting(Self.files).isEmpty)
    }

    /// Un mot-clé n'appartient qu'à un dessin.
    @Test func keywordsAreUnique() {
        let all = FoodArt.words.flatMap(\.words).map(FoodArt.normalized)
        #expect(Set(all).count == all.count, "\(Dictionary(grouping: all) { $0 }.filter { $1.count > 1 }.keys)")
    }

    @Test func everyPricedProductIsDrawn() {
        let missing = PriceCatalog.shared.productsById.values.map(\.label).filter { FoodArt.match($0) == nil }
        #expect(missing.isEmpty, "\(missing)")
    }

    @Test(arguments: [
        ("Pommes de terre", "patate"), ("Pommes", "pomme"), ("Filet de poulet", "dinde"), ("Cuisses de poulet", "poulet"),
        ("Beurre de cacahuète", "beurrecac"), ("Lait de coco", "lait"), ("Haricots verts", "haricotvert"),
        ("Chocolat noir 70 %", "chocolat"), ("Huile d'olive", "huile"), ("Œufs", "oeufs"), ("Skyr nature", "skyr"),
        ("Farine de pois chiches", "farine"), ("Sauce tomate", "coulis"), ("Pâtes complètes", "pates"),
        ("Fruits rouges surgelés", "fraise"), ("Maïs en conserve", "mais"), ("Riz basmati", "riz"), ("Graines de courge", "graines"),
        ("Ail en poudre", "epices"), ("Pain au chocolat", "croissant"), ("Radis roses", "radis"), ("Blancs d'œufs", "oeufs"),
        ("Jus d'orange", "jus"), ("Feuilles de laurier", "herbes"),
    ])
    func namesPickTheirDrawing(_ name: String, _ art: String) {
        #expect(FoodArt.art(for: name) == art)
    }

    @Test func unknownNamesFallBackToTheAisle() {
        #expect(FoodArt.art(for: "Zorglub", aisle: .fruitsLegumes) == "legumes")
        #expect(FoodArt.art(for: "Zorglub") == "plat")
    }

    @Test func mealShowsFoodsOfItsNameThenTheHeaviestWithoutCondiments() {
        func line(_ name: String, _ quantity: Double, _ unit: String = "g") -> IngredientDTO {
            IngredientDTO(name: name, quantity: quantity, unit: unit, aisle: .epicerie, costEur: 0)
        }
        let foods = [line("Huile d'olive", 10, "ml"), line("Riz basmati", 70), line("Filet de poulet", 180), line("Brocoli", 250), line("Tomate", 60)]
        #expect(FoodArt.meal(name: "Poulet, riz", ingredients: foods) == ["dinde", "riz", "brocoli"])
        #expect(FoodArt.meal(name: "Assiette complète", ingredients: foods) == ["brocoli", "dinde", "riz"])
        #expect(FoodArt.cited(in: "Cuis le riz, puis ajoute le poulet.", ingredients: foods) == ["riz", "dinde"])
        #expect(FoodArt.cited(in: "Sers chaud.", ingredients: foods).isEmpty)
        #expect(FoodArt.meal(name: "Pizza du vendredi", ingredients: []) == ["pizza"])
        #expect(FoodArt.meal(name: "Café", ingredients: [line("Café", 10)]) == ["cafe"])
    }
}
