package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Erreurs de génération IA (portage de `AIError`). */
sealed class AIError(message: String) : Exception(message) {
    data object MissingKey : AIError("missing_key")
    data object InvalidKey : AIError("invalid_key")
    data object RateLimited : AIError("rate_limited")
    data object Offline : AIError("offline")
    data object Timeout : AIError("timeout")
    data class Server(val status: Int) : AIError("server $status")
    /** Réponse `incomplete` ou refus du modèle. */
    data object Incomplete : AIError("incomplete")
    /** JSON invalide ou validation locale en échec après nouvel essai. */
    data class InvalidOutput(val detail: String) : AIError("invalid_output: $detail")
    /** Contraintes impossibles signalées par l'IA ; raison affichée telle quelle. */
    data class Infeasible(val reason: String) : AIError("infeasible: $reason")
    data object Cancelled : AIError("cancelled")
    data class Unexpected(val detail: String) : AIError("unexpected: $detail")
    /** Serveur (spec 031) : ni abonnement ni code d'invitation actif (402). */
    data object AccessRequired : AIError("access_required")
    /** Serveur : quota du jour atteint pour ce type d'action (429 `quota_exceeded`) ; `resetsAt` : remise à zéro. */
    data class QuotaExceeded(val resetsAt: String?) : AIError("quota_exceeded")
    /** Serveur : service IA coupé ou en panne (503, 502), ticket refusé ou épuisé. */
    data class Unavailable(val status: Int) : AIError("unavailable $status")

    /** Erreurs pour lesquelles un nouvel essai automatique a un sens (502 : appel rendu au ticket par le serveur). */
    val isRetryable get() = this is Timeout || this is Server || this is Incomplete || this is InvalidOutput || (this is Unavailable && status == 502)

    val isInfeasible get() = this is Infeasible

    /** Refus motivé par le prix : jamais bloquant, le budget est souple (spec 008). */
    val isBudgetRefusal: Boolean
        get() {
            val reason = (this as? Infeasible)?.reason ?: return false
            val text = TextNormalizer.basic(reason)
            return listOf("budget", "€", "euro", "prix", "cout", "plafond", "cher", "argent").any { text.contains(it) }
        }
}

/** Déroulé d'une session de batch cooking écrit par l'IA (spec 025). */
data class PrepSessionResponse(val durationMinutes: Int, val steps: List<String>, val meals: List<MealSteps>) {
    /** `index` : position du repas dans `meals` de l'entrée. */
    data class MealSteps(val index: Int, val steps: List<String>)
}

/**
 * Lecture des réponses de l'IA (portage de `AIResponseDecoder`). Lecture champ par champ, aux mêmes règles que le
 * décodage Swift : champ obligatoire absent ou nul refusé, nombre écrit en texte refusé, entier écrit `5.0` accepté.
 */
object AIResponseDecoder {
    private class Invalid(message: String) : Exception(message)

    fun decodeWeek(text: String): WeekPlanDTO = decode(text) { root ->
        WeekPlanDTO(root.list("prep_sessions", ::prepSession), root.list("days", ::day))
    }.also { checkInfeasibleField(text) }

    fun decodeDay(text: String): DayPlanDTO = decode(text) { day(it.obj("day")) }.also { checkInfeasibleField(text) }

    fun decodeMeal(text: String): MealDTO = decode(text) { meal(it.obj("meal")) }.also { checkInfeasibleField(text) }

    /** Semaine, jour, repas : champ `infeasible` facultatif mais texte s'il est présent. */
    private fun checkInfeasibleField(text: String) {
        val field = (Json.parseToJsonElement(text) as JsonObject)["infeasible"] ?: return
        if (field !is JsonNull && !(field is JsonPrimitive && field.isString)) throw AIError.InvalidOutput("infeasible : texte attendu")
    }

    fun decodeRecipe(text: String): List<String> {
        val steps = clean(decode(text) { root -> root.list("steps") { it.string() } })
        if (steps.isEmpty()) throw AIError.InvalidOutput("Recette vide")
        return steps
    }

    fun decodePrepSession(text: String): PrepSessionResponse {
        val response = decode(text) { root ->
            PrepSessionResponse(
                root.int("duration_minutes"),
                clean(root.list("steps") { it.string() }),
                root.list("meals") { m ->
                    val o = m.asObject()
                    PrepSessionResponse.MealSteps(o.int("index"), clean(o.list("steps") { it.string() }))
                },
            )
        }
        if (response.steps.isEmpty()) throw AIError.InvalidOutput("Déroulé vide")
        return response
    }

    fun decodeFoodChoices(text: String): List<FoodChoice> = decode(text) { root ->
        root.list("matches") { m -> m.asObject().let { FoodChoice(it.int("index"), it.optInt("code")) } }
    }

    private fun clean(steps: List<String>) = steps.map { it.trim() }.filter { it.isNotEmpty() }

