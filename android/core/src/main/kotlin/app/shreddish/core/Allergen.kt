package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * Les 14 allergènes UE (portage de `Allergen.swift`), règles lues dans `shared/rules/allergens.json`, exporté
 * depuis le code Swift. En cas de doute : refuser.
 */
class AllergenFamily(
    val id: String,
    val synonyms: List<String>,
    val words: List<String>,
    val allowedMentions: List<String>,
    val exemptingQualifiers: List<String>,
    val openFoodFactsTags: List<String>,
) {
    private val keyedWords = words.map { it to Allergens.key(it) }
    private val keyedMentions = allowedMentions.map(Allergens::key)
    private val keyedQualifiers = exemptingQualifiers.map(Allergens::key)

    /** Premier mot de la famille trouvé dans `text` ; `prose` : étapes rédigées, sans les mots ambigus. */
    fun match(text: String, prose: Boolean = false): String? {
        var normalized = " " + TextNormalizer.words(text).joinToString(" ") + " "
        if (keyedQualifiers.any { normalized.contains(" $it ") }) return null
        for (mention in keyedMentions) normalized = normalized.replace(" $mention ", " ")
        return keyedWords.firstOrNull { (word, key) ->
            !(prose && word in Allergens.ambiguousInProse) && normalized.contains(" $key ")
        }?.first
    }

    /** Le nom contient une mention sans la famille (« noix de coco » pour les fruits à coque). */
    fun mentionsSafeForm(text: String): Boolean {
        val normalized = " " + Allergens.key(text) + " "
        return (keyedMentions + keyedQualifiers).any { normalized.contains(" $it ") }
    }

    internal fun allowedKeys() = keyedMentions
}

object Allergens {
    private val rules: JsonObject by lazy {
        val text = Allergens::class.java.getResourceAsStream("/rules/allergens.json")!!.bufferedReader().readText()
        Json.parseToJsonElement(text).jsonObject
    }

    private fun JsonObject.strings(key: String) = this[key]!!.jsonArray.map { it.jsonPrimitive.content }

    /** Dans l'ordre du fichier, qui est celui du code Swift (premier conflit trouvé identique). */
    val all: List<AllergenFamily> by lazy {
        rules["families"]!!.jsonArray.map { item ->
            val f = item.jsonObject
            AllergenFamily(
                f["id"]!!.jsonPrimitive.content, f.strings("synonyms"), f.strings("words"), f.strings("allowed_mentions"),
                f.strings("exempting_qualifiers"), f.strings("open_food_facts_tags"),
            )
        }
    }

    val ambiguousInProse: Set<String> by lazy { rules.strings("ambiguous_in_prose").toSet() }
    private val seafoodTerms by lazy { rules.strings("seafood_terms").map(::key) }
    val ciqualDairyGroup by lazy { rules["ciqual_dairy_group"]!!.jsonPrimitive.int }
    val plantMarkers by lazy { rules.strings("ciqual_plant_markers") }

    fun family(id: String) = all.first { it.id == id }

    /** Forme comparable : mots normalisés. */
    fun key(text: String) = TextNormalizer.words(text).joinToString(" ")

    /** Étiquette Open Food Facts (« en:milk »). */
    fun openFoodFacts(tag: String): AllergenFamily? {
        val bare = tag.substringAfterLast(':')
        return all.firstOrNull { bare in it.openFoodFactsTags }
    }

    /** « Œufs (oeuf, quiche, etc.) » envoyé à l'IA → « Œufs » : les exemples ne sont pas d'autres allergies. */
    private fun withoutExamples(allergy: String) =
        if (allergy.endsWith(", etc.)")) allergy.substringBefore(" (") else allergy

    /** Familles visées par une allergie saisie ; vide pour un aliment hors des 14 (comparé mot à mot). */
    fun families(allergy: String): Set<AllergenFamily> {
        val allergy = withoutExamples(allergy)
        val text = key(allergy)
        if (text.isEmpty()) return emptySet()
        val found = linkedSetOf<AllergenFamily>()
        for (family in all) {
            var rest = " $text "
            for (mention in family.allowedKeys()) rest = rest.replace(" $mention ", " ")
            val named = family.synonyms.any { rest.contains(" ${key(it)} ") }
            if (named || family.match(allergy) != null) found += family
        }
        if (seafoodTerms.any { " $text ".contains(" $it ") }) {
            found += family("crustaceans")
            found += family("molluscs")
        }
        return found
    }
}

