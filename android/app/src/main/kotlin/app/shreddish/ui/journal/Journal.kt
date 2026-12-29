package app.shreddish.ui.journal

import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.sp
import app.shreddish.ui.cascadeIn
import app.shreddish.ui.zoom
import app.shreddish.ui.Feedback
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.Haptics
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.BarChart
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Checklist
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MealStatus
import app.shreddish.data.DayWithMeals
import app.shreddish.data.ExtraEntity
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanStore
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.Format
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.week.DayStrip
import app.shreddish.ui.week.MealTile
import app.shreddish.ui.week.SectionTitle
import app.shreddish.ui.week.mealTypeLabel
import java.time.LocalDate
import kotlinx.coroutines.launch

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

/**
 * Sélecteur des jours du journal (`JournalDayStrip` iOS) : 7 cases visibles, défilement vers les jours passés au-delà ;
 * étiquettes relatives à aujourd'hui (`journal-day-0`, `journal-day--1`…).
 */
@Composable
internal fun JournalDayStrip(days: List<DayWithMeals>, selected: Int?, today: LocalDate, select: (Int) -> Unit) {
    androidx.compose.foundation.layout.BoxWithConstraints {
        val spacing = 6.dp
        // Pixels entiers, arrondis vers le bas : sept cases tiennent sans rogner la dernière.
        val width = with(androidx.compose.ui.platform.LocalDensity.current) { ((constraints.maxWidth - spacing.roundToPx() * 6) / 7).toDp() }
        val state = androidx.compose.foundation.lazy.rememberLazyListState()
        val index = days.indexOfFirst { it.day.dayKey == selected }
        // Jour choisi ramené au centre (jours passés à gauche).
        androidx.compose.runtime.LaunchedEffect(index, days.size) { if (index >= 0 && days.size > 7) state.animateScrollToItem(maxOf(0, minOf(index - 3, days.size - 7))) }
        androidx.compose.foundation.lazy.LazyRow(state = state, horizontalArrangement = Arrangement.spacedBy(spacing), userScrollEnabled = days.size > 7) {
            items(days.size, key = { days[it].day.dayKey }) { i ->
                val date = days[i].day.day
                val isSelected = days[i].day.dayKey == selected
                // 60 dp au moins : la case grandit avec la police (date coupée à 200 % sinon), comme l'onglet Semaine.
                Box(Modifier.width(width)) {
                    app.shreddish.ui.week.DayStripCell(date, isSelected, today, Modifier.fillMaxWidth().heightIn(min = 60.dp).testTag("journal-day-${java.time.temporal.ChronoUnit.DAYS.between(today, date)}")) { select(days[i].day.dayKey) }
                }
            }
        }
    }
}

/**
 * Repas d'aujourd'hui ou d'un jour passé, à cocher (`TrackedMeals` iOS, US4) ; le nom ouvre la recette. `replace` : null un
 * jour passé.
 */
