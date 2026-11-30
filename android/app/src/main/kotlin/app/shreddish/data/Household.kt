package app.shreddish.data

import androidx.room.Dao
import androidx.room.Delete
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import app.shreddish.core.ActivityLevel
import app.shreddish.core.Goal
import app.shreddish.core.NutritionCalculator
import app.shreddish.core.ProfileInput
import app.shreddish.core.Sex
import app.shreddish.core.TextNormalizer
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import java.time.LocalDate
import java.time.Period
import java.util.UUID

/** Personne du foyer en plus de l'utilisateur (`HouseholdMember` iOS, spec 017 FR-1704) : mêmes plats, sa portion. */
@Entity(tableName = "household_member")
data class MemberEntity(
    @PrimaryKey val id: String = UUID.randomUUID().toString(),
    val name: String = "",
    val createdAtMillis: Long = System.currentTimeMillis(),
    /** Portion par rapport à celle de l'utilisateur (1 = même assiette), recalculée depuis le profil s'il existe. */
    val portion: Double = 1.0,
    val sexRaw: String? = null,
    val birthEpochDay: Long? = null,
    val heightCm: Double? = null,
    val weightKg: Double? = null,
    val activityRaw: String? = null,
    val goalRaw: String? = null,
    val allergiesJson: String = "[]",
) {
    val allergies: List<String>
        get() = runCatching { storeJson.decodeFromString(ListSerializer(String.serializer()), allergiesJson) }.getOrDefault(emptyList())

    fun withAllergies(list: List<String>) = copy(allergiesJson = storeJson.encodeToString(ListSerializer(String.serializer()), list))

    fun profileInput(today: LocalDate): ProfileInput? {
        val sex = Sex.entries.firstOrNull { it.raw == sexRaw } ?: return null
        val birth = birthEpochDay ?: return null
        return ProfileInput(
            sex, Period.between(LocalDate.ofEpochDay(birth), today).years, heightCm ?: return null, weightKg ?: return null,
            ActivityLevel.of(activityRaw ?: return null) ?: return null, Goal.of(goalRaw ?: return null) ?: return null,
        )
    }

    val hasProfile get() = profileInput(LocalDate.now()) != null

    fun targets(today: LocalDate) = profileInput(today)?.let { runCatching { NutritionCalculator.targets(it) }.getOrNull() }

    /** Portion recalculée depuis le profil : ses kcal ÷ celles de l'utilisateur. */
    fun refreshedPortion(mainKcal: Int, today: LocalDate): MemberEntity {
        val kcal = targets(today)?.targetKcal ?: return this
        if (mainKcal <= 0) return this
        return copy(portion = clamp(kcal.toDouble() / mainKcal))
    }

    companion object {
        val PORTION_RANGE = 0.25..2.5
        fun clamp(value: Double) = value.coerceIn(PORTION_RANGE)
    }
}

/** Foyer : utilisateur + membres (`Household` iOS). */
object Household {
    /** Allergies de l'utilisateur et de tous les membres, sans doublon. */
    fun allergies(user: List<String>, members: List<MemberEntity>): List<String> {
        val seen = HashSet<String>()
        return (user + members.flatMap { it.allergies }).filter { seen.add(TextNormalizer.basic(it)) }
    }

    /** Portions totales (1 = utilisateur seul). */
    fun portions(members: List<MemberEntity>) = 1 + members.sumOf { it.portion }
}

@Dao
interface MemberDao {
    @Query("SELECT * FROM household_member ORDER BY createdAtMillis")
    fun observe(): Flow<List<MemberEntity>>

    @Query("SELECT * FROM household_member ORDER BY createdAtMillis")
    suspend fun all(): List<MemberEntity>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun save(member: MemberEntity)

    @Delete
    suspend fun delete(member: MemberEntity)
}
