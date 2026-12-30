package app.shreddish.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import java.util.Locale
import kotlin.math.abs

@Serializable
data class PromptSlot(val type: MealType, val time: String)

/** Préférences transmises à l'IA (portage de `PromptPreferences`), JSON snake_case, champs absents omis. */
@Serializable
data class PromptPreferences(
    @SerialName("meals_per_day") val mealsPerDay: Int,
    @SerialName("max_prep_minutes") val maxPrepMinutes: Int,
    @SerialName("weekly_budget_eur") val weeklyBudgetEur: Double,
    @SerialName("budget_tolerance") val budgetTolerance: Double,
    val allergies: List<String>,
    @SerialName("disliked_foods") val dislikedFoods: List<String>,
    @SerialName("liked_foods") val likedFoods: List<String>,
    val equipment: List<String>,
    @SerialName("batch_cooking") val batchCooking: Boolean,
    @SerialName("ingredient_availability") val ingredientAvailability: IngredientAvailability,
    @SerialName("owned_supplements") val ownedSupplements: List<OwnedSupplement> = emptyList(),
    @SerialName("training_time") val trainingTime: String? = null,
    @SerialName("training_sessions_per_week") val trainingSessionsPerWeek: Int? = null,
    @SerialName("eating_window") val eatingWindow: String? = null,
    val diets: List<String>? = null,
    val language: String? = null,
    @SerialName("day_structure") val dayStructure: List<PromptSlot>? = null,
    /** Achats malins acceptés (spec 027, FR-2711) : prix des repères seulement, jamais envoyés. */
    @kotlinx.serialization.Transient val acceptedSmartBuys: List<String> = emptyList(),
    /** Façon de manger (spec 027, FR-2719). */
    val variety: Variety = Variety.BALANCED,
)

/** Messages envoyés à l'IA (portage de `PromptBuilder.swift`). Consignes : fichiers de `backend/prompts`. */
object PromptBuilder {
    val json = Json { explicitNulls = false; encodeDefaults = true; ignoreUnknownKeys = true }

    private fun resource(name: String) = PromptBuilder::class.java.getResourceAsStream("/prompts/$name")!!.bufferedReader().readText()

    val systemInstructions by lazy { resource("system.txt") }
    val recipeInstructions by lazy { resource("recipe.txt") }
    val foodMatchInstructions by lazy { resource("food_match.txt") }
    val prepSessionInstructions by lazy { resource("prep_session.txt") }

    /** Schéma JSON strict d'une réponse (`shared/ai/schemas.json`). */
    fun schema(kind: String): JsonObject = schemas[kind]!!.jsonObject

    private val schemas by lazy {
        Json.parseToJsonElement(PromptBuilder::class.java.getResourceAsStream("/ai/schemas.json")!!.bufferedReader().readText()).jsonObject
    }

    @Serializable
    data class Targets(
        val kcal: Int,
        @SerialName("protein_g") val proteinG: Int,
        @SerialName("carbs_g") val carbsG: Int,
        @SerialName("fat_g") val fatG: Int,
    ) {
        companion object {
            fun of(t: MacroTotals) = Targets(
                maxOf(0.0, t.kcal).roundedSwift().toInt(), maxOf(0.0, t.proteinG).roundedSwift().toInt(),
                maxOf(0.0, t.carbsG).roundedSwift().toInt(), maxOf(0.0, t.fatG).roundedSwift().toInt(),
            )
        }
    }

    @Serializable
    data class MealSummary(
        val type: MealType, val name: String, val kcal: Int,
        @SerialName("protein_g") val proteinG: Int, @SerialName("carbs_g") val carbsG: Int, @SerialName("fat_g") val fatG: Int,
    )

    @Serializable
    data class PantryItem(val name: String, val quantity: Double, val unit: String) {
        companion object { fun of(i: IngredientDTO) = PantryItem(i.name, i.quantity, i.unit) }
    }

    @Serializable
    data class RecipeItem(val type: MealType, val name: String, val ingredients: List<PantryItem>)

