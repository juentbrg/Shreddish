package app.shreddish.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Valeurs brutes snake_case : identiques à l'app iOS et au JSON envoyé à l'IA.

/** Arrondi à l'unité comme Swift `rounded()` : moitié loin de zéro. */
fun Double.roundedSwift(): Double = if (this < 0) -Math.floor(-this + 0.5) else Math.floor(this + 0.5)

@Serializable
enum class Sex { @SerialName("male") MALE, @SerialName("female") FEMALE;
    val raw get() = name.lowercase()
}

@Serializable
enum class ActivityLevel(val raw: String, val factor: Double) {
    @SerialName("sedentary") SEDENTARY("sedentary", 1.2),
    @SerialName("light") LIGHT("light", 1.375),
    @SerialName("moderate") MODERATE("moderate", 1.55),
    @SerialName("active") ACTIVE("active", 1.725),
    @SerialName("very_active") VERY_ACTIVE("very_active", 1.9);

    companion object { fun of(raw: String) = entries.firstOrNull { it.raw == raw } }
}

@Serializable
enum class Goal(val raw: String, val defaultCalorieAdjustment: Double, val defaultProteinPerKg: Double) {
    @SerialName("cut") CUT("cut", -0.20, 2.0),
    @SerialName("bulk") BULK("bulk", 0.10, 1.8),
    @SerialName("recomp") RECOMP("recomp", 0.0, 2.0),
    /** Garder son poids et ses muscles, sans chercher à se transformer : 1,6 g/kg suffit à garder le muscle. */
    @SerialName("maintain") MAINTAIN("maintain", 0.0, 1.6);

    companion object { fun of(raw: String) = entries.firstOrNull { it.raw == raw } }
}

@Serializable
enum class MealType(val raw: String, val sortIndex: Int, val typicalMinutes: Int) {
    @SerialName("breakfast") BREAKFAST("breakfast", 0, 8 * 60),
    @SerialName("lunch") LUNCH("lunch", 1, 12 * 60 + 30),
    @SerialName("dinner") DINNER("dinner", 3, 19 * 60 + 30),
    @SerialName("snack") SNACK("snack", 2, 16 * 60 + 30);

    companion object { fun of(raw: String) = entries.firstOrNull { it.raw == raw } }
}

/** Rayons, dans l'ordre de parcours en magasin. */
@Serializable
enum class Aisle(val raw: String) {
    @SerialName("fruits_legumes") FRUITS_LEGUMES("fruits_legumes"),
    @SerialName("viande_poisson") VIANDE_POISSON("viande_poisson"),
    @SerialName("cremerie") CREMERIE("cremerie"),
    @SerialName("epicerie") EPICERIE("epicerie"),
    @SerialName("surgeles") SURGELES("surgeles"),
    @SerialName("boulangerie") BOULANGERIE("boulangerie"),
    @SerialName("autre") AUTRE("autre");

    val sortIndex get() = ordinal

    companion object { fun of(raw: String) = entries.firstOrNull { it.raw == raw } }
}

@Serializable
enum class MeasureUnit(val raw: String) { @SerialName("g") G("g"), @SerialName("ml") ML("ml"), @SerialName("piece") PIECE("piece");
    companion object { fun of(raw: String) = entries.firstOrNull { it.raw == raw } }
}

@Serializable
enum class MealStatus { @SerialName("planned") PLANNED, @SerialName("eaten") EATEN, @SerialName("skipped") SKIPPED }

@Serializable
enum class IngredientAvailability { @SerialName("everywhere") EVERYWHERE, @SerialName("supermarket") SUPERMARKET, @SerialName("specialty") SPECIALTY }

/** Activité quotidienne hors sport (FR-101). */
@Serializable
enum class DailyActivity(val raw: String, val factor: Double) {
    @SerialName("sedentary") SEDENTARY("sedentary", 1.2),
    @SerialName("light") LIGHT("light", 1.3),
    @SerialName("active") ACTIVE("active", 1.4),
    @SerialName("very_active") VERY_ACTIVE("very_active", 1.5);

    companion object { fun of(raw: String) = entries.firstOrNull { it.raw == raw } }
}

/** Intensité moyenne des séances (FR-102). */
@Serializable
enum class TrainingIntensity(val raw: String, val met: Double) {
    @SerialName("light") LIGHT("light", 3.5),
    @SerialName("moderate") MODERATE("moderate", 5.0),
    @SerialName("intense") INTENSE("intense", 6.5);

    companion object { fun of(raw: String) = entries.firstOrNull { it.raw == raw } }
}

/** Charge d'entraînement hebdomadaire (FR-102, FR-103). */
@Serializable
data class TrainingLoad(val sessionsPerWeek: Int, val minutesPerSession: Int, val intensity: TrainingIntensity) {
    val isValid get() = sessionsPerWeek in SESSIONS && minutesPerSession in MINUTES

    /** Dépense ajoutée par une séance au-delà du repos : (MET − 1) × poids × heures. */
    fun kcalPerSession(weightKg: Double) = (intensity.met - 1) * weightKg * minutesPerSession.toDouble() / 60

