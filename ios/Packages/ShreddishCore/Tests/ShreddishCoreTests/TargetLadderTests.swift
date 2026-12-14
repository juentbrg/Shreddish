import Testing
@testable import ShreddishCore

/// « D'où vient ta cible » : les lignes arrondies tombent juste sur chaque total affiché (QA 2026-12-14).
struct TargetLadderTests {
    private static func check(_ input: ProfileInput) throws {
        let targets = try NutritionCalculator.targets(for: input)
        let ladder = targets.breakdown.ladder(targetKcal: targets.targetKcal, floorApplied: targets.floorApplied)
        let up = ladder.bmr + ladder.activity + (ladder.exercise ?? 0) + (ladder.calibration ?? 0)
        #expect(up == ladder.tdee)
        #expect(ladder.tdee + ladder.goal + (ladder.floor ?? 0) == ladder.target)
        #expect(ladder.target == targets.targetKcal)
        #expect(ladder.bmr == targets.bmr)
        #expect(ladder.tdee == targets.tdee)
    }

    @Test func linesAddUpOnManyProfiles() throws {
        for weight in stride(from: 45.0, through: 130, by: 7.3) {
            for age in [19, 33, 58] {
                for goal in Goal.allCases {
                    for sex in Sex.allCases {
                        try Self.check(ProfileInput(
                            sex: sex, age: age, heightCm: 172.5, weightKg: weight, activity: .light, goal: goal
                        ))
                        try Self.check(ProfileInput(
                            sex: sex, age: age, heightCm: 168, weightKg: weight, activity: .moderate, goal: goal,
                            dailyActivity: .active,
                            training: TrainingLoad(sessionsPerWeek: 4, minutesPerSession: 75, intensity: .intense),
                            tdeeAdjustmentKcal: -137.6
                        ))
                    }
                }
            }
        }
    }

    @Test func apportionKeepsTotal() {
        #expect(TargetLadder.apportion([0.5, 0.5], total: 1) == [1, 0])
        #expect(TargetLadder.apportion([100.4, 200.7, 300.6], total: 602) == [100, 201, 301])
        #expect(TargetLadder.apportion([-12.6, 5.6], total: -7) == [-13, 6])
    }
}
