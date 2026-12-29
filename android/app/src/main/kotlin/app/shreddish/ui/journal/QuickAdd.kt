package app.shreddish.ui.journal

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ai.OpenFoodFacts
import app.shreddish.core.AllergenFamily
import app.shreddish.core.AllergyGuard
import app.shreddish.core.FoodArt
import app.shreddish.core.MacroTotals
import app.shreddish.data.JournalDao
import app.shreddish.data.QuickFoodEntity
import app.shreddish.data.QuickLog
import app.shreddish.ui.Feedback
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.RollingText
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.market.*
import app.shreddish.ui.meal.AllergyWarningCard
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import kotlin.math.ceil
import kotlin.math.floor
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

/** Code-barres lu mais produit inutilisable, ou lecteur absent. */
private enum class ScanFailure(val icon: String, val title: Int?, val message: Int) {
    UNKNOWN("search", R.string.produit_inconnu, R.string.produit_inconnu_d_open_food_facts_cherche),
    INCOMPLETE("info", R.string.valeurs_manquantes, R.string.ce_produit_n_a_pas_de_valeurs),
    OFFLINE("wifi", R.string.pas_de_connexion, R.string.pas_de_connexion_cherche_l_aliment_dans),
    /** Lecteur Google Play services absent ou en échec : recherche et saisie libre restent. */
    READER("cam", null, R.string.android_scanner_unavailable),
}

/**
 * Journal rapide (portage de `QuickAddView`, spec 017 FR-1716) : favoris et récents en un toucher, recherche Ciqual,
 * code-barres (Open Food Facts), saisie libre en dernier recours. `noted` : écart enregistré, en kcal.
 */
