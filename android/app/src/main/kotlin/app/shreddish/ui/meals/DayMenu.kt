package app.shreddish.ui.meals

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.AllergyGuard
import app.shreddish.core.FoodArt
import app.shreddish.core.MealStatus
import app.shreddish.data.DayWithMeals
import app.shreddish.data.ExtraEntity
import app.shreddish.data.MealEntity
import app.shreddish.ui.Feedback
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.RollingText
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.journal.fractionText
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.mealTypeLabel
import app.shreddish.ui.zoom
import java.time.LocalDate

/** « Au menu » : tous les repas du jour, à cocher d'un geste ; le nom ouvre la fiche. `served` : repas déjà mis en avant au-dessus. */
@Composable
fun DayMenu(
    day: DayWithMeals, logger: DayLogger, today: LocalDate, access: DayAccess, allergies: List<String>, cost: String, busy: Boolean, served: Long?,
    open: (Long) -> Unit, replace: (Long) -> Unit, regenerate: () -> Unit,
) {
    val meals = day.meals
    val view = rememberHapticView()
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SectionHead(stringResource(R.string.au_menu)) {
            if (!day.day.day.isAfter(today)) NoteText("${stringResource(R.string.sur_bb23, meals.count { it.status != MealStatus.PLANNED }, meals.size)} · $cost", Modifier.testTag("checkedMeals"))
            else NoteText(cost)
            if (access.isEditable) RoundButton(stringResource(R.string.regenerer_la_journee), "refresh", Modifier.offset(x = 10.dp).testTag("regenerateDay"), RoundKind.CLEAR, enabled = !busy, onClick = regenerate)
        }
        RowCard {
            meals.forEach { meal ->
                MealRow(meal, access, allergies, zooms = meal.id != served, { open(meal.id) }, { replace(meal.id) }) { status, fraction ->
                    when (status) { MealStatus.EATEN -> Haptics.confirm(view); MealStatus.SKIPPED -> Haptics.reject(view); else -> Unit }
                    logger.set(day, meal, status, fraction)
                }
            }
        }
        if (access.logs) {
            // Jour passé (écart, cheat meal) : repas encore prévus sautés d'un coup, annulable (2026-12-20, FR-018d).
            val skipped = logger.undoableSkips(day)
            if (skipped.isNotEmpty()) Row(
                Modifier.fillMaxWidth().cardBackground(30.dp).padding(start = 18.dp, end = 8.dp, top = 8.dp, bottom = 8.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(pluralStringResource(R.plurals.repas_marques_comme_sautes, skipped.size, skipped.size), Modifier.weight(1f), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.ink)
                MarketButton(stringResource(R.string.annuler), Modifier.testTag("undoSkipRemaining"), kind = ButtonKind.Calm, small = true, hugging = true) { logger.undoSkips(day) }
            } else if (day.day.day.isBefore(today) && meals.any { it.status == MealStatus.PLANNED }) {
                MarketButton(stringResource(R.string.marquer_les_repas_restants_comme_sautes), Modifier.testTag("skipRemaining"), kind = ButtonKind.Calm) { Haptics.reject(view); logger.skipRemaining(day) }
                NoteText(stringResource(R.string.les_ingredients_des_repas_sautes_restent_dans), Modifier.padding(horizontal = 4.dp))
            }
        }
    }
}

