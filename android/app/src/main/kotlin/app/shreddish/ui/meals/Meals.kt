package app.shreddish.ui.meals

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.BarChart
import androidx.compose.material.icons.outlined.EditCalendar
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MealStatus
import app.shreddish.core.NutritionTargets
import app.shreddish.data.DayWithMeals
import app.shreddish.data.FreeExtraEntity
import app.shreddish.data.PlanStore
import app.shreddish.data.PlanWithDays
import app.shreddish.data.key
import app.shreddish.ui.CircleButton
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.IOSSegmented
import app.shreddish.ui.LargeTitleLayout
import app.shreddish.ui.LocalBottomInset
import app.shreddish.ui.PillButton
import app.shreddish.ui.cascadeIn
import app.shreddish.ui.journal.DayExtrasCard
import app.shreddish.ui.journal.HydrationCard
import app.shreddish.ui.journal.HydrationUi
import app.shreddish.ui.journal.JournalActions
import app.shreddish.ui.journal.JournalDayStrip
import app.shreddish.ui.journal.JournalHero
import app.shreddish.ui.journal.TrackedMeals
import app.shreddish.ui.rememberTabScrollState
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.week.DayExtras
import app.shreddish.ui.week.DayHero
import app.shreddish.ui.week.DayMenu
import app.shreddish.ui.week.DayNotices
import app.shreddish.ui.week.EmptyState
import app.shreddish.ui.week.PlanBanners
import app.shreddish.ui.week.RegenerateDayButton
import app.shreddish.ui.week.ReplaceMealSheet
import app.shreddish.ui.week.WarningBanner
import app.shreddish.ui.week.WeekActions
import app.shreddish.ui.week.WeekCard
import app.shreddish.ui.week.WeekNavigator
import app.shreddish.ui.week.dayCost
import java.time.LocalDate

/** Vue de l'onglet Repas : un jour à suivre, ou la semaine d'un coup d'œil. */
enum class MealsMode { DAY, WEEK }

/** Vue et jour choisis dans l'onglet Repas, et avec ce jour la semaine affichée ; `null` : aujourd'hui. */
class MealsState(mode: MealsMode = MealsMode.DAY, dayKey: Int? = null) {
    var mode by mutableStateOf(mode)
    var dayKey by mutableStateOf(dayKey)

    fun showToday() { mode = MealsMode.DAY; dayKey = null }
    fun showDay(key: Int) { mode = MealsMode.DAY; dayKey = key }

    /** Semaine : aujourd'hui si elle le contient, sinon son jour le plus proche (dernier si passée, premier si à venir). La vue ne change pas. */
    fun showWeek(plan: PlanWithDays, today: LocalDate) {
        dayKey = when {
            plan.contains(today) -> null
            plan.plan.startDay.isAfter(today) -> plan.plan.startDayKey
            else -> plan.days.maxOfOrNull { it.day.dayKey }
        }
    }

    companion object {
        val Saver = listSaver<MealsState, Any?>(save = { listOf(it.mode.name, it.dayKey) }, restore = { MealsState(MealsMode.valueOf(it[0] as String), it[1] as Int?) })
    }
}

/** Nouveau jour : retour à aujourd'hui, choix d'un autre jour ou d'une autre semaine oublié. */
@Composable
fun rememberMealsState(today: LocalDate): MealsState = rememberSaveable(today, saver = MealsState.Saver) { MealsState() }

/**
 * Onglet Repas (2026-12-27, FR-018f ; `MealsView` iOS) : anciens onglets Semaine et Journal réunis. Jour : repas à cocher,
 * eau, écarts, remplacement ; 7 jours en arrière au plus, aujourd'hui même sans planning (FR-018c, FR-018e), lecture seule
 * avant. Semaine : ses jours d'un coup d'œil, chiffres et suite. Même barre de semaine dans les deux vues. `plans` : tous les plannings ; `targets` :
 * cibles d'un jour sans planning.
 */
