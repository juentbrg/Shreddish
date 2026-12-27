package app.shreddish.ui.week

import androidx.compose.foundation.lazy.itemsIndexed
import app.shreddish.ui.pressScale
import app.shreddish.ui.cascadeIn
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.LocalFireDepartment
import androidx.compose.material.icons.outlined.OutdoorGrill
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MealStatus
import app.shreddish.core.MealType
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.Format
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.theme.Theme
import java.time.LocalDate

/** Plannings précédents, consultables hors ligne (FR-013) : une carte par semaine, plats et chiffres clés (`PlanHistoryView`). */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun HistoryScreen(plans: List<PlanWithDays>, today: LocalDate, open: (String) -> Unit, delete: (String) -> Unit, back: () -> Unit) {
    var pending by remember { mutableStateOf<PlanWithDays?>(null) }
    PushedScreen(stringResource(R.string.historique), back, scrolls = false) {
        if (plans.isEmpty()) {
            Column(Modifier.fillMaxSize().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Icon(Icons.Outlined.History, null, tint = Theme.palette.accent, modifier = Modifier.size(44.dp))
                Spacer(Modifier.size(12.dp))
                Text(stringResource(R.string.pas_de_planning), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
                Text(stringResource(R.string.tes_semaines_passees_apparaitront_ici), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted, textAlign = TextAlign.Center)
            }
        } else {
            LazyColumn(Modifier.fillMaxSize().padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                itemsIndexed(plans.sortedByDescending { it.plan.createdAtMillis }, key = { _, it -> it.plan.id }) { index, plan ->
                    val interaction = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
                    Box(Modifier.cascadeIn(minOf(index, 6)).pressScale(interaction).combinedClickable(interactionSource = interaction, indication = null, onClick = { open(plan.plan.id) }, onLongClick = { pending = plan }).testTag("history-${plan.plan.id}")) {
                        HistoryCard(plan, today)
                    }
                }
                item { Spacer(Modifier.size(24.dp + app.shreddish.ui.LocalBottomInset.current)) }
            }
        }
    }
    pending?.let { plan ->
        AlertDialog(
            onDismissRequest = { pending = null },
            title = { Text(stringResource(R.string.supprimer_ce_planning_dcc8)) },
            text = { Text(stringResource(R.string.repas_journal_et_courses_supprimes_irreversible)) },
            confirmButton = { TextButton(onClick = { pending = null; delete(plan.plan.id) }) { Text(stringResource(R.string.supprimer_1acf), color = Theme.palette.tomatoInk) } },
            dismissButton = { TextButton(onClick = { pending = null }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

/** Semaine : période, statut, plats principaux, kcal moyennes et repas cochés. */
@Composable
private fun HistoryCard(plan: PlanWithDays, today: LocalDate) {
    val meals = plan.days.flatMap { it.meals }
    val eaten = meals.count { it.status == MealStatus.EATEN }
    val average = if (plan.days.isEmpty()) 0.0 else plan.days.sumOf { it.plannedTotals.kcal } / plan.days.size
    val dishes = plan.days.flatMap { d -> d.meals.filter { it.type == MealType.LUNCH || it.type == MealType.DINNER } }.map { it.name }.distinct().take(4).joinToString(" · ")
    Column(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(22.dp)).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(Format.shortRange(plan.plan.startDay, plan.endDay), Modifier.weight(1f), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
            if (plan.plan.isCurrent && !plan.endDay.isBefore(today)) {
                Text(
                    stringResource(if (plan.plan.startDay.isAfter(today)) R.string.a_venir_5ae4 else R.string.en_cours),
                    style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.success,
                    modifier = Modifier.background(Theme.palette.successSoft, RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 4.dp),
                )
            }
        }
        Row {
            MealType.entries.filter { type -> meals.any { it.type == type } }.forEachIndexed { index, type ->
                Box(Modifier.offset(x = (-8 * index).dp).border(2.dp, Theme.palette.card, RoundedCornerShape(9.dp))) { MealTile(type, 30) }
            }
        }
        Text(dishes, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted, maxLines = 2)
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
            Stat(Icons.Outlined.LocalFireDepartment, Format.kcal(average))
            Stat(Icons.Outlined.CheckCircle, "$eaten/${meals.size}")
            if (plan.plan.prepSessions.isNotEmpty()) Stat(Icons.Outlined.OutdoorGrill, "Batch")
        }
    }
}

@Composable
private fun Stat(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Icon(icon, null, tint = Theme.palette.ink, modifier = Modifier.size(16.dp))
        Text(text, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
    }
}

/** Planning ouvert depuis l'historique : semaine passée en lecture seule, ou planning en cours. */
@Composable
fun HistoryPlanScreen(
    plan: PlanWithDays, today: LocalDate, busy: Boolean, warning: String?, actions: WeekActions, extras: DayExtras, back: () -> Unit,
    initialOffset: Int? = null, tip: @Composable () -> Unit = {},
) {
    PushedScreen(stringResource(if (plan.plan.isCurrent) R.string.semaine_en_cours else R.string.ancienne_semaine), back, scrolls = false, inline = true) {
        PlanContent(plan, today, warning, busy, actions, extras, initialOffset, tip)
    }
}
