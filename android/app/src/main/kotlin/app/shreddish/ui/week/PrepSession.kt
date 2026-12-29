package app.shreddish.ui.week

import android.content.Context
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ai.RecipeWriter
import app.shreddish.core.Aisle
import app.shreddish.core.FoodArt
import app.shreddish.core.PrepSessionDTO
import app.shreddish.core.ShoppingListBuilder
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.market.*
import app.shreddish.ui.meal.TimelineStep
import app.shreddish.ui.meal.quantityText
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import java.time.LocalDate

/** Sessions de batch cooking d'un planning (portage de `PrepSessionView`, spec 025 FR-2506), pour le foyer entier. */
@Composable
fun PrepSessionScreen(
    plan: PlanWithDays, initial: Int?, today: LocalDate, portions: Double, writing: Boolean, fillMissing: () -> Unit, openMeal: (Long) -> Unit, back: () -> Unit,
) {
    // Déroulé manquant ou périmé : écrit tout de suite.
    LaunchedEffect(Unit) { fillMissing() }
    val sessions = plan.plan.prepSessions
    fun day(session: PrepSessionDTO) = plan.plan.startDay.plusDays(session.dayOffset.toLong())
    val default = sessions.firstOrNull { !day(it).isBefore(today) }?.index ?: sessions.lastOrNull()?.index
    var selected by rememberSaveable { mutableStateOf(initial) }
    val index = selected ?: default
    val session = sessions.firstOrNull { it.index == index }
    SubPage(
        stringResource(R.string.batch_cooking_31e9), back, subtitle = session?.let { Format.capitalizedFirst(Format.day(day(it))) }, tint = Theme.palette.action,
        art = if (session == null) null else "casserole", spacing = 28.dp,
    ) {
        // « Dim 3 · 4 repas ».
        if (sessions.size > 1 && index != null) SegmentBar(
            sessions.map { item ->
                val count = plan.days.flatMap { it.meals }.count { it.prepSessionRef == item.index }
                Segment(item.index, Format.capitalizedFirst(Format.date(day(item), "EEEd")) + " · " + pluralStringResource(R.plurals.repas_f580, count, count))
            }, index, Modifier.testTag("prepSessionPicker"),
        ) { selected = it }
        if (session != null) key(session.index) { SessionContent(plan, RecipeWriter.content(plan, session, portions), portions, writing, openMeal) }
        else NoSession(back)
    }
}

/** Planning sans session (repas liés remplacés ou régénérés) : message plutôt qu'une page vide, comme iOS. */
@Composable
private fun NoSession(back: () -> Unit) =
    Column(Modifier.fillMaxWidth().padding(top = 40.dp).testTag("noPrepSession"), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
        FoodImage("casserole", 150.dp, Modifier.sway())
        Text(stringResource(R.string.plus_de_session_de_batch_cooking), style = Type.display(28), color = Theme.palette.ink, textAlign = TextAlign.Center)
        Text(stringResource(R.string.les_repas_lies_ont_ete_remplaces_ou), style = Type.body(), color = Theme.palette.muted, textAlign = TextAlign.Center)
        MarketButton(stringResource(R.string.retour_a_la_semaine), Modifier.padding(top = 14.dp), kind = ButtonKind.Calm, onClick = back)
    }

