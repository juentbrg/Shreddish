package app.shreddish.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.util.Locale

@Serializable
data class DayPlanDTO(@SerialName("day_offset") val dayOffset: Int, val meals: List<MealDTO>)

/** Déroulé d'une session écrit après les portions finales (spec 025). */
@Serializable
data class PrepSessionWriting(
    @SerialName("duration_minutes") val durationMinutes: Int,
    val steps: List<String>,
    val signature: Int,
)

@Serializable
data class PrepSessionDTO(
    val index: Int,
    @SerialName("day_offset") val dayOffset: Int,
    val title: String,
    @SerialName("duration_minutes") val durationMinutes: Int,
    val steps: List<String> = emptyList(),
    val written: PrepSessionWriting? = null,
) {
    val displaySteps get() = written?.steps ?: steps
    val displayDuration get() = written?.durationMinutes ?: durationMinutes
}

@Serializable
data class WeekPlanDTO(@SerialName("prep_sessions") val prepSessions: List<PrepSessionDTO>, val days: List<DayPlanDTO>)

/** Heure « HH:mm » → minutes depuis minuit (portage de `SupplementPlacement.minutes`). */
fun clockMinutes(time: String?): Int? {
    val parts = time?.split(":") ?: return null
    if (parts.size != 2) return null
    val hours = parts[0].toIntOrNull() ?: return null
    val minutes = parts[1].toIntOrNull() ?: return null
    return hours * 60 + minutes
}

/**
 * Ordre des repas dans la journée (portage de `MealOrder`, `shared/fixtures/meal_order.json`) : heure prévue, sinon
 * heure habituelle du moment ; rang d'origine à égalité.
 */
object MealOrder {
    fun minutes(time: String?, type: MealType) = clockMinutes(time) ?: type.typicalMinutes

    fun <T> sorted(meals: List<T>, time: (T) -> String?, type: (T) -> MealType, order: (T) -> Int): List<T> =
        meals.sortedWith(compareBy<T>({ minutes(time(it), type(it)) }, { order(it) }))
}

fun clockText(minutes: Int) = String.format(Locale.ROOT, "%02d:%02d", minutes / 60 % 24, minutes % 60)

/** Rayon déduit du nom quand un mot-clé ne laisse pas de doute (portage de `AisleClassifier`). */
object AisleClassifier {
    fun corrected(name: String, aisle: Aisle) = inferred(name) ?: aisle

    fun inferred(name: String): Aisle? {
        val words = " " + TextNormalizer.singular(name).replace("'", " ") + " "
        fun has(keywords: List<String>) = keywords.any { words.contains(" $it ") }
        return when {
            has(FROZEN) -> Aisle.SURGELES
            has(PANTRY) -> Aisle.EPICERIE
            has(DAIRY) -> Aisle.CREMERIE
            has(MEAT_FISH) -> Aisle.VIANDE_POISSON
            has(BAKERY) -> Aisle.BOULANGERIE
            else -> null
        }
    }

    private val FROZEN = listOf("surgele", "surgelee", "congele", "congelee")
    private val PANTRY = listOf(
        "boite", "conserve", "au naturel", "lait de coco", "lait d amande", "lait de soja", "lait d avoine",
        "beurre de cacahuete", "beurre d arachide", "creme de coco", "bouillon", "sauce", "oeuf",
    )
    private val DAIRY = listOf(
        "yaourt", "yogourt", "yoghourt", "fromage", "skyr", "lait", "beurre", "creme fraiche", "creme",
        "mozzarella", "feta", "emmental", "comte", "parmesan", "ricotta", "cottage", "faisselle", "petit suisse", "kefir",
    )
    private val MEAT_FISH = listOf(
        "poulet", "dinde", "boeuf", "porc", "veau", "agneau", "jambon", "lardon", "steak", "viande",
        "hache", "hachee", "saumon", "cabillaud", "colin", "merlu", "lieu", "truite", "crevette", "filet de poisson", "poisson",
    )
    private val BAKERY = listOf("pain", "baguette", "brioche")
}

/** Fenêtre de repas d'un jeûne intermittent (spec 015), en minutes depuis minuit. */
class EatingWindow(startMinutes: Int, endMinutes: Int) {
    val startMinutes = startMinutes.coerceIn(0, 24 * 60 - 1 - MINIMUM_MINUTES)
    val endMinutes = endMinutes.coerceIn(this.startMinutes + MINIMUM_MINUTES, 24 * 60 - 1)

    val fastingMinutes get() = 24 * 60 - (endMinutes - startMinutes)
    val label get() = "${clockText(startMinutes)}-${clockText(endMinutes)}"

    operator fun contains(minutes: Int) = minutes in startMinutes..endMinutes

    /** Heures ramenées dans la fenêtre, réparties au quart d'heure dans l'ordre des heures proposées. */
    fun fit(meals: List<MealDTO>): List<MealDTO> {
        val times = meals.map { clockMinutes(it.time) }
        if (times.all { it != null && it in this }) return meals
        val order = meals.indices.sortedWith(compareBy<Int> { times[it] ?: Int.MAX_VALUE }.thenBy { it })
        val fitted = meals.toMutableList()
        val span = endMinutes - startMinutes
        order.forEachIndexed { rank, index ->
            val offset = if (order.size > 1) span * rank / (order.size - 1) else 0
            val quarter = minOf((startMinutes + offset) / 15 * 15, endMinutes)
            fitted[index] = fitted[index].copy(time = clockText(maxOf(quarter, startMinutes)))
        }
        return fitted
    }

    fun fit(time: String?): String? {
        val minutes = clockMinutes(time) ?: return time
        return clockText(minutes.coerceIn(startMinutes, endMinutes))
    }

