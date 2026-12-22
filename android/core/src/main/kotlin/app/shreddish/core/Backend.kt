package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import java.time.Instant
import java.time.OffsetDateTime

/** Type d'action IA compté au quota du serveur (specs 022, 023) : une action, un ticket. */
enum class QuotaKind(val raw: String) {
    WEEK("week"), DAY("day"), MEAL("meal"), RECIPE("recipe");

    /** Réponses admises par un ticket de ce type (`ticket::allows` du serveur). */
    fun allows(kind: ResponseKind): Boolean = kind in when (this) {
        WEEK -> setOf(ResponseKind.WEEK, ResponseKind.DAY, ResponseKind.MEAL_DRAFT, ResponseKind.FOOD_MATCH)
        DAY -> setOf(ResponseKind.DAY, ResponseKind.MEAL_DRAFT, ResponseKind.FOOD_MATCH)
        MEAL -> setOf(ResponseKind.MEAL, ResponseKind.MEAL_DRAFT, ResponseKind.FOOD_MATCH)
        // Déroulé de batch cooking : à la place des recettes des repas préparés (spec 025).
        RECIPE -> setOf(ResponseKind.RECIPE, ResponseKind.PREP_SESSION)
    }

    companion object {
        fun of(raw: String?) = entries.firstOrNull { it.raw == raw }
    }
}

/** Ticket d'une action : seuls ses appels passent par le proxy IA du serveur. */
data class AITicket(val id: String, val kind: QuotaKind, val maxCalls: Int, val expiresAt: String)

/** Ticket de l'action rejouable : semaine, jour, repas ; « Réduire le coût » remplace des repas. */
val PendingAIAction.quotaKind: QuotaKind
    get() = when (this) {
        is PendingAIAction.GenerateWeek -> QuotaKind.WEEK
        is PendingAIAction.RegenerateDay -> QuotaKind.DAY
        is PendingAIAction.ReplaceMeal, is PendingAIAction.ReduceCost -> QuotaKind.MEAL
    }

/** Refus d'un code d'invitation, traduit pour l'écran de saisie (spec 031). */
enum class RedeemFailure { INVALID, TOO_MANY_ATTEMPTS, UNREACHABLE }

/** Motif d'un repas signalé (spec 032, contenu généré par IA). */
enum class ReportReason(val raw: String) { DANGEROUS("dangerous"), ALLERGEN("allergen"), OFFENSIVE("offensive"), WRONG("wrong"), OTHER("other") }

/**
 * Échanges avec le serveur Shreddish (specs 022, 023, 031), sans le réseau : corps de requête, réponses lues,
 * erreurs `{"error": {"code", "message"}}` traduites en [AIError].
 */
object BackendProtocol {
    fun installBody(platform: String = "android") = buildJsonObject { put("platform", platform) }.toString()

    fun consumeBody(kind: QuotaKind) = buildJsonObject { put("kind", kind.raw) }.toString()

    fun redeemBody(code: String) = buildJsonObject { put("code", code) }.toString()

    /** Preuve d'achat Google Play (`POST /v1/entitlements/verify`, spec 030) : le jeton d'achat seul. */
    fun verifyBody(purchaseToken: String) = buildJsonObject {
        put("store", "google_play")
        put("purchase_token", purchaseToken)
    }.toString()

    const val MAX_REPORT_CONTENT = 4000
    const val MAX_REPORT_COMMENT = 500

    /** Repas signalé (`POST /v1/ai/reports`) : motif, contenu du repas, commentaire absent s'il est vide. */
    fun reportBody(reason: ReportReason, meal: MealDTO, comment: String) = buildJsonObject {
        put("reason", reason.raw)
        put("content", reportContent(meal))
        clipped(comment.trim(), MAX_REPORT_COMMENT).takeIf { it.isNotEmpty() }?.let { put("comment", it) }
    }.toString()

    /** Nom, ingrédients avec leurs quantités, étapes s'il y en a. */
    fun reportContent(meal: MealDTO): String {
        val lines = listOf(meal.name) + meal.ingredients.map { "- ${it.name} : ${number(it.quantity)} ${it.unit}" } +
            meal.steps.mapIndexed { index, step -> "${index + 1}. $step" }
        return clipped(lines.joinToString("\n").trim(), MAX_REPORT_CONTENT)
    }

    private fun number(value: Double) = if (value % 1.0 == 0.0) value.toLong().toString() else (Math.round(value * 100) / 100.0).toString()

    /** Coupé à `max` caractères, jamais au milieu d'un emoji. */
    private fun clipped(text: String, max: Int) =
        if (text.length <= max) text else text.take(max).let { if (it.last().isHighSurrogate()) it.dropLast(1) else it }

