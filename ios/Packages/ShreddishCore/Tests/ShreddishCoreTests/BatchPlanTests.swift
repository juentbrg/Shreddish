import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// Spec 025 : réparation des liens et contenu calculé d'une session.
@MainActor
struct BatchPlanTests {
    func session(_ index: Int, day: Int) -> PrepSessionDTO {
        PrepSessionDTO(index: index, dayOffset: day, title: "Session \(index)", durationMinutes: 60, steps: ["Cuire"])
    }

    /// Empreinte enregistrée avec le déroulé : valeur fixe d'un lancement à l'autre (jamais `Hasher`, graine aléatoire).
    @Test func signatureHashIsStableAcrossLaunches() {
        var hash = BatchPlan.StableHash()
        hash.add(Data("ab".utf8))
        #expect(hash.value == 11_268_008_274_112_890_512)
    }

    @Test func mealsOutsideTheFridgeWindowAreUnlinked() throws {
        var week = try Fixture.week()
        week.prepSessions = [session(0, day: 1)]
        week.days[0].meals[1].prepSessionRef = 0 // avant la session
        week.days[1].meals[1].prepSessionRef = 0
        week.days[4].meals[1].prepSessionRef = 0 // 3 jours après : gardé
        week.days[5].meals[1].prepSessionRef = 0 // 4 jours après : retiré
        let (repaired, corrections) = BatchPlan.repair(week)
        #expect(repaired.days[0].meals[1].prepSessionRef == nil)
        #expect(repaired.days[1].meals[1].prepSessionRef == 0)
        #expect(repaired.days[4].meals[1].prepSessionRef == 0)
        #expect(repaired.days[5].meals[1].prepSessionRef == nil)
        #expect(corrections.count == 2)
        #expect(repaired.prepSessions.count == 1)
    }

    @Test func sessionWithOneMealIsDropped() throws {
        var week = try Fixture.week()
        week.prepSessions = [session(0, day: 0), session(1, day: 3)]
        week.days[0].meals[1].prepSessionRef = 0
        week.days[1].meals[3].prepSessionRef = 0
        week.days[3].meals[1].prepSessionRef = 1
        let (repaired, _) = BatchPlan.repair(week)
        #expect(repaired.prepSessions.map(\.index) == [0])
        #expect(repaired.days[3].meals[1].prepSessionRef == nil)
        #expect(BatchPlan.hasBatchMeal(repaired.days[0]))
        #expect(!BatchPlan.hasBatchMeal(repaired.days[3]))
    }

    @Test func contentFollowsTheCurrentMealsAndHousehold() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        var week = try Fixture.week()
        week.prepSessions = [session(0, day: 0)]
        week.days[0].meals[1].prepSessionRef = 0
        week.days[2].meals[3].prepSessionRef = 0
        let targets = try NutritionCalculator.targets(for: NutritionCalculatorTests.man)
        let start = LocalDay(year: 2026, month: 11, day: 23)
        let plan = try PlanStore.saveWeek(week, startDay: start, targets: targets, createdAt: .now, in: context)
        let session = try #require(plan.prepSessions.first)

        let single = BatchPlan.content(of: session, in: plan, portions: 1)
        #expect(single.meals.count == 2)
        #expect(single.day == start)
        #expect(single.lastDay == start.adding(days: 2))
        #expect(single.mealDays == [start, start.adding(days: 2)])
        #expect(!single.isWritten)
        let rice = try #require(single.ingredients.first)
        let double = BatchPlan.content(of: session, in: plan, portions: 2)
        #expect(double.ingredients.first { $0.key == rice.key }?.totalQuantity == rice.totalQuantity * 2)
        #expect(double.signature != single.signature)

        let response = PrepSessionResponse(
            durationMinutes: 75, steps: ["Préchauffer le four", "Cuire le riz"],
            meals: [.init(index: 0, steps: ["Réchauffer"]), .init(index: 1, steps: ["Réchauffer", "Servir"])]
        )
        BatchPlan.store(response, for: single, in: plan)
        let written = BatchPlan.content(of: try #require(plan.prepSessions.first), in: plan, portions: 1)
        #expect(written.isWritten)
        #expect(written.session.displayDuration == 75)
        #expect(written.meals[1].steps == ["Réchauffer", "Servir"])

        // Repas lié remplacé : déroulé à réécrire.
        written.meals[0].name = "Autre plat"
        #expect(!BatchPlan.content(of: try #require(plan.prepSessions.first), in: plan, portions: 1).isWritten)
    }

    /// FR-3313 (2026-12-20) : riz d'un repas mangé plus de 24 h après la session hors de « À préparer », cuit le jour même.
    @Test func riceEatenAfterADayIsNotPrepared() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        var week = try Fixture.week()
        week.prepSessions = [session(0, day: 0)]
        let rice = { (grams: Double) in
            IngredientDTO(name: "Riz cru", quantity: grams, unit: "g", aisle: .epicerie, costEur: 0.2, foodCode: 9119)
        }
        let chicken = IngredientDTO(name: "Blanc de poulet", quantity: 120, unit: "g", aisle: .viandePoisson, costEur: 1.5)
        week.days[0].meals[1].prepSessionRef = 0
        week.days[0].meals[1].ingredients = [rice(60), chicken]
        week.days[2].meals[3].prepSessionRef = 0
        week.days[2].meals[3].ingredients = [rice(70), chicken]
        let targets = try NutritionCalculator.targets(for: NutritionCalculatorTests.man)
        let plan = try PlanStore.saveWeek(week, startDay: LocalDay(year: 2026, month: 11, day: 23), targets: targets,
                                          createdAt: .now, in: context)
        let content = BatchPlan.content(of: try #require(plan.prepSessions.first), in: plan, portions: 2)
        #expect(content.riceSameDay == [1])
        #expect(content.ingredients.filter { RigidStarch.isRiceLine(key: $0.key) }.map(\.totalQuantity) == [120])
        #expect(content.ingredients.first { $0.name.localizedCaseInsensitiveContains("poulet") }?.totalQuantity == 480)
    }

    @Test func storedSessionsWithoutWrittenFieldStillDecode() throws {
        let legacy = #"[{"index":0,"dayOffset":1,"title":"Prep","durationMinutes":60,"steps":["Cuire"]}]"#
        let sessions = try JSONDecoder().decode([PrepSessionDTO].self, from: Data(legacy.utf8))
        #expect(sessions.first?.written == nil)
        #expect(sessions.first?.displaySteps == ["Cuire"])
    }
}