    @Serializable
    data class Input(
        val task: String,
        val targets: Targets,
        val goal: Goal,
        val preferences: PromptPreferences,
        @SerialName("day_offset") val dayOffset: Int? = null,
        @SerialName("day_count") val dayCount: Int? = null,
        @SerialName("existing_day_meals") val existingDayMeals: List<MealSummary>? = null,
        @SerialName("meal_type_to_replace") val mealTypeToReplace: MealType? = null,
        @SerialName("remaining_targets") val remainingTargets: Targets? = null,
        @SerialName("avoid_meal_names") val avoidMealNames: List<String>? = null,
        @SerialName("cost_limit_eur") val costLimitEur: Double? = null,
        @SerialName("previous_attempt_feedback") val previousAttemptFeedback: String? = null,
        @SerialName("ingredients_to_use") val ingredientsToUse: List<PantryItem>? = null,
        @SerialName("recipes_to_include") val recipesToInclude: List<RecipeItem>? = null,
        @SerialName("budget_guide") val budgetGuide: GuidePayload? = null,
        /** Envies choisies dans une liste fermée (spec 014, FR-1411). */
        @SerialName("cravings") val cravings: List<Craving>? = null,
    )

    /** Repères de budget envoyés à l'IA (spec 027, FR-2708). */
    @Serializable
    data class GuidePayload(
        @SerialName("minimum_eur") val minimumEur: Double? = null,
        @SerialName("budget_level") val budgetLevel: String? = null,
        @SerialName("protein_ceiling_eur_per_100g_protein") val proteinCeiling: Double,
        val proteins: List<GuideProtein>,
        val cheap: List<String>,
        val pricey: List<String>,
        /** Semaine : déjeuners et dîners au plus par protéine principale (FR-2719). */
        @SerialName("main_protein_max_meals") val mainProteinMaxMeals: Int? = null,
    )

    @Serializable
    data class GuideProtein(val name: String, @SerialName("eur_per_100g_protein") val eurPer100gProtein: Double, @SerialName("protein_g") val proteinG: Int, val lean: Boolean)

    /** Repères pour une portion : `days` jours au minimum (null : pas de minimum), budget d'un jour pour le plafond. */
    private fun guide(targets: MacroTotals, preferences: PromptPreferences, days: Int?, dailyBudgetEur: Double, mainMeals: Int? = null): GuidePayload? {
        val guide = guide(targets, preferences)
        if (guide.proteins.isEmpty()) return null
        return GuidePayload(
            days?.let { guide.minimumEur(it) }, guide.level(dailyBudgetEur)?.raw, guide.proteinCeiling(dailyBudgetEur),
            guide.proteins.map { GuideProtein(it.name, it.eurPer100gProtein, it.proteinG.roundedSwift().toInt(), it.lean) },
            guide.cheap, guide.pricey, mainMeals?.let { preferences.variety.proteinCap(it) },
        )
    }

    /** Repères du budget pour la variété : sources de protéines chiffrées (mêmes que le guide envoyé). */
    fun guide(targets: MacroTotals, preferences: PromptPreferences) = BudgetGuide.make(
        targets, preferences.dislikedFoods, preferences.allergies, preferences.diets.orEmpty().mapNotNull(Diets::of),
        preferences.acceptedSmartBuys.toSet(), preferences.variety,
    )

    /** Déjeuners et dîners par jour : ceux de la structure choisie, sinon 2. */
    fun mainMealsPerDay(preferences: PromptPreferences) =
        preferences.dayStructure?.let { slots -> maxOf(1, slots.count { it.type == MealType.LUNCH || it.type == MealType.DINNER }) } ?: 2

    private fun pantry(items: List<IngredientDTO>) = items.takeIf { it.isNotEmpty() }?.map(PantryItem::of)
    private fun recipes(items: List<MealDTO>) = items.takeIf { it.isNotEmpty() }?.map { RecipeItem(it.type, it.name, it.ingredients.map(PantryItem::of)) }

