package app.shreddish.ui.targets

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.NutritionTargets
import app.shreddish.core.Sex
import app.shreddish.core.TargetWarning
import app.shreddish.core.ladder
import app.shreddish.data.ProfileEntity
import app.shreddish.ui.Format
import app.shreddish.ui.Labels
import app.shreddish.ui.RollingText
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type

/** « Ta cible » dans le Suivi : kcal par jour, macros, accès au calcul, aux macros et à la calibration, messages (`TargetSection`). */
@Composable
fun TargetSection(profile: ProfileEntity, targets: NutritionTargets, calibrationMessage: String?, actions: TrackingActions) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val p = Theme.palette
    SectionHead(stringResource(R.string.ta_cible)) { Tag(goalText(profile, targets)) }
    calibrationMessage?.let { NoticeCard(it, Modifier.testTag("calibrationMessage"), tint = p.leaf, icon = "check", dismiss = actions.dismissCalibration) }
    for (warning in targets.warnings) NoticeCard(warningText(warning), icon = "alert")
    if (profile.dailyActivity == null) MarketCard(Modifier.tap(pressed = 0.98f, onClick = actions.edit), padding = 12.dp) {
        MarketRow(stringResource(R.string.precise_ton_activite), detail = stringResource(R.string.seances_intensite_pas_une_depense_plus_juste), leading = { FoodImage("avocat", 44.dp) }) { RowChevron() }
    }
    MarketCard(spacing = 0.dp) {
        TargetFigure(targets)
        Column(Modifier.padding(top = 8.dp).layout { measurable, constraints ->
            // La dernière ligne garde sa hauteur sans creuser le bas de la carte.
            val item = measurable.measure(constraints)
            layout(item.width, item.height - 8.dp.roundToPx()) { item.place(0, 0) }
        }) {
            val isPersonal = profile.proteinPerKg != null || profile.fatPerKg != null || profile.calorieAdjustment != null
            TargetLink(stringResource(R.string.d_ou_vient_ta_cible), stringResource(R.string.depensees_par_jour, Format.kcal(targets.breakdown.tdee)), "target", "targetDetail", actions.targetDetail)
            Box(Modifier.fillMaxWidth().height(1.dp).background(p.line))
            TargetLink(stringResource(R.string.ajuster_les_macros), if (isPersonal) stringResource(R.string.avec_tes_reglages) else stringResource(R.string.calculees_pour_ton_objectif), "pie", "macroSettings", actions.macros)
            Box(Modifier.fillMaxWidth().height(1.dp).background(p.line))
            TargetLink(stringResource(R.string.calibration), if (profile.autoCalibrate ?: true) stringResource(R.string.auto_par_les_pesees) else stringResource(R.string.manuelle), "gear", "calibration", actions.calibration)
        }
    }
    TargetNotices(profile)
}

@Composable
private fun TargetLink(title: String, detail: String, icon: String, tag: String, open: () -> Unit) =
    MarketRow(title, Modifier.tap(pressed = 0.98f, onClick = open).testTag(tag), detail = detail, leading = { WellIcon(icon) }) { RowChevron() }

/** Pictogramme sur un carré sable, devant une ligne. */
@Composable
fun WellIcon(name: String) = Box(Modifier.size(40.dp).background(Theme.palette.well, RoundedCornerShape(14.dp)), contentAlignment = Alignment.Center) { Ico(name, 20.dp, tint = Theme.palette.ink) }

@Composable
private fun goalText(profile: ProfileEntity, targets: NutritionTargets): String {
    val adjustment = targets.breakdown.calorieAdjustment
    val goal = Labels.goal(profile.goal)
    return if (kotlin.math.abs(adjustment) > 0.001) "$goal, ${Format.percent(adjustment, signed = true)}" else goal
}

