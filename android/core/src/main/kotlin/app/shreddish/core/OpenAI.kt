package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

/**
 * Format des échanges avec l'API Responses d'OpenAI (portage de `OpenAIClient.swift`, sans le réseau) : corps de
 * requête à sortie JSON stricte, lecture de la réponse entière ou en flux, statuts HTTP traduits en [AIError].
 */
object OpenAIProtocol {
    const val BASE_URL = "https://api.openai.com/v1"
    /** Modèle fixe (spec 023 FR-2306). */
    const val MODEL = "gpt-6-luna"

    fun requestBody(kind: ResponseKind, instructions: String, input: String, model: String = MODEL, stream: Boolean = false): String =
        buildJsonObject {
            put("model", model)
            put("instructions", instructions)
            put("input", input)
            // Pas de conservation côté OpenAI au-delà de la réponse (constitution III).
            put("store", false)
            putJsonObject("text") {
                putJsonObject("format") {
                    put("type", "json_schema")
                    put("name", kind.schemaName)
                    put("strict", true)
                    put("schema", PromptBuilder.schema(kind.schemaName))
                }
            }
            // Raisonnement court : génération plus rapide (SC-003).
            if (model.startsWith("gpt-5") || model.startsWith("gpt-6")) putJsonObject("reasoning") { put("effort", "low") }
            if (stream) put("stream", true)
        }.toString()

    /** Statut HTTP traduit en erreur ; `body` : corps reçu, pour le message d'erreur de l'API. */
    fun check(status: Int, body: String?) {
        when {
            status in 200..299 -> return
            status == 401 || status == 403 -> throw AIError.InvalidKey
            status == 429 -> throw AIError.RateLimited
            status >= 500 -> throw AIError.Server(status)
            else -> throw AIError.Unexpected(body?.let(::apiErrorMessage) ?: "HTTP $status")
        }
    }

    /** `output[].content[].text` du premier message ; refus ou statut incomplet → [AIError.Incomplete]. */
    fun outputText(body: String): String {
        val root = runCatching { Json.parseToJsonElement(body) as? JsonObject }.getOrNull()
            ?: throw AIError.InvalidOutput("Réponse API illisible")
        val status = root.string("status")
        if (status == "incomplete" || status == "failed") throw AIError.Incomplete
        for (item in root.array("output")) {
            if (item.string("type") != "message") continue
            for (content in item.array("content")) {
                when (content.string("type")) {
                    "output_text" -> content.string("text")?.let { return it }
                    "refusal" -> throw AIError.Incomplete
                }
            }
        }
        throw AIError.InvalidOutput("Aucun texte dans la réponse")
    }

    fun apiErrorMessage(body: String): String? = runCatching {
        ((Json.parseToJsonElement(body) as JsonObject)["error"] as? JsonObject)?.string("message")
    }.getOrNull()

    /** Lecture en flux (server-sent events) : deltas de texte cumulés, refus ou échec retenus. */
    class Stream(private val onText: (String) -> Unit) {
        private val text = StringBuilder()
        private var failure: AIError? = null

        /** Ligne brute du flux ; seules les lignes `data:` comptent. */
        fun line(raw: String) {
            if (!raw.startsWith("data:")) return
            event(raw.removePrefix("data:").trim())
        }

        fun event(json: String) {
            val event = runCatching { Json.parseToJsonElement(json) as? JsonObject }.getOrNull() ?: return
            when (event.string("type")) {
                "response.output_text.delta" -> {
                    text.append(event.string("delta") ?: "")
                    onText(text.toString())
                }
                "response.refusal.delta", "response.incomplete" -> failure = AIError.Incomplete
                "response.failed", "error" -> failure = AIError.Server(500)
            }
        }

        /** Texte complet, ou l'erreur retenue. */
        fun finish(): String {
            failure?.let { throw it }
            if (text.isEmpty()) throw AIError.InvalidOutput("Aucun texte dans la réponse")
            return text.toString()
        }
    }

    private fun kotlinx.serialization.json.JsonElement.string(key: String) =
        ((this as? JsonObject)?.get(key) as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull

    private fun kotlinx.serialization.json.JsonElement.array(key: String) =
        ((this as? JsonObject)?.get(key) as? JsonArray) ?: JsonArray(emptyList())
}