/** Conflit entre un plat et une allergie déclarée. */
data class AllergyConflict(val allergy: String, val food: String, val isTrace: Boolean = false)

/** Libellé du produit acheté pour un ingrédient (catalogue de prix). */
fun interface PurchaseLabels {
    fun label(ingredient: IngredientDTO): String?

    companion object {
        val NONE = PurchaseLabels { null }

        /** Catalogue de prix de l'app : produit acheté toujours lu, comme `AllergyGuard` iOS. */
        val CATALOG = PurchaseLabels { PriceCatalog.shared.purchase(it)?.product?.label }
    }
}

/** Vérification des allergies sur un plat (portage de `AllergyGuard`). */
object AllergyGuard {
    /** Allergies envoyées à l'IA, avec des exemples de chaque famille visée : « Lait (lait, fromage, …, etc.) ». */
    fun promptAllergies(allergies: List<String>): List<String> = allergies.map { allergy ->
        val families = Allergens.families(allergy)
        val examples = Allergens.all.filter { it in families }.flatMap { it.words.take(10) }
        if (examples.isEmpty()) allergy else "$allergy (${examples.joinToString(", ")}, etc.)"
    }

    private data class Text(val text: String, val shown: String, val secondary: Boolean)

    fun conflict(
        meal: MealDTO,
        allergies: List<String>,
        labels: PurchaseLabels = PurchaseLabels.CATALOG,
        catalog: FoodCatalog = FoodCatalog.shared,
    ): AllergyConflict? {
        val list = allergies.map { it.trim() }.filter { it.isNotEmpty() }
        if (list.isEmpty()) return null
        val texts = mutableListOf(Text(meal.name, meal.name, false))
        var dairyGroup: String? = null
        val milk = Allergens.family("milk")
        for (ingredient in meal.ingredients) {
            texts += Text(ingredient.name, ingredient.name, false)
            labels.label(ingredient)?.let { texts += Text(it, ingredient.name, true) }
            ingredient.foodCode?.let(catalog::food)?.let { food ->
                texts += Text(food.name, ingredient.name, true)
                val plant = Allergens.plantMarkers.any { TextNormalizer.containsWords(food.name, it) }
                if (food.group == Allergens.ciqualDairyGroup && !plant && dairyGroup == null &&
                    !milk.mentionsSafeForm(ingredient.name)
                ) dairyGroup = ingredient.name
            }
        }
        for (allergy in list) {
            val families = Allergens.families(allergy)
            if (families.isEmpty()) {
                val hit = texts.firstOrNull { TextNormalizer.containsWords(it.text, allergy) }?.shown
                    ?: meal.steps.firstOrNull { TextNormalizer.containsWords(it, allergy) }
                if (hit != null) return AllergyConflict(allergy, hit)
                continue
            }
            for (family in Allergens.all.filter { it in families }) {
                val hit = texts.firstOrNull { entry ->
                    !(entry.secondary && family.mentionsSafeForm(entry.shown)) && family.match(entry.text) != null
                }
                if (hit != null) return AllergyConflict(allergy, hit.shown)
                if (family === milk && dairyGroup != null) return AllergyConflict(allergy, dairyGroup!!)
                meal.steps.firstOrNull { family.match(it, prose = true) != null }?.let { return AllergyConflict(allergy, it) }
            }
        }
        return null
    }

    /** Produit emballé : allergènes déclarés, puis traces, puis nom du produit. */
    fun conflict(product: String, allergens: Set<AllergenFamily>, traces: Set<AllergenFamily>, allergies: List<String>): AllergyConflict? {
        for (allergy in allergies) {
            val families = Allergens.families(allergy)
            if (families.any { it in allergens }) return AllergyConflict(allergy, product)
            if (families.any { it in traces }) return AllergyConflict(allergy, product, isTrace = true)
            val named = if (families.isEmpty()) TextNormalizer.containsWords(product, allergy)
            else families.any { it.match(product) != null }
            if (named) return AllergyConflict(allergy, product)
        }
        return null
    }
}
