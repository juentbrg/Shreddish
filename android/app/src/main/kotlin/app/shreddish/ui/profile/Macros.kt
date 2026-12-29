package app.shreddish.ui.profile

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.BudgetProtein
import app.shreddish.core.NutritionCalculator
import app.shreddish.data.ProfileEntity
import app.shreddish.ui.Format
import app.shreddish.ui.market.*
import app.shreddish.ui.targets.TargetFigure
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import java.time.LocalDate

/** Réglage manuel des protéines, lipides et de l'ajustement calorique (`MacroSettingsView`, FR-003), résultat en direct. */
@Composable
fun MacroSettingsScreen(profile: ProfileEntity, save: (ProfileEntity) -> Unit, back: () -> Unit) {
    val p = Theme.palette
    val today = LocalDate.now()
    val isPersonal = profile.proteinPerKg != null || profile.fatPerKg != null || profile.calorieAdjustment != null
    SubPage(stringResource(R.string.macros), back, tint = p.carbs, spacing = 14.dp, actions = {
        if (isPersonal) RoundButton(stringResource(R.string.revenir_aux_valeurs_calculees), "refresh", Modifier.testTag("resetMacros")) { save(profile.copy(proteinPerKg = null, fatPerKg = null, calorieAdjustment = null)) }
    }) {
        profile.targets(today)?.let { MarketCard { TargetFigure(it) } }
        // Protéines (spec 027, FR-2717) : sèche sous 1,6 g/kg, réduites par le budget, ou réglage manuel au-dessus du budget.
        val adjusted = profile.budgetProteinPerKg(today)
        val note = when {
            BudgetProtein.risksMuscleLoss(profile.goal, profile.proteinPerKg) -> stringResource(R.string.attention_perte_musculaire_en_seche_sous_1)
            adjusted != null -> stringResource(R.string.reduites_pour_tenir_ton_budget_jamais_sous)
            profile.manualProteinExceedsBudget(today) -> stringResource(R.string.avec_ce_reglage_ton_budget_ne_suffit)
            else -> null
        }
        val perKg: (Double) -> String = { "${Format.number(it)} g/kg" }
        Override(stringResource(R.string.proteines_3171), profile.proteinPerKg, profile.goal.defaultProteinPerKg, NutritionCalculator.PROTEIN_PER_KG, 0.1, p.protein, "proteinOverride", perKg, adjusted, note) { save(profile.copy(proteinPerKg = it)) }
        Override(stringResource(R.string.lipides_ad09), profile.fatPerKg, NutritionCalculator.DEFAULT_FAT_PER_KG, NutritionCalculator.FAT_PER_KG, 0.1, p.fat, "fatOverride", perKg) { save(profile.copy(fatPerKg = it)) }
        Override(
            stringResource(R.string.ajustement_calorique), profile.calorieAdjustment, profile.goal.defaultCalorieAdjustment, NutritionCalculator.CALORIE_ADJUSTMENT, 0.01, p.budget, "calorieOverride",
            { Format.percent(it, signed = true) },
        ) { save(profile.copy(calorieAdjustment = it)) }
        // D'où viennent les valeurs : jamais « par défaut » quand le budget ou un réglage les a changées.
        NoteText(
            when {
                isPersonal -> stringResource(R.string.avec_tes_reglages_chaque_changement_s_applique)
                adjusted != null -> stringResource(R.string.calculees_pour_ton_objectif_proteines_ajustees_a_5d94)
                else -> stringResource(R.string.calculees_pour_ton_objectif_a_personnaliser_si)
            },
            Modifier.padding(horizontal = 4.dp),
        )
    }
}

/** Valeur calculée ou personnalisée : interrupteur, puis curseur. */
@Composable
private fun Override(
    title: String, value: Double?, default: Double, range: ClosedFloatingPointRange<Double>, step: Double, tint: Tint, tag: String, format: (Double) -> String,
    adjusted: Double? = null, note: String? = null, change: (Double?) -> Unit,
) = MarketCard {
    val p = Theme.palette
    val hint = stringResource(R.string.personnaliser)
    Row(
        Modifier.fillMaxWidth().toggleable(value != null, role = Role.Switch) { change(if (it) default else null) }.semantics { contentDescription = "$title, $hint" }.testTag(tag),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.weight(1f)) {
            if (value != null) SpreadRow {
                Text(title, style = Type.display(21, FontWeight.Bold), color = p.ink)
                Text(format(value), style = Type.display(21), color = tint.ink)
            } else Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                Text(title, style = Type.display(21, FontWeight.Bold), color = p.ink)
                NoteText(adjusted?.let { stringResource(R.string.ajustees_a_ton_budget_0c9f, format(it)) } ?: stringResource(R.string.par_defaut_9481, format(default)))
            }
        }
        MarketSwitch(value != null)
    }
    if (value != null) {
        MarketSlider(value, range, step, title, format, Modifier.testTag("${tag}Slider"), tint.bar) { change(it) }
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            Text(format(range.start), style = Type.caption(), color = p.muted)
            Text(format(range.endInclusive), style = Type.caption(), color = p.muted)
        }
    }
    note?.let { Text(it, style = Type.note(FontWeight.SemiBold), color = if (adjusted == null) p.tomatoInk else p.muted) }
}
