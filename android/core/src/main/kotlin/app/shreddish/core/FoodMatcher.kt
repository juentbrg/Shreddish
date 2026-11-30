package app.shreddish.core

import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs

/** Rapprochement d'un nom d'ingrédient libre avec un aliment Ciqual (portage de `FoodMatcher.swift`). */
object FoodMatcher {
    sealed class Outcome {
        data class Confident(val food: Food) : Outcome()
        data class Ambiguous(val foods: List<Food>) : Outcome()
        data object NotFound : Outcome()
    }

    private const val TIE_MARGIN = 0.2
    private const val MINIMUM_SCORE = 0.55
    private const val MACRO_TOLERANCE = 0.15

    private data class Candidate(val food: Food, val score: Double, val tokens: List<String>)

    fun match(name: String, catalog: FoodCatalog = FoodCatalog.shared, limit: Int = 5): Outcome {
        val ranked = ranked(name, catalog)
        val best = ranked.firstOrNull() ?: return Outcome.NotFound
        if (best.score < MINIMUM_SCORE) return Outcome.NotFound
        val query = tokens(name).toSet()
        ranked.firstOrNull { it.tokens.toSet() == query }?.let { return Outcome.Confident(it.food) }
        val close = ranked.takeWhile { best.score - it.score <= TIE_MARGIN }.map { it.food }
        if (close.all { interchangeable(it, best.food) }) return Outcome.Confident(best.food)
        return Outcome.Ambiguous(ranked.take(limit).map { it.food })
    }

    /** Candidats classés, meilleur d'abord. */
    fun rank(name: String, catalog: FoodCatalog = FoodCatalog.shared): List<Pair<Food, Double>> =
        ranked(name, catalog).map { it.food to it.score }

    private fun ranked(name: String, catalog: FoodCatalog): List<Candidate> {
        val query = tokens(name)
        if (query.isEmpty()) return emptyList()
        return catalog.candidatePositions(query)
            .map { Candidate(catalog.foods[it], score(query, catalog.tokens[it]), catalog.tokens[it]) }
            .sortedWith(
                compareByDescending<Candidate> { it.score }
                    .thenBy { it.food.name.codePointCount(0, it.food.name.length) }
                    .thenBy { it.food.code },
            )
    }

    internal fun score(query: List<String>, food: List<String>): Double {
        val queryWords = query.toSet()
        val foodWords = food.toSet()
        var score = queryWords.intersect(foodWords).size.toDouble() / queryWords.size.toDouble()
        score -= 0.1 * (foodWords - queryWords - RAW - COOKED - NEUTRAL).size.toDouble()
        if (food.isNotEmpty() && food.first() == query.firstOrNull()) score += 0.15
        val wantsCooked = queryWords.any { it in COOKED }
        if (!wantsCooked && foodWords.any { it in COOKED }) score -= 0.2
        if (!wantsCooked && foodWords.any { it in RAW }) score += 0.1
        return score
    }

    internal fun interchangeable(a: Food, b: Food): Boolean {
        fun close(l: Double, r: Double, floor: Double) = abs(l - r) <= maxOf(floor, MACRO_TOLERANCE * maxOf(l, r))
        return close(a.per100g.kcal, b.per100g.kcal, 15.0) && close(a.per100g.proteinG, b.per100g.proteinG, 2.0) &&
            close(a.per100g.fatG, b.per100g.fatG, 2.0)
    }

    private val memo = ConcurrentHashMap<String, List<String>>()
    private val percent = Regex("""(\d+(?:[.,]\d+)?)\s*%""")

    /** Mots normalisés : sans accents, au singulier, synonymes ramenés au vocabulaire Ciqual ; « 0 % » → « p0 ». */
    fun tokens(text: String): List<String> = memo[text] ?: compute(text).also { if (memo.size < 8192) memo[text] = it }

    private fun compute(raw: String): List<String> {
        val text = percent.replace(TextNormalizer.basic(raw)) { " p${it.groupValues[1].replace(',', '.')} " }
        val pieces = mutableListOf<String>()
        val current = StringBuilder()
        for (c in text) {
            if (c.isLetter() || isNumber(c) || c == '.') current.append(c) else if (current.isNotEmpty()) {
                pieces += current.toString(); current.clear()
            }
        }
        if (current.isNotEmpty()) pieces += current.toString()
        return pieces.mapNotNull { piece ->
            var word = piece.trim('.')
            if (word.isEmpty() || word in STOP_WORDS) return@mapNotNull null
            val length = word.codePointCount(0, word.length)
            if (length > 3 && word.endsWith("x")) word = word.dropLast(1)
            else if (length > 3 && word.endsWith("s") && !word.endsWith("ss")) word = word.dropLast(1)
            SYNONYMS[word] ?: word
        }
    }

    /** Équivalent de `Character.isNumber` (Swift) : chiffres, fractions, nombres en lettres. */
    internal fun isNumber(c: Char) = c.isDigit() || Character.getType(c).let {
        it == Character.LETTER_NUMBER.toInt() || it == Character.OTHER_NUMBER.toInt()
    }

    private val STOP_WORDS = setOf(
        "de", "du", "des", "la", "le", "les", "aux", "au", "a", "en", "et", "avec", "sans", "l", "d", "ou", "pour",
        "type", "mg", "moulu", "moulue", "rape", "rapee", "surgele", "surgelee", "naturel",
    )
    private val SYNONYMS = mapOf(
        "boite" to "appertise", "conserve" to "appertise", "appertisee" to "appertise",
        "egouttee" to "egoutte", "seche" to "sec", "crue" to "cru", "cuite" to "cuit",
    )
    private val COOKED = setOf(
        "appertise", "cuit", "frit", "frite", "pane", "panee", "grille", "grillee", "roti", "rotie", "braise", "poele",
        "poelee", "bouilli", "bouillie", "sauce", "prepare", "preparee", "reconstitue", "reconstituee", "vapeur",
    )
    private val RAW = setOf("cru")
    private val NEUTRAL = setOf("chair", "peau", "viande", "standard", "entier", "entiere", "frai", "fraiche", "sec", "nature")
}

/** Recherche d'un aliment dans la table Ciqual (portage de `FoodSearch`) : les plus proches d'abord. */
object FoodSearch {
    fun search(query: String, catalog: FoodCatalog = FoodCatalog.shared, limit: Int = 30): List<Food> {
        if (query.trim().length < 2) return emptyList()
        return FoodMatcher.rank(query, catalog).take(limit).map { it.first }
    }
}
