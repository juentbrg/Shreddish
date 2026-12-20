package app.shreddish.ui.week

import app.shreddish.ui.Feedback
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.Haptics
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AcUnit
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Inventory2
import androidx.compose.material.icons.outlined.OutdoorGrill
import androidx.compose.material.icons.outlined.Timer
import androidx.compose.material.icons.outlined.TakeoutDining
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ai.RecipeWriter
import app.shreddish.core.MeasureUnit
import app.shreddish.core.PrepSessionDTO
import app.shreddish.core.ShoppingListBuilder
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.Format
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.meal.aisleColor
import app.shreddish.ui.meal.quantityText
import app.shreddish.ui.theme.Theme
import java.time.LocalDate

/** Sessions de batch cooking d'un planning (portage de `PrepSessionView`, spec 025 FR-2506), pour le foyer entier. */
@Composable
fun PrepSessionScreen(
    plan: PlanWithDays, initial: Int?, today: LocalDate, portions: Double, writing: Boolean, fillMissing: () -> Unit, openMeal: (Long) -> Unit, back: () -> Unit,
) {
    LaunchedEffect(Unit) { fillMissing() }
    val sessions = plan.plan.prepSessions
    val default = sessions.firstOrNull { !plan.plan.startDay.plusDays(it.dayOffset.toLong()).isBefore(today) }?.index ?: sessions.lastOrNull()?.index
    var selected by rememberSaveable { mutableStateOf(initial) }
    val index = selected ?: default
    PushedScreen(stringResource(R.string.batch_cooking_31e9), back, inline = true) {
        if (sessions.size > 1) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.testTag("prepSessionPicker")) {
                for (session in sessions) {
                    val isSelected = session.index == index
                    val count = plan.days.flatMap { it.meals }.count { it.prepSessionRef == session.index }
                    Column(
                        Modifier.weight(1f).heightIn(min = 52.dp).background(if (isSelected) Theme.palette.accent else Theme.palette.card, RoundedCornerShape(16.dp))
                            .clickable { selected = session.index }.padding(8.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        val ink = if (isSelected) Theme.palette.onAccent else Theme.palette.ink
                        val day = plan.plan.startDay.plusDays(session.dayOffset.toLong())
                        Text(Format.capitalizedFirst(Format.date(day, "EEEd")), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = ink)
                        Text(pluralStringResource(R.plurals.repas_f580, count, count), style = MaterialTheme.typography.labelSmall, color = ink)
                    }
                }
            }
        }
        val session = sessions.firstOrNull { it.index == index }
        if (session != null) SessionContent(plan, RecipeWriter.content(plan, session, portions), portions, writing, openMeal)
        else NoSession()
    }
}

