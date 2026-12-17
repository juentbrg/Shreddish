package app.shreddish.core

import kotlin.test.Test
import kotlin.test.assertEquals

/** « D'où vient ta cible » : les lignes arrondies tombent juste sur chaque total affiché (`TargetLadderTests` iOS). */
class TargetLadderTest {
    private fun check(input: ProfileInput) {
        val targets = NutritionCalculator.targets(input)
        val ladder = targets.breakdown.ladder(targets.targetKcal, targets.floorApplied)
        assertEquals(ladder.tdee, ladder.bmr + ladder.activity + (ladder.exercise ?: 0) + (ladder.calibration ?: 0))
        assertEquals(ladder.target, ladder.tdee + ladder.goal + (ladder.floor ?: 0))
        assertEquals(targets.targetKcal, ladder.target)
        assertEquals(targets.bmr, ladder.bmr)
        assertEquals(targets.tdee, ladder.tdee)
    }

    @Test
    fun linesAddUpOnManyProfiles() {
        var weight = 45.0
        while (weight <= 130) {
            for (age in listOf(19, 33, 58)) for (goal in Goal.entries) for (sex in Sex.entries) {
                check(ProfileInput(sex, age, 172.5, weight, ActivityLevel.LIGHT, goal))
                check(ProfileInput(
                    sex, age, 168.0, weight, ActivityLevel.MODERATE, goal, dailyActivity = DailyActivity.ACTIVE,
                    training = TrainingLoad(4, 75, TrainingIntensity.INTENSE), tdeeAdjustmentKcal = -137.6,
                ))
            }
            weight += 7.3
        }
    }

    @Test
    fun apportionKeepsTotal() {
        assertEquals(listOf(1, 0), TargetLadder.apportion(listOf(0.5, 0.5), 1))
        assertEquals(listOf(100, 201, 301), TargetLadder.apportion(listOf(100.4, 200.7, 300.6), 602))
        assertEquals(listOf(-13, 6), TargetLadder.apportion(listOf(-12.6, 5.6), -7))
    }
}

/** Activité d'une personne du foyer sur l'échelle de l'onboarding (`MemberActivityTests` iOS). */
class MemberActivityTest {
    @Test
    fun rawRoundTripAndLegacy() {
        val value = MemberActivity(DailyActivity.ACTIVE, TrainingLoad(5, 45, TrainingIntensity.LIGHT))
        assertEquals(value, MemberActivity.of(value.raw))
        assertEquals(null, MemberActivity.of("moderate"))
        assertEquals(MemberActivity.legacy(ActivityLevel.SEDENTARY), MemberActivity.decode("sedentary"))
        assertEquals(value, MemberActivity.decode(value.raw))
    }

    @Test
    fun unchangedLegacyActivityIsKeptExactly() {
        for (level in ActivityLevel.entries) {
            val shown = MemberActivity.decode(level.raw)!!
            assertEquals(level.raw, MemberActivity.encode(shown, level.raw))
            val changed = shown.copy(training = shown.training.copy(sessionsPerWeek = if (shown.training.sessionsPerWeek == 0) 1 else 0))
            assertEquals(changed.raw, MemberActivity.encode(changed, level.raw))
            assertEquals(changed.raw, MemberActivity.encode(changed, null))
            assertEquals(changed.raw, MemberActivity.encode(changed, changed.raw))
        }
    }
}
