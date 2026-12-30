package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** Régime alimentaire (portage de `Diet.swift`), règles lues dans `shared/rules/diets.json`. */
class Diet(val id: String, val forbidden: List<String>, val allowedMentions: List<String>, val exemptingQualifiers: List<String>) {
    /** Mentions autorisées retirées d'abord (« poulet au lait de coco » reste interdit en végétarien). */
    fun forbids(name: String): Boolean = Diets.names(name, forbidden, allowedMentions, exemptingQualifiers)
}

data class DietViolation(val diet: Diet, val food: String)

object Diets {
    private val rules: JsonObject by lazy {
        val text = Diets::class.java.getResourceAsStream("/rules/diets.json")!!.bufferedReader().readText()
        Json.parseToJsonElement(text).jsonObject
    }

    private fun JsonObject.strings(key: String) = this[key]!!.jsonArray.map { it.jsonPrimitive.content }

    val all: List<Diet> by lazy {
        rules["diets"]!!.jsonArray.map {
            val d = it.jsonObject
            Diet(d["id"]!!.jsonPrimitive.content, d.strings("forbidden"), d.strings("allowed_mentions"), d.strings("exempting_qualifiers"))
        }
    }

    private val kosher by lazy { rules["kosher_meat_with_dairy"]!!.jsonObject }

    fun of(id: String) = all.firstOrNull { it.id == id }

    /** Un mot de `words` figure dans le nom, mentions autorisées retirées d'abord ; mots entiers, comme pour les allergènes. */
    internal fun names(name: String, words: List<String>, mentions: List<String>, qualifiers: List<String>): Boolean {
        var text = " " + Allergens.key(name) + " "
        if (qualifiers.any { text.contains(" " + Allergens.key(it) + " ") }) return false
        for (mention in mentions) text = text.replace(" " + Allergens.key(mention) + " ", " ")
        return words.any { text.contains(" " + Allergens.key(it) + " ") }
    }

    /** Premier ingrédient (ou nom du plat) interdit ; casher : viande et laitage jamais dans le même repas. */
    fun violation(meal: MealDTO, diets: List<Diet>): DietViolation? {
        val names = listOf(meal.name) + meal.ingredients.map { it.name }
        for (diet in diets) for (name in names) if (diet.forbids(name)) return DietViolation(diet, name)
        if (diets.any { it.id == "kosher" }) {
            val pescatarian = of("pescatarian")!!
            val meat = names.firstOrNull(pescatarian::forbids)
            val dairy = names.firstOrNull(::containsDairy)
            if (meat != null && dairy != null) {
                return DietViolation(of("kosher")!!, if (meat == dairy) meat else "$meat + $dairy")
            }
        }
        return null
    }

    /** Laitage, laits végétaux exceptés ; « sans lactose » reste du lait. */
    fun containsDairy(name: String): Boolean = names(
        name, kosher.strings("dairy"), kosher.strings("dairy_allowed_mentions"), kosher.strings("dairy_exemptions"),
    )
}
