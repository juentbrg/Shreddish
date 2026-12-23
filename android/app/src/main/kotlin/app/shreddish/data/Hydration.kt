package app.shreddish.data

import android.content.Context
import androidx.room.Dao
import androidx.room.Entity
import androidx.room.Index
import androidx.room.Insert
import androidx.room.PrimaryKey
import androidx.room.Query
import app.shreddish.core.HydrationGoal
import app.shreddish.core.HydrationSettings
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.json.Json
import java.time.LocalDate
import java.util.UUID

/** Eau bue saisie dans l'app (`WaterEntry` iOS, spec 034). L'eau lue dans Health Connect n'est pas copiée ici. */
@Entity(tableName = "water_entry", indices = [Index("dayKey")])
data class WaterEntryEntity(
    @PrimaryKey val id: String = UUID.randomUUID().toString(),
    /** Jour au format AAAAMMJJ. */
    val dayKey: Int,
    val drankAtMillis: Long,
    val ml: Int,
) {
    /** Identifiant client Health Connect : la saisie n'est jamais écrite deux fois. */
    val clientRecordId get() = SYNC_PREFIX + id

    companion object { const val SYNC_PREFIX = "shreddish-water-" }
}

@Dao
interface WaterDao {
    @Query("SELECT * FROM water_entry ORDER BY drankAtMillis") fun observe(): Flow<List<WaterEntryEntity>>
    @Query("SELECT * FROM water_entry ORDER BY drankAtMillis") suspend fun all(): List<WaterEntryEntity>
    @Query("SELECT * FROM water_entry WHERE dayKey BETWEEN :from AND :to ORDER BY drankAtMillis")
    suspend fun between(from: Int, to: Int): List<WaterEntryEntity>
    @Insert suspend fun insert(entry: WaterEntryEntity)
    @Query("DELETE FROM water_entry WHERE id = :id") suspend fun delete(id: String)
}

/**
 * Réglages de l'hydratation et état propre à l'appareil (portage de `HydrationService` iOS) : réglages, « Plus tard »,
 * eau des autres sources Health Connect lue en dernier (pour les rappels posés app fermée).
 */
class HydrationStore(context: Context) {
    private val store = context.getSharedPreferences("device", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    var settings: HydrationSettings
        get() = store.getString(SETTINGS, null)?.let { runCatching { json.decodeFromString(HydrationSettings.serializer(), it) }.getOrNull() } ?: HydrationSettings()
        set(value) { store.edit().putString(SETTINGS, json.encodeToString(HydrationSettings.serializer(), value)).apply() }

    /** « Plus tard » : aucun rappel pour boire avant (millisecondes), 0 sinon. */
    var snoozedUntilMillis: Long
        get() = store.getLong(SNOOZE, 0L)
        set(value) { store.edit().putLong(SNOOZE, value).apply() }

    /** Eau d'autres sources par jour (AAAAMMJJ → ml), dernière lecture Health Connect. */
    var otherWater: Map<Int, Int>
        get() = store.getString(OTHER, null)?.let { text ->
            text.split(",").mapNotNull { part -> part.split("=").takeIf { it.size == 2 }?.let { (k, v) -> k.toIntOrNull()?.let { key -> v.toIntOrNull()?.let { key to it } } } }.toMap()
        } ?: emptyMap()
        set(value) { store.edit().putString(OTHER, value.entries.joinToString(",") { "${it.key}=${it.value}" }).apply() }

    /** « Plus tard » : 30 min sans rappel pour boire. */
    fun snooze() { snoozedUntilMillis = System.currentTimeMillis() + app.shreddish.core.HydrationPlan.SNOOZE_MINUTES * 60_000L }

    fun clear() = store.edit().remove(SETTINGS).remove(SNOOZE).remove(OTHER).apply()

    companion object {
        private const val SETTINGS = "hydrationSettings"
        private const val SNOOZE = "hydrationSnoozedUntil"
        private const val OTHER = "hydrationOtherWater"

        /** Objectif du jour (FR-3402) : poids le plus récent, charge d'entraînement de la semaine répartie sur 7 jours. */
        suspend fun goalMl(database: ShreddishDatabase, settings: HydrationSettings, manual: Boolean = true): Int {
            val profile = database.profiles().read()
            val latest = database.profiles().allWeights().maxByOrNull { it.dayKey }
            val training = profile?.training?.let { it.sessionsPerWeek * it.minutesPerSession / 7 } ?: 0
            return HydrationGoal.dailyMl(latest?.weightKg ?: profile?.weightKg, training, 0, if (manual) settings.manualGoalMl else null)
        }

        /** Bu par jour : saisies de l'app et eau des autres sources (comptée une fois). */
        fun totals(entries: List<WaterEntryEntity>, other: Map<Int, Int>): Map<Int, Int> {
            val totals = entries.groupBy { it.dayKey }.mapValues { (_, list) -> list.sumOf { it.ml } }.toMutableMap()
            for ((day, ml) in other) totals[day] = (totals[day] ?: 0) + ml
            return totals
        }

        fun todayKey(today: LocalDate = LocalDate.now()) = today.key

        /** Eau bue (carte, « J'ai bu ») : enregistrée, « Plus tard » levé, écrite dans Health Connect s'il est actif. null : un verre. */
        suspend fun addWater(context: Context, database: ShreddishDatabase, ml: Int?): WaterEntryEntity? {
            val store = HydrationStore(context)
            val settings = store.settings
            val amount = ml ?: settings.glassMl
            if (amount <= 0) return null
            val entry = WaterEntryEntity(dayKey = LocalDate.now().key, drankAtMillis = System.currentTimeMillis(), ml = amount)
            database.water().insert(entry)
            store.snoozedUntilMillis = 0
            if (settings.enabled && settings.healthConnect) app.shreddish.health.HealthConnectWater(context).write(listOf(entry))
            return entry
        }
    }
}
