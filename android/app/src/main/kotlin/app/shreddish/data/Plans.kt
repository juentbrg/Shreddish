package app.shreddish.data

import kotlinx.coroutines.flow.flowOn
import androidx.room.Dao
import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Index
import androidx.room.Insert
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Transaction
import androidx.room.Update
import androidx.room.withTransaction
import app.shreddish.core.DayPlanDTO
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MacroTotals
import app.shreddish.core.MealDTO
import app.shreddish.core.MealStatus
import app.shreddish.core.MealType
import app.shreddish.core.NutritionTargets
import app.shreddish.core.PrepSessionDTO
import app.shreddish.core.WeekPlanDTO
import app.shreddish.core.roundedSwift
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.util.UUID

internal val storeJson = Json { ignoreUnknownKeys = true; explicitNulls = false; encodeDefaults = true }

/** Planning de 1 à 7 jours (`WeeklyPlan` iOS). `isCurrent` : en cours ou à venir ; sinon historique. */
@Entity(tableName = "plan")
data class PlanEntity(
    @PrimaryKey val id: String = UUID.randomUUID().toString(),
    val startDayKey: Int,
    val createdAtMillis: Long,
    val targetsJson: String,
    val prepSessionsJson: String = "[]",
    val isCurrent: Boolean = true,
    /** Ingrédients à écouler (spec 013), rapprochés de Ciqual. */
    val pantryJson: String? = null,
) {
    val startDay: LocalDate get() = dayOf(startDayKey)
    @delegate:androidx.room.Ignore
    val targets: NutritionTargets? by lazy { runCatching { storeJson.decodeFromString(NutritionTargets.serializer(), targetsJson) }.getOrNull() }
    @delegate:androidx.room.Ignore
    val prepSessions: List<PrepSessionDTO> by lazy {
        runCatching { storeJson.decodeFromString(ListSerializer(PrepSessionDTO.serializer()), prepSessionsJson) }.getOrDefault(emptyList())
    }
    val pantry: List<IngredientDTO>
        get() = pantryJson?.let { runCatching { storeJson.decodeFromString(ListSerializer(IngredientDTO.serializer()), it) }.getOrNull() } ?: emptyList()
}

