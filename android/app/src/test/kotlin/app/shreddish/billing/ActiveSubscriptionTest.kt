package app.shreddish.billing

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Essai déduit de l'offre d'essai lancée depuis l'appareil : Google Play ne le dit pas à l'app (spec 030). */
class ActiveSubscriptionTest {
    private val day = 86_400_000L
    private val launched = 1_000 * day

    @Test
    fun trialPurchaseEndsSevenDaysLater() {
        val end = ActiveSubscription.trialEnd(launched + 60_000, launched, ActiveSubscription.trialDays("P7D"))
        assertEquals(launched + 60_000 + 7 * day, end)
        val sub = ActiveSubscription(YEARLY, willRenew = true, purchasedAtMillis = launched + 60_000, trialEndsAtMillis = end)
        assertTrue(sub.isTrial(launched + 3 * day))
        assertFalse(sub.isTrial(launched + 8 * day))
    }

    @Test
    fun purchaseWithoutTrialLaunchIsNotATrial() {
        assertNull(ActiveSubscription.trialEnd(launched, null, 7))
        // Offre d'essai lancée puis abandonnée ; achat bien plus tard : pas un essai.
        assertNull(ActiveSubscription.trialEnd(launched + 2 * day, launched, 7))
        // Durée inconnue : ni essai ni date.
        assertNull(ActiveSubscription.trialEnd(launched, launched, null))
        assertFalse(ActiveSubscription(MONTHLY, willRenew = true).isTrial())
    }

    @Test
    fun trialLengthComesFromTheOffer() {
        assertEquals(7, ActiveSubscription.trialDays("P7D"))
        assertEquals(14, ActiveSubscription.trialDays("P2W"))
        assertNull(ActiveSubscription.trialDays("P1M"))
        assertNull(ActiveSubscription.trialDays(null))
    }

    /** Erreur de Google Play : état gardé, jamais « pas d'abonnement » (2026-12-22). */
    @Test
    fun playErrorKeepsThePreviousState() {
        val sub = ActiveSubscription(MONTHLY, willRenew = true)
        val ok = com.android.billingclient.api.BillingClient.BillingResponseCode.OK
        val down = com.android.billingclient.api.BillingClient.BillingResponseCode.SERVICE_UNAVAILABLE
        assertEquals(sub, ActiveSubscription.afterQuery(down, sub) { null })
        assertNull(ActiveSubscription.afterQuery(down, null) { sub })
        assertNull(ActiveSubscription.afterQuery(ok, sub) { null })
        assertEquals(sub, ActiveSubscription.afterQuery(ok, null) { sub })
    }
}
