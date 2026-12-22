package app.shreddish.ui.journal

import androidx.compose.foundation.layout.size
import androidx.compose.foundation.border
import androidx.compose.material.icons.outlined.Search
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.EditNote
import androidx.compose.material.icons.outlined.QrCodeScanner
import androidx.compose.material.icons.outlined.Star
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ai.OpenFoodFacts
import app.shreddish.core.AllergenFamily
import app.shreddish.core.AllergyGuard
import app.shreddish.core.FoodSearch
import app.shreddish.core.MacroTotals
import app.shreddish.data.JournalDao
import app.shreddish.data.QuickFoodEntity
import app.shreddish.data.QuickLog
import app.shreddish.ui.Format
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.InlineField
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.SectionHeader
import app.shreddish.ui.ToggleRow
import app.shreddish.ui.meal.AllergyWarningCard
import app.shreddish.ui.theme.Theme
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import kotlinx.coroutines.launch

/** Aliment choisi, en attente de sa portion (`PortionChoice`). */
data class PortionChoice(
    val name: String, val per100g: MacroTotals, val grams: Double, val barcode: String?, val foodCode: Int?, val isFavorite: Boolean,
    val allergens: Set<AllergenFamily> = emptySet(), val traces: Set<AllergenFamily> = emptySet(),
)

/** Portion en cours gardée à la rotation ; liste vide : aucune. */
private val portionSaver = androidx.compose.runtime.saveable.listSaver<PortionChoice?, Any?>(
    save = { p ->
        if (p == null) emptyList() else listOf(
            p.name, p.per100g.kcal, p.per100g.proteinG, p.per100g.carbsG, p.per100g.fatG, p.grams, p.barcode, p.foodCode, p.isFavorite,
            ArrayList(p.allergens.map { it.id }), ArrayList(p.traces.map { it.id }),
        )
    },
    restore = { v ->
        fun families(value: Any?) = app.shreddish.core.Allergens.all.filter { it.id in (value as List<*>) }.toSet()
        if (v.isEmpty()) null else PortionChoice(
            v[0] as String, MacroTotals(v[1] as Double, v[2] as Double, v[3] as Double, v[4] as Double), v[5] as Double, v[6] as String?, v[7] as Int?,
            v[8] as Boolean, families(v[9]), families(v[10]),
        )
    },
)

/**
 * Journal rapide (portage de `QuickAddView`, spec 017 FR-1716) : favoris et récents en un toucher, recherche Ciqual,
 * code-barres (Open Food Facts), saisie libre en dernier recours.
 */
