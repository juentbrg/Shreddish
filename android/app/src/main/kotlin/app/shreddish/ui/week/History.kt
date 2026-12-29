package app.shreddish.ui.week

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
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
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MealStatus
import app.shreddish.core.MealType
import app.shreddish.data.DayWithMeals
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.data.key
import app.shreddish.ui.Format
import app.shreddish.ui.cascadeIn
import app.shreddish.ui.journal.JournalActions
import app.shreddish.ui.market.*
import app.shreddish.ui.meals.DayAccess
import app.shreddish.ui.meals.DayMacros
import app.shreddish.ui.meals.DayMenu
import app.shreddish.ui.meals.DayPlate
import app.shreddish.ui.meals.JournalDayStrip
import app.shreddish.ui.meals.ServedMealCard
import app.shreddish.ui.meals.WeekCard
import app.shreddish.ui.meals.rememberDayLogger
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.LocalDate

/** Plannings précédents, consultables hors ligne (FR-013) : une carte par semaine, plats et chiffres clés (`PlanHistoryView`). */
@Composable
fun HistoryScreen(plans: List<PlanWithDays>, today: LocalDate, open: (String) -> Unit, delete: (String) -> Unit, back: () -> Unit) {
    var pending by rememberSaveable { mutableStateOf<String?>(null) }
    SubPage(
        stringResource(R.string.historique), back, subtitle = if (plans.isEmpty()) null else pluralStringResource(R.plurals.semaines_planifiees, plans.size, plans.size),
        tint = Theme.palette.plum, art = "bocal", spacing = 14.dp,
    ) {
        if (plans.isEmpty()) EmptyPlate(stringResource(R.string.pas_de_planning), stringResource(R.string.tes_semaines_passees_apparaitront_ici), Modifier.padding(top = 30.dp))
        plans.sortedByDescending { it.plan.createdAtMillis }.forEachIndexed { index, plan ->
            key(plan.plan.id) {
                HistoryCard(plan, today, Modifier.cascadeIn(minOf(index, 6)).tap(pressed = 0.97f, onLongClick = { pending = plan.plan.id }) { open(plan.plan.id) }.testTag("history-${plan.plan.id}"))
            }
        }
        if (plans.isNotEmpty()) NoteText(stringResource(R.string.appui_long_sur_une_semaine_pour_la), Modifier.fillMaxWidth(), align = TextAlign.Center)
    }
    pending?.let { id ->
        ConfirmSheet(
            Glyph.Food("panier"), stringResource(R.string.supprimer_ce_planning_dcc8), stringResource(R.string.repas_journal_et_courses_supprimes_irreversible), { pending = null },
            confirm = stringResource(R.string.supprimer_1acf), kind = ButtonKind.Danger, tag = "confirmDeletePlan",
        ) { delete(id) }
    }
}

/** Un plat principal par jour, déjeuners et dîners en alternance. */
private fun mainDishes(days: List<DayWithMeals>): List<MealEntity> = days.mapIndexedNotNull { index, day ->
    val mains = day.meals.filter { it.type == MealType.LUNCH || it.type == MealType.DINNER }
    if (mains.isEmpty()) day.meals.firstOrNull() else mains[index % mains.size]
}

/** Semaine : période, statut, plats principaux, kcal moyennes et repas mangés. */
@Composable
private fun HistoryCard(plan: PlanWithDays, today: LocalDate, modifier: Modifier) {
    val meals = plan.days.flatMap { it.meals }
    val eaten = meals.count { it.status == MealStatus.EATEN }
    val average = if (plan.days.isEmpty()) 0.0 else plan.days.sumOf { it.plannedTotals.kcal } / plan.days.size
    val dishes = remember(plan) { mainDishes(plan.days) }
    val names = dishes.joinToString { it.name }
    MarketCard(modifier, spacing = 14.dp) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(Format.shortRange(plan.plan.startDay, plan.endDay), Modifier.weight(1f), style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink)
            if (plan.plan.isCurrent && !plan.endDay.isBefore(today)) {
                val ahead = plan.plan.startDay.isAfter(today)
                Tag(if (ahead) stringResource(R.string.a_venir_5ae4) else stringResource(R.string.en_cours), tint = if (ahead) Theme.palette.plum else Theme.palette.leaf)
            }
        }
        Row(Modifier.fillMaxWidth().semantics { contentDescription = names }, Arrangement.SpaceBetween) {
            for (meal in dishes) Box(Modifier.size(40.dp).background(Theme.palette.of(meal.type).soft, CircleShape), contentAlignment = Alignment.Center) { FoodImage(meal.arts(1).firstOrNull() ?: "plat", 28.dp) }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            NoteText(stringResource(R.string.par_jour_ae61, Format.kcal(average)), Modifier.weight(1f))
            NoteText(if (plan.plan.prepSessions.isEmpty()) stringResource(R.string.sur_manges, eaten, meals.size) else stringResource(R.string.sur_manges_batch, eaten, meals.size), align = TextAlign.End)
        }
    }
}

/** Planning ouvert depuis l'historique (`WeekPlanList` iOS) : jours, assiette, menu et chiffres ; modifiable s'il est en cours. */
@Composable
fun HistoryPlanScreen(plan: PlanWithDays, today: LocalDate, busy: Boolean, actions: WeekActions, extras: DayExtras, back: () -> Unit) {
    var selected by rememberSaveable { mutableStateOf<Int?>(null) }
    var toReplace by rememberSaveable { mutableStateOf<Long?>(null) }
    val logger = rememberDayLogger(remember { JournalActions({ _, _, _ -> }, {}, {}, {}) })
    val day = plan.days.firstOrNull { it.day.dayKey == (selected ?: today.key) } ?: plan.days.firstOrNull()
    day?.let(logger::see)
    val served = day?.let { logger.servedMeal(it, today) }
    val status = when {
        plan.contains(today) -> stringResource(R.string.semaine_en_cours)
        plan.plan.startDay.isAfter(today) -> stringResource(R.string.semaine_a_venir)
        else -> stringResource(R.string.semaine_passee)
    }
    val period = Format.shortRange(plan.plan.startDay, plan.endDay)
    SubPage(
        day?.let { Format.capitalizedFirst(Format.weekdayLong(it.day.day)) } ?: period, back, subtitle = "$status · $period",
        tint = served?.let { Theme.palette.of(it.type) } ?: Theme.palette.budget,
    ) {
        JournalDayStrip(plan.days, day?.day?.dayKey, today) { selected = it }
        if (day != null) {
            val access = DayAccess(logs = false, isEditable = plan.plan.isCurrent && !day.day.day.isBefore(today))
            Column(verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                key(day.day.dayKey) { DayPlate(day, logger, today, plan.plan.targets, Modifier.padding(bottom = 12.dp)) }
                served?.let { ServedMealCard(day, it, logger, access, extras.allergies, isNext = false, open = actions.openMeal, replace = { toReplace = it.id }) {} }
                DayMacros(day, plan.plan.targets, today, Modifier.padding(top = 2.dp))
            }
            if (day.meals.isNotEmpty()) DayMenu(
                day, logger, today, access, extras.allergies, Format.cost(day.plannedCostEur * extras.portions), busy, served?.id, actions.openMeal, { toReplace = it },
            ) { actions.regenerateDay(day.day.id) }
        }
        WeekCard(plan, actions, opensShopping = false)
    }
    ReplaceMealSheet(toReplace?.let { id -> plan.days.flatMap { it.meals }.firstOrNull { it.id == id } }, actions) { toReplace = null }
}