    private fun <T> decode(raw: String, body: (JsonObject) -> T): T {
        // Tirets cadratins jamais structurels en JSON : retirés de tout le texte généré.
        val text = TextNormalizer.withoutDashes(raw)
        val root = try {
            Json.parseToJsonElement(text)
        } catch (e: Exception) {
            throw AIError.InvalidOutput(e.message ?: "JSON illisible")
        }
        val reason = ((root as? JsonObject)?.get("infeasible") as? JsonPrimitive)?.takeIf { it.isString }?.content?.trim()
        if (!reason.isNullOrEmpty()) throw AIError.Infeasible(reason)
        return try {
            body(root.asObject())
        } catch (e: Invalid) {
            throw AIError.InvalidOutput(e.message ?: "format")
        }
    }

    private fun prepSession(e: JsonElement): PrepSessionDTO {
        val o = e.asObject()
        val written = o.opt("written")?.asObject()?.let { PrepSessionWriting(it.int("duration_minutes"), it.list("steps") { s -> s.string() }, it.int("signature")) }
        return PrepSessionDTO(o.int("index"), o.int("day_offset"), o.string("title"), o.int("duration_minutes"), o.list("steps") { it.string() }, written)
    }

    private fun day(e: JsonElement): DayPlanDTO = e.asObject().let { DayPlanDTO(it.int("day_offset"), it.list("meals", ::meal)) }

    private fun meal(e: JsonElement): MealDTO {
        val o = e.asObject()
        return MealDTO(
            type = MealType.of(o.string("type")) ?: throw Invalid("type inconnu"),
            name = o.string("name"),
            ingredients = o.list("ingredients", ::ingredient),
            steps = o.opt("steps")?.let { s -> s.asArray().map { it.string() } } ?: emptyList(),
            prepMinutes = o.int("prep_minutes"),
            costEur = o.optDouble("cost_eur") ?: 0.0,
            kcal = o.double("kcal"),
            proteinG = o.double("protein_g"),
            carbsG = o.double("carbs_g"),
            fatG = o.double("fat_g"),
            prepSessionRef = o.optInt("prep_session_ref"),
            time = o.opt("time")?.string(),
        )
    }

    private fun ingredient(e: JsonElement): IngredientDTO {
        // Réponse compacte : une ligne « nom | quantité unité » (spec 027).
        if (e is JsonPrimitive && e.isString) return IngredientLine.parse(e.content) ?: throw Invalid("ingrédient illisible : ${e.content}")
        val o = e.asObject()
        return IngredientDTO(
            name = o.string("name"),
            quantity = o.double("quantity"),
            unit = o.string("unit"),
            aisle = Aisle.of(o.string("aisle")) ?: throw Invalid("rayon inconnu"),
            costEur = o.optDouble("cost_eur") ?: 0.0,
            unitPriceEur = o.optDouble("unit_price_eur"),
            pieceG = o.optDouble("piece_g"),
            foodCode = o.optInt("food_code"),
        )
    }

    private fun JsonElement.asObject() = this as? JsonObject ?: throw Invalid("objet attendu")
    private fun JsonElement.asArray() = this as? JsonArray ?: throw Invalid("tableau attendu")

    private fun JsonElement.string(): String {
        val p = this as? JsonPrimitive
        if (p == null || !p.isString) throw Invalid("texte attendu")
        return p.content
    }

    private fun JsonElement.number(): Double {
        val p = this as? JsonPrimitive
        if (p == null || p.isString || p is JsonNull) throw Invalid("nombre attendu")
        return p.content.toDoubleOrNull()?.takeIf { it.isFinite() } ?: throw Invalid("nombre attendu")
    }

    /** Entier : `5` ou `5.0`, comme `JSONDecoder` ; `5.5` refusé. */
    private fun JsonElement.integer(): Int {
        val value = number()
        if (value != Math.floor(value) || value < Int.MIN_VALUE || value > Int.MAX_VALUE) throw Invalid("entier attendu")
        return value.toInt()
    }

    /** Valeur présente et non nulle (`decodeIfPresent`). */
    private fun JsonObject.opt(key: String) = this[key]?.takeUnless { it is JsonNull }
    private fun JsonObject.req(key: String) = opt(key) ?: throw Invalid("$key absent")

    private fun JsonObject.obj(key: String) = req(key).asObject()
    private fun JsonObject.string(key: String) = req(key).string()
    private fun JsonObject.int(key: String) = req(key).integer()
    private fun JsonObject.double(key: String) = req(key).number()
    private fun JsonObject.optInt(key: String) = opt(key)?.integer()
    private fun JsonObject.optDouble(key: String) = opt(key)?.number()
    private fun <T> JsonObject.list(key: String, item: (JsonElement) -> T) = req(key).asArray().map(item)
}