@Composable
private fun warningText(warning: TargetWarning) = stringResource(
    when (warning) {
        TargetWarning.FLOOR_APPLIED -> R.string.cible_ramenee_au_plancher_de_securite_descendre
        TargetWarning.FAT_REDUCED -> R.string.lipides_abaisses_minimum_0_6_g_kg
        TargetWarning.CARBS_AT_ZERO -> R.string.proteines_et_lipides_couvrent_deja_toute_la
        TargetWarning.UNDERWEIGHT_NO_DEFICIT -> R.string.imc_sous_18_5_pas_de_deficit
    },
)

/** Cible du jour en grand et ses trois macros. */
@Composable
fun TargetFigure(targets: NutritionTargets) = Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
    val p = Theme.palette
    val kcal = Format.number(targets.targetKcal.toDouble(), 0)
    val unit = stringResource(R.string.kcal_par_jour)
    // Baseline partagée ; l'unité passe dessous en très grande police.
    @OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
    androidx.compose.foundation.layout.FlowRow(Modifier.clearAndSetSemantics { contentDescription = "$kcal $unit"; this[SemanticsProperties.TestTag] = "targetKcal" }, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        RollingText(kcal, Type.display(44).copy(color = p.ink), Modifier.alignByBaseline())
        Text(unit, Modifier.alignByBaseline(), style = Type.sub(), color = p.muted)
    }
    EvenRow(spacing = 8.dp) {
        MacroTile(stringResource(R.string.proteines_3171), targets.proteinG.toDouble(), null, p.protein)
        MacroTile(stringResource(R.string.glucides_5e60), targets.carbsG.toDouble(), null, p.carbs)
        MacroTile(stringResource(R.string.lipides_ad09), targets.fatG.toDouble(), null, p.fat)
    }
}

/** Rappels montrés à chaque consultation des cibles (spec 017, FR-1714) : grossesse non détectable, avis médical. */
@Composable
fun TargetNotices(profile: ProfileEntity) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    if (profile.sex == Sex.FEMALE) NoticeCard(stringResource(R.string.enceinte_ou_allaitante_ces_cibles_ne_s), Modifier.testTag("pregnancyNotice"), tint = Theme.palette.neutral, icon = "info")
    NoteText(stringResource(R.string.estimations_pas_un_avis_medical), Modifier.padding(horizontal = 4.dp))
}

/** Détail du calcul de la cible et ses sources (`TargetDetailView` iOS, FR-002 à FR-005, spec 032 S-13). */
@Composable
fun TargetDetailScreen(profile: ProfileEntity, targets: NutritionTargets, back: () -> Unit) = SubPage(stringResource(R.string.d_ou_vient_ta_cible), back, spacing = 14.dp) {
    Ladder(profile, targets)
    CalculationSources()
    TargetNotices(profile)
}

// MARK: Calcul

/** Part d'un total : de `from` à `to` ; rayée si elle retire. */
private class Part(val from: Int, val to: Int, val color: Color)

