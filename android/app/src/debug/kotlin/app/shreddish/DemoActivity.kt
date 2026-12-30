package app.shreddish

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import app.shreddish.core.*
import app.shreddish.data.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import java.time.LocalDate

/**
 * Semaine d'exemple, personne fictive (`DemoData` iOS, debug seulement) : captures d'écran et comparaison aux maquettes
 * (spec 035). Ne fait rien si un profil existe déjà, puis ouvre l'app en réponses simulées.
 * `adb shell am start -n app.shreddish/.DemoActivity [--es route tab] [--ei eat 2] [--ez stock true]`.
 */
class DemoActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = application as ShreddishApplication
        app.openDatabase()?.let { database ->
            val fresh = runBlocking(Dispatchers.IO) {
                if (database.profiles().read() != null) return@runBlocking false
                app.model
                DemoData(database, LocalDate.now(), System.currentTimeMillis()).seed(intent.getIntExtra("eat", 0))
                if (intent.getBooleanExtra("stock", true)) DemoData.fillStock(LocalDate.now())
                true
            }
            if (fresh) app.model.saveHydrationSettings(HydrationSettings(enabled = true))
        }
        startActivity(Intent(this, MainActivity::class.java).putExtras(intent).putExtra("stub", true).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
        finish()
    }
}

private class DemoData(private val database: ShreddishDatabase, private val today: LocalDate, private val now: Long) {
    private class Dish(val type: MealType, val name: String, val minutes: Int, val macros: MacroTotals, val foods: List<IngredientDTO>, val steps: List<String>)

    private fun food(name: String, quantity: Double, aisle: Aisle, cost: Double, unit: String = "g", piece: Double? = null) =
        IngredientDTO(name = name, quantity = quantity, unit = unit, aisle = aisle, costEur = cost, pieceG = piece)