/** Ligne d'un repas : ses aliments, son nom, son état, son rond à cocher ; appui long pour une part ou « sauté ». */
@Composable
private fun MealRow(
    meal: MealEntity, access: DayAccess, allergies: List<String>, zooms: Boolean, open: () -> Unit, replace: () -> Unit, set: (MealStatus, Double?) -> Unit,
) {
    var menu by remember { mutableStateOf(false) }
    val state = when (meal.status) {
        MealStatus.EATEN -> meal.eatenFraction?.let { fractionText(it) } ?: stringResource(R.string.mange_8e1d)
        MealStatus.SKIPPED -> stringResource(R.string.saute)
        MealStatus.PLANNED -> listOfNotNull(meal.time, mealTypeLabel(meal.type)).joinToString(" · ")
    }
    Box(if (zooms) Modifier.zoom("meal-${meal.id}", 22.dp) else Modifier) {
        Row(Modifier.fillMaxWidth().heightIn(min = 74.dp).padding(vertical = 9.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(
                Modifier.weight(1f).graphicsLayer { alpha = if (meal.status == MealStatus.SKIPPED) 0.6f else 1f }
                    .tap(pressed = 0.98f, onLongClick = if (access.logs) ({ menu = true }) else null, onClick = open).testTag("mealRow-${meal.name}"),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(13.dp),
            ) {
                MealArtTile(meal.type, meal.arts(2))
                Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                    Text(meal.name, style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink, textDecoration = if (meal.status == MealStatus.SKIPPED) TextDecoration.LineThrough else null)
                    Text("$state · ${Format.kcal(if (meal.status == MealStatus.EATEN) meal.eatenMacros.kcal else meal.kcal)}", style = Type.note(), color = Theme.palette.muted)
                }
                if (AllergyGuard.conflict(meal.dto, allergies) != null) Ico("alert", 20.dp, tint = Theme.palette.tomatoInk, label = stringResource(R.string.allergene_possible_c087))
            }
            if (access.logs) Box(
                Modifier.offset(x = 8.dp).size(44.dp)
                    .tap(label = if (meal.status == MealStatus.PLANNED) stringResource(R.string.mange_3dab, meal.name) else stringResource(R.string.remettre_a_prevu_2ac5, meal.name)) {
                        set(if (meal.status == MealStatus.PLANNED) MealStatus.EATEN else MealStatus.PLANNED, null)
                    }.testTag("toggle-${meal.name}"),
                contentAlignment = Alignment.Center,
            ) {
                Box(Modifier.feedbackOn(meal.status, Theme.palette.check) { when (it) { MealStatus.EATEN -> Feedback.BURST; MealStatus.SKIPPED -> Feedback.SHAKE; else -> null } }) {
                    if (meal.status == MealStatus.SKIPPED) Box(Modifier.size(28.dp).background(Theme.palette.well, CircleShape), contentAlignment = Alignment.Center) { CapFont(1f) { Ico("x", 16.dp, tint = Theme.palette.muted) } }
                    else CheckCircle(meal.status == MealStatus.EATEN)
                }
            }
        }
        DropdownMenu(menu, { menu = false }, containerColor = Theme.palette.card, shape = RoundedCornerShape(22.dp)) {
            @Composable fun item(text: String, tag: String? = null, run: () -> Unit) =
                DropdownMenuItem({ Text(text, style = Type.body(FontWeight.Medium), color = Theme.palette.ink) }, { menu = false; run() }, if (tag != null) Modifier.testTag(tag) else Modifier)
            for (fraction in listOf(1.0, 0.75, 0.5, 0.25)) item(fractionText(fraction)) { set(MealStatus.EATEN, fraction) }
            item(stringResource(R.string.saute)) { set(MealStatus.SKIPPED, null) }
            if (meal.status != MealStatus.PLANNED) item(stringResource(R.string.remettre_a_prevu_3d78)) { set(MealStatus.PLANNED, null) }
            if (access.isEditable) {
                HorizontalDivider(color = Theme.palette.line)
                item(stringResource(R.string.remplacer_ce_repas), "replaceMealRow", replace)
            }
        }
    }
}