@Composable
fun QuickAddScreen(dao: JournalDao, dayId: Long, allergies: List<String>, manual: () -> Unit, back: () -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    var suggestions by remember { mutableStateOf(emptyList<QuickFoodEntity>()) }
    var portion by rememberSaveable(stateSaver = portionSaver) { mutableStateOf<PortionChoice?>(null) }
    var lookingUp by remember { mutableStateOf(false) }
    var scanError by rememberSaveable { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    LaunchedEffect(Unit) { suggestions = QuickLog.suggestions(dao) }
    fun lookUp(code: String) = scope.launch {
        scanError = null
        QuickLog.find(dao, "", code, null)?.let {
            portion = PortionChoice(it.name, it.per100g, it.lastGrams, it.barcode, it.foodCode, it.isFavorite, it.allergens, it.traces)
            return@launch
        }
        lookingUp = true
        try {
            val product = OpenFoodFacts.product(code) { context.getString(R.string.produit, it) }
            portion = PortionChoice(product.name, product.per100g, product.servingG ?: 100.0, product.barcode, null, false, product.allergens, product.traces)
        } catch (e: OpenFoodFacts.Error) {
            scanError = context.getString(
                when (e.failure) {
                    OpenFoodFacts.Failure.NOT_FOUND -> R.string.produit_inconnu_d_open_food_facts_cherche
                    OpenFoodFacts.Failure.INCOMPLETE -> R.string.valeurs_nutritionnelles_manquantes_pour_ce_produit_saisis
                    OpenFoodFacts.Failure.NETWORK -> R.string.pas_de_connexion_cherche_l_aliment_dans
                },
            )
        } finally {
            lookingUp = false
        }
    }
    PushedScreen(stringResource(R.string.ajouter_au_journal), back, inline = true, closeLabel = stringResource(R.string.fermer)) {
        // Recherche iOS : capsule avec loupe.
        Row(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(50)).border(0.5.dp, Theme.palette.line, RoundedCornerShape(50)).padding(start = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.Search, null, tint = Theme.palette.ink, modifier = Modifier.size(20.dp))
            InlineField(query, { query = it }, stringResource(R.string.chercher_un_aliment), Modifier.weight(1f).testTag("quickSearch"))
        }
        if (query.trim().length < 2) {
            FormSection {
                Option(Icons.Outlined.QrCodeScanner, stringResource(R.string.scanner_un_code_barres), "scanBarcode") {
                    val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_EAN_13, Barcode.FORMAT_EAN_8, Barcode.FORMAT_UPC_E, Barcode.FORMAT_UPC_A).build()
                    scanError = null
                    // Lecteur Google Play services absent ou en échec : message, recherche et saisie libre restent.
                    GmsBarcodeScanning.getClient(context, options).startScan().addOnSuccessListener { barcode -> barcode.rawValue?.let { lookUp(it) } }
                        .addOnFailureListener { scanError = context.getString(R.string.android_scanner_unavailable) }
                }
                RowDivider()
                Option(Icons.Outlined.EditNote, stringResource(R.string.saisie_libre), "manualExtra", manual)
                if (lookingUp) Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    CircularProgressIndicator(Modifier.width(20.dp), color = Theme.palette.accent, strokeWidth = 2.dp)
                    Text(stringResource(R.string.recherche_du_produit), color = Theme.palette.muted)
                }
                scanError?.let { Text(it, Modifier.padding(16.dp), style = MaterialTheme.typography.bodySmall, color = Theme.palette.tomato) }
            }
            // Rien encore ajouté : ce que la recherche couvre et ce qui reviendra ici (comme iOS).
            if (suggestions.isEmpty()) Text(
                stringResource(R.string.cherche_parmi_plus_de_3_000_aliments), Modifier.padding(horizontal = 4.dp).testTag("quickAddHint"),
                style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted,
            )
            if (suggestions.isNotEmpty()) {
                SectionHeader(stringResource(R.string.favoris_et_recents))
                FormSection {
                    suggestions.forEachIndexed { index, food ->
                        if (index > 0) RowDivider()
                        FoodRow(food.name, food.per100g, food.isFavorite, "quick-${food.name}") {
                            portion = PortionChoice(food.name, food.per100g, food.lastGrams, food.barcode, food.foodCode, food.isFavorite, food.allergens, food.traces)
                        }
                    }
                }
            }
        } else {
            SectionHeader(stringResource(R.string.table_ciqual))
            FormSection {
                app.shreddish.ui.meal.rememberFoodSearch(query).forEachIndexed { index, food ->
                    if (index > 0) RowDivider()
                    FoodRow(food.name, food.per100g, false, "food-${food.code}") { portion = PortionChoice(food.name, food.per100g, 100.0, null, food.code, false) }
                }
            }
        }
    }
    portion?.let { choice ->
        PortionDialog(choice, allergies, dismiss = { portion = null }) { grams, favorite ->
            portion = null
            scope.launch {
                QuickLog.log(dao, choice.name, choice.per100g, grams, choice.barcode, choice.foodCode, dayId, favorite, allergens = choice.allergens, traces = choice.traces)
                back()
            }
        }
    }
}

@Composable
private fun Option(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, tag: String, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(16.dp).testTag(tag), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = Theme.palette.ink)
        Text(title, style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
    }
}

@Composable
private fun FoodRow(name: String, per100g: MacroTotals, favorite: Boolean, tag: String, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 10.dp).testTag(tag), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(name, color = Theme.palette.ink, style = MaterialTheme.typography.bodyLarge)
            Text(stringResource(R.string.p_pour_100_g, Format.kcal(per100g.kcal), Format.grams(per100g.proteinG)), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        }
        if (favorite) Icon(Icons.Outlined.Star, null, tint = Theme.palette.wheatInk)
    }
}

