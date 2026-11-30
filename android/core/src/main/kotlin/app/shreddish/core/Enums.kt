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
    @SerialName("recomp") RECOMP("recomp", 0.0, 2.0);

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
