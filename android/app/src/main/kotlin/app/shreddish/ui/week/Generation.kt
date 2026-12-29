package app.shreddish.ui.week

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBackIos
import androidx.compose.material.icons.outlined.ArrowCircleUp
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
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
import app.shreddish.LiveWeek
import app.shreddish.R
import app.shreddish.core.FoodArt
import app.shreddish.core.LiveMeal
import app.shreddish.core.MealType
import app.shreddish.ui.Feedback
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.PillButton
import app.shreddish.ui.RollingText
import app.shreddish.ui.SectionHeader
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import kotlinx.coroutines.delay

/**
 * Génération de la semaine en direct (spec 017 FR-1717 ; `WeekGenerationView` iOS) : toque sous l'auvent, assiettes des
 * jours qui se remplissent plat par plat, dernier plat reçu, kcal qui montent, puis « Ta semaine est prête ».
 */
@Composable
fun WeekGenerationScreen(week: LiveWeek, meals: List<LiveMeal>, isReady: Boolean) {
    // Chaque plat qui arrive : petit tic ; semaine prête : confirmation.
    val view = rememberHapticView()
    LaunchedEffect(meals.size) { if (meals.isNotEmpty() && !isReady) Haptics.tick(view) }
    LaunchedEffect(isReady) { if (isReady) Haptics.confirm(view) }
    Box(Modifier.fillMaxSize().blockTouches().background(Theme.palette.paper).testTag("weekGeneration")) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(bottom = 32.dp),
            Arrangement.spacedBy(22.dp), Alignment.CenterHorizontally,
        ) {
            GenerationHeader(meals.size, isReady)
            Column(Modifier.marketColumn(), Arrangement.spacedBy(22.dp), Alignment.CenterHorizontally) {
                DayGrid(week, meals, isReady)
                LatestMeal(week, meals)
                val total = meals.mapNotNull { it.kcal }.sum()
                if (total > 0) Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    RollingText(Format.kcal(total), Type.display(34).copy(color = Theme.palette.ink))
                    week.targetKcal?.let {
                        Text(pluralStringResource(R.plurals.planifiees_sur_jours_cible_d768, week.dayCount, week.dayCount, Format.kcal((it * week.dayCount).toDouble())),
                            style = Type.note(), color = Theme.palette.muted, textAlign = TextAlign.Center)
                    }
                }
            }
        }
    }
}

/** Toque qui mijote tant que l'IA écrit, éclats une fois la semaine prête ; auvent du blé au vert. */
@Composable
private fun GenerationHeader(count: Int, isReady: Boolean) {
    val reduce = reduceMotion()
    val tint = if (isReady) Theme.palette.leaf else Theme.palette.budget
    val field by animateColorAsState(tint.soft, tween(if (reduce) 0 else 500), label = "field")
    val simmer by rememberInfiniteTransition(label = "toque").animateFloat(-1f, 1f, infiniteRepeatable(tween(700), RepeatMode.Reverse), label = "simmer")
    Column(Modifier.fillMaxWidth()) {
        Column(
            Modifier.fillMaxWidth().background(field).statusBarsPadding().padding(start = 24.dp, end = 24.dp, top = 28.dp, bottom = 22.dp),
            Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally,
        ) {
            Box(Modifier.feedbackOn(isReady, Theme.palette.leaf.bar) { if (it == true) Feedback.BURST else null }) {
                FoodImage("toque", 116.dp, Modifier.graphicsLayer {
                    if (!isReady && !reduce) { transformOrigin = TransformOrigin(0.5f, 1f); rotationZ = simmer * 5; translationY = -simmer * 2 * density }
                })
            }
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                AnimatedContent(isReady, label = "titre", transitionSpec = { (fadeIn() + scaleIn(initialScale = 0.9f)) togetherWith fadeOut() }) { ready ->
                    Text(
                        stringResource(if (ready) R.string.ta_semaine_est_prete else R.string.preparation_de_ta_semaine), Modifier.fillMaxWidth().semantics { heading() },
                        style = Type.display(32), color = Theme.palette.ink, textAlign = TextAlign.Center,
                    )
                }
                if (count == 0) Text(stringResource(R.string.l_ia_compose_tes_repas_ca_prend), style = Type.body(), color = tint.ink, textAlign = TextAlign.Center)
                else RollingText(pluralStringResource(R.plurals.repas_au_menu, count, count), Type.body().copy(color = tint.ink), Modifier.testTag("liveCount"))
            }
        }
        Scallops(field)
    }
}

/** Colonnes des jours : une assiette par repas attendu, servie dès que le plat arrive. */
@Composable
private fun DayGrid(week: LiveWeek, meals: List<LiveMeal>, isReady: Boolean) {
    // Ordre de la journée par heure, comme le planning (jeûne intermittent : déjeuner d'abord).
    val byDay = meals.groupBy { it.day }.mapValues { (_, list) -> list.sortedBy { it.clockMinutes } }
    val rows = maxOf(week.mealsPerDay, byDay.values.maxOfOrNull { it.size } ?: 0)
    val writing = meals.lastOrNull()?.day ?: 0
    CapFont(1.3f) {
        Row(Modifier.clearAndSetSemantics {}, horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally)) {
            for (column in 0 until week.dayCount) {
                val dayMeals = byDay[column] ?: emptyList()
                val active = column == writing && !isReady
                Column(Modifier.weight(1f, fill = false).widthIn(max = 64.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                    Text(
                        Format.weekdayShort(week.startDay.plusDays(column.toLong())), style = Type.note(if (active) FontWeight.Bold else FontWeight.Normal),
                        color = if (active) Theme.palette.ink else Theme.palette.muted, maxLines = 1,
                    )
                    // Case identifiée par son plat (moment, heure, rang) : un repas inséré avant glisse les autres.
                    val seen = HashMap<String, Int>()
                    for (meal in dayMeals) {
                        val slot = "${meal.clockMinutes}-${meal.type?.raw}"
                        val rank = seen.merge(slot, 1, Int::plus)
                        key(slot, rank) { GridTile(meal, column, isReady) }
                    }
                    repeat(maxOf(rows - dayMeals.size, 0)) { PlaceholderTile(active) }
                }
            }
        }
    }
}

