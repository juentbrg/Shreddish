package app.shreddish.ui.week

import app.shreddish.ui.zoom
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.material.icons.outlined.Autorenew
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.filled.Warning
import androidx.compose.ui.unit.sp
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.EditCalendar
import androidx.compose.material.icons.outlined.NightsStay
import androidx.compose.material.icons.outlined.LightMode
import androidx.compose.material.icons.outlined.WbTwilight
import app.shreddish.ui.cascadeIn
import app.shreddish.ui.pressScale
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
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.MonitorWeight
import androidx.compose.material.icons.outlined.Block
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.ui.input.pointer.pointerInput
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
import androidx.compose.runtime.collectAsState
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
    /** Autre idée de l'IA pour un repas selon les envies choisies (« Une envie particulière ? »). */
    val replaceMeal: (Long, List<app.shreddish.core.Craving>) -> Unit = { _, _ -> },
    /** Envies et recettes sauvegardées proposées à la place d'un repas, et choix (repas, recette). */
    val replaceOptions: suspend (Long) -> app.shreddish.ui.meal.ReplaceOptions = { app.shreddish.ui.meal.ReplaceOptions(emptyList(), emptyList()) },
    val placeRecipe: (Long, String) -> Unit = { _, _ -> },
    val regenerateDay: (Long) -> Unit = {},
    val undo: () -> Unit = {},
    val dismissUndo: () -> Unit = {},
    val openPrep: (String, Int?) -> Unit = { _, _ -> },
    /** « Réduire le coût » (spec 027) d'un planning. */
    val reduceCost: (String) -> Unit = {},
    /**
     * Bandeau du budget d'un planning (courses du foyer), vu à chaque ouverture et pas seulement après une action :
     * alerte au-dessus du plafond, information sous le plafond (2026-12-15) ; null : rien à montrer ou effacé.
     */
    val budgetNotice: suspend (PlanWithDays) -> BudgetNoticeText? = { null },
    val history: () -> Unit = {},
    val share: (PlanWithDays) -> Unit = {},
    /** Repas à venir qui contiennent un aliment banni. */
    val bannedMeals: suspend () -> List<MealEntity> = { emptyList() },
    val replaceAll: (List<Long>) -> Unit = {},
    /** Ticket de la semaine (tous les repas, mangés compris) et préférences pour le budget. */
    val budget: suspend (PlanWithDays) -> WeekBudget? = { null },
)

/** Ticket estimé d'un planning face au budget. */
class WeekBudget(val summary: app.shreddish.core.ShoppingSummary, val preferences: app.shreddish.data.PreferencesEntity, val portions: Double = 1.0)

/** Bandeau du budget : position des courses du foyer et texte (`budgetNotice` iOS). */
data class BudgetNoticeText(val standing: app.shreddish.core.BudgetStanding, val text: String)

/** Données de la journée affichée en plus du planning. */
class DayExtras(
    val allergies: List<String> = emptyList(), val undoable: app.shreddish.ReplacedMeal? = null, val portions: Double = 1.0,
    /** Ajustement auto des cibles (spec 002, US2), vu à l'ouverture et pas seulement dans Profil. */
    val calibrationMessage: String? = null,
    val dismissCalibration: () -> Unit = {},
    /** Planning de la dernière action : avertissement et « Réduire le coût » sur lui seul ; null : partout. */
    val warningPlanId: String? = null,
    /** Planning visé par une alerte (budget, allergène, jour hors cible) : affiché à la fin de la génération. */
    val alertPlanId: String? = null,
    /** Aliments bannis : le bandeau des repas concernés se met à jour dès qu'un aliment est banni (`@Query` iOS). */
    val excludedFoods: List<String> = emptyList(),
)

