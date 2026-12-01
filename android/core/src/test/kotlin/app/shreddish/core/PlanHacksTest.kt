package app.shreddish.core

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Portage de `PlanHacksTests.swift` (spec 027, FR-2718, FR-2719). */
class PlanHacksTest {
    private fun pork(grams: Double, code: Int = 28204) = IngredientDTO("Filet mignon de porc", grams, "g", Aisle.VIANDE_POISSON, 0.0, foodCode = code)
    private fun meal(ingredients: List<IngredientDTO>, type: MealType = MealType.LUNCH) =
        MealDTO(type, "Porc et riz", ingredients, prepMinutes = 20, kcal = 0.0, proteinG = 0.0, carbsG = 0.0, fatG = 0.0)

    @Test
    fun acceptedCutAppliesOnlyUnderTheMinimum() {
        val choices = mapOf("porc filet mignon" to true, "poulet filet" to false, "gluten ble" to true)
        assertTrue(PlanHacks.atGeneration(choices, tight = false).isEmpty())
        val under = PlanHacks.atGeneration(choices, tight = true)
        assertEquals(mapOf("porc filet mignon" to PlanHacks.Use.APPLIED, "poulet filet" to PlanHacks.Use.DECLINED), under)
        assertEquals(setOf("gluten ble"), PlanHacks.guideAccepted(choices, emptyMap()))
        assertEquals(setOf("gluten ble", "porc filet mignon"), PlanHacks.guideAccepted(choices, under))
    }

    @Test
    fun appliedHackNamesAndPricesWhatIsBought() {
        val swap = PriceCatalog.shared.smartBuy("porc filet mignon")!!
        val priced = NutritionResolver(cache = InMemoryFoodMatchCache()).priced(pork(200.0))
        val result = BudgetHack.applied(meal(listOf(priced)), setOf("porc filet mignon"))
        val line = result.ingredients.first()
        assertEquals("Rôti de porc dégraissé", line.name)
        assertEquals(28204, line.foodCode)
        assertTrue(abs(line.costEur - 0.2 * swap.perKg) < 0.02)
        val shopping = ShoppingListBuilder.build(result.ingredients, accepted = setOf("porc filet mignon")).first()
        assertEquals(swap.product.label, shopping.name)
        assertTrue(abs(shopping.totalQuantity - 200 / swap.yield) < 1)
        // Équivalent nommé par l'IA : rattaché au morceau d'origine.
        val roast = IngredientDTO("Rôti de porc", 150.0, "g", Aisle.VIANDE_POISSON, 0.0, foodCode = 28009)
        val routed = BudgetHack.applied(meal(listOf(roast)), setOf("porc filet mignon")).ingredients.first()
        assertEquals("porc filet mignon", PriceCatalog.shared.purchase(routed)?.product?.id)
    }

    @Test
    fun sameProteinEveryMainMealIsReplacedBeyondTheCap() {
        val starches = listOf(9119, 4008, 9810, 9610, 20585, 20501, 9340).map { IngredientDTO("Féculent", 80.0, "g", Aisle.EPICERIE, 0.0, foodCode = it) }
        val days = (0 until 7).map { offset ->
            DayPlanDTO(offset, listOf(
                meal(listOf(pork(190.0), starches[offset]), MealType.LUNCH),
                meal(listOf(pork(190.0, 28009), starches[(offset + 1) % 7]), MealType.DINNER),
            ))
        }
        assertEquals("porc", VarietyCheck.mainProtein(days[0].meals[0]))
        fun repeats(variety: Variety) = VarietyCheck.repeatedMeals(days, variety).let { all -> all.count { it.protein == null } to all.count { it.protein == "porc" } }
        assertEquals(0 to 7, repeats(Variety.ROUTINE))
        assertEquals(0 to 9, repeats(Variety.BALANCED))
        assertEquals(7 to 3, repeats(Variety.VARIED))
    }

    @Test
    fun varietyFeedbackNamesFullProteinsAndRemainingOptions() {
        val rice = IngredientDTO("Riz basmati cru", 80.0, "g", Aisle.EPICERIE, 0.0, foodCode = 9119)
        val days = (0 until 7).map { offset ->
            DayPlanDTO(offset, listOf(meal(listOf(pork(190.0), rice), MealType.LUNCH), meal(listOf(pork(190.0, 28009), rice), MealType.DINNER)))
        }
        val repeated = VarietyCheck.repeatedMeals(days, Variety.BALANCED).first()
        val guide = BudgetGuide.make(MacroTotals(2200.0, 170.0, 220.0, 70.0))
        val text = PromptBuilder.varietyFeedback(repeated, days, Variety.BALANCED, guide)
        assertEquals(
            "Déjeuner ou dîner trop proche des autres jours (porc + riz déjà 2 fois cette semaine) : change la protéine principale ou le féculent. " +
                "Déjà au maximum, à éviter : porc. Prends plutôt : Thon au naturel (encore 2), Filet de poulet (encore 5), Escalopes de dinde (encore 5) ; " +
                "garde les protéines de la cible.",
            text,
        )
    }

    @Test
    fun autoVarietyFollowsTheBudget() {
        val man = ProfileInput(Sex.MALE, 30, 188.0, 86.8, ActivityLevel.MODERATE, Goal.CUT)
        assertEquals(Variety.ROUTINE, BudgetProtein.adaptedVariety(man, BudgetProtein.Budget(50.0)))
        assertEquals(Variety.BALANCED, BudgetProtein.adaptedVariety(man, BudgetProtein.Budget(95.0)))
        assertEquals(Variety.VARIED, BudgetProtein.adaptedVariety(man, BudgetProtein.Budget(200.0)))
        assertEquals(Variety.VARIED, BudgetProtein.variety(man, BudgetProtein.Budget(50.0, variety = Variety.VARIED)))
        assertEquals(Variety.ROUTINE, BudgetProtein.variety(man, BudgetProtein.Budget(50.0, variety = Variety.VARIED, autoVariety = true)))
    }

    @Test
    fun cannedFishIsCappedAtTwoMainMeals() {
        val tuna = IngredientDTO("Thon au naturel", 140.0, "g", Aisle.EPICERIE, 0.0, foodCode = 26039)
        val starches = listOf(9119, 4008, 9810).map { IngredientDTO("Féculent", 80.0, "g", Aisle.EPICERIE, 0.0, foodCode = it) }
        val days = (0 until 3).map { DayPlanDTO(it, listOf(meal(listOf(tuna, starches[it]), MealType.LUNCH))) }
        assertEquals(listOf("thon"), VarietyCheck.repeatedMeals(days, Variety.ROUTINE).map { it.protein })
        assertEquals(1, VarietyCheck.healthRepeats(days, Variety.ROUTINE))
    }
}
