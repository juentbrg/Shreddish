package app.shreddish.ui.week

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Cookie
import androidx.compose.material.icons.outlined.DinnerDining
import androidx.compose.material.icons.outlined.FreeBreakfast
import androidx.compose.material.icons.outlined.LunchDining
import androidx.compose.material.icons.outlined.MoreVert
import androidx.compose.material.icons.outlined.Restaurant
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material.icons.outlined.OutdoorGrill
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Cancel
import androidx.compose.foundation.combinedClickable
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MealType
import app.shreddish.core.NutritionTargets
import app.shreddish.core.Totals
import app.shreddish.data.DayWithMeals
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.Card
import app.shreddish.ui.Format
import app.shreddish.ui.PillButton
import app.shreddish.ui.theme.Theme
import java.time.LocalDate

/** Actions de l'onglet Semaine. `plan` : ouvre « Planifier » à partir d'un jour. */
class WeekActions(
    val plan: (LocalDate) -> Unit,
    val delete: (String) -> Unit,
    val openMeal: (Long) -> Unit = {},
    val replaceMeal: (Long) -> Unit = {},
    val regenerateDay: (Long) -> Unit = {},
    val undo: () -> Unit = {},
    val dismissUndo: () -> Unit = {},
    val openPrep: (String, Int?) -> Unit = { _, _ -> },
    /** « Réduire le coût » (spec 027) d'un planning. */
    val reduceCost: (String) -> Unit = {},
    /** Courses au-dessus du plafond, vues à chaque ouverture et pas seulement après la génération. */
    val overCeiling: suspend (PlanWithDays) -> String? = { null },
)

/** Données de la journée affichée en plus du planning. */
class DayExtras(
    val allergies: List<String> = emptyList(), val undoable: app.shreddish.ReplacedMeal? = null, val portions: Double = 1.0,
    val canReduceCost: Boolean = false,
)

