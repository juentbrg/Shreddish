package app.shreddish.ui.week

import androidx.compose.animation.togetherWith
import androidx.compose.runtime.setValue
import androidx.compose.runtime.getValue
import androidx.compose.ui.unit.sp
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.filled.Check
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.animation.core.animateFloat
import app.shreddish.ui.Feedback
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.Haptics
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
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
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.material.icons.automirrored.outlined.ArrowBackIos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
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
 * Génération de la semaine en direct (portage de `WeekGenerationView`, spec 017 FR-1717) : grille des jours qui se
 * remplit plat par plat, dernier plat reçu, kcal qui montent, puis « Ta semaine est prête ». Fond animé, coupé si les
 * animations du système le sont.
 */
@Composable
fun WeekGenerationScreen(week: LiveWeek, meals: List<LiveMeal>, isReady: Boolean) {
    // Chaque plat qui arrive : petit tic ; semaine prête : confirmation.
    val view = rememberHapticView()
    androidx.compose.runtime.LaunchedEffect(meals.size) { if (meals.isNotEmpty() && !isReady) Haptics.tick(view) }
    androidx.compose.runtime.LaunchedEffect(isReady) { if (isReady) Haptics.confirm(view) }
    val reduce = app.shreddish.ui.reduceMotion()
    Box(Modifier.fillMaxSize().blockTouches().testTag("weekGeneration")) {
        GenerationBackdrop(animated = !reduce)
        Column(
            Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 32.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(22.dp),
        ) {
            GenerationBadge(isReady, Modifier.padding(top = 36.dp))
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                AnimatedContent(isReady, label = "titre", transitionSpec = {
                    (androidx.compose.animation.fadeIn() + androidx.compose.animation.scaleIn(initialScale = 0.9f)) togetherWith androidx.compose.animation.fadeOut()
                }) { ready ->
                    Text(
                        stringResource(if (ready) R.string.ta_semaine_est_prete else R.string.preparation_de_ta_semaine),
                        style = MaterialTheme.typography.headlineMedium, color = Theme.palette.ink, textAlign = TextAlign.Center,
                    )
                }
                if (meals.isEmpty()) Text(stringResource(R.string.l_ia_compose_tes_repas_ca_prend), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.muted, textAlign = TextAlign.Center)
                else app.shreddish.ui.RollingText(
                    pluralStringResource(R.plurals.repas_au_menu, meals.size, meals.size),
                    MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold, color = Theme.palette.accent), Modifier.testTag("liveCount"),
                )
            }
            DayGrid(week, meals, isReady)
            LatestMeal(week, meals)
            val total = meals.mapNotNull { it.kcal }.sum()
            if (total > 0) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    app.shreddish.ui.RollingText(Format.kcal(total), MaterialTheme.typography.displaySmall.copy(color = Theme.palette.ink))
                    week.targetKcal?.let {
                        Text(androidx.compose.ui.res.pluralStringResource(R.plurals.planifiees_sur_jours_cible_d768, week.dayCount, week.dayCount, Format.kcal((it * week.dayCount).toDouble())),
                            style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted, textAlign = TextAlign.Center)
                    }
                }
            }
        }
    }
}

