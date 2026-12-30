package app.shreddish.ui

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import app.shreddish.R
import app.shreddish.core.ActivityLevel
import app.shreddish.core.DailyActivity
import app.shreddish.core.Diet
import app.shreddish.core.Goal
import app.shreddish.core.IngredientAvailability
import app.shreddish.core.SupplementUnit

/** Libellés traduits des valeurs du cœur (`Formatting.swift` iOS). */
object Labels {
    @Composable
    fun diet(diet: Diet) = when (diet.id) {
        "vegetarian" -> stringResource(R.string.vegetarien)
        "vegan" -> stringResource(R.string.vegan)
        "pescatarian" -> stringResource(R.string.pescetarien)
        "halal" -> stringResource(R.string.halal)
        "kosher" -> stringResource(R.string.casher)
        "gluten_free", "glutenFree" -> stringResource(R.string.sans_gluten)
        "lactose_free", "lactoseFree" -> stringResource(R.string.sans_lactose)
        else -> diet.id
    }

    @Composable
    fun activity(level: ActivityLevel) = stringResource(
        when (level) {
            ActivityLevel.SEDENTARY -> R.string.sedentaire
            ActivityLevel.LIGHT -> R.string.legerement_actif
            ActivityLevel.MODERATE -> R.string.moderement_actif
            ActivityLevel.ACTIVE -> R.string.actif
            ActivityLevel.VERY_ACTIVE -> R.string.tres_actif
        },
    )

    @Composable
    fun dailyActivity(level: DailyActivity) = stringResource(
        when (level) {
            DailyActivity.SEDENTARY -> R.string.sedentaire
            DailyActivity.LIGHT -> R.string.peu_actif
            DailyActivity.ACTIVE -> R.string.actif
            DailyActivity.VERY_ACTIVE -> R.string.tres_actif
        },
    )

    @Composable
    fun goal(goal: Goal) = stringResource(
        when (goal) { Goal.CUT -> R.string.seche; Goal.BULK -> R.string.prise_de_masse; Goal.RECOMP -> R.string.recomposition; Goal.MAINTAIN -> R.string.maintien },
    )

    @Composable
    fun availability(value: IngredientAvailability) = stringResource(
        when (value) {
            IngredientAvailability.EVERYWHERE -> R.string.trouvables_partout
            IngredientAvailability.SUPERMARKET -> R.string.grand_supermarche
            IngredientAvailability.SPECIALTY -> R.string.magasins_specialises_acceptes
        },
    )

    @Composable
    fun availabilityDetail(value: IngredientAvailability) = stringResource(
        when (value) {
            IngredientAvailability.EVERYWHERE -> R.string.basiques_dispo_meme_en_hard_discount
            IngredientAvailability.SUPERMARKET -> R.string.rayon_d_un_grand_supermarche
            IngredientAvailability.SPECIALTY -> R.string.bio_et_specialise_acceptes
        },
    )

    @Composable
    fun unit(unit: SupplementUnit) = when (unit) {
        SupplementUnit.GELULE -> stringResource(R.string.gelules_b295)
        SupplementUnit.COMPRIME -> stringResource(R.string.comprimes_0d7d)
        SupplementUnit.SACHET -> stringResource(R.string.sachets_b707)
        else -> unit.raw
    }

    /** Quantité avec son unité, accordée au nombre (« 1 gélule », « 2 gélules », « 30 g »), comme iOS. */
    @Composable
    fun amount(unit: SupplementUnit, value: Double): String {
        val count = value.toInt()
        val plural = when (unit) {
            SupplementUnit.GELULE -> R.plurals.gelules_ea96
            SupplementUnit.COMPRIME -> R.plurals.comprimes_1fc8
            SupplementUnit.SACHET -> R.plurals.sachets_e152
            else -> null
        }
        return if (plural != null && count.toDouble() == value) pluralStringResource(plural, count, count) else "${Format.number(value)} ${unit(unit)}"
    }
}
