package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** Régime alimentaire (portage de `Diet.swift`), règles lues dans `shared/rules/diets.json`. */
class Diet(val id: String, val forbidden: List<String>, val allowedMentions: List<String>, val exemptingQualifiers: List<String>) {
    /** Mentions autorisées retirées d'abord (« poulet au lait de coco » reste interdit en végétarien). */
    fun forbids(name: String): Boolean {
        var text = " " + Diets.clean(name) + " "
        if (exemptingQualifiers.any { text.contains(" " + TextNormalizer.singular(it) + " ") }) return false
        for (mention in allowedMentions) text = text.replace(TextNormalizer.singular(mention), " ")
        return forbidden.any { text.contains(" " + TextNormalizer.singular(it) + " ") }
    }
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

    private val nonText = Regex("""[^a-z0-9' ]""")

    internal fun clean(name: String) = TextNormalizer.singular(name).replace(nonText, " ")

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
    fun containsDairy(name: String): Boolean {
        var text = " " + clean(name) + " "
        if (kosher.strings("dairy_exemptions").any { text.contains(" $it ") }) return false
        for (mention in kosher.strings("dairy_allowed_mentions")) text = text.replace(TextNormalizer.singular(mention), " ")
        return kosher.strings("dairy").any { text.contains(" " + TextNormalizer.singular(it) + " ") }
    }
}
