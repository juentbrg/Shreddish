package app.shreddish.data

import android.content.Context
import androidx.room.Dao
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import app.shreddish.core.BudgetBasis
import app.shreddish.core.DaySlot
import app.shreddish.core.Diets
import app.shreddish.core.EatingWindow
import app.shreddish.core.GenerationSettings
import app.shreddish.core.IngredientAvailability
import app.shreddish.core.OwnedSupplement
import app.shreddish.core.SupplementInfo
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import app.shreddish.core.TextNormalizer

/**
 * Préférences de génération, une seule ligne (forme de `Preferences` iOS ; structure de la journée et base du budget,
 * gardées dans les réglages de l'appareil sur iOS, sont ici des colonnes). Listes en JSON.
 */
@Entity(tableName = "preferences")
data class PreferencesEntity(
    @PrimaryKey val id: Int = 1,
    val mealsPerDay: Int = 4,
    val maxPrepMinutes: Int = 20,
    val weeklyBudget: Double = 56.0,
    val tolerance: Double = 0.10,
    val excludedFoodsJson: String = "[]",
    val likedFoodsJson: String = "[]",
    val equipmentJson: String = "[]",
    val batchCooking: Boolean = false,
    val allergiesJson: String = "[]",
    val availabilityRaw: String = "everywhere",
    /** Noms des compléments possédés. */
    val supplementsJson: String = "[]",
    /** Détail des compléments, par nom normalisé. */
    val supplementInfoJson: String = "{}",
    val trainingTimeMinutes: Int? = null,
    val eatingWindowStartMinutes: Int? = null,
    val eatingWindowEndMinutes: Int? = null,
    val dietsJson: String = "[]",
    val dayStructureJson: String? = null,
    val budgetBasisRaw: String = "checkout",
) {
    private fun list(json: String) = runCatching { storeJson.decodeFromString(ListSerializer(String.serializer()), json) }.getOrDefault(emptyList())

    val excludedFoods get() = list(excludedFoodsJson)
    val likedFoods get() = list(likedFoodsJson)
    val equipment get() = list(equipmentJson)
    val allergies get() = list(allergiesJson)
    val supplements get() = list(supplementsJson)

    private val supplementInfo: Map<String, SupplementInfo>
        get() = runCatching { storeJson.decodeFromString(MapSerializer(String.serializer(), SupplementInfo.serializer()), supplementInfoJson) }
            .getOrDefault(emptyMap())

    val dayStructure: List<DaySlot>?
        get() = dayStructureJson?.let { runCatching { storeJson.decodeFromString(ListSerializer(DaySlot.serializer()), it) }.getOrNull() }

    /** Réglages tels qu'utilisés par la génération ; `householdAllergies` : allergies des membres en plus. */
    fun settings(householdAllergies: List<String> = emptyList()): GenerationSettings {
        val info = supplementInfo
        val seen = HashSet<String>()
        return GenerationSettings(
            mealsPerDay = mealsPerDay, maxPrepMinutes = maxPrepMinutes, weeklyBudget = weeklyBudget, tolerance = tolerance,
            excludedFoods = excludedFoods, likedFoods = likedFoods, equipment = equipment, batchCooking = batchCooking,
            allergies = (allergies + householdAllergies).filter { seen.add(TextNormalizer.basic(it)) },
            availability = IngredientAvailability.entries.firstOrNull { it.name.lowercase() == availabilityRaw } ?: IngredientAvailability.EVERYWHERE,
            supplements = supplements.map { OwnedSupplement.of(it, info[TextNormalizer.singular(it)] ?: SupplementInfo()) },
            trainingTimeMinutes = trainingTimeMinutes,
            eatingWindow = if (eatingWindowStartMinutes != null && eatingWindowEndMinutes != null) EatingWindow(eatingWindowStartMinutes, eatingWindowEndMinutes) else null,
            diets = list(dietsJson).mapNotNull(Diets::of),
            dayStructure = dayStructure,
            budgetBasis = BudgetBasis.of(budgetBasisRaw),
        )
    }
}

@Dao
interface PreferencesDao {
    @Query("SELECT * FROM preferences WHERE id = 1")
    fun observe(): Flow<PreferencesEntity?>

    @Query("SELECT * FROM preferences WHERE id = 1")
    suspend fun read(): PreferencesEntity?

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun save(preferences: PreferencesEntity)
}

/** Accord pour l'envoi de données à OpenAI (spec 017, `AIConsent` iOS) : réglage de l'appareil. */
class AIConsent(context: Context) {
    private val store = context.getSharedPreferences("device", Context.MODE_PRIVATE)

    val isGranted get() = store.contains(KEY)
    fun grant(atMillis: Long = System.currentTimeMillis()) = store.edit().putLong(KEY, atMillis).apply()
    fun revoke() = store.edit().remove(KEY).apply()

    private companion object { const val KEY = "aiConsentAt" }
}