    override fun equals(other: Any?) = other is EatingWindow && other.startMinutes == startMinutes && other.endMinutes == endMinutes
    override fun hashCode() = startMinutes * 31 + endMinutes

    companion object {
        const val MINIMUM_MINUTES = 4 * 60
        val DEFAULT = EatingWindow(12 * 60, 19 * 60 + 30)
    }
}

/** Repas de la journée choisi par l'utilisateur (spec 026). */
@Serializable
data class DaySlot(val type: MealType, val minutes: Int) {
    val time get() = String.format(Locale.ROOT, "%02d:%02d", minutes / 60, minutes % 60)
}

/** Structure de la journée (portage de la partie pure de `DayStructure.swift`). */
object DayStructure {
    const val MAX_SLOTS = 6

    fun sorted(slots: List<DaySlot>) = slots.sortedBy { it.minutes }

    fun suggested(count: Int, window: EatingWindow?): List<DaySlot> {
        val n = count.coerceIn(2, MAX_SLOTS)
        return if (window != null) fastingDay(n, window) else usualDay(n)
    }

    private fun usualDay(count: Int): List<DaySlot> {
        fun slot(type: MealType, hour: Int, minute: Int = 0) = DaySlot(type, hour * 60 + minute)
        val day = listOf(
            slot(MealType.BREAKFAST, 8), slot(MealType.SNACK, 10, 30), slot(MealType.LUNCH, 12, 30), slot(MealType.SNACK, 16, 30),
            slot(MealType.DINNER, 19, 30), slot(MealType.SNACK, 21, 30),
        )
        return when (count) {
            2 -> listOf(day[2], day[4])
            3 -> listOf(day[0], day[2], day[4])
            4 -> listOf(day[0], day[2], day[3], day[4])
            5 -> day.take(5)
            else -> day
        }
    }

    private fun fastingDay(count: Int, window: EatingWindow): List<DaySlot> {
        val L = MealType.LUNCH; val S = MealType.SNACK; val D = MealType.DINNER
        val types = when (count) {
            2 -> listOf(L, D); 3 -> listOf(L, S, D); 4 -> listOf(L, S, D, S); 5 -> listOf(L, S, S, D, S)
            else -> listOf(L, S, S, D, S, S)
        }
        val span = (window.endMinutes - window.startMinutes).toDouble()
        return types.mapIndexed { index, type ->
            val raw = window.startMinutes + span * index / (count - 1)
            // Dernier repas à 23:53 : 23:45, jamais « 24:00 ».
            DaySlot(type, minOf((raw / 15).roundedSwift().toInt() * 15, 23 * 60 + 45))
        }
    }

    /** Plats recalés sur la structure ; nombre différent : inchangés. */
    fun apply(slots: List<DaySlot>, meals: List<MealDTO>): List<MealDTO> {
        if (slots.isEmpty() || meals.size != slots.size) return meals
        val ordered = meals.withIndex().sortedWith(compareBy<IndexedValue<MealDTO>> { clockMinutes(it.value.time) ?: it.value.type.typicalMinutes }.thenBy { it.index })
        val free = sorted(slots).toMutableList()
        val assigned = HashMap<Int, DaySlot>()
        for ((index, meal) in ordered) {
            val slot = free.indexOfFirst { it.type == meal.type }
            if (slot >= 0) assigned[index] = free.removeAt(slot)
        }
        for ((index, _) in ordered) if (assigned[index] == null) assigned[index] = free.removeAt(0)
        return meals.mapIndexed { index, meal -> assigned[index]?.let { meal.copy(type = it.type, time = it.time) } ?: meal }
    }
}

/** Batch cooking (spec 025) : liens repas ↔ session réparés (portage de `BatchPlan.repair`). */
object BatchPlan {
    const val FRIDGE_DAYS = 3
    const val MIN_MEALS = 2

    fun repair(week: WeekPlanDTO): Pair<WeekPlanDTO, List<ValidationIssue>> {
        val days = week.days.map { it.copy(meals = it.meals.toMutableList()) }.toMutableList()
        val corrections = mutableListOf<ValidationIssue>()
        val sessionDays = LinkedHashMap<Int, Int>().apply { for (s in week.prepSessions) putIfAbsent(s.index, s.dayOffset) }
        fun unlink(isBroken: (MealDTO, Int) -> Boolean) {
            for (d in days.indices) {
                val meals = days[d].meals.toMutableList()
                for (m in meals.indices) {
                    val meal = meals[m]
                    if (meal.prepSessionRef == null || !isBroken(meal, days[d].dayOffset)) continue
                    meals[m] = meal.copy(prepSessionRef = null)
                    corrections += ValidationIssue.PrepSessionRefCleared(meal.name)
                }
                days[d] = days[d].copy(meals = meals)
            }
        }
        unlink { meal, offset ->
            val sessionDay = sessionDays[meal.prepSessionRef] ?: return@unlink true
            offset < sessionDay || offset - sessionDay > FRIDGE_DAYS
        }
        val counts = days.flatMap { it.meals }.mapNotNull { it.prepSessionRef }.groupingBy { it }.eachCount()
        val kept = week.prepSessions.filter { (counts[it.index] ?: 0) >= MIN_MEALS }
        val keptIndexes = kept.map { it.index }.toSet()
        unlink { meal, _ -> (meal.prepSessionRef ?: -1) !in keptIndexes }
        return WeekPlanDTO(kept, days) to corrections
    }

    fun hasBatchMeal(day: DayPlanDTO) = day.meals.any { it.prepSessionRef != null }
}
