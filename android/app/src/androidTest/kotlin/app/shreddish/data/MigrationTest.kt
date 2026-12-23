package app.shreddish.data

import androidx.room.Room
import androidx.room.testing.MigrationTestHelper
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** Migrations Room sur les schémas exportés (SC-3004) : aucune donnée perdue. */
@RunWith(AndroidJUnit4::class)
class MigrationTest {
    private val name = "migration-test.db"

    @get:Rule
    val helper = MigrationTestHelper(InstrumentationRegistry.getInstrumentation(), ShreddishDatabase::class.java)

    @Test
    fun version1QuickFoodsKeepTheirDataInVersion2() {
        helper.createDatabase(name, 1).apply {
            execSQL(
                "INSERT INTO quick_food (id, name, kcalPer100, proteinPer100, carbsPer100, fatPer100, lastGrams, barcode, foodCode, isFavorite, " +
                    "lastUsedAtMillis, useCount) VALUES ('a', 'Barre protéinée', 380, 30, 35, 12, 45, '3017620422003', NULL, 1, 0, 2)",
            )
            close()
        }
        helper.runMigrationsAndValidate(name, 2, true, ShreddishDatabase.MIGRATION_1_2).close()
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        // Base ouverte à la version courante : toutes les migrations.
        val database = Room.databaseBuilder(context, ShreddishDatabase::class.java, name)
            .addMigrations(*ShreddishDatabase.MIGRATIONS).build()
        val food = runBlocking { database.journal().quickFoods().single() }
        database.close()
        assertEquals("Barre protéinée", food.name)
        assertEquals(45.0, food.lastGrams, 0.0)
        assertTrue(food.isFavorite && food.allergens.isEmpty() && food.traces.isEmpty())
    }

    @Test
    fun version2StoreOpensInVersion3WithWaterTable() {
        helper.createDatabase(name, 2).apply {
            execSQL("INSERT INTO weight_entry (dayKey, weightKg, recordedAtMillis) VALUES (20261221, 80.5, 0)")
            close()
        }
        helper.runMigrationsAndValidate(name, 3, true, ShreddishDatabase.MIGRATION_1_2, ShreddishDatabase.MIGRATION_2_3).close()
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val database = Room.databaseBuilder(context, ShreddishDatabase::class.java, name)
            .addMigrations(*ShreddishDatabase.MIGRATIONS).build()
        val weights = runBlocking { database.profiles().allWeights() }
        runBlocking { database.water().insert(WaterEntryEntity(dayKey = 20261221, drankAtMillis = 0, ml = 250)) }
        val water = runBlocking { database.water().all() }
        database.close()
        assertEquals(80.5, weights.single().weightKg, 0.0)
        assertEquals(250, water.single().ml)
    }

    @Test
    fun version3StoreOpensInVersion4WithFreeExtras() {
        helper.createDatabase(name, 3).apply {
            execSQL("INSERT INTO water_entry (id, dayKey, drankAtMillis, ml) VALUES ('w', 20261223, 0, 250)")
            close()
        }
        helper.runMigrationsAndValidate(name, 4, true, *ShreddishDatabase.MIGRATIONS).close()
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val database = Room.databaseBuilder(context, ShreddishDatabase::class.java, name).addMigrations(*ShreddishDatabase.MIGRATIONS).build()
        val water = runBlocking { database.water().all() }
        val free = runBlocking {
            database.journal().log(ExtraEntity(dayId = FreeExtraEntity.freeDayId(20261223), name = "Pomme", kcal = 80.0, proteinG = 0.0, carbsG = 20.0, fatG = 0.0, loggedAtMillis = 0))
            database.journal().freeExtras()
        }
        database.close()
        assertEquals(250, water.single().ml)
        assertEquals(20261223, free.single().dayKey)
    }
}
