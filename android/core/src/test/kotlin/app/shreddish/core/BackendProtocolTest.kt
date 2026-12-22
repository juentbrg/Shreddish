package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Échanges avec le serveur Shreddish (spec 031) : corps, réponses lues, refus traduits. */
class BackendProtocolTest {
    private fun error(code: String, details: String = "") = """{"error":{"code":"$code","message":"m"$details}}"""

    @Test
    fun proxyBodyCarriesInputAndSchemaOnly() {
        val body = Json.parseToJsonElement(BackendProtocol.proxyBody(ResponseKind.RECIPE, """{"task":"recipe"}""", stream = true)).jsonObject
        assertEquals("""{"task":"recipe"}""", body["input"]!!.jsonPrimitive.content)
        val format = body["text"]!!.jsonObject["format"]!!.jsonObject
        assertEquals("json_schema", format["type"]!!.jsonPrimitive.content)
        assertEquals("RecipeResponse", format["name"]!!.jsonPrimitive.content)
        assertEquals(PromptBuilder.schema("RecipeResponse"), format["schema"])
        assertEquals(true, body["stream"]!!.jsonPrimitive.boolean)
        // Consignes et modèle : ceux du serveur.
        assertTrue("instructions" !in body && "model" !in body)
        assertTrue("stream" !in Json.parseToJsonElement(BackendProtocol.proxyBody(ResponseKind.DAY, "{}")).jsonObject)
    }

    @Test
    fun requestBodies() {
        assertEquals("""{"platform":"android"}""", BackendProtocol.installBody())
        assertEquals("""{"kind":"recipe"}""", BackendProtocol.consumeBody(QuotaKind.RECIPE))
        assertEquals("""{"code":"ABCD-EFGH-JKMN"}""", BackendProtocol.redeemBody("ABCD-EFGH-JKMN"))
        // Contrat de `v1/entitlements/verify` pour Google Play (backend/src/routes/entitlements.rs).
        assertEquals("""{"store":"google_play","purchase_token":"pt-1"}""", BackendProtocol.verifyBody("pt-1"))
    }

    @Test
    fun proofKeyIdentifiesTheInstallAndPurchasePair() {
        val key = BackendProtocol.proofKey("tok", "pt")
        assertEquals(key, BackendProtocol.proofKey("tok", "pt"))
        assertEquals(64, key.length)
        assertTrue("tok" !in key)
        assertTrue(key != BackendProtocol.proofKey("tok-2", "pt"))
        assertTrue(key != BackendProtocol.proofKey("tok", "pt-2"))
    }

    @Test
    fun responsesAreRead() {
        assertEquals("tok", BackendProtocol.installToken("""{"install_id":"i","token":"tok"}"""))
        assertFailsWith<AIError.Unexpected> { BackendProtocol.installToken("""{"install_id":"i"}""") }
        val ticket = BackendProtocol.ticket(
            """{"kind":"week","limit":3,"used":1,"remaining":2,"ticket":{"id":"0b6c","kind":"week","max_calls":150,"expires_at":"2026-12-04T10:15:00Z"}}""",
        )
        assertEquals(AITicket("0b6c", QuotaKind.WEEK, 150, "2026-12-04T10:15:00Z"), ticket)
        assertFailsWith<AIError.Unexpected> { BackendProtocol.ticket("""{"kind":"week"}""") }
    }

    @Test
    fun accessEndIsReadFromQuotaAndRedeem() {
        assertEquals(
            Instant.parse("2027-01-03T09:30:12.123456Z"),
            BackendProtocol.accessEnd("""{"entitlement":"subscribed","expires_at":"2027-01-03T09:30:12.123456Z"}"""),
        )
        assertEquals(Instant.parse("2027-01-03T09:30:12Z"), BackendProtocol.accessEnd("""{"entitlement":"subscribed","expires_at":"2027-01-03T09:30:12+00:00","kinds":{}}"""))
        assertNull(BackendProtocol.accessEnd("""{"entitlement":"none","expires_at":null}"""))
        assertNull(BackendProtocol.accessEnd("illisible"))
    }

    @Test
    fun serverErrorsMapToAIErrors() {
        BackendProtocol.check(200, null)
        assertEquals(AIError.AccessRequired, assertFailsWith<AIError> { BackendProtocol.check(402, error("subscription_required")) })
        assertEquals(
            AIError.QuotaExceeded("2026-12-05T00:00:00Z"),
            assertFailsWith<AIError> { BackendProtocol.check(429, error("quota_exceeded", ""","details":{"kind":"week","limit":3,"used":3,"resets_at":"2026-12-05T00:00:00Z"}""")) },
        )
        assertEquals(AIError.RateLimited, assertFailsWith<AIError> { BackendProtocol.check(429, error("rate_limited")) })
        assertEquals(AIError.Unavailable(503), assertFailsWith<AIError> { BackendProtocol.check(503, error("ai_unavailable")) })
        assertEquals(AIError.Unavailable(502), assertFailsWith<AIError> { BackendProtocol.check(502, error("upstream_error")) })
        assertEquals(AIError.Timeout, assertFailsWith<AIError> { BackendProtocol.check(504, error("upstream_timeout")) })
        assertEquals(AIError.Unavailable(403), assertFailsWith<AIError> { BackendProtocol.check(403, error("ticket_invalid")) })
        assertEquals(AIError.Unavailable(410), assertFailsWith<AIError> { BackendProtocol.check(410, error("ticket_expired")) })
        assertEquals(AIError.Unavailable(429), assertFailsWith<AIError> { BackendProtocol.check(429, error("ticket_exhausted")) })
        assertEquals(AIError.Server(500), assertFailsWith<AIError> { BackendProtocol.check(500, error("internal")) })
        assertEquals(AIError.Unexpected("invalid_request"), assertFailsWith<AIError> { BackendProtocol.check(400, error("invalid_request")) })
        // Corps illisible (proxy en panne) : statut seul.
        assertEquals(AIError.Unavailable(502), assertFailsWith<AIError> { BackendProtocol.check(502, "<html>") })
    }