    fun weekInput(
        targets: MacroTotals, goal: Goal, preferences: PromptPreferences, feedback: String? = null,
        pantry: List<IngredientDTO> = emptyList(), recipes: List<MealDTO> = emptyList(), dayCount: Int = 7,
    ) = json.encodeToString(Input.serializer(), Input(
        "week", Targets.of(targets), goal, preferences, dayCount = dayCount, previousAttemptFeedback = feedback,
        ingredientsToUse = pantry(pantry), recipesToInclude = recipes(recipes),
        budgetGuide = guide(targets, preferences, dayCount, preferences.weeklyBudgetEur / maxOf(dayCount, 1), dayCount * mainMealsPerDay(preferences)),
    ))

    fun dayInput(
        targets: MacroTotals, goal: Goal, preferences: PromptPreferences, dayOffset: Int, avoidMealNames: List<String>,
        costLimitEur: Double, feedback: String? = null, pantry: List<IngredientDTO> = emptyList(), recipes: List<MealDTO> = emptyList(),
    ) = json.encodeToString(Input.serializer(), Input(
        "day", Targets.of(targets), goal, preferences, dayOffset = dayOffset, avoidMealNames = avoidMealNames,
        costLimitEur = BudgetMath.cents(costLimitEur), previousAttemptFeedback = feedback, ingredientsToUse = pantry(pantry),
        recipesToInclude = recipes(recipes), budgetGuide = guide(targets, preferences, 1, costLimitEur),
    ))

    fun replaceMealInput(
        targets: MacroTotals, goal: Goal, preferences: PromptPreferences, dayOffset: Int, existingDayMeals: List<MealDTO>,
        mealTypeToReplace: MealType, avoidMealNames: List<String>, costLimitEur: Double, feedback: String? = null,
        cravings: List<Craving> = emptyList(), budgetDays: Int = 7,
    ): String {
        val remaining = targets - Totals.planned(existingDayMeals)
        val summaries = existingDayMeals.map {
            MealSummary(it.type, it.name, it.kcal.roundedSwift().toInt(), it.proteinG.roundedSwift().toInt(),
                it.carbsG.roundedSwift().toInt(), it.fatG.roundedSwift().toInt())
        }
        return json.encodeToString(Input.serializer(), Input(
            "replace_meal", Targets.of(targets), goal, preferences, dayOffset = dayOffset, existingDayMeals = summaries,
            mealTypeToReplace = mealTypeToReplace, remainingTargets = Targets.of(remaining), avoidMealNames = avoidMealNames,
            costLimitEur = BudgetMath.cents(costLimitEur), previousAttemptFeedback = feedback,
            budgetGuide = guide(targets, preferences, null, preferences.weeklyBudgetEur / maxOf(budgetDays, 1)), cravings = cravings.ifEmpty { null },
        ))
    }

    /** Montant comme l'interpolation Swift d'un `Double` (« 71.4 », « 9.0 »). */
    private fun swiftNumber(value: Double) = value.toString()

    private fun twoDecimals(value: Double) = String.format(Locale.ROOT, "%.2f", value)

    fun overBudgetFeedback(costEur: Double, ceilingEur: Double, expensive: List<IngredientDTO> = emptyList()): String {
        val items = expensive.joinToString(", ") { "${it.name} ${twoDecimals(it.costEur)} €" }
        return "Proposition précédente : ${swiftNumber(BudgetMath.cents(costEur))} € au prix moyen en supermarché, pour un plafond de " +
            "${swiftNumber(BudgetMath.cents(ceilingEur))} €." + (if (items.isEmpty()) "" else " Les plus chers : $items.") +
            " Remplace les produits chers par les protéines les moins chères de budget_guide, macros identiques."
    }

    /** `elasticStarch` faux : jour sans féculent souple, glucides non ajustables (spec 033, FR-3304). */
    fun offTargetFeedback(totals: MacroTotals, targets: MacroTotals, elasticStarch: Boolean = true): String {
        fun gap(value: Double, target: Double, label: String, unit: String): String? {
            val difference = (value - target).roundedSwift().toInt()
            if (target <= 0 || abs(difference.toDouble()) / target <= 0.1) return null
            return "$label ${if (difference > 0) "+" else ""}$difference $unit"
        }
        val gaps = listOfNotNull(
            gap(totals.kcal, targets.kcal, "kcal", "kcal"), gap(totals.proteinG, targets.proteinG, "protéines", "g"),
            gap(totals.carbsG, targets.carbsG, "glucides", "g"), gap(totals.fatG, targets.fatG, "lipides", "g"),
        )
        return "Valeurs réelles (table Ciqual) de ta proposition précédente pour ce jour, écart à la cible : " +
            gaps.joinToString(", ") + ". Change la composition des repas pour corriger ces écarts." +
            (if (elasticStarch) "" else " $ELASTIC_STARCH_FEEDBACK")
    }

