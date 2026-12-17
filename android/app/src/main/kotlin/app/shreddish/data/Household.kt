package app.shreddish.data

import androidx.room.Index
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
        val age = Period.between(LocalDate.ofEpochDay(birth), today).years
        val raw = activityRaw ?: return null
        val goal = Goal.of(goalRaw ?: return null) ?: return null
        // Échelle de l'onboarding (activité hors sport, entraînement) ; ancien niveau unique lu tel quel.
        app.shreddish.core.MemberActivity.of(raw)?.let {
            return ProfileInput(sex, age, heightCm ?: return null, weightKg ?: return null, ActivityLevel.MODERATE, goal, dailyActivity = it.daily, training = it.training)
        }
        return ProfileInput(sex, age, heightCm ?: return null, weightKg ?: return null, ActivityLevel.of(raw) ?: return null, goal)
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

/** Journal d'un membre du foyer (spec 017, FR-1704) : repas du planning mangé à sa portion, ou écart libre. */
@Entity(tableName = "member_intake", indices = [Index("memberId")])
data class MemberIntakeEntity(
    @PrimaryKey val id: String = UUID.randomUUID().toString(),
    val memberId: String,
    val dayKey: Int,
    val name: String,
    val kcal: Double,
    val proteinG: Double,
    val carbsG: Double,
    val fatG: Double,
    val loggedAtMillis: Long,
    /** Repas du planning (rang dans la journée) ; null pour un écart libre. */
    val mealOrder: Int? = null,
) {
    val macros get() = app.shreddish.core.MacroTotals(kcal, proteinG, carbsG, fatG)

    companion object {
        /** Repas du planning mangé par le membre : macros de l'assiette de l'utilisateur × sa portion × part mangée. */
        fun meal(meal: app.shreddish.core.MealDTO, order: Int, member: MemberEntity, dayKey: Int, fraction: Double, at: Long): MemberIntakeEntity {
            val factor = member.portion * fraction.coerceIn(0.0, 1.0)
            return MemberIntakeEntity(memberId = member.id, dayKey = dayKey, name = meal.name, kcal = meal.kcal * factor, proteinG = meal.proteinG * factor,
                carbsG = meal.carbsG * factor, fatG = meal.fatG * factor, loggedAtMillis = at, mealOrder = order)
        }
    }
}

/** Pesée d'un membre du foyer (une par jour). */
@Entity(tableName = "member_weight", indices = [Index("memberId")])
data class MemberWeightEntity(
    @PrimaryKey val id: String = UUID.randomUUID().toString(),
    val memberId: String,
    val dayKey: Int,
    val weightKg: Double,
    val recordedAtMillis: Long,
)

@Dao
interface MemberDao {
    @Query("SELECT * FROM member_intake ORDER BY loggedAtMillis") fun observeIntakes(): Flow<List<MemberIntakeEntity>>
    @Query("SELECT * FROM member_intake ORDER BY loggedAtMillis") suspend fun allIntakes(): List<MemberIntakeEntity>
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun saveIntake(entry: MemberIntakeEntity)
    @Query("DELETE FROM member_intake WHERE id = :id") suspend fun deleteIntake(id: String)
    @Query("DELETE FROM member_intake WHERE memberId = :memberId AND dayKey = :dayKey AND mealOrder = :order") suspend fun deleteMealIntake(memberId: String, dayKey: Int, order: Int)
    @Query("DELETE FROM member_intake WHERE memberId = :memberId") suspend fun deleteIntakes(memberId: String)

    @Query("SELECT * FROM member_weight ORDER BY dayKey") fun observeWeights(): Flow<List<MemberWeightEntity>>
    @Query("SELECT * FROM member_weight ORDER BY dayKey") suspend fun allWeights(): List<MemberWeightEntity>
    @Query("SELECT * FROM member_weight WHERE memberId = :memberId ORDER BY dayKey") suspend fun weights(memberId: String): List<MemberWeightEntity>
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun saveWeight(entry: MemberWeightEntity)
    @Query("DELETE FROM member_weight WHERE memberId = :memberId") suspend fun deleteWeights(memberId: String)

    @Query("SELECT * FROM household_member ORDER BY createdAtMillis")
    fun observe(): Flow<List<MemberEntity>>

    @Query("SELECT * FROM household_member ORDER BY createdAtMillis")
    suspend fun all(): List<MemberEntity>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun save(member: MemberEntity)

    @Delete
    suspend fun delete(member: MemberEntity)
}
