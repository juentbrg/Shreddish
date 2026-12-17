package app.shreddish.data

import android.content.Context
import androidx.room.Dao
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import app.shreddish.core.DaySlot
import app.shreddish.core.DayStructure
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
    /** Budget de la semaine pour une portion (2026-12-15) ; valeur des anciennes versions lue telle quelle, par portion. */
    val weeklyBudget: Double = 60.0,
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
    /** Ancien réglage « Le budget couvre » (spec 027), retiré : colonne gardée pour le schéma Room, plus lue. */
    val budgetBasisRaw: String = "checkout",
) {
    fun withList(field: ListField, values: List<String>): PreferencesEntity {
        val json = storeJson.encodeToString(ListSerializer(String.serializer()), values)
        return when (field) {
            ListField.EXCLUDED -> copy(excludedFoodsJson = json)
            ListField.LIKED -> copy(likedFoodsJson = json)
            ListField.EQUIPMENT -> copy(equipmentJson = json)
            ListField.ALLERGIES -> copy(allergiesJson = json)
            ListField.SUPPLEMENTS -> copy(supplementsJson = json)
            ListField.DIETS -> copy(dietsJson = json)
        }
    }

    enum class ListField { EXCLUDED, LIKED, EQUIPMENT, ALLERGIES, SUPPLEMENTS, DIETS }

    val dietIds get() = list(dietsJson)

    fun supplementInfo(name: String) = supplementInfoMap[TextNormalizer.singular(name)] ?: SupplementInfo()

    fun withSupplementInfo(name: String, info: SupplementInfo): PreferencesEntity {
        val map = supplementInfoMap.toMutableMap()
        if (info == SupplementInfo()) map.remove(TextNormalizer.singular(name)) else map[TextNormalizer.singular(name)] = info
        return copy(supplementInfoJson = storeJson.encodeToString(MapSerializer(String.serializer(), SupplementInfo.serializer()), map))
    }

    /** Enregistrée dans l'ordre donné (édition en cours : lignes qui ne bougent pas), lue triée (`dayStructure`). */
    fun withDayStructure(slots: List<DaySlot>?) = copy(
        dayStructureJson = slots?.takeIf { it.isNotEmpty() }?.let { storeJson.encodeToString(ListSerializer(DaySlot.serializer()), it) },
        mealsPerDay = slots?.takeIf { it.isNotEmpty() }?.size ?: mealsPerDay,
    )

    val eatingWindow get() = if (eatingWindowStartMinutes != null && eatingWindowEndMinutes != null) EatingWindow(eatingWindowStartMinutes, eatingWindowEndMinutes) else null

    fun withEatingWindow(window: EatingWindow?) = copy(eatingWindowStartMinutes = window?.startMinutes, eatingWindowEndMinutes = window?.endMinutes)

    val availability get() = IngredientAvailability.entries.firstOrNull { it.name.lowercase() == availabilityRaw } ?: IngredientAvailability.EVERYWHERE

    /** Plafond hebdo d'une portion : budget saisi × (1 + tolérance), montré dans le réglage (2026-12-15). */
    val budgetCeilingPerPortion get() = weeklyBudget * (1 + tolerance)

    private fun list(json: String) = runCatching { storeJson.decodeFromString(ListSerializer(String.serializer()), json) }.getOrDefault(emptyList())

    val excludedFoods get() = list(excludedFoodsJson)
    val likedFoods get() = list(likedFoodsJson)
    val equipment get() = list(equipmentJson)
    val allergies get() = list(allergiesJson)
    val supplements get() = list(supplementsJson)

    private val supplementInfoMap: Map<String, SupplementInfo>
        get() = runCatching { storeJson.decodeFromString(MapSerializer(String.serializer(), SupplementInfo.serializer()), supplementInfoJson) }
            .getOrDefault(emptyMap())

    /** Structure choisie (spec 026), triée par heure comme `DayStructure.stored` iOS ; null : automatique. */
    val dayStructure: List<DaySlot>?
        get() = editedDayStructure?.takeIf { it.isNotEmpty() }?.let(DayStructure::sorted)

    /** Structure dans l'ordre d'édition (lignes stables à l'écran), comme enregistrée par `withDayStructure`. */
    val editedDayStructure: List<DaySlot>?
        get() = dayStructureJson?.let { runCatching { storeJson.decodeFromString(ListSerializer(DaySlot.serializer()), it) }.getOrNull() }

    /** Réglages tels qu'utilisés par la génération ; `householdAllergies` : allergies des membres en plus. */
    fun settings(householdAllergies: List<String> = emptyList()): GenerationSettings {
        val info = supplementInfoMap
        val seen = HashSet<String>()
        return GenerationSettings(
            mealsPerDay = mealsPerDay, maxPrepMinutes = maxPrepMinutes, weeklyBudget = weeklyBudget, tolerance = tolerance,
            excludedFoods = excludedFoods, likedFoods = likedFoods, equipment = equipment, batchCooking = batchCooking,
            allergies = (allergies + householdAllergies).filter { seen.add(TextNormalizer.basic(it)) },
            availability = availability,
            supplements = supplements.map { OwnedSupplement.of(it, info[TextNormalizer.singular(it)] ?: SupplementInfo()) },
            trainingTimeMinutes = trainingTimeMinutes,
            eatingWindow = eatingWindow,
            diets = list(dietsJson).mapNotNull(Diets::of),
            dayStructure = dayStructure,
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

/** Réglages de l'appareil hors base : apparence (`AppAppearance` iOS). */
class DeviceSettings(context: Context) {
    private val store = context.getSharedPreferences("device", Context.MODE_PRIVATE)

    enum class Appearance { SYSTEM, LIGHT, DARK }

    var appearance: Appearance
        get() = Appearance.entries.firstOrNull { it.name == store.getString("appearance", null) } ?: Appearance.SYSTEM
        set(value) = store.edit().putString("appearance", value.name).apply()

    /** Façon de manger (spec 027, FR-2719), réglage de l'appareil comme sur iOS ; null : automatique (FR-2720). */
    var variety: app.shreddish.core.Variety?
        get() = app.shreddish.core.Variety.choice(store.getString("variety", null))
        set(value) = store.edit().putString("variety", value?.raw ?: app.shreddish.core.Variety.AUTO_RAW).apply()

    fun clear() = store.edit().clear().apply()
}