    /**
     * Jour aux protéines en trop (plus de 10 % au-dessus de la cible) : d'où elles viennent et quoi changer, chiffré
     * (spec 033, notes du 2026-12-16). null sans excès.
     */
    fun proteinExcessFeedback(load: ProteinLoad, totals: MacroTotals, targets: MacroTotals): String? {
        if (targets.proteinG <= 0 || totals.proteinG <= 1.1 * targets.proteinG) return null
        fun grams(value: Double) = value.roundedSwift().toInt()
        val text = StringBuilder("Protéines en trop : ${grams(totals.proteinG)} g pour ${grams(targets.proteinG)} g, dont ")
            .append("${grams(load.starchProteinG)} g déjà apportés par les féculents.")
        val sources = load.dense.take(4).map { "${it.name.lowercase()} (${it.meals} repas, ${grams(it.proteinG)} g)" }
        if (sources.isNotEmpty()) text.append(" Sources denses : ${sources.joinToString(", ")}.")
        text.append(" Garde une seule source dense par déjeuner et dîner")
        if (load.dense.any { it.outsideMains }) {
            text.append(" ; retire d'abord celles du petit-déjeuner et des collations (fruit, pain, compote, céréales à la place)")
        }
        text.append(".")
        if (load.proteinRichStarches.isNotEmpty()) {
            text.append(" Remplace ${load.proteinRichStarches.joinToString(", ") { it.lowercase() }} par riz, pâtes, semoule ou pommes de terre.")
        }
        if (totals.carbsG < 0.9 * targets.carbsG) {
            text.append(" Ajoute ${grams(targets.carbsG - totals.carbsG)} g de glucides par des féculents pauvres en protéines ")
                .append("(riz, pâtes, semoule, pommes de terre) et des fruits.")
        }
        return text.toString()
    }

    /**
     * Jour régénéré : compositions et protéines principales déjà au maximum sur les autres jours de la période, pour que
     * le nouveau jour ne crée pas de répétition (FR-2720). null si rien n'est au maximum.
     */
    fun dayVarietyFeedback(days: List<DayPlanDTO>, dayOffset: Int, variety: Variety, catalog: FoodCatalog = FoodCatalog.shared): String? {
        val cap = variety.proteinCap(VarietyCheck.mainMeals(days))
        val combos = LinkedHashMap<List<String>, Int>()
        val proteins = LinkedHashMap<String, Int>()
        for (meal in days.filter { it.dayOffset != dayOffset }.flatMap { it.meals }) {
            if ((meal.type != MealType.LUNCH && meal.type != MealType.DINNER) || meal.prepSessionRef != null) continue
            val signature = VarietyCheck.signature(meal, catalog)
            if (signature.isNotEmpty()) combos[signature] = (combos[signature] ?: 0) + 1
            VarietyCheck.mainProtein(meal, catalog)?.let { proteins[it] = (proteins[it] ?: 0) + 1 }
        }
        val fullCombos = combos.filter { it.value >= variety.maxRepeats }.keys.map { it.joinToString(" + ") }.sorted()
        val fullProteins = proteins.filter { it.value >= VarietyCheck.cap(it.key, cap) }.keys.sorted()
        val lastProteins = proteins.filter { it.value == VarietyCheck.cap(it.key, cap) - 1 }.keys.sorted()
        val parts = buildList {
            if (fullCombos.isNotEmpty()) add("compositions déjà ${variety.maxRepeats} fois, à éviter : ${fullCombos.joinToString(", ")}")
            if (fullProteins.isNotEmpty()) add("protéines principales au maximum, à éviter : ${fullProteins.joinToString(", ")}")
            if (lastProteins.isNotEmpty()) add("dans un seul déjeuner ou dîner au plus : ${lastProteins.joinToString(", ")}")
        }
        if (parts.isEmpty()) return null
        return "Variété (autres jours de la période) : " + parts.joinToString(" ; ") + "."
    }

