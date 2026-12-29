package app.shreddish.ui.meals

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.AllergyGuard
import app.shreddish.core.MealStatus
import app.shreddish.core.NutritionTargets
import app.shreddish.core.Totals
import app.shreddish.data.DayWithMeals
import app.shreddish.data.MealEntity
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.RollingText
import app.shreddish.ui.Text
import app.shreddish.ui.journal.JournalActions
import app.shreddish.ui.journal.fractionText
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.mealTypeLabel
import app.shreddish.ui.zoom
import java.time.LocalDate
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Accès au journal d'un jour : à cocher (7 jours en arrière au plus, à venir compris), remplacer ou régénérer (planning en cours). */
class DayAccess(val logs: Boolean, val isEditable: Boolean)

/** Suivi des repas de l'onglet (`DayLogger` iOS) : repas servi en bas de l'assiette, statuts, sauts groupés annulables (FR-018d). */
@Stable
class DayLogger(private val scope: CoroutineScope) {
    lateinit var actions: JournalActions
    /** Repas servi par jour (rang), choisi au doigt ; absent : prochain repas à cocher. */
    private val served = mutableStateMapOf<Int, Int>()
    /** Repas tout juste sautés d'un coup, et leur jour. */
    private var skipped by mutableStateOf<Pair<Int, List<Long>>?>(null)
    private var advance: Job? = null
    /** Dernier état lu du jour : le prochain repas à servir se cherche après l'enregistrement. */
    private val latest = HashMap<Int, DayWithMeals>()

    fun see(day: DayWithMeals) { latest[day.day.dayKey] = day }

    /** Rang du repas servi : le choix, sinon le prochain à cocher, sinon le dernier d'un jour fini, le premier d'un jour passé. */
    fun servedOrder(day: DayWithMeals, today: LocalDate): Int {
        served[day.day.dayKey]?.let { chosen -> if (day.meals.any { it.order == chosen }) return chosen }
        return (day.meals.firstOrNull { it.status == MealStatus.PLANNED } ?: if (day.day.day.isBefore(today)) day.meals.firstOrNull() else day.meals.lastOrNull())?.order ?: 0
    }

    fun servedMeal(day: DayWithMeals, today: LocalDate): MealEntity? = servedOrder(day, today).let { order -> day.meals.firstOrNull { it.order == order } }

    fun serve(order: Int, day: DayWithMeals) {
        advance?.cancel()
        served[day.day.dayKey] = order
    }

    /** Statut d'un repas ; noté, le prochain repas à cocher est servi un instant après. */
    fun set(day: DayWithMeals, meal: MealEntity, status: MealStatus, fraction: Double? = null) {
        val key = day.day.dayKey
        served[key] = meal.order
        actions.setStatus(meal.id, status, fraction)
        advance?.cancel()
        if (status == MealStatus.PLANNED) return
        advance = scope.launch {
            delay(1100)
            latest[key]?.meals?.firstOrNull { it.status == MealStatus.PLANNED && it.id != meal.id }?.let { served[key] = it.order }
        }
    }

    fun undoableSkips(day: DayWithMeals): List<Long> = skipped?.takeIf { it.first == day.day.dayKey }?.second.orEmpty()

    fun skipRemaining(day: DayWithMeals) { scope.launch { skipped = day.day.dayKey to actions.skipRemaining(day.day.id) } }

    fun undoSkips(day: DayWithMeals) {
        actions.restorePlanned(undoableSkips(day))
        skipped = null
    }
}

@Composable
fun rememberDayLogger(actions: JournalActions): DayLogger {
    val scope = rememberCoroutineScope()
    return remember { DayLogger(scope) }.also { it.actions = actions }
}