@Composable
internal fun TrackedMeals(
    day: DayWithMeals, today: LocalDate, allergies: List<String>, actions: JournalActions, open: (Long) -> Unit, replace: ((Long) -> Unit)?, cost: String,
) {
    val meals = day.meals
    val next = if (day.day.day == today) meals.firstOrNull { it.status == MealStatus.PLANNED } else null
    if (meals.isNotEmpty()) Column(Modifier.animateContentSize(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        // Jour à venir : coût de la journée (déjà dans la carte du haut jusqu'à aujourd'hui).
        if (day.day.day.isAfter(today)) SectionTitle(stringResource(R.string.au_menu), cost)
        else SectionTitle(stringResource(R.string.repas_du_jour), stringResource(R.string.sur_coches, meals.count { it.status != MealStatus.PLANNED }, meals.size))
        val view = rememberHapticView()
        // Repas coché depuis la carte du prochain repas : sa nouvelle ligne rejoue le retour visuel.
        var celebrate by remember { mutableStateOf<Long?>(null) }
        androidx.compose.runtime.LaunchedEffect(celebrate) { if (celebrate != null) { kotlinx.coroutines.delay(1500); celebrate = null } }
        // Mangé : confirmation ; sauté : refus doux.
        fun set(meal: MealEntity, status: MealStatus, fraction: Double?) {
            when (status) { MealStatus.EATEN -> Haptics.confirm(view); MealStatus.SKIPPED -> Haptics.reject(view); else -> Unit }
            actions.setStatus(meal.id, status, fraction)
        }
        meals.forEachIndexed { index, meal ->
            Box(Modifier.cascadeIn(index + 1)) {
                if (meal.id == next?.id) NextMealCard(meal, allergies, { open(meal.id) }, replace?.let { run -> { run(meal.id) } }) { status, fraction -> celebrate = meal.id; set(meal, status, fraction) }
                else MealStatusRow(meal, allergies, { open(meal.id) }, replace?.let { run -> { run(meal.id) } }, replay = celebrate == meal.id) { status, fraction -> set(meal, status, fraction) }
            }
        }
    }
    PastDayActions(day, today, actions)
}

/** Écarts d'un jour (`ExtrasCard` iOS). */
@Composable
internal fun DayExtrasCard(day: DayWithMeals, actions: JournalActions) =
    Extras(day.extras, add = { actions.addExtra(day.day.id) }, delete = actions.deleteExtra)

/** Jour passé (écart, cheat meal) : repas encore prévus sautés d'un coup, annulable (2026-12-20, FR-018d). */
@Composable
private fun PastDayActions(day: DayWithMeals, today: LocalDate, actions: JournalActions) {
    var skipped by remember(day.day.dayKey) { mutableStateOf<List<Long>>(emptyList()) }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val view = rememberHapticView()
    if (skipped.isNotEmpty()) {
        Row(
            Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(16.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(androidx.compose.ui.res.pluralStringResource(R.plurals.repas_marques_comme_sautes, skipped.size, skipped.size), Modifier.weight(1f),
                style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
            app.shreddish.ui.CompactButton(stringResource(R.string.annuler), Modifier.testTag("undoSkipRemaining"), prominent = false) {
                actions.restorePlanned(skipped)
                skipped = emptyList()
            }
        }
    } else if (day.day.day.isBefore(today) && day.meals.any { it.status == MealStatus.PLANNED }) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            app.shreddish.ui.PillButton(stringResource(R.string.marquer_les_repas_restants_comme_sautes), Modifier.fillMaxWidth().testTag("skipRemaining"), prominent = false, icon = Icons.Outlined.Close) {
                Haptics.reject(view)
                scope.launch { skipped = actions.skipRemaining(day.day.id) }
            }
            Text(stringResource(R.string.les_ingredients_des_repas_sautes_restent_dans), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted, textAlign = TextAlign.Center)
        }
    }
}

/** Carte du haut : mangé face à la cible, macros qui se remplissent (`JournalHeroCard`). */
@Composable
internal fun JournalHero(day: DayWithMeals, targets: app.shreddish.core.NutritionTargets?, isToday: Boolean, cost: String) {
    val actual = day.actualTotals
    val target = (targets?.targetKcal ?: 0).toDouble()
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(26.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(if (isToday) R.string.mange_aujourd_hui else R.string.mange_ce_jour), Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
            if (target > 0) {
                val left = target - actual.kcal
                val over = left < 0
                Text(
                    if (over) stringResource(R.string.en_trop, Format.kcal(-left)) else stringResource(R.string.reste_e37b, Format.kcal(left)),
                    style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = if (over) Theme.palette.tomatoInk else Theme.palette.success,
                    modifier = Modifier.background(if (over) Theme.palette.tomatoSoft else Theme.palette.successSoft, RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 5.dp),
                )
            }
        }
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.testTag("actualKcal")) {
            app.shreddish.ui.RollingText(Format.number(actual.kcal, 0), MaterialTheme.typography.displaySmall.copy(fontFamily = app.shreddish.ui.theme.displayAt(44), fontSize = 44.sp, lineHeight = 48.sp, color = Theme.palette.ink))
            if (target > 0) Text(stringResource(R.string.texte_012a, Format.kcal(target)), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.muted)
        }
        if (target > 0) Bar(actual.kcal / target, if (actual.kcal > target * 1.1) Theme.palette.tomato else Theme.palette.ink, Theme.palette.line, 8)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Tile(stringResource(R.string.proteines_3171), actual.proteinG, targets?.proteinG, Theme.palette.proteinSoft, Theme.palette.proteinInk, Theme.palette.proteinBar)
            Tile(stringResource(R.string.glucides_5e60), actual.carbsG, targets?.carbsG, Theme.palette.carbsSoft, Theme.palette.carbsInk, Theme.palette.carbsBar)
            Tile(stringResource(R.string.lipides_ad09), actual.fatG, targets?.fatG, Theme.palette.fatSoft, Theme.palette.fatInk, Theme.palette.fatBar)
        }
        if (day.meals.isNotEmpty()) Planned(day, targets, cost)
    }
}

