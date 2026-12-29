package app.shreddish.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.FoodArt
import app.shreddish.core.MacroTotals
import app.shreddish.data.DayWithMeals
import app.shreddish.data.MealEntity
import app.shreddish.data.MemberEntity
import app.shreddish.data.MemberIntakeEntity
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.Format
import app.shreddish.ui.InlineField
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RollingText
import app.shreddish.ui.RowDivider
import app.shreddish.ui.market.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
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
    val name = member.name.ifEmpty { stringResource(R.string.sans_nom) }
    SubPage(stringResource(R.string.journal_de, name), back, tint = Theme.palette.leaf, spacing = 24.dp) {
        // Jour précédent, nom du jour seul au centre, jour suivant.
        Row(verticalAlignment = Alignment.CenterVertically) {
            RoundButton(stringResource(R.string.jour_precedent), "left") { shownEpoch -= 1 }
            Text(if (shown == today) stringResource(R.string.aujourd_hui_baca) else Format.capitalizedFirst(Format.weekdayName(shown)), Modifier.weight(1f), style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink, textAlign = TextAlign.Center)
            RoundButton(stringResource(R.string.jour_suivant), "right", enabled = shown.isBefore(today)) { shownEpoch += 1 }
        }
        Total(total, member.targets(today)?.targetKcal)
        if (planned.isNotEmpty()) PageSection(stringResource(R.string.repas_du_planning)) {
            for (meal in planned) key(meal.id) {
                MealCard(meal, member.portion, dayEntries.firstOrNull { it.mealOrder == meal.order }, { actions.logMeal(meal, key, it) }) { actions.unlogMeal(key, meal.order) }
            }
            SideNote(stringResource(R.string.a_sa_portion, Format.portion(member.portion)))
        }
        PageSection(stringResource(R.string.ecarts)) {
            val extras = dayEntries.filter { it.mealOrder == null }
            if (extras.isNotEmpty()) RowCard {
                for (entry in extras) Row(Modifier.fillMaxWidth().heightIn(min = 58.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    FoodImage(remember(entry.name) { FoodArt.art(entry.name) }, 38.dp)
                    Text(entry.name, Modifier.weight(1f), style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
                    Text(Format.kcal(entry.kcal), style = Type.sub(FontWeight.Bold), color = Theme.palette.ink)
                    RoundButton(stringResource(R.string.supprimer_1acf), "trash", Modifier.offset(x = 10.dp), RoundKind.CLEAR, tint = Theme.palette.tomatoInk) { actions.delete(entry.id) }
                }
            }
            MarketButton(stringResource(R.string.ajouter_un_ecart), Modifier.testTag("addMemberExtra"), icon = "plus", kind = ButtonKind.Card) { adding = true }
        }
    }
    if (adding) ExtraSheet(name, { adding = false }) { extra, kcal, protein -> actions.addExtra(key, extra, kcal, protein) }
}

@Composable
private fun Total(total: MacroTotals, target: Int?) = MarketCard(Modifier.semantics(mergeDescendants = true) {}.testTag("memberTotal"), spacing = 10.dp) {
    val p = Theme.palette
    Row(horizontalArrangement = Arrangement.spacedBy(7.dp)) {
        RollingText(Format.number(total.kcal, 0), Type.display(40).copy(color = p.ink), Modifier.alignByBaseline())
        Text(target?.let { stringResource(R.string.sur_7dbc, Format.kcal(it.toDouble())) } ?: "kcal", Modifier.alignByBaseline(), style = Type.sub(), color = p.muted)
    }
    target?.let { MarketBar(total.kcal / it.coerceAtLeast(1)) }
    // Kcal et grammes, lus en toutes lettres.
    val protein = Format.grams(total.proteinG); val carbs = Format.grams(total.carbsG); val fat = Format.grams(total.fatG)
    val spoken = stringResource(R.string.proteines_glucides_lipides_918f, Format.kcal(total.kcal), protein, carbs, fat)
    Text(stringResource(R.string.p_g_l_7a15, Format.kcal(total.kcal), protein, carbs, fat), Modifier.semantics { contentDescription = spoken }, style = Type.note(), color = p.muted)
}

/** Repas du planning : non, la moitié ou mangé, d'un toucher. */
@Composable
private fun MealCard(meal: MealEntity, portion: Double, logged: MemberIntakeEntity?, log: (Double) -> Unit, unlog: () -> Unit) = MarketCard(Modifier.testTag("memberMeal-${meal.order}"), padding = 14.dp, spacing = 12.dp) {
    val full = meal.kcal * portion
    Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        MealArtTile(meal.type, meal.arts(2), 48.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Text(meal.name, style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
            NoteText(mealTypeLabel(meal.type))
        }
        NoteText(Format.kcal(logged?.kcal ?: full))
    }
    SegmentBar(
        listOf<Segment<Double>>(Segment(0.0, stringResource(R.string.non), "memberMeal-${meal.order}-none"), Segment(0.5, "½", "memberMeal-${meal.order}-half"), Segment(1.0, stringResource(R.string.mange_8e1d), "memberMeal-${meal.order}-full")),
        if (logged == null) 0.0 else if (logged.kcal > full * 0.75) 1.0 else 0.5,
    ) { if (it > 0) log(it) else unlog() }
}

/** Écart d'un membre : nom et valeurs saisies. */
@Composable
private fun ExtraSheet(member: String, dismiss: () -> Unit, add: (String, Double, Double) -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    var kcal by rememberSaveable { mutableStateOf("") }
    var protein by rememberSaveable { mutableStateOf("") }
    MarketSheet(dismiss) {
        SheetPage(stringResource(R.string.ecart_de, member), closeLabel = stringResource(R.string.annuler), footer = {
            MarketButton(stringResource(R.string.ajouter_87c5), Modifier.testTag("saveMemberExtra"), enabled = name.isNotBlank() && Format.parse(kcal) != null) {
                add(name.trim(), Format.parse(kcal) ?: 0.0, Format.parse(protein) ?: 0.0)
                dismiss()
            }
        }) {
            FieldBox(name, { name = it }, Modifier.testTag("memberExtraName"), label = stringResource(R.string.nom), placeholder = stringResource(R.string.ex_part_de_gateau), keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Next))
            EvenRow(stackFrom = 1.4f) {
                FieldBox(kcal, { kcal = it }, Modifier.testTag("memberExtraKcal"), label = stringResource(R.string.calories), placeholder = "250", unit = "kcal", keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Next))
                FieldBox(protein, { protein = it }, Modifier.testTag("memberExtraProtein"), label = stringResource(R.string.proteines_3171), placeholder = "0", unit = "g", keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Done))
            }
        }
    }
}