/** Assiette d'un jour : une part par repas, reste à manger au centre (spec 035). */
@Composable
fun DayPlate(day: DayWithMeals, logger: DayLogger, today: LocalDate, targets: NutritionTargets?, modifier: Modifier = Modifier, side: Dp = 300.dp) {
    val parts = day.meals.map { meal ->
        val status = when (meal.status) {
            MealStatus.PLANNED -> null
            MealStatus.EATEN -> meal.eatenFraction?.let { fractionText(it) } ?: stringResource(R.string.mange_8e1d)
            MealStatus.SKIPPED -> stringResource(R.string.saute)
        }
        PlatePart(
            meal.order, maxOf(meal.kcal, 1.0), Theme.palette.of(meal.type), meal.arts(),
            when (meal.status) {
                MealStatus.PLANNED -> PlatePart.State.Planned
                MealStatus.EATEN -> PlatePart.State.Eaten(meal.eatenFraction ?: 1.0)
                MealStatus.SKIPPED -> PlatePart.State.Skipped
            },
            listOfNotNull("${mealTypeLabel(meal.type)} : ${meal.name}", Format.kcal(meal.kcal), status).joinToString(", "),
        )
    }
    PlateView(parts, logger.servedOrder(day, today), { logger.serve(it, day) }, modifier, side) {
        // Jusqu'à aujourd'hui : reste à manger, ou mangé une fois dans la cible à 50 kcal près ; jour à venir : prévu.
        val target = (targets?.targetKcal ?: 0).toDouble()
        val ahead = day.day.day.isAfter(today)
        val actual = day.actualTotals.kcal
        val left = target - actual
        val onTarget = !ahead && app.shreddish.core.Totals.isOnTarget(actual, target)
        val value = if (ahead) day.plannedTotals.kcal else if (target > 0 && !onTarget) kotlin.math.abs(left) else actual
        val over = !ahead && !onTarget && target > 0 && left < 0
        val unit = side / 300.dp
        CapFont(1f) {
            Column(Modifier.semantics(mergeDescendants = true) {}.testTag("actualKcal"), horizontalAlignment = Alignment.CenterHorizontally) {
                // « Dentro del objetivo » : réduit pour tenir dans le rond.
                FitText(
                    if (ahead) stringResource(R.string.prevu_8a15) else if (target <= 0) stringResource(R.string.mange_8e1d) else if (onTarget) stringResource(R.string.dans_la_cible) else if (over) stringResource(R.string.au_dessus) else stringResource(R.string.reste_6813),
                    Type.display(14, FontWeight.Bold).let { it.copy(fontSize = it.fontSize * unit) }, Modifier.widthIn(max = 98.dp * unit), color = if (onTarget) Theme.palette.success else if (over) Theme.palette.tomatoInk else Theme.palette.muted, minScale = 0.6f,
                )
                RollingText(Format.number(value, 0), Type.display(if (value >= 1000) 38 else 44).let { it.copy(fontSize = it.fontSize * unit, lineHeight = it.lineHeight * unit, color = Theme.palette.ink) })
                Text(if (target > 0) "/ ${Format.kcal(target)}" else "kcal", style = Type.caption(), color = Theme.palette.muted, maxLines = 1)
            }
        }
    }
}

