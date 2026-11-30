package app.shreddish

import android.content.Context
import app.shreddish.core.PriceLevel
import app.shreddish.core.PriceRegion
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
    private val _level = MutableStateFlow(PriceLevel.calibrated(region, emptyList()))
    val level: StateFlow<PriceLevel> = _level

    init { Format.level = _level.value }

    val region: PriceRegion get() = PriceRegion.of(Locale.getDefault().country.ifEmpty { null })

    /** Tickets antérieurs ignorés après « Revenir aux prix moyens ». */
    private val calibrationStart get() = store.getLong(CALIBRATION_START, 0L)

    suspend fun refresh() {
        val level = PriceLevel.calibrated(region, ShoppingStore(database).receiptSamples(calibrationStart))
        _level.value = level
        Format.level = level
    }

    /** Niveau sans le ticket du planning comparé. */
    suspend fun level(excluding: String) = PriceLevel.calibrated(region, ShoppingStore(database).receiptSamples(calibrationStart), excluding)

    suspend fun resetCalibration() {
        store.edit().putLong(CALIBRATION_START, System.currentTimeMillis()).apply()
        refresh()
    }

    fun clear() = store.edit().remove(CALIBRATION_START).apply()

    /** Bornes du budget hebdo dans la devise locale (20 à 300 € en France). */
    val budgetRange get() = _level.value.localBudget(20.0).._level.value.localBudget(300.0)

    /** Raccourcis de budget dans la devise locale. */
    val budgetPresets get() = listOf(40.0, 50.0, 60.0, 80.0, 100.0).map(_level.value::localBudget)

    /** Budget par défaut converti (55 € en France, 75 CHF en Suisse). */
    val defaultBudget get() = _level.value.localBudget(60.0)

    private companion object { const val CALIBRATION_START = "priceCalibrationStart" }
}