    private val breakfasts = listOf(
        Dish(MealType.BREAKFAST, "Porridge au fromage blanc", 10, MacroTotals(567.0, 38.0, 74.0, 12.0), listOf(
            food("Fromage blanc 0 %", 200.0, Aisle.CREMERIE, 0.6), food("Flocons d'avoine", 70.0, Aisle.EPICERIE, 0.2),
            food("Banane", 1.0, Aisle.FRUITS_LEGUMES, 0.3, "piece", 120.0), food("Miel", 10.0, Aisle.EPICERIE, 0.1),
        ), listOf("Fais chauffer les flocons d'avoine 5 min avec 15 cl d'eau.", "Coupe la banane en rondelles.", "Mélange avec le fromage blanc, ajoute le miel.")),
        Dish(MealType.BREAKFAST, "Tartines, œufs et pomme", 12, MacroTotals(498.0, 26.0, 58.0, 17.0), listOf(
            food("Pain complet", 90.0, Aisle.BOULANGERIE, 0.4), food("Œufs", 2.0, Aisle.CREMERIE, 0.6, "piece", 55.0),
            food("Pomme", 1.0, Aisle.FRUITS_LEGUMES, 0.4, "piece", 150.0),
        ), listOf("Fais griller le pain.", "Cuis les œufs 6 min.", "Coupe la pomme en quartiers.")),
    )
    private val lunches = listOf(
        Dish(MealType.LUNCH, "Poulet, riz et brocolis", 20, MacroTotals(425.0, 43.0, 48.0, 6.0), listOf(
            food("Filet de poulet", 150.0, Aisle.VIANDE_POISSON, 1.6), food("Riz basmati", 60.0, Aisle.EPICERIE, 0.2),
            food("Brocoli", 200.0, Aisle.SURGELES, 0.5), food("Huile d'olive", 5.0, Aisle.EPICERIE, 0.1, "ml"),
        ), listOf("Fais cuire le riz 11 min.", "Cuis les brocolis 8 min à la vapeur.", "Saisis le poulet 6 min de chaque côté.", "Sers avec l'huile d'olive.")),
        Dish(MealType.LUNCH, "Saumon, semoule et courgettes", 20, MacroTotals(512.0, 36.0, 50.0, 18.0), listOf(
            food("Pavé de saumon", 130.0, Aisle.VIANDE_POISSON, 2.8), food("Semoule de blé", 70.0, Aisle.EPICERIE, 0.2),
            food("Courgette", 200.0, Aisle.FRUITS_LEGUMES, 0.5),
        ), listOf("Verse l'eau bouillante sur la semoule.", "Poêle les courgettes 8 min.", "Cuis le saumon 4 min de chaque côté.")),
        Dish(MealType.LUNCH, "Lentilles, carottes et œufs", 25, MacroTotals(468.0, 31.0, 52.0, 14.0), listOf(
            food("Lentilles vertes", 80.0, Aisle.EPICERIE, 0.3), food("Carottes", 150.0, Aisle.FRUITS_LEGUMES, 0.3),
            food("Œufs", 2.0, Aisle.CREMERIE, 0.6, "piece", 55.0),
        ), listOf("Cuis les lentilles 20 min avec les carottes.", "Cuis les œufs 6 min.", "Assaisonne et sers.")),
    )
    private val snacks = listOf(
        Dish(MealType.SNACK, "Skyr et amandes", 2, MacroTotals(427.0, 32.0, 35.0, 17.0), listOf(
            food("Skyr nature", 250.0, Aisle.CREMERIE, 1.1), food("Amandes", 25.0, Aisle.EPICERIE, 0.4),
            food("Pomme", 1.0, Aisle.FRUITS_LEGUMES, 0.4, "piece", 150.0),
        ), listOf("Coupe la pomme.", "Mélange tout.")),
        Dish(MealType.SNACK, "Fromage blanc et banane", 2, MacroTotals(318.0, 22.0, 41.0, 6.0), listOf(
            food("Fromage blanc 0 %", 200.0, Aisle.CREMERIE, 0.6), food("Banane", 1.0, Aisle.FRUITS_LEGUMES, 0.3, "piece", 120.0),
        ), listOf("Coupe la banane, mélange.")),
    )
    private val dinners = listOf(
        Dish(MealType.DINNER, "Omelette aux pommes de terre", 25, MacroTotals(422.0, 26.0, 38.0, 18.0), listOf(
            food("Œufs", 3.0, Aisle.CREMERIE, 0.9, "piece", 55.0), food("Pommes de terre", 250.0, Aisle.FRUITS_LEGUMES, 0.4),
            food("Oignon", 60.0, Aisle.FRUITS_LEGUMES, 0.1),
        ), listOf("Coupe les pommes de terre en dés, fais-les dorer 15 min.", "Ajoute l'oignon émincé 5 min.", "Verse les œufs battus, cuis 5 min à feu doux.")),
        Dish(MealType.DINNER, "Pâtes à la bolognaise", 25, MacroTotals(491.0, 38.0, 58.0, 11.0), listOf(
            food("Pâtes complètes", 75.0, Aisle.EPICERIE, 0.2), food("Bœuf haché 5 %", 125.0, Aisle.VIANDE_POISSON, 1.8),
            food("Tomates", 200.0, Aisle.FRUITS_LEGUMES, 0.6),
        ), listOf("Fais revenir le bœuf 5 min.", "Ajoute les tomates, laisse mijoter 15 min.", "Cuis les pâtes, mélange.")),
        Dish(MealType.DINNER, "Dinde, épinards et patate douce", 30, MacroTotals(452.0, 41.0, 47.0, 9.0), listOf(
            food("Escalope de dinde", 150.0, Aisle.VIANDE_POISSON, 1.7), food("Épinards", 200.0, Aisle.SURGELES, 0.6),
            food("Pommes de terre", 200.0, Aisle.FRUITS_LEGUMES, 0.3),
        ), listOf("Fais cuire les pommes de terre 20 min.", "Poêle la dinde 8 min.", "Réchauffe les épinards.")),
    )
    private val times = mapOf(MealType.BREAKFAST to "08:00", MealType.LUNCH to "12:30", MealType.SNACK to "17:00", MealType.DINNER to "20:00")

    private fun Dish.dto(session: Int? = null) = MealDTO(
        type, name, foods, steps, minutes, foods.sumOf { it.costEur }, macros.kcal, macros.proteinG, macros.carbsG, macros.fatG, session, times[type],
    )

    private fun week(batch: Boolean) = WeekPlanDTO(
        if (batch) listOf(PrepSessionDTO(0, 0, "Poulet, riz et lentilles pour 4 jours", 80, listOf(
            "Préchauffe le four à 200 °C.", "Cuis tout le riz en une fois, 11 min.", "Rôtis le poulet 35 min.",
            "Cuis les lentilles 20 min.", "Laisse refroidir moins de 2 h, puis mets en boîtes au réfrigérateur.",
        ))) else emptyList(),
        (0..6).map { offset ->
            DayPlanDTO(offset, listOf(breakfasts, lunches, snacks, dinners).map { dishes ->
                val dish = dishes[offset % dishes.size]
                dish.dto(if (batch && dish.type == MealType.LUNCH && offset in 1..4) 0 else null)
            })
        },
    )

