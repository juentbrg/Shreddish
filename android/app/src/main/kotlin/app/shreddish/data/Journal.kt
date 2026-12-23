package app.shreddish.data

import androidx.room.Dao
import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Index
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import app.shreddish.core.AllergenFamily
import app.shreddish.core.Allergens
import app.shreddish.core.MacroTotals
import app.shreddish.core.TextNormalizer
import app.shreddish.core.roundedSwift
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import java.util.UUID

/** Extra du journal : ce qui n'était pas prévu (`ExtraEntry` iOS, FR-018). */
@Entity(
    tableName = "extra_entry",
    foreignKeys = [ForeignKey(entity = DayEntity::class, parentColumns = ["id"], childColumns = ["dayId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("dayId")],
)
data class ExtraEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val dayId: Long,
    val name: String,
    val quantityLabel: String? = null,
    val kcal: Double,
    val proteinG: Double,
    val carbsG: Double,
    val fatG: Double,
    val loggedAtMillis: Long,
) {
    val macros get() = MacroTotals(kcal, proteinG, carbsG, fatG)
}

/**
 * Écart noté un jour sans planning (2026-12-23, FR-018e). Vu par l'app comme un `ExtraEntity` aux identifiants négatifs
 * (`dayId` = −AAAAMMJJ, `id` = −id) : mêmes écrans et mêmes routes qu'un jour de planning.
 */
@Entity(tableName = "free_extra", indices = [Index("dayKey")])
data class FreeExtraEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val dayKey: Int,
    val name: String,
    val quantityLabel: String? = null,
    val kcal: Double,
    val proteinG: Double,
    val carbsG: Double,
    val fatG: Double,
    val loggedAtMillis: Long,
) {
    val asExtra get() = ExtraEntity(-id, freeDayId(dayKey), name, quantityLabel, kcal, proteinG, carbsG, fatG, loggedAtMillis)

    companion object {
        fun freeDayId(dayKey: Int) = -dayKey.toLong()
        fun of(extra: ExtraEntity) = FreeExtraEntity(
            dayKey = (-extra.dayId).toInt(), name = extra.name, quantityLabel = extra.quantityLabel, kcal = extra.kcal,
            proteinG = extra.proteinG, carbsG = extra.carbsG, fatG = extra.fatG, loggedAtMillis = extra.loggedAtMillis,
        )
    }
}

/** Aliment rapide : favori ou récent du journal (`QuickFood` iOS, spec 017 FR-1716). Valeurs pour 100 g. */
@Entity(tableName = "quick_food")
data class QuickFoodEntity(
    @PrimaryKey val id: String = UUID.randomUUID().toString(),
    val name: String,
    val kcalPer100: Double,
    val proteinPer100: Double,
    val carbsPer100: Double,
    val fatPer100: Double,
    val lastGrams: Double = 100.0,
    val barcode: String? = null,
    val foodCode: Int? = null,
    val isFavorite: Boolean = false,
    val lastUsedAtMillis: Long,
    val useCount: Int = 0,
    /** Produit emballé (version 2 de la base) : allergènes et traces déclarés, identifiants en JSON ; null : aucun. */
    val allergenIdsJson: String? = null,
    val traceIdsJson: String? = null,
) {
    val per100g get() = MacroTotals(kcalPer100, proteinPer100, carbsPer100, fatPer100)
    fun macros(grams: Double) = per100g * (grams / 100)
    val allergens get() = families(allergenIdsJson)
    val traces get() = families(traceIdsJson)

    /** Allergènes et traces gardés avec l'aliment (code-barres connu, favoris, récents). */
    fun withAllergens(allergens: Set<AllergenFamily>, traces: Set<AllergenFamily>) = copy(allergenIdsJson = ids(allergens), traceIdsJson = ids(traces))

    private companion object {
        fun ids(families: Set<AllergenFamily>) = families.map { it.id }.sorted().takeIf { it.isNotEmpty() }
            ?.let { storeJson.encodeToString(ListSerializer(String.serializer()), it) }

        fun families(json: String?): Set<AllergenFamily> = json?.let {
            runCatching { storeJson.decodeFromString(ListSerializer(String.serializer()), it) }.getOrNull()
        }.orEmpty().mapNotNull { id -> Allergens.all.firstOrNull { it.id == id } }.toSet()
    }
}

@Dao
interface JournalDao {
    @Query("SELECT * FROM extra_entry ORDER BY loggedAtMillis")
    fun observeExtras(): Flow<List<ExtraEntity>>

    @Query("SELECT * FROM extra_entry WHERE dayId = :dayId ORDER BY loggedAtMillis")
    suspend fun extras(dayId: Long): List<ExtraEntity>

    @Insert suspend fun insert(extra: ExtraEntity): Long
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun update(extra: ExtraEntity)
    @Query("DELETE FROM extra_entry WHERE id = :id") suspend fun deleteExtra(id: Long)

    @Query("SELECT * FROM free_extra ORDER BY loggedAtMillis") fun observeFreeExtras(): Flow<List<FreeExtraEntity>>
    @Query("SELECT * FROM free_extra ORDER BY loggedAtMillis") suspend fun freeExtras(): List<FreeExtraEntity>
    @Insert suspend fun insertFree(extra: FreeExtraEntity): Long
    @Query("DELETE FROM free_extra WHERE id = :id") suspend fun deleteFree(id: Long)

    /** Écart ajouté : jour de planning, ou jour libre (`dayId` négatif). */
    suspend fun log(extra: ExtraEntity) { if (extra.dayId < 0) insertFree(FreeExtraEntity.of(extra)) else insert(extra) }
    /** Écart supprimé : jour de planning, ou jour libre (`id` négatif). */
    suspend fun remove(id: Long) { if (id < 0) deleteFree(-id) else deleteExtra(id) }

    @Query("SELECT * FROM quick_food") suspend fun quickFoods(): List<QuickFoodEntity>
    @Query("SELECT * FROM extra_entry ORDER BY loggedAtMillis") suspend fun allExtras(): List<ExtraEntity>
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun save(food: QuickFoodEntity)
}

/** Journal rapide (`QuickLog` iOS) : un aliment pesé devient un extra du jour et un récent. */
object QuickLog {
    suspend fun log(
        dao: JournalDao, name: String, per100g: MacroTotals, grams: Double, barcode: String?, foodCode: Int?, dayId: Long, favorite: Boolean,
        nowMillis: Long = System.currentTimeMillis(), allergens: Set<AllergenFamily> = emptySet(), traces: Set<AllergenFamily> = emptySet(),
    ) {
        val existing = find(dao, name, barcode, foodCode)
        var food = (existing ?: QuickFoodEntity(
            name = name, kcalPer100 = per100g.kcal, proteinPer100 = per100g.proteinG, carbsPer100 = per100g.carbsG,
            fatPer100 = per100g.fatG, barcode = barcode, foodCode = foodCode, lastUsedAtMillis = nowMillis,
        )).let { it.copy(lastGrams = grams, lastUsedAtMillis = nowMillis, useCount = it.useCount + 1, isFavorite = favorite) }
        // Allergènes lus sur l'emballage : gardés avec l'aliment (comme `QuickLog.log` iOS).
        if (allergens.isNotEmpty() || traces.isNotEmpty()) food = food.withAllergens(allergens, traces)
        dao.save(food)
        val m = food.macros(grams)
        dao.log(
            ExtraEntity(
                dayId = dayId, name = name, quantityLabel = "${Math.round(grams)} g", kcal = m.kcal.roundedSwift(), proteinG = m.proteinG.roundedSwift(),
                carbsG = m.carbsG.roundedSwift(), fatG = m.fatG.roundedSwift(), loggedAtMillis = nowMillis,
            ),
        )
    }

    suspend fun find(dao: JournalDao, name: String, barcode: String?, foodCode: Int?): QuickFoodEntity? {
        val foods = dao.quickFoods()
        if (barcode != null) foods.firstOrNull { it.barcode == barcode }?.let { return it }
        if (foodCode != null) foods.firstOrNull { it.foodCode == foodCode }?.let { return it }
        val key = TextNormalizer.singular(name)
        return foods.firstOrNull { TextNormalizer.singular(it.name) == key }
    }

    /** Favoris d'abord, puis les plus récents. */
    suspend fun suggestions(dao: JournalDao, limit: Int = 12) =
        dao.quickFoods().sortedWith(compareByDescending<QuickFoodEntity> { it.isFavorite }.thenByDescending { it.lastUsedAtMillis }).take(limit)
}