/** Onglet Semaine (portage de `WeekView` iOS) : planning du jour et de la semaine, ou invitation à planifier. */
@Composable
fun WeekScreen(
    plans: List<PlanWithDays>, today: LocalDate, hasKey: Boolean, busy: Boolean, warning: String?, actions: WeekActions,
    extras: DayExtras = DayExtras(),
) {
    val focus = app.shreddish.data.PlanStore.focusPlan(plans, today)
    val hasPlanAhead = plans.any { !it.endDay.isBefore(today) }
    var menu by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.ma_semaine), style = MaterialTheme.typography.headlineMedium, color = Theme.palette.ink, modifier = Modifier.weight(1f))
            if (plans.isNotEmpty()) {
                Box {
                    IconButton(onClick = { menu = true }, modifier = Modifier.testTag("weekMenu")) {
                        Icon(Icons.Outlined.MoreVert, stringResource(R.string.options), tint = Theme.palette.ink)
                    }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.planifier_une_semaine)) },
                            enabled = !busy && hasKey,
                            onClick = { menu = false; actions.plan(today) },
                            modifier = Modifier.testTag("newWeek"),
                        )
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.supprimer_ce_planning_3f7c), color = Theme.palette.tomatoInk) },
                            enabled = !busy && focus != null,
                            onClick = { menu = false; confirmDelete = true },
                            modifier = Modifier.testTag("deletePlan"),
                        )
                    }
                }
            }
        }
        if (focus != null && hasPlanAhead) {
            PlanContent(focus, today, warning, busy, actions, extras, planNext = if (hasKey && !busy && focus.plan.id == plans.maxByOrNull { it.plan.startDayKey }?.plan?.id) {
                { actions.plan(focus.endDay.plusDays(1)) }
            } else null)
        } else {
            // Action remise à plus tard (hors ligne) : dite aussi sans planning à l'écran.
            warning?.let { Box(Modifier.padding(horizontal = 20.dp, vertical = 8.dp)) { WarningBanner(it) } }
            EmptyState(plans.isEmpty(), hasKey, busy) { actions.plan(today) }
        }
    }
    if (confirmDelete && focus != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(stringResource(R.string.supprimer_ce_planning_dcc8)) },
            text = { Text(stringResource(R.string.repas_courses_et_journal_de_ces_jours)) },
            confirmButton = {
                TextButton(onClick = { confirmDelete = false; actions.delete(focus.plan.id) }) {
                    Text(stringResource(R.string.supprimer_le_planning), color = Theme.palette.tomatoInk)
                }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

@Composable
private fun EmptyState(noPlan: Boolean, hasKey: Boolean, busy: Boolean, plan: () -> Unit) {
    Column(
        Modifier.fillMaxSize().padding(32.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(Icons.Outlined.Restaurant, null, tint = Theme.palette.muted, modifier = Modifier.size(44.dp))
        Spacer(Modifier.height(12.dp))
        Text(
            stringResource(if (noPlan) R.string.pas_encore_de_planning else R.string.ta_semaine_est_terminee),
            style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink, textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(6.dp))
        Text(
            stringResource(
                when {
                    !hasKey -> R.string.android_missing_api_key
                    noPlan -> R.string.t_7_jours_de_repas_simples_cales_sur
                    else -> R.string.plus_aucun_repas_prevu_a_partir_d
                },
            ),
            style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted, textAlign = TextAlign.Center,
            modifier = if (hasKey) Modifier else Modifier.testTag("missingAPIKey"),
        )
        if (hasKey) {
            Spacer(Modifier.height(20.dp))
            PillButton(stringResource(R.string.planifier_ma_semaine), Modifier.widthIn(max = 280.dp).testTag("generateWeek"), enabled = !busy, onClick = plan)
        }
    }
}

@Composable
private fun PlanContent(plan: PlanWithDays, today: LocalDate, warning: String?, busy: Boolean, actions: WeekActions, extras: DayExtras, planNext: (() -> Unit)?) {
    var toReplace by remember { mutableStateOf<MealEntity?>(null) }
    var selectedOffset by rememberSaveable(plan.plan.id) { mutableStateOf<Int?>(null) }
    val days = plan.days
    val selected = days.firstOrNull { it.day.offset == (selectedOffset ?: days.firstOrNull { d -> d.day.day == today }?.day?.offset ?: 0) } ?: days.firstOrNull()
    val targets = plan.plan.targets
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        WeekHeader(plan, today)
        val overCeiling by androidx.compose.runtime.produceState<String?>(null, plan, busy) { value = actions.overCeiling(plan) }
        if (plan.plan.isCurrent && warning != null) {
            WarningBanner(warning, if (extras.canReduceCost && !busy) ({ actions.reduceCost(plan.plan.id) }) else null)
        } else overCeiling?.let { WarningBanner(it, if (!busy) ({ actions.reduceCost(plan.plan.id) }) else null) }
        DayStrip(days, selected?.day?.offset, today) { selectedOffset = it }
        selected?.let { day ->
            DayHero(day, targets)
            for (session in plan.plan.prepSessions.filter { it.dayOffset == day.day.offset }) {
                PrepSessionBanner(session, plan.days.flatMap { it.meals }.count { it.prepSessionRef == session.index }, day.day.day == today) {
                    actions.openPrep(plan.plan.id, session.index)
                }
            }
            extras.undoable?.takeIf { u -> u.dayId == day.day.id && day.meals.any { it.id == u.replacementId } }?.let {
                app.shreddish.ui.meal.UndoReplacementCard(it.previous.name, actions.undo, actions.dismissUndo)
            }
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                SectionTitle(
                    stringResource(R.string.au_menu),
                    if (extras.portions == 1.0) stringResource(R.string.la_journee, Format.cost(day.plannedCostEur))
                    else stringResource(R.string.pour_le_foyer, Format.cost(day.plannedCostEur * extras.portions)),
                )
                day.meals.forEach { meal ->
                    MealCard(meal, extras.allergies, onClick = { actions.openMeal(meal.id) }, onLongClick = if (plan.plan.isCurrent) ({ toReplace = meal }) else null)
                }
            }
            if (plan.plan.isCurrent) {
                androidx.compose.material3.OutlinedButton(
                    onClick = { actions.regenerateDay(day.day.id) }, enabled = !busy, shape = RoundedCornerShape(50),
                    modifier = Modifier.fillMaxWidth().testTag("regenerateDay"),
                ) { Text(stringResource(R.string.regenerer_cette_journee_92eb), color = Theme.palette.ink, modifier = Modifier.padding(vertical = 8.dp)) }
            }
        }
        WeekCard(plan, targets) { actions.openPrep(plan.plan.id, null) }
        toReplace?.let { meal ->
            AlertDialog(
                onDismissRequest = { toReplace = null },
                title = { Text(stringResource(R.string.remplacer_ce_repas_46da)) },
                text = { Text(stringResource(R.string.et_sa_recette_seront_remplaces_par_une, meal.name)) },
                confirmButton = { TextButton(onClick = { toReplace = null; actions.replaceMeal(meal.id) }) { Text(stringResource(R.string.remplacer), color = Theme.palette.tomatoInk) } },
                dismissButton = { TextButton(onClick = { toReplace = null }) { Text(stringResource(R.string.annuler)) } },
            )
        }
        planNext?.let {
            PillButton(
                stringResource(R.string.planifier_la_suite) + " · " + stringResource(R.string.des_le, Format.weekdayLong(plan.endDay.plusDays(1))),
                Modifier.testTag("planNextWeek"), onClick = it,
            )
        }
    }
}