    /** Jour sans féculent souple (spec 033, FR-3304) : ajouté au retour chiffré d'un jour hors cible. */
    const val ELASTIC_STARCH_FEEDBACK = "Aucun féculent souple ce jour-là : riz et pain ne sont pas ajustés par " +
        "l'application ; mets dans au moins un repas des pâtes, pommes de terre, semoule, boulgour, quinoa, " +
        "légumineuses ou flocons d'avoine."

    fun varietyFeedback(signatures: List<List<String>>, times: Int = 2): String {
        val combos = signatures.joinToString(", ") { it.joinToString(" + ") }
        return "Déjeuner ou dîner trop proche des autres jours ($combos déjà $times fois cette semaine) : change la protéine principale ou le féculent."
    }

    /** Déjeuner ou dîner dont la protéine principale revient trop (FR-2719). */
    fun proteinFeedback(protein: String, times: Int) =
        "Protéine principale « $protein » déjà dans $times déjeuners et dîners cette semaine : prends une autre source de protéines"

    /**
     * Repas à remplacer pour la variété (FR-2719) : protéine trop présente ou composition répétée, protéines déjà au
     * maximum à éviter, sources maigres du guide encore possibles (les moins chères, repas restants).
     */
    fun varietyFeedback(repeated: VarietyCheck.Repeat, days: List<DayPlanDTO>, variety: Variety, guide: BudgetGuide): String {
        val counts = VarietyCheck.proteinCounts(days)
        val cap = variety.proteinCap(VarietyCheck.mainMeals(days))
        var text = repeated.protein?.let { "${proteinFeedback(it, counts[it] ?: cap)} (maximum $cap)." }
            ?: varietyFeedback(listOf(repeated.signature), variety.maxRepeats)
        val full = counts.filter { it.value >= VarietyCheck.cap(it.key, cap) }.keys.sorted()
        if (full.isNotEmpty()) text += " Déjà au maximum, à éviter : ${full.joinToString(", ")}."
        val seen = HashSet<String>()
        val options = guide.proteins.filter {
            it.lean && it.proteinG >= VarietyCheck.MIN_PROTEIN_G && it.word.isNotEmpty() &&
                (counts[it.word] ?: 0) < VarietyCheck.cap(it.word, cap) && seen.add(it.word)
        }.take(3).map { "${it.name} (encore ${VarietyCheck.cap(it.word, cap) - (counts[it.word] ?: 0)})" }
        text += if (options.isEmpty()) " Complète avec œufs, laitages ou légumineuses en gardant les protéines de la cible."
        else " Prends plutôt : ${options.joinToString(", ")} ; garde les protéines de la cible."
        return text
    }

    fun budgetRefusalFeedback(reason: String) =
        "Refus précédent : « $reason ». Le budget n'est jamais un motif de refus : infeasible = null, " +
            "planning le moins cher possible, même au-dessus du budget."

    fun weekOverBudgetFeedback(
        weekCostEur: Double, budgetEur: Double, mealCostEur: Double, drop: List<String>, weekIngredients: List<String>,
    ): String {
        val bought = weekIngredients.take(12).joinToString(", ")
        return "Courses de la semaine : ${swiftNumber(BudgetMath.cents(weekCostEur))} € au prix moyen en supermarché (paquets entiers), " +
            "au-dessus du budget de ${swiftNumber(BudgetMath.cents(budgetEur))} €. Ce repas coûte ${swiftNumber(BudgetMath.cents(mealCostEur))} €." +
            (if (drop.isEmpty()) "" else " Sans : ${drop.joinToString(", ")} (lignes les plus chères des courses).") +
            " Propose un repas moins cher, même moment, macros proches, protéine principale parmi les moins chères " +
            "de budget_guide." +
            (if (bought.isEmpty()) "" else " Réutilise de préférence ces ingrédients déjà achetés pour la semaine : $bought.")
    }

