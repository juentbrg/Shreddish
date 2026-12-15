package app.shreddish.data

import app.shreddish.core.ActivityLevel
import app.shreddish.core.MemberActivity
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate

/** Ancien membre ré-enregistré sans toucher à l'activité : valeur, kcal et portion inchangés (`MemberActivityTests` iOS). */
class HouseholdTest {
    @Test
    fun unchangedLegacyActivityKeepsKcalAndPortion() {
        val today = LocalDate.of(2026, 12, 14)
        for (level in ActivityLevel.entries) {
            val member = MemberEntity(
                name = "Léa", sexRaw = "female", birthEpochDay = today.minusYears(30).toEpochDay(), heightCm = 165.0, weightKg = 60.0,
                activityRaw = level.raw, goalRaw = "recomp",
            )
            val before = member.targets(today)!!
            // Formulaire : activité affichée puis enregistrée telle quelle.
            val saved = member.copy(activityRaw = MemberActivity.encode(MemberActivity.decode(member.activityRaw)!!, member.activityRaw))
            assertEquals(level.raw, saved.activityRaw)
            assertEquals(before, saved.targets(today))
            assertEquals(member.refreshedPortion(2400, today).portion, saved.refreshedPortion(2400, today).portion, 0.0)
        }
    }
}
