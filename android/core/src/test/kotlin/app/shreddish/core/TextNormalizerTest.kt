package app.shreddish.core

import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals

/** Normalisation identique à Swift sur toutes les chaînes vues par l'app (`shared/golden/normalization.json`). */
class TextNormalizerTest {
    @Test
    fun matchesSwiftOnEveryGoldenCase() {
        val failures = mutableListOf<String>()
        for (item in Shared.json("golden/normalization.json")["cases"]!!.jsonArray) {
            val case = item.jsonObject
            val input = case["input"]!!.jsonPrimitive.content
            val expected = mapOf(
                "basic" to case["basic"]!!.jsonPrimitive.content,
                "singular" to case["singular"]!!.jsonPrimitive.content,
                "words" to case["words"]!!.jsonArray.map { it.jsonPrimitive.content }.toString(),
                "without_dashes" to case["without_dashes"]!!.jsonPrimitive.content,
            )
            val actual = mapOf(
                "basic" to TextNormalizer.basic(input),
                "singular" to TextNormalizer.singular(input),
                "words" to TextNormalizer.words(input).toString(),
                "without_dashes" to TextNormalizer.withoutDashes(input),
            )
            for ((key, value) in expected) if (actual[key] != value) failures += "$key(${input}) : ${actual[key]} ≠ $value"
        }
        assertEquals(emptyList(), failures.take(20), "${failures.size} écarts")
    }
}
