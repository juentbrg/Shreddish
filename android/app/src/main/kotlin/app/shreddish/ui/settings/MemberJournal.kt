package app.shreddish.ui.settings

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.RadioButtonUnchecked
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import app.shreddish.R
import app.shreddish.data.DayWithMeals
import app.shreddish.data.MealEntity
import app.shreddish.data.MemberEntity
import app.shreddish.data.MemberIntakeEntity
import app.shreddish.ui.Format
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.InlineField
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.week.mealTypeLabel
import java.time.LocalDate

/** Actions du journal d'un membre. */
class MemberJournalActions(
    val logMeal: (MealEntity, Int, Double) -> Unit,
    val unlogMeal: (Int, Int) -> Unit,
    val addExtra: (Int, String, Double, Double) -> Unit,
    val delete: (String) -> Unit,
)

/**
 * Journal d'un membre du foyer (spec 017, FR-1704) : repas du planning mangés à sa portion, écarts libres, total face
 * à sa cible quand son profil est rempli (`MemberJournalView`). `days` : jours des plannings actifs.
 */
@Composable
fun MemberJournalScreen(member: MemberEntity, entries: List<MemberIntakeEntity>, days: List<DayWithMeals>, today: LocalDate, actions: MemberJournalActions, back: () -> Unit) {
    var shownEpoch by rememberSaveable { mutableStateOf(today.toEpochDay()) }
    val shown = LocalDate.ofEpochDay(shownEpoch)
    val key = shown.year * 10_000 + shown.monthValue * 100 + shown.dayOfMonth
    val dayEntries = entries.filter { it.memberId == member.id && it.dayKey == key }
    val total = dayEntries.fold(app.shreddish.core.MacroTotals(0.0, 0.0, 0.0, 0.0)) { acc, e -> acc + e.macros }
    val planned = days.firstOrNull { it.day.dayKey == key }?.meals ?: emptyList()
    var adding by rememberSaveable { mutableStateOf(false) }
    PushedScreen(stringResource(R.string.journal_de, member.name.ifEmpty { stringResource(R.string.sans_nom) }), back, inline = true) {
        FormSection {
            // Jour précédent, nom du jour seul au centre, jour suivant (`MemberJournalView` iOS).
            androidx.compose.foundation.layout.Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                IconButton(onClick = { shownEpoch -= 1 }) { Icon(Icons.AutoMirrored.Outlined.KeyboardArrowLeft, stringResource(R.string.jour_precedent), tint = Theme.palette.accent) }
                Text(
                    if (shown == today) stringResource(R.string.aujourd_hui_baca) else shown.dayOfWeek.getDisplayName(java.time.format.TextStyle.FULL, java.util.Locale.getDefault()),
                    Modifier.weight(1f), style = androidx.compose.material3.MaterialTheme.typography.titleMedium, color = Theme.palette.ink,
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                )
                IconButton(onClick = { shownEpoch += 1 }, enabled = shown.isBefore(today)) {
                    Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, stringResource(R.string.jour_suivant), tint = if (shown.isBefore(today)) Theme.palette.accent else Theme.palette.line)
                }
            }
            RowDivider()
            FormRow(stringResource(R.string.mange_8e1d), Modifier.testTag("memberTotal")) { Text(Format.kcal(total.kcal), color = Theme.palette.muted) }
            member.targets(today)?.let {
                RowDivider()
                FormRow(stringResource(R.string.sa_cible)) { Text(Format.kcal(it.targetKcal.toDouble()), color = Theme.palette.muted) }
            }
            RowDivider()
            // `MacroLine` iOS : kcal et grammes, lu en toutes lettres.
            val protein = Format.grams(total.proteinG); val carbs = Format.grams(total.carbsG); val fat = Format.grams(total.fatG)
            val spoken = stringResource(R.string.proteines_glucides_lipides_918f, Format.kcal(total.kcal), protein, carbs, fat)
            Text(
                stringResource(R.string.p_g_l_7a15, Format.kcal(total.kcal), protein, carbs, fat),
                Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp).semantics { contentDescription = spoken },
                style = androidx.compose.material3.MaterialTheme.typography.bodySmall, color = Theme.palette.muted,
            )
        }
        if (planned.isNotEmpty()) {
            FormSection(stringResource(R.string.repas_du_planning), stringResource(R.string.a_sa_portion, Format.portion(member.portion))) {
                planned.forEachIndexed { index, meal ->
                    if (index > 0) RowDivider()
                    MealRow(meal, dayEntries.firstOrNull { it.mealOrder == meal.order }, { actions.logMeal(meal, key, it) }) { actions.unlogMeal(key, meal.order) }
                }
            }
        }
        FormSection(stringResource(R.string.ecarts)) {
            dayEntries.filter { it.mealOrder == null }.forEach { entry ->
                FormRow(entry.name) {
                    Text(Format.kcal(entry.kcal), color = Theme.palette.muted)
                    IconButton(onClick = { actions.delete(entry.id) }) { Icon(Icons.Outlined.Delete, stringResource(R.string.supprimer_1acf), tint = Theme.palette.muted) }
                }
                RowDivider()
            }
            TextButton(onClick = { adding = true }, modifier = Modifier.fillMaxWidth().testTag("addMemberExtra")) {
                Icon(Icons.Outlined.Add, null, tint = Theme.palette.accent)
                Text(stringResource(R.string.ajouter_un_ecart), color = Theme.palette.accent)
            }
        }
    }
    if (adding) ExtraDialog({ adding = false }) { name, kcal, protein -> actions.addExtra(key, name, kcal, protein) }
}

