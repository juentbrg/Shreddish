package app.shreddish.ui.targets

import app.shreddish.core.ladder
import app.shreddish.ui.pressScaleClick
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.withStyle
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Person
import androidx.compose.material.icons.outlined.PersonOff
import androidx.compose.material.icons.outlined.ShowChart
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.outlined.TrackChanges
import app.shreddish.data.key
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Goal
import app.shreddish.core.NutritionTargets
import app.shreddish.core.Sex
import app.shreddish.core.TargetWarning
import app.shreddish.data.ProfileEntity
import app.shreddish.ui.Card
import app.shreddish.ui.Format
import app.shreddish.ui.theme.Theme
import kotlin.math.roundToInt

/** Destinations de l'onglet Profil. */
class ProfileActions(
    val settings: () -> Unit = {}, val edit: () -> Unit = {}, val progress: () -> Unit = {}, val macros: () -> Unit = {},
    val calibration: () -> Unit = {}, val weighIn: () -> Unit = {}, val dismissCalibration: () -> Unit = {},
)

/** Profil sans cibles calculables (`ContentUnavailableView` iOS) : message, réglages toujours accessibles. */
@Composable
fun IncompleteProfileScreen(openSettings: () -> Unit) {
    app.shreddish.ui.LargeTitleLayout(stringResource(R.string.mon_profil), actions = {
        app.shreddish.ui.CircleButton(androidx.compose.material.icons.Icons.Outlined.Settings, stringResource(R.string.reglages), Modifier.testTag("settings"), onClick = openSettings)
    }) { scroll ->
        Column(scroll.fillMaxSize().padding(32.dp).testTag("incompleteProfile"), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
            Icon(androidx.compose.material.icons.Icons.Outlined.PersonOff, null, tint = Theme.palette.accent, modifier = Modifier.size(44.dp))
            Text(stringResource(R.string.profil_incomplet_8a8f), Modifier.padding(top = 12.dp), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
        }
    }
}

/** Profil (portage de `TargetsView`) : cibles, pesée, réglages, détail du calcul (US1, US6, FR-002 à FR-005). */
@Composable
fun TargetsScreen(
    profile: ProfileEntity, targets: NutritionTargets, openSettings: () -> Unit = {}, weights: List<app.shreddish.data.WeightEntryEntity> = emptyList(),
    calibrationMessage: String? = null, actions: ProfileActions = ProfileActions(settings = openSettings),
) {
    app.shreddish.ui.LargeTitleLayout(stringResource(R.string.mon_profil), actions = {
        app.shreddish.ui.CircleButton(androidx.compose.material.icons.Icons.Outlined.Settings, stringResource(R.string.reglages), Modifier.testTag("settings"), onClick = actions.settings)
    }) { scroll ->
    Column(
        scroll.fillMaxSize().verticalScroll(app.shreddish.ui.rememberTabScrollState()).padding(horizontal = 20.dp).padding(top = 8.dp, bottom = 24.dp + app.shreddish.ui.LocalBottomInset.current),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ){
        Hero(profile.goal, targets)
        WeightCard(profile, weights, actions.weighIn)
        calibrationMessage?.let {
            Card {
                Row(verticalAlignment = Alignment.Top) {
                    Text(it, Modifier.weight(1f).testTag("calibrationMessage"), color = Theme.palette.success, style = MaterialTheme.typography.bodyMedium)
                    androidx.compose.material3.IconButton(onClick = actions.dismissCalibration) {
                        Icon(androidx.compose.material.icons.Icons.Outlined.Close, stringResource(R.string.fermer), tint = Theme.palette.muted)
                    }
                }
            }
        }
        for (warning in targets.warnings) {
            val text = when (warning) {
                TargetWarning.FLOOR_APPLIED -> stringResource(R.string.cible_ramenee_au_plancher_de_securite_descendre)
                TargetWarning.FAT_REDUCED -> stringResource(R.string.lipides_abaisses_minimum_0_6_g_kg)
                TargetWarning.CARBS_AT_ZERO -> stringResource(R.string.proteines_et_lipides_couvrent_deja_toute_la)
                TargetWarning.UNDERWEIGHT_NO_DEFICIT -> stringResource(R.string.imc_sous_18_5_pas_de_deficit)
            }
            Card {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(Icons.Outlined.WarningAmber, null, tint = Theme.palette.tomatoInk)
                    Text(text, color = Theme.palette.tomatoInk, style = MaterialTheme.typography.bodyMedium)
                }
            }
        }
        Tiles(profile, actions)
        if (profile.dailyActivity == null) {
            Card(Modifier.pressScaleClick(actions.edit)) {
                Text(stringResource(R.string.precise_ton_activite_seances_intensite_pas_pour), color = Theme.palette.ink, style = MaterialTheme.typography.bodyMedium)
            }
        }
        Ladder(profile, targets)
        CalculationSources()
        if (profile.sex == Sex.FEMALE) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.testTag("pregnancyNotice")) {
                Icon(Icons.Outlined.FavoriteBorder, null, tint = Theme.palette.ink)
                Text(stringResource(R.string.enceinte_ou_allaitante_ces_cibles_ne_s), style = MaterialTheme.typography.bodySmall, color = Theme.palette.ink)
            }
        }
        Text(stringResource(R.string.estimations_pas_un_avis_medical), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
    }
    }
}

