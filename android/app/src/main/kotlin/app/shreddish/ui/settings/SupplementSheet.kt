package app.shreddish.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.SupplementInfo
import app.shreddish.core.SupplementKind
import app.shreddish.core.SupplementUnit
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.PreferencesEntity.ListField
import app.shreddish.ui.FoodNames
import app.shreddish.ui.Format
import app.shreddish.ui.Labels
import app.shreddish.ui.market.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type

/** Résumé sous le nom du complément : « Chocolat · Dose de 30 g · … » (`SupplementText` iOS). */
@Composable
internal fun supplementSummary(info: SupplementInfo, name: String): String {
    val values = when (info.resolvedKind(name)) {
        SupplementKind.MACRO -> {
            val serving = info.servingG
            if (serving == null) {
                info.proteinPerServingG?.let { stringResource(R.string.g_de_proteines_par_dose, Format.number(it)) } ?: stringResource(R.string.preciser_les_valeurs_par_dose)
            } else {
                // Abréviations traduites (P · G · L en français, P · C · F en anglais).
                val grams = { value: Double -> "${Format.number(value)}\u00A0g" }
                listOfNotNull(
                    stringResource(R.string.dose_de_g, Format.number(serving)), info.kcalPerServing?.let { "${Format.number(it, 0)} kcal" },
                    info.proteinPerServingG?.let { stringResource(R.string.p, grams(it)) }, info.carbsPerServingG?.let { stringResource(R.string.g_4c2d, grams(it)) },
                    info.fatPerServingG?.let { stringResource(R.string.l_4a79, grams(it)) },
                ).joinToString(" · ")
            }
        }
        SupplementKind.DOSE -> info.doseAmount?.let {
            val perDay = info.dosesPerDay ?: 1
            stringResource(R.string.par_prise_a84c, Labels.amount(info.doseUnit ?: SupplementUnit.G, it)) + ", " + pluralStringResource(R.plurals.fois_par_jour, perDay, perDay)
        } ?: stringResource(R.string.preciser_la_dose)
    }
    val flavor = info.flavor?.takeIf { it.isNotEmpty() } ?: return values
    return Format.capitalizedFirst(flavor) + " · " + values
}

/** Détail d'un complément selon sa nature (spec 007), enregistré à la saisie. */
@Composable
fun SupplementSheet(name: String, preferences: PreferencesEntity, save: (PreferencesEntity) -> Unit, back: () -> Unit) {
    val info = preferences.supplementInfo(name)
    fun update(next: SupplementInfo) = save(preferences.withSupplementInfo(name, next))
    val kind = info.resolvedKind(name)
    var flavor by rememberSaveable { mutableStateOf(info.flavor ?: "") }
    SheetPage(FoodNames.label(name), close = back, footer = {
        MarketButton(stringResource(R.string.retirer_ce_complement), Modifier.testTag("removeSupplement"), kind = ButtonKind.Danger) {
            save(preferences.withList(ListField.SUPPLEMENTS, preferences.supplements - name))
            back()
        }
    }) {
        SegmentBar(listOf(Segment(SupplementKind.MACRO, stringResource(R.string.apporte_des_macros)), Segment(SupplementKind.DOSE, stringResource(R.string.dose_simple))), kind, Modifier.testTag("supplementKind")) { update(info.copy(kind = it)) }
        val taste = @Composable { label: String ->
            FieldBox(flavor, { flavor = it; update(info.copy(flavor = it.ifEmpty { null })) }, Modifier.testTag("supplementFlavor"), label = label, placeholder = stringResource(R.string.gout_ex_chocolat_vanille))
        }
        if (kind == SupplementKind.MACRO) {
            taste(stringResource(R.string.gout))
            EvenRow(stackFrom = 1.4f) {
                Amount(stringResource(R.string.taille_d_une_dose), info.servingG, "g", "servingSize") { update(info.copy(servingG = it)) }
                Amount(stringResource(R.string.calories), info.kcalPerServing, "kcal", "kcalPerServing") { update(info.copy(kcalPerServing = it)) }
            }
            EvenRow(stackFrom = 1.4f) {
                Amount(stringResource(R.string.proteines_3171), info.proteinPerServingG, "g", "proteinPerServing") { update(info.copy(proteinPerServingG = it)) }
                Amount(stringResource(R.string.glucides_5e60), info.carbsPerServingG, "g", "carbsPerServing") { update(info.copy(carbsPerServingG = it)) }
            }
            EvenRow(stackFrom = 1.4f) {
                Amount(stringResource(R.string.lipides_ad09), info.fatPerServingG, "g", "fatPerServing") { update(info.copy(fatPerServingG = it)) }
                Box(Modifier)
            }
            SideNote(stringResource(R.string.valeurs_de_l_etiquette_par_dose_calories))
        } else {
            Dose(info, ::update)
            taste(stringResource(R.string.gout_facultatif))
            SideNote(stringResource(R.string.aucune_calorie_prise_placee_dans_un_repas))
        }
    }
}

@Composable
private fun Dose(info: SupplementInfo, update: (SupplementInfo) -> Unit) {
    val p = Theme.palette
    val unit = info.doseUnit ?: SupplementUnit.G
    var text by rememberSaveable { mutableStateOf(info.doseAmount?.let { Format.number(it, 2) } ?: "") }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SoftCard(p.carbs, spacing = 0.dp) {
            CapFont(1.5f) {
                val style = Type.display(64).copy(color = p.ink, textAlign = TextAlign.Center)
                Row(Modifier.align(Alignment.CenterHorizontally), Arrangement.spacedBy(6.dp)) {
                    PlainField(text, { text = it; update(info.copy(doseAmount = Format.parse(it))) }, "0", Modifier.width(numberWidth(text.ifEmpty { "0" }, style).coerceAtMost(200.dp)).alignByBaseline().testTag("doseAmount"),
                        style, number = true, label = stringResource(R.string.par_prise_804f))
                    Text(Labels.unit(unit), Modifier.alignByBaseline(), style = Type.display(24, FontWeight.Bold), color = p.carbs.ink)
                }
            }
            Text(stringResource(R.string.par_prise_e060), Modifier.align(Alignment.CenterHorizontally), style = Type.sub(), color = p.carbs.ink)
        }
        Wrap { for (option in SupplementUnit.entries) Chip(Labels.unit(option), option == unit) { update(info.copy(doseUnit = option)) } }
        RowCard {
            val label = stringResource(R.string.prises_par_jour_c9f6)
            val count = info.dosesPerDay ?: 1
            ControlRow(label) { MarketStepper(label, "$count", count > 1, count < 4, decrease = { update(info.copy(dosesPerDay = count - 1)) }, increase = { update(info.copy(dosesPerDay = count + 1)) }) }
        }
    }
}

@Composable
private fun Amount(label: String, value: Double?, unit: String, tag: String, change: (Double?) -> Unit) {
    var text by rememberSaveable { mutableStateOf(value?.let { Format.number(it, 1) } ?: "") }
    FieldBox(text, { text = it; change(Format.parse(it)) }, Modifier.testTag(tag), label = label, placeholder = "0", unit = unit, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))
}