    /** Profil, semaine passée suivie, semaine en cours, pesées, mensurations, eau, recettes, aliments rapides, foyer. */
    suspend fun seed(eaten: Int) {
        val profile = ProfileEntity(
            sexRaw = "male", birthDateEpochDay = LocalDate.of(1994, 3, 12).toEpochDay(), heightCm = 178.0, weightKg = 78.4, goalRaw = Goal.CUT.raw,
            disclaimerAcceptedAtMillis = now,
        )
        database.profiles().save(profile)
        database.preferences().save(PreferencesEntity(batchCooking = true).withList(PreferencesEntity.ListField.EXCLUDED, listOf("Champignons")))
        val targets = profile.targets(today) ?: return
        val store = PlanStore(database)
        val past = today.minusDays(7)
        store.saveWeek(week(false), past, targets, now - 7 * DAY, past)
        store.saveWeek(week(true), today, targets, now, today)
        val dao = database.plans()
        for (plan in dao.pastPlans() + dao.activePlans()) for (day in dao.days(plan.id)) for ((index, meal) in dao.meals(day.id).withIndex()) {
            val status = when {
                day.day.isBefore(today) -> if (day.offset == 4 && meal.type == MealType.SNACK) "skipped" else "eaten"
                day.day == today && index < eaten -> "eaten"
                else -> continue
            }
            dao.update(meal.copy(statusRaw = status, statusChangedAtMillis = now))
        }
        for ((offset, kg) in listOf(42 to 82.1, 35 to 81.6, 28 to 80.9, 21 to 80.2, 14 to 79.5, 9 to 79.1, 5 to 78.7, 1 to 78.4)) {
            database.profiles().saveWeight(WeightEntryEntity(today.minusDays(offset.toLong()).key, kg, now))
        }
        database.progress().save(MeasurementEntity(dayKey = today.minusDays(28).key, waistCm = 88.0, hipsCm = 99.0, chestCm = 102.0, armCm = 35.0, thighCm = 58.0))
        database.progress().save(MeasurementEntity(dayKey = today.minusDays(2).key, waistCm = 85.5, hipsCm = 98.0, chestCm = 102.0, armCm = 35.5, thighCm = 57.5))
        for (offset in 1L..6L) database.water().insert(WaterEntryEntity(dayKey = today.minusDays(offset).key, drankAtMillis = now - offset * DAY, ml = if (offset == 4L) 2000 else 2750))
        repeat(2) { database.water().insert(WaterEntryEntity(dayKey = today.key, drankAtMillis = now - it * 60_000, ml = 250)) }
        listOf(lunches[0], dinners[1], breakfasts[0], lunches[1], snacks[0], dinners[0]).forEachIndexed { index, dish ->
            database.recipes().save(SavedRecipeEntity.of(dish.dto(), now - index * 3_600_000L).copy(isQueued = index < 2))
        }
        for ((name, kcal, protein, grams) in listOf(Quick("Chocolat noir 70 %", 572.0, 9.0, 20.0), Quick("Comté", 409.0, 27.0, 30.0), Quick("Banane", 91.0, 1.0, 120.0), Quick("Amandes grillées", 634.0, 21.0, 25.0))) {
            database.journal().save(QuickFoodEntity(name = name, kcalPer100 = kcal, proteinPer100 = protein, carbsPer100 = 20.0, fatPer100 = 30.0, lastGrams = grams, isFavorite = kcal in 401.0..599.0, lastUsedAtMillis = now, useCount = 1))
        }
        database.members().save(MemberEntity(name = "Camille", portion = 0.8))
    }

    private data class Quick(val name: String, val kcal: Double, val protein: Double, val grams: Double)

    companion object {
        private const val DAY = 86_400_000L

        /** Étagères garnies ; « ~ » : quantité estimée ; « * » : congelé. */
        fun fillStock(today: LocalDate) {
            val products = PriceCatalog.shared.productsById.values
            ManualStockStore.save(listOf(
                "riz" to "~500", "huile" to "681", "lentille" to "350", "avoine" to "180", "pates" to "56", "oeuf" to "2", "emmental" to "80",
                "brocoli" to "~*400", "saumon" to "~*250", "epinard" to "120",
            ).mapNotNull { (query, amount) ->
                val found = products.filter { query in TextNormalizer.basic(it.label) }
                (found.firstOrNull { TextNormalizer.basic(it.label).startsWith(query) } ?: found.firstOrNull())?.let {
                    ManualStockItem(java.util.UUID.randomUUID().toString(), it.id, amount.filter(Char::isDigit).toDouble(), today.toEpochDay().toInt(), '~' in amount, '*' in amount)
                }
            })
        }
    }
}
