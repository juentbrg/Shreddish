package app.shreddish.ui

import java.text.NumberFormat
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Currency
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

    fun grams(value: Double) = "${value.roundToLong()} g"

    /** Coût calculé par l'app, en euros France (niveau de prix local : spec 024, pas encore porté). */
    fun cost(euros: Double): String = NumberFormat.getCurrencyInstance(locale).apply { currency = Currency.getInstance("EUR") }.format(euros)

    /** « LUN ». */
    fun weekdayShort(day: LocalDate) = day.dayOfWeek.getDisplayName(TextStyle.SHORT, locale).replace(".", "").uppercase(locale)

    /** « jeudi 12 novembre ». */
    fun weekdayLong(day: LocalDate): String = day.format(DateTimeFormatter.ofPattern("EEEE d MMMM", locale))

    /** « 15 nov. ». */
    fun shortDate(day: LocalDate): String = day.format(DateTimeFormatter.ofPattern("d MMM", locale))

    fun capitalizedFirst(text: String) = text.replaceFirstChar { it.titlecase(locale) }
}
