package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import java.io.File

/** Fichiers partagés avec l'app iOS (`shared/`), lus dans le dépôt. */
object Shared {
    private val repo = File(System.getProperty("shreddish.repo") ?: error("shreddish.repo absent"))

    fun json(path: String): JsonObject = Json.parseToJsonElement(repo.resolve("shared/$path").readText()).jsonObject
}