/** Planning sans session (repas liés remplacés ou régénérés) : message plutôt qu'une page vide, comme iOS. */
@Composable
private fun NoSession() {
    Column(Modifier.fillMaxWidth().padding(vertical = 48.dp).testTag("noPrepSession"), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(Icons.Outlined.OutdoorGrill, null, tint = Theme.palette.accent, modifier = Modifier.size(44.dp))
        Text(stringResource(R.string.plus_de_session_de_batch_cooking), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        Text(stringResource(R.string.les_repas_lies_ont_ete_remplaces_ou), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
    }
}

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun SessionContent(plan: PlanWithDays, content: RecipeWriter.SessionContent, portions: Double, writing: Boolean, openMeal: (Long) -> Unit) {
    val context = LocalContext.current
    val store = remember { context.getSharedPreferences("prep_progress", Context.MODE_PRIVATE) }
    val key = "prepProgress-${plan.plan.id}-${content.session.index}-${content.signature}"
    var done by remember(key) { mutableStateOf(store.getStringSet(key, emptySet())!!.mapNotNull { it.toIntOrNull() }.toSet()) }
    fun save(value: Set<Int>) { done = value; store.edit().putStringSet(key, value.map { it.toString() }.toSet()).apply() }
    val session = content.session
    val steps = session.displaySteps
    val day = plan.plan.startDay.plusDays(session.dayOffset.toLong())
    val mealDays = plan.days.filter { d -> d.meals.any { m -> content.meals.any { it.id == m.id } } }
    val lastDay = mealDays.maxOfOrNull { it.day.day }
    val finished = steps.isNotEmpty() && done.size == steps.size
    // Astuces acceptées du planning (découpe, fait maison) comme dans les courses (`BatchPlan.content` iOS).
    val hacks by app.shreddish.data.PlanHackStore.revision.collectAsState()
    val ingredients = remember(content.signature, hacks) {
        ShoppingListBuilder.build(
            // Sans le riz cuit le jour même (FR-3313).
            content.prepIngredients.map { it.copy(quantity = it.quantity * portions, costEur = it.costEur * portions) },
            accepted = app.shreddish.core.PlanHacks.accepted(app.shreddish.data.PlanHackStore.uses(plan.plan.id)),
        )
    }
    // En-tête.
    Column(Modifier.fillMaxWidth().background(Theme.palette.wheat, RoundedCornerShape(26.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
            Box(Modifier.size(58.dp).background(if (finished) Theme.palette.success else Theme.palette.wheatInk, RoundedCornerShape(18.dp)), contentAlignment = Alignment.Center) {
                Icon(if (finished) Icons.Outlined.Check else Icons.Outlined.OutdoorGrill, null, tint = Theme.palette.onAccent)
            }
            Column {
                Text(Format.capitalizedFirst(Format.day(day)), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.wheatInk)
                Text(session.title, style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            HeroStat(Icons.Outlined.Timer, Format.shortDuration(session.displayDuration), stringResource(R.string.en_cuisine))
            HeroStat(Icons.Outlined.TakeoutDining, "${content.meals.size}", stringResource(R.string.repas_prets))
            lastDay?.let { HeroStat(Icons.Outlined.CalendarMonth, Format.capitalizedFirst(weekdayName(it)), stringResource(R.string.a_manger_d_ici)) }
        }
        if (steps.isNotEmpty()) {
            app.shreddish.ui.FillingBar(done.size.toDouble() / steps.size, Theme.palette.success, Theme.palette.card.copy(alpha = 0.7f), 8)
            val view = rememberHapticView()
            val allDone = done.size >= steps.size
            var wasDone by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(allDone) }
            androidx.compose.runtime.LaunchedEffect(allDone) { if (allDone && !wasDone) Haptics.confirm(view); wasDone = allDone }
            Text(
                if (finished) stringResource(R.string.session_terminee_bon_appetit) else stringResource(R.string.sur_etapes_faites, done.size, steps.size),
                style = MaterialTheme.typography.labelMedium, color = if (finished) Theme.palette.success else Theme.palette.wheatInk,
            )
        }
    }
    // À préparer.
    if (ingredients.isNotEmpty()) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.testTag("prepIngredients")) {
            Title(stringResource(R.string.a_preparer), pluralStringResource(R.plurals.ingredients_d28a, ingredients.size, ingredients.size))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp), maxItemsInEachRow = 2) {
                for (line in ingredients) {
                    Row(Modifier.weight(1f).heightIn(min = 56.dp).background(Theme.palette.card, RoundedCornerShape(14.dp)).padding(10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Box(Modifier.padding(top = 5.dp).size(8.dp).background(aisleColor(line.aisle), CircleShape))
                        Column {
                            Text(line.name, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink, maxLines = 2)
                            Text(quantityText(line.totalQuantity, line.unit), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
                        }
                    }
                }
            }
        }
    }
    // Déroulé.
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(24.dp)).padding(16.dp).testTag("prepSteps"), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.deroule), Modifier.weight(1f), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
            if (!content.isWritten) {
                if (writing) CircularProgressIndicator(Modifier.size(18.dp), color = Theme.palette.accent, strokeWidth = 2.dp)
                else Text(stringResource(R.string.esquisse), style = MaterialTheme.typography.labelMedium, color = Theme.palette.muted)
            }
        }
        if (!content.isWritten) Text(stringResource(R.string.le_deroule_detaille_avec_les_quantites_de), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        steps.forEachIndexed { index, step ->
            val isDone = index in done
            val current = steps.indices.firstOrNull { it !in done } == index
            Row(Modifier.fillMaxWidth().clickable { save(if (isDone) done - index else done + index) }, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Box(
                    Modifier.size(30.dp).background(when { isDone -> Theme.palette.success; current -> Theme.palette.accent; else -> Theme.palette.paper }, CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    if (isDone) Icon(Icons.Outlined.Check, null, tint = Theme.palette.onAccent, modifier = Modifier.size(16.dp))
                    else Text("${index + 1}", style = MaterialTheme.typography.labelMedium, color = if (current) Theme.palette.onAccent else Theme.palette.muted)
                }
                Text(
                    step, Modifier.weight(1f).padding(top = 4.dp), style = MaterialTheme.typography.bodyMedium, fontWeight = if (current) FontWeight.SemiBold else FontWeight.Normal,
                    color = if (isDone) Theme.palette.muted else Theme.palette.ink, textDecoration = if (isDone) TextDecoration.LineThrough else null,
                )
            }
        }
    }
    // Repas préparés.
    Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.testTag("prepMeals")) {
        Title(stringResource(R.string.repas_prepares_4801))
        for (d in mealDays) {
            Text(Format.capitalizedFirst(Format.weekdayLong(d.day.day)), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.muted)
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (meal in d.meals.filter { m -> content.meals.any { it.id == m.id } }) MealChip(meal) { openMeal(meal.id) }
            }
        }
    }
    // Conservation.
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Title(stringResource(R.string.conservation))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp), maxItemsInEachRow = 2) {
            Tip(Icons.Outlined.Timer, stringResource(R.string.au_frigo_moins_de_2_h_apres))
            Tip(Icons.Outlined.Inventory2, stringResource(R.string.petites_boites_peu_epaisses_une_par_repas))
            Tip(Icons.Outlined.AcUnit, stringResource(R.string.zone_la_plus_froide_entre_0_et))
            lastDay?.let { Tip(Icons.Outlined.CalendarMonth, stringResource(R.string.a_manger_d_ici_3_jours_au, weekdayName(it))) }
        }
        // Riz : 24 h au plus une fois cuit (spec 033, FR-3313).
        val rice = app.shreddish.ui.meal.riceSessionLines(app.shreddish.ui.meal.rememberRiceLeftoverText(plan), content.session, portions)
        if (rice.isNotEmpty()) {
            Column(
                Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(16.dp)).padding(12.dp).testTag("sessionRice"),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                for (line in rice) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Icon(Icons.Outlined.TakeoutDining, null, tint = Theme.palette.success)
                        Text(line, style = MaterialTheme.typography.bodySmall, color = Theme.palette.ink)
                    }
                }
            }
        }
        Text(stringResource(R.string.reperes_sante_publique_france_manger_bouger), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
    }
}

