package app.shreddish.data

import app.shreddish.core.IngredientDTO
import app.shreddish.core.MacroTotals
import app.shreddish.core.PriceLevel
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate

/**
 * Export RGPD (spec 017, FR-1714) : toutes les données de l'utilisateur dans un fichier JSON lisible, mêmes clés que
 * l'export iOS (`DataExport.swift`). Photos de progrès : date et pose seulement, les images restent sur le téléphone.
 */
object DataExport {
    suspend fun json(database: ShreddishDatabase, prices: PriceLevel, nowMillis: Long = System.currentTimeMillis()): String {
        val plans = (database.plans().activePlans() + database.plans().pastPlans()).map { database.plans().withDays(it) }.sortedBy { it.plan.startDayKey }
        val extras = database.journal().allExtras().groupBy { it.dayId }
        val memberWeights = database.members().allWeights()
        val memberIntakes = database.members().allIntakes()
        val root = JSONObject()
            .put("exportedAt", date(nowMillis))
            .put("prices", JSONObject().put("region", prices.region.code).put("currency", prices.region.currency).put("factor", prices.factor)
                .put("calibratedOnReceipts", prices.receiptCount)
                // Budget saisi par portion (2026-12-15) : total du foyer = weeklyBudget × (1 + somme des portions des membres).
                .put("note", "Plan costs: euros at French prices; multiply by factor for local currency. Budget and receipts: local currency. " +
                    "preferences.weeklyBudget is per serving (one adult) per week; household budget = weeklyBudget × (1 + sum of household[].portion)."))
            .put("profile", JSONArray(listOfNotNull(database.profiles().read()?.let(::profile))))
            .put("preferences", JSONArray(listOfNotNull(database.preferences().read()?.let { preferences(it, database.shopping().choices()) })))
            .put("plans", JSONArray(plans.map { plan(it, extras) }))
            // Écarts notés un jour sans planning (FR-018e).
            .put("daysWithoutPlan", JSONArray(database.journal().freeExtras().groupBy { it.dayKey }.toSortedMap().map { (key, free) ->
                JSONObject().put("day", day(key)).put("extras", JSONArray(free.map { extra(it.asExtra) }))
            }))
            .put("weights", JSONArray(database.profiles().allWeights().map { JSONObject().put("day", day(it.dayKey)).put("kg", it.weightKg) }))
            .put("water", JSONArray(database.water().all().map { JSONObject().put("day", day(it.dayKey)).put("ml", it.ml).put("at", date(it.drankAtMillis)) }))
            .put("measurements", JSONArray(database.progress().measurements().sortedBy { it.dayKey }.map(::measurement)))
            .put("progressPhotos", JSONArray(database.progress().photos().sortedBy { it.dayKey }.map { JSONObject().put("day", day(it.dayKey)).put("pose", it.pose) }))
            .put("recipes", JSONArray(database.recipes().all().sortedBy { it.savedAtMillis }.map(::recipe)))
            .put("household", JSONArray(database.members().all().map { member ->
                JSONObject().put("name", member.name).put("portion", member.portion).put("sex", opt(member.sexRaw))
                    .put("birthDate", opt(member.birthEpochDay?.let { LocalDate.ofEpochDay(it).toString() })).put("heightCm", opt(member.heightCm))
                    .put("weightKg", opt(member.weightKg)).put("activity", opt(member.activityRaw)).put("goal", opt(member.goalRaw))
                    .put("weights", JSONArray(memberWeights.filter { it.memberId == member.id }.map { JSONObject().put("day", day(it.dayKey)).put("kg", it.weightKg) }))
                    .put("allergies", JSONArray(member.allergies))
                    .put("journal", JSONArray(memberIntakes.filter { it.memberId == member.id }.map {
                        JSONObject().put("day", day(it.dayKey)).put("name", it.name).put("macros", macros(it.macros))
                    }))
            }))
            .put("receipts", JSONArray(database.shopping().receipts().sortedBy { it.recordedAtMillis }.map { receipt ->
                JSONObject().put("weekStart", opt(plans.firstOrNull { it.plan.id == receipt.planId }?.let { day(it.plan.startDayKey) }))
                    .put("paid", receipt.amount).put("recordedAt", date(receipt.recordedAtMillis))
            }))
            .put("quickFoods", JSONArray(database.journal().quickFoods().sortedBy { it.name }.map { food ->
                JSONObject().put("name", food.name).put("per100g", macros(food.per100g)).put("lastGrams", food.lastGrams)
                    .put("barcode", opt(food.barcode)).put("favorite", food.isFavorite)
                    .put("allergens", JSONArray(food.allergens.map { it.id }.sorted())).put("traces", JSONArray(food.traces.map { it.id }.sorted()))
            }))
        return root.toString(2)
    }

    private fun profile(p: ProfileEntity) = JSONObject()
        .put("sex", p.sexRaw).put("birthDate", LocalDate.ofEpochDay(p.birthDateEpochDay).toString()).put("heightCm", p.heightCm)
        .put("weightKg", p.weightKg).put("activity", p.activityRaw).put("goal", p.goalRaw)
        .put("proteinPerKg", opt(p.proteinPerKg)).put("fatPerKg", opt(p.fatPerKg)).put("calorieAdjustment", opt(p.calorieAdjustment))
        .put("dailyActivity", opt(p.dailyActivityRaw)).put("trainingSessionsPerWeek", opt(p.trainingSessionsPerWeek))
        .put("trainingMinutes", opt(p.trainingMinutes)).put("trainingIntensity", opt(p.trainingIntensityRaw))
        .put("tdeeAdjustmentKcal", opt(p.tdeeAdjustmentKcal)).put("disclaimerAcceptedAt", opt(p.disclaimerAcceptedAtMillis?.let(::date)))