@Composable
private fun WeekHeader(plan: PlanWithDays, today: LocalDate) {
    val status = when {
        plan.contains(today) -> R.string.semaine_en_cours
        plan.plan.startDay.isAfter(today) -> R.string.semaine_a_venir
        else -> R.string.semaine_passee
    }
    Column(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(50)).padding(vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            stringResource(status), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
            color = if (plan.contains(today)) Theme.palette.accent else Theme.palette.muted, modifier = Modifier.testTag("weekStatus"),
        )
        Text("${Format.shortDate(plan.plan.startDay)} → ${Format.shortDate(plan.endDay)}", style = MaterialTheme.typography.titleSmall, color = Theme.palette.ink)
    }
}

@Composable
private fun WarningBanner(text: String, reduceCost: (() -> Unit)? = null) {
    Column(
        Modifier.fillMaxWidth().background(Theme.palette.tomatoSoft, RoundedCornerShape(16.dp)).padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Outlined.WarningAmber, null, tint = Theme.palette.tomatoInk)
            Text(text, style = MaterialTheme.typography.bodyMedium, color = Theme.palette.tomatoInk, modifier = Modifier.testTag("warningBanner"))
        }
        reduceCost?.let {
            TextButton(onClick = it, modifier = Modifier.align(Alignment.End).testTag("reduceCost")) {
                Text(stringResource(R.string.reduire_le_cout), color = Theme.palette.tomatoInk, fontWeight = FontWeight.Bold)
            }
        }
    }
}

@Composable
fun SectionTitle(title: String, trailing: String? = null) {
    Row(verticalAlignment = Alignment.Bottom) {
        Text(title, style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink, modifier = Modifier.weight(1f))
        trailing?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted) }
    }
}

/** Sélecteur des jours. */
@Composable
fun DayStrip(days: List<DayWithMeals>, selected: Int?, today: LocalDate, select: (Int) -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (day in days) {
            val isSelected = day.day.offset == selected
            val date = day.day.day
            Column(
                Modifier.weight(1f).heightIn(min = 60.dp).clip(RoundedCornerShape(16.dp))
                    .background(if (isSelected) Theme.palette.accent else Theme.palette.card)
                    .clickable { select(day.day.offset) }.padding(vertical = 8.dp).testTag("day-${day.day.offset}"),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                val ink = if (isSelected) Theme.palette.onAccent else Theme.palette.ink
                Text(Format.weekdayShort(date), style = MaterialTheme.typography.labelSmall, color = ink)
                Text("${date.dayOfMonth}", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = ink)
                Box(
                    Modifier.size(5.dp).background(
                        if (date == today) (if (isSelected) Theme.palette.onAccent else Theme.palette.accent) else Color.Transparent, CircleShape,
                    ),
                )
            }
        }
    }
}

