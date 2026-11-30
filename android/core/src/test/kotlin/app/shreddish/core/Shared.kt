package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonObject
import kotlin.math.abs
import java.io.File

/** Fichiers partagés avec l'app iOS (`shared/`), lus dans le dépôt. */
object Shared {
    private val repo = File(System.getProperty("shreddish.repo") ?: error("shreddish.repo absent"))

    fun json(path: String): JsonObject = Json.parseToJsonElement(repo.resolve("shared/$path").readText()).jsonObject
}

/** Différence entre deux JSON (nombres à 1e-9 près), null si identiques. */
fun jsonDiff(a: JsonElement, b: JsonElement, path: String = ""): String? = when {
    a is JsonObject && b is JsonObject -> if (a.keys != b.keys) "$path clés ${a.keys} ≠ ${b.keys}"
    else a.keys.firstNotNullOfOrNull { jsonDiff(a[it]!!, b[it]!!, "$path.$it") }
    a is JsonArray && b is JsonArray -> if (a.size != b.size) "$path taille ${a.size} ≠ ${b.size}"
    else a.indices.firstNotNullOfOrNull { jsonDiff(a[it], b[it], "$path[$it]") }
    a is JsonNull && b is JsonNull -> null
    a is JsonPrimitive && b is JsonPrimitive && a !is JsonNull && b !is JsonNull -> {
        val x = a.doubleOrNull; val y = b.doubleOrNull
        if (!a.isString && !b.isString && x != null && y != null) { if (abs(x - y) < 1e-9) null else "$path $x ≠ $y" }
        else if (a.isString == b.isString && a.content == b.content) null else "$path « ${a.content} » ≠ « ${b.content} »"
    }
    else -> "$path $a ≠ $b"
}
