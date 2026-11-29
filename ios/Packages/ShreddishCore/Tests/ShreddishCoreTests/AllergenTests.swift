import Foundation
import Testing
@testable import ShreddishCore

/// Allergies : familles des 14 allergènes UE, vérifiées sur tout le plat (garde-fous).
struct AllergenTests {
    func conflict(
        _ ingredients: [String], _ allergies: [String], dish: String = "Plat", steps: [String] = []
    ) -> String? {
        var dto = meal(name: dish, ingredients: ingredients.map { ingredient($0, 100) })
        dto.steps = steps
        return AllergyGuard.conflict(in: dto, allergies: allergies)?.food
    }

    @Test func categoryChipsCatchTheFoodsTheyCover() {
        #expect(conflict(["Amandes effilées", "Skyr"], ["Fruits à coque"]) == "Amandes effilées")
        #expect(conflict(["Skyr nature"], ["Lait"]) == "Skyr nature")
        #expect(conflict(["Emmental râpé"], ["Lait"]) == "Emmental râpé")
        #expect(conflict(["Spaghetti complets"], ["Gluten"]) == "Spaghetti complets")
        #expect(conflict(["Crevettes cuites"], ["Crustacés"]) == "Crevettes cuites")
        #expect(conflict(["Moules"], ["Mollusques"]) == "Moules")
        #expect(conflict(["Filet de cabillaud"], ["Poisson"]) == "Filet de cabillaud")
        #expect(conflict(["Mayonnaise"], ["Œufs"]) == "Mayonnaise")
        #expect(conflict(["Tahini"], ["Sésame"]) == "Tahini")
        #expect(conflict(["Tofu ferme"], ["Soja"]) == "Tofu ferme")
        #expect(conflict(["Beurre de cacahuète"], ["Arachide"]) == "Beurre de cacahuète")
    }

    @Test func compositeFoodsAreCaught() {
        #expect(conflict(["Pesto"], ["Fruits à coque"]) == "Pesto")
        #expect(conflict(["Sauce soja"], ["Gluten"]) == "Sauce soja")
        #expect(conflict(["Surimi"], ["Crustacés"]) == "Surimi")
        #expect(conflict(["Whey"], ["Lait"]) == "Whey")
        #expect(conflict(["Houmous"], ["Sésame"]) == "Houmous")
    }