    private fun preferences(p: PreferencesEntity, choices: List<SmartBuyChoiceEntity>): JSONObject {
        val settings = p.settings()
        return JSONObject()
            .put("mealsPerDay", p.mealsPerDay).put("maxPrepMinutes", p.maxPrepMinutes).put("weeklyBudget", p.weeklyBudget)
            .put("budgetTolerance", p.tolerance).put("allergies", JSONArray(p.allergies)).put("dislikedFoods", JSONArray(p.excludedFoods))
            .put("likedFoods", JSONArray(p.likedFoods)).put("diets", JSONArray(settings.diets.map { it.id })).put("equipment", JSONArray(p.equipment))
            .put("batchCooking", p.batchCooking).put("supplements", JSONArray(p.supplements))
            .put("trainingTime", opt(p.trainingTimeMinutes?.let { "%02d:%02d".format(it / 60, it % 60) }))
            .put("eatingWindow", opt(settings.eatingWindow?.label)).put("store", JSONObject.NULL).put("city", JSONObject.NULL)
            .put("ingredientAvailability", p.availabilityRaw)
            .put("dayStructure", opt(p.dayStructure?.let { slots -> JSONArray(slots.map { JSONObject().put("type", it.type.raw).put("time", it.time) }) }))
            // Façon de manger : réglage de l'appareil (préférences « device », comme `DeviceSettings`).
            .put("variety", app.shreddish.core.Variety.choice(PlanHackStore.prefs?.getString("variety", null))?.raw ?: app.shreddish.core.Variety.AUTO_RAW)
            .put("smartBuyChoices", JSONObject().apply { choices.forEach { put(it.productId, it.accepted) } })
            // Stock tenu à la main (spec 027, FR-2725), même forme qu'iOS.
            .put("manualStock", ManualStockStore.exportItems()).put("stockRemovals", ManualStockStore.exportRemovals())
    }

    private fun plan(plan: PlanWithDays, extras: Map<Long, List<ExtraEntity>>) = JSONObject()
        .put("startDay", day(plan.plan.startDayKey)).put("createdAt", date(plan.plan.createdAtMillis))
        .put("targets", opt(plan.plan.targets?.let {
            JSONObject().put("kcal", it.targetKcal).put("proteinG", it.proteinG).put("carbsG", it.carbsG).put("fatG", it.fatG).put("bmr", it.bmr).put("tdee", it.tdee)
        }))
        .put("days", JSONArray(plan.days.map { d ->
            JSONObject().put("day", day(d.day.dayKey))
                .put("meals", JSONArray(d.meals.map { meal ->
                    JSONObject().put("type", meal.typeRaw).put("name", meal.name).put("time", opt(meal.time)).put("status", meal.statusRaw)
                        .put("eatenFraction", opt(meal.eatenFraction)).put("macros", macros(meal.macros)).put("costEUR", meal.costEur)
                        .put("prepMinutes", meal.prepMinutes).put("ingredients", JSONArray(meal.ingredients.map(::ingredient))).put("steps", JSONArray(meal.steps))
                }))
                .put("extras", JSONArray((extras[d.day.id] ?: emptyList()).map(::extra)))
        }))

    private fun extra(extra: ExtraEntity) = JSONObject()
        .put("name", extra.name).put("quantity", opt(extra.quantityLabel)).put("macros", macros(extra.macros)).put("loggedAt", date(extra.loggedAtMillis))

    private fun measurement(m: MeasurementEntity) = JSONObject()
        .put("day", day(m.dayKey)).put("waistCm", opt(m.waistCm)).put("hipsCm", opt(m.hipsCm)).put("chestCm", opt(m.chestCm))
        .put("armCm", opt(m.armCm)).put("thighCm", opt(m.thighCm))

    private fun recipe(r: SavedRecipeEntity) = JSONObject()
        .put("type", r.typeRaw).put("name", r.name).put("macros", macros(MacroTotals(r.kcal, r.proteinG, r.carbsG, r.fatG)))
        .put("costEUR", r.costEur).put("prepMinutes", r.prepMinutes).put("ingredients", JSONArray(r.ingredients.map(::ingredient)))
        .put("steps", JSONArray(r.steps)).put("savedAt", date(r.savedAtMillis))

    private fun ingredient(i: IngredientDTO) = JSONObject().put("name", i.name).put("quantity", i.quantity).put("unit", i.unit).put("costEUR", i.costEur)

    private fun macros(t: MacroTotals) = JSONObject().put("kcal", t.kcal).put("proteinG", t.proteinG).put("carbsG", t.carbsG).put("fatG", t.fatG)

    private fun day(key: Int) = "%04d-%02d-%02d".format(key / 10_000, key / 100 % 100, key % 100)
    private fun date(millis: Long) = Instant.ofEpochMilli(millis).toString()
    private fun opt(value: Any?): Any = value ?: JSONObject.NULL
}