/** Pastille du haut : couverts qui respirent avec des ondes pendant la génération, coche qui éclate une fois prête. */
@Composable
private fun GenerationBadge(isReady: Boolean, modifier: Modifier) {
    val reduce = app.shreddish.ui.reduceMotion()
    val transition = androidx.compose.animation.core.rememberInfiniteTransition(label = "badge")
    val wave by transition.animateFloat(0f, 1f, androidx.compose.animation.core.infiniteRepeatable(androidx.compose.animation.core.tween(1600, easing = androidx.compose.animation.core.LinearEasing)), label = "wave")
    val bounce by transition.animateFloat(1f, 1.12f, androidx.compose.animation.core.infiniteRepeatable(androidx.compose.animation.core.tween(700), androidx.compose.animation.core.RepeatMode.Reverse), label = "bounce")
    val fill by androidx.compose.animation.animateColorAsState(if (isReady) Theme.palette.success else Theme.palette.accent, label = "fill")
    val accent = Theme.palette.accent
    Box(
        modifier.size(84.dp).feedbackOn(isReady, Theme.palette.success) { if (it == true) Feedback.BURST else null }
            .drawBehind {
                if (!isReady && !reduce) for (index in 0 until 2) {
                    // Ondes qui partent du centre tant que l'IA écrit.
                    val t = (wave + index * 0.5f) % 1f
                    drawCircle(color = accent.copy(alpha = 0.35f * (1 - t)), radius = size.minDimension / 2 * (1 + 0.6f * t), style = androidx.compose.ui.graphics.drawscope.Stroke(2.dp.toPx()))
                }
            }
            .background(fill, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        AnimatedContent(isReady, label = "symbole") { ready ->
            Icon(
                if (ready) Icons.Filled.Check else Icons.Filled.Restaurant, null, tint = Theme.palette.onAccent,
                modifier = Modifier.size(34.dp).graphicsLayer { val k = if (ready || reduce) 1f else bounce; scaleX = k; scaleY = k },
            )
        }
    }
}

/** Colonnes des jours : une case par repas attendu, remplie dès que le plat arrive. */
@Composable
private fun DayGrid(week: LiveWeek, meals: List<LiveMeal>, isReady: Boolean) {
    // Ordre de la journée par heure, comme le planning (jeûne intermittent : déjeuner d'abord).
    val byDay = meals.groupBy { it.day }.mapValues { (_, list) -> list.sortedBy { it.clockMinutes } }
    val rows = maxOf(week.mealsPerDay, byDay.values.maxOfOrNull { it.size } ?: 0)
    val writing = meals.lastOrNull()?.day
    Row(Modifier.fillMaxWidth().widthIn(max = 640.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (column in 0 until week.dayCount) {
            val dayMeals = byDay[column] ?: emptyList()
            val active = column == writing && !isReady
            Column(
                Modifier.weight(1f).background(if (active) Theme.palette.card else Theme.palette.card.copy(alpha = 0.55f), RoundedCornerShape(16.dp)).padding(vertical = 8.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    Format.weekdayShort(week.startDay.plusDays(column.toLong())).take(3).uppercase(), style = MaterialTheme.typography.labelSmall.copy(fontSize = 11.sp),
                    fontWeight = FontWeight.Bold, color = if (active) Theme.palette.accent else Theme.palette.muted, maxLines = 1,
                )
                dayMeals.forEachIndexed { index, meal -> androidx.compose.runtime.key(column, index) { GridTile(meal.type ?: MealType.LUNCH, column, isReady) } }
                repeat(maxOf(rows - dayMeals.size, 0)) { PlaceholderTile(column == (writing ?: 0) && !isReady) }
            }
        }
    }
}

/** Plat arrivé : surgit en place avec un petit anneau, puis vague générale quand la semaine est prête. */
@Composable
private fun GridTile(type: MealType, column: Int, isReady: Boolean) {
    val reduce = app.shreddish.ui.reduceMotion()
    val appear = androidx.compose.runtime.remember { androidx.compose.animation.core.Animatable(if (reduce) 1f else 0.2f) }
    val lift = androidx.compose.runtime.remember { androidx.compose.animation.core.Animatable(0f) }
    androidx.compose.runtime.LaunchedEffect(Unit) {
        if (!reduce) appear.animateTo(1f, androidx.compose.animation.core.spring(dampingRatio = 0.45f, stiffness = androidx.compose.animation.core.Spring.StiffnessMediumLow))
    }
    androidx.compose.runtime.LaunchedEffect(isReady) {
        if (isReady && !reduce) {
            kotlinx.coroutines.delay(column * 60L)
            lift.animateTo(-10f, androidx.compose.animation.core.tween(180))
            lift.animateTo(0f, androidx.compose.animation.core.spring(dampingRatio = 0.4f, stiffness = androidx.compose.animation.core.Spring.StiffnessMediumLow))
        }
    }
    Box(Modifier.graphicsLayer { scaleX = appear.value; scaleY = appear.value; alpha = appear.value.coerceIn(0f, 1f); translationY = lift.value * density }
        .feedbackOn(Unit, mealTypeInk(type), playOnStart = !reduce) { Feedback.BURST }) {
        MealTile(type, 34)
    }
}

/** Case vide : pointillés qui palpitent dans la colonne en cours d'écriture. */
@Composable
private fun PlaceholderTile(active: Boolean) {
    val reduce = app.shreddish.ui.reduceMotion()
    val transition = androidx.compose.animation.core.rememberInfiniteTransition(label = "placeholder")
    val pulse by transition.animateFloat(0.35f, 1f, androidx.compose.animation.core.infiniteRepeatable(androidx.compose.animation.core.tween(700), androidx.compose.animation.core.RepeatMode.Reverse), label = "pulse")
    val color = Theme.palette.muted.copy(alpha = 0.35f)
    androidx.compose.foundation.Canvas(Modifier.size(34.dp).graphicsLayer { alpha = if (active && !reduce) pulse else 1f }) {
        drawRoundRect(color, cornerRadius = androidx.compose.ui.geometry.CornerRadius(10.dp.toPx()),
            style = androidx.compose.ui.graphics.drawscope.Stroke(1.5.dp.toPx(), pathEffect = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 3.dp.toPx()))))
    }
}

