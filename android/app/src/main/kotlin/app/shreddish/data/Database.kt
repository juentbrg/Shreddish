package app.shreddish.data

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Room
import androidx.room.RoomDatabase
import app.shreddish.core.ActivityLevel
import app.shreddish.core.DailyActivity
import app.shreddish.core.Goal
import app.shreddish.core.NutritionCalculator
import app.shreddish.core.NutritionTargets
import app.shreddish.core.ProfileInput
import app.shreddish.core.Sex
import app.shreddish.core.TrainingIntensity
import app.shreddish.core.TrainingLoad
import kotlinx.coroutines.flow.Flow
import java.time.LocalDate
import java.time.Period

/** Profil de l'utilisateur, une seule ligne (forme de `Profile` iOS, SchemaV15). */
@Entity(tableName = "profile")
data class ProfileEntity(
    @PrimaryKey val id: Int = 1,
    val sexRaw: String,
    val birthDateEpochDay: Long,
    val heightCm: Double,
    val weightKg: Double,
    /** Ancien niveau unique (profils d'avant l'activité détaillée). */
    val activityRaw: String = ActivityLevel.MODERATE.raw,
    val goalRaw: String,
    val proteinPerKg: Double? = null,
    val fatPerKg: Double? = null,
    val calorieAdjustment: Double? = null,
    val disclaimerAcceptedAtMillis: Long? = null,
    val dailyActivityRaw: String? = null,
    val trainingSessionsPerWeek: Int? = null,
    val trainingMinutes: Int? = null,
    val trainingIntensityRaw: String? = null,
    val tdeeAdjustmentKcal: Double? = null,
    val lastCalibrationAtMillis: Long? = null,
    val autoCalibrate: Boolean? = null,
) {
    val sex get() = if (sexRaw == "female") Sex.FEMALE else Sex.MALE
    val goal get() = Goal.of(goalRaw) ?: Goal.CUT
    val dailyActivity get() = dailyActivityRaw?.let(DailyActivity::of)
    val training: TrainingLoad?
        get() {
            val sessions = trainingSessionsPerWeek ?: return null
            return TrainingLoad(sessions, trainingMinutes ?: 60, trainingIntensityRaw?.let(TrainingIntensity::of) ?: TrainingIntensity.MODERATE)
        }

    fun age(today: LocalDate): Int = Period.between(LocalDate.ofEpochDay(birthDateEpochDay), today).years

    fun input(today: LocalDate) = ProfileInput(
        sex = sex, age = age(today), heightCm = heightCm, weightKg = weightKg,
        activity = ActivityLevel.of(activityRaw) ?: ActivityLevel.MODERATE, goal = goal,
        proteinPerKg = proteinPerKg, fatPerKg = fatPerKg, calorieAdjustment = calorieAdjustment,
        dailyActivity = dailyActivity, training = training, tdeeAdjustmentKcal = tdeeAdjustmentKcal ?: 0.0,
    )

    /** Cibles du jour ; protéines adaptées au budget sans réglage manuel (spec 027, FR-2717). */
    fun targets(today: LocalDate): NutritionTargets? {
        val input = input(today)
        val adjusted = budgetProteinPerKg(today)?.let { input.copy(proteinPerKg = it) } ?: input
        return runCatching { NutritionCalculator.targets(adjusted) }.getOrNull()
    }

    /** Protéines réduites par le budget (g/kg) ; null : réglage manuel, ou valeur de l'objectif qui tient. */
    fun budgetProteinPerKg(today: LocalDate): Double? =
        app.shreddish.core.BudgetProtein.device?.let { app.shreddish.core.BudgetProtein.perKg(input(today), it) }

    /** Variété retenue (FR-2720) : réglage de l'utilisateur, sinon adaptée au budget ; équilibré sans budget connu. */
    fun variety(today: LocalDate): app.shreddish.core.Variety =
        app.shreddish.core.BudgetProtein.device?.let { app.shreddish.core.BudgetProtein.variety(input(today), it) } ?: app.shreddish.core.Variety.BALANCED

    /** Variété que choisirait le réglage automatique, même avec un choix manuel (avertissement au-dessus). */
    fun adaptedVariety(today: LocalDate): app.shreddish.core.Variety? =
        app.shreddish.core.BudgetProtein.device?.let { app.shreddish.core.BudgetProtein.adaptedVariety(input(today), it) }

    /** Réglage manuel des protéines au-dessus de ce que permet le budget : à signaler. */
    fun manualProteinExceedsBudget(today: LocalDate): Boolean {
        val perKg = proteinPerKg ?: return false
        val budget = app.shreddish.core.BudgetProtein.device ?: return false
        return app.shreddish.core.BudgetProtein.fits(input(today).copy(proteinPerKg = null), perKg, budget) == false
    }
}