/** Écarts d'un jour : ce qui n'était pas prévu. Carte carrée à côté de l'eau, ligne large un jour à venir. */
@Composable
fun ExtrasCard(day: DayWithMeals, today: LocalDate, square: Boolean, add: () -> Unit, open: () -> Unit) {
    val extras = day.extras
    val kcal = extras.sumOf { it.kcal }
    val tint = Theme.palette.budget
    val touch = if (extras.isEmpty()) add else open
    if (square) Column(Modifier.fillMaxWidth().background(tint.soft, RoundedCornerShape(26.dp)).padding(16.dp)) {
        Column(Modifier.fillMaxWidth().tap(pressed = 0.98f, onClick = touch).testTag("openExtras"), Arrangement.spacedBy(4.dp)) {
            Text(stringResource(R.string.ecarts), Modifier.semantics { heading() }, style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink)
            if (extras.isEmpty()) Text(if (day.day.day == today) stringResource(R.string.hors_planning_rien_aujourd_hui) else stringResource(R.string.hors_planning_rien_ce_jour), style = Type.note(), color = tint.ink)
            else {
                RollingText(Format.kcal(kcal), Type.display(26).copy(color = Theme.palette.ink))
                Text(extras.joinToString(", ") { it.name }, style = Type.note(), color = tint.ink, maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            }
        }
        Spacer(Modifier.weight(1f))
        Box(Modifier.fillMaxWidth().offset(y = (-4).dp), contentAlignment = Alignment.CenterEnd) { FoodImage(extras.lastOrNull()?.let { FoodArt.match(it.name) } ?: "chocolat", 54.dp, Modifier.sway()) }
        MarketButton(stringResource(R.string.ajouter), Modifier.testTag("addExtra"), icon = "plus", kind = ButtonKind.Tinted(tint), small = true, onClick = add)
    } else Row(
        Modifier.fillMaxWidth().tap(pressed = 0.98f, onClick = touch).testTag("addExtra").background(tint.soft, RoundedCornerShape(26.dp)).padding(16.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(13.dp),
    ) {
        FoodImage("chocolat", 42.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Text(if (extras.isEmpty()) stringResource(R.string.ajouter_un_ecart) else stringResource(R.string.ecarts), style = Type.body(FontWeight.Bold), color = Theme.palette.ink)
            Text(if (extras.isEmpty()) stringResource(R.string.prevu_hors_planning_ce_jour_la) else "${Format.kcal(kcal)} · ${extras.joinToString(", ") { it.name }}", style = Type.note(), color = tint.ink)
        }
        Ico(if (extras.isEmpty()) "plus" else "right", 20.dp, tint = Theme.palette.ink)
    }
}

/** « Écarts de mardi » : total, liste à supprimer, ajout. */
@Composable
fun ExtrasSheet(day: DayWithMeals, delete: (ExtraEntity) -> Unit, add: () -> Unit) {
    val kcal = day.extras.sumOf { it.kcal }
    val tint = Theme.palette.budget
    SheetPage(stringResource(R.string.ecarts_de, Format.weekdayName(day.day.day)), footer = {
        MarketButton(stringResource(R.string.ajouter_un_ecart), Modifier.testTag("addExtraFromList"), icon = "plus", onClick = add)
    }) {
        SoftCard(tint) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(buildAnnotatedString {
                    withStyle(Type.display(46).toSpanStyle().copy(color = Theme.palette.ink)) { append(Format.number(kcal, 0)) }
                    append(" ")
                    withStyle(SpanStyle(color = tint.ink)) { append(stringResource(R.string.kcal_hors_planning)) }
                }, Modifier.weight(1f), style = Type.body())
                FoodImage("chocolat", 64.dp, Modifier.sway())
            }
        }
        if (day.extras.isNotEmpty()) RowCard {
            day.extras.forEach { extra ->
                MarketRow(extra.name, detail = extra.quantityLabel, leading = { FoodImage(FoodArt.match(extra.name) ?: "plat", 40.dp) }) {
                    Text(Format.kcal(extra.kcal), style = Type.sub(FontWeight.Bold), color = Theme.palette.ink)
                    RoundButton(stringResource(R.string.supprimer_d144, extra.name), "trash", Modifier.offset(x = 10.dp).testTag("deleteExtra"), RoundKind.CLEAR, tint = Theme.palette.tomatoInk, iconSize = 20.dp) { delete(extra) }
                }
            }
        }
    }
}