    @Test func dishNameAndStepsAreChecked() {
        #expect(conflict(["Riz"], ["Arachide"], dish: "Poulet satay") == "Poulet satay")
        #expect(conflict(["Riz", "Poulet"], ["Sésame"], steps: ["Parsème de graines de sésame."])
            == "Parsème de graines de sésame.")
        // « au lieu de », « couteau », « julienne » : pas des aliments dans une étape.
        #expect(conflict(["Riz"], ["Poisson", "Mollusques"], steps: ["Coupe en julienne au couteau au lieu de râper."]) == nil)
    }

    @Test func plantAlternativesStayAllowedForMilkButNotForTheirOwnFamily() {
        #expect(conflict(["Lait de coco"], ["Lait"]) == nil)
        #expect(conflict(["Lait d'amande"], ["Lait"]) == nil)
        #expect(conflict(["Lait d'amande"], ["Fruits à coque"]) == "Lait d'amande")
        #expect(conflict(["Yaourt au soja"], ["Soja"]) == "Yaourt au soja")
        #expect(conflict(["Noix de coco râpée", "Noix de muscade"], ["Fruits à coque"]) == nil)
        // Sans lactose : protéines de lait toujours là.
        #expect(conflict(["Lait sans lactose"], ["Lait"]) == "Lait sans lactose")
        #expect(conflict(["Pain sans gluten"], ["Gluten"]) == nil)
    }

    @Test func wholeWordsOnly() {
        #expect(conflict(["Laitue", "Patate douce"], ["Lait", "Gluten"]) == nil)
        #expect(conflict(["Volaille"], ["Ail"]) == nil)
    }

    @Test func entriesInOtherLanguagesAndSpecificFoodsResolveToFamilies() {
        #expect(Allergen.families(for: "Peanuts") == [.peanuts])
        #expect(Allergen.families(for: "Milch") == [.milk])
        #expect(Allergen.families(for: "frutta a guscio") == [.treeNuts])
        #expect(Allergen.families(for: "amandes") == [.treeNuts])
        #expect(Allergen.families(for: "fruits de mer").isSuperset(of: [.crustaceans, .molluscs]))
        #expect(Allergen.families(for: "noix de coco").isEmpty)
        #expect(Allergen.families(for: "kiwi").isEmpty)
        #expect(conflict(["Fromage blanc"], ["dairy"]) == "Fromage blanc")
    }

    @Test func foodsOutsideTheFourteenStillMatchByWord() {
        #expect(conflict(["Kiwi", "Banane"], ["kiwi"]) == "Kiwi")
        #expect(conflict(["Banane"], ["kiwi"], steps: ["Ajoute le kiwi."]) == "Ajoute le kiwi.")
    }

    @Test func ciqualFoodIsCheckedWhenTheNameIsVague() throws {
        // Ingrédient au nom vague relié à un aliment Ciqual laitier : refusé pour le lait.
        let dairy = try #require(FoodCatalog.shared.foods.first { $0.group == 5 && $0.name.hasPrefix("Camembert") })
        var vague = ingredient("Spécialité du terroir", 30)
        vague.foodCode = dairy.code
        let dto = meal(name: "Assiette", ingredients: [vague])
        #expect(AllergyGuard.conflict(in: dto, allergies: ["Lait"])?.food == "Spécialité du terroir")
    }

    @Test func packagedProductsUseDeclaredAllergensAndTraces() {
        let milk = Set(["en:milk", "en:unknown"].compactMap(Allergen.openFoodFacts(tag:)))
        #expect(milk == [.milk])
        let declared = AllergyGuard.conflict(product: "Biscuit", allergens: milk, traces: [], allergies: ["Lait"])
        #expect(declared?.isTrace == false)
        let trace = AllergyGuard.conflict(product: "Barre céréales", allergens: [], traces: [.treeNuts], allergies: ["amande"])
        #expect(trace?.isTrace == true)
        #expect(AllergyGuard.conflict(product: "Pâte à tartiner aux noisettes", allergens: [], traces: [], allergies: ["Fruits à coque"]) != nil)
        #expect(AllergyGuard.conflict(product: "Eau minérale", allergens: [], traces: [], allergies: ["Lait"]) == nil)
    }

    @Test func eachChipResolvesToExactlyItsFamily() {
        let chips: [(String, Allergen)] = [
            ("Gluten", .gluten), ("Crustacés", .crustaceans), ("Œufs", .eggs), ("Poisson", .fish),
            ("Arachide", .peanuts), ("Soja", .soy), ("Lait", .milk), ("Fruits à coque", .treeNuts),
            ("Céleri", .celery), ("Moutarde", .mustard), ("Sésame", .sesame), ("Sulfites", .sulphites),
            ("Lupin", .lupin), ("Mollusques", .molluscs),
        ]
        for (chip, family) in chips { #expect(Allergen.families(for: chip) == [family], "\(chip)") }
    }

    @Test func kitchenWordsInStepsAreNotFoods() {
        let steps = [
            "Verse dans un moule à cake.", "Ajoute une noisette de beurre.", "Laisse former une croûte dorée.",
            "Travaille jusqu'à obtenir une pâte lisse.", "Sers avec du pain si tu veux.",
        ]
        let allergies = ["Mollusques", "Œufs", "Gluten", "Fruits à coque"]
        for step in steps { #expect(conflict(["Riz"], allergies, steps: [step]) == nil, "\(step)") }
        // Ingrédient réel toujours refusé.
        #expect(conflict(["Moules de bouchot"], ["Mollusques"]) == "Moules de bouchot")
        #expect(conflict(["Pâte brisée"], ["Gluten"]) == "Pâte brisée")
    }
}