/** Prévu ce jour, et ses écarts à la cible s'il y en a (FR-011, FR-018b). */
@Composable
private fun Planned(day: DayWithMeals, targets: app.shreddish.core.NutritionTargets?, cost: String) {
    val totals = day.plannedTotals
    val deviation = app.shreddish.core.Totals.deviation(totals, (targets?.targetKcal ?: 0).toDouble())
    val carbs = targets?.takeIf { it.carbsG > 0 }?.let { totals.carbsG / it.carbsG - 1 } ?: 0.0
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(stringResource(R.string.prevu_ce_jour), style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = Theme.palette.muted)
            Text("${Format.kcal(totals.kcal)} · $cost", Modifier.weight(1f).testTag("plannedKcal"), style = MaterialTheme.typography.bodySmall,
                fontWeight = FontWeight.SemiBold, color = Theme.palette.ink, textAlign = TextAlign.End)
        }
        if (targets != null && app.shreddish.core.Totals.isOffTarget(deviation)) Badge(stringResource(R.string.hors_cible, Format.percent(deviation, signed = true)))
        // Spec 004 : glucides nettement au-dessus de la cible.
        if (carbs > 0.15) Badge(stringResource(R.string.glucides_5049, Format.percent(carbs, signed = true)))
    }
}

@Composable
private fun Badge(text: String) = Text(
    text, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.tomatoInk,
    modifier = Modifier.background(Theme.palette.tomatoSoft, RoundedCornerShape(12.dp)).padding(horizontal = 10.dp, vertical = 6.dp),
)

/** Allergène possible (allergie ajoutée après la génération, plat modifié). */
@Composable
private fun AllergyMark(meal: MealEntity, allergies: List<String>) {
    if (app.shreddish.core.AllergyGuard.conflict(meal.dto, allergies) != null) {
        Icon(Icons.Outlined.WarningAmber, stringResource(R.string.allergene_possible_c087), tint = Theme.palette.tomato)
    }
}

@Composable
fun Bar(value: Double, fill: Color, track: Color, height: Int) = app.shreddish.ui.FillingBar(value, fill, track, height)

