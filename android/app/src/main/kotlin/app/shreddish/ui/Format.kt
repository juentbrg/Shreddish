package app.shreddish.ui

import java.text.NumberFormat
import java.util.Locale
import kotlin.math.roundToLong

/** Formats de l'app (portage de `Format` iOS) : nombres à la française selon la langue de l'appareil. */
object Format {
    private val locale get() = Locale.getDefault()

    fun number(value: Double, digits: Int = 1): String = NumberFormat.getNumberInstance(locale).apply {
        maximumFractionDigits = digits
        minimumFractionDigits = 0
    }.format(value)

    fun kcal(value: Double): String = "${NumberFormat.getIntegerInstance(locale).format(value.roundToLong())} kcal"

    fun percent(value: Double, signed: Boolean = false): String {
        val text = NumberFormat.getPercentInstance(locale).apply { maximumFractionDigits = 0 }.format(kotlin.math.abs(value))
        return if (!signed || value == 0.0) text else (if (value > 0) "+" else "−") + text
    }

    /** Nombre saisi (virgule ou point), null si invalide. */
    fun parse(text: String): Double? = text.trim().replace(',', '.').replace(" ", "").replace(" ", "").toDoubleOrNull()
}
