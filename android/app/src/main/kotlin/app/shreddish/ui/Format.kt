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

    /** Contexte de l'application, pour les textes traduits (posé au lancement). */
    lateinit var context: android.content.Context
    private fun text(id: Int, vararg args: Any) = context.getString(id, *args)

    /** « 1,5 portions ». */
    fun portion(value: Double): String =
        text(if (value > 1) app.shreddish.R.string.portions else app.shreddish.R.string.portion, number(value, 2))

    /** « 19:30 » depuis des minutes après minuit. */
    fun clock(minutes: Int) = String.format(Locale.ROOT, "%02d:%02d", minutes / 60 % 24, minutes % 60)

    /** « 16 h 30 », « 16 h ». */
    fun duration(minutes: Int): String =
        if (minutes % 60 == 0) text(app.shreddish.R.string.h, minutes / 60) else "${minutes / 60} h ${String.format(Locale.ROOT, "%02d", minutes % 60)}"

    /** « 45 min », « 1 h 20 ». */
    fun shortDuration(minutes: Int): String = if (minutes < 60) text(app.shreddish.R.string.min_b619, minutes) else duration(minutes)

    /** Montant dans la devise de l'utilisateur ; `whole` : sans centimes. */
    fun money(amount: Double, whole: Boolean = false): String = NumberFormat.getCurrencyInstance(locale).apply {
        currency = Currency.getInstance(level.region.currency)
        if (whole) { maximumFractionDigits = 0; minimumFractionDigits = 0 }
    }.format(amount)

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

    /** Niveau de prix de l'appareil (spec 024), posé par `Prices`. */
    @Volatile var level: app.shreddish.core.PriceLevel = app.shreddish.core.PriceLevel.FRANCE

    /** Coût calculé par l'app (euros France), converti dans la devise de l'utilisateur. */
    fun cost(euros: Double): String = money(level.local(euros))

    /** Prix affichés en euros France hors des régions gérées : « estimation France ». */
    val pricesAreForeign get() = !level.region.isSupported

    /** « LUN ». */
    fun weekdayShort(day: LocalDate) = day.dayOfWeek.getDisplayName(TextStyle.SHORT, locale).replace(".", "").uppercase(locale)

    /** « jeudi 12 novembre ». */
    fun weekdayLong(day: LocalDate): String = day.format(DateTimeFormatter.ofPattern("EEEE d MMMM", locale))

    /** « 15 nov. ». */
    /** « lundi 30 nov. » (`Format.day` iOS). */
    fun day(day: LocalDate): String = day.format(DateTimeFormatter.ofPattern("EEEE d MMM", locale))

    /** « Du lundi 30 nov. au dimanche 6 déc. » (`Format.range` iOS). */
    @androidx.compose.runtime.Composable
    fun range(start: LocalDate, end: LocalDate): String =
        androidx.compose.ui.res.stringResource(app.shreddish.R.string.du_au_c90b, day(start).lowercase(locale), day(end).lowercase(locale))

    fun shortDate(day: LocalDate): String = day.format(DateTimeFormatter.ofPattern("d MMM", locale))

    fun capitalizedFirst(text: String) = text.replaceFirstChar { it.titlecase(locale) }
}