    fun kcalPerDay(weightKg: Double) = kcalPerSession(weightKg) * sessionsPerWeek.toDouble() / 7

    companion object {
        val SESSIONS = 0..14
        val MINUTES = 15..240
        val DEFAULT = TrainingLoad(3, 60, TrainingIntensity.MODERATE)
    }
}

/**
 * Façon de manger (portage de `Variety.swift`, spec 027, FR-2719) : répétitions tolérées, part d'une même protéine
 * dans les déjeuners et dîners, sources mêlées dans le minimum estimé.
 */
@Serializable
enum class Variety(val raw: String, val maxRepeats: Int, val proteinShare: Double, internal val floorSources: Int) {
    @SerialName("routine") ROUTINE("routine", 3, 0.5, 2),
    @SerialName("balanced") BALANCED("balanced", 2, 0.35, 3),
    @SerialName("varied") VARIED("varied", 1, 0.25, 4);

    /** Repas au plus pour une même protéine sur `mainMeals` déjeuners et dîners (au moins 2). */
    fun proteinCap(mainMeals: Int): Int = maxOf(2, Math.ceil(mainMeals * proteinShare).toInt())

    /** Ordre de variété : routine 0, équilibré 1, varié 2. */
    val rank get() = ordinal

    companion object {
        const val AUTO_RAW = "auto"
        fun of(raw: String?) = entries.firstOrNull { it.raw == raw } ?: BALANCED
        /** Choix stocké ; null : automatique, selon le budget (FR-2720). */
        fun choice(raw: String?) = entries.firstOrNull { it.raw == raw }

        /** Variété selon la marge du budget sur le minimum (FR-2720) : serré → routine, confortable → varié. */
        fun adapted(budgetToMinimum: Double) =
            if (budgetToMinimum < BudgetGuide.TIGHT_RATIO) ROUTINE else if (budgetToMinimum >= BudgetGuide.COMFORTABLE_RATIO) VARIED else BALANCED
    }
}

/**
 * Activité d'une personne du foyer, sur l'échelle de l'onboarding (`MemberActivity` iOS, QA 2026-12-14) : activité hors
 * sport et entraînement, codés dans `activityRaw` (« daily=light;sessions=3;minutes=60;intensity=moderate ») ; une
 * ancienne valeur (niveau unique `ActivityLevel`) reste lue telle quelle.
 */
data class MemberActivity(val daily: DailyActivity, val training: TrainingLoad) {
    val raw get() = "daily=${daily.raw};sessions=${training.sessionsPerWeek};minutes=${training.minutesPerSession};intensity=${training.intensity.raw}"

    companion object {
        val STANDARD = MemberActivity(DailyActivity.LIGHT, TrainingLoad.DEFAULT)

        fun of(raw: String): MemberActivity? {
            val fields = raw.split(";").mapNotNull { part -> part.split("=", limit = 2).takeIf { it.size == 2 }?.let { it[0] to it[1] } }.toMap()
            val daily = fields["daily"]?.let(DailyActivity::of) ?: return null
            val sessions = fields["sessions"]?.toIntOrNull() ?: return null
            val minutes = fields["minutes"]?.toIntOrNull() ?: return null
            val intensity = fields["intensity"]?.let(TrainingIntensity::of) ?: return null
            return MemberActivity(daily, TrainingLoad(sessions, minutes, intensity))
        }

        /** Ancien niveau unique : activité hors sport et séances qui en donnent à peu près le facteur. */
        fun legacy(level: ActivityLevel) = when (level) {
            ActivityLevel.SEDENTARY -> MemberActivity(DailyActivity.SEDENTARY, TrainingLoad(0, 60, TrainingIntensity.MODERATE))
            ActivityLevel.LIGHT -> MemberActivity(DailyActivity.SEDENTARY, TrainingLoad(2, 60, TrainingIntensity.MODERATE))
            ActivityLevel.MODERATE -> MemberActivity(DailyActivity.LIGHT, TrainingLoad(4, 60, TrainingIntensity.MODERATE))
            ActivityLevel.ACTIVE -> MemberActivity(DailyActivity.LIGHT, TrainingLoad(6, 60, TrainingIntensity.MODERATE))
            ActivityLevel.VERY_ACTIVE -> MemberActivity(DailyActivity.ACTIVE, TrainingLoad(6, 60, TrainingIntensity.INTENSE))
        }

        /** Activité affichée : codée, sinon ancien niveau converti. */
        fun decode(raw: String?) = raw?.let { of(it) ?: ActivityLevel.of(it)?.let(::legacy) }

        /**
         * Valeur à enregistrer : l'ancienne si elle s'affiche déjà ainsi (activité non modifiée), sinon le codage. Un
         * ancien niveau ré-enregistré tel quel garde donc ses kcal et sa portion (`MemberActivity.encode` iOS).
         */
        fun encode(value: MemberActivity, previousRaw: String?): String =
            if (previousRaw != null && decode(previousRaw) == value) previousRaw else value.raw
    }
}
