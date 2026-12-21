package app.shreddish.core

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Féculents rigides (spec 033) : mêmes cas que `RigidStarchTests` (iOS), `shared/fixtures/starch_cases.json`. */
class StarchCasesTest {
    private val file = Shared.json("fixtures/starch_cases.json")
    private val resolver = NutritionResolver(cache = InMemoryFoodMatchCache())

    private fun JsonObject.d(k: String) = this[k]?.jsonPrimitive?.doubleOrNull
    private fun JsonObject.s(k: String) = this[k]?.takeIf { it !is JsonNull }?.jsonPrimitive?.content
    private fun JsonObject.i(k: String) = this[k]?.takeIf { it !is JsonNull }?.jsonPrimitive?.intOrNull

    private fun ingredient(o: JsonObject) = IngredientDTO(
        o.s("name")!!, o.d("quantity") ?: 0.0, o.s("unit") ?: "g", Aisle.EPICERIE, pieceG = o.d("piece_g"), foodCode = o.i("food_code"),
    )

    private fun meal(type: MealType, ingredients: List<IngredientDTO>, time: String? = null, ref: Int? = null) = MealDTO(
        type = type, name = "Repas", ingredients = ingredients, prepMinutes = 20, kcal = 0.0, proteinG = 0.0, carbsG = 0.0, fatG = 0.0,
        prepSessionRef = ref, time = time,
    )

    private fun label(kind: RigidStarch.Kind?) = when (kind) {
        RigidStarch.Kind.Rice -> "rice"
        is RigidStarch.Kind.Bread -> "bread:${kind.unitG.toInt()}"
        null -> null
    }

    private fun type(e: JsonElement?) = MealType.entries.first { it.raw == e!!.jsonPrimitive.content }

    @Test
    fun classification() {
        val failures = file["classification"]!!.jsonArray.map { it.jsonObject }.filter { label(RigidStarch.kind(ingredient(it))) != it.s("expected") }
        assertEquals(emptyList(), failures)
    }

    @Test
    fun practicalQuantities() {
        for (item in file["practical"]!!.jsonArray.map { it.jsonObject }) {
            val result = RigidStarch.practical(ingredient(item["ingredient"]!!.jsonObject))
            val expected = item["expected"]!!.jsonObject
            assertEquals(expected.d("quantity"), result.quantity, item.s("label"))
            assertEquals(expected.s("unit"), result.unit, item.s("label"))
        }
    }

    @Test
    fun adjustKeepsPracticalQuantities() {
        for (item in file["adjust"]!!.jsonArray.map { it.jsonObject }) {
            val t = item["targets"]!!.jsonObject
            val targets = MacroTotals(t.d("kcal")!!, t.d("protein_g")!!, t.d("carbs_g")!!, t.d("fat_g")!!)
            val meals = item["meals"]!!.jsonArray.map { m ->
                val o = m.jsonObject
                resolver.resolve(meal(type(o["type"]), o["ingredients"]!!.jsonArray.map { ingredient(it.jsonObject) }), keepCodes = true).first
            }
            val expect = item["expect"]!!.jsonObject
            for (adjusted in listOf(PortionAdjuster.adjust(meals, targets, resolver), PortionAdjuster.adjust(meals, targets, resolver, oil = null))) {
                for (m in adjusted) {
                    for (ingredient in m.ingredients) {
                        RigidStarch.rawRiceG(ingredient)?.let { raw ->
                            assertTrue(raw >= expect.d("rice_min_g")!!, item.s("label"))
                            assertEquals(0.0, raw % expect.d("rice_step_g")!!, item.s("label"))
                        }
                        (RigidStarch.kind(ingredient) as? RigidStarch.Kind.Bread)?.let { bread ->
                            assertEquals(expect.d("bread_unit_g"), bread.unitG)
                            assertEquals("g", ingredient.unit)
                            assertEquals(0.0, ingredient.quantity % bread.unitG, item.s("label"))
                        }
                    }
                    val sum = m.ingredients.fold(MacroTotals.ZERO) { acc, i -> acc + (resolver.macrosPerGram(i) ?: MacroTotals.ZERO) * (i.grams ?: 0.0) }.rounded
                    assertEquals(sum, m.macros, item.s("label"))
                }
            }
        }
    }