/** Kcal prévues et macros face aux cibles (`DayHeroCard` iOS). */
@Composable
private fun DayHero(day: DayWithMeals, targets: NutritionTargets?) {
    val totals = day.plannedTotals
    val deviation = Totals.deviation(totals, (targets?.targetKcal ?: 0).toDouble())
    val off = Totals.isOffTarget(deviation)
    Column(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(26.dp)).padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f)) {
                Text(stringResource(R.string.prevu_ce_jour), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                Text(Format.kcal(totals.kcal), style = MaterialTheme.typography.displaySmall, color = Theme.palette.ink)
            }
            if (targets != null) {
                Text(
                    if (off) stringResource(R.string.hors_cible, Format.percent(deviation, signed = true)) else stringResource(R.string.dans_la_cible),
                    style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
                    color = if (off) Theme.palette.tomatoInk else Theme.palette.success,
                    modifier = Modifier.background(if (off) Theme.palette.tomatoSoft else Theme.palette.successSoft, RoundedCornerShape(12.dp))
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                )
            }
        }
        MacroSplit(totals.proteinG, totals.carbsG, totals.fatG)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            MacroTile(stringResource(R.string.proteines_3171), totals.proteinG, targets?.proteinG, Theme.palette.proteinSoft, Theme.palette.proteinInk)
            MacroTile(stringResource(R.string.glucides_5e60), totals.carbsG, targets?.carbsG, Theme.palette.carbsSoft, Theme.palette.carbsInk)
            MacroTile(stringResource(R.string.lipides_ad09), totals.fatG, targets?.fatG, Theme.palette.fatSoft, Theme.palette.fatInk)
        }
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.MacroTile(title: String, value: Double, target: Int?, soft: Color, ink: Color) {
    Column(Modifier.weight(1f).background(soft, RoundedCornerShape(14.dp)).padding(10.dp)) {
        Text(title, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = ink)
        Text(Format.grams(value), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
        target?.let { Text(stringResource(R.string.cible_89ab, it), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted) }
    }
}

/** Répartition des calories entre protéines, glucides et lipides. */
@Composable
private fun MacroSplit(proteinG: Double, carbsG: Double, fatG: Double) {
    val parts = listOf(proteinG * 4 to Theme.palette.proteinBar, carbsG * 4 to Theme.palette.carbsBar, fatG * 9 to Theme.palette.fatBar)
    val total = maxOf(parts.sumOf { it.first }, 1.0)
    Row(Modifier.fillMaxWidth().height(8.dp), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        for ((value, color) in parts) if (value > 0) Box(Modifier.weight((value / total).toFloat()).fillMaxSize().background(color, RoundedCornerShape(50)))
    }
}

private data class TileStyle(val icon: ImageVector, val soft: @Composable () -> Color, val ink: @Composable () -> Color)

private fun tile(type: MealType) = when (type) {
    MealType.BREAKFAST -> TileStyle(Icons.Outlined.FreeBreakfast, { Theme.palette.carbsSoft }, { Theme.palette.carbsInk })
    MealType.LUNCH -> TileStyle(Icons.Outlined.LunchDining, { Theme.palette.successSoft }, { Theme.palette.success })
    MealType.SNACK -> TileStyle(Icons.Outlined.Cookie, { Theme.palette.proteinSoft }, { Theme.palette.proteinInk })
    MealType.DINNER -> TileStyle(Icons.Outlined.DinnerDining, { Theme.palette.fatSoft }, { Theme.palette.fatInk })
}

@Composable
fun mealTypeLabel(type: MealType) = stringResource(
    when (type) {
        MealType.BREAKFAST -> R.string.petit_dejeuner
        MealType.LUNCH -> R.string.dejeuner
        MealType.SNACK -> R.string.collation_71fd
        MealType.DINNER -> R.string.diner
    },
)

@Composable
fun MealTile(type: MealType, size: Int = 44) {
    val style = tile(type)
    Box(Modifier.size(size.dp).background(style.soft(), RoundedCornerShape(14.dp)), contentAlignment = Alignment.Center) {
        Icon(style.icon, null, tint = style.ink(), modifier = Modifier.size((size * 0.5).dp))
    }
}

/** Carte d'un repas : icône, heure, nom, kcal, durée, coût ; allergène possible, mangé ou sauté. */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun MealCard(meal: MealEntity, allergies: List<String> = emptyList(), onClick: () -> Unit = {}, onLongClick: (() -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(Theme.palette.card).combinedClickable(onClick = onClick, onLongClick = onLongClick)
            .padding(10.dp).testTag("meal"),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        MealTile(meal.type)
        Column(Modifier.weight(1f)) {
            Text(
                listOfNotNull(meal.time, mealTypeLabel(meal.type)).joinToString(" · "),
                style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = tile(meal.type).ink(),
            )
            Text(
                meal.name, style = MaterialTheme.typography.titleSmall,
                color = if (meal.status == app.shreddish.core.MealStatus.SKIPPED) Theme.palette.muted else Theme.palette.ink,
                textDecoration = if (meal.status == app.shreddish.core.MealStatus.SKIPPED) androidx.compose.ui.text.style.TextDecoration.LineThrough else null,
            )
            Text(
                "${Format.kcal(meal.kcal)} · ${meal.prepMinutes} min · ${Format.cost(meal.costEur)}",
                style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted,
            )
        }
        if (app.shreddish.core.AllergyGuard.conflict(meal.dto, allergies) != null) {
            Icon(Icons.Outlined.WarningAmber, stringResource(R.string.allergene_possible_c087), tint = Theme.palette.tomato)
        }
        when (meal.status) {
            app.shreddish.core.MealStatus.EATEN -> Icon(Icons.Outlined.CheckCircle, stringResource(R.string.mange_8e1d), tint = Theme.palette.success)
            app.shreddish.core.MealStatus.SKIPPED -> Icon(Icons.Outlined.Cancel, stringResource(R.string.saute), tint = Theme.palette.muted)
            app.shreddish.core.MealStatus.PLANNED -> Unit
        }
    }
}

/** Carte de la semaine : cible par jour et ticket estimé (paquets entiers, comme l'onglet Courses). */
@Composable
private fun WeekCard(plan: PlanWithDays, targets: NutritionTargets?, openPrep: () -> Unit) {
    val checkout = remember(plan) {
        val lines = app.shreddish.core.ShoppingListBuilder.buildFromDays(plan.days.map { it.dto }, pantry = plan.plan.pantry)
        app.shreddish.core.ShoppingListBuilder.summary(lines).checkoutEur
    }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        SectionTitle(stringResource(R.string.la_semaine), "${Format.shortDate(plan.plan.startDay)} → ${Format.shortDate(plan.endDay)}")
        Card(padding = 16) {
            Row {
                if (targets != null) {
                    Stat(stringResource(R.string.cible_par_jour_5e06), Format.kcal(targets.targetKcal.toDouble()),
                        stringResource(R.string.p_g_l_2d0c, targets.proteinG, targets.carbsG, targets.fatG))
                }
                Spacer(Modifier.width(14.dp))
                Stat(stringResource(R.string.ticket_estime), Format.cost(checkout), null)
            }
            val sessions = plan.plan.prepSessions
            if (sessions.isNotEmpty()) {
                androidx.compose.material3.HorizontalDivider(color = Theme.palette.line)
                Row(Modifier.fillMaxWidth().clickable(onClick = openPrep).padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(Modifier.size(32.dp).background(Theme.palette.wheat, RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
                        Icon(Icons.Outlined.OutdoorGrill, null, tint = Theme.palette.wheatInk, modifier = Modifier.size(18.dp))
                    }
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(R.string.batch_cooking_31e9), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
                        Text(sessions.map { session ->
                            val count = plan.days.flatMap { it.meals }.count { it.prepSessionRef == session.index }
                            stringResource(R.string.repas_3e8b, Format.capitalizedFirst(Format.weekdayShort(plan.plan.startDay.plusDays(session.dayOffset.toLong())).lowercase()), count)
                        }.joinToString(" · "), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
                    }
                }
            }
        }
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.Stat(title: String, value: String, detail: String?) {
    Column(Modifier.weight(1f)) {
        Text(title, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        Text(value, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.ExtraBold, color = Theme.palette.ink, maxLines = 1)
        detail?.let { Text(it, style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted) }
    }
}
