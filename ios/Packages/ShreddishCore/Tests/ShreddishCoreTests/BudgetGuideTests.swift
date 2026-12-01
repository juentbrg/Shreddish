import Foundation
import Testing
@testable import ShreddishCore

/// Repères de budget (spec 027, FR-2707 à FR-2709) sur le vrai catalogue.
struct BudgetGuideTests {
    /// Sèche, 86,8 kg : 2 222 kcal, 174 g de protéines.
    let targets = MacroTotals(kcal: 2222, proteinG: 174, carbsG: 222, fatG: 69)

    @Test func proteinsAreSortedAndPremiumOnesAreAboveATightCeiling() {
        let guide = BudgetGuide.make(targets: targets)
        let ceiling = guide.proteinCeiling(dailyBudgetEur: 55.0 / 7)
        print("Protéines :", guide.proteins.map { "\($0.name) \($0.eurPer100gProtein)" })
        print("Minimum 7 j :", guide.minimumEur(days: 7), "plafond 55 € :", ceiling)
        #expect(guide.proteins.map(\.eurPer100gProtein) == guide.proteins.map(\.eurPer100gProtein).sorted())
        let premium = ["saumon", "filet mignon", "cabillaud", "crevette", "steak"]
        for item in guide.proteins where premium.contains(where: { item.name.localizedCaseInsensitiveContains($0) }) {
            #expect(item.eurPer100gProtein > ceiling, "\(item.name) sous le plafond d'un budget serré")
        }
        #expect(guide.proteins.filter { $0.eurPer100gProtein <= ceiling }.count >= 4)
        #expect((45...80).contains(guide.minimumEur(days: 7)))
        #expect(guide.proteins.filter { $0.lean && $0.eurPer100gProtein <= ceiling }.count >= 2)
        // Budget large : plus de sources permises, jamais sous les moins chères.
        #expect(guide.proteinCeiling(dailyBudgetEur: 150.0 / 7) > ceiling)
        #expect(guide.proteinCeiling(dailyBudgetEur: 1) > guide.proteins[0].eurPer100gProtein)
    }

    @Test func exclusionsAndDietsAreRespected() {
        let guide = BudgetGuide.make(targets: targets, excluded: ["lentilles"], diets: [.vegetarian])
        let names = guide.proteins.map(\.name)
        #expect(!names.contains { $0.localizedCaseInsensitiveContains("lentille") })
        #expect(!names.contains { $0.localizedCaseInsensitiveContains("poulet") || $0.localizedCaseInsensitiveContains("porc") })
    }

    /// Les noms envoyés à l'IA retombent sur le même produit et le même prix (aller-retour).
    @Test func guideNamesResolveToTheirPrice() {
        let guide = BudgetGuide.make(targets: targets)
        for item in guide.proteins {
            let ingredient = IngredientDTO(name: item.name, quantity: 100, unit: "g", aisle: .epicerie, costEur: 0)
            #expect(PriceCatalog.shared.purchase(for: ingredient) != nil, "\(item.name) introuvable")
        }
    }
}