/** Repas lu dans le flux de la semaine (spec 017, FR-1717) : jour (rang dans « days »), moment, kcal annoncées. */
data class LiveMeal(
    val day: Int,
    val type: MealType?,
    val name: String,
    val kcal: Double?,
    /** Heure « HH:mm » annoncée : ordre de la journée (jeûne intermittent : déjeuner d'abord). */
    val time: String? = null,
) {
    /** Minutes depuis minuit : heure annoncée, sinon heure type du moment. */
    val clockMinutes get() = clockMinutes(time) ?: (type ?: MealType.LUNCH).typicalMinutes
}

/** Plats lus au fil de la réponse de l'IA (portage de `LiveMeals`) : la semaine apparaît pendant la génération. */
object LiveMeals {
    fun names(partialJson: String) = meals(partialJson).map { it.name }

    /** Repas déjà nommés, avec leur jour, leur moment et leurs kcal dès qu'ils sont écrits. */
    fun meals(partialJson: String): List<LiveMeal> {
        val scanner = Scanner()
        partialJson.forEach(scanner::consume)
        return scanner.meals.toList()
    }

    /**
     * Lecteur incrémental : seuls les caractères reçus depuis le dernier appel sont lus. Le dernier caractère
     * (point de code entier) attend le suivant, comme en Swift.
     */
    class Reader {
        private val scanner = Scanner()
        private var consumed = 0

        /** `text` : texte cumulé depuis le début du flux. */
        @Synchronized
        fun read(text: String): List<LiveMeal> {
            if (consumed >= text.length) return scanner.meals.toList()
            val last = text.offsetByCodePoints(text.length, -1)
            if (last > consumed) {
                for (i in consumed until last) scanner.consume(text[i])
                consumed = last
            }
            return scanner.meals.toList()
        }
    }

    /** Lecture caractère par caractère : pile des conteneurs, dernière clé, chaîne en cours. */
    private class Scanner {
        private sealed interface Container
        private data object Obj : Container
        private data class Arr(val key: String?) : Container

        val meals = mutableListOf<LiveMeal>()
        private val stack = mutableListOf<Container>()
        private var dayIndex = -1
        private var draftType: MealType? = null
        private var draftKcal: Double? = null
        private var draftTime: String? = null
        private var currentMeal: Int? = null
        private var number: StringBuilder? = null
        private var lastKey: String? = null
        private var expectingValue = false
        private var string: StringBuilder? = null
        private var escaped = false

        fun consume(char: Char) {
            val s = string
            if (s != null) consumeInString(s, char) else consumeStructure(char)
        }

        private fun consumeInString(s: StringBuilder, char: Char) {
            when {
                escaped -> { s.append(char); escaped = false }
                char == '\\' -> escaped = true
                char == '"' -> finishString()
                else -> s.append(char)
            }
        }

        private val inMeal get() = stack.size >= 2 && stack[stack.size - 2] == Arr("meals") && stack.last() == Obj

        private fun finishString() {
            val value = string.toString()
            string = null
            if (!expectingValue) {
                lastKey = value
                return
            }
            if (inMeal) {
                val current = currentMeal
                when (lastKey) {
                    "name" -> {
                        meals += LiveMeal(maxOf(dayIndex, 0), draftType, value, draftKcal, draftTime)
                        currentMeal = meals.size - 1
                    }
                    "time" -> if (current != null) meals[current] = meals[current].copy(time = value) else draftTime = value
                    "type" -> MealType.of(value).let { if (current != null) meals[current] = meals[current].copy(type = it) else draftType = it }
                }
            }
            expectingValue = false
        }

        private fun finishNumber() {
            val text = number?.toString() ?: return
            number = null
            if (!inMeal || lastKey != "kcal") return
            val value = text.toDoubleOrNull() ?: return
            val current = currentMeal
            if (current != null) meals[current] = meals[current].copy(kcal = value) else draftKcal = value
        }

        private fun consumeStructure(char: Char) {
            if (expectingValue && (char.isDigit() || char == '.' || char == '-')) {
                (number ?: StringBuilder().also { number = it }).append(char)
                return
            }
            finishNumber()
            when (char) {
                '"' -> string = StringBuilder()
                ':' -> expectingValue = true
                ',' -> expectingValue = false
                '{' -> openObject()
                '[' -> push(Arr(lastKey))
                '}', ']' -> {
                    if (stack.isNotEmpty()) stack.removeAt(stack.size - 1)
                    expectingValue = false
                }
            }
        }

        /** Nouvel objet : jour suivant dans « days », repas vierge dans « meals ». */
        private fun openObject() {
            if (stack.lastOrNull() == Arr("days")) dayIndex += 1
            push(Obj)
            if (inMeal) {
                draftType = null
                draftKcal = null
                draftTime = null
                currentMeal = null
            }
        }

        private fun push(container: Container) {
            stack += container
            expectingValue = false
        }
    }
}
