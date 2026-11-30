package app.shreddish.core

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.yield
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.util.Collections
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

/**
 * Orchestration de la génération, vérifiée par scénarios (mêmes cas que `PlanGeneratorTests.swift`) : client
 * scripté qui répond selon le contenu de la requête (requêtes parallèles servies dans n'importe quel ordre).
 */
class PlanGeneratorTest {
    private val targets = MacroTotals(2300.0, 170.0, 240.0, 70.0)

    private fun preferences(budget: Double = 300.0) = PromptPreferences(
        mealsPerDay = 4, maxPrepMinutes = 30, weeklyBudgetEur = budget, budgetTolerance = 0.1, allergies = emptyList(),
        dislikedFoods = emptyList(), likedFoods = emptyList(), equipment = emptyList(), batchCooking = false,
        ingredientAvailability = IngredientAvailability.EVERYWHERE,
    )

    private fun context(budget: Double = 300.0, allergies: List<String> = emptyList()) = GenerationContext.of(
        targets, Goal.CUT, preferences(budget).copy(allergies = allergies),
        GenerationConstraints(targets, 4, 30, budget, 0.1, false, allergies, emptyList()),
        budgetShare = 1.0, cache = InMemoryFoodMatchCache(),
    )

    /** Requête reçue : type de réponse et entrée JSON. */
    data class Call(val kind: ResponseKind, val input: JsonObject)

    /** `answer` : réponse selon la requête et son rang parmi celles du même type ; par défaut, le stub. */
    private class Scripted(val answer: (Call, Int) -> String? = { _, _ -> null }) : AIClient {
        val calls: MutableList<Call> = Collections.synchronizedList(mutableListOf())

        override suspend fun generate(kind: ResponseKind, instructions: String, input: String, onText: ((String) -> Unit)?): String {
            val call = Call(kind, Json.parseToJsonElement(input).jsonObject)
            val rank = synchronized(calls) { calls.count { it.kind == kind }.also { calls += call } }
            yield()
            return answer(call, rank) ?: StubAI.response(call.input)
        }

        fun count(kind: ResponseKind) = calls.count { it.kind == kind }
    }

    private fun weekOk(result: WeekGeneration, days: Int = 7) {
        assertEquals(days, result.plan.days.size)
        assertEquals((0 until days).toList(), result.plan.days.map { it.dayOffset })
        assertTrue(result.plan.days.all { it.meals.size == 4 })
        assertTrue(result.plan.days.flatMap { it.meals }.all { it.steps.isEmpty() && it.costEur > 0 })
    }

    @Test
    fun weekInOneCall() = runTest {
        val client = Scripted()
        val result = PlanGenerator(client).generateWeek(context())
        weekOk(result)
        assertEquals(listOf(ResponseKind.WEEK), client.calls.map { it.kind })
        // Pas de donnée personnelle dans la requête.
        assertTrue("weight" !in client.calls[0].input.toString() && "\"age\"" !in client.calls[0].input.toString())
    }

    @Test
    fun shorterPeriodScalesTheBudget() = runTest {
        val client = Scripted()
        weekOk(PlanGenerator(client).generateWeek(context(), dayCount = 3), days = 3)
        val input = client.calls[0].input
        assertEquals(3, input["day_count"]!!.jsonPrimitive.int)
        assertEquals(300.0 * 3 / 7, input["preferences"]!!.jsonObject["weekly_budget_eur"]!!.jsonPrimitive.double, 1e-9)
    }

    @Test
    fun invalidOutputIsRetriedOnce() = runTest {
        val client = Scripted { call, rank -> if (call.kind == ResponseKind.WEEK && rank == 0) """{"pas":"valide"}""" else null }
        weekOk(PlanGenerator(client).generateWeek(context()))
        assertEquals(2, client.count(ResponseKind.WEEK))
    }

    @Test
    fun timeoutFallsBackToDayRequests() = runTest {
        val client = Scripted { call, _ -> if (call.kind == ResponseKind.WEEK) throw AIError.Timeout else null }
        val result = PlanGenerator(client).generateWeek(context())
        weekOk(result)
        assertEquals(2, client.count(ResponseKind.WEEK))
        assertEquals((0..6).toSet(), client.calls.filter { it.kind == ResponseKind.DAY }.map { it.input["day_offset"]!!.jsonPrimitive.int }.toSet())
        assertEquals(7, client.count(ResponseKind.DAY))
    }

