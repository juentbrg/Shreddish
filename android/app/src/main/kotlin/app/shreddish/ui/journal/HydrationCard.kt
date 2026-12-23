package app.shreddish.ui.journal

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.WaterDrop
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.HydrationPlan
import app.shreddish.core.HydrationSettings
import app.shreddish.data.key
import app.shreddish.ui.CompactButton
import app.shreddish.ui.Format
import app.shreddish.ui.PillButton
import app.shreddish.ui.theme.Theme
import java.time.LocalDate
import java.time.LocalTime

/** Données et actions de la carte de l'eau bue (spec 034). */
class HydrationUi(
    val settings: HydrationSettings,
    val goalMl: Int,
    /** Bu par jour (AAAAMMJJ → ml) : saisies de l'app et Health Connect. */
    val drunk: Map<Int, Int>,
    val hasEntriesToday: Boolean,
    val add: (Int?) -> Unit,
    val undo: () -> Unit,
)

fun mlText(ml: Int) = "${Format.number(ml.toDouble(), 0)} ml"

/** Carte de l'eau bue (`HydrationCard` iOS, FR-3403) : progression, plan, saisie rapide, 7 derniers jours. */
@Composable
fun HydrationCard(day: LocalDate, today: LocalDate, ui: HydrationUi) {
    val isToday = day == today
    val drunk = ui.drunk[day.key] ?: 0
    val goal = ui.goalMl.coerceAtLeast(1)
    var askOther by rememberSaveable { mutableStateOf(false) }
    Column(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(26.dp)).padding(18.dp).testTag("hydrationCard"),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Icon(Icons.Outlined.WaterDrop, null, tint = Theme.palette.muted, modifier = Modifier.size(16.dp))
            Text(stringResource(if (isToday) R.string.eau_bue_aujourd_hui else R.string.eau_bue_ce_jour), Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
            if (drunk >= goal) {
                Text(
                    stringResource(R.string.objectif_atteint), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.success,
                    modifier = Modifier.background(Theme.palette.successSoft, RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 5.dp),
                )
            }
        }
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.testTag("hydrationProgress")) {
            Text(mlText(drunk), style = MaterialTheme.typography.headlineMedium, fontWeight = FontWeight.Black, color = Theme.palette.ink)
            Text(stringResource(R.string.texte_012a, mlText(ui.goalMl)), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.muted)
        }
        Bar(drunk.toDouble() / goal, Theme.palette.fatBar, Theme.palette.line, 8)
        if (isToday) {
            if (drunk < goal) {
                val now = LocalTime.now()
                val expected = HydrationPlan.expectedMl(now.hour * 60 + now.minute, goal, ui.settings.window)
                Text(
                    stringResource(R.string.prevu_a_cette_heure, mlText(expected)), style = MaterialTheme.typography.bodySmall,
                    color = if (drunk + ui.settings.glassMl <= expected) Theme.palette.tomatoInk else Theme.palette.muted,
                )
            }
            PillButton(stringResource(R.string.t_1_verre, mlText(ui.settings.glassMl)), Modifier.fillMaxWidth().testTag("hydrationAddGlass")) { ui.add(null) }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                CompactButton(stringResource(R.string.autre_quantite), Modifier.testTag("hydrationOther"), prominent = false) { askOther = true }
                if (ui.hasEntriesToday) {
                    val label = stringResource(R.string.annuler_la_derniere_saisie_d_eau)
                    CompactButton(stringResource(R.string.annuler), Modifier.testTag("hydrationUndo").semantics { contentDescription = label }, prominent = false) { ui.undo() }
                }
            }
        }
        History(today, day, ui.drunk, goal)
    }
    if (askOther) OtherAmountDialog(close = { askOther = false }) { ui.add(it) }
}

@Composable
private fun History(today: LocalDate, selected: LocalDate, drunk: Map<Int, Int>, goal: Int) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(stringResource(R.string.t_7_derniers_jours), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.muted)
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            for (offset in -6..0) {
                val day = today.plusDays(offset.toLong())
                val ml = drunk[day.key] ?: 0
                val description = stringResource(R.string.texte_1118, Format.weekdayLong(day), mlText(ml))
                Column(Modifier.weight(1f).clearAndSetSemantics { contentDescription = description }, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Box(Modifier.fillMaxWidth().height(36.dp).background(Theme.palette.line, RoundedCornerShape(4.dp)), contentAlignment = Alignment.BottomCenter) {
                        val fraction = (ml.toFloat() / goal).coerceIn(0.05f, 1f)
                        Box(Modifier.fillMaxWidth().fillMaxHeight(fraction).background(if (ml >= goal) Theme.palette.success else Theme.palette.fatBar, RoundedCornerShape(4.dp)))
                    }
                    Text(
                        Format.weekdayShort(day), style = MaterialTheme.typography.labelSmall, maxLines = 1,
                        fontWeight = if (day == selected) FontWeight.Bold else FontWeight.Normal, color = if (day == selected) Theme.palette.ink else Theme.palette.muted,
                    )
                }
            }
        }
    }
}

@Composable
private fun OtherAmountDialog(close: () -> Unit, add: (Int) -> Unit) {
    var text by rememberSaveable { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = close,
        title = { Text(stringResource(R.string.autre_quantite)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.quantite_bue_en_ml))
                OutlinedTextField(
                    text, { text = it.filter(Char::isDigit).take(4) }, Modifier.testTag("hydrationOtherAmount"), singleLine = true,
                    suffix = { Text(stringResource(R.string.ml)) }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                )
            }
        },
        confirmButton = {
            TextButton(onClick = { text.toIntOrNull()?.takeIf { it in 1..3000 }?.let(add); close() }) { Text(stringResource(R.string.ajouter)) }
        },
        dismissButton = { TextButton(onClick = close) { Text(stringResource(R.string.annuler)) } },
    )
}
