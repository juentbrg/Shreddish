package app.shreddish.ai

import app.shreddish.core.AllergenFamily
import app.shreddish.core.Allergens
import app.shreddish.core.MacroTotals
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import java.net.HttpURLConnection
import java.net.URL

/** Produit emballé trouvé par code-barres (Open Food Facts, licence ODbL), valeurs pour 100 g. */
data class PackagedFood(
    val barcode: String, val name: String, val per100g: MacroTotals, val servingG: Double?,
    val allergens: Set<AllergenFamily> = emptySet(), val traces: Set<AllergenFamily> = emptySet(),
)

/** Recherche d'un produit par code-barres (portage de `OpenFoodFactsClient`) : seul le code-barres est envoyé. */
object OpenFoodFacts {
    const val ATTRIBUTION = "Produits emballés : Open Food Facts (ODbL)."

    enum class Failure { NOT_FOUND, INCOMPLETE, NETWORK }
    class Error(val failure: Failure) : Exception(failure.name)

    suspend fun product(barcode: String, unknownName: (String) -> String): PackagedFood = withContext(Dispatchers.IO) {
        val digits = barcode.filter { it.isDigit() }
        if (digits.isEmpty()) throw Error(Failure.NOT_FOUND)
        val fields = "product_name,product_name_fr,brands,nutriments,serving_quantity,allergens_tags,traces_tags"
        val body = try {
            val connection = URL("https://world.openfoodfacts.org/api/v2/product/$digits.json?fields=$fields").openConnection() as HttpURLConnection
            connection.connectTimeout = 10_000
            connection.readTimeout = 10_000
            connection.setRequestProperty("User-Agent", "Shreddish/0.1 (Android)")
            val status = connection.responseCode
            if (status != 200 && status != 404) throw Error(Failure.NETWORK)
            (if (status == 200) connection.inputStream else connection.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
        } catch (e: Error) {
            throw e
        } catch (e: Exception) {
            throw Error(Failure.NETWORK)
        }
        parse(body, digits, unknownName)
    }

    fun parse(body: String, barcode: String, unknownName: (String) -> String): PackagedFood {
        val json = runCatching { Json.parseToJsonElement(body) as? JsonObject }.getOrNull() ?: throw Error(Failure.NOT_FOUND)
        if ((json["status"] as? JsonPrimitive)?.intOrNull != 1) throw Error(Failure.NOT_FOUND)
        val product = json["product"] as? JsonObject ?: throw Error(Failure.NOT_FOUND)
        val nutriments = product["nutriments"] as? JsonObject ?: JsonObject(emptyMap())
        fun value(key: String) = (nutriments[key] as? JsonPrimitive)?.let { it.doubleOrNull ?: it.contentOrNull?.toDoubleOrNull() }
        val protein = value("proteins_100g")
        val carbs = value("carbohydrates_100g")
        val fat = value("fat_100g")
        val kcal = value("energy-kcal_100g")
            ?: if (protein != null && carbs != null && fat != null) 4 * protein + 4 * carbs + 9 * fat else throw Error(Failure.INCOMPLETE)
        fun text(key: String) = (product[key] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotEmpty() }
        val brand = text("brands")?.split(',')?.firstOrNull()
        val name = listOfNotNull(text("product_name_fr") ?: text("product_name") ?: unknownName(barcode), brand).joinToString(" · ")
        fun tags(key: String) = ((product[key] as? JsonArray) ?: JsonArray(emptyList())).mapNotNull { (it as? JsonPrimitive)?.contentOrNull?.let(Allergens::openFoodFacts) }.toSet()
        val serving = (product["serving_quantity"] as? JsonPrimitive)?.let { it.doubleOrNull ?: it.contentOrNull?.toDoubleOrNull() }
        return PackagedFood(barcode, name, MacroTotals(kcal, protein ?: 0.0, carbs ?: 0.0, fat ?: 0.0), serving, tags("allergens_tags"), tags("traces_tags"))
    }
}
