package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.double

/** Aliment Ciqual : valeurs pour 100 g. */
data class Food(val code: Int, val name: String, val group: Int, val per100g: MacroTotals) {
    fun macros(grams: Double) = per100g * (grams / 100)
}

/** Table Ciqual 2025 (ANSES, Licence Ouverte), lue dans `ciqual.json` (même fichier que l'app iOS). */
class FoodCatalog(val foods: List<Food>) {
    private val byCode = HashMap<Int, Food>().apply { for (food in foods) putIfAbsent(food.code, food) }
    /** Mots de chaque aliment (`FoodMatcher.tokens`), calculés une fois. */
    internal val tokens: List<List<String>> = foods.map { FoodMatcher.tokens(it.name) }
    /** Mot → positions des aliments qui le contiennent. */
    private val index: Map<String, List<Int>> = HashMap<String, MutableList<Int>>().apply {
        tokens.forEachIndexed { position, words -> for (word in words.toSet()) getOrPut(word) { mutableListOf() } += position }
    }

    fun food(code: Int): Food? = byCode[code]

    /** Positions des aliments partageant au moins un mot avec la requête. */
    internal fun candidatePositions(words: List<String>): Set<Int> = words.flatMap { index[it] ?: emptyList() }.toSet()

    companion object {
        const val ATTRIBUTION = "Valeurs nutritionnelles : table Ciqual 2025, ANSES (Licence Ouverte Etalab 2.0)."

        val shared: FoodCatalog by lazy {
            val text = FoodCatalog::class.java.getResourceAsStream("/ciqual.json")?.bufferedReader()?.readText()
            if (text == null) FoodCatalog(emptyList()) else parse(text)
        }

        fun parse(json: String): FoodCatalog {
            val rows = Json.parseToJsonElement(json).jsonObject["foods"]!!.jsonArray
            return FoodCatalog(rows.mapNotNull { row ->
                val r = row.jsonArray
                if (r.size < 7) return@mapNotNull null
                Food(
                    r[0].jsonPrimitive.int, r[1].jsonPrimitive.content, r[2].jsonPrimitive.int,
                    MacroTotals(r[3].jsonPrimitive.double, r[4].jsonPrimitive.double, r[5].jsonPrimitive.double, r[6].jsonPrimitive.double),
                )
            })
        }
    }
}