/** Poids actuel, évolution sur 3 semaines, petite courbe et accès à la pesée (`WeightSummaryCard`). */
@Composable
private fun WeightCard(profile: ProfileEntity, entries: List<app.shreddish.data.WeightEntryEntity>, weighIn: () -> Unit) {
    val today = java.time.LocalDate.now()
    val recent = entries.filter { !app.shreddish.data.dayOf(it.dayKey).isBefore(today.minusDays(21)) }
    val current = entries.lastOrNull()?.weightKg ?: profile.weightKg
    Row(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(24.dp)).padding(start = 18.dp, end = 14.dp, top = 14.dp, bottom = 14.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        // « Peser » mesuré en premier (largeur de son texte, jamais une lettre par ligne en très grande police), le poids
        // et la courbe se partagent le reste.
        Column(Modifier.weight(1f)) {
            Text(stringResource(R.string.poids), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
            // Très grande police : poids réduit sur une ligne plutôt que coupé (« 80 k / g », spec 032 S-23).
            app.shreddish.ui.FitText("${Format.number(current)}\u00A0kg", MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.ExtraBold, color = Theme.palette.ink, minScale = 0.5f)
            val first = recent.firstOrNull()
            if (first != null && recent.size > 1) {
                val delta = current - first.weightKg
                val days = java.time.temporal.ChronoUnit.DAYS.between(app.shreddish.data.dayOf(first.dayKey), today).toInt().coerceAtLeast(1)
                val span = if (days >= 7) stringResource(R.string.sem, days / 7) else stringResource(R.string.j, days)
                Text(stringResource(R.string.kg_en, Format.signed(delta, 1), span), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
                    color = if (delta <= 0) Theme.palette.success else Theme.palette.tomatoInk)
            } else if (entries.lastOrNull()?.dayKey != today.key) {
                Text(stringResource(R.string.pas_de_pesee_aujourd_hui), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
            }
        }
        Sparkline(recent.map { it.weightKg }, Modifier.weight(0.8f).height(48.dp))
        androidx.compose.material3.TextButton(onClick = weighIn, modifier = Modifier.background(Theme.palette.accent, RoundedCornerShape(50)).testTag("weighIn")) {
            Text(stringResource(R.string.peser), color = Theme.palette.onAccent, fontWeight = FontWeight.Bold, maxLines = 1, softWrap = false)
        }
    }
}

/** Courbe simple, sans axes ; rien sous 2 points. */
@Composable
fun Sparkline(values: List<Double>, modifier: Modifier) {
    val good = Theme.palette.success
    val bad = Theme.palette.tomato
    androidx.compose.foundation.Canvas(modifier) {
        if (values.size < 2) return@Canvas
        val low = values.min(); val high = values.max(); val range = maxOf(high - low, 0.5)
        val points = values.mapIndexed { i, v -> androidx.compose.ui.geometry.Offset(size.width * i / (values.size - 1), (4 + (size.height - 8) * ((high - v) / range)).toFloat()) }
        val color = if (values.last() <= values.first()) good else bad
        for (i in 1 until points.size) drawLine(color, points[i - 1], points[i], strokeWidth = 2.5f * density, cap = androidx.compose.ui.graphics.StrokeCap.Round)
        drawCircle(color, 4 * density, points.last())
    }
}

@Composable
private fun Tiles(profile: ProfileEntity, actions: ProfileActions) {
    val age = profile.age(java.time.LocalDate.now())
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        // Tuiles d'une rangée à la même hauteur, même si un texte passe à la ligne.
        Row(Modifier.height(androidx.compose.foundation.layout.IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Tile(stringResource(R.string.modifier_mon_profil), stringResource(R.string.cm_ans, Format.number(profile.heightCm, 0), age),
                androidx.compose.material.icons.Icons.Outlined.Person, Theme.palette.line, Theme.palette.ink, "editProfile", actions.edit)
            Tile(stringResource(R.string.mes_progres), stringResource(R.string.pesees_photos_mesures),
                androidx.compose.material.icons.Icons.Outlined.ShowChart, Theme.palette.successSoft, Theme.palette.success, "bodyProgress", actions.progress)
        }
        // Tuiles d'une rangée à la même hauteur, même si un texte passe à la ligne.
        Row(Modifier.height(androidx.compose.foundation.layout.IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Tile(stringResource(R.string.ajuster_les_macros), stringResource(R.string.proteines_lipides_glucides),
                androidx.compose.material.icons.Icons.Outlined.Tune, Theme.palette.carbsSoft, Theme.palette.carbsInk, "macroSettings", actions.macros)
            Tile(stringResource(R.string.calibration), stringResource(if (profile.autoCalibrate ?: true) R.string.auto_par_les_pesees else R.string.manuelle),
                androidx.compose.material.icons.Icons.Outlined.TrackChanges, Theme.palette.fatSoft, Theme.palette.fatInk, "calibration", actions.calibration)
        }
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.Tile(title: String, detail: String, icon: androidx.compose.ui.graphics.vector.ImageVector, soft: Color, ink: Color, tag: String, onClick: () -> Unit) {
    Column(
        Modifier.weight(1f).fillMaxHeight().heightIn(min = 138.dp).pressScaleClick(onClick).background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(14.dp).testTag(tag),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(Modifier.size(36.dp).background(soft, RoundedCornerShape(12.dp)), contentAlignment = Alignment.Center) { Icon(icon, null, tint = ink, modifier = Modifier.size(18.dp)) }
        // Coupé entre les mots seulement (« Kalibrierun / g » en allemand, très grande police).
        app.shreddish.ui.WordFitText(title, MaterialTheme.typography.bodyMedium, color = Theme.palette.ink, fontWeight = FontWeight.Bold)
        app.shreddish.ui.WordFitText(detail, MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
    }
}

@Composable
private fun goalLabel(goal: Goal) = stringResource(
    when (goal) { Goal.CUT -> R.string.seche; Goal.BULK -> R.string.prise_de_masse; Goal.RECOMP -> R.string.recomposition },
)

@Composable
private fun Hero(goal: Goal, targets: NutritionTargets) {
    val p = Theme.palette
    Column(
        Modifier.fillMaxWidth().background(p.card, RoundedCornerShape(26.dp)).padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.cible_par_jour_b35b, goalLabel(goal)), Modifier.weight(1f), color = p.muted,
                style = MaterialTheme.typography.labelMedium)
            if (kotlin.math.abs(targets.breakdown.calorieAdjustment) > 0.001) Text(Format.percent(targets.breakdown.calorieAdjustment, signed = true), color = p.ink, style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold, modifier = Modifier.background(p.line, RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 5.dp))
        }
        Text(Format.kcal(targets.targetKcal.toDouble()), style = MaterialTheme.typography.displaySmall.copy(fontFamily = app.shreddish.ui.theme.displayAt(38), fontSize = 38.sp, lineHeight = 42.sp), color = p.ink,
            modifier = Modifier.testTag("targetKcal"))
        MacroBar(targets.proteinG.toDouble(), targets.carbsG.toDouble(), targets.fatG.toDouble())
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Macro(stringResource(R.string.proteines_3171), targets.proteinG, p.proteinSoft, p.proteinInk, Modifier.weight(1f))
            Macro(stringResource(R.string.glucides_5e60), targets.carbsG, p.carbsSoft, p.carbsInk, Modifier.weight(1f))
            Macro(stringResource(R.string.lipides_ad09), targets.fatG, p.fatSoft, p.fatInk, Modifier.weight(1f))
        }
    }
}

@Composable
private fun Macro(label: String, grams: Int, soft: Color, ink: Color, modifier: Modifier) {
    Column(modifier.background(soft, RoundedCornerShape(14.dp)).padding(10.dp)) {
        app.shreddish.ui.FitText(label, MaterialTheme.typography.labelMedium, color = ink, minScale = 0.4f)
        Text("$grams\u00A0g", color = Theme.palette.ink, style = MaterialTheme.typography.titleLarge)
    }
}

/** « D'où vient ta cible » : chaque étape du calcul (`CalculationLadder` iOS). */
@Composable
private fun Ladder(profile: ProfileEntity, targets: NutritionTargets) {
    val b = targets.breakdown
    // Arrondi d'abord : jamais « −0 » (iOS `CalculationLadder.signed`).
    fun signed(v: Int) = Format.signed(v.toDouble())
    // Lignes arrondies dont la somme tombe juste sur chaque total affiché (`TargetLadder`, QA 2026-12-14).
    val ladder = b.ladder(targets.targetKcal, targets.floorApplied)
    Card {
        Text(stringResource(R.string.d_ou_vient_ta_cible), style = MaterialTheme.typography.titleMedium, color = Theme.palette.ink)
        Step(stringResource(R.string.metabolisme_de_base), "Mifflin-St Jeor", Format.number(ladder.bmr.toDouble(), 0))
        val daily = b.dailyActivityFactor
        if (daily != null) {
            Step(stringResource(R.string.activite_au_quotidien), "× ${Format.number(daily, 2)}", signed(ladder.activity))
            Step(stringResource(R.string.sport), stringResource(R.string.moyenne_par_jour_a3ac), signed(ladder.exercise ?: 0))
        } else {
            Step(stringResource(R.string.activite), "× ${Format.number(b.activityFactor, 3)}", signed(ladder.activity))
        }
        ladder.calibration?.let { Step(stringResource(R.string.ajuste_par_tes_pesees), null, signed(it)) }
        Step(stringResource(R.string.depense_estimee), null, Format.number(ladder.tdee.toDouble(), 0), strong = true)
        Step(goalLabel(profile.goal), Format.percent(b.calorieAdjustment, signed = true), signed(ladder.goal))
        ladder.floor?.let { Step(stringResource(R.string.plancher_de_securite), null, signed(it)) }
        // « Ta cible » en bandeau sombre, comme iOS.
        Row(
            Modifier.fillMaxWidth().background(Theme.palette.ink, RoundedCornerShape(14.dp)).padding(horizontal = 14.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(stringResource(R.string.ta_cible), Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Bold, color = Theme.palette.paper)
            Text(Format.kcal(targets.targetKcal.toDouble()), style = MaterialTheme.typography.titleLarge, color = Theme.palette.paper)
        }
        Text(
            stringResource(R.string.proteines_g_kg_lipides_g_kg_glucides, Format.number(b.proteinPerKg), Format.number(b.fatPerKg)),
            style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted,
        )
    }
}

@Composable
private fun Step(title: String, detail: String?, value: String, strong: Boolean = false) {
    // Libellé, détail gris sur la même ligne, valeur à droite ; filet sous chaque étape (`CalculationLadder` iOS).
    // Ligne trop longue (grande police, allemand) : détail sous le libellé, jamais coupé au milieu (« Mifflin-St / Jeor »).
    var stacked by androidx.compose.runtime.remember(title, detail) { androidx.compose.runtime.mutableStateOf(false) }
    Column {
        Row(Modifier.fillMaxWidth().padding(vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
            val weight = if (strong) FontWeight.Bold else FontWeight.Normal
            if (stacked && detail != null) Column(Modifier.weight(1f)) {
                Text(title, style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink, fontWeight = weight)
                Text(detail, style = MaterialTheme.typography.bodyLarge.copy(fontSize = 13.sp), color = Theme.palette.muted)
            } else Text(
                androidx.compose.ui.text.buildAnnotatedString {
                    withStyle(androidx.compose.ui.text.SpanStyle(fontWeight = weight)) { append(title) }
                    if (detail != null) withStyle(androidx.compose.ui.text.SpanStyle(fontSize = 13.sp, color = Theme.palette.muted)) { append("  $detail") }
                },
                Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink,
                onTextLayout = { if (detail != null && it.lineCount > 1) stacked = true },
            )
            Text(value, style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink, fontWeight = if (strong) FontWeight.Bold else FontWeight.Normal)
        }
        HorizontalDivider(color = Theme.palette.line)
    }
}

/**
 * Sources des formules du calcul (`CalculationSources` iOS, spec 032 S-13) : carte repliable, liens DOI.
 */
@Composable
private fun CalculationSources() {
    var expanded by androidx.compose.runtime.saveable.rememberSaveable { androidx.compose.runtime.mutableStateOf(false) }
    val rotation by androidx.compose.animation.core.animateFloatAsState(if (expanded) 90f else 0f, label = "sources")
    Card(Modifier.testTag("calculationSources")) {
        Row(
            Modifier.fillMaxWidth().clickable { expanded = !expanded },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(stringResource(R.string.sources), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
            Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = Theme.palette.ink, modifier = Modifier.size(20.dp).graphicsLayer { rotationZ = rotation })
        }
        androidx.compose.animation.AnimatedVisibility(expanded) {
            Column(Modifier.padding(top = 10.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Source(stringResource(R.string.metabolisme_de_base_equation_de_mifflin_st), "Mifflin MD, St Jeor ST et al. Am J Clin Nutr 1990;51(2):241-247.", "https://doi.org/10.1093/ajcn/51.2.241")
                Source(stringResource(R.string.facteurs_d_activite_multiplicateurs_usuels_du_metabolisme))
                Source(stringResource(R.string.sport_depense_nette_met_1_poids_duree), "Ainsworth BE et al. Med Sci Sports Exerc 2011;43(8):1575-1581.", "https://doi.org/10.1249/MSS.0b013e31821ece12")
                Source(stringResource(R.string.proteines_1_8_a_2_g_kg), "Jäger R et al. ISSN position stand: protein and exercise. J Int Soc Sports Nutr 2017;14:20.", "https://doi.org/10.1186/s12970-017-0177-8")
                Source(stringResource(R.string.lipides_plancher_calorique_et_ecart_selon_l))
                Source(stringResource(R.string.valeurs_des_aliments_table_ciqual_2025_de), "ciqual.anses.fr", "https://ciqual.anses.fr")
                // Objectif d'eau (spec 034) : EFSA 2010, valeurs de référence de l'eau.
                Source(stringResource(R.string.eau_30_ml_kg_par_jour_dont), "EFSA NDA Panel. Dietary Reference Values for water. EFSA Journal 2010;8(3):1459.", "https://doi.org/10.2903/j.efsa.2010.1459")
            }
        }
    }
}

@Composable
private fun Source(text: String, citation: String? = null, url: String? = null) {
    val uri = androidx.compose.ui.platform.LocalUriHandler.current
    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Text(text, style = MaterialTheme.typography.bodySmall, color = Theme.palette.ink)
        if (citation != null && url != null) {
            Text(
                citation, style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Normal), color = Theme.palette.accent,
                modifier = Modifier.clickable(role = androidx.compose.ui.semantics.Role.Button) { runCatching { uri.openUri(url) } },
            )
        }
    }
}

/** Répartition des calories entre protéines, glucides et lipides. */
@Composable
private fun MacroBar(proteinG: Double, carbsG: Double, fatG: Double) {
    val parts = listOf(proteinG * 4 to Theme.palette.proteinBar, carbsG * 4 to Theme.palette.carbsBar, fatG * 9 to Theme.palette.fatBar)
    val total = maxOf(parts.sumOf { it.first }, 1.0)
    Row(Modifier.fillMaxWidth().height(8.dp), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        for ((value, color) in parts) if (value > 0) Box(Modifier.weight((value / total).toFloat()).fillMaxSize().background(color, RoundedCornerShape(50)))
    }
}