    /** Jours du fichier partagé : repas avec `rice_g` g de riz cru (`rice_code`, riz basmati par défaut), heure, session. */
    private fun riceDays(item: JsonObject) = item["days"]!!.jsonArray.map { d ->
        val day = d.jsonObject
        DayPlanDTO(day.i("day_offset")!!, day["meals"]!!.jsonArray.map { m ->
            val o = m.jsonObject
            val rice = o.d("rice_g")!!
            meal(
                type(o["type"]),
                (if (rice > 0) listOf(IngredientDTO("Riz cru", rice, "g", Aisle.EPICERIE, foodCode = o.i("rice_code") ?: 9119)) else emptyList()) +
                    listOfNotNull(o.d("chicken_g")?.let { IngredientDTO("Blanc de poulet", it, "g", Aisle.VIANDE_POISSON) }),
                o.s("time"), o.i("prep_session_ref"),
            )
        })
    }

    private fun pairs(found: List<RigidStarch.RiceLeftover>) = found.map { listOf(it.cookDay, it.cookIndex, it.reuseDay, it.reuseIndex, it.cookRawG, it.reuseRawG) }

    private fun expectedPairs(e: JsonElement) = e.jsonArray.map {
        val o = it.jsonObject
        val cook = o["cook"]!!.jsonArray.map { v -> v.jsonPrimitive.int }
        val reuse = o["reuse"]!!.jsonArray.map { v -> v.jsonPrimitive.int }
        listOf(cook[0], cook[1], reuse[0], reuse[1], o.d("cook_g")!!, o.d("reuse_g")!!)
    }

    @Test
    fun leftovers() {
        for (item in file["leftovers"]!!.jsonArray.map { it.jsonObject }) {
            assertEquals(expectedPairs(item["expected"]!!), pairs(RigidStarch.leftovers(riceDays(item))), item.s("label"))
        }
    }

    /** Liste de courses (FR-3312) : paires d'une ligne de riz. */
    @Test
    fun leftoversByLine() {
        for (item in file["leftovers_by_line"]!!.jsonArray.map { it.jsonObject }) {
            val days = riceDays(item)
            for (line in item["lines"]!!.jsonArray.map { it.jsonObject }) {
                val key = line.s("line_key")!!
                assertEquals(expectedPairs(line["expected"]!!), pairs(RigidStarch.leftovers(key, days)), "${item.s("label")} $key")
            }
        }
    }

    @Test
    fun riceLines() {
        val failures = file["rice_line"]!!.jsonArray.map { it.jsonObject }
            .filter { RigidStarch.isRiceLine(it.s("line_key")!!) != it["expected"]!!.jsonPrimitive.boolean }
        assertEquals(emptyList(), failures)
    }

    /** Session de batch cooking (FR-3313) : riz cuit pendant la session pour 24 h, le jour même au-delà. */
    @Test
    fun sessionRice() {
        for (item in file["session_rice"]!!.jsonArray.map { it.jsonObject }) {
            val session = item["session"]!!.jsonObject
            val found = RigidStarch.sessionRice(riceDays(item), PrepSessionDTO(session.i("index")!!, session.i("day_offset")!!, "Session", 60, emptyList()))
            val expected = item["expected"]?.takeIf { it !is JsonNull }?.jsonObject
            if (expected == null) {
                assertEquals(null, found, item.s("label"))
                continue
            }
            fun slots(e: JsonElement) = e.jsonArray.map { s -> s.jsonArray.map { it.jsonPrimitive.int } }
            assertEquals(slots(expected["cooked"]!!), found!!.cooked.map { listOf(it.day, it.index) }, item.s("label"))
            assertEquals(expected.d("raw_g"), found.rawG, item.s("label"))
            assertEquals(slots(expected["same_day"]!!), found.sameDay.map { listOf(it.day, it.index) }, item.s("label"))
        }
    }

    /** Session de batch cooking (FR-3313, 2026-12-20) : riz des repas à plus de 24 h cuit le jour même, hors session. */
    @Test
    fun sessionPrep() {
        for (item in file["session_prep"]!!.jsonArray.map { it.jsonObject }) {
            val session = item["session"]!!.jsonObject
            val found = RigidStarch.sessionPrep(riceDays(item), PrepSessionDTO(session.i("index")!!, session.i("day_offset")!!, "Session", 60, emptyList()))
            val expected = item["expected"]!!.jsonArray.map { it.jsonObject }
            fun ints(e: JsonElement) = e.jsonArray.map { it.jsonPrimitive.int }
            fun doubles(e: JsonElement) = e.jsonArray.map { it.jsonPrimitive.double }
            assertEquals(expected.map { ints(it["slot"]!!) }, found.map { listOf(it.slot.day, it.slot.index) }, item.s("label"))
            assertEquals(expected.map { doubles(it["ingredients_g"]!!) }, found.map { m -> m.ingredients.map { it.quantity } }, item.s("label"))
            assertEquals(expected.map { doubles(it["same_day_rice_g"]!!) }, found.map { m -> m.sameDayRice.map { it.quantity } }, item.s("label"))
        }
    }

