package app.shreddish

import android.content.Context
import app.shreddish.core.PriceLevel
import app.shreddish.core.PriceRegion
import app.shreddish.core.ShoppingHabits
import app.shreddish.data.ShoppingStore
import app.shreddish.data.ShreddishDatabase
import app.shreddish.ui.Format
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.util.Locale

/**
 * Niveau de prix de l'appareil (portage de `Prices`, spec 024) : région, devise, facteur recalé sur les tickets de caisse.
 * Lu par `Format.cost` et `Format.money`.
 */
class Prices(context: Context, private val database: ShreddishDatabase) {
    private val store = context.getSharedPreferences("device", Context.MODE_PRIVATE)
    private val _level = MutableStateFlow(PriceLevel.calibrated(region, emptyList(), habits = habitsOf(store)))
    val level: StateFlow<PriceLevel> = _level

    init { Format.level = _level.value }

    val region: PriceRegion get() = PriceRegion.of(Locale.getDefault().country.ifEmpty { null })

    /** Tickets antérieurs ignorés après « Revenir aux prix moyens ». */
    private val calibrationStart get() = store.getLong(CALIBRATION_START, 0L)

    /** Habitudes d'achat (spec 024, FR-2407), réglage de l'appareil. */
    val habits: ShoppingHabits get() = habitsOf(store)
    private val _habitsFlow = MutableStateFlow(habitsOf(store))
    val habitsFlow: StateFlow<ShoppingHabits> = _habitsFlow

    suspend fun setHabits(habits: ShoppingHabits) {
        store.edit().putString(HABITS_STORE, habits.store.raw).putString(HABITS_RANGE, habits.range.raw).apply()
        _habitsFlow.value = habits
        refresh()
    }

    suspend fun refresh() {
        val level = PriceLevel.calibrated(region, ShoppingStore(database).receiptSamples(calibrationStart), habits = habits)
        _level.value = level
        Format.level = level
    }

    /** Niveau sans le ticket du planning comparé. */
    suspend fun level(excluding: String) = PriceLevel.calibrated(region, ShoppingStore(database).receiptSamples(calibrationStart), excluding, habits)

    suspend fun resetCalibration() {
        store.edit().putLong(CALIBRATION_START, System.currentTimeMillis()).apply()
        refresh()
    }

    fun clear() {
        store.edit().remove(CALIBRATION_START).remove(HABITS_STORE).remove(HABITS_RANGE).apply()
        _habitsFlow.value = ShoppingHabits.STANDARD
    }

    /** Bornes du budget hebdo dans la devise locale (20 à 300 € en France). */
    val budgetRange get() = _level.value.localBudget(20.0).._level.value.localBudget(300.0)

    /** Raccourcis de budget dans la devise locale. */
    val budgetPresets get() = listOf(40.0, 50.0, 60.0, 80.0, 100.0).map(_level.value::localBudget)

    /** Budget par défaut converti (55 € en France, 75 CHF en Suisse). */
    val defaultBudget get() = _level.value.localBudget(60.0)

    private companion object {
        const val CALIBRATION_START = "priceCalibrationStart"
        const val HABITS_STORE = "shoppingStore"
        const val HABITS_RANGE = "shoppingRange"
        fun habitsOf(store: android.content.SharedPreferences) = ShoppingHabits.of(store.getString(HABITS_STORE, null), store.getString(HABITS_RANGE, null))
    }
}
