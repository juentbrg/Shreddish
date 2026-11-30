package app.shreddish.data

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
    val targets: NutritionTargets? get() = runCatching { storeJson.decodeFromString(NutritionTargets.serializer(), targetsJson) }.getOrNull()
    val prepSessions: List<PrepSessionDTO>
        get() = runCatching { storeJson.decodeFromString(ListSerializer(PrepSessionDTO.serializer()), prepSessionsJson) }.getOrDefault(emptyList())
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
    val ingredients: List<IngredientDTO>
        get() = runCatching { storeJson.decodeFromString(ListSerializer(IngredientDTO.serializer()), ingredientsJson) }.getOrDefault(emptyList())
    val steps: List<String> get() = runCatching { storeJson.decodeFromString(ListSerializer(String.serializer()), stepsJson) }.getOrDefault(emptyList())
    val macros get() = MacroTotals(kcal, proteinG, carbsG, fatG)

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

/** Planning lu avec ses jours et repas, jours par rang, repas par rang. */
data class PlanWithDays(val plan: PlanEntity, val days: List<DayWithMeals>) {
    val endDay: LocalDate get() = days.maxOfOrNull { it.day.day } ?: plan.startDay.plusDays(6)
    fun contains(day: LocalDate) = !day.isBefore(plan.startDay) && !day.isAfter(endDay)
    val dto get() = WeekPlanDTO(plan.prepSessions, days.map { it.dto })
}

data class DayWithMeals(val day: DayEntity, val meals: List<MealEntity>) {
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

    @Query("DELETE FROM day_plan WHERE id = :dayId") suspend fun deleteDay(dayId: Long)
    @Query("DELETE FROM meal WHERE id = :mealId") suspend fun deleteMeal(mealId: Long)
    @Query("DELETE FROM plan WHERE id = :planId") suspend fun deletePlan(planId: String)

    @Transaction
    suspend fun withDays(plan: PlanEntity): PlanWithDays = PlanWithDays(plan, days(plan.id).map { DayWithMeals(it, meals(it.id)) })
}

/**
 * Enregistrement des plannings (portage de `PlanStore.saveWeek` et de ses aides) : une période remplace seulement les
 * jours qu'elle couvre ; planning entièrement couvert → historique ; jour déjà commencé → historique, repas cochés
 * repris ; jours futurs remplacés → supprimés. Une seule transaction : aucun état partiel.
 */
class PlanStore(private val database: ShreddishDatabase) {
    private val dao = database.plans()

    suspend fun saveWeek(
        week: WeekPlanDTO, startDay: LocalDate, targets: NutritionTargets, createdAtMillis: Long, today: LocalDate,
        pantry: List<IngredientDTO> = emptyList(),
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
        var todayDayId: Long? = null
        for (day in week.days) {
            val date = startDay.plusDays(day.dayOffset.toLong())
            val dayId = dao.insert(DayEntity(planId = plan.id, dayKey = date.key, offset = day.dayOffset))
            if (date == today) todayDayId = dayId
            sortedMeals(day.meals).forEachIndexed { index, meal -> dao.insert(MealEntity.of(meal, dayId, index)) }
        }
        todayDayId?.let { target -> for (source in startedToday) carryLogged(source, target) }
        plan.id
    }

    suspend fun deletePlan(planId: String) = dao.deletePlan(planId)

    /** Plannings actifs avec leurs jours et repas, relus à chaque changement. */
    fun observeActive(): Flow<List<PlanWithDays>> = combine(dao.observeActivePlans(), dao.observeDays(), dao.observeMeals()) { plans, days, meals ->
        val mealsByDay = meals.groupBy { it.dayId }
        val daysByPlan = days.groupBy { it.planId }
        plans.map { plan ->
            PlanWithDays(plan, (daysByPlan[plan.id] ?: emptyList()).sortedBy { it.offset }.map { day ->
                DayWithMeals(day, (mealsByDay[day.id] ?: emptyList()).sortedBy { it.order })
            })
        }
    }

    /** Repas mangés ou sautés de `source` repris dans `target` ; un repas prévu du même type est retiré. */
    private suspend fun carryLogged(sourceDayId: Long, targetDayId: Long) {
        val logged = dao.meals(sourceDayId).filter { it.status != MealStatus.PLANNED }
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
            rebase(archive.id)
        }
        for (day in covered) if (day.day.day.isAfter(today)) dao.deleteDay(day.day.id)

        val remaining = plan.days.filter { it !in covered }
        val tail = remaining.filter { it.day.day.isAfter(end) }
        if (tail.isNotEmpty() && remaining.any { it.day.day.isBefore(start) }) {
            val next = sibling(plan.plan).copy(pantryJson = plan.plan.pantryJson)
            dao.insert(next)
            for (day in tail) dao.update(day.day.copy(planId = next.id))
            rebase(next.id)
        }
        rebase(plan.plan.id)
    }

    /** Planning vide aux mêmes cibles, même date de création et même premier jour. */
    private fun sibling(plan: PlanEntity) = PlanEntity(startDayKey = plan.startDayKey, createdAtMillis = plan.createdAtMillis, targetsJson = plan.targetsJson)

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
        /** Repas par moment de la journée, ordre de l'IA gardé à moment égal. */
        fun sortedMeals(meals: List<MealDTO>) = meals.withIndex().sortedWith(compareBy({ it.value.type.sortIndex }, { it.index })).map { it.value }

        /** Planning à montrer : celui qui contient aujourd'hui, sinon le prochain, sinon le dernier. */
        fun focusPlan(plans: List<PlanWithDays>, today: LocalDate): PlanWithDays? {
            val sorted = plans.sortedBy { it.plan.startDayKey }
            return sorted.firstOrNull { it.contains(today) } ?: sorted.firstOrNull { it.plan.startDay.isAfter(today) } ?: sorted.lastOrNull()
        }
    }
}

/** Clé AAAAMMJJ → jour local. */
fun dayOf(key: Int): LocalDate = LocalDate.of(key / 10_000, key / 100 % 100, key % 100)
