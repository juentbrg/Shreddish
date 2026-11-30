package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/** Format des échanges avec OpenAI (mêmes règles que `OpenAIClient.swift`). */
class OpenAIProtocolTest {
    @Test
    fun requestIsStrictAndNotStored() {
        val body = Json.parseToJsonElement(OpenAIProtocol.requestBody(ResponseKind.WEEK, "consignes", """{"task":"week"}""")).jsonObject
        assertEquals(OpenAIProtocol.MODEL, body["model"]!!.jsonPrimitive.content)
        assertEquals(false, body["store"]!!.jsonPrimitive.boolean)
        val format = body["text"]!!.jsonObject["format"]!!.jsonObject
        assertEquals("WeekPlanResponse", format["name"]!!.jsonPrimitive.content)
        assertEquals(true, format["strict"]!!.jsonPrimitive.boolean)
        assertEquals(PromptBuilder.schema("WeekPlanResponse"), format["schema"])
        assertEquals("low", body["reasoning"]!!.jsonObject["effort"]!!.jsonPrimitive.content)
        assertTrue("stream" !in body)
        val streamed = Json.parseToJsonElement(OpenAIProtocol.requestBody(ResponseKind.DAY, "c", "{}", model = "o-autre", stream = true)).jsonObject
        assertEquals(true, streamed["stream"]!!.jsonPrimitive.boolean)
        assertTrue("reasoning" !in streamed)
    }

    @Test
    fun statusesMapToErrors() {
        OpenAIProtocol.check(200, null)
        assertFailsWith<AIError.InvalidKey> { OpenAIProtocol.check(401, null) }
        assertFailsWith<AIError.InvalidKey> { OpenAIProtocol.check(403, null) }
        assertFailsWith<AIError.RateLimited> { OpenAIProtocol.check(429, null) }
        assertEquals(AIError.Server(503), assertFailsWith<AIError.Server> { OpenAIProtocol.check(503, null) })
        assertEquals(
            AIError.Unexpected("Modèle inconnu"),
            assertFailsWith<AIError.Unexpected> { OpenAIProtocol.check(400, """{"error":{"message":"Modèle inconnu"}}""") },
        )
        assertEquals(AIError.Unexpected("HTTP 404"), assertFailsWith<AIError.Unexpected> { OpenAIProtocol.check(404, "pas du json") })
    }

    @Test
    fun outputTextIsReadFromTheFirstMessage() {
        val body = """{"status":"completed","output":[{"type":"reasoning"},{"type":"message","content":[{"type":"output_text","text":"{\"a\":1}"}]}]}"""
        assertEquals("""{"a":1}""", OpenAIProtocol.outputText(body))
        assertFailsWith<AIError.Incomplete> { OpenAIProtocol.outputText("""{"status":"incomplete","output":[]}""") }
        assertFailsWith<AIError.Incomplete> {
            OpenAIProtocol.outputText("""{"status":"completed","output":[{"type":"message","content":[{"type":"refusal","refusal":"non"}]}]}""")
        }
        assertFailsWith<AIError.InvalidOutput> { OpenAIProtocol.outputText("""{"status":"completed","output":[]}""") }
        assertFailsWith<AIError.InvalidOutput> { OpenAIProtocol.outputText("<html>") }
    }

    @Test
    fun streamAccumulatesDeltas() {
        val seen = mutableListOf<String>()
        val stream = OpenAIProtocol.Stream { seen += it }
        listOf(
            "event: response.output_text.delta",
            """data: {"type":"response.created"}""",
            """data: {"type":"response.output_text.delta","delta":"{\"da"}""",
            "",
            """data: {"type":"response.output_text.delta","delta":"ys\":[]}"}""",
            "data: [DONE]",
            """data: {"type":"response.completed"}""",
        ).forEach(stream::line)
        assertEquals(listOf("""{"da""", """{"days":[]}"""), seen)
        assertEquals("""{"days":[]}""", stream.finish())
    }

    @Test
    fun streamFailuresWin() {
        val refused = OpenAIProtocol.Stream {}.apply {
            line("""data: {"type":"response.output_text.delta","delta":"x"}""")
            line("""data: {"type":"response.incomplete"}""")
        }
        assertFailsWith<AIError.Incomplete> { refused.finish() }
        val failed = OpenAIProtocol.Stream {}.apply { line("""data: {"type":"error","message":"boom"}""") }
        assertEquals(AIError.Server(500), assertFailsWith<AIError.Server> { failed.finish() })
        assertFailsWith<AIError.InvalidOutput> { OpenAIProtocol.Stream {}.finish() }
    }
}
