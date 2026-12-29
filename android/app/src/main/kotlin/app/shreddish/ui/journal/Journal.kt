package app.shreddish.ui.journal

import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import app.shreddish.R
import app.shreddish.core.MealStatus

/** Suivi d'un jour : repas cochés, écarts. */
class JournalActions(
    val setStatus: (Long, MealStatus, Double?) -> Unit,
    val addExtra: (Long) -> Unit,
    val deleteExtra: (Long) -> Unit,
    val summary: (String) -> Unit,
    /** Repas restants d'un jour passé sautés d'un coup ; identifiants renvoyés pour l'annulation. */
    val skipRemaining: suspend (Long) -> List<Long> = { emptyList() },
    val restorePlanned: (List<Long>) -> Unit = {},
)

/** « Un quart », « La moitié »… de la part mangée. */
@Composable
fun fractionText(value: Double) = stringResource(
    when (value) { 0.75 -> R.string.mange_aux; 0.5 -> R.string.mange_a_moitie; 0.25 -> R.string.mange_au; else -> R.string.mange_en_entier },
)

@Composable
fun Bar(value: Double, fill: Color, track: Color, height: Int) = app.shreddish.ui.FillingBar(value, fill, track, height)