/** Plat arrivé : surgit en place avec un petit anneau, puis vague générale quand la semaine est prête. */
@Composable
private fun GridTile(meal: LiveMeal, column: Int, isReady: Boolean) {
    val reduce = reduceMotion()
    val tint = Theme.palette.of(meal.type ?: MealType.LUNCH)
    val appear = remember { Animatable(if (reduce) 1f else 0.2f) }
    val lift = remember { Animatable(0f) }
    LaunchedEffect(Unit) { if (!reduce) appear.animateTo(1f, spring(dampingRatio = 0.45f, stiffness = Spring.StiffnessMediumLow)) }
    LaunchedEffect(isReady) {
        if (isReady && !reduce) {
            delay(column * 60L)
            lift.animateTo(-10f, tween(180))
            lift.animateTo(0f, spring(dampingRatio = 0.4f, stiffness = Spring.StiffnessMediumLow))
        }
    }
    Box(
        Modifier.fillMaxWidth().aspectRatio(1f)
            .graphicsLayer { scaleX = appear.value; scaleY = appear.value; alpha = appear.value.coerceIn(0f, 1f); translationY = lift.value * density }
            .feedbackOn(Unit, tint.ink, playOnStart = !reduce) { Feedback.BURST }.background(tint.soft, CircleShape),
        contentAlignment = Alignment.Center,
    ) { FoodImage(remember(meal.name) { FoodArt.meal(meal.name, emptyList(), 1).firstOrNull() } ?: "plat", 30.dp) }
}

/** Assiette vide : pointillés qui palpitent dans la colonne en cours d'écriture. */
@Composable
private fun PlaceholderTile(active: Boolean) {
    val reduce = reduceMotion()
    val pulse by rememberInfiniteTransition(label = "placeholder").animateFloat(0.35f, 1f, infiniteRepeatable(tween(700), RepeatMode.Reverse), label = "pulse")
    val color = Theme.palette.muted.copy(alpha = 0.4f)
    Canvas(Modifier.fillMaxWidth().aspectRatio(1f).graphicsLayer { alpha = if (active && !reduce) pulse else 1f }) {
        val width = 1.8.dp.toPx()
        drawCircle(color, radius = (size.minDimension - width) / 2, center = Offset(size.width / 2, size.height / 2), style = Stroke(width, pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))))
    }
}

/** Dernier plat reçu : chaque nouveau monte et chasse le précédent, dans un cadre fixe. */
@Composable
private fun LatestMeal(week: LiveWeek, meals: List<LiveMeal>) {
    val last = meals.lastOrNull() ?: return
    Box(Modifier.fillMaxWidth().cardBackground().clip(RoundedCornerShape(26.dp))) {
        AnimatedContent(meals.size to last, Modifier.fillMaxWidth(), label = "dernier", transitionSpec = {
            (slideInVertically { it } + fadeIn()) togetherWith (slideOutVertically { -it } + fadeOut())
        }) { (_, meal) ->
            val type = meal.type ?: MealType.LUNCH
            Row(Modifier.fillMaxWidth().heightIn(min = 82.dp).padding(horizontal = 14.dp, vertical = 10.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                MealArtTile(type, remember(meal.name) { FoodArt.meal(meal.name, emptyList(), 1) }, 54.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Text(Format.capitalizedFirst(Format.weekdayName(week.startDay.plusDays(meal.day.toLong()))), style = Type.note(FontWeight.Bold), color = Theme.palette.of(type).ink)
                    Text(meal.name, style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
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

/** Action IA hors semaine : assiette qui tourne, message, plats déjà reçus ; tout l'écran, sans toucher possible dessous. */
@Composable
fun BusyOverlay(message: String, liveMeals: List<String> = emptyList()) {
    val tint = Theme.palette.budget
    val items = remember { arrange(listOf("saumon", "tomate", "oeuf", "pates", "avocat")) }
    Column(
        Modifier.fillMaxSize().blockTouches().background(tint.soft).verticalScroll(rememberScrollState()).safeDrawingPadding().padding(32.dp).semantics(mergeDescendants = true) {}.testTag("busy"),
        Arrangement.spacedBy(14.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        StillPlate(items, 236.dp, Modifier.padding(bottom = 16.dp), rememberTurn())
        Text(message, style = Type.display(28), color = Theme.palette.ink, textAlign = TextAlign.Center)
        val last = liveMeals.lastOrNull()
        if (last == null) Text(stringResource(R.string.ca_peut_prendre_jusqu_a_une_minute), style = Type.body(), color = tint.ink, textAlign = TextAlign.Center)
        else {
            RollingText(pluralStringResource(R.plurals.repas_au_menu, liveMeals.size, liveMeals.size), Type.body().copy(color = tint.ink))
            AnimatedContent(last, label = "plat", transitionSpec = { (slideInVertically { it } + fadeIn()) togetherWith fadeOut() }) {
                Text(it, style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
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
        Text(stringResource(R.string.sans_accord_l_app_fonctionne_sauf_la_2795), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
    }
}

@Composable
private fun ConsentRow(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(icon, null, tint = Theme.palette.accent)
        Text(text, style = MaterialTheme.typography.bodyMedium, color = Theme.palette.ink)
    }
}