    @Test
    fun weekRefusalFallsBackToDayRequests() = runTest {
        val refusal = """{"infeasible":"Format de réponse trop long pour 7 jours.","prep_sessions":[],"days":[]}"""
        val client = Scripted { call, _ -> if (call.kind == ResponseKind.WEEK) refusal else null }
        weekOk(PlanGenerator(client).generateWeek(context()))
        assertEquals(1, client.count(ResponseKind.WEEK))
        assertEquals(7, client.count(ResponseKind.DAY))
    }

    @Test
    fun infeasibleReasonIsSurfaced() = runTest {
        val reason = "Allergies et temps de préparation incompatibles."
        val client = Scripted { call, _ ->
            if (call.kind == ResponseKind.WEEK) """{"infeasible":"$reason","prep_sessions":[],"days":[]}""" else """{"infeasible":"$reason","day":null}"""
        }
        assertEquals(AIError.Infeasible(reason), assertFailsWith<AIError.Infeasible> { PlanGenerator(client).generateWeek(context()) })
    }

    @Test
    fun budgetRefusalIsRetriedWithFeedback() = runTest {
        val refusal = """{"infeasible":"Budget de 60 € insuffisant.","prep_sessions":[],"days":[]}"""
        val client = Scripted { call, rank -> if (call.kind == ResponseKind.WEEK && rank == 0) refusal else null }
        weekOk(PlanGenerator(client).generateWeek(context()))
        assertEquals(2, client.count(ResponseKind.WEEK))
        assertTrue(client.calls[1].input["previous_attempt_feedback"]!!.jsonPrimitive.content.contains("jamais un motif de refus"))
    }

    @Test
    fun repeatedBudgetRefusalAnnouncesLargerBudget() = runTest {
        val refusal = """{"infeasible":"Prix trop élevés pour ce budget.","prep_sessions":[],"days":[]}"""
        val client = Scripted { call, rank -> if (call.kind == ResponseKind.WEEK && rank < 2) refusal else null }
        weekOk(PlanGenerator(client).generateWeek(context()))
        assertEquals(3, client.count(ResponseKind.WEEK))
        assertEquals(600.0, client.calls[2].input["preferences"]!!.jsonObject["weekly_budget_eur"]!!.jsonPrimitive.double)
    }

    @Test
    fun invalidKeyIsNotRetried() = runTest {
        val client = Scripted { _, _ -> throw AIError.InvalidKey }
        assertFailsWith<AIError.InvalidKey> { PlanGenerator(client).generateWeek(context()) }
        assertEquals(1, client.calls.size)
    }

    @Test
    fun offlineIsNotRetriedNorFallenBack() = runTest {
        val client = Scripted { _, _ -> throw AIError.Offline }
        assertFailsWith<AIError.Offline> { PlanGenerator(client).generateWeek(context()) }
        assertEquals(1, client.calls.size)
    }

    private fun beefAndTuna(days: List<DayPlanDTO>) =
        days.flatMap { it.meals }.flatMap { it.ingredients }.count { it.name.startsWith("Boeuf") || it.name.startsWith("Thon") }

    private fun cheap(text: String) = text.replace("Boeuf, steak haché 5% MG cru", "Poulet, filet sans peau cru")
        .replace("Thon, au naturel, appertisé, égoutté", "Poulet, filet sans peau cru")

    @Test
    fun overBudgetMealsAreReplacedCheaper() = runTest {
        val client = Scripted { call, _ -> if (call.kind == ResponseKind.MEAL) cheap(StubAI.response(call.input)) else null }
        val result = PlanGenerator(client).generateWeek(context(budget = 20.0))
        weekOk(result)
        assertEquals(PlanGenerator.MAX_COST_RETRIES, client.count(ResponseKind.MEAL))
        val feedback = client.calls.first { it.kind == ResponseKind.MEAL }.input["previous_attempt_feedback"]!!.jsonPrimitive.content
        assertTrue(feedback.contains("Courses de la semaine") && feedback.contains("déjà achetés"), feedback)
        val reference = PlanGenerator(Scripted { _, _ -> null }).generateWeek(context())
        assertTrue(beefAndTuna(result.plan.days) < beefAndTuna(reference.plan.days))
    }