/** Portion en grammes, macros calculées, favori (`PortionView`). */
@Composable
private fun PortionDialog(choice: PortionChoice, allergies: List<String>, dismiss: () -> Unit, add: (Double, Boolean) -> Unit) {
    var grams by rememberSaveable { mutableStateOf(Math.round(choice.grams).toString()) }
    var favorite by rememberSaveable { mutableStateOf(choice.isFavorite) }
    val value = Format.parse(grams) ?: 0.0
    val macros = choice.per100g * (value / 100)
    val conflict = AllergyGuard.conflict(choice.name, choice.allergens, choice.traces, allergies)
    AlertDialog(
        onDismissRequest = dismiss,
        title = { Text(choice.name) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                conflict?.let {
                    AllergyWarningCard(it)
                    if (it.isTrace) Text(stringResource(R.string.l_emballage_indique_peut_contenir_des_traces), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                }
                // Lignes alignées sur le titre du dialogue (sans la marge des lignes de formulaire).
                DialogRow(stringResource(R.string.quantite)) {
                    InlineField(grams, { grams = it }, "100", Modifier.width(100.dp).testTag("portionGrams"), number = true, align = TextAlign.End)
                    Text("g", color = Theme.palette.muted)
                }
                DialogRow(stringResource(R.string.calories)) { Text(Format.kcal(macros.kcal), color = Theme.palette.ink, fontWeight = FontWeight.SemiBold) }
                Text(stringResource(R.string.p_g_l_7a15, Format.kcal(macros.kcal), Format.grams(macros.proteinG), Format.grams(macros.carbsG), Format.grams(macros.fatG)), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                DialogRow(stringResource(R.string.favori), Modifier.clickable { favorite = !favorite }) { app.shreddish.ui.IOSSwitch(favorite, { favorite = it }) }
            }
        },
        confirmButton = { TextButton(enabled = value > 0, onClick = { add(value, favorite) }, modifier = Modifier.testTag("addPortion")) { Text(stringResource(R.string.ajouter)) } },
        dismissButton = { TextButton(onClick = dismiss) { Text(stringResource(R.string.annuler)) } },
    )
}

/** Ligne libellé / valeur d'un dialogue, sans marge latérale. */
@Composable
private fun DialogRow(label: String, modifier: Modifier = Modifier, trailing: @Composable () -> Unit) {
    Row(modifier.fillMaxWidth().heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
        trailing()
    }
}

/** Ajout d'un extra libre (`AddExtraView`, FR-018) : kcal vides calculées depuis les macros. */
@Composable
fun AddExtraScreen(save: (String, String?, MacroTotals) -> Unit, back: () -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    var quantity by rememberSaveable { mutableStateOf("") }
    var kcal by rememberSaveable { mutableStateOf("") }
    var protein by rememberSaveable { mutableStateOf("") }
    var carbs by rememberSaveable { mutableStateOf("") }
    var fat by rememberSaveable { mutableStateOf("") }
    val p = Format.parse(protein) ?: 0.0
    val c = Format.parse(carbs) ?: 0.0
    val f = Format.parse(fat) ?: 0.0
    val macros = MacroTotals(Format.parse(kcal) ?: (4 * p + 4 * c + 9 * f), p, c, f)
    val valid = name.isNotBlank() && macros.kcal > 0 && listOf(kcal, protein, carbs, fat).all { it.isEmpty() || (Format.parse(it) ?: -1.0) >= 0 }
    PushedScreen(stringResource(R.string.ajouter_un_ecart), back, inline = true, actions = {
        app.shreddish.ui.ToolbarConfirmButton(stringResource(R.string.ajouter), Modifier.testTag("saveExtra"), enabled = valid) { save(name.trim(), quantity.ifEmpty { null }, macros) }
    }) {
        FormSection {
            InlineField(name, { name = it }, stringResource(R.string.nom_ex_carre_de_chocolat), Modifier.fillMaxWidth().testTag("extraName"))
            RowDivider()
            InlineField(quantity, { quantity = it }, stringResource(R.string.quantite_optionnel), Modifier.fillMaxWidth())
        }
        FormSection(footer = if (kcal.isEmpty() && macros.kcal > 0) stringResource(R.string.calcule_depuis_les_macros, Format.kcal(macros.kcal)) else null) {
            for ((label, pair) in listOf(
                R.string.calories_kcal to (kcal to { v: String -> kcal = v }), R.string.proteines_g to (protein to { v: String -> protein = v }),
                R.string.glucides_g to (carbs to { v: String -> carbs = v }), R.string.lipides_g to (fat to { v: String -> fat = v }),
            )) {
                FormRow(stringResource(label)) { InlineField(pair.first, pair.second, "0", Modifier.width(100.dp), number = true, align = TextAlign.End) }
                RowDivider()
            }
        }
    }
}