@Entity(
    tableName = "day_plan",
    foreignKeys = [ForeignKey(entity = PlanEntity::class, parentColumns = ["id"], childColumns = ["planId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("planId")],
)
data class DayEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val planId: String,
    /** Jour AAAAMMJJ. */
    val dayKey: Int,
    /** Rang dans le planning (0 = premier jour). */
    val offset: Int,
) {
    val day: LocalDate get() = dayOf(dayKey)
}

/** Repas prévu (`Meal` iOS) ; statut, rang et part mangée prêts pour le journal. */
@Entity(
    tableName = "meal",
    foreignKeys = [ForeignKey(entity = DayEntity::class, parentColumns = ["id"], childColumns = ["dayId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("dayId")],
)
data class MealEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val dayId: Long,
    val typeRaw: String,
    val name: String,
    val ingredientsJson: String,
    val stepsJson: String = "[]",
    val prepMinutes: Int,
    val costEur: Double,
    val kcal: Double,
    val proteinG: Double,
    val carbsG: Double,
    val fatG: Double,
    val prepSessionRef: Int? = null,
    /** Heure conseillée « HH:mm ». */
    val time: String? = null,
    val statusRaw: String = "planned",
    val statusChangedAtMillis: Long? = null,
    /** Rang dans la journée. */
    val order: Int,
    val eatenFraction: Double? = null,
) {
    val type get() = MealType.of(typeRaw) ?: MealType.LUNCH
    val status get() = MealStatus.entries.firstOrNull { it.name.lowercase() == statusRaw } ?: MealStatus.PLANNED
    // Décodés une fois par repas lu (lus à chaque recomposition sinon).
    @delegate:androidx.room.Ignore
    val ingredients: List<IngredientDTO> by lazy {
        runCatching { storeJson.decodeFromString(ListSerializer(IngredientDTO.serializer()), ingredientsJson) }.getOrDefault(emptyList())
    }
    @delegate:androidx.room.Ignore
    val steps: List<String> by lazy { runCatching { storeJson.decodeFromString(ListSerializer(String.serializer()), stepsJson) }.getOrDefault(emptyList()) }
    val macros get() = MacroTotals(kcal, proteinG, carbsG, fatG)
    /** Macros mangées : à la part mangée s'il y en a une. */
    val eatenMacros get() = eatenFraction?.let { macros * it } ?: macros

    val dto
        get() = MealDTO(type, name, ingredients, steps, prepMinutes, costEur, kcal, proteinG, carbsG, fatG, prepSessionRef, time)

    companion object {
        fun of(meal: MealDTO, dayId: Long, order: Int) = MealEntity(
            dayId = dayId, typeRaw = meal.type.raw, name = meal.name,
            ingredientsJson = storeJson.encodeToString(ListSerializer(IngredientDTO.serializer()), meal.ingredients),
            stepsJson = storeJson.encodeToString(ListSerializer(String.serializer()), meal.steps),
            prepMinutes = meal.prepMinutes, costEur = meal.costEur, kcal = meal.kcal, proteinG = meal.proteinG, carbsG = meal.carbsG,
            fatG = meal.fatG, prepSessionRef = meal.prepSessionRef, time = meal.time, order = order,
        )
    }
}

/** Planning lu avec ses jours et repas, jours par rang, repas dans l'ordre de la journée (`dayOrder`). */
data class PlanWithDays(val plan: PlanEntity, val days: List<DayWithMeals>) {
    val endDay: LocalDate get() = days.maxOfOrNull { it.day.day } ?: plan.startDay.plusDays(6)
    fun contains(day: LocalDate) = !day.isBefore(plan.startDay) && !day.isAfter(endDay)
    val dto get() = WeekPlanDTO(plan.prepSessions, days.map { it.dto })
}

data class DayWithMeals(val day: DayEntity, val meals: List<MealEntity>, val extras: List<ExtraEntity> = emptyList()) {
    /** Mangé ce jour : repas cochés (à leur part) et extras (`Totals.actual`). */
    val actualTotals: MacroTotals
        get() = (meals.filter { it.status == MealStatus.EATEN }.map { it.eatenMacros } + extras.map { it.macros })
            .fold(MacroTotals(0.0, 0.0, 0.0, 0.0)) { acc, m -> acc + m }
    val dto get() = DayPlanDTO(day.offset, meals.map { it.dto })
    val plannedTotals get() = meals.fold(MacroTotals(0.0, 0.0, 0.0, 0.0)) { acc, m -> acc + m.macros }
    val plannedCostEur get() = meals.sumOf { it.costEur }
}

@Dao
interface PlanDao {
    @Query("SELECT * FROM plan WHERE isCurrent = 1 ORDER BY startDayKey")
    fun observeActivePlans(): Flow<List<PlanEntity>>

    @Query("SELECT * FROM plan WHERE isCurrent = 1 ORDER BY startDayKey")
    suspend fun activePlans(): List<PlanEntity>

    @Query("SELECT * FROM plan ORDER BY createdAtMillis DESC")
    fun observeAllPlans(): Flow<List<PlanEntity>>

    @Query("SELECT * FROM plan WHERE isCurrent = 0 ORDER BY createdAtMillis DESC")
    suspend fun pastPlans(): List<PlanEntity>

    @Query("SELECT * FROM day_plan ORDER BY planId, `offset`")
    fun observeDays(): Flow<List<DayEntity>>

    @Query("SELECT * FROM meal ORDER BY dayId, `order`")
    fun observeMeals(): Flow<List<MealEntity>>

    @Query("SELECT * FROM day_plan WHERE planId = :planId ORDER BY `offset`")
    suspend fun days(planId: String): List<DayEntity>

    @Query("SELECT * FROM meal WHERE dayId = :dayId ORDER BY `order`")
    suspend fun meals(dayId: Long): List<MealEntity>

    @Insert suspend fun insert(plan: PlanEntity)
    @Insert suspend fun insert(day: DayEntity): Long
    @Insert suspend fun insert(meal: MealEntity): Long
    @Update suspend fun update(plan: PlanEntity)
    @Update suspend fun update(day: DayEntity)
    @Update suspend fun update(meal: MealEntity)

    @Query("SELECT * FROM meal WHERE id = :id") suspend fun meal(id: Long): MealEntity?

    /** Jours avec au moins un repas mangé (note demandée après plusieurs jours suivis). */
    @Query("SELECT COUNT(DISTINCT d.dayKey) FROM meal m JOIN day_plan d ON d.id = m.dayId WHERE m.statusRaw = 'eaten'") suspend fun trackedDays(): Int
    @Query("SELECT * FROM day_plan WHERE id = :id") suspend fun day(id: Long): DayEntity?
    @Query("SELECT * FROM plan WHERE id = :id") suspend fun plan(id: String): PlanEntity?

    @Query("DELETE FROM day_plan WHERE id = :dayId") suspend fun deleteDay(dayId: Long)
    @Query("DELETE FROM meal WHERE id = :mealId") suspend fun deleteMeal(mealId: Long)
    @Query("DELETE FROM plan WHERE id = :planId") suspend fun deletePlan(planId: String)

    @Transaction
    suspend fun withDays(plan: PlanEntity): PlanWithDays = PlanWithDays(plan, days(plan.id).map { DayWithMeals(it, dayOrder(meals(it.id))) })

    @Query("UPDATE meal SET statusRaw = :status, statusChangedAtMillis = :at, eatenFraction = :fraction WHERE id = :id")
    suspend fun setStatus(id: Long, status: String, at: Long, fraction: Double?)
}

/**
 * Enregistrement des plannings (portage de `PlanStore.saveWeek` et de ses aides) : une période remplace seulement les
 * jours qu'elle couvre ; planning entièrement couvert → historique ; jour déjà commencé → historique, repas cochés
 * repris ; jours futurs remplacés → supprimés. Une seule transaction : aucun état partiel.
 */
class PlanStore(private val database: ShreddishDatabase) {
    private val dao = database.plans()
    private val shopping by lazy { ShoppingStore(database) }

    suspend fun saveWeek(
        week: WeekPlanDTO, startDay: LocalDate, targets: NutritionTargets, createdAtMillis: Long, today: LocalDate,
        pantry: List<IngredientDTO> = emptyList(), hacks: Map<String, app.shreddish.core.PlanHacks.Use> = emptyMap(),
    ): String = database.withTransaction {
        val endDay = startDay.plusDays(maxOf(week.days.maxOfOrNull { it.dayOffset } ?: 6, 0).toLong())
        val active = dao.activePlans().map { dao.withDays(it) }
        // Aujourd'hui remplacé : repas déjà cochés repris dans le nouveau planning (journal visible).
        val startedToday = if (!startDay.isAfter(today) && !today.isAfter(endDay)) {
            active.flatMap { it.days }.filter { it.day.day == today }.map { it.day.id }
        } else emptyList()
        for (plan in active) {
            carve(plan, startDay, endDay, today)
            val fresh = dao.activePlans().firstOrNull { it.id == plan.plan.id } ?: continue
            if (dao.withDays(fresh).endDay.isBefore(today)) dao.update(fresh.copy(isCurrent = false))
        }

        val plan = PlanEntity(
            startDayKey = startDay.key, createdAtMillis = createdAtMillis,
            targetsJson = storeJson.encodeToString(NutritionTargets.serializer(), targets),
            prepSessionsJson = storeJson.encodeToString(ListSerializer(PrepSessionDTO.serializer()), week.prepSessions),
            pantryJson = pantry.takeIf { it.isNotEmpty() }?.let { storeJson.encodeToString(ListSerializer(IngredientDTO.serializer()), it) },
        )
        dao.insert(plan)
        // Astuces du planning (FR-2718) avant la liste de courses.
        PlanHackStore.store(plan.id, hacks)
        var todayDayId: Long? = null
        for (day in week.days) {
            val date = startDay.plusDays(day.dayOffset.toLong())
            val dayId = dao.insert(DayEntity(planId = plan.id, dayKey = date.key, offset = day.dayOffset))
            if (date == today) todayDayId = dayId
            sortedMeals(day.meals).forEachIndexed { index, meal -> dao.insert(MealEntity.of(meal, dayId, index)) }
        }
        todayDayId?.let { target ->
            for (source in startedToday) carryLogged(source, target)
            // Écarts notés aujourd'hui sans planning (FR-018e) : repris aussi.
            val journal = database.journal()
            for (free in journal.freeExtras().filter { it.dayKey == today.key }) {
                journal.insert(free.asExtra.copy(id = 0, dayId = target))
                journal.deleteFree(free.id)
            }
        }
        plan.id
    }.also { shopping.rebuildActive() }

    suspend fun deletePlan(planId: String) {
        dao.deletePlan(planId)
        database.shopping().reopen(planId)
        // Restes reportés depuis ce planning : courses suivantes recalculées.
        shopping.rebuildActive()
    }

    private suspend fun rebuildFor(dayId: Long) { dao.day(dayId)?.let { shopping.rebuild(it.planId) } }

    /** Repas coché mangé (à sa part), sauté, ou remis à prévu. */
    suspend fun setStatus(mealId: Long, status: MealStatus, fraction: Double?) =
        dao.setStatus(mealId, status.name.lowercase(), System.currentTimeMillis(), if (status == MealStatus.EATEN && fraction != 1.0) fraction else null)

    /**
     * Repas encore prévus d'un jour passé marqués sautés (écart, cheat meal, `skipRemaining` iOS) ; renvoie leurs
     * identifiants, pour pouvoir les remettre à prévu.
     */
    suspend fun skipRemaining(dayId: Long): List<Long> = database.withTransaction {
        val ids = dao.meals(dayId).filter { it.status == MealStatus.PLANNED }.map { it.id }
        val now = System.currentTimeMillis()
        for (id in ids) dao.setStatus(id, MealStatus.SKIPPED.name.lowercase(), now, null)
        ids
    }

    /** Planning d'un repas (courses du planning suivant après une coche). */
    suspend fun planOfMeal(mealId: Long): PlanEntity? = dao.meal(mealId)?.let { dao.day(it.dayId) }?.let { dao.plan(it.planId) }

    /** Planning d'un jour. */
    suspend fun planOfDay(dayId: Long): PlanEntity? = dao.day(dayId)?.let { dao.plan(it.planId) }

    /**
     * Remplace les repas prévus d'un jour (régénération) ; repas mangés ou sautés gardés, un nouveau repas du même
     * type qu'un gardé écarté. Rang par type de repas, gardés avant nouveaux.
     */
    suspend fun replaceDay(dayId: Long, day: DayPlanDTO) = database.withTransaction {
        val current = dao.meals(dayId)
        val kept = current.filter { it.status != MealStatus.PLANNED }
        current.filter { it.status == MealStatus.PLANNED }.forEach { dao.deleteMeal(it.id) }
        val keptTypes = kept.groupingBy { it.type }.eachCount().toMutableMap()
        val fresh = sortedMeals(day.meals).filter { meal ->
            val count = keptTypes[meal.type] ?: 0
            if (count > 0) { keptTypes[meal.type] = count - 1; false } else true
        }
        val ordered = (kept.map { it to 0 } + fresh.map { MealEntity.of(it, dayId, 0) to 1 })
            .sortedWith(compareBy({ it.first.type.sortIndex }, { it.second }))
        ordered.forEachIndexed { index, (meal, isNew) ->
            if (isNew == 1) dao.insert(meal.copy(order = index)) else if (meal.order != index) dao.update(meal.copy(order = index))
        }
    }.also { rebuildFor(dayId) }

    /** Remplace un repas : nouveau repas au même rang, prévu. Renvoie son identifiant. */
    suspend fun replaceMeal(mealId: Long, meal: MealDTO): Long? = database.withTransaction {
        val old = dao.meal(mealId) ?: return@withTransaction null
        dao.deleteMeal(mealId)
        dao.insert(MealEntity.of(meal, old.dayId, old.order))
    }.also { id -> id?.let { dao.meal(it) }?.let { rebuildFor(it.dayId) } }

    /** Repas modifié par l'utilisateur (spec 017) : contenu remplacé, statut gardé. */
    suspend fun updateMeal(mealId: Long, meal: MealDTO) {
        val old = dao.meal(mealId) ?: return
        dao.update(MealEntity.of(meal, old.dayId, old.order).copy(id = old.id, statusRaw = old.statusRaw, statusChangedAtMillis = old.statusChangedAtMillis, eatenFraction = old.eatenFraction))
        rebuildFor(old.dayId)
    }

    /** Recette rédigée pour un repas toujours sans étapes. */
    suspend fun writeSteps(mealId: Long, steps: List<String>) {
        val meal = dao.meal(mealId) ?: return
        if (meal.steps.isNotEmpty()) return
        dao.update(meal.copy(stepsJson = storeJson.encodeToString(ListSerializer(String.serializer()), steps)))
    }

    /** Déroulé de session enregistré et étapes du jour J des repas liés (`BatchPlan.store`). */
    suspend fun storeSession(planId: String, sessionIndex: Int, writing: app.shreddish.core.PrepSessionWriting, mealSteps: Map<Long, List<String>>) =
        database.withTransaction {
            val plan = dao.plan(planId) ?: return@withTransaction
            val sessions = plan.prepSessions.map { if (it.index == sessionIndex) it.copy(written = writing) else it }
            dao.update(plan.copy(prepSessionsJson = storeJson.encodeToString(ListSerializer(PrepSessionDTO.serializer()), sessions)))
            for ((mealId, steps) in mealSteps) {
                val meal = dao.meal(mealId) ?: continue
                if (steps.isNotEmpty()) dao.update(meal.copy(stepsJson = storeJson.encodeToString(ListSerializer(String.serializer()), steps)))
            }
        }

    /** Planning précédent : commencé avant, fini au plus 8 jours avant son début (`previousPlan`). */
    suspend fun previousPlan(plan: PlanEntity): PlanWithDays? {
        val all = (dao.activePlans() + dao.pastPlans()).map { dao.withDays(it) }
        return all.filter { it.plan.id != plan.id && it.plan.startDay.isBefore(plan.startDay) && !it.endDay.isBefore(plan.startDay.minusDays(8)) }
            .maxWithOrNull(compareBy({ it.plan.startDayKey }, { it.plan.createdAtMillis }))
    }

    /** Plannings actifs lus une fois. */
    suspend fun active(): List<PlanWithDays> = dao.activePlans().map { dao.withDays(it) }

    /** Repas à venir (aujourd'hui compris), encore prévus, qui contiennent au moins un des aliments. */
    suspend fun upcomingMeals(foods: List<String>, today: LocalDate): List<MealEntity> {
        if (foods.isEmpty()) return emptyList()
        return active().flatMap { it.days }.filter { !it.day.day.isBefore(today) }.flatMap { it.meals }
            .filter { it.status == MealStatus.PLANNED && app.shreddish.core.AIOutputValidator.excludedFood(it.dto, foods) != null }
    }

    /** Plannings actifs avec leurs jours et repas, relus à chaque changement. */
    fun observeActive(): Flow<List<PlanWithDays>> = observe(dao.observeActivePlans())

    /** Tous les plannings, historique compris, du plus récent au plus ancien. */
    fun observeAll(): Flow<List<PlanWithDays>> = observe(dao.observeAllPlans())

    private fun observe(source: Flow<List<PlanEntity>>): Flow<List<PlanWithDays>> = combine(source, dao.observeDays(), dao.observeMeals(), database.journal().observeExtras()) { plans, days, meals, extras ->
        val mealsByDay = meals.groupBy { it.dayId }
        val extrasByDay = extras.groupBy { it.dayId }
        val daysByPlan = days.groupBy { it.planId }
        plans.map { plan ->
            PlanWithDays(plan, (daysByPlan[plan.id] ?: emptyList()).sortedBy { it.offset }.map { day ->
                DayWithMeals(day, dayOrder(mealsByDay[day.id] ?: emptyList()), extrasByDay[day.id] ?: emptyList())
            })
        }
    }.flowOn(kotlinx.coroutines.Dispatchers.Default)

    /** Repas mangés ou sautés de `source` repris dans `target` ; un repas prévu du même type est retiré. */
    private suspend fun carryLogged(sourceDayId: Long, targetDayId: Long) {
        val logged = dao.meals(sourceDayId).filter { it.status != MealStatus.PLANNED }
        val journal = database.journal()
        for (extra in journal.extras(sourceDayId)) journal.update(extra.copy(dayId = targetDayId))
        if (logged.isEmpty()) return
        val types = logged.groupingBy { it.type }.eachCount().toMutableMap()
        for (meal in dao.meals(targetDayId).filter { it.status == MealStatus.PLANNED }) {
            val count = types[meal.type] ?: 0
            if (count <= 0) continue
            types[meal.type] = count - 1
            dao.deleteMeal(meal.id)
        }
        for (meal in logged) dao.update(meal.copy(dayId = targetDayId))
        val ordered = dao.meals(targetDayId).sortedWith(
            compareBy<MealEntity>({ it.type.sortIndex }, { if (it.status == MealStatus.PLANNED) 1 else 0 }, { it.order }),
        )
        ordered.forEachIndexed { index, meal -> if (meal.order != index) dao.update(meal.copy(order = index)) }
    }

    /** Retire d'un planning actif les jours de `start..end` (voir la classe). */
    private suspend fun carve(plan: PlanWithDays, start: LocalDate, end: LocalDate, today: LocalDate) {
        val covered = plan.days.filter { !it.day.day.isBefore(start) && !it.day.day.isAfter(end) }
        if (covered.isEmpty()) return
        if (covered.size == plan.days.size) {
            dao.update(plan.plan.copy(isCurrent = false))
            return
        }
        val started = covered.filter { !it.day.day.isAfter(today) }
        if (started.isNotEmpty()) {
            val archive = sibling(plan.plan).copy(isCurrent = false)
            dao.insert(archive)
            for (day in started) dao.update(day.day.copy(planId = archive.id))
            keepOwnSessions(archive.id)
            rebase(archive.id)
        }
        for (day in covered) if (day.day.day.isAfter(today)) dao.deleteDay(day.day.id)

        val remaining = plan.days.filter { it !in covered }
        val tail = remaining.filter { it.day.day.isAfter(end) }
        if (tail.isNotEmpty() && remaining.any { it.day.day.isBefore(start) }) {
            val next = sibling(plan.plan).copy(pantryJson = plan.plan.pantryJson)
            dao.insert(next)
            for (day in tail) dao.update(day.day.copy(planId = next.id))
            keepOwnSessions(next.id)
            rebase(next.id)
        }
        keepOwnSessions(plan.plan.id)
        rebase(plan.plan.id)
    }

    /** Planning vide aux mêmes cibles, même date de création et même premier jour ; sessions reprises puis triées (`keepOwnSessions`). */
    private fun sibling(plan: PlanEntity) =
        PlanEntity(startDayKey = plan.startDayKey, createdAtMillis = plan.createdAtMillis, targetsJson = plan.targetsJson, prepSessionsJson = plan.prepSessionsJson)

    /**
     * Planning découpé : chaque session de batch cooking reste dans le planning qui contient son jour de cuisine
     * (avant `rebase`, rangs encore comptés depuis le premier jour d'origine).
     */
    private suspend fun keepOwnSessions(planId: String) {
        val plan = dao.plan(planId) ?: return
        val days = dao.days(planId).map { it.day }.toSet()
        val kept = plan.prepSessions.filter { plan.startDay.plusDays(it.dayOffset.toLong()) in days }
        if (kept.size != plan.prepSessions.size) dao.update(plan.copy(prepSessionsJson = storeJson.encodeToString(ListSerializer(PrepSessionDTO.serializer()), kept)))
    }

    /** Premier jour recalé sur le premier jour restant ; rangs et sessions de batch cooking décalés. */
    private suspend fun rebase(planId: String) {
        val plan = dao.activePlans().firstOrNull { it.id == planId } ?: dao.pastPlans().firstOrNull { it.id == planId } ?: return
        val days = dao.days(planId)
        val first = days.minOfOrNull { it.day } ?: return
        if (!first.isAfter(plan.startDay)) return
        val shift = ChronoUnit.DAYS.between(plan.startDay, first).toInt()
        for (day in days) dao.update(day.copy(offset = day.offset - shift))
        val sessions = plan.prepSessions.mapNotNull { s -> s.copy(dayOffset = s.dayOffset - shift).takeIf { it.dayOffset >= 0 } }
        dao.update(plan.copy(startDayKey = first.key, prepSessionsJson = storeJson.encodeToString(ListSerializer(PrepSessionDTO.serializer()), sessions)))
    }

    companion object {
        /** Ingrédients des repas pas mangés des `days` derniers jours (`uneatenIngredients`), coût nul, quantités arrondies (comme `rounded()` Swift). */
        fun uneatenIngredients(plans: List<PlanWithDays>, today: LocalDate, days: Long = 3): List<IngredientDTO> {
            val totals = LinkedHashMap<String, IngredientDTO>()
            val meals = plans.flatMap { it.days }.filter { it.day.day.isBefore(today) && !it.day.day.isBefore(today.minusDays(days)) }
                .flatMap { it.meals }.filter { it.status != MealStatus.EATEN }
            for (ingredient in meals.flatMap { it.ingredients }) {
                val key = "${app.shreddish.core.TextNormalizer.singular(ingredient.name)}|${ingredient.unit}"
                val total = totals[key]
                totals[key] = total?.copy(quantity = total.quantity + ingredient.quantity) ?: ingredient.copy(costEur = 0.0)
            }
            return totals.values.map { it.copy(quantity = it.quantity.roundedSwift()) }
        }

        /** Repas par moment de la journée, ordre de l'IA gardé à moment égal. */
        fun sortedMeals(meals: List<MealDTO>) = meals.withIndex().sortedWith(compareBy({ it.value.type.sortIndex }, { it.index })).map { it.value }

        /** Semaines parcourables : historique (sans chevauchement, avant les plannings actifs) puis plannings actifs. */
        fun browsableWeeks(active: List<PlanWithDays>, history: List<PlanWithDays>): List<PlanWithDays> {
            val sortedActive = active.sortedBy { it.plan.startDayKey }
            val firstActive = sortedActive.firstOrNull()?.plan?.startDay
            val kept = mutableListOf<PlanWithDays>()
            for (plan in history.sortedByDescending { it.plan.createdAtMillis }) {
                if (plan.days.isEmpty()) continue
                if (firstActive != null && !plan.endDay.isBefore(firstActive)) continue
                if (kept.any { !it.plan.startDay.isAfter(plan.endDay) && !plan.plan.startDay.isAfter(it.endDay) }) continue
                kept += plan
            }
            return kept.sortedBy { it.plan.startDayKey } + sortedActive
        }

        /**
         * Jours du journal (`JournalWindow`, `journalDays` iOS) avec leur planning : planning du jour (`focusPlan` des
         * plannings actifs), jours à venir des autres plannings actifs (2026-12-27, FR-018f) et 7 derniers jours de tous les
         * plannings, historique compris.
         */
        fun journalDays(plans: List<PlanWithDays>, today: LocalDate): List<Pair<DayWithMeals, PlanWithDays>> {
            val focus = focusPlan(plans.filter { it.plan.isCurrent }, today)
            val days = plans.flatMap { plan -> plan.days.map { it to plan } }
            val ahead = plans.filter { it.plan.isCurrent }.flatMap { it.days }.map { it.day.day }.filter { it.isAfter(today) }
            return app.shreddish.core.JournalWindow.days(
                days, focus?.days.orEmpty().map { it.day.day }.toSet() + ahead, today,
                { it.first.day.day }, { it.second.plan.isCurrent }, { it.second.plan.createdAtMillis },
            )
        }

        /** Jours du journal, jours sans planning compris (`JournalWindow.freeDays`, FR-018e) : planning `null` pour ceux-là. */
        fun journalDays(plans: List<PlanWithDays>, free: List<FreeExtraEntity>, today: LocalDate): List<Pair<DayWithMeals, PlanWithDays?>> {
            val planned = journalDays(plans, today)
            val extras = free.groupBy { it.dayKey }
            val loose = app.shreddish.core.JournalWindow.freeDays(
                planned.map { it.first.day.day }.toSet(), extras.keys.map(::dayOf).toSet(), plans.isNotEmpty(), today,
            ).map { day ->
                DayWithMeals(DayEntity(FreeExtraEntity.freeDayId(day.key), "", day.key, 0), emptyList(), extras[day.key].orEmpty().map { it.asExtra }) to null
            }
            return (planned + loose).sortedBy { it.first.day.dayKey }
        }

        /** Semaine (`browsableWeeks`) où se trouve un jour : la dernière commencée ce jour-là ou avant, sinon la première. */
        fun weekOf(day: LocalDate, weeks: List<PlanWithDays>): PlanWithDays? = weeks.lastOrNull { !it.plan.startDay.isAfter(day) } ?: weeks.firstOrNull()

        /**
         * Cases d'une semaine dans l'onglet Repas (2026-12-27, FR-018f ; `stripDays` iOS) : ses jours, plus ceux du journal sans
         * semaine à eux (jour libre, jour gardé d'un planning remplacé), rangés avec la semaine qui les précède.
         */
        fun stripDays(plan: PlanWithDays, weeks: List<PlanWithDays>, journal: List<Pair<DayWithMeals, PlanWithDays?>>): List<Pair<DayWithMeals, PlanWithDays?>> {
            val near = journal.filter { weekOf(it.first.day.day, weeks)?.plan?.id == plan.plan.id }
            val taken = near.map { it.first.day.dayKey }.toSet()
            return (plan.days.filter { it.day.dayKey !in taken }.map { it to plan } + near).sortedBy { it.first.day.dayKey }
        }

        /** Planning à montrer : celui qui contient aujourd'hui, sinon le prochain, sinon le dernier. */
        fun focusPlan(plans: List<PlanWithDays>, today: LocalDate): PlanWithDays? {
            val sorted = plans.sortedBy { it.plan.startDayKey }
            return sorted.firstOrNull { it.contains(today) } ?: sorted.firstOrNull { it.plan.startDay.isAfter(today) } ?: sorted.lastOrNull()
        }
    }
}

/**
 * Repas dans l'ordre de la journée, comme `DayPlan.sortedMeals` iOS (`MealOrder`) : affichage, planning envoyé à l'IA,
 * compléments et rangs de « Réduire le coût » lisent tous cette liste.
 */
fun dayOrder(meals: List<MealEntity>) = app.shreddish.core.MealOrder.sorted(meals, { it.time }, { it.type }, { it.order })

/** Clé AAAAMMJJ → jour local. */
fun dayOf(key: Int): LocalDate = LocalDate.of(key / 10_000, key / 100 % 100, key % 100)