/** Une session : en-tête, à préparer, déroulé à cocher, repas préparés, conservation. */
@Composable
private fun SessionContent(plan: PlanWithDays, content: RecipeWriter.SessionContent, portions: Double, writing: Boolean, openMeal: (Long) -> Unit) {
    val context = LocalContext.current
    val store = remember { context.getSharedPreferences("prep_progress", Context.MODE_PRIVATE) }
    val key = "prepProgress-${plan.plan.id}-${content.session.index}-${content.signature}"
    var done by remember(key) { mutableStateOf(store.getStringSet(key, emptySet())!!.mapNotNull { it.toIntOrNull() }.toSet()) }
    fun save(value: Set<Int>) { done = value; store.edit().putStringSet(key, value.map { it.toString() }.toSet()).apply() }
    val session = content.session
    val steps = session.displaySteps
    val mealDays = plan.days.filter { d -> d.meals.any { m -> content.meals.any { it.id == m.id } } }
    val lastDay = mealDays.maxOfOrNull { it.day.day }
    // Astuces acceptées du planning (découpe, fait maison) comme dans les courses (`BatchPlan.content` iOS).
    val hacks by app.shreddish.data.PlanHackStore.revision.collectAsState()
    val ingredients = remember(content.signature, hacks) {
        ShoppingListBuilder.build(
            // Sans le riz cuit le jour même (FR-3313).
            content.prepIngredients.map { it.copy(quantity = it.quantity * portions, costEur = it.costEur * portions) },
            accepted = app.shreddish.core.PlanHacks.accepted(app.shreddish.data.PlanHackStore.uses(plan.plan.id)),
        )
    }
    val view = rememberHapticView()
    val finished = steps.isNotEmpty() && done.size >= steps.size
    var wasDone by remember { mutableStateOf(finished) }
    LaunchedEffect(finished) { if (finished && !wasDone) Haptics.confirm(view); wasDone = finished }

    val progress = if (steps.isEmpty()) 0.0 else done.size.toDouble() / steps.size
    MarketCard(spacing = 18.dp) {
        Text(session.title, style = Type.display(22), color = Theme.palette.ink)
        CapFont(1.4f) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                HeroStat(Format.shortDuration(session.displayDuration), stringResource(R.string.en_cuisine))
                HeroStat("${content.meals.size}", stringResource(R.string.repas_prets))
                lastDay?.let { HeroStat(Format.capitalizedFirst(weekdayName(it)), stringResource(R.string.a_manger_d_ici)) }
            }
        }
        LunchBoxes(content.meals.size, progress)
        if (steps.isNotEmpty()) Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            MarketBar(progress)
            Text(
                if (finished) stringResource(R.string.session_terminee_bon_appetit) else stringResource(R.string.sur_etapes_faites, done.size, steps.size), style = Type.note(FontWeight.Bold),
                color = if (finished) Theme.palette.leaf.ink else Theme.palette.ink,
            )
        }
    }
    if (ingredients.isNotEmpty()) Column(Modifier.testTag("prepIngredients"), Arrangement.spacedBy(12.dp)) {
        SectionHead(stringResource(R.string.a_preparer), note = pluralStringResource(R.plurals.ingredients_d28a, ingredients.size, ingredients.size))
        TileGrid(98.dp) {
            for (line in ingredients) Column(
                Modifier.background(aisleTint(line.aisle).soft, RoundedCornerShape(22.dp)).heightIn(min = 118.dp).padding(horizontal = 8.dp, vertical = 12.dp).semantics(mergeDescendants = true) {},
                Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally,
            ) {
                FoodImage(remember(line.name, line.aisle) { FoodArt.art(line.name, line.aisle) }, 46.dp, Modifier.padding(bottom = 4.dp))
                Text(quantityText(line.totalQuantity, line.unit), style = Type.sub(FontWeight.Bold), color = Theme.palette.ink, textAlign = TextAlign.Center)
                Text(line.name, style = Type.caption(), color = Theme.palette.muted, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
    }
    Column(Modifier.testTag("prepSteps"), Arrangement.spacedBy(14.dp)) {
        SectionHead(stringResource(R.string.deroule)) {
            if (!content.isWritten) if (writing) CircularProgressIndicator(Modifier.size(20.dp), color = Theme.palette.accent, strokeWidth = 2.5.dp) else Tag(stringResource(R.string.esquisse))
        }
        if (!content.isWritten) NoteText(stringResource(R.string.le_deroule_detaille_avec_les_quantites_de), Modifier.padding(horizontal = 4.dp))
        val current = steps.indices.firstOrNull { it !in done }
        Column {
            steps.forEachIndexed { index, step ->
                TimelineStep(index + 1, step, index in done, index == current, index == steps.size - 1) { save(if (index in done) done - index else done + index) }
            }
        }
    }
    Column(Modifier.testTag("prepMeals"), Arrangement.spacedBy(12.dp)) {
        SectionHead(stringResource(R.string.repas_prepares_4801))
        RowCard {
            for (d in mealDays) for (meal in d.meals.filter { m -> content.meals.any { it.id == m.id } }) MarketRow(
                meal.name, Modifier.tap(pressed = 0.98f) { openMeal(meal.id) }, listOfNotNull(Format.capitalizedFirst(weekdayName(d.day.day)), mealTypeLabel(meal.type), meal.time).joinToString(" · "),
                leading = { MealArtTile(meal.type, meal.arts(2), 50.dp) },
            ) { RowChevron() }
        }
    }
    SoftCard(Theme.palette.fat, Modifier.fillMaxWidth(), spacing = 13.dp) {
        val ink = Theme.palette.fat.ink
        Text(stringResource(R.string.conservation), Modifier.semantics { heading() }, style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink)
        Tip("clock", stringResource(R.string.au_frigo_moins_de_2_h_apres))
        Tip("box", stringResource(R.string.petites_boites_peu_epaisses_une_par_repas))
        Tip("snow", stringResource(R.string.zone_la_plus_froide_entre_0_et))
        lastDay?.let { Tip("cal", stringResource(R.string.a_manger_d_ici_3_jours_au, weekdayName(it))) }
        // Riz : 24 h au plus une fois cuit (spec 033, FR-3313).
        val rice = app.shreddish.ui.meal.riceSessionLines(app.shreddish.ui.meal.rememberRiceLeftoverText(plan), content.session, portions)
        if (rice.isNotEmpty()) {
            Box(Modifier.fillMaxWidth().height(1.dp).background(ink.copy(alpha = 0.15f)))
            Row(Modifier.semantics(mergeDescendants = true) {}.testTag("sessionRice"), Arrangement.spacedBy(12.dp)) {
                FoodImage("riz", 36.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) { for (line in rice) Text(line, style = Type.sub(), color = Theme.palette.ink) }
            }
        }
        NoteText(stringResource(R.string.reperes_sante_publique_france_manger_bouger), color = ink)
    }
}

/** Jour en toutes lettres, casse de la langue (« lundi », « Montag ») : `Format.weekdayName` iOS. */
private fun weekdayName(day: LocalDate) = day.dayOfWeek.getDisplayName(java.time.format.TextStyle.FULL, java.util.Locale.getDefault())

/** Teinte d'un rayon (à préparer, étals, étagères). */
@Composable
fun aisleTint(aisle: Aisle): Tint = when (aisle) {
    Aisle.FRUITS_LEGUMES -> Theme.palette.leaf
    Aisle.VIANDE_POISSON -> Theme.palette.protein
    Aisle.CREMERIE, Aisle.SURGELES -> Theme.palette.fat
    Aisle.BOULANGERIE, Aisle.EPICERIE -> Theme.palette.budget
    Aisle.AUTRE -> Theme.palette.plum
}

@Composable
private fun RowScope.HeroStat(value: String, label: String) = Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(1.dp), Alignment.CenterHorizontally) {
    FitText(value, Type.display(24), color = Theme.palette.ink, minScale = 0.6f, textAlign = TextAlign.Center)
    NoteText(label, align = TextAlign.Center)
}

@Composable
private fun Tip(icon: String, text: String) = Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
    Ico(icon, 21.dp, tint = Theme.palette.fat.ink)
    Text(text, Modifier.weight(1f), style = Type.sub(), color = Theme.palette.ink)
}