    @Test
    fun weekStillAboveCeilingIsKeptWithWarning() = runTest {
        // Remplaçants refusés (réponse illisible) : semaine gardée et signalée, pas d'échec.
        val client = Scripted { call, _ -> if (call.kind == ResponseKind.MEAL) "{}" else null }
        val result = PlanGenerator(client).generateWeek(context(budget = 20.0))
        weekOk(result)
        assertTrue(client.count(ResponseKind.MEAL) > 0)
        assertTrue(result.warnings.any { it is ValidationIssue.WeekOverBudget }, result.warnings.toString())
    }

    /** Semaine du stub dont le jour 2 n'a que la moitié des portions : hors cible après ajustement borné. */
    private fun weekWithHungryDay(input: JsonObject): String {
        val week = Json.parseToJsonElement(StubAI.response(input)).jsonObject
        val text = week.toString()
        val days = AIResponseDecoder.decodeWeek(text).days.map { day ->
            if (day.dayOffset != 2) day else day.copy(meals = day.meals.map { m ->
                m.copy(ingredients = m.ingredients.map { it.copy(quantity = (it.quantity * 0.25).roundedSwift()) })
            })
        }
        return Json { explicitNulls = false; encodeDefaults = true }.encodeToString(WeekPlanDTO.serializer(), WeekPlanDTO(emptyList(), days))
    }

    @Test
    fun offTargetDayIsRegeneratedAndKeptWhenCloser() = runTest {
        val client = Scripted { call, _ -> if (call.kind == ResponseKind.WEEK) weekWithHungryDay(call.input) else null }
        val result = PlanGenerator(client).generateWeek(context())
        val dayCalls = client.calls.filter { it.kind == ResponseKind.DAY }
        assertEquals(listOf(2), dayCalls.map { it.input["day_offset"]!!.jsonPrimitive.int })
        assertTrue(dayCalls[0].input["previous_attempt_feedback"]!!.jsonPrimitive.content.isNotEmpty())
        assertTrue(result.plan.days[2].meals.all { it.name.endsWith("bis") })
    }

    @Test
    fun offTargetRegenerationIsDroppedWhenWorse() = runTest {
        val client = Scripted { call, _ ->
            when (call.kind) {
                ResponseKind.WEEK -> weekWithHungryDay(call.input)
                // Jour proposé encore plus loin de la cible : jour d'origine gardé.
                ResponseKind.DAY -> StubAI.response(JsonObject(call.input + ("targets" to Json.parseToJsonElement("""{"kcal":600,"protein_g":40,"carbs_g":60,"fat_g":15}"""))))
                else -> null
            }
        }
        val result = PlanGenerator(client).generateWeek(context())
        assertEquals(1, client.count(ResponseKind.DAY))
        assertTrue(result.plan.days[2].meals.all { it.name.endsWith("J3") })
    }

    @Test
    fun savedRecipeTouchingAnAllergyIsNeverSent() = runTest {
        val client = Scripted()
        val peanut = StubAI.meal(MealType.LUNCH, 0.25, targets, "x", combo = 0).let {
            it.copy(name = "Poulet satay", ingredients = it.ingredients + IngredientDTO("Beurre de cacahuète", 20.0, "g", Aisle.EPICERIE))
        }
        val safe = StubAI.meal(MealType.DINNER, 0.25, targets, "sûr").copy(name = "Poulet riz", steps = listOf("Cuire", "Servir"))
        PlanGenerator(client).generateWeek(context(allergies = listOf("Arachides")), recipes = listOf(peanut, safe))
        val names = client.calls[0].input["recipes_to_include"].toString()
        assertTrue("Poulet riz" in names && "satay" !in names, names)
    }

