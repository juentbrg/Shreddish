package app.shreddish.ui.targets

import androidx.compose.foundation.background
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

/** Profil : cibles kcal et macros, détail du calcul (US1, FR-002 à FR-005), comme `TargetsView` iOS. */
@Composable
fun TargetsScreen(profile: ProfileEntity, targets: NutritionTargets, openSettings: () -> Unit = {}) {
    Column(
        Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.mon_profil), style = MaterialTheme.typography.headlineMedium, color = Theme.palette.ink, modifier = Modifier.weight(1f))
            androidx.compose.material3.IconButton(onClick = openSettings, modifier = Modifier.testTag("settings")) {
                Icon(androidx.compose.material.icons.Icons.Outlined.Settings, stringResource(R.string.reglages), tint = Theme.palette.ink)
            }
        }
        Hero(profile.goal, targets)
        for (warning in targets.warnings) {
            val text = when (warning) {
                TargetWarning.FLOOR_APPLIED -> R.string.cible_ramenee_au_plancher_de_securite_descendre
                TargetWarning.FAT_REDUCED -> R.string.lipides_abaisses_minimum_0_6_g_kg
                TargetWarning.CARBS_AT_ZERO -> R.string.proteines_et_lipides_couvrent_deja_toute_la
                TargetWarning.UNDERWEIGHT_NO_DEFICIT -> null
            } ?: continue
            Card {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(Icons.Outlined.WarningAmber, null, tint = Theme.palette.tomatoInk)
                    Text(stringResource(text), color = Theme.palette.tomatoInk, style = MaterialTheme.typography.bodyMedium)
                }
            }
        }
        Ladder(profile, targets)
        if (profile.sex == Sex.FEMALE) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.testTag("pregnancyNotice")) {
                Icon(Icons.Outlined.FavoriteBorder, null, tint = Theme.palette.ink)
                Text(stringResource(R.string.enceinte_ou_allaitante_ces_cibles_ne_s), style = MaterialTheme.typography.bodySmall, color = Theme.palette.ink)
            }
        }
        Text(stringResource(R.string.estimations_pas_un_avis_medical), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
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
        Modifier.fillMaxWidth().background(p.success, RoundedCornerShape(24.dp)).padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.cible_par_jour_b35b, goalLabel(goal)), Modifier.weight(1f), color = p.onAccent.copy(alpha = 0.85f),
                style = MaterialTheme.typography.labelMedium)
            Text(Format.percent(targets.breakdown.calorieAdjustment, signed = true), color = p.onAccent, style = MaterialTheme.typography.labelMedium)
        }
        Text(Format.kcal(targets.targetKcal.toDouble()), style = MaterialTheme.typography.displaySmall, color = p.onAccent,
            modifier = Modifier.testTag("targetKcal"))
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
        Text(label, color = ink, style = MaterialTheme.typography.labelMedium)
        Text("$grams g", color = ink, style = MaterialTheme.typography.titleLarge)
    }
}

/** « D'où vient ta cible » : chaque étape du calcul (`CalculationLadder` iOS). */
@Composable
private fun Ladder(profile: ProfileEntity, targets: NutritionTargets) {
    val b = targets.breakdown
    fun signed(v: Double) = (if (v >= 0) "+" else "−") + Format.number(kotlin.math.abs(v), 0)
    Card {
        Text(stringResource(R.string.d_ou_vient_ta_cible), style = MaterialTheme.typography.titleMedium, color = Theme.palette.ink)
        Step(stringResource(R.string.metabolisme_de_base), "Mifflin-St Jeor", Format.number(b.bmr, 0))
        val daily = b.dailyActivityFactor
        if (daily != null) {
            Step(stringResource(R.string.activite_au_quotidien), "× ${Format.number(daily, 2)}", signed(b.bmr * daily - b.bmr))
            Step(stringResource(R.string.sport_1855), stringResource(R.string.moyenne_par_jour_a3ac), signed(b.exerciseKcalPerDay ?: 0.0))
        } else {
            Step(stringResource(R.string.activite), "× ${Format.number(b.activityFactor, 3)}", signed(b.bmr * b.activityFactor - b.bmr))
        }
        b.calibrationKcal?.let { Step(stringResource(R.string.ajuste_par_tes_pesees), null, signed(it)) }
        HorizontalDivider(color = Theme.palette.line)
        Step(stringResource(R.string.depense_estimee), null, Format.number(b.tdee, 0), strong = true)
        Step(goalLabel(profile.goal), Format.percent(b.calorieAdjustment, signed = true), signed(b.tdee * b.calorieAdjustment))
        if (targets.floorApplied) Step(stringResource(R.string.plancher_de_securite_e7ff), null, signed(b.floorKcal - b.tdee * (1 + b.calorieAdjustment)))
        HorizontalDivider(color = Theme.palette.line)
        Step(stringResource(R.string.ta_cible), null, Format.kcal(targets.targetKcal.toDouble()), strong = true)
        Text(
            stringResource(R.string.proteines_g_kg_lipides_g_kg_glucides, Format.number(b.proteinPerKg), Format.number(b.fatPerKg)),
            style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted,
        )
    }
}

@Composable
private fun Step(title: String, detail: String?, value: String, strong: Boolean = false) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyMedium, color = Theme.palette.ink,
                fontWeight = if (strong) FontWeight.Bold else FontWeight.Normal)
            if (detail != null) Text(detail, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        }
        Text(value, style = MaterialTheme.typography.bodyMedium, color = Theme.palette.ink, fontWeight = if (strong) FontWeight.Bold else FontWeight.Normal)
    }
}

@Suppress("unused")
private fun Double.r() = roundToInt()