/** D'où vient la cible, en cascade : chaque barre part de là où la précédente s'arrête (`CalculationLadder` iOS). */
@Composable
private fun Ladder(profile: ProfileEntity, targets: NutritionTargets) {
    val p = Theme.palette
    val b = targets.breakdown
    // Lignes arrondies dont la somme tombe juste sur chaque total affiché (`TargetLadder`, QA 2026-12-14).
    val ladder = remember(targets) { b.ladder(targets.targetKcal, targets.floorApplied) }
    val activity = ladder.bmr + ladder.activity
    val sport = activity + (ladder.exercise ?: 0)
    val top = maxOf(sport, ladder.tdee, targets.targetKcal, 1)
    var isShown by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { isShown = true }
    val grown by animateFloatAsState(if (isShown) 1f else 0f, if (reduceMotion()) snap() else spring(dampingRatio = 0.85f, stiffness = 62f), label = "ladder")
    // Arrondi d'abord : jamais « −0 ».
    fun signed(v: Int) = Format.signed(v.toDouble())
    MarketCard(spacing = 18.dp) {
        Step(stringResource(R.string.metabolisme_de_base), stringResource(R.string.taille_poids_age_et_sexe_mifflin_st), Format.number(ladder.bmr.toDouble(), 0), Part(0, ladder.bmr, p.fat.bar), top) { grown }
        val daily = b.dailyActivityFactor
        if (daily != null) {
            val factor = "× ${Format.number(daily, 2)}"
            Step(stringResource(R.string.activite_au_quotidien), profile.dailyActivity?.let { "${Labels.dailyActivity(it)}, $factor" } ?: factor, signed(ladder.activity), Part(ladder.bmr, activity, p.carbs.bar), top) { grown }
            val training = profile.training?.takeIf { it.sessionsPerWeek > 0 }
            Step(
                stringResource(R.string.sport), training?.let { stringResource(R.string.min_par_semaine_en_moyenne_par_jour, it.sessionsPerWeek, it.minutesPerSession) } ?: stringResource(R.string.moyenne_par_jour_a3ac),
                signed(ladder.exercise ?: 0), Part(activity, sport, p.leaf.bar), top,
            ) { grown }
        } else Step(stringResource(R.string.activite), "× ${Format.number(b.activityFactor, 3)}", signed(ladder.activity), Part(ladder.bmr, activity, p.carbs.bar), top) { grown }
        ladder.calibration?.let { Step(stringResource(R.string.ajuste_par_tes_pesees), null, signed(it), Part(ladder.tdee - it, ladder.tdee, p.leaf.bar), top) { grown } }
        DashedLine()
        Step(stringResource(R.string.depense_estimee), null, Format.number(ladder.tdee.toDouble(), 0), null, top) { grown }
        Step("${Labels.goal(profile.goal)}, ${Format.percent(b.calorieAdjustment, signed = true)}", pace(ladder.goal, profile.weightKg), signed(ladder.goal), Part(ladder.tdee, ladder.tdee + ladder.goal, p.leaf.bar), top) { grown }
        ladder.floor?.let { Step(stringResource(R.string.plancher_de_securite), null, signed(it), Part(targets.targetKcal - it, targets.targetKcal, p.leaf.bar), top) { grown } }
        Row(
            Modifier.fillMaxWidth().background(p.ink, RoundedCornerShape(20.dp)).padding(horizontal = 18.dp, vertical = 12.dp).semantics(mergeDescendants = true) {},
            horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            Text(stringResource(R.string.ta_cible), Modifier.weight(1f).alignByBaseline(), style = Type.body(FontWeight.Bold), color = p.paper)
            Text(Format.number(targets.targetKcal.toDouble(), 0), Modifier.alignByBaseline(), style = Type.display(30), color = p.paper)
            Text("kcal", Modifier.alignByBaseline(), style = Type.note(), color = p.paper)
        }
        NoteText(stringResource(R.string.proteines_g_kg_lipides_g_kg_glucides_709c, Format.number(b.proteinPerKg), Format.number(b.fatPerKg)))
    }
}

/** Rythme attendu : 7 700 kcal par kilo, rapporté au poids. */
@Composable
private fun pace(goal: Int, weightKg: Double): String? {
    if (goal == 0 || weightKg <= 0) return null
    val share = "${Format.number(kotlin.math.abs(goal.toDouble()) * 7 / 7700 / weightKg * 100)}\u00A0%"
    return if (goal < 0) stringResource(R.string.pour_perdre_environ_du_poids_par_semaine, share) else stringResource(R.string.pour_prendre_environ_du_poids_par_semaine, share)
}

