package app.shreddish

import app.shreddish.core.ValidationIssue
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Fin d'une génération : la semaine générée est montrée dès qu'une alerte la concerne, sinon rien ne bouge. */
class AlertPlanTest {
    @Test fun budgetAllergenAndOffTargetAlertsShowTheGeneratedWeek() {
        assertEquals("plan", AppModel.alertPlanId(listOf(ValidationIssue.WeekOverBudget(80.0, 60.0)), "plan"))
        assertEquals("plan", AppModel.alertPlanId(listOf(ValidationIssue.AllergyFlagged(1)), "plan"))
        assertEquals("plan", AppModel.alertPlanId(listOf(ValidationIssue.DayOffTarget(2, 0.15)), "plan"))
    }

    /** Sans alerte (ou correction silencieuse), la semaine affichée ne change pas. */
    @Test fun noAlertKeepsTheShownWeek() {
        assertNull(AppModel.alertPlanId(emptyList(), "plan"))
        assertNull(AppModel.alertPlanId(listOf(ValidationIssue.KcalRecomputed("Riz")), "plan"))
        assertNull(AppModel.alertPlanId(listOf(ValidationIssue.AllergyFlagged(0)), "plan"))
    }
}