/** Boîtes repas qui se remplissent avec les étapes faites. */
@Composable
private fun LunchBoxes(count: Int, filled: Double) {
    val shown = minOf(count, 10)
    val full = (shown * filled).toInt()
    val p = Theme.palette
    Row(Modifier.fillMaxWidth().wrapContentWidth().widthIn(max = 420.dp).fillMaxWidth().clearAndSetSemantics { }, Arrangement.spacedBy(7.dp)) {
        for (index in 0 until shown) {
            val lid by animateFloatAsState(if (index < full) 1f else 0f, if (reduceMotion()) snap() else spring(dampingRatio = 0.5f, stiffness = 260f), label = "box")
            Canvas(Modifier.weight(1f).height(27.dp).graphicsLayer { alpha = 0.28f + 0.72f * lid.coerceIn(0f, 1f); scaleX = 0.94f + 0.06f * lid; scaleY = scaleX }) {
                val cap = 6.dp.toPx()
                drawRoundRect(p.accent, Offset(0f, 3.dp.toPx() * lid), Size(size.width, cap), CornerRadius(cap / 2))
                val box = Path().apply {
                    val r = CornerRadius(8.dp.toPx())
                    addRoundRect(RoundRect(2.dp.toPx(), 11.dp.toPx(), size.width - 2.dp.toPx(), size.height, bottomLeftCornerRadius = r, bottomRightCornerRadius = r))
                }
                drawPath(box, p.carbs.bar)
            }
        }
    }
}