@Composable
fun QuickAddScreen(dao: JournalDao, dayId: Long, allergies: List<String>, manual: () -> Unit, back: () -> Unit, noted: (Double) -> Unit = {}) {
    var query by rememberSaveable { mutableStateOf("") }
    var suggestions by remember { mutableStateOf(emptyList<QuickFoodEntity>()) }
    var portion by rememberSaveable(stateSaver = portionSaver) { mutableStateOf<PortionChoice?>(null) }
    var lookingUp by remember { mutableStateOf(false) }
    var failure by rememberSaveable { mutableStateOf<ScanFailure?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val search = remember { FocusRequester() }
    LaunchedEffect(Unit) { suggestions = QuickLog.suggestions(dao) }
    fun lookUp(code: String) = scope.launch {
        QuickLog.find(dao, "", code, null)?.let { portion = PortionChoice(it); return@launch }
        lookingUp = true
        try {
            val product = OpenFoodFacts.product(code) { context.getString(R.string.produit, it) }
            portion = PortionChoice(product.name, product.per100g, product.servingG ?: 100.0, product.barcode, null, false, product.allergens, product.traces)
        } catch (e: OpenFoodFacts.Error) {
            failure = when (e.failure) {
                OpenFoodFacts.Failure.NOT_FOUND -> ScanFailure.UNKNOWN
                OpenFoodFacts.Failure.INCOMPLETE -> ScanFailure.INCOMPLETE
                OpenFoodFacts.Failure.NETWORK -> ScanFailure.OFFLINE
            }
        } finally {
            lookingUp = false
        }
    }
    fun scan() {
        val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_EAN_13, Barcode.FORMAT_EAN_8, Barcode.FORMAT_UPC_E, Barcode.FORMAT_UPC_A).build()
        GmsBarcodeScanning.getClient(context, options).startScan().addOnSuccessListener { barcode -> barcode.rawValue?.let { lookUp(it) } }
            .addOnFailureListener { failure = ScanFailure.READER }
    }
    SheetPage(stringResource(R.string.ajouter_un_ecart)) {
        FieldBox(
            query, { query = it }, Modifier.focusRequester(search).testTag("quickSearch"), placeholder = stringResource(R.string.chercher_un_aliment), icon = "search",
            keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
            trailing = if (query.isEmpty()) null else ({ RoundButton(stringResource(R.string.effacer), "x", kind = RoundKind.CLEAR, tint = Theme.palette.muted) { query = "" } }),
        )
        if (query.trim().length < 2) {
            EvenRow {
                EntryTile(stringResource(R.string.scanner_un_code_barres), "scan", Theme.palette.action, Modifier.testTag("scanBarcode"), ::scan)
                EntryTile(stringResource(R.string.saisie_libre), "pen", Theme.palette.fat, Modifier.testTag("manualExtra"), manual)
            }
            if (lookingUp) Row(Modifier.fillMaxWidth().heightIn(min = 44.dp), Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                CircularProgressIndicator(Modifier.size(20.dp), color = Theme.palette.accent, strokeWidth = 2.5.dp)
                Text(stringResource(R.string.recherche_du_produit), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.ink)
            }
            // Rien encore ajouté : ce que la recherche couvre et ce qui reviendra ici (comme iOS).
            if (suggestions.isEmpty()) NoteText(stringResource(R.string.cherche_parmi_plus_de_3_000_aliments), Modifier.testTag("quickAddHint"))
            else {
                SectionHead(stringResource(R.string.favoris_et_recents))
                RowCard {
                    for (food in suggestions) Row(verticalAlignment = Alignment.CenterVertically) {
                        FoodRow(food.name, food.per100g, Modifier.weight(1f).tap(pressed = 0.98f) { portion = PortionChoice(food) }.testTag("quick-${food.name}"))
                        FavoriteStar(food.isFavorite, Modifier.offset(x = 10.dp)) {
                            val changed = food.copy(isFavorite = !food.isFavorite)
                            suggestions = suggestions.map { if (it.id == food.id) changed else it }
                            scope.launch { dao.save(changed) }
                        }
                    }
                }
            }
        } else {
            val foods = app.shreddish.ui.meal.rememberFoodSearch(query)
            SectionHead(stringResource(R.string.table_ciqual), note = pluralStringResource(R.plurals.resultats, foods.size, foods.size))
            if (foods.isEmpty()) EmptyPlate(stringResource(R.string.rien_trouve), stringResource(R.string.essaie_un_autre_mot_ou_saisis_le)) { MarketButton(stringResource(R.string.saisie_libre), kind = ButtonKind.Card, onClick = manual) }
            else {
                RowCard {
                    for (food in foods) FoodRow(
                        food.name, food.per100g, Modifier.tap(pressed = 0.98f) { portion = PortionChoice(food.name, food.per100g, 100.0, null, food.code, false) }.testTag("food-${food.code}"),
                        highlight = query.trim(), isCompact = true,
                    )
                }
                NoteText(stringResource(R.string.pour_100_g_plus_de_3_000))
            }
        }
    }
    portion?.let { choice ->
        // Saisie hors de la feuille : gardée quand l'activité est recréée.
        val text = rememberSaveable { mutableStateOf(Math.round(choice.grams).toString()) }
        val favorite = rememberSaveable { mutableStateOf(choice.isFavorite) }
        MarketSheet({ portion = null }) {
            PortionPage(choice, allergies, text, favorite) { grams, favorite ->
                portion = null
                scope.launch {
                    QuickLog.log(dao, choice.name, choice.per100g, grams, choice.barcode, choice.foodCode, dayId, favorite, allergens = choice.allergens, traces = choice.traces)
                    noted((choice.per100g * (grams / 100)).kcal)
                    back()
                }
            }
        }
    }
    failure?.let { kind ->
        val unknown = kind == ScanFailure.UNKNOWN
        ConfirmSheet(
            Glyph.Icon(kind.icon), kind.title?.let { stringResource(it) } ?: stringResource(R.string.scanner_un_code_barres), stringResource(kind.message), { failure = null },
            confirm = if (kind == ScanFailure.INCOMPLETE) stringResource(R.string.saisir_l_etiquette) else stringResource(R.string.chercher_dans_la_table),
            cancel = if (unknown) stringResource(R.string.saisie_libre) else stringResource(R.string.annuler), tint = if (kind == ScanFailure.OFFLINE) Theme.palette.fat else Theme.palette.carbs,
            onCancel = { if (unknown) manual() },
        ) { if (kind == ScanFailure.INCOMPLETE) manual() else runCatching { search.requestFocus() } }
    }
}

private fun PortionChoice(food: QuickFoodEntity) =
    // Produit déjà scanné : allergènes et traces gardés avec l'aliment.
    PortionChoice(food.name, food.per100g, food.lastGrams, food.barcode, food.foodCode, food.isFavorite, food.allergens, food.traces)