@Composable
fun androidx.compose.foundation.layout.RowScope.Tile(title: String, value: Double, target: Int?, soft: Color, ink: Color, bar: Color) {
    Column(Modifier.weight(1f).background(soft, RoundedCornerShape(14.dp)).padding(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        app.shreddish.ui.FitText(title, MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = ink)
        // Un seul texte : en très grande police, « / 160 g » passe à la ligne après la valeur, jamais avant (S-23).
        val big = MaterialTheme.typography.titleMedium
        val targetText = target?.let { stringResource(R.string.texte_012a, Format.grams(it.toDouble())) }
        Text(
            androidx.compose.ui.text.buildAnnotatedString {
                withStyle(androidx.compose.ui.text.SpanStyle(fontSize = big.fontSize, fontWeight = FontWeight.Bold, color = Theme.palette.ink)) { append(Format.number(value, 0)) }
                targetText?.let { append(" "); append(it) }
            },
            style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted,
        )
        if (target != null && target > 0) Bar(value / target, bar, ink.copy(alpha = 0.15f), 5)
    }
}

/** Prochain repas du jour : mis en avant, trois actions directes (`NextMealCard`). */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun NextMealCard(meal: MealEntity, allergies: List<String>, open: () -> Unit, replace: (() -> Unit)?, select: (MealStatus, Double?) -> Unit) {
    Column(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(22.dp)).border(2.dp, Theme.palette.accent, RoundedCornerShape(22.dp)).padding(12.dp).testTag("nextMeal"),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(
            Modifier.fillMaxWidth().zoom("meal-${meal.id}").combinedClickable(onClick = open, onLongClick = replace).testTag("openMeal"),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            MealTile(meal.type, 46)
            Column(Modifier.weight(1f)) {
                Text(stringResource(R.string.a_venir_f584, listOfNotNull(meal.time, mealTypeLabel(meal.type)).joinToString(" · ")), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.muted)
                Text(meal.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
                Text("${meal.prepMinutes} min · ${Format.cost(meal.costEur)}", style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
                Text(stringResource(R.string.p_g_l_7a15, Format.kcal(meal.kcal), Format.grams(meal.proteinG), Format.grams(meal.carbsG), Format.grams(meal.fatG)), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
            }
            AllergyMark(meal, allergies)
        }
        // Grande police : « Mangé » sur sa ligne, « Moitié » et « Sauté » dessous, jamais tronqués (« Ausgelassen », comme iOS).
        if (androidx.compose.ui.platform.LocalDensity.current.fontScale >= 1.15f) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row { Action(stringResource(R.string.mange_8e1d), true, 1f, "markEaten") { select(MealStatus.EATEN, null) } }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Action(stringResource(R.string.moitie), false, 1f, "markHalf") { select(MealStatus.EATEN, 0.5) }
                    Action(stringResource(R.string.saute), false, 1f, "markSkipped") { select(MealStatus.SKIPPED, null) }
                }
            }
        } else Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Action(stringResource(R.string.mange_8e1d), true, 2f, "markEaten") { select(MealStatus.EATEN, null) }
            Action(stringResource(R.string.moitie), false, 1f, "markHalf") { select(MealStatus.EATEN, 0.5) }
            Action(stringResource(R.string.saute), false, 1f, "markSkipped") { select(MealStatus.SKIPPED, null) }
        }
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.Action(title: String, prominent: Boolean, weight: Float, tag: String, run: () -> Unit) {
    Box(
        Modifier.weight(weight).heightIn(min = 44.dp).background(if (prominent) Theme.palette.accent else Theme.palette.line, RoundedCornerShape(50)).clickable(onClick = run).testTag(tag),
        contentAlignment = Alignment.Center,
    ) {
        // Une ligne, réduite jusqu'à 60 % comme iOS (« Ausgelassen »).
        app.shreddish.ui.FitText(title, MaterialTheme.typography.bodyMedium, Modifier.padding(horizontal = 4.dp), fontWeight = FontWeight.Bold,
            color = if (prominent) Theme.palette.onAccent else Theme.palette.ink, minScale = 0.6f)
    }
}

/** « Mangé aux ¾ »… */
@Composable
fun fractionText(value: Double) = stringResource(
    when (value) { 0.75 -> R.string.mange_aux; 0.5 -> R.string.mange_a_moitie; 0.25 -> R.string.mange_au; else -> R.string.mange_en_entier },
)

/** Ligne d'un repas : rond à cocher, appui long pour une part ou « sauté » (`MealStatusRow`). */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun MealStatusRow(meal: MealEntity, allergies: List<String>, open: () -> Unit, replace: (() -> Unit)?, replay: Boolean = false, select: (MealStatus, Double?) -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val toggleLabel = stringResource(if (meal.status == MealStatus.PLANNED) R.string.mange_3dab else R.string.remettre_a_prevu_2ac5, meal.name)
    Box {
        Row(
            Modifier.fillMaxWidth().zoom("meal-${meal.id}").background(if (meal.status == MealStatus.PLANNED) Theme.palette.card else Theme.palette.card.copy(alpha = 0.6f), RoundedCornerShape(18.dp))
                .combinedClickable(onClick = open, onLongClick = { menu = true }).padding(vertical = 4.dp).padding(start = 2.dp, end = 12.dp).testTag("mealRow-${meal.name}"),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                Modifier.size(44.dp)
                    // Lu comme iOS : « Mangé : … » ou « Remettre à prévu : … ».
                    .clickable(
                        onClickLabel = stringResource(if (meal.status == MealStatus.PLANNED) R.string.mange_3dab else R.string.remettre_a_prevu_2ac5, meal.name),
                        role = androidx.compose.ui.semantics.Role.Button,
                    ) { select(if (meal.status == MealStatus.PLANNED) MealStatus.EATEN else MealStatus.PLANNED, null) }
                    .semantics { contentDescription = toggleLabel }
                    .testTag("toggle-${meal.name}")
                    .feedbackOn(meal.status, Theme.palette.success, playOnStart = replay) { when (it) { MealStatus.EATEN -> Feedback.BURST; MealStatus.SKIPPED -> Feedback.SHAKE; else -> null } },
                contentAlignment = Alignment.Center,
            ) {
                when (meal.status) {
                    MealStatus.EATEN -> Box(Modifier.size(30.dp).background(Theme.palette.success, CircleShape), contentAlignment = Alignment.Center) { Icon(Icons.Outlined.Check, null, tint = Color.White, modifier = Modifier.size(16.dp)) }
                    MealStatus.SKIPPED -> Box(Modifier.size(30.dp).background(Theme.palette.line, CircleShape), contentAlignment = Alignment.Center) { Icon(Icons.Outlined.Close, null, tint = Theme.palette.muted, modifier = Modifier.size(16.dp)) }
                    MealStatus.PLANNED -> Box(Modifier.size(30.dp).border(2.dp, Theme.palette.muted.copy(alpha = 0.45f), CircleShape))
                }
            }
            Column(Modifier.weight(1f)) {
                Text(
                    meal.name, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold,
                    color = if (meal.status == MealStatus.PLANNED) Theme.palette.ink else Theme.palette.muted,
                    textDecoration = if (meal.status == MealStatus.SKIPPED) TextDecoration.LineThrough else null,
                )
                val kcal = Format.kcal(if (meal.eatenFraction != null) meal.eatenMacros.kcal else meal.kcal)
                Text(listOfNotNull(meal.time, mealTypeLabel(meal.type)).joinToString(" · "), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
                Text("$kcal · ${meal.prepMinutes} min · ${Format.cost(meal.costEur)}", style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
            }
            AllergyMark(meal, allergies)
            when (meal.status) {
                MealStatus.EATEN -> Text(meal.eatenFraction?.let { fractionText(it) } ?: stringResource(R.string.mange_8e1d), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.success)
                MealStatus.SKIPPED -> Text(stringResource(R.string.saute), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.muted)
                MealStatus.PLANNED -> Unit
            }
        }
        DropdownMenu(menu, onDismissRequest = { menu = false }) {
            for (fraction in listOf(1.0, 0.75, 0.5, 0.25)) DropdownMenuItem(text = { Text(fractionText(fraction)) }, onClick = { menu = false; select(MealStatus.EATEN, fraction) })
            DropdownMenuItem(text = { Text(stringResource(R.string.saute)) }, onClick = { menu = false; select(MealStatus.SKIPPED, null) })
            if (meal.status != MealStatus.PLANNED) DropdownMenuItem(text = { Text(stringResource(R.string.remettre_a_prevu_3d78)) }, onClick = { menu = false; select(MealStatus.PLANNED, null) })
            if (replace != null) DropdownMenuItem(text = { Text(stringResource(R.string.remplacer_ce_repas)) }, onClick = { menu = false; replace() }, modifier = Modifier.testTag("replaceMealRow"))
        }
    }
}

@Composable
private fun Extras(extras: List<ExtraEntity>, add: () -> Unit, delete: (Long) -> Unit) {
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.ecarts), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
            app.shreddish.ui.CompactButton(stringResource(R.string.ajouter), Modifier.testTag("addExtra"), icon = Icons.Outlined.Add, onClick = add)
        }
        if (extras.isEmpty()) Text(stringResource(R.string.tout_ce_qui_n_etait_pas_prevu), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        for (extra in extras) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(extra.name, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
                    extra.quantityLabel?.takeIf { it.isNotEmpty() }?.let { Text(it, style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted) }
                }
                Text(Format.kcal(extra.kcal), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted)
                IconButton(onClick = { delete(extra.id) }) { Icon(Icons.Outlined.Close, stringResource(R.string.supprimer_1acf), tint = Theme.palette.muted) }
            }
        }
    }
}
