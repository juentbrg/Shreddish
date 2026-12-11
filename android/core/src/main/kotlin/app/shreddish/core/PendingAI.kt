package app.shreddish.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/**
 * Action IA interrompue faute de réseau (spec 017, FR-1702), décrite pour être rejouée même après la fermeture de
 * l'app (portage de `PendingAIQueue.swift`). Rejouée avec les préférences du moment ; abandonnée si son planning,
 * son jour ou son repas n'existe plus.
 */
@Serializable
sealed class PendingAIAction {
    @Serializable @SerialName("generateWeek")
    data class GenerateWeek(val startDayKey: Int, val dayCount: Int, val pantry: List<IngredientDTO>, val recipeNames: List<String>) : PendingAIAction()

    @Serializable @SerialName("regenerateDay")
    data class RegenerateDay(val planId: String, val dayKey: Int, val pantry: List<IngredientDTO>) : PendingAIAction()

    /** Repas visé par son rang et son nom : remplacé entre-temps, il n'est plus le même. */
    @Serializable @SerialName("replaceMeal")
    data class ReplaceMeal(val planId: String, val dayKey: Int, val order: Int, val name: String, val cravings: List<String> = emptyList()) : PendingAIAction()

    @Serializable @SerialName("reduceCost")
    data class ReduceCost(val planId: String) : PendingAIAction()

    /** Deux demandes sur la même cible : la plus récente remplace l'autre. */
    val target: String
        get() = when (this) {
            is GenerateWeek -> "week-$startDayKey"
            is RegenerateDay -> "day-$planId-$dayKey"
            is ReplaceMeal -> "meal-$planId-$dayKey-$order"
            is ReduceCost -> "cost-$planId"
        }

    /** Planning visé (avertissement et « Réduire le coût » rattachés à lui) ; null pour une semaine pas encore créée. */
    val targetPlanId: String?
        get() = when (this) {
            is GenerateWeek -> null
            is RegenerateDay -> planId
            is ReplaceMeal -> planId
            is ReduceCost -> planId
        }

    companion object {
        /**
         * Semaine rejouée (`replayPeriod` iOS) : d'aujourd'hui (au plus tôt) à la fin demandée à l'origine, jamais au-delà
         * (un jour planifié après elle serait écrasé) ; null si la période est passée.
         */
        fun replayPeriod(start: LocalDate, dayCount: Int, today: LocalDate): Pair<LocalDate, Int>? {
            val end = start.plusDays(dayCount.coerceIn(1, 7) - 1L)
            val from = maxOf(start, today)
            if (from.isAfter(end)) return null
            return from to (ChronoUnit.DAYS.between(from, end).toInt() + 1)
        }
    }
}

/** Demande en attente : action et message affiché pendant son exécution. */
@Serializable
data class PendingAIRequest(val action: PendingAIAction, val message: String, val queuedAtMillis: Long)

/** Lecture et écriture d'une chaîne gardée sur l'appareil (réglages). */
interface PendingStorage {
    fun read(): String?
    fun write(value: String?)
}

/** File des actions en attente, gardée sur l'appareil, dans l'ordre de demande. */
class PendingAIQueue(private val storage: PendingStorage) {
    private val serializer = ListSerializer(PendingAIRequest.serializer())

    val requests: List<PendingAIRequest>
        get() = storage.read()?.let { runCatching { json.decodeFromString(serializer, it) }.getOrNull() } ?: emptyList()

    val isEmpty get() = requests.isEmpty()

    /** Ajoute une demande ; celle qui visait la même cible est retirée. */
    fun enqueue(request: PendingAIRequest) = save(requests.filter { it.action.target != request.action.target } + request)

    /** Demandes encore valables (moins de 3 jours), dans l'ordre ; les trop anciennes sont retirées. */
    fun pruned(nowMillis: Long): List<PendingAIRequest> = requests.filter { nowMillis - it.queuedAtMillis < MAX_AGE_MILLIS }.also(::save)

    /** Retire une demande exécutée (ou abandonnée) : jamais avant, pour survivre à une fermeture en cours de route. */
    fun remove(request: PendingAIRequest) = save(requests.filter { it != request })

    fun removeAll() = save(emptyList())

    private fun save(list: List<PendingAIRequest>) = storage.write(if (list.isEmpty()) null else json.encodeToString(serializer, list))

    companion object {
        /** Demande trop ancienne : plus pertinente (planning d'une semaine passée), abandonnée. */
        const val MAX_AGE_MILLIS = 3L * 24 * 3600 * 1000
        private val json = Json { ignoreUnknownKeys = true; classDiscriminator = "kind" }
    }
}