/** Onglet Semaine (portage de `WeekView` iOS) : semaines parcourables, planning du jour, ou invitation à planifier. */
@Composable
fun WeekScreen(
    plans: List<PlanWithDays>, today: LocalDate, hasKey: Boolean, busy: Boolean, warning: String?, actions: WeekActions,
    extras: DayExtras = DayExtras(),
    /** Astuce d'économie du jour (spec 027, FR-2716). */
    tip: @Composable () -> Unit = {},
) {
    val active = plans.filter { it.plan.isCurrent }.sortedBy { it.plan.startDayKey }
    val weeks = remember(plans) { app.shreddish.data.PlanStore.browsableWeeks(active, plans.filter { !it.plan.isCurrent }) }
    // Nouveau jour : retour au planning du jour, choix d'une autre semaine oublié.
    var selectedId by rememberSaveable(today) { mutableStateOf<String?>(null) }
    val shown = weeks.firstOrNull { it.plan.id == selectedId } ?: app.shreddish.data.PlanStore.focusPlan(active, today)
    // Planning visé par une alerte (budget, allergène, jour hors cible) : affiché avec son avertissement, dès qu'il
    // est lu. Sans alerte, la semaine affichée ne change pas.
    val warned = extras.alertPlanId?.takeIf { id -> weeks.any { it.plan.id == id } }
    androidx.compose.runtime.LaunchedEffect(warned) { if (warned != null) selectedId = warned }
    val hasPlanAhead = active.any { !it.endDay.isBefore(today) }
    var menu by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    // « Planifier la suite » : seulement sous le dernier planning actif, s'il n'est pas terminé.
    fun planNext(plan: PlanWithDays): (() -> Unit)? =
        if (hasKey && !busy && plan.plan.id == active.lastOrNull()?.plan?.id && !plan.endDay.isBefore(today)) ({ actions.plan(plan.endDay.plusDays(1)) }) else null
    val showing = shown != null && (hasPlanAhead || selectedId != null)
    app.shreddish.ui.LargeTitleLayout(
        stringResource(R.string.ma_semaine),
        actions = {
            Box {
                app.shreddish.ui.CircleButton(Icons.Outlined.MoreHoriz, stringResource(R.string.options), Modifier.testTag("weekMenu")) { menu = true }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    if (active.isNotEmpty()) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.planifier_une_semaine)) },
                            enabled = !busy && hasKey,
                            onClick = { menu = false; actions.plan(today) },
                            modifier = Modifier.testTag("newWeek"),
                        )
                        shown?.let { plan ->
                            DropdownMenuItem(
                                text = { Text(stringResource(R.string.partager)) },
                                onClick = { menu = false; actions.share(plan) },
                                modifier = Modifier.testTag("shareWeek"),
                            )
                        }
                    }
                    DropdownMenuItem(
                        text = { Text(stringResource(R.string.historique)) },
                        onClick = { menu = false; actions.history() },
                        modifier = Modifier.testTag("history"),
                    )
                    // Action destructive toujours en dernier.
                    if (active.isNotEmpty()) {
                        DropdownMenuItem(
                            text = { Text(stringResource(R.string.supprimer_1acf), color = Theme.palette.tomatoInk) },
                            enabled = !busy && shown != null,
                            onClick = { menu = false; confirmDelete = true },
                            modifier = Modifier.testTag("deletePlan"),
                        )
                    }
                }
            }
                },
        // Sélecteur de semaine épinglé sous le titre (`WeekNavigator` iOS).
        pinned = { if (showing) WeekNavigator(weeks, shown!!, today, planNext(shown), Modifier.padding(horizontal = 20.dp).padding(top = 4.dp, bottom = 8.dp)) { selectedId = it } },
    ) { scroll ->
        Column(Modifier.fillMaxSize()) {
        if (showing && shown != null) {
            val index = weeks.indexOfFirst { it.plan.id == shown.plan.id }
            Box(scroll.weight(1f).pointerInput(shown.plan.id, weeks.size) {
                // Balayage horizontal : semaine précédente (vers la droite) ou suivante (vers la gauche).
                var dx = 0f
                detectHorizontalDragGestures(onDragStart = { dx = 0f }, onDragEnd = {
                    val target = if (dx < 0) index + 1 else index - 1
                    if (kotlin.math.abs(dx) > 80 * density && index >= 0 && target in weeks.indices) selectedId = weeks[target].plan.id
                }) { _, amount -> dx += amount }
            }) {
                PlanContent(shown, today, warning, busy, actions, extras, planNext(shown), tip = tip)
            }
        } else {
            // Action remise à plus tard (hors ligne) : dite aussi sans planning à l'écran.
            warning?.let { Box(Modifier.padding(horizontal = 20.dp, vertical = 8.dp)) { WarningBanner(it) } }
            Box(scroll.fillMaxSize()) { EmptyState(active.isEmpty(), hasKey, busy) { actions.plan(today) } }
        }
    }
    }
    if (confirmDelete && shown != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(stringResource(R.string.supprimer_ce_planning_dcc8)) },
            text = { Text(stringResource(R.string.repas_courses_et_journal_de_ces_jours)) },
            confirmButton = {
                TextButton(onClick = { confirmDelete = false; selectedId = null; actions.delete(shown.plan.id) }) {
                    Text(stringResource(R.string.supprimer_le_planning), color = app.shreddish.ui.destructiveColor())
                }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

/** Bascule entre les semaines : précédente, suivante, ou planifier la suivante au bout de la dernière. */
@Composable
private fun WeekNavigator(weeks: List<PlanWithDays>, selected: PlanWithDays, today: LocalDate, planNext: (() -> Unit)?, modifier: Modifier, select: (String) -> Unit) {
    val index = weeks.indexOfFirst { it.plan.id == selected.plan.id }.coerceAtLeast(0)
    val status = when {
        selected.contains(today) -> R.string.semaine_en_cours
        selected.plan.startDay.isAfter(today) -> R.string.semaine_a_venir
        else -> R.string.semaine_passee
    }
    Row(
        modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(50)).padding(6.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        NavArrow(Icons.AutoMirrored.Outlined.KeyboardArrowLeft, stringResource(R.string.semaine_precedente), "previousWeek", index - 1 in weeks.indices) { select(weeks[index - 1].plan.id) }
        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                stringResource(status), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
                color = if (selected.contains(today)) Theme.palette.accent else Theme.palette.muted, modifier = Modifier.testTag("weekStatus"),
            )
            Text(Format.shortRange(selected.plan.startDay, selected.endDay), style = MaterialTheme.typography.titleSmall, color = Theme.palette.ink)
        }
        if (index == weeks.lastIndex && planNext != null) {
            IconButton(
                onClick = planNext,
                modifier = Modifier.size(44.dp).background(Theme.palette.accent, CircleShape).testTag("navPlanNext"),
            ) { Icon(Icons.Outlined.Add, stringResource(R.string.planifier_la_semaine_suivante), tint = Theme.palette.onAccent) }
        } else {
            NavArrow(Icons.AutoMirrored.Outlined.KeyboardArrowRight, stringResource(R.string.semaine_suivante), "nextWeek", index + 1 in weeks.indices) { select(weeks[index + 1].plan.id) }
        }
    }
}

