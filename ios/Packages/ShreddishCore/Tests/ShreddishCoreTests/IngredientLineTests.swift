import Testing
@testable import ShreddishCore

/// Réponse compacte de l'IA : ingrédient en une ligne (spec 027).
struct IngredientLineTests {
    @Test func linesAreParsed() throws {
        let rice = try #require(IngredientLine.parse("Riz basmati cru | 80 g"))
        #expect(rice.name == "Riz basmati cru" && rice.quantity == 80 && rice.unit == "g" && rice.pieceG == nil)
        #expect(rice.aisle == .epicerie)
        let egg = try #require(IngredientLine.parse("Œuf | 2 piece (60 g)"))
        #expect(egg.unit == "piece" && egg.quantity == 2 && egg.pieceG == 60 && egg.grams == 120)
        let milk = try #require(IngredientLine.parse("Lait demi-écrémé | 200,5 ml"))
        #expect(milk.quantity == 200.5 && milk.unit == "ml" && milk.aisle == .cremerie)
        #expect(IngredientLine.parse("Banane | 1 pièce")?.unit == "piece")
        #expect(IngredientLine.parse("Haricots verts surgelés | 150 g")?.aisle == .surgeles)
        #expect(IngredientLine.parse("Poulet 150 g") == nil)
        #expect(IngredientLine.parse(" | 150 g") == nil)
    }

    @Test func formatRoundTrips() throws {
        for line in ["Riz basmati cru | 80 g", "Œuf | 2 piece (60 g)", "Huile d'olive | 7.5 ml"] {
            let parsed = try #require(IngredientLine.parse(line))
            #expect(IngredientLine.format(parsed) == line)
        }
    }

    @Test func schemaPatternMatchesFormattedLines() throws {
        let regex = try Regex(IngredientLine.pattern)
        for line in ["Riz basmati cru | 80 g", "Œuf | 2 piece (60 g)", "Lait | 200,5 ml"] {
            #expect(line.wholeMatch(of: regex) != nil, "\(line)")
        }
        #expect("Riz 80 g".wholeMatch(of: regex) == nil)
    }
}