@Composable
fun MealsScreen(
    plans: List<PlanWithDays>, freeExtras: List<FreeExtraEntity>, today: LocalDate, targets: NutritionTargets?, hydration: HydrationUi?,
    hasKey: Boolean, busy: Boolean, warning: String?, actions: WeekActions, journal: JournalActions, state: MealsState = rememberMealsState(today),
    extras: DayExtras = DayExtras(),
    /** Astuce d'économie du jour (spec 027, FR-2716). */
    tip: @Composable () -> Unit = {},
) {
    val active = plans.filter { it.plan.isCurrent }.sortedBy { it.plan.startDayKey }
    val weeks = remember(plans) { PlanStore.browsableWeeks(active, plans.filter { !it.plan.isCurrent }) }
    val days = remember(plans, freeExtras, today) { PlanStore.journalDays(plans, freeExtras, today) }
    // Jour par défaut : aujourd'hui, sinon le premier jour à venir (spec 006), sinon le dernier jour passé.
    val selected: Pair<DayWithMeals, PlanWithDays?>? = days.firstOrNull { it.first.day.dayKey == state.dayKey }
        // Jour d'une semaine plus ancienne : lecture seule.
        ?: weeks.firstNotNullOfOrNull { week -> week.days.firstOrNull { it.day.dayKey == state.dayKey }?.let { it to week } }
        ?: days.firstOrNull { !it.first.day.day.isBefore(today) } ?: days.lastOrNull()
    val shown = selected?.let { PlanStore.weekOf(it.first.day.day, weeks) }
    val strip = shown?.let { PlanStore.stripDays(it, weeks, days) } ?: days
    val hasPlanAhead = active.any { !it.endDay.isBefore(today) }
    val inWeek = state.mode == MealsMode.WEEK && days.isNotEmpty()

    // Semaine choisie : aujourd'hui si elle le montre (jour libre après la dernière semaine compris).
    fun select(plan: PlanWithDays) {
        if (PlanStore.stripDays(plan, weeks, days).any { it.first.day.day == today }) state.dayKey = null else state.showWeek(plan, today)
    }
    // Planning à montrer, sauf si le jour choisi en fait déjà partie.
    fun show(plan: PlanWithDays) {
        if (plan.days.none { it.day.dayKey == (state.dayKey ?: today.key) }) state.showWeek(plan, today)
    }
    // Planning visé par une alerte (budget, allergène, jour hors cible) : affiché avec son avertissement, dès qu'il est lu.
    val warned = extras.alertPlanId?.takeIf { id -> active.any { it.plan.id == id } }
    LaunchedEffect(warned) { active.firstOrNull { it.plan.id == warned }?.let(::show) }
    // Rien de prévu aujourd'hui : la semaine créée est montrée, plutôt qu'un jour vide.
    val activeIds = active.map { it.plan.id }
    var knownIds by rememberSaveable { mutableStateOf(ArrayList(activeIds)) }
    LaunchedEffect(activeIds) {
        val created = active.firstOrNull { it.plan.id !in knownIds }
        if (created != null && state.dayKey == null && active.none { it.contains(today) }) show(created)
        knownIds = ArrayList(activeIds)
    }

    var menu by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    // Identifiant gardé à la rotation : la feuille ouverte et ses envies restent.
    var toReplaceId by rememberSaveable { mutableStateOf<Long?>(null) }
    // « Planifier la suite » : seulement sous le dernier planning actif, s'il n'est pas terminé.
    val planNext: (() -> Unit)? = shown?.takeIf { hasKey && !busy && it.plan.id == active.lastOrNull()?.plan?.id && !it.endDay.isBefore(today) }
        ?.let { plan -> { actions.plan(plan.endDay.plusDays(1)) } }

    LargeTitleLayout(
        stringResource(R.string.repas_12ab),
        actions = {
            // Bilan de la semaine affichée (semaine finie pour un jour passé).
            val summary = if (inWeek) shown else selected?.second ?: shown
            if (summary != null) CircleButton(Icons.Outlined.BarChart, stringResource(R.string.bilan_de_la_semaine), Modifier.testTag("weeklySummary")) { journal.summary(summary.plan.id) }
            Box {
                CircleButton(Icons.Outlined.MoreHoriz, stringResource(R.string.options), Modifier.testTag("weekMenu")) { menu = true }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    if (active.isNotEmpty()) DropdownMenuItem(
                        text = { Text(stringResource(R.string.planifier_une_semaine)) }, enabled = !busy && hasKey,
                        onClick = { menu = false; actions.plan(today) }, modifier = Modifier.testTag("newWeek"),
                    )
                    // Partage et suppression : semaine affichée dans la barre.
                    if (active.isNotEmpty() && shown != null) DropdownMenuItem(
                        text = { Text(stringResource(R.string.partager)) },
                        onClick = { menu = false; actions.share(shown) }, modifier = Modifier.testTag("shareWeek"),
                    )
                    DropdownMenuItem(
                        text = { Text(stringResource(R.string.historique)) },
                        onClick = { menu = false; actions.history() }, modifier = Modifier.testTag("history"),
                    )
                    // Action destructive toujours en dernier.
                    if (active.isNotEmpty() && shown != null) DropdownMenuItem(
                        text = { Text(stringResource(R.string.supprimer_1acf), color = Theme.palette.tomatoInk) }, enabled = !busy,
                        onClick = { menu = false; confirmDelete = true }, modifier = Modifier.testTag("deletePlan"),
                    )
                }
            }
        },
        // Choix de la vue et sélecteur de semaine épinglés sous le titre.
        pinned = {
            if (days.isNotEmpty()) IOSSegmented(
                state.mode, MealsMode.entries, { stringResource(if (it == MealsMode.DAY) R.string.jour_240c else R.string.semaine_3370) },
                Modifier.padding(horizontal = 20.dp).padding(top = 4.dp, bottom = 10.dp).testTag("mealsMode"),
            ) { state.mode = it }
            if (days.isNotEmpty() && shown != null) WeekNavigator(weeks, shown, today, planNext, Modifier.padding(horizontal = 20.dp).padding(bottom = 8.dp)) { id ->
                weeks.firstOrNull { it.plan.id == id }?.let(::select)
            }
        },
    ) { scroll ->
        val page = Modifier.padding(horizontal = 20.dp).padding(bottom = 24.dp + LocalBottomInset.current)
        // Balayage horizontal : semaine précédente (vers la droite) ou suivante (vers la gauche).
        val index = weeks.indexOfFirst { it.plan.id == shown?.plan?.id }
        val swipe = Modifier.pointerInput(shown?.plan?.id, weeks.size) {
            var dx = 0f
            detectHorizontalDragGestures(onDragStart = { dx = 0f }, onDragEnd = {
                val target = if (dx < 0) index + 1 else index - 1
                if (kotlin.math.abs(dx) > 80 * density && index >= 0 && target in weeks.indices) select(weeks[target])
            }) { _, amount -> dx += amount }
        }
        when {
            // Jamais de planning : invitation à planifier ; l'eau se suit quand même (spec 034).
            days.isEmpty() -> Column(scroll.fillMaxSize().verticalScroll(rememberTabScrollState()).then(page), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                // Action remise à plus tard (hors ligne) : dite aussi sans planning à l'écran.
                warning?.let { WarningBanner(it) }
                if (hydration != null) HydrationCard(today, today, hydration)
                EmptyState(true, hasKey, busy, Modifier.fillMaxWidth().padding(vertical = 48.dp)) { actions.plan(today) }
            }
            inWeek && shown != null -> {
                Box(scroll.fillMaxSize().then(swipe)) {
                    key(shown.plan.id) {
                        Column(Modifier.fillMaxSize().verticalScroll(rememberTabScrollState()).then(page), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                            PlanBanners(shown, warning, busy, actions, extras, tip)
                            if (!hasPlanAhead) PlanPrompt(hasKey, busy) { actions.plan(today) }
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                shown.days.forEachIndexed { i, day ->
                                    WeekDayRow(day, today, Modifier.cascadeIn(i)) {
                                        state.showDay(day.day.dayKey)
                                    }
                                }
                            }
                            WeekCard(shown, shown.plan.targets, actions) { actions.openPrep(shown.plan.id, null) }
                            planNext?.let {
                                PillButton(
                                    stringResource(R.string.planifier_la_suite), Modifier.testTag("planNextWeek"), icon = Icons.Outlined.EditCalendar,
                                    subtitle = stringResource(R.string.des_le, Format.weekdayLong(shown.endDay.plusDays(1))), onClick = it,
                                )
                            }
                        }
                    }
                }
            }
            else -> Column(scroll.fillMaxSize().then(swipe).verticalScroll(rememberTabScrollState()).then(page), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                PlanBanners(selected?.second, warning, busy, actions, extras)
                JournalDayStrip(strip.map { it.first }, selected?.first?.day?.dayKey, today) { state.dayKey = it }
                if (!hasPlanAhead) PlanPrompt(hasKey, busy) { actions.plan(today) }
                selected?.let { (day, plan) ->
                    key(day.day.dayKey) { DayPage(day, plan, today, targets, hydration, busy, actions, journal, extras, logs = days.any { it.first.day.dayKey == day.day.dayKey }) { toReplaceId = it } }
                }
            }
        }
    }
    ReplaceMealSheet(toReplaceId?.let { id -> active.flatMap { it.days }.flatMap { it.meals }.firstOrNull { it.id == id } }, actions) { toReplaceId = null }
    if (confirmDelete && shown != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(stringResource(R.string.supprimer_ce_planning_dcc8)) },
            text = { Text(stringResource(R.string.repas_courses_et_journal_de_ces_jours)) },
            confirmButton = {
                TextButton(onClick = { confirmDelete = false; state.showToday(); actions.delete(shown.plan.id) }) {
                    Text(stringResource(R.string.supprimer_le_planning), color = app.shreddish.ui.destructiveColor())
                }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

/** Un jour : jusqu'à aujourd'hui, mangé face à la cible et repas à cocher ; à venir, ce qui est prévu. Écarts toujours. */
@Composable
private fun DayPage(
    day: DayWithMeals, plan: PlanWithDays?, today: LocalDate, targets: NutritionTargets?, hydration: HydrationUi?, busy: Boolean,
    actions: WeekActions, journal: JournalActions, extras: DayExtras, logs: Boolean, replace: (Long) -> Unit,
) {
    val date = day.day.day
    val tracked = logs && !date.isAfter(today)
    // Planning en cours, jour d'aujourd'hui ou à venir : remplacer, régénérer (jour passé : repas seulement cochés).
    val editable = plan?.plan?.isCurrent == true && !date.isBefore(today)
    if (tracked) {
        Box(Modifier.cascadeIn(0)) { JournalHero(day, if (plan != null) plan.plan.targets else targets, date == today, dayCost(day, extras)) }
        if (hydration != null) Box(Modifier.cascadeIn(0)) { HydrationCard(date, today, hydration) }
    } else Box(Modifier.cascadeIn(0)) { DayHero(day, plan?.plan?.targets) }
    if (plan != null) DayNotices(day, plan, today, actions, extras)
    // Jour à venir compris : un repas se saute ou se coche à l'avance.
    if (logs) TrackedMeals(day, today, extras.allergies, journal, actions.openMeal, if (editable) replace else null, dayCost(day, extras))
    // Semaine trop ancienne pour être cochée : lecture seule.
    else DayMenu(day, actions, extras, null)
    if (editable) RegenerateDayButton(day, busy, actions)
    if (logs) Box(Modifier.cascadeIn(day.meals.size + 1)) { DayExtrasCard(day, journal) }
}

/** Semaine terminée : planifier la suite, au-dessus du jour libre. */
@Composable
private fun PlanPrompt(hasKey: Boolean, busy: Boolean, plan: () -> Unit) {
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(22.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(stringResource(R.string.ta_semaine_est_terminee), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
            Text(
                stringResource(if (hasKey) R.string.plus_aucun_repas_prevu_a_partir_d else R.string.service_ia_momentanement_indisponible_reessaie_dans_un),
                if (hasKey) Modifier else Modifier.testTag("aiUnavailable"), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted,
            )
        }
        if (hasKey) PillButton(stringResource(R.string.planifier_une_semaine), Modifier.widthIn(max = 280.dp).testTag("generateWeek"), enabled = !busy, onClick = plan)
    }
}

/** Un jour de la vue semaine : date, plats, kcal prévues, repas cochés. */
@Composable
private fun WeekDayRow(day: DayWithMeals, today: LocalDate, modifier: Modifier, open: () -> Unit) {
    val date = day.day.day
    val isToday = date == today
    val logged = day.meals.count { it.status != MealStatus.PLANNED }
    Row(
        modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(Theme.palette.card).clickable(onClick = open).padding(12.dp).testTag("weekDay-${day.day.offset}"),
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        val spoken = Format.weekdayLong(date) + if (isToday) stringResource(R.string.aujourd_hui_f2c4) else ""
        Column(
            Modifier.width(44.dp).heightIn(min = 50.dp).background(if (isToday) Theme.palette.accent else Theme.palette.paper, RoundedCornerShape(14.dp))
                .padding(vertical = 6.dp).semantics(mergeDescendants = true) { contentDescription = spoken },
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            val ink = if (isToday) Theme.palette.onAccent else Theme.palette.ink
            FitText(Format.weekdayShort(date), MaterialTheme.typography.labelSmall, Modifier.padding(horizontal = 2.dp), color = ink, minScale = 0.5f)
            FitText("${date.dayOfMonth}", MaterialTheme.typography.titleMedium, Modifier.padding(horizontal = 2.dp), color = ink, fontWeight = FontWeight.Bold, minScale = 0.5f)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            for (meal in day.meals) {
                val skipped = meal.status == MealStatus.SKIPPED
                Text(
                    meal.name, style = MaterialTheme.typography.bodySmall, color = if (skipped) Theme.palette.muted else Theme.palette.ink,
                    textDecoration = if (skipped) TextDecoration.LineThrough else null,
                )
            }
            Row(Modifier.padding(top = 2.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(Format.kcal(day.plannedTotals.kcal), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.muted)
                if (logged > 0) Text(
                    "· " + stringResource(R.string.sur_coches, logged, day.meals.size), style = MaterialTheme.typography.labelMedium,
                    fontWeight = FontWeight.SemiBold, color = Theme.palette.success,
                )
            }
        }
        Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, Modifier.align(Alignment.CenterVertically), tint = Theme.palette.muted)
    }
}