/** Jour en toutes lettres, casse de la langue (« lundi », « Montag ») : `Format.weekdayName` iOS. */
private fun weekdayName(day: LocalDate) = day.dayOfWeek.getDisplayName(java.time.format.TextStyle.FULL, java.util.Locale.getDefault())

@Composable
private fun Title(title: String, trailing: String? = null) {
    Row(verticalAlignment = Alignment.Bottom) {
        Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
        trailing?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted) }
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.HeroStat(icon: ImageVector, value: String, label: String) {
    Column(Modifier.weight(1f).background(Theme.palette.card.copy(alpha = 0.75f), RoundedCornerShape(14.dp)).padding(10.dp)) {
        Icon(icon, null, tint = Theme.palette.wheatInk, modifier = Modifier.size(16.dp))
        Text(value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.ExtraBold, color = Theme.palette.ink, maxLines = 1)
        Text(label, style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted, maxLines = 1)
    }
}

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun androidx.compose.foundation.layout.FlowRowScope.Tip(icon: ImageVector, text: String) {
    Column(Modifier.weight(1f).heightIn(min = 110.dp).background(Theme.palette.card, RoundedCornerShape(16.dp)).padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.size(32.dp).background(Theme.palette.successSoft, RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = Theme.palette.success, modifier = Modifier.size(18.dp))
        }
        Text(text, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
    }
}

@Composable
private fun MealChip(meal: MealEntity, open: () -> Unit) {
    Column(Modifier.width(150.dp).height(128.dp).background(Theme.palette.card, RoundedCornerShape(18.dp)).clickable(onClick = open).padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        MealTile(meal.type, 36)
        Text(listOfNotNull(meal.time, mealTypeLabel(meal.type)).joinToString(" · "), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold, color = Theme.palette.muted)
        Text(meal.name, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink, maxLines = 2)
    }
}

/** Jour de batch cooking (`PrepSessionBanner`) : ce que l'on prépare, pour combien de repas, ouvre la session. */
@Composable
fun PrepSessionBanner(session: PrepSessionDTO, meals: Int, isToday: Boolean, open: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).clickable(onClick = open).padding(12.dp).testTag("prepSessionBanner"),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(44.dp).background(Theme.palette.wheat, RoundedCornerShape(14.dp)), contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.OutdoorGrill, null, tint = Theme.palette.wheatInk)
        }
        Column(Modifier.weight(1f)) {
            Text(stringResource(if (isToday) R.string.batch_cooking_aujourd_hui else R.string.batch_cooking_ce_jour), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.wheatInk)
            Text(session.title, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
            Text(androidx.compose.ui.res.pluralStringResource(R.plurals.repas_prepares_7af4, meals, meals, Format.shortDuration(session.displayDuration)), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
        }
    }
}

