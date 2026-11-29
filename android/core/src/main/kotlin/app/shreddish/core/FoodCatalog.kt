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
    private val byCode = foods.associateBy { it.code }

    fun food(code: Int): Food? = byCode[code]

    companion object {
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