    /** Même table qu'iOS (`ServerAccessTests.statusMappingMatchesAndroid`) : statut seul, sans code. */
    @Test
    fun statusWithoutCodeMatchesIOS() {
        assertEquals(AIError.RateLimited, assertFailsWith<AIError> { BackendProtocol.check(429, null) })
        assertEquals(AIError.RateLimited, assertFailsWith<AIError> { BackendProtocol.check(429, "<html>") })
        assertEquals(AIError.Unavailable(403), assertFailsWith<AIError> { BackendProtocol.check(403, null) })
        assertEquals(AIError.Unavailable(410), assertFailsWith<AIError> { BackendProtocol.check(410, null) })
        assertEquals(AIError.Unavailable(401), assertFailsWith<AIError> { BackendProtocol.check(401, null) })
        assertEquals(AIError.Unavailable(503), assertFailsWith<AIError> { BackendProtocol.check(503, null) })
        assertEquals(AIError.Timeout, assertFailsWith<AIError> { BackendProtocol.check(504, null) })
        assertEquals(AIError.Server(500), assertFailsWith<AIError> { BackendProtocol.check(500, null) })
        assertEquals(AIError.Unexpected("HTTP 404"), assertFailsWith<AIError> { BackendProtocol.check(404, null) })
    }

    @Test
    fun onlyUpstreamErrorsAreRetried() {
        assertTrue(AIError.Unavailable(502).isRetryable)
        assertFalse(AIError.Unavailable(503).isRetryable)
        assertFalse(AIError.Unavailable(410).isRetryable)
        assertFalse(AIError.AccessRequired.isRetryable)
        assertFalse(AIError.QuotaExceeded(null).isRetryable)
    }

    @Test
    fun redeemFailures() {
        assertNull(BackendProtocol.redeemFailure(200, """{"entitlement":"subscribed","expires_at":"2027-01-03T09:30:12Z"}"""))
        assertEquals(RedeemFailure.INVALID, BackendProtocol.redeemFailure(400, error("invite_invalid")))
        assertEquals(RedeemFailure.TOO_MANY_ATTEMPTS, BackendProtocol.redeemFailure(429, error("rate_limited")))
        assertEquals(RedeemFailure.UNREACHABLE, BackendProtocol.redeemFailure(503, null))
    }

    /** Mêmes schémas admis que `ticket::allows` du serveur. */
    @Test
    fun ticketKindsMatchTheServer() {
        fun allowed(kind: QuotaKind) = ResponseKind.entries.filter(kind::allows).map { it.schemaName }.toSet()
        assertEquals(setOf("WeekPlanResponse", "DayPlanResponse", "MealDraftResponse", "FoodMatchResponse"), allowed(QuotaKind.WEEK))
        assertEquals(setOf("DayPlanResponse", "MealDraftResponse", "FoodMatchResponse"), allowed(QuotaKind.DAY))
        assertEquals(setOf("MealReplacementResponse", "MealDraftResponse", "FoodMatchResponse"), allowed(QuotaKind.MEAL))
        assertEquals(setOf("RecipeResponse", "PrepSessionResponse"), allowed(QuotaKind.RECIPE))
    }

    @Test
    fun actionsTakeTheirTicketKind() {
        assertEquals(QuotaKind.WEEK, PendingAIAction.GenerateWeek(20261207, 7, emptyList(), emptyList()).quotaKind)
        assertEquals(QuotaKind.DAY, PendingAIAction.RegenerateDay("p", 20261207, emptyList()).quotaKind)
        assertEquals(QuotaKind.MEAL, PendingAIAction.ReplaceMeal("p", 20261207, 0, "Salade").quotaKind)
        assertEquals(QuotaKind.MEAL, PendingAIAction.ReduceCost("p").quotaKind)
    }

    /** Signalement d'un repas : contenu lisible, bornes du serveur, commentaire absent s'il est vide. */
    @Test
    fun reportCarriesTheMealAndStaysWithinTheLimits() {
        val meal = MealDTO(
            MealType.LUNCH, "Riz au poulet", listOf(IngredientDTO("Riz", 80.0, "g", Aisle.EPICERIE), IngredientDTO("Citron", 0.5, "piece", Aisle.FRUITS_LEGUMES)),
            listOf("Cuire le riz.", "Servir."), prepMinutes = 15, kcal = 500.0, proteinG = 40.0, carbsG = 60.0, fatG = 10.0,
        )
        assertEquals("""{"reason":"allergen","content":"Riz au poulet\n- Riz : 80 g\n- Citron : 0.5 piece\n1. Cuire le riz.\n2. Servir."}""", BackendProtocol.reportBody(ReportReason.ALLERGEN, meal, "  "))
        assertEquals("Riz au poulet\n- Riz : 80 g\n- Citron : 0.5 piece", BackendProtocol.reportContent(meal.copy(steps = emptyList())))
        assertEquals(4000, BackendProtocol.reportContent(meal.copy(steps = listOf("x".repeat(5000)))).length)
        val body = BackendProtocol.reportBody(ReportReason.OTHER, meal, "a".repeat(499) + "\uD83C\uDF5A")
        assertEquals(true, body.endsWith(""""comment":"${"a".repeat(499)}"}"""))
        assertEquals(listOf("dangerous", "allergen", "offensive", "wrong", "other"), ReportReason.entries.map { it.raw })
    }
}