    @Serializable
    data class RecipeItemPayload(val name: String, val quantity: Double, val unit: String, val pieces: Double? = null, val flavor: String? = null)

    @Serializable
    data class RecipeMeal(
        val type: MealType, val name: String, val time: String? = null,
        @SerialName("prep_minutes") val prepMinutes: Int, val ingredients: List<RecipeItemPayload>,
    )

    @Serializable
    data class RecipeInput(
        val task: String = "recipe",
        val meal: RecipeMeal,
        @SerialName("supplement_doses") val supplementDoses: List<String>,
        val equipment: List<String>,
        @SerialName("training_time") val trainingTime: String? = null,
        val language: String? = null,
    )

    internal fun flavor(ingredient: String, supplements: List<OwnedSupplement>): String? {
        val name = TextNormalizer.singular(ingredient)
        return supplements.firstOrNull { name.contains(TextNormalizer.singular(it.name)) }?.flavor
    }

    private fun items(meal: MealDTO, preferences: PromptPreferences) = meal.ingredients.map {
        RecipeItemPayload(it.name, it.quantity, it.unit, WholeProduce.pieces(it), flavor(it.name, preferences.ownedSupplements))
    }

    fun recipeInput(meal: MealDTO, supplementDoses: List<String>, preferences: PromptPreferences) = json.encodeToString(
        RecipeInput.serializer(),
        RecipeInput(
            meal = RecipeMeal(meal.type, meal.name, meal.time, meal.prepMinutes, items(meal, preferences)),
            supplementDoses = supplementDoses, equipment = preferences.equipment, trainingTime = preferences.trainingTime,
            language = preferences.language,
        ),
    )

    /** Repas lié d'une session ; `riceSameDay` : son riz se cuit le jour J (FR-3313). */
    data class PrepSessionMeal(val dayOffset: Int, val label: String, val meal: MealDTO, val riceSameDay: Boolean = false)

    @Serializable
    data class PrepSession(@SerialName("day_offset") val dayOffset: Int, val title: String, val outline: List<String>)

    @Serializable
    data class PrepMeal(
        val index: Int, val label: String, @SerialName("days_after_session") val daysAfterSession: Int, val type: MealType,
        val name: String, val ingredients: List<RecipeItemPayload>,
        /** Riz cuit le jour J, retiré de `ingredients` ; absent sinon. */
        @SerialName("cook_same_day") val cookSameDay: List<RecipeItemPayload>? = null,
    )

    @Serializable
    data class PrepSessionInput(
        val task: String = "prep_session", val session: PrepSession, val meals: List<PrepMeal>,
        @SerialName("household_portions") val householdPortions: Double, val equipment: List<String>, val language: String? = null,
    )

    fun prepSessionInput(session: PrepSessionDTO, meals: List<PrepSessionMeal>, householdPortions: Double, preferences: PromptPreferences) =
        json.encodeToString(
            PrepSessionInput.serializer(),
            PrepSessionInput(
                session = PrepSession(session.dayOffset, session.title, session.steps),
                meals = meals.mapIndexed { index, item ->
                    val (rice, rest) = item.meal.ingredients.partition { item.riceSameDay && RigidStarch.rawRiceG(it) != null }
                    PrepMeal(
                        index, item.label, item.dayOffset - session.dayOffset, item.meal.type, item.meal.name,
                        items(item.meal.copy(ingredients = rest), preferences),
                        rice.takeIf { it.isNotEmpty() }?.let { items(item.meal.copy(ingredients = it), preferences) },
                    )
                },
                householdPortions = householdPortions, equipment = preferences.equipment, language = preferences.language,
            ),
        )

    @Serializable
    data class FoodMatchInput(val task: String = "food_match", val items: List<FoodQuestion>)

    fun foodMatchInput(questions: List<FoodQuestion>) = json.encodeToString(FoodMatchInput.serializer(), FoodMatchInput(items = questions))
}
