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

    /**
     * Espace fine insécable (milliers en français, « 36 % ») absente de DM Sans : sans glyphe, elle disparaissait.
     * Remplacée par l'espace insécable, présente dans les deux polices (`Format.printable` iOS).
     */
    fun printable(text: String) = text.replace('\u202F', '\u00A0')

    /** Montant dans la devise de l'utilisateur ; `whole` : sans centimes. */
    fun money(amount: Double, whole: Boolean = false): String = printable(NumberFormat.getCurrencyInstance(locale).apply {
        currency = Currency.getInstance(level.region.currency)
        if (whole) { maximumFractionDigits = 0; minimumFractionDigits = 0 }
    }.format(amount))

    /** Parts entières qui totalisent 100 % (plus grand reste, comme iOS) : jamais « 36 + 30 + 33 = 99 % ». */
    fun percentShares(values: List<Double>): List<Int> {
        val total = values.sum()
        if (total <= 0) return values.map { 0 }
        val exact = values.map { it / total * 100 }
        val shares = exact.map { kotlin.math.floor(it).toInt() }.toMutableList()
        val missing = 100 - shares.sum()
        // Point manquant donné aux plus grands restes (à égalité, au premier).
        exact.indices.sortedByDescending { exact[it] - shares[it] }.take(missing).forEach { shares[it] += 1 }
        return shares
    }

    /** Symbole avant le montant dans la langue de l'appareil (« €60 » en anglais, « 60 € » en français), comme iOS. */
    val currencyLeads get() = !money(1.0, whole = true).trimStart().first().isDigit()

    fun number(value: Double, digits: Int = 1): String = printable(NumberFormat.getNumberInstance(locale).apply {
        maximumFractionDigits = digits
        minimumFractionDigits = 0
    }.format(value))

    fun kcal(value: Double): String = "${printable(NumberFormat.getIntegerInstance(locale).format(value.roundToLong()))} kcal"

    /**
     * « 36 % » ; `signed` : signe écrit sauf pour zéro (« +5 % », « 0 % », comme iOS). Vrai signe moins (U+2212)
     * partout : « −20 % ».
     */
    fun percent(value: Double, signed: Boolean = false): String {
        val format = NumberFormat.getPercentInstance(locale).apply { maximumFractionDigits = 0 }
        val text = format.format(value)
        // Arrondi à zéro : « 0 % », jamais « -0 % » ni « +0 % ».
        if (text.none { it.isDigit() && it != '0' }) return printable(format.format(0.0))
        return minus(printable(if (signed && value > 0) "+$text" else text))
    }

    /** Écart signé collé au nombre : « +120 », « −455 », « 0 » (jamais « + 0 » ni « - 455 »), comme iOS `Format.signed`. */
    fun signed(value: Double, digits: Int = 0): String {
        val text = number(kotlin.math.abs(value), digits)
        if (text.none { it.isDigit() && it != '0' }) return text
        return (if (value < 0) "\u2212" else "+") + text
    }

    /** Signe moins typographique (U+2212) à la place du trait d'union des formats système. */
    fun minus(text: String) = text.replace('-', '\u2212')

    /** Nombre prérempli dans un champ de saisie : sans séparateur de milliers, relu par [parseInput]. */
    fun input(value: Double, digits: Int = 1, locale: Locale = this.locale): String = NumberFormat.getNumberInstance(locale).apply {
        isGroupingUsed = false
        maximumFractionDigits = digits
        minimumFractionDigits = 0
    }.format(value)

    /**
     * Nombre saisi selon la langue : espaces et milliers groupés ignorés (« 1,500 » en anglais, « 1.500 » en allemand),
     * séparateur décimal de la langue ; un seul point ou une seule virgule hors milliers : décimal (« 1.5 » tapé en
     * allemand). Null si invalide.
     */
    fun parseInput(text: String, locale: Locale = this.locale): Double? {
        val symbols = java.text.DecimalFormatSymbols.getInstance(locale)
        val grouping = Regex.escape(symbols.groupingSeparator.toString())
        val decimal = Regex.escape(symbols.decimalSeparator.toString())
        var digits = text.filterNot { it.isWhitespace() || it == ' ' || it == ' ' }
        if (Regex("^\\d{1,3}($grouping\\d{3})+($decimal\\d*)?$").matches(digits)) digits = digits.replace(symbols.groupingSeparator.toString(), "")
        digits = digits.replace(symbols.decimalSeparator, '.')
        if (digits.count { it == ',' || it == '.' } == 1) digits = digits.replace(',', '.')
        return digits.toDoubleOrNull()
    }

    /** Nombre saisi (virgule ou point), null si invalide. */
    fun parse(text: String): Double? = text.trim().replace(',', '.').replace(" ", "").replace(" ", "").toDoubleOrNull()

    fun grams(value: Double) = "${value.roundToLong()}\u00A0g"

    /** Niveau de prix de l'appareil (spec 024), posé par `Prices`. */
    @Volatile var level: app.shreddish.core.PriceLevel = app.shreddish.core.PriceLevel.FRANCE

    /** Coût calculé par l'app (euros France), converti dans la devise de l'utilisateur. */
    fun cost(euros: Double): String = money(level.local(euros))

    /** Prix France pas encore recalés hors de France (ni tickets) : « estimation France » (FR-1712, mêmes conditions qu'iOS). */
    val pricesAreForeign get() = level.region.code != "FR" && level.region.code != "MC" && !level.isCalibrated

    /** Eau en litres : « 1,25 L ». */
    fun liters(ml: Int) = "${number(ml / 1000.0, 2)}\u00A0L"

    /** « Lun ». */
    fun weekdayShort(day: LocalDate) = capitalizedFirst(day.dayOfWeek.getDisplayName(TextStyle.SHORT, locale).replace(".", ""))

    /** « lundi » (« Montag »). */
    fun weekdayName(day: LocalDate): String = day.dayOfWeek.getDisplayName(TextStyle.FULL, locale)

    /**
     * Date selon l'ordre et la ponctuation de la langue (squelette ICU, comme `Date.FormatStyle` iOS) : « jeudi 12
     * novembre », « Thursday, November 12 », « Donnerstag, 12. November ».
     */
    fun date(day: LocalDate, skeleton: String, locale: Locale = this.locale): String =
        day.format(DateTimeFormatter.ofPattern(android.text.format.DateFormat.getBestDateTimePattern(locale, skeleton), locale))

    /** « jeudi 12 novembre ». */
    fun weekdayLong(day: LocalDate): String = date(day, "EEEEdMMMM")

    /** « lundi 30 nov. » (`Format.day` iOS). */
    fun day(day: LocalDate): String = date(day, "EEEEdMMM")

    /**
     * Plage courte, règle unique des dates d'une semaine (`Format.shortRange` iOS, QA 2026-12-14) : « 12–18 déc. »,
     * « 28 nov. – 4 déc. » (intervalle ICU de la langue). Le jour en toutes lettres reste pour les phrases.
     */
    fun shortRange(start: LocalDate, end: LocalDate): String {
        // À cheval sur deux années, le système ajoute l'année aux deux dates : « 29 déc. – 4 janv. » suffit.
        if (start.year != end.year) return "${shortDate(start)} – ${shortDate(end)}"
        val zone = java.time.ZoneId.systemDefault()
        val from = start.atStartOfDay(zone).toInstant().toEpochMilli()
        val to = end.atStartOfDay(zone).toInstant().toEpochMilli()
        return android.icu.text.DateIntervalFormat.getInstance("dMMM", locale).format(android.icu.util.DateInterval(from, to))
    }

    /** « 15 nov. », « Nov 15 », « 15. Nov. ». */
    fun shortDate(day: LocalDate): String = date(day, "dMMM")

    fun capitalizedFirst(text: String) = text.replaceFirstChar { it.titlecase(locale) }
}
