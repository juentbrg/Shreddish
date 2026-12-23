package app.shreddish.core

import java.time.LocalDate

/**
 * Jours atteignables depuis le journal (2026-12-20, FR-018c) : ceux du planning affiché, plus les `PAST_DAYS` derniers
 * jours, quel que soit leur planning (semaine terminée, jour gardé dans l'historique). Un même jour peut figurer dans
 * plusieurs plannings (spec 021) : un seul exemplaire, celui que compte le bilan (`MonthlyReport.trackedMeals`).
 * Portage de `JournalWindow` iOS (`shared/fixtures/journal_days.json`).
 */
object JournalWindow {
    /** Jours passés atteignables, aujourd'hui exclu. */
    const val PAST_DAYS = 7L

    /** Un exemplaire par jour, trié par jour : planning actif, sinon le plus récent ; premier gardé à égalité. */
    fun <T> onePerDay(items: List<T>, day: (T) -> LocalDate, isCurrent: (T) -> Boolean, createdAtMillis: (T) -> Long): List<T> {
        val kept = LinkedHashMap<LocalDate, T>()
        val rank = compareBy<T>({ isCurrent(it) }, { createdAtMillis(it) })
        for (item in items) {
            val other = kept[day(item)]
            if (other == null || rank.compare(item, other) > 0) kept[day(item)] = item
        }
        return kept.values.sortedBy(day)
    }

    /** Jours du journal : jours du planning affiché (`focusDays`) et jours de `today − PAST_DAYS` à `today`. */
    fun <T> days(
        items: List<T>, focusDays: Set<LocalDate>, today: LocalDate,
        day: (T) -> LocalDate, isCurrent: (T) -> Boolean, createdAtMillis: (T) -> Long,
    ): List<T> {
        val earliest = today.minusDays(PAST_DAYS)
        val visible = items.filter { val date = day(it); date in focusDays || (!date.isBefore(earliest) && !date.isAfter(today)) }
        return onePerDay(visible, day, isCurrent, createdAtMillis)
    }

    /**
     * Jours libres, sans planning (2026-12-23, FR-018e) : aujourd'hui dès qu'un planning a existé, et les jours passés de
     * la fenêtre où un écart a été noté (`logged`). Jamais un jour déjà couvert par un planning (`covered`).
     */
    fun freeDays(covered: Set<LocalDate>, logged: Set<LocalDate>, hasPlans: Boolean, today: LocalDate): List<LocalDate> =
        (PAST_DAYS downTo 0L).map { today.minusDays(it) }.filter { it !in covered && (it in logged || (it == today && hasPlans)) }
}