@Composable
private fun Step(title: String, detail: String?, value: String, part: Part?, top: Int, grown: () -> Float) {
    val p = Theme.palette
    Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(5.dp)) {
        SpreadRow {
            Text(title, style = Type.body(FontWeight.SemiBold), color = p.ink)
            Text(value, style = Type.display(if (part == null) 24 else 20, FontWeight.Bold), color = p.ink)
        }
        if (part != null) Canvas(Modifier.fillMaxWidth().height(24.dp).clip(RoundedCornerShape(12.dp)).background(p.well)) {
            val isRemoved = part.to < part.from
            val start = size.width * minOf(part.from, part.to) / top
            val width = maxOf(size.width * kotlin.math.abs(part.to - part.from) / top, 6.dp.toPx()) * grown()
            val shape = Path().apply { addRoundRect(RoundRect(start, 0f, start + width, size.height, CornerRadius(8.dp.toPx()))) }
            clipPath(shape) {
                drawRect(if (isRemoved) p.action.soft else part.color)
                // Hachures d'une part retirée.
                if (isRemoved) for (x in generateSequence(start - size.height) { it + 12.dp.toPx() }.takeWhile { it < start + width }) {
                    drawLine(p.accent, Offset(x, size.height), Offset(x + size.height, 0f), 5.dp.toPx())
                }
            }
        }
        detail?.let { NoteText(it) }
    }
}

// MARK: Sources

/**
 * Sources des formules du calcul (`CalculationSources` iOS, spec 032 S-13) : carte repliable, liens DOI. Ne citer que ce que fait
 * `NutritionCalculator` ; le reste est un choix de l'app.
 */
@Composable
private fun CalculationSources() {
    var expanded by rememberSaveable { mutableStateOf(false) }
    val rotation by animateFloatAsState(if (expanded) 180f else 0f, label = "sources")
    val state = if (expanded) stringResource(R.string.ouvert) else stringResource(R.string.ferme)
    MarketCard(padding = 12.dp, spacing = 0.dp) {
        MarketRow(
            stringResource(R.string.sources), Modifier.tap(pressed = 0.98f) { expanded = !expanded }.semantics { stateDescription = state }.testTag("calculationSources"),
            minHeight = 44.dp, leading = { WellIcon("bookf") },
        ) { Ico("down", 18.dp, Modifier.rotate(rotation), tint = Theme.palette.muted) }
        AnimatedVisibility(expanded, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
            Column(Modifier.padding(top = 12.dp), Arrangement.spacedBy(12.dp)) {
                Source(stringResource(R.string.metabolisme_de_base_equation_de_mifflin_st), "Mifflin MD, St Jeor ST et al. Am J Clin Nutr 1990;51(2):241-247.", "https://doi.org/10.1093/ajcn/51.2.241")
                Source(stringResource(R.string.facteurs_d_activite_multiplicateurs_usuels_du_metabolisme))
                Source(stringResource(R.string.sport_depense_nette_met_1_poids_duree), "Ainsworth BE et al. Med Sci Sports Exerc 2011;43(8):1575-1581.", "https://doi.org/10.1249/MSS.0b013e31821ece12")
                Source(stringResource(R.string.proteines_1_8_a_2_g_kg), "Jäger R et al. ISSN position stand: protein and exercise. J Int Soc Sports Nutr 2017;14:20.", "https://doi.org/10.1186/s12970-017-0177-8")
                Source(stringResource(R.string.lipides_plancher_calorique_et_ecart_selon_l))
                // Objectif d'eau (spec 034) : EFSA 2010, valeurs de référence de l'eau.
                Source(stringResource(R.string.eau_30_ml_kg_par_jour_dont), "EFSA NDA Panel. Dietary Reference Values for water. EFSA Journal 2010;8(3):1459.", "https://doi.org/10.2903/j.efsa.2010.1459")
                Source(stringResource(R.string.valeurs_des_aliments_table_ciqual_2025_de), "ciqual.anses.fr", "https://ciqual.anses.fr")
            }
        }
    }
}

@Composable
private fun Source(text: String, citation: String? = null, url: String? = null) {
    val uri = LocalUriHandler.current
    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Text(text, style = Type.note(), color = Theme.palette.ink)
        if (citation != null && url != null) Text(citation, Modifier.tap(pressed = 0.98f) { runCatching { uri.openUri(url) } }, style = Type.caption(), color = Theme.palette.accent)
    }
}