/** Repas du planning : mangé, la moitié, ou pas mangé. */
@Composable
private fun MealRow(meal: MealEntity, logged: MemberIntakeEntity?, log: (Double) -> Unit, unlog: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Box {
        FormRow(meal.name, Modifier.testTag("memberMeal-${meal.order}"), detail = mealTypeLabel(meal.type), onClick = { menu = true }) {
            if (logged != null) {
                Text(Format.kcal(logged.kcal), color = Theme.palette.muted)
                Icon(Icons.Outlined.CheckCircle, null, tint = Theme.palette.success)
            } else Icon(Icons.Outlined.RadioButtonUnchecked, null, tint = Theme.palette.muted)
        }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem({ Text(stringResource(R.string.mange_8e1d)) }, { menu = false; log(1.0) })
            DropdownMenuItem({ Text(stringResource(R.string.la_moitie)) }, { menu = false; log(0.5) })
            if (logged != null) DropdownMenuItem({ Text(stringResource(R.string.pas_mange), color = Theme.palette.tomatoInk) }, { menu = false; unlog() })
        }
    }
}

/** Écart d'un membre : nom et valeurs saisies. */
@Composable
private fun ExtraDialog(dismiss: () -> Unit, add: (String, Double, Double) -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    var kcal by rememberSaveable { mutableStateOf("") }
    var protein by rememberSaveable { mutableStateOf("") }
    val valid = name.isNotBlank() && Format.parse(kcal) != null
    AlertDialog(
        onDismissRequest = dismiss,
        title = { Text(stringResource(R.string.ecart)) },
        text = {
            Column {
                InlineField(name, { name = it }, stringResource(R.string.ex_part_de_gateau), Modifier.fillMaxWidth().testTag("memberExtraName"))
                FormRow(stringResource(R.string.calories)) { InlineField(kcal, { kcal = it }, "250", Modifier.fillMaxWidth(0.4f).testTag("memberExtraKcal"), number = true, align = TextAlign.End) }
                FormRow(stringResource(R.string.proteines_g)) { InlineField(protein, { protein = it }, "0", Modifier.fillMaxWidth(0.4f), number = true, align = TextAlign.End) }
            }
        },
        confirmButton = {
            TextButton(enabled = valid, onClick = { add(name.trim(), Format.parse(kcal) ?: 0.0, Format.parse(protein) ?: 0.0); dismiss() }, modifier = Modifier.testTag("saveMemberExtra")) {
                Text(stringResource(R.string.ajouter_87c5))
            }
        },
        dismissButton = { TextButton(onClick = dismiss) { Text(stringResource(R.string.annuler)) } },
        containerColor = Theme.palette.card,
    )
}

