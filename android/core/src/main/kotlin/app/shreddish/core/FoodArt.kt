package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.Optional
import java.util.concurrent.ConcurrentHashMap

/**
 * Dessin d'un aliment (portage de `FoodArt.swift`, spec 035) : nom d'un fichier de `shared/illustrations/food`, choisi d'après le nom
 * français de l'ingrédient, sinon d'après son rayon. Table lue dans `shared/rules/illustrations.json`, exportée du code Swift.
 */
object FoodArt {
    private val rules: JsonObject by lazy {
        val text = FoodArt::class.java.getResourceAsStream("/rules/illustrations.json")!!.bufferedReader().readText()
        Json.parseToJsonElement(text).jsonObject
    }

    /** Mot-clé entouré d'espaces, dessin. */
    private val table: List<Pair<String, String>> by lazy {
        rules["arts"]!!.jsonArray.flatMap { item ->
            val art = item.jsonObject["art"]!!.jsonPrimitive.content
            item.jsonObject["words"]!!.jsonArray.map { " ${it.jsonPrimitive.content} " to art }
        }
    }

    /** Dessins d'accompagnement : jamais en vedette dans l'assiette tant qu'un autre ingrédient existe. */
    internal val condiments: Set<String> by lazy { rules["condiments"]!!.jsonArray.map { it.jsonPrimitive.content }.toSet() }
    private val aisles: Map<String, String> by lazy { rules["aisles"]!!.jsonObject.mapValues { it.value.jsonPrimitive.content } }

    /** Tous les dessins de la table. */
    val arts: Set<String> by lazy { table.map { it.second }.toSet() + condiments + aisles.values }

    fun fallback(aisle: Aisle?): String = aisles.getValue((aisle ?: Aisle.AUTRE).raw)

    /** Mots au singulier, sans accent, apostrophe ni trait d'union. */
    internal fun normalized(text: String): String {
        val words = buildString { TextNormalizer.basic(text).forEach { append(if (it.isLetter() || FoodMatcher.isNumber(it)) it else ' ') } }
        return TextNormalizer.singular(words).split(' ').filter { it.isNotEmpty() }.joinToString(" ")
    }

    private val memo = ConcurrentHashMap<String, Optional<String>>()

    /** Dessin d'après le nom seul ; null si aucun mot-clé ne correspond. Mot-clé le plus long, puis le premier dans le nom. */
    fun match(name: String): String? {
        memo[name]?.let { return it.orElse(null) }
        if (memo.size > 4096) memo.clear()
        val text = " ${normalized(name)} "
        var length = 0
        var position = 0
        var best: String? = null
        for ((key, art) in table) {
            val at = text.indexOf(key)
            if (at < 0) continue
            if (best != null && (length > key.length || (length == key.length && position <= at))) continue
            length = key.length
            position = at
            best = art
        }
        memo[name] = Optional.ofNullable(best)
        return best
    }

    /** Dessin d'un ingrédient : son nom, sinon son rayon. */
    fun art(name: String, aisle: Aisle? = null): String = match(name) ?: fallback(aisle)

    /**
     * Dessins d'un repas : aliments cités dans son nom, dans l'ordre du nom, puis les autres, le plus lourd d'abord ; sans doublon ni
     * condiment (sauf s'il n'y a rien d'autre). Sans ingrédient, d'après le nom du plat.
     */
    fun meal(name: String, ingredients: List<IngredientDTO>, limit: Int = 3): List<String> {
        val title = normalized(name).split(' ')
        val ranked = ingredients.map { Triple(position(it.name, title), grams(it), art(it.name, it.aisle)) }
            .sortedWith(compareBy<Triple<Int, Double, String>> { it.first }.thenByDescending { it.second })
            .map { it.third }
        val result = ranked.filter { it !in condiments }.distinct().take(limit)
        return result.ifEmpty { listOf(ranked.firstOrNull() ?: match(name) ?: "plat") }
    }

    /** Dessins des ingrédients cités dans une phrase (étape de recette), dans l'ordre où ils viennent. */
    fun cited(text: String, ingredients: List<IngredientDTO>, limit: Int = 2): List<String> {
        val words = normalized(text).split(' ')
        return ingredients.map { position(it.name, words) to art(it.name, it.aisle) }
            .filter { it.first < Int.MAX_VALUE }.sortedBy { it.first }.map { it.second }.distinct().take(limit)
    }

    /** Rang du premier mot de l'ingrédient (3 lettres au moins) cité dans le titre ; `Int.MAX_VALUE` : pas cité. */
    private fun position(ingredient: String, title: List<String>): Int {
        val words = normalized(ingredient).split(' ').filter { it.length >= 3 }
        return title.indexOfFirst { it in words }.takeIf { it >= 0 } ?: Int.MAX_VALUE
    }

    /** Pièce sans poids connu : 60 g, comme `FoodArt.swift` (`IngredientDTO.grams` : null). */
    private fun grams(ingredient: IngredientDTO): Double =
        if (ingredient.unit == MeasureUnit.PIECE.raw) ingredient.quantity * (ingredient.pieceG ?: 60.0) else ingredient.quantity
}