@Composable
private fun NavArrow(icon: ImageVector, label: String, tag: String, enabled: Boolean, onClick: () -> Unit) {
    IconButton(onClick = onClick, enabled = enabled, modifier = Modifier.size(44.dp).background(Theme.palette.paper, CircleShape).testTag(tag)) {
        Icon(icon, label, tint = if (enabled) Theme.palette.ink else Theme.palette.muted.copy(alpha = 0.4f))
    }
}

@Composable
private fun EmptyState(noPlan: Boolean, hasKey: Boolean, busy: Boolean, plan: () -> Unit) {
    Column(
        Modifier.fillMaxSize().padding(32.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(Icons.Outlined.Restaurant, null, tint = Theme.palette.accent, modifier = Modifier.size(44.dp))
        Spacer(Modifier.height(12.dp))
        Text(
            stringResource(if (noPlan) R.string.pas_de_planning else R.string.ta_semaine_est_terminee),
            style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink, textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(6.dp))
        Text(
            stringResource(
                when {
                    !hasKey -> R.string.service_ia_momentanement_indisponible_reessaie_dans_un
                    noPlan -> R.string.t_7_jours_de_repas_simples_cales_sur
                    else -> R.string.plus_aucun_repas_prevu_a_partir_d
                },
            ),
            style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted, textAlign = TextAlign.Center,
            modifier = if (hasKey) Modifier else Modifier.testTag("aiUnavailable"),
        )
        if (hasKey) {
            Spacer(Modifier.height(20.dp))
            PillButton(stringResource(R.string.planifier_une_semaine), Modifier.widthIn(max = 280.dp).testTag("generateWeek"), enabled = !busy, onClick = plan)
        }
    }
}

@Composable
/** `showHeader` : ouvert depuis l'historique (en lecture seule s'il est passé). */
fun PlanContent(
    plan: PlanWithDays, today: LocalDate, warning: String?, busy: Boolean, actions: WeekActions, extras: DayExtras, planNext: (() -> Unit)?,
    showHeader: Boolean = false, tip: @Composable () -> Unit = {},
) {
    // Planning en cours, même ouvert depuis l'historique (`isEditable` iOS) : mêmes bandeaux que l'onglet Semaine
    // (`WeekPlanList` iOS, partagée par l'historique).
    val editable = plan.plan.isCurrent
    val inWeekTab = editable
    // Identifiant gardé à la rotation : la feuille ouverte et ses envies restent.
    var toReplaceId by rememberSaveable { mutableStateOf<Long?>(null) }
    val toReplace = toReplaceId?.let { id -> plan.days.flatMap { it.meals }.firstOrNull { it.id == id } }
    var selectedOffset by rememberSaveable(plan.plan.id) { mutableStateOf<Int?>(null) }
    val days = plan.days
    val selected = days.firstOrNull { it.day.offset == (selectedOffset ?: days.firstOrNull { d -> d.day.day == today }?.day?.offset ?: 0) } ?: days.firstOrNull()
    val targets = plan.plan.targets
    Column(
        Modifier.fillMaxSize().verticalScroll(app.shreddish.ui.rememberTabScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp + app.shreddish.ui.LocalBottomInset.current),
        verticalArrangement = Arrangement.spacedBy(18.dp),
    ) {
        if (showHeader) WeekHeader(plan, today)
        // Bandeau effacé : recalculé (réglage de l'appareil).
        val noticeRevision by app.shreddish.data.BudgetNoticeStore.revision.collectAsState()
        val notice by androidx.compose.runtime.produceState<BudgetNoticeText?>(null, plan, busy, noticeRevision) { value = actions.budgetNotice(plan) }
        if (inWeekTab && warning != null && (extras.warningPlanId == null || extras.warningPlanId == plan.plan.id)) WarningBanner(warning)
        // Budget : d'après les courses du foyer, jamais dans l'avertissement de la dernière action.
        notice?.let { n ->
            val dismiss = { app.shreddish.data.BudgetNoticeStore.notice.dismiss(n.standing, plan.plan.id) }
            if (n.standing.isAlert) WarningBanner(n.text, if (!busy) ({ actions.reduceCost(plan.plan.id) }) else null, dismiss)
            else InfoBanner(n.text, dismiss)
        }
        if (inWeekTab) extras.calibrationMessage?.let { message ->
            Row(
                Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(start = 16.dp, top = 8.dp, bottom = 8.dp, end = 4.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(Icons.Outlined.MonitorWeight, null, tint = Theme.palette.success)
                Text(message, Modifier.weight(1f).testTag("weekCalibrationMessage"), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.success)
                IconButton(onClick = extras.dismissCalibration) { Icon(Icons.Outlined.Close, stringResource(R.string.fermer), tint = Theme.palette.muted) }
            }
        }
        if (inWeekTab) BannedMealsBanner(plan, busy, extras.excludedFoods, actions)
        if (inWeekTab) tip()
        DayStrip(days, selected?.day?.offset, today) { selectedOffset = it }
        selected?.let { day ->
            // Jour passé : ni remplacement ni régénération (repas toujours cochables depuis leur fiche).
            val dayEditable = editable && !day.day.day.isBefore(today)
            androidx.compose.runtime.key(day.day.offset) { Box(Modifier.cascadeIn(0)) { DayHero(day, targets) } }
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
                // Changement de jour : les cartes reviennent en cascade.
                day.meals.forEachIndexed { index, meal ->
                    androidx.compose.runtime.key(day.day.offset, meal.id) {
                        MealCard(meal, extras.allergies, onClick = { actions.openMeal(meal.id) }, onLongClick = if (dayEditable) ({ toReplaceId = meal.id }) else null,
                            modifier = Modifier.cascadeIn(index))
                    }
                }
            }
            if (dayEditable) {
                PillButton(
                    stringResource(R.string.regenerer_la_journee), Modifier.testTag("regenerateDay"), enabled = !busy, prominent = false,
                    icon = Icons.Outlined.Refresh,
                ) { actions.regenerateDay(day.day.id) }
            }
        }
        WeekCard(plan, targets, actions) { actions.openPrep(plan.plan.id, null) }
        toReplace?.let { meal ->
            app.shreddish.ui.meal.ReplaceMealDialog(
                meal.id, meal.name, actions.replaceOptions, replace = { actions.replaceMeal(meal.id, it) }, pick = { actions.placeRecipe(meal.id, it) },
                dismiss = { toReplaceId = null },
            )
        }
        planNext?.let {
            PillButton(
                stringResource(R.string.planifier_la_suite), Modifier.testTag("planNextWeek"), icon = Icons.Outlined.EditCalendar,
                subtitle = stringResource(R.string.des_le, Format.weekdayLong(plan.endDay.plusDays(1))), onClick = it,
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
        Text(Format.shortRange(plan.plan.startDay, plan.endDay), style = MaterialTheme.typography.titleSmall, color = Theme.palette.ink)
    }
}

@Composable
private fun WarningBanner(text: String, reduceCost: (() -> Unit)? = null, dismiss: (() -> Unit)? = null) {
    // `WarningBanner` iOS : alerte en tomate, action en bouton plein ; bandeau du budget effaçable (2026-12-15).
    Column(
        Modifier.fillMaxWidth().background(Theme.palette.tomatoSoft, RoundedCornerShape(22.dp))
            .padding(start = 16.dp, top = if (dismiss != null) 4.dp else 16.dp, bottom = 16.dp, end = if (dismiss != null) 4.dp else 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(Icons.Filled.Warning, null, tint = Theme.palette.tomatoInk, modifier = Modifier.padding(top = if (dismiss != null) 14.dp else 0.dp).size(18.dp).padding(top = 2.dp))
            Text(text, Modifier.weight(1f).padding(top = if (dismiss != null) 12.dp else 0.dp).testTag("warningBanner"), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.tomatoInk)
            dismiss?.let { BannerClose(Theme.palette.tomatoInk, it) }
        }
        reduceCost?.let { PillButton(stringResource(R.string.reduire_le_cout), Modifier.testTag("reduceCost"), icon = Icons.Outlined.Autorenew, onClick = it) }
    }
}

/**
 * Information au ton neutre, effaçable (courses un peu au-dessus du budget mais sous le plafond, 2026-12-15 ;
 * `InfoBanner` iOS) : jamais en tomate, réservée aux alertes.
 */
@Composable
private fun InfoBanner(text: String, dismiss: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().background(Theme.palette.sky, RoundedCornerShape(22.dp)).padding(start = 16.dp, top = 4.dp, bottom = 4.dp, end = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Icon(Icons.Outlined.Info, null, tint = Theme.palette.ink, modifier = Modifier.padding(top = 14.dp).size(18.dp))
        Text(text, Modifier.weight(1f).padding(vertical = 12.dp).testTag("budgetInfoBanner"), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.ink)
        BannerClose(Theme.palette.muted, dismiss)
    }
}

/** Croix d'un bandeau effaçable, cible de 48 dp, libellé lu par TalkBack. */
@Composable
private fun BannerClose(tint: androidx.compose.ui.graphics.Color, onClick: () -> Unit) {
    IconButton(onClick = onClick, modifier = Modifier.testTag("dismissBudgetNotice")) {
        Icon(Icons.Outlined.Close, stringResource(R.string.masquer_ce_message), tint = tint)
    }
}

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
fun SectionTitle(title: String, trailing: String? = null) {
    // Le titre a priorité (jamais coupé en plein mot) ; la précision passe dessous quand la ligne ne suffit pas.
    androidx.compose.foundation.layout.FlowRow(
        Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(title, style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink, modifier = Modifier.alignByBaseline().padding(end = 8.dp))
        trailing?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted, modifier = Modifier.alignByBaseline()) }
    }
}

/** Repas à venir qui contiennent un aliment banni, avec un bouton pour tous les remplacer. */
@Composable
private fun BannedMealsBanner(plan: PlanWithDays, busy: Boolean, excludedFoods: List<String>, actions: WeekActions) {
    // Relu à chaque changement des plannings, des aliments bannis ou de fin d'un remplacement.
    val meals by androidx.compose.runtime.produceState(emptyList<MealEntity>(), plan, busy, excludedFoods) { value = actions.bannedMeals() }
    if (meals.isEmpty()) return
    Card {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.Block, null, tint = Theme.palette.tomato)
            Text(
                if (meals.size == 1) stringResource(R.string.t_1_repas_a_venir_contient_un_aliment) else androidx.compose.ui.res.pluralStringResource(R.plurals.repas_a_venir_contiennent_un_aliment_banni, meals.size, meals.size),
                style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink,
            )
        }
        PillButton(
            if (meals.size == 1) stringResource(R.string.remplacer_ce_repas) else stringResource(R.string.remplacer_les_repas, meals.size),
            Modifier.testTag("replaceBannedMeals"), enabled = !busy,
        ) { actions.replaceAll(meals.map { it.id }) }
    }
}

