package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlin.test.Test
import kotlin.test.assertEquals

/** Lecture des réponses de l'IA identique à Swift (`shared/golden/decoding.json`). */
class DecodingGoldenTest {
    private val json = Json { explicitNulls = false; encodeDefaults = true }

    private inline fun <reified T> outcome(body: () -> T): JsonElement = try {
        buildJsonObject { put("ok", json.encodeToJsonElement(body())) }
    } catch (e: AIError.Infeasible) {
        buildJsonObject { put("infeasible", e.reason) }
    } catch (e: AIError.InvalidOutput) {
        buildJsonObject { put("error", "invalid_output") }
    }

    private fun live(m: LiveMeal) = buildJsonObject {
        put("day", m.day); put("name", m.name)
        m.type?.let { put("type", it.raw) }; m.kcal?.let { put("kcal", it) }; m.time?.let { put("time", it) }
    }

    private fun prep(r: PrepSessionResponse) = buildJsonObject {
        put("duration_minutes", r.durationMinutes)
        put("steps", buildJsonArray { r.steps.forEach { add(kotlinx.serialization.json.JsonPrimitive(it)) } })
        put("meals", buildJsonArray { r.meals.forEach { m -> add(buildJsonObject { put("index", m.index); put("steps", json.encodeToJsonElement(m.steps)) }) } })
    }

    @Test
    fun decoding() {
        val file = Shared.json("golden/decoding.json")
        val failures = mutableListOf<String>()
        file["cases"]!!.jsonArray.forEachIndexed { index, c ->
            val o = c.jsonObject
            val text = o["input"]!!.jsonPrimitive.content
            val result = when (o["kind"]!!.jsonPrimitive.content) {
                "week" -> outcome { AIResponseDecoder.decodeWeek(text) }
                "day" -> outcome { AIResponseDecoder.decodeDay(text) }
                "meal" -> outcome { AIResponseDecoder.decodeMeal(text) }
                "recipe" -> outcome { AIResponseDecoder.decodeRecipe(text) }
                "prep_session" -> try { buildJsonObject { put("ok", prep(AIResponseDecoder.decodePrepSession(text))) } }
                    catch (e: AIError.InvalidOutput) { buildJsonObject { put("error", "invalid_output") } }
                else -> outcome { AIResponseDecoder.decodeFoodChoices(text) }
            }
            jsonDiff(result, o["result"]!!)?.let { failures += "cas $index ${o["kind"]} : $it" }
        }
        file["live"]!!.jsonArray.forEachIndexed { index, l ->
            val o = l.jsonObject
            val text = o["text"]!!.jsonPrimitive.content
            for (p in o["prefixes"]!!.jsonArray) {
                val n = p.jsonObject["length"]!!.jsonPrimitive.int
                val prefix = text.substring(0, text.offsetByCodePoints(0, n))
                val got = buildJsonArray { LiveMeals.meals(prefix).forEach { add(live(it)) } }
                jsonDiff(got, p.jsonObject["meals"]!!)?.let { failures += "flux $index préfixe $n : $it" }
            }
            for (r in o["reads"]!!.jsonArray) {
                val size = r.jsonObject["chunk"]!!.jsonPrimitive.int
                val reader = LiveMeals.Reader()
                val counts = mutableListOf<Int>()
                var cut = 0
                var last = emptyList<LiveMeal>()
                while (cut < text.length) {
                    cut = runCatching { text.offsetByCodePoints(cut, size) }.getOrDefault(text.length)
                    last = reader.read(text.substring(0, cut))
                    counts += last.size
                }
                val expected = r.jsonObject["counts"]!!.jsonArray.map { it.jsonPrimitive.int }
                if (counts != expected) failures += "flux $index morceaux $size : comptes ${counts.size} ≠ ${expected.size} (${counts.zip(expected).indexOfFirst { it.first != it.second }})"
                jsonDiff(buildJsonArray { last.forEach { add(live(it)) } }, r.jsonObject["meals"]!!)?.let { failures += "flux $index morceaux $size : $it" }
            }
        }
        assertEquals(emptyList(), failures, failures.take(10).joinToString("\n"))
    }
}
