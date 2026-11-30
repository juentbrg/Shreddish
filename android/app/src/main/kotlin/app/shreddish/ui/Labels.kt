package app.shreddish.ui

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import app.shreddish.R
import app.shreddish.core.ActivityLevel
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
    fun goal(goal: Goal) = stringResource(
        when (goal) { Goal.CUT -> R.string.seche; Goal.BULK -> R.string.prise_de_masse; Goal.RECOMP -> R.string.recomposition },
    )

    @Composable
    fun availability(value: IngredientAvailability) = stringResource(
        when (value) {
            IngredientAvailability.EVERYWHERE -> R.string.trouvables_partout
            IngredientAvailability.SUPERMARKET -> R.string.grand_supermarche
            IngredientAvailability.SPECIALTY -> R.string.magasins_specialises_ok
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
        SupplementUnit.GELULE -> stringResource(R.string.gelule_s)
        SupplementUnit.COMPRIME -> stringResource(R.string.comprime_s)
        SupplementUnit.SACHET -> "sachet(s)"
        else -> unit.raw
    }
}