    @Test
    fun freezeTips() {
        for (item in file["freeze_tip"]!!.jsonArray.map { it.jsonObject }) {
            val days = item["uses"]!!.jsonArray.map { u ->
                val o = u.jsonObject
                DayPlanDTO(o.i("day_offset")!!, listOf(meal(MealType.BREAKFAST, listOf(ingredient(o)))))
            }
            val tip = RigidStarch.freezeTip(item.s("line_key")!!, item.d("leftover")!!, item.i("keeps_days")!!, days)
            assertEquals(item.s("expected"), tip?.raw, item.s("label"))
        }
    }

    @Test
    fun eggClassification() {
        val failures = file["egg_classification"]!!.jsonArray.map { it.jsonObject }
            .filter { WholeEgg.isWholeEgg(ingredient(it)) != it["expected"]!!.jsonPrimitive.boolean }
        assertEquals(emptyList(), failures)
    }

    @Test
    fun eggPlacedQuantities() {
        for (item in file["egg_placed"]!!.jsonArray.map { it.jsonObject }) {
            val result = WholeEgg.placed(ingredient(item["ingredient"]!!.jsonObject), item.d("factor")!!)
            val expected = item["expected"]!!.jsonObject
            assertEquals(expected.d("quantity"), result.quantity, item.s("label"))
            assertEquals(expected.s("unit"), result.unit, item.s("label"))
        }
    }

    /** Œufs à l'œuf près (un au moins, au plus 1,6 fois l'IA), macros exactes, jour dans les cibles (FR-3311). */
    @Test
    fun eggAdjust() {
        for (item in file["egg_adjust"]!!.jsonArray.map { it.jsonObject }) {
            val label = item.s("label")
            val t = item["targets"]!!.jsonObject
            val targets = MacroTotals(t.d("kcal")!!, t.d("protein_g")!!, t.d("carbs_g")!!, t.d("fat_g")!!)
            val meals = item["meals"]!!.jsonArray.map { m ->
                val o = m.jsonObject
                resolver.resolve(meal(type(o["type"]), o["ingredients"]!!.jsonArray.map { ingredient(it.jsonObject) }), keepCodes = true).first
            }
            val adjusted = PortionAdjuster.adjust(meals, targets, resolver)
            val eggs = adjusted.map { m -> m.ingredients.mapNotNull { WholeEgg.count(it) }.fold(0.0, Double::plus) }
            assertEquals(item["expected_eggs"]!!.jsonArray.map { it.jsonPrimitive.double }, eggs, label)
            for ((before, after) in meals.zip(adjusted)) {
                for ((old, new) in before.ingredients.zip(after.ingredients)) {
                    val count = WholeEgg.count(new)
                    val previous = WholeEgg.count(old)
                    if (count == null || previous == null) {
                        // Autres pièces (banane) : toujours fixes.
                        if (old.measureUnit == MeasureUnit.PIECE) assertEquals(old.quantity, new.quantity, "$label ${old.name}")
                        continue
                    }
                    assertTrue(count >= 1 && count == count.roundedSwift() && count <= (previous * 1.6).roundedSwift(), label)
                }
                val sum = after.ingredients.fold(MacroTotals.ZERO) { acc, i -> acc + (resolver.macrosPerGram(i) ?: MacroTotals.ZERO) * (i.grams ?: 0.0) }.rounded
                assertEquals(sum, after.macros, label)
            }
            assertEquals(item["regenerate"]!!.jsonPrimitive.boolean, Totals.needsRegeneration(Totals.planned(adjusted), targets), label)
            // Retour chiffré des protéines : œuf entier compté comme source dense.
            item["dense_sources"]?.jsonArray?.let { dense ->
                assertEquals(dense.map { it.jsonPrimitive.content }, ProteinLoad.of(meals, resolver).dense.map { it.name }.sorted(), label)
            }
        }
    }

    @Test
    fun elasticStarchDetection() {
        val riceOnly = listOf(resolver.resolve(meal(MealType.LUNCH, listOf(
            IngredientDTO("Poulet", 150.0, "g", Aisle.EPICERIE, foodCode = 36017), IngredientDTO("Riz basmati cru", 60.0, "g", Aisle.EPICERIE, foodCode = 9119),
        )), keepCodes = true).first)
        assertFalse(PortionAdjuster.hasElasticStarch(riceOnly, resolver))
        val pasta = resolver.resolve(meal(MealType.DINNER, listOf(IngredientDTO("Pâtes crues", 80.0, "g", Aisle.EPICERIE, foodCode = 9810))), keepCodes = true).first
        assertTrue(PortionAdjuster.hasElasticStarch(riceOnly + pasta, resolver))
    }
}
