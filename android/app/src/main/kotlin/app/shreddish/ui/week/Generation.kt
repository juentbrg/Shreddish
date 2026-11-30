package app.shreddish.ui.week

import app.shreddish.ui.Feedback
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.Haptics
import androidx.compose.ui.graphics.Color
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ArrowCircleUp
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.shreddish.LiveWeek
import app.shreddish.R
import app.shreddish.core.LiveMeal
import app.shreddish.core.MealType
import app.shreddish.ui.Format
import app.shreddish.ui.PillButton
import app.shreddish.ui.SectionHeader
import app.shreddish.ui.theme.Theme

/**
 * Génération de la semaine en direct (portage de `WeekGenerationView`, spec 017 FR-1717) : jours qui se remplissent
 * plat par plat, dernier plat reçu, kcal qui montent, puis « Ta semaine est prête ».
 */
@Composable
fun WeekGenerationScreen(week: LiveWeek, meals: List<LiveMeal>, isReady: Boolean) {
    // Chaque plat qui arrive : petit tic ; semaine prête : confirmation.
    val view = rememberHapticView()
    androidx.compose.runtime.LaunchedEffect(meals.size) { if (meals.isNotEmpty() && !isReady) Haptics.tick(view) }
    androidx.compose.runtime.LaunchedEffect(isReady) { if (isReady) Haptics.confirm(view) }
    Column(
        Modifier.fillMaxSize().background(Theme.palette.paper).safeDrawingPadding().verticalScroll(rememberScrollState())
            .padding(horizontal = 20.dp, vertical = 24.dp).testTag("weekGeneration"),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(20.dp),
    ) {
        Box(Modifier.size(64.dp), contentAlignment = Alignment.Center) {
            if (isReady) Icon(Icons.Outlined.CheckCircle, null, tint = Theme.palette.success, modifier = Modifier.size(56.dp))
            else CircularProgressIndicator(color = Theme.palette.accent, strokeWidth = 5.dp, modifier = Modifier.size(52.dp))
        }
        AnimatedContent(isReady, label = "titre") { ready ->
            Text(
                stringResource(if (ready) R.string.ta_semaine_est_prete else R.string.preparation_de_ta_semaine),
                style = MaterialTheme.typography.headlineMedium, color = Theme.palette.ink, textAlign = TextAlign.Center,
            )
        }
        Text(
            if (meals.isEmpty()) stringResource(R.string.l_ia_compose_tes_repas_ca_prend)
            else if (meals.size > 1) stringResource(R.string.plats_au_menu, meals.size) else stringResource(R.string.plat_au_menu, meals.size),
            style = MaterialTheme.typography.titleSmall, color = if (meals.isEmpty()) Theme.palette.muted else Theme.palette.accent,
            textAlign = TextAlign.Center, modifier = Modifier.testTag("liveCount"),
        )
        DayGrid(week, meals)
        meals.lastOrNull()?.let { last ->
            Row(
                Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(12.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
            ) {
                MealTile(last.type ?: MealType.LUNCH, 40)
                Column(Modifier.weight(1f)) {
                    Text(Format.capitalizedFirst(Format.weekdayLong(week.startDay.plusDays(last.day.toLong()))), style = MaterialTheme.typography.labelMedium, color = Theme.palette.muted)
                    Text(last.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
        val total = meals.mapNotNull { it.kcal }.sum()
        if (total > 0) Text(Format.kcal(total), style = MaterialTheme.typography.headlineSmall, color = Theme.palette.ink)
    }
}

/** Jours de la période : barre de remplissage selon les plats reçus. */
@Composable
private fun DayGrid(week: LiveWeek, meals: List<LiveMeal>) {
    Column(Modifier.fillMaxWidth().widthIn(max = 560.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for (offset in 0 until week.dayCount) {
            val count = meals.count { it.day == offset }
            val kcal = meals.filter { it.day == offset }.mapNotNull { it.kcal }.sum()
            Row(
                Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(14.dp)).padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text(Format.weekdayShort(week.startDay.plusDays(offset.toLong())), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink, modifier = Modifier.widthIn(min = 40.dp))
                LinearProgressIndicator(
                    progress = { (count.toFloat() / week.mealsPerDay).coerceIn(0f, 1f) },
                    color = Theme.palette.accent, trackColor = Theme.palette.line,
                    modifier = Modifier.weight(1f).height(6.dp),
                )
                Text(if (kcal > 0) Format.kcal(kcal) else "", style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted, modifier = Modifier.widthIn(min = 70.dp), textAlign = TextAlign.End)
            }
        }
    }
}

/** Action IA hors semaine : message et indicateur. */
@Composable
fun BusyOverlay(message: String, liveMeals: List<String> = emptyList()) {
    Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.25f)).testTag("busy"), contentAlignment = Alignment.Center) {
        Column(
            Modifier.padding(32.dp).fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(26.dp)).padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            CircularProgressIndicator(color = Theme.palette.accent)
            Text(message, style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            if (liveMeals.isEmpty()) {
                Text(stringResource(R.string.ca_peut_prendre_jusqu_a_une_minute), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
            } else {
                Text(
                    if (liveMeals.size > 1) stringResource(R.string.plats_au_menu, liveMeals.size) else stringResource(R.string.plat_au_menu, liveMeals.size),
                    style = MaterialTheme.typography.titleSmall, color = Theme.palette.accent,
                )
                // Plats de batch cooking au même nom : identifiés par leur rang.
                Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    liveMeals.takeLast(5).forEach { name ->
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Icon(Icons.Outlined.CheckCircle, null, tint = Theme.palette.success, modifier = Modifier.size(16.dp))
                            Text(name, style = MaterialTheme.typography.bodySmall, color = Theme.palette.ink, maxLines = 1)
                        }
                    }
                }
            }
        }
    }
}

/** Accord avant le premier envoi à OpenAI (portage de `AIConsentView`, spec 017). */
@Composable
fun AIConsentScreen(accept: () -> Unit, later: () -> Unit) {
    Column(
        Modifier.fillMaxSize().background(Theme.palette.paper).safeDrawingPadding().verticalScroll(rememberScrollState()).padding(20.dp).testTag("aiConsent"),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(stringResource(R.string.tes_donnees_et_l_ia), style = MaterialTheme.typography.headlineSmall, color = Theme.palette.ink)
        Text(stringResource(R.string.pour_composer_tes_menus_et_rediger_les), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.ink)
        SectionHeader(stringResource(R.string.envoye))
        for (text in listOf(R.string.tes_cibles_calories_proteines_glucides_lipides_et, R.string.tes_preferences_budget_allergies_regimes_aliments_aimes, R.string.les_noms_et_quantites_d_ingredients_des)) {
            ConsentRow(Icons.Outlined.ArrowCircleUp, stringResource(text))
        }
        SectionHeader(stringResource(R.string.jamais_envoye))
        for (text in listOf(R.string.ton_age_ton_sexe_ta_taille_ton, R.string.ton_journal_tes_pesees_tes_mensurations_tes)) {
            ConsentRow(Icons.Outlined.Lock, stringResource(text))
        }
        PillButton(stringResource(R.string.j_accepte), Modifier.padding(top = 8.dp).testTag("acceptAIConsent"), onClick = accept)
        TextButton(onClick = later, modifier = Modifier.fillMaxWidth()) { Text(stringResource(R.string.pas_maintenant), color = Theme.palette.ink) }
        Text(stringResource(R.string.sans_accord_l_app_fonctionne_sauf_la), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
    }
}

@Composable
private fun ConsentRow(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(icon, null, tint = Theme.palette.accent)
        Text(text, style = MaterialTheme.typography.bodyMedium, color = Theme.palette.ink)
    }
}