/** Repas servi : heure, nom, chiffres, fiche ; « Mangé », « Moitié », « Sauté ». */
@Composable
fun ServedMealCard(
    day: DayWithMeals, meal: MealEntity, logger: DayLogger, access: DayAccess, allergies: List<String>, isNext: Boolean, points: Boolean = true,
    open: (Long) -> Unit, replace: () -> Unit, choosePart: () -> Unit,
) {
    val tint = Theme.palette.of(meal.type)
    val view = rememberHapticView()
    fun set(status: MealStatus, fraction: Double? = null) {
        when (status) { MealStatus.EATEN -> Haptics.confirm(view); MealStatus.SKIPPED -> Haptics.reject(view); else -> Unit }
        logger.set(day, meal, status, fraction)
    }
    Box(Modifier.testTag(if (isNext) "nextMeal" else "servedCard")) {
        // Pointe vers l'assiette, sous la carte.
        if (points) Box(Modifier.align(Alignment.TopCenter).offset(y = (-7).dp).graphicsLayer { rotationZ = 45f }.size(22.dp).background(Theme.palette.card, RoundedCornerShape(5.dp)))
        Column(Modifier.fillMaxWidth().zoom("meal-${meal.id}", 28.dp).cardBackground(28.dp).padding(16.dp), Arrangement.spacedBy(14.dp)) {
            Row(
                Modifier.fillMaxWidth().tap(pressed = 0.98f, onLongClick = if (access.isEditable) replace else null) { open(meal.id) }.testTag("openMeal"),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                    Text(listOfNotNull(meal.time, mealTypeLabel(meal.type)).joinToString(" · "), style = Type.note(FontWeight.Bold), color = tint.ink)
                    Text(meal.name, style = Type.display(22), color = Theme.palette.ink)
                    Text("${Format.kcal(meal.kcal)} · ${meal.prepMinutes} min · ${Format.cost(meal.costEur)}", style = Type.note(), color = Theme.palette.muted)
                }
                RoundLabel("right", kind = RoundKind.WELL, iconSize = 20.dp)
            }
            if (AllergyGuard.conflict(meal.dto, allergies) != null) Tag(stringResource(R.string.allergene_possible_c087), icon = "alert", tint = Theme.palette.action)
            if (access.logs) AnimatedContent(meal.status, label = "actions", transitionSpec = { fadeIn(tween(220)) togetherWith fadeOut(tween(120)) }) { status -> ServedActions(status, meal, choosePart, ::set) }
        }
    }
}

@Composable
private fun ServedActions(status: MealStatus, meal: MealEntity, choosePart: () -> Unit, set: (MealStatus, Double?) -> Unit) {
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val undo: @Composable () -> Unit = {
        MarketButton(stringResource(R.string.annuler), Modifier.testTag("servedUndo"), kind = ButtonKind.Calm, hugging = true) { set(MealStatus.PLANNED, null) }
    }
    when (status) {
        MealStatus.PLANNED -> {
            val half: @Composable (Modifier) -> Unit = { MarketButton(stringResource(R.string.moitie), it.testTag("markHalf"), kind = ButtonKind.Calm, hugging = true) { set(MealStatus.EATEN, 0.5) } }
            val skip: @Composable (Modifier) -> Unit = { MarketButton(stringResource(R.string.saute), it.testTag("markSkipped"), kind = ButtonKind.Calm, hugging = true) { set(MealStatus.SKIPPED, null) } }
            val eaten: @Composable (Modifier) -> Unit = { MarketButton(stringResource(R.string.mange_8e1d), it.testTag("markEaten"), icon = "check") { set(MealStatus.EATEN, null) } }
            // Trois mots trop larges pour une ligne (grande police, « Ausgelassen ») : « Mangé » sur la sienne, les deux autres dessous.
            val style = Type.body(FontWeight.Bold)
            val words = listOf(stringResource(R.string.mange_8e1d), stringResource(R.string.moitie), stringResource(R.string.saute))
            val needed = with(density) { words.sumOf { measurer.measure(it, style, maxLines = 1, softWrap = false).size.width }.toDp() } + (58 + 40 + 40 + 16 + 4).dp
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                if (needed > maxWidth) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    eaten(Modifier)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { half(Modifier.weight(1f)); skip(Modifier.weight(1f)) }
                } else Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { eaten(Modifier.weight(1f)); half(Modifier); skip(Modifier) }
            }
        }
        MealStatus.EATEN -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            MarketButton(
                fractionText(meal.eatenFraction ?: 1.0), Modifier.weight(1f).testTag("servedPart"), icon = "check",
                kind = ButtonKind.Tinted(Theme.palette.leaf.let { Tint(it.ink, it.soft, it.bar) }), onClick = choosePart,
            )
            undo()
        }
        MealStatus.SKIPPED -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f).heightIn(min = 56.dp).background(Theme.palette.well, RoundedCornerShape(28.dp)).padding(horizontal = 16.dp, vertical = 8.dp), contentAlignment = Alignment.Center) {
                Text(stringResource(R.string.repas_saute), style = Type.body(FontWeight.Bold), color = Theme.palette.muted, textAlign = TextAlign.Center)
            }
            undo()
        }
    }
}