/** Pesée, une par jour (`WeightEntry` iOS). */
@Entity(tableName = "weight_entry")
data class WeightEntryEntity(
    /** Jour au format AAAAMMJJ, comme `LocalDay.key` iOS. */
    @PrimaryKey val dayKey: Int,
    val weightKg: Double,
    val recordedAtMillis: Long,
)

@Dao
interface ProfileDao {
    @Query("SELECT * FROM profile WHERE id = 1")
    fun observe(): Flow<ProfileEntity?>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun save(profile: ProfileEntity)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun saveWeight(entry: WeightEntryEntity)

    @Query("SELECT * FROM weight_entry ORDER BY dayKey")
    fun weights(): Flow<List<WeightEntryEntity>>

    @Query("SELECT * FROM weight_entry ORDER BY dayKey")
    suspend fun allWeights(): List<WeightEntryEntity>

    @Query("DELETE FROM weight_entry WHERE dayKey = :dayKey")
    suspend fun deleteWeight(dayKey: Int)

    @Query("SELECT * FROM profile WHERE id = 1")
    suspend fun read(): ProfileEntity?
}

/**
 * Base locale (équivalent de SwiftData). Chaque changement passe par une migration explicite, sur le schéma exporté
 * (`app/schemas`, SC-3004). Version 2 (2026-12-08) : allergènes et traces des aliments rapides.
 */
@Database(
    entities = [ProfileEntity::class, WeightEntryEntity::class, PreferencesEntity::class, PlanEntity::class, DayEntity::class, MealEntity::class, MemberEntity::class, SavedRecipeEntity::class, ExtraEntity::class, QuickFoodEntity::class, ShoppingItemEntity::class, ShoppingValidationEntity::class, ReceiptEntity::class, SmartBuyChoiceEntity::class, MeasurementEntity::class, PhotoEntity::class, MemberIntakeEntity::class, MemberWeightEntity::class],
    version = 2,
    exportSchema = true,
)
abstract class ShreddishDatabase : RoomDatabase() {
    abstract fun profiles(): ProfileDao
    abstract fun preferences(): PreferencesDao
    abstract fun plans(): PlanDao
    abstract fun members(): MemberDao
    abstract fun recipes(): SavedRecipeDao
    abstract fun journal(): JournalDao
    abstract fun shopping(): ShoppingDao
    abstract fun progress(): ProgressDao

    companion object {
        fun open(context: Context, inMemory: Boolean = false): ShreddishDatabase =
            if (inMemory) Room.inMemoryDatabaseBuilder(context, ShreddishDatabase::class.java).build()
            else Room.databaseBuilder(context, ShreddishDatabase::class.java, "shreddish.db").addMigrations(MIGRATION_1_2).build()

        /** Version 2 : allergènes et traces des aliments rapides (colonnes facultatives, rien de transformé). */
        val MIGRATION_1_2 = object : androidx.room.migration.Migration(1, 2) {
            override fun migrate(db: androidx.sqlite.db.SupportSQLiteDatabase) {
                db.execSQL("ALTER TABLE quick_food ADD COLUMN allergenIdsJson TEXT")
                db.execSQL("ALTER TABLE quick_food ADD COLUMN traceIdsJson TEXT")
            }
        }
    }
}

/** Jour local → clé AAAAMMJJ. */
val LocalDate.key get() = year * 10_000 + monthValue * 100 + dayOfMonth
