package app.shreddish.data

import app.shreddish.core.DaySlot
import app.shreddish.core.MealType
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Structure de la journée (spec 026) : enregistrée dans l'ordre d'édition, lue triée par heure comme iOS. */
class PreferencesTest {
    @Test
    fun dayStructureIsReadSortedByTime() {
        val slots = listOf(DaySlot(MealType.DINNER, 19 * 60 + 30), DaySlot(MealType.BREAKFAST, 8 * 60), DaySlot(MealType.SNACK, 16 * 60))
        val p = PreferencesEntity().withDayStructure(slots)
        assertEquals(listOf(8 * 60, 16 * 60, 19 * 60 + 30), p.dayStructure?.map { it.minutes })
        assertEquals(slots, p.editedDayStructure)
        assertEquals(3, p.mealsPerDay)
    }

    @Test
    fun emptyStructureIsAutomatic() {
        assertNull(PreferencesEntity().withDayStructure(emptyList()).dayStructure)
        assertNull(PreferencesEntity(dayStructureJson = "[]").dayStructure)
    }
}