/** Macros du jour : mangées jusqu'à aujourd'hui, prévues ensuite ; écart du jour prévu à la cible (FR-011, FR-018b, spec 004). */
@Composable
fun DayMacros(day: DayWithMeals, targets: NutritionTargets?, today: LocalDate, modifier: Modifier = Modifier) {
    val ahead = day.day.day.isAfter(today)
    val totals = if (ahead) day.plannedTotals else day.actualTotals
    Column(modifier.padding(horizontal = 4.dp), Arrangement.spacedBy(14.dp)) {
        MacroGauges(listOf(
            GaugeValue(stringResource(R.string.proteines_3171), totals.proteinG, targets?.proteinG?.toDouble(), Theme.palette.protein),
            GaugeValue(stringResource(R.string.glucides_5e60), totals.carbsG, targets?.carbsG?.toDouble(), Theme.palette.carbs),
            GaugeValue(stringResource(R.string.lipides_ad09), totals.fatG, targets?.fatG?.toDouble(), Theme.palette.fat),
        ))
        if (day.meals.isNotEmpty() && targets != null) {
            val planned = day.plannedTotals
            val deviation = Totals.deviation(planned, targets.targetKcal.toDouble())
            val off = Totals.isOffTarget(deviation)
            val carbs = if (targets.carbsG > 0) planned.carbsG / targets.carbsG - 1 else 0.0
            if (off || ahead || carbs > 0.15) Wrap {
                if (off) Tag(stringResource(R.string.hors_cible, Format.percent(deviation, signed = true)), icon = "alert", tint = Theme.palette.action)
                else if (ahead) Tag(stringResource(R.string.dans_la_cible), icon = "check", tint = Theme.palette.leaf)
                if (carbs > 0.15) Tag(stringResource(R.string.glucides_5049, Format.percent(carbs, signed = true)), Modifier.testTag("carbsBadge"), tint = Theme.palette.carbs)
            }
        }
    }
}

/** « Quelle part ? » : assiette entamée, part mangée, sauté, remis à prévu, remplacé. */
@Composable
fun PartSheet(meal: MealEntity, set: (MealStatus, Double?) -> Unit, replace: (() -> Unit)?) {
    val close = LocalSheetClose.current ?: {}
    var fraction by rememberSaveable { mutableDoubleStateOf(if (meal.status == MealStatus.EATEN) meal.eatenFraction ?: 1.0 else 1.0) }
    val shown by animateFloatAsState(fraction.toFloat(), if (reduceMotion()) tween(0) else spring(dampingRatio = 0.8f, stiffness = 200f), label = "part")
    fun done(status: MealStatus, part: Double? = null) { set(status, part); close() }
    SheetPage(stringResource(R.string.quelle_part), subtitle = meal.name) {
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
            Box(Modifier.padding(bottom = 14.dp)) {
                StillPlate(emptyList(), 220.dp)
                StillPlate(arrange(meal.arts()), 220.dp, Modifier.partOf(shown))
            }
            RollingText(Format.kcal(meal.kcal * fraction), Type.display(34).copy(color = Theme.palette.ink))
            Text(fractionText(fraction), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.muted)
        }
        SegmentBar(listOf(Segment(0.25, "¼"), Segment(0.5, "½"), Segment(0.75, "¾"), Segment(1.0, stringResource(R.string.tout))), fraction) { fraction = it }
        MarketButton(stringResource(R.string.enregistrer_la_part), Modifier.testTag("savePart"), icon = "check") { done(MealStatus.EATEN, fraction) }
        RowCard {
            LinkRow(stringResource(R.string.saute), detail = stringResource(R.string.reste_dans_ton_stock), icon = "x") { done(MealStatus.SKIPPED) }
            if (meal.status != MealStatus.PLANNED) LinkRow(stringResource(R.string.remettre_a_prevu_3d78), icon = "hist") { done(MealStatus.PLANNED) }
            replace?.let { LinkRow(stringResource(R.string.remplacer_ce_repas), icon = "swap", onClick = it) }
        }
    }
}