    @Test
    fun failedFoodMatchKeepsTheWeek() = runTest {
        val resolver = NutritionResolver(cache = InMemoryFoodMatchCache())
        val ambiguous = listOf("Fromage", "Yaourt", "Pain", "Jambon", "Lait").firstOrNull { name ->
            resolver.questions(listOf(StubAI.meal(MealType.LUNCH, 0.25, targets, "x").let { it.copy(ingredients = it.ingredients + IngredientDTO(name, 30.0, "g", Aisle.CREMERIE)) })).isNotEmpty()
        } ?: error("aucun nom ambigu")
        val client = Scripted { call, _ ->
            when (call.kind) {
                ResponseKind.WEEK -> {
                    val week = AIResponseDecoder.decodeWeek(StubAI.response(call.input))
                    val days = week.days.map { d -> d.copy(meals = d.meals.map { it.copy(ingredients = it.ingredients + IngredientDTO(ambiguous, 30.0, "g", Aisle.CREMERIE)) }) }
                    Json { explicitNulls = false; encodeDefaults = true }.encodeToString(WeekPlanDTO.serializer(), WeekPlanDTO(emptyList(), days))
                }
                ResponseKind.FOOD_MATCH -> throw AIError.Server(500)
                else -> null
            }
        }
        weekOk(PlanGenerator(client).generateWeek(context()))
        assertTrue(client.count(ResponseKind.FOOD_MATCH) >= 1)
    }

    @Test
    fun cancellationStopsWithoutFallback() = runTest {
        val started = CompletableDeferred<Unit>()
        val client = AIClient { _, _, _, _ -> started.complete(Unit); awaitCancellation() }
        var calls = 0
        val counting = AIClient { k, i, n, t -> calls += 1; client.generate(k, i, n, t) }
        val job = launch { PlanGenerator(counting).generateWeek(context()) }
        started.await()
        job.cancelAndJoin()
        assertEquals(1, calls)
    }

    // Jour, repas, coût

    @Test
    fun replaceMealChangesOnlyThatMeal() = runTest {
        val week = PlanGenerator(Scripted()).generateWeek(context()).plan
        val client = Scripted()
        val result = PlanGenerator(client).replaceMeal(context(), week.days, dayOffset = 2, mealIndex = 1, prepSessionIndexes = emptySet(), periodBudget = 300.0)
        assertEquals(MealType.LUNCH, result.meal.type)
        assertTrue(result.meal.name.contains("remplacé"))
        assertEquals("12:30", result.meal.time)
        val input = client.calls.first { it.kind == ResponseKind.MEAL }.input
        assertEquals("lunch", input["meal_type_to_replace"]!!.jsonPrimitive.content)
    }

    @Test
    fun regenerateDayKeepsTheOffset() = runTest {
        val week = PlanGenerator(Scripted()).generateWeek(context()).plan
        val client = Scripted()
        val result = PlanGenerator(client).regenerateDay(context(), week.days, dayOffset = 4, prepSessionIndexes = emptySet(), periodBudget = 300.0)
        assertEquals(4, result.day.dayOffset)
        assertTrue(result.day.meals.all { it.name.endsWith("bis") })
        assertNotEquals(week.days[4].meals.map { it.name }, result.day.meals.map { it.name })
    }

    @Test
    fun reduceCostKeepsLockedMeals() = runTest {
        val week = PlanGenerator(Scripted()).generateWeek(context()).plan
        val client = Scripted { call, _ -> if (call.kind == ResponseKind.MEAL) cheap(StubAI.response(call.input)) else null }
        val locked = week.days.flatMap { d -> d.meals.indices.map { "${d.dayOffset}-$it" } }.filter { it.startsWith("0-") }.toSet()
        val result = PlanGenerator(client).reduceCost(context(budget = 20.0), week.days, locked, periodBudget = 20.0)
        assertTrue(client.count(ResponseKind.MEAL) > 0)
        assertEquals(week.days[0], result.days[0])
        assertTrue(result.days.flatMap { it.meals }.any { it.name.contains("remplacé") })
    }

    @Test
    fun costlyMealsBreakTiesByDayThenRank() {
        val meal = StubAI.meal(MealType.LUNCH, 0.25, targets, "x")
        val days = (0..2).map { DayPlanDTO(it, listOf(meal.copy(costEur = 3.0), meal.copy(costEur = 3.0))) }
        val picked = PlanGenerator.costlyMeals(days, excess = 4.0, locked = setOf("0-0"), recipeNames = emptySet())
        assertEquals(listOf(PlanGenerator.MealSlot(0, 1, 3.0), PlanGenerator.MealSlot(1, 0, 3.0), PlanGenerator.MealSlot(1, 1, 3.0)), picked)
    }
}
