package app.shreddish.core

import kotlinx.serialization.Serializable
import kotlin.math.abs

/** Mode des rappels pour boire (spec 034, FR-3405, FR-3406). */
@Serializable
enum class HydrationReminderMode {
    /** Seulement en retard d'au moins un verre sur le plan du jour. */
    SMART,

    /** Toutes les X heures dans la plage éveillée. */
    INTERVAL,
}

/** Réglages de l'hydratation (portage de `HydrationSettings`, spec 034, FR-3401), propres à l'appareil. Désactivée par défaut. */
@Serializable
data class HydrationSettings(
    val enabled: Boolean = false,
    val mode: HydrationReminderMode = HydrationReminderMode.SMART,
    /** Plage éveillée, en minutes depuis minuit. */
    val wakeStartMinutes: Int = 8 * 60,
    val wakeEndMinutes: Int = 22 * 60,
    /** Verre ou gourde, en ml. */
    val glassMl: Int = 250,
    val intervalMinutes: Int = 120,
    /** Objectif posé à la main ; null : calcul automatique. */
    val manualGoalMl: Int? = null,
    /** Health Connect (Android) : eau lue et écrite, désactivé par défaut (FR-3408). */
    val healthConnect: Boolean = false,
) {
    /** Plage utilisable : fin au moins 2 h après le début (une heure de plan, une heure sans rappel). */
    val window: HydrationWindow
        get() {
            val start = wakeStartMinutes.coerceIn(0, 1439 - 120)
            return HydrationWindow(start, wakeEndMinutes.coerceAtLeast(start + 120).coerceAtMost(1439))
        }

    companion object {
        val GLASS_OPTIONS = listOf(150, 200, 250, 330, 500, 750)
        val INTERVAL_OPTIONS = listOf(60, 90, 120, 180, 240)
    }
}

/** Plage éveillée d'un jour, minutes depuis minuit. */
data class HydrationWindow(val startMinutes: Int, val endMinutes: Int) {
    /** Fin du plan : rien dans la dernière heure avant la fin de plage (FR-3404). */
    val planEndMinutes get() = endMinutes - HydrationPlan.QUIET_LAST_MINUTES
    internal val span get() = (planEndMinutes - startMinutes).coerceAtLeast(1)
}

/**
 * Objectif d'eau bue du jour (portage de `HydrationGoal`, spec 034, FR-3402) : boissons seulement, en ml.
 *
 * Source : EFSA NDA Panel, Scientific Opinion on Dietary Reference Values for water, EFSA Journal 2010;8(3):1459,
 * https://doi.org/10.2903/j.efsa.2010.1459 (DOI vérifié le 2026-12-21). 30 ml/kg/j d'eau totale (NNR 2004, rapporté
 * § 4 p. 26) × 80 % venant des boissons (§ 6.6) ; plancher 1,6 L et plafond 3,2 L de boissons (§ 6.6, plafond choisi
 * par l'app, aucune limite haute à l'EFSA § 6.10) ; bonus d'activité choisi par l'app : sueur 1 L/h (borne basse,
 * § 5.1.2.2) ou 1 ml/kcal de dépense active au-dessus de la moyenne (D-A-CH, p. 27), le plus grand des deux.
 */
object HydrationGoal {
    const val TOTAL_WATER_ML_PER_KG = 30
    const val BEVERAGE_PERCENT = 80
    const val FLOOR_ML = 1600
    const val CEILING_ML = 3200
    const val SWEAT_ML_PER_HOUR = 1000
    const val ML_PER_ACTIVE_KCAL = 1
    val MANUAL_RANGE = 500..5000
    const val STEP = 50

    fun dailyMl(weightKg: Double?, trainingMinutes: Int = 0, extraActiveKcal: Int = 0, manualMl: Int? = null): Int {
        if (manualMl != null) return roundToStep(manualMl).coerceIn(MANUAL_RANGE)
        // Calcul entier (dixièmes de kg) : même résultat qu'iOS au millilitre près. Math.round : demi vers le haut.
        val base = weightKg?.let { Math.round(it * 10).toInt() * TOTAL_WATER_ML_PER_KG * BEVERAGE_PERCENT / 1000 } ?: FLOOR_ML
        val bonus = maxOf(trainingMinutes.coerceAtLeast(0) * SWEAT_ML_PER_HOUR / 60, extraActiveKcal.coerceAtLeast(0) * ML_PER_ACTIVE_KCAL)
        return roundToStep(base + bonus).coerceIn(FLOOR_ML, CEILING_ML)
    }