/** Dernier plat reçu : chaque nouveau monte et chasse le précédent, dans un cadre fixe. */
@Composable
private fun LatestMeal(week: LiveWeek, meals: List<LiveMeal>) {
    val last = meals.lastOrNull() ?: return
    Box(Modifier.fillMaxWidth().height(70.dp).clip(RoundedCornerShape(20.dp)).background(Theme.palette.card)) {
        AnimatedContent(meals.size to last, label = "dernier", transitionSpec = {
            (androidx.compose.animation.slideInVertically { it } + androidx.compose.animation.fadeIn()) togetherWith
                (androidx.compose.animation.slideOutVertically { -it } + androidx.compose.animation.fadeOut())
        }) { (_, meal) ->
            Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                MealTile(meal.type ?: MealType.LUNCH, 40)
                Column(Modifier.weight(1f)) {
                    Text(Format.capitalizedFirst(Format.weekdayLong(week.startDay.plusDays(meal.day.toLong()))), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = mealTypeInk(meal.type ?: MealType.LUNCH))
                    Text(meal.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

/** Fond : papier de l'app, taches de couleur qui dérivent lentement (`MeshGradient` iOS). */
@Composable
private fun GenerationBackdrop(animated: Boolean) {
    val p = Theme.palette
    val transition = androidx.compose.animation.core.rememberInfiniteTransition(label = "fond")
    val t by transition.animateFloat(0f, (2 * Math.PI).toFloat(), androidx.compose.animation.core.infiniteRepeatable(androidx.compose.animation.core.tween(12_000, easing = androidx.compose.animation.core.LinearEasing)), label = "t")
    val dark = app.shreddish.ui.isDarkPalette()
    androidx.compose.foundation.Canvas(Modifier.fillMaxSize()) {
        val time = if (animated) t else 0f
        drawRect(p.paper)
        val spots = listOf(
            Triple(p.wheat, androidx.compose.ui.geometry.Offset(size.width * 0.5f, 0f), 0f),
            Triple(p.tomatoSoft, androidx.compose.ui.geometry.Offset(0f, size.height * 0.5f), 1.3f),
            Triple(p.successSoft, androidx.compose.ui.geometry.Offset(size.width, size.height * 0.5f), 2.1f),
            Triple(Color(0xFFDCE6F0).copy(alpha = if (dark) 0.2f else 1f), androidx.compose.ui.geometry.Offset(size.width * 0.5f, size.height), 3.4f),
        )
        for ((color, anchor, phase) in spots) {
            val drift = androidx.compose.ui.geometry.Offset(
                (kotlin.math.sin(time + phase) * size.width * 0.12f), (kotlin.math.cos(time * 0.8f + phase) * size.height * 0.08f),
            )
            drawRect(androidx.compose.ui.graphics.Brush.radialGradient(listOf(color, Color.Transparent), center = anchor + drift, radius = size.maxDimension * 0.55f))
        }
    }
}

/**
 * Écran d'attente opaque aux touchers : rien ne passe aux écrans dessous pendant l'action (seconde génération,
 * suppression…). Le défilement du contenu de l'écran reste possible.
 */
private fun Modifier.blockTouches(): Modifier = pointerInput(Unit) {
    awaitPointerEventScope { while (true) awaitPointerEvent(PointerEventPass.Final).changes.forEach { it.consume() } }
}

/** Action IA hors semaine : message et indicateur. */
@Composable
fun BusyOverlay(message: String, liveMeals: List<String> = emptyList()) {
    Box(Modifier.fillMaxSize().blockTouches().background(Color.Black.copy(alpha = 0.25f)).testTag("busy"), contentAlignment = Alignment.Center) {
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
                    pluralStringResource(R.plurals.repas_au_menu, liveMeals.size, liveMeals.size),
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
fun AIConsentScreen(accept: () -> Unit, later: () -> Unit, back: (() -> Unit)? = null) {
    Column(
        Modifier.fillMaxSize().background(Theme.palette.paper).safeDrawingPadding().verticalScroll(rememberScrollState()).padding(20.dp).testTag("aiConsent"),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // Étape de l'accueil : « Retour » vers les courses, comme iOS.
        back?.let { app.shreddish.ui.CircleButton(Icons.AutoMirrored.Outlined.ArrowBackIos, stringResource(R.string.android_back), Modifier.testTag("consentBack"), tint = Theme.palette.ink, onClick = it) }
        Text(stringResource(R.string.tes_donnees_et_l_ia), style = MaterialTheme.typography.headlineSmall, color = Theme.palette.ink, modifier = Modifier.semantics { heading() })
        Text(stringResource(R.string.pour_composer_tes_menus_et_rediger_les), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.ink)
        SectionHeader(stringResource(R.string.envoye))
        for (text in listOf(R.string.tes_cibles_calories_proteines_glucides_lipides_et, R.string.tes_preferences_budget_et_plafond_allergies_y, R.string.tes_repas_noms_des_plats_et_des)) {
            ConsentRow(Icons.Outlined.ArrowCircleUp, stringResource(text))
        }
        SectionHeader(stringResource(R.string.jamais_envoye))
        for (text in listOf(R.string.ton_age_ton_sexe_ta_taille_ton, R.string.ton_journal_tes_pesees_tes_mensurations_tes)) {
            ConsentRow(Icons.Outlined.Lock, stringResource(text))
        }
        PillButton(stringResource(R.string.j_accepte), Modifier.padding(top = 8.dp).testTag("acceptAIConsent"), onClick = accept)
        TextButton(onClick = later, modifier = Modifier.fillMaxWidth().testTag("declineAIConsent")) { Text(stringResource(R.string.pas_maintenant), color = Theme.palette.ink) }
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