/** Sélecteur des jours. */
@Composable
fun DayStrip(days: List<DayWithMeals>, selected: Int?, today: LocalDate, select: (Int) -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (day in days) {
            DayStripCell(day.day.day, day.day.offset == selected, today, Modifier.weight(1f).heightIn(min = 60.dp).testTag("day-${day.day.offset}")) { select(day.day.offset) }
        }
    }
}

/** Case d'un jour du sélecteur (semaine, journal). */
@Composable
fun DayStripCell(date: LocalDate, isSelected: Boolean, today: LocalDate, modifier: Modifier = Modifier, select: () -> Unit) {
    Column(
        modifier.clip(RoundedCornerShape(16.dp))
            .background(if (isSelected) Theme.palette.accent else Theme.palette.card)
            .clickable { select() }.padding(vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        val ink = if (isSelected) Theme.palette.onAccent else Theme.palette.ink
        // Une ligne, réduite plutôt que coupée en très grande police (« MA / R »).
        app.shreddish.ui.FitText(Format.weekdayShort(date), MaterialTheme.typography.labelSmall, Modifier.padding(horizontal = 2.dp), color = ink, minScale = 0.5f)
        app.shreddish.ui.FitText("${date.dayOfMonth}", MaterialTheme.typography.titleMedium, Modifier.padding(horizontal = 2.dp), color = ink, fontWeight = FontWeight.Bold, minScale = 0.5f)
        Box(
            Modifier.size(5.dp).background(
                if (date == today) (if (isSelected) Theme.palette.onAccent else Theme.palette.accent) else Color.Transparent, CircleShape,
            ),
        )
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
                app.shreddish.ui.RollingText(Format.kcal(totals.kcal), MaterialTheme.typography.displaySmall.copy(fontFamily = app.shreddish.ui.theme.displayAt(38), fontSize = 38.sp, lineHeight = 42.sp, color = Theme.palette.ink))
            }
            if (targets != null) {
                // Spec 004 : glucides nettement au-dessus de la cible.
                val carbsDeviation = if (targets.carbsG > 0) totals.carbsG / targets.carbsG - 1 else 0.0
                Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        if (off) stringResource(R.string.hors_cible, Format.percent(deviation, signed = true)) else stringResource(R.string.dans_la_cible),
                        style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
                        color = if (off) Theme.palette.tomatoInk else Theme.palette.success,
                        modifier = Modifier.background(if (off) Theme.palette.tomatoSoft else Theme.palette.successSoft, RoundedCornerShape(12.dp))
                            .padding(horizontal = 10.dp, vertical = 6.dp),
                    )
                    if (carbsDeviation > 0.15) {
                        Text(
                            stringResource(R.string.glucides_5049, Format.percent(carbsDeviation, signed = true)),
                            style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.tomatoInk,
                            modifier = Modifier.background(Theme.palette.tomatoSoft, RoundedCornerShape(12.dp)).padding(horizontal = 10.dp, vertical = 6.dp).testTag("carbsBadge"),
                        )
                    }
                }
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
        app.shreddish.ui.FitText(title, MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = ink)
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
    // Mêmes symboles que l'app iOS : lever du soleil, soleil, carotte, lune étoilée.
    MealType.BREAKFAST -> TileStyle(app.shreddish.ui.ShreddishIcons.Sunrise, { Theme.palette.carbsSoft }, { Theme.palette.carbsInk })
    MealType.LUNCH -> TileStyle(Icons.Outlined.LightMode, { Theme.palette.successSoft }, { Theme.palette.success })
    MealType.SNACK -> TileStyle(app.shreddish.ui.ShreddishIcons.Carrot, { Theme.palette.proteinSoft }, { Theme.palette.proteinInk })
    MealType.DINNER -> TileStyle(app.shreddish.ui.ShreddishIcons.MoonStars, { Theme.palette.plumSoft }, { Theme.palette.plumInk })
}