/** Grande entrée colorée : scanner, saisie libre. */
@Composable
private fun EntryTile(title: String, icon: String, tint: Tint, modifier: Modifier, onClick: () -> Unit) {
    Column(
        modifier.tap(pressed = 0.96f, onClick = onClick).background(tint.soft, RoundedCornerShape(26.dp)).heightIn(min = 124.dp).padding(16.dp),
        Arrangement.SpaceBetween,
    ) {
        Box(Modifier.padding(bottom = 14.dp).size(44.dp).background(tint.ink, CircleShape), contentAlignment = Alignment.Center) { Ico(icon, 22.dp, tint = tint.soft) }
        Text(title, style = Type.body(FontWeight.Bold), color = Theme.palette.ink)
    }
}

/** Étoile des favoris : pleine et dorée une fois choisie. */
@Composable
fun FavoriteStar(isOn: Boolean, modifier: Modifier = Modifier, toggle: () -> Unit) {
    val view = rememberHapticView()
    val label = stringResource(R.string.favori)
    Box(
        modifier.size(44.dp).semantics { selected = isOn }.tap(label = label) { Haptics.tick(view); toggle() }
            .feedbackOn(isOn, Theme.palette.carbs.bar) { if (it == true) Feedback.BURST else null },
        contentAlignment = Alignment.Center,
    ) { Ico(if (isOn) "starf" else "star", 22.dp, tint = if (isOn) Theme.palette.carbs.bar else Theme.palette.muted) }
}

/** Aliment : dessin, nom (recherche surlignée), kcal pour 100 g. */
@Composable
fun FoodRow(name: String, per100g: MacroTotals, modifier: Modifier = Modifier, highlight: String = "", isCompact: Boolean = false) {
    val mark = Theme.palette.wheat
    val title = remember(name, highlight, mark) {
        buildAnnotatedString {
            append(name)
            // Sans accents, même longueur : la position trouvée vaut pour le nom affiché.
            fun plain(text: String) = text.map { java.text.Normalizer.normalize(it.toString(), java.text.Normalizer.Form.NFD).first().lowercaseChar() }.joinToString("")
            val at = if (highlight.isEmpty()) -1 else plain(name).indexOf(plain(highlight))
            if (at >= 0) addStyle(SpanStyle(background = mark), at, at + highlight.length)
        }
    }
    Row(modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 9.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically) {
        FoodImage(remember(name) { FoodArt.art(name) }, 36.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Text(title, style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
            if (!isCompact) NoteText(stringResource(R.string.p_pour_100_g, Format.kcal(per100g.kcal), Format.grams(per100g.proteinG)))
        }
        if (isCompact) NoteText(Format.kcal(per100g.kcal))
    }
}

/** Portion en grammes, macros calculées, favori (`PortionView`). */
@Composable
private fun PortionPage(choice: PortionChoice, allergies: List<String>, input: MutableState<String>, starred: MutableState<Boolean>, add: (Double, Boolean) -> Unit) {
    var text by input
    var favorite by starred
    val view = rememberHapticView()
    val grams = Format.parse(text) ?: 0.0
    val macros = choice.per100g * (grams / 100)
    val conflict = AllergyGuard.conflict(choice.name, choice.allergens, choice.traces, allergies)
    val reduce = reduceMotion()
    val pop = remember { Animatable(1f) }
    LaunchedEffect(grams) { if (!reduce) { pop.animateTo(1.1f, tween(90)); pop.animateTo(1f, spring(dampingRatio = 0.5f, stiffness = 500f)) } }
    // Raccourcis : portion habituelle ou de l'emballage d'abord.
    val usual = Math.round(choice.grams).toDouble()
    val common = listOf(10.0, 30.0, 50.0, 100.0)
    val presets = (if (usual in common) common else listOf(usual) + common).take(4).sorted()
    // Pas des boutons : 5 g sous 100 g, puis 10 g.
    fun nudge(up: Boolean) {
        val now = Format.parse(text) ?: 0.0
        val step = if (now - (if (up) 0 else 1) < 100) 5.0 else 10.0
        val next = if (up) floor((now + step) / step) * step else ceil((now - step) / step) * step
        text = Math.round(maxOf(0.0, next)).toString()
        Haptics.tick(view)
    }
    SheetPage(choice.name, closeLabel = stringResource(R.string.annuler), footer = {
        MarketButton(stringResource(R.string.ajouter_au_journal), Modifier.testTag("addPortion"), enabled = grams > 0) { add(grams, favorite) }
    }) {
        Box(Modifier.fillMaxWidth().height(170.dp).background(Theme.palette.protein.soft, RoundedCornerShape(26.dp)), contentAlignment = Alignment.Center) {
            FoodImage(remember(choice.name) { FoodArt.art(choice.name) }, 104.dp, Modifier.graphicsLayer { scaleX = pop.value; scaleY = pop.value })
        }
        CapFont(1.35f) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                RoundButton(stringResource(R.string.moins), "minus", side = 58.dp, enabled = grams > 0) { nudge(false) }
                Row(Modifier.weight(1f), Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally)) {
                    val label = stringResource(R.string.quantite)
                    BasicTextField(
                        text, { value -> text = value.filter { it.isDigit() || it == ',' || it == '.' }.take(5) },
                        Modifier.alignByBaseline().width(numberWidth(text.ifEmpty { "0" }, Type.display(64))).semantics { contentDescription = label }.testTag("portionGrams"),
                        textStyle = Type.display(64).copy(color = Theme.palette.ink, textAlign = TextAlign.Center), singleLine = true, cursorBrush = SolidColor(Theme.palette.accent),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    )
                    Text("g", Modifier.alignByBaseline(), style = Type.display(26, FontWeight.Bold), color = Theme.palette.muted)
                }
                RoundButton(stringResource(R.string.plus), "plus", side = 58.dp) { nudge(true) }
            }
        }
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)) {
            Wrap { for (value in presets) Chip(Format.grams(value), value == grams) { text = Math.round(value).toString() } }
        }
        MarketCard {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    RollingText(Format.kcal(macros.kcal), Type.display(28).copy(color = Theme.palette.ink))
                    NoteText(stringResource(R.string.p_g_l_8913, Format.grams(macros.proteinG), Format.grams(macros.carbsG), Format.grams(macros.fatG)))
                }
                val label = stringResource(R.string.favori)
                Row(
                    Modifier.toggleable(favorite, remember { MutableInteractionSource() }, null, role = Role.Switch) { favorite = it }.testTag("portionFavorite"),
                    Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
                ) {
                    Text(label, style = Type.sub(FontWeight.SemiBold), color = Theme.palette.ink)
                    MarketSwitch(favorite)
                }
            }
        }
        conflict?.let { AllergyWarningCard(it) }
    }
}