    /**
     * Empreinte du couple (installation, achat) déjà envoyé : la preuve part une fois par couple, et repart pour
     * une nouvelle installation (jeton renouvelé) ou un nouvel achat. Hachée : le jeton porteur n'est pas gardé en clair.
     */
    fun proofKey(installToken: String, purchaseToken: String): String =
        java.security.MessageDigest.getInstance("SHA-256").digest("$installToken\n$purchaseToken".toByteArray())
            .joinToString("") { "%02x".format(it) }

    /**
     * Corps du proxy `/v1/ai/responses` : entrée et schéma de sortie, flux facultatif. Modèle et consignes : ceux
     * du serveur, jamais envoyés.
     */
    fun proxyBody(kind: ResponseKind, input: String, stream: Boolean = false) = buildJsonObject {
        put("input", input)
        putJsonObject("text") {
            putJsonObject("format") {
                put("type", "json_schema")
                put("name", kind.schemaName)
                put("strict", true)
                put("schema", PromptBuilder.schema(kind.schemaName))
            }
        }
        if (stream) put("stream", true)
    }.toString()

    /** Jeton porteur de l'installation enregistrée (`POST /v1/installs`). */
    fun installToken(body: String): String =
        root(body)?.string("token")?.takeIf { it.isNotBlank() } ?: throw AIError.Unexpected("Installation illisible")

    /** Ticket reçu avec la consommation du quota (`POST /v1/quota/consume`). */
    fun ticket(body: String): AITicket {
        val ticket = root(body)?.get("ticket") as? JsonObject ?: throw AIError.Unexpected("Ticket illisible")
        val id = ticket.string("id") ?: throw AIError.Unexpected("Ticket illisible")
        val kind = QuotaKind.of(ticket.string("kind")) ?: throw AIError.Unexpected("Ticket illisible")
        return AITicket(id, kind, (ticket["max_calls"] as? JsonPrimitive)?.intOrNull ?: 0, ticket.string("expires_at") ?: "")
    }

    /**
     * Fin de l'accès à l'IA (`GET /v1/quota`, `POST /v1/invites/redeem`) : abonnement ou code d'invitation ;
     * null sans accès.
     */
    fun accessEnd(body: String): Instant? {
        val root = root(body) ?: return null
        if (root.string("entitlement") != "subscribed") return null
        return root.string("expires_at")?.let(::instant)
    }

    /** Date du serveur (RFC 3339, fraction de seconde facultative). */
    fun instant(text: String): Instant? =
        runCatching { Instant.parse(text) }.recoverCatching { OffsetDateTime.parse(text).toInstant() }.getOrNull()

    fun errorCode(body: String?): String? = body?.let(::root)?.get("error")?.let { it as? JsonObject }?.string("code")

    /**
     * Statut du serveur traduit en erreur ; 401 (jeton refusé) traité avant par l'appelant. Même table qu'iOS
     * (`ServerAccess.error`) : le code l'emporte, le statut seul sinon (proxy en panne, corps illisible).
     */
    fun check(status: Int, body: String?) {
        if (status in 200..299) return
        val code = errorCode(body)
        throw when {
            status == 402 || code == "subscription_required" -> AIError.AccessRequired
            code == "quota_exceeded" -> AIError.QuotaExceeded(resetsAt(body))
            code == "rate_limited" -> AIError.RateLimited
            status == 504 || code == "upstream_timeout" -> AIError.Timeout
            // Ticket refusé, périmé ou épuisé : l'action s'arrête, la suivante en reçoit un neuf.
            code == "ticket_invalid" || code == "ticket_expired" || code == "ticket_exhausted" -> AIError.Unavailable(status)
            // 502 : OpenAI en erreur, nouvel essai utile ; service coupé, jeton refusé : aucun.
            status == 502 || status == 503 || status == 401 || status == 403 || status == 410 -> AIError.Unavailable(status)
            // 429 sans code connu (limiteur devant le serveur) : trop de demandes.
            status == 429 -> AIError.RateLimited
            status >= 500 -> AIError.Server(status)
            // Détail pour les journaux seulement (jamais affiché).
            else -> AIError.Unexpected(code ?: "HTTP $status")
        }
    }

    /** Refus d'activation d'un code : invalide (400), trop d'essais (429), sinon serveur injoignable. */
    fun redeemFailure(status: Int, body: String?): RedeemFailure? = when {
        status in 200..299 -> null
        status == 400 || errorCode(body) == "invite_invalid" -> RedeemFailure.INVALID
        status == 429 -> RedeemFailure.TOO_MANY_ATTEMPTS
        else -> RedeemFailure.UNREACHABLE
    }

    private fun resetsAt(body: String?): String? =
        ((body?.let(::root)?.get("error") as? JsonObject)?.get("details") as? JsonObject)?.string("resets_at")

    private fun root(body: String) = runCatching { Json.parseToJsonElement(body) as? JsonObject }.getOrNull()

    private fun JsonObject.string(key: String) = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull
}