/** Encre du moment du repas (libellé « Déjeuner · 12:30 »). */
@Composable
fun mealTypeInk(type: MealType) = tile(type).ink()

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
    Box(Modifier.size(size.dp).background(style.soft(), RoundedCornerShape((size * 0.3).dp)), contentAlignment = Alignment.Center) {
        Icon(style.icon, null, tint = style.ink(), modifier = Modifier.size((size * 0.5).dp))
    }
}

/** Bandeau teinté du moment du repas, symbole au centre (carte de recette, `tileColors` iOS). */
@Composable
fun MealTypeBand(type: MealType, modifier: Modifier = Modifier) {
    val style = tile(type)
    Box(modifier.fillMaxWidth().heightIn(min = 76.dp).background(style.soft()), contentAlignment = Alignment.Center) {
        Icon(style.icon, null, tint = style.ink(), modifier = Modifier.size(30.dp))
    }
}

/** Carte d'un repas : icône, heure, nom, kcal, durée, coût ; allergène possible, mangé ou sauté. */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun MealCard(meal: MealEntity, allergies: List<String> = emptyList(), onClick: () -> Unit = {}, onLongClick: (() -> Unit)? = null, modifier: Modifier = Modifier) {
    val interaction = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    Row(
        modifier.pressScale(interaction).fillMaxWidth().zoom("meal-${meal.id}").clip(RoundedCornerShape(20.dp)).background(Theme.palette.card)
            .combinedClickable(interactionSource = interaction, indication = androidx.compose.material3.ripple(), onClick = onClick, onLongClick = onLongClick)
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
private fun WeekCard(plan: PlanWithDays, targets: NutritionTargets?, actions: WeekActions, openPrep: () -> Unit) {
    // Même ticket que l'onglet Courses : tous les repas, mangés compris (spec 019, FR-1904).
    // Réponse à une astuce dans les courses (FR-2718) : ticket recalculé.
    val hackRevision by app.shreddish.data.PlanHackStore.revision.collectAsState()
    val budget by androidx.compose.runtime.produceState<WeekBudget?>(null, plan, hackRevision) { value = actions.budget(plan) }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        SectionTitle(stringResource(R.string.la_semaine), Format.shortRange(plan.plan.startDay, plan.endDay))
        Card(padding = 16) {
            Row(Modifier.height(androidx.compose.foundation.layout.IntrinsicSize.Min)) {
                if (targets != null) {
                    Stat(stringResource(R.string.cible_par_jour_5e06), Format.kcal(targets.targetKcal.toDouble()),
                        stringResource(R.string.p_g_l_2d0c, targets.proteinG, targets.carbsG, targets.fatG))
                    Box(Modifier.padding(horizontal = 14.dp).width(1.dp).fillMaxHeight().background(Theme.palette.line))
                }
                budget?.let { b ->
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(R.string.courses_estimees), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                        Text(Format.cost(b.summary.checkoutEur), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.ExtraBold, color = Theme.palette.ink, maxLines = 1)
                        app.shreddish.ui.shopping.BudgetBar(b.summary, b.preferences, plan.days.size, b.portions)
                        Spacer(Modifier.height(4.dp))
                        app.shreddish.ui.shopping.BudgetStatusText(b.summary.checkoutEur, b.preferences, plan.days.size, b.portions, b.summary.keptEur)
                    }
                }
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
                            androidx.compose.ui.res.pluralStringResource(R.plurals.repas_3e8b, count, Format.capitalizedFirst(Format.weekdayShort(plan.plan.startDay.plusDays(session.dayOffset.toLong())).lowercase()), count)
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