    /** Arrondi aux 50 ml, demi-pas vers le haut. */
    fun roundToStep(ml: Int) = (ml + STEP / 2) / STEP * STEP
}

/** Plan du jour et rappels pour boire (portage de `HydrationPlan`, FR-3404 à FR-3406), en minutes depuis minuit. */
object HydrationPlan {
    const val QUIET_LAST_MINUTES = 60
    const val MEAL_GAP_MINUTES = 20
    const val SMART_GRACE_MINUTES = 15
    const val MIN_GAP_MINUTES = 15
    const val SNOOZE_MINUTES = 30

    /** Quantité attendue à `minutes` : répartie régulièrement du début de plage à une heure avant la fin. */
    fun expectedMl(minutes: Int, goalMl: Int, window: HydrationWindow): Int {
        val elapsed = (minutes - window.startMinutes).coerceIn(0, window.span)
        return (goalMl * elapsed + window.span / 2) / window.span
    }

    /** Points du plan : chaque heure pleine depuis le début de plage, puis la fin du plan (objectif atteint). */
    fun checkpoints(goalMl: Int, window: HydrationWindow): List<Pair<Int, Int>> {
        val points = mutableListOf<Pair<Int, Int>>()
        var minutes = window.startMinutes + 60
        while (minutes < window.planEndMinutes) {
            points += minutes to expectedMl(minutes, goalMl, window)
            minutes += 60
        }
        points += window.planEndMinutes to goalMl
        return points
    }

    /** Heures des rappels d'un jour. `nowMinutes` null : jour à venir. `snoozedUntil` : « Plus tard » touché. */
    fun reminderMinutes(
        settings: HydrationSettings, goalMl: Int, drunkMl: Int, nowMinutes: Int?, mealMinutes: List<Int> = emptyList(), snoozedUntil: Int? = null,
    ): List<Int> {
        val window = settings.window
        val glass = settings.glassMl.coerceAtLeast(1)
        if (drunkMl >= goalMl) return emptyList()
        // « Plus tard » encore à venir ; un report passé est ignoré.
        val snooze = snoozedUntil?.takeIf { nowMinutes != null && it > nowMinutes }
        val times: MutableList<Int> = when (settings.mode) {
            HydrationReminderMode.SMART -> {
                val notBefore = maxOf(nowMinutes?.plus(SMART_GRACE_MINUTES) ?: window.startMinutes, snooze ?: 0)
                val count = (goalMl - drunkMl) / glass
                (0 until count.coerceAtLeast(0)).map { k ->
                    val need = drunkMl + (k + 1) * glass
                    maxOf(window.startMinutes + (need * window.span + goalMl - 1) / goalMl, notBefore)
                }.toMutableList()
            }
            HydrationReminderMode.INTERVAL -> {
                val step = settings.intervalMinutes.coerceAtLeast(15)
                val notBefore = maxOf((nowMinutes ?: (window.startMinutes - 1)) + 1, snooze ?: 0)
                val list = (window.startMinutes + step..window.planEndMinutes step step).filter { it >= notBefore }.toMutableList()
                if (snooze != null) list.add(0, snooze)
                list
            }
        }
        return spaced(times, mealMinutes, window)
    }

    /** Rappels hors des 20 min autour d'un repas (décalés après lui), avant la dernière heure, espacés de 15 min. */
    internal fun spaced(times: List<Int>, meals: List<Int>, window: HydrationWindow): List<Int> {
        val kept = mutableListOf<Int>()
        val sortedMeals = meals.sorted()
        for (time in times.sorted()) {
            var shifted = time
            var moved = true
            while (moved) {
                moved = false
                for (meal in sortedMeals) if (abs(shifted - meal) < MEAL_GAP_MINUTES) {
                    shifted = meal + MEAL_GAP_MINUTES
                    moved = true
                }
            }
            if (shifted > window.planEndMinutes) continue
            val last = kept.lastOrNull()
            if (last != null && shifted - last < MIN_GAP_MINUTES) continue
            kept += shifted
        }
        return kept
    }
}