/** Ajout d'un extra libre (`AddExtraView`, FR-018) : kcal vides calculées depuis les macros. */
@Composable
fun AddExtraScreen(save: (String, String?, MacroTotals) -> Unit) {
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
    @Composable fun number(title: String, unit: String, value: String, tag: String, change: (String) -> Unit) = FieldBox(
        value, change, Modifier.testTag(tag), label = title, placeholder = "0", unit = unit, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), spoken = title,
    )
    SheetPage(stringResource(R.string.saisie_libre), closeLabel = stringResource(R.string.annuler), footer = {
        MarketButton(stringResource(R.string.ajouter_87c5), Modifier.testTag("saveExtra"), enabled = valid) { save(name.trim(), quantity.ifEmpty { null }, macros) }
    }) {
        FieldBox(name, { name = it }, Modifier.testTag("extraName"), label = stringResource(R.string.nom), placeholder = stringResource(R.string.carre_de_chocolat), spoken = stringResource(R.string.nom))
        FieldBox(quantity, { quantity = it }, label = stringResource(R.string.quantite_facultatif), placeholder = stringResource(R.string.t_2_carres), spoken = stringResource(R.string.quantite_facultatif))
        EvenRow {
            number(stringResource(R.string.calories), "kcal", kcal, "extraKcal") { kcal = it }
            number(stringResource(R.string.proteines_3171), "g", protein, "extraProtein") { protein = it }
        }
        EvenRow {
            number(stringResource(R.string.glucides_5e60), "g", carbs, "extraCarbs") { carbs = it }
            number(stringResource(R.string.lipides_ad09), "g", fat, "extraFat") { fat = it }
        }
        AnimatedVisibility(kcal.isEmpty() && macros.kcal > 0) {
            SoftCard(Theme.palette.leaf, Modifier.fillMaxWidth()) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Ico("flame", 22.dp, tint = Theme.palette.leaf.ink)
                    Text(stringResource(R.string.calcule_depuis_les_macros, Format.kcal(macros.kcal)), style = Type.sub(FontWeight.Medium), color = Theme.palette.leaf.ink)
                }
            }
        }
    }
}
