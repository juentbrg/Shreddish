package app.shreddish.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Budget saisi par portion, budget et plafond du foyer, bandeau du budget effaçable (2026-12-15, `BudgetNoticeTests` iOS). */
class BudgetNoticeTest {
    private val settings = GenerationSettings(weeklyBudget = 60.0, tolerance = 0.10)

    /** Seul : le budget saisi ; foyer de 2 portions : le double, au prorata des jours. */
    @Test fun householdBudgetFollowsPortions() {
        assertEquals(60.0, settings.budget(7, 1.0), 1e-9)
        assertEquals(66.0, settings.budgetCeiling(7, 1.0), 1e-9)
        assertEquals(120.0, settings.budget(7, 2.0), 1e-9)
        assertEquals(132.0, settings.budgetCeiling(7, 2.0), 1e-9)
        assertEquals(132.0 * 3 / 7, settings.budgetCeiling(3, 2.0), 1e-9)
        assertEquals(165.0, settings.budget(7, 2.75), 1e-9)
        // Jamais moins d'une portion.
        assertEquals(60.0, settings.budget(7, 0.0), 1e-9)
    }

    /** L'IA prévoit une portion avec le budget saisi, ramené en euros France ; le foyer n'y change rien. */
    @Test fun generationGetsThePerPortionBudget() {
        val targets = MacroTotals(2300.0, 170.0, 240.0, 70.0)
        val ctx = GenerationSettings(weeklyBudget = 137.0).context(targets, Goal.CUT, null, null, InMemoryFoodMatchCache(), priceFactor = 1.37)
        assertEquals(100.0, ctx.preferences.weeklyBudgetEur, 1e-9)
        assertEquals(100.0, ctx.constraints.weeklyBudgetEur, 1e-6)
    }

    /** Constat QA : foyer de 2, 130,21 € de courses pour 60 € par portion : sous le plafond (132 €), information. */
    @Test fun standingOfTheQAWeek() {
        val pair = BudgetStanding.of(130.21, 130.21, settings.budget(7, 2.0), settings.budgetCeiling(7, 2.0))
        assertEquals(BudgetStanding.OVER_BUDGET, pair)
        assertFalse(pair.isAlert)
        val single = BudgetStanding.of(130.21, 130.21, settings.budget(7, 1.0), settings.budgetCeiling(7, 1.0))
        assertEquals(BudgetStanding.OVER_CEILING, single)
        assertTrue(single.isAlert)
        assertEquals(BudgetStanding.IN_BUDGET, BudgetStanding.of(119.0, 119.0, 120.0, 132.0))
        assertEquals(BudgetStanding.STOCK_OVER_CEILING, BudgetStanding.of(140.0, 125.0, 120.0, 132.0))
    }

    /** Effacé : caché tant que la position ne change pas, montré de nouveau au-dessus du plafond, propre à chaque planning. */
    @Test fun dismissalLastsUntilTheStandingChanges() {
        var stored = mapOf<String, String>()
        val notice = BudgetNotice({ stored }, { stored = it })
        assertFalse(notice.isShown(BudgetStanding.IN_BUDGET, "plan"))
        assertTrue(notice.isShown(BudgetStanding.OVER_BUDGET, "plan"))
        notice.dismiss(BudgetStanding.OVER_BUDGET, "plan")
        assertFalse(notice.isShown(BudgetStanding.OVER_BUDGET, "plan"))
        assertTrue(notice.isShown(BudgetStanding.OVER_CEILING, "plan"))
        assertTrue(notice.isShown(BudgetStanding.OVER_BUDGET, "other"))
        notice.dismiss(BudgetStanding.OVER_CEILING, "plan")
        assertFalse(notice.isShown(BudgetStanding.OVER_CEILING, "plan"))
        // Retour sous le plafond après l'alerte effacée : nouvelle position, de nouveau montré.
        assertTrue(notice.isShown(BudgetStanding.OVER_BUDGET, "plan"))
        assertEquals(BudgetStanding.OVER_CEILING, notice.dismissed("plan"))
    }
}
