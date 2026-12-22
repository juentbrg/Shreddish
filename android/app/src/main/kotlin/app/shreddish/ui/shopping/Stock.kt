package app.shreddish.ui.shopping

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.IngredientDTO
import app.shreddish.core.ManualStock
import app.shreddish.core.ManualStockItem
import app.shreddish.core.MeasureUnit
import app.shreddish.core.PriceCatalog
import app.shreddish.core.PurchaseProduct
import app.shreddish.core.ShoppingListBuilder
import app.shreddish.core.StockEntry
import app.shreddish.core.TextNormalizer
import app.shreddish.ui.Format
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.meal.quantityText
import app.shreddish.ui.theme.Theme
import java.time.LocalDate
import kotlinx.serialization.json.Json

/** Stock du jour (`StockView` iOS) : articles montrés, ajoutés trop courts, articles ajoutés par identifiant. */
class StockState(
    val entries: List<StockEntry>, val tooShort: List<StockEntry>, val manual: Map<String, ManualStockItem>, val today: LocalDate,
)

/** Actions de « Gérer mon stock ». */
class StockActions(
    val load: suspend () -> StockState,
    val remove: (StockEntry) -> Unit,
    /** Produit, quantité achetée, estimée, article remplacé (correction). */
    val save: (String, Double, Boolean, Boolean, StockEntry?) -> Unit,
)

/**
 * « Gérer mon stock » (spec 027, FR-2725, `StockView` iOS), design « Marché » des courses : carte de tête (valeur, nombre
 * d'articles), cartes par rayon. Ajouter ce qu'on a déjà, corriger une quantité, déclarer un produit épuisé.
 */
@Composable
fun StockScreen(actions: StockActions, back: () -> Unit) {
    val revision by app.shreddish.data.ManualStockStore.revision.collectAsState()
    val state by produceState<StockState?>(null, revision) { value = actions.load() }
    var editing by rememberSaveable(stateSaver = entrySaver) { mutableStateOf<StockEntry?>(null) }
    var adding by rememberSaveable { mutableStateOf(false) }
    PushedScreen(stringResource(R.string.ton_stock), back) {
        val s = state ?: return@PushedScreen
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            SummaryCard(s)
            app.shreddish.ui.PillButton(stringResource(R.string.ajouter_au_stock), Modifier.testTag("addStock"), icon = Icons.Outlined.Add) { adding = true }
            if (s.entries.isEmpty()) {
                Text(
                    stringResource(R.string.rien_en_stock_pour_l_instant_ajoute), Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(14.dp),
                    style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted,
                )
            }
            s.entries.groupBy { it.ingredient.aisle }.toSortedMap(compareBy { it.sortIndex }).forEach { (aisle, entries) ->
                Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(22.dp)).padding(horizontal = 14.dp, vertical = 6.dp)) {
                    Row(Modifier.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Box(Modifier.size(10.dp).background(app.shreddish.ui.meal.aisleColor(aisle), CircleShape))
                        Text(app.shreddish.ui.meal.aisleLabel(aisle), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
                        Text("${entries.size}", style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
                    }
                    val sorted = entries.sortedWith(compareBy(java.text.Collator.getInstance()) { it.ingredient.name })
                    sorted.forEachIndexed { index, entry ->
                        StockRow(entry, s, edit = { editing = entry }, remove = { actions.remove(entry) })
                        if (index < sorted.size - 1) HorizontalDivider(color = Theme.palette.line)
                    }
                }
            }
            if (s.tooShort.isNotEmpty()) {
                Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(stringResource(R.string.ne_tient_pas_jusqu_a_la_fin), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = Theme.palette.tomatoInk)
                    Text(stringResource(R.string.pas_deduit_des_courses_a_manger_avant), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                    s.tooShort.forEach { entry -> StockRow(entry, s, edit = null, remove = { actions.remove(entry) }) }
                }
            }
        }
    }
    if (adding) StockEditDialog(null, null, dismiss = { adding = false }) { id, quantity, estimated, frozen -> actions.save(id, quantity, estimated, frozen, null) }
    editing?.let { entry ->
        // Quantité saisie = quantité montrée : la part déjà prise par les repas mangés, retirée à l'affichage, est rajoutée
        // pour ne pas la retirer deux fois (FR-2728).
        StockEditDialog(entry, state?.manual?.get(entry.manualId ?: ""), dismiss = { editing = null }) { id, quantity, estimated, frozen -> actions.save(id, quantity + purchasedEaten(entry), estimated, frozen, entry) }
    }
}

/** Carte de tête : valeur et nombre d'articles déjà chez soi, comme le ticket des courses. */
@Composable
private fun SummaryCard(s: StockState) {
    val value = s.entries.sumOf { entry -> productId(entry)?.let { PriceCatalog.shared.product(it)?.cost(purchased(entry)) } ?: 0.0 }
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(26.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(stringResource(R.string.ton_stock), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        Text(
            Format.cost(value), Modifier.testTag("stockValue"),
            style = MaterialTheme.typography.displaySmall.copy(fontFamily = app.shreddish.ui.theme.displayAt(38), fontSize = 38.sp, lineHeight = 42.sp),
            fontWeight = FontWeight.ExtraBold, color = Theme.palette.ink,
        )
        Text(
            // Pluriel de la langue (« 0 article » au singulier en français).
            pluralStringResource(R.plurals.android_articles_at_home, s.entries.size, s.entries.size),
            style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink,
        )
        Text(stringResource(R.string.deduit_de_la_liste_de_courses_et), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
    }
}

/** Identifiant du produit d'un article du stock. */
private fun productId(entry: StockEntry) = ShoppingListBuilder.lineKey(entry.ingredient)?.let { ShoppingListBuilder.productOfKey(it).first }

/** Version surgelée d'un produit frais. */
private fun isFrozen(entry: StockEntry) = ShoppingListBuilder.lineKey(entry.ingredient)?.let { ShoppingListBuilder.productOfKey(it).second } ?: false

/** Quantité telle qu'achetée (avant part comestible), comme on la pèse. */
private fun purchased(entry: StockEntry): Double {
    val unit = entry.ingredient.measureUnit ?: MeasureUnit.G
    val edible = productId(entry)?.let { PriceCatalog.shared.purchasedFood(it)?.second }
    if (unit == MeasureUnit.PIECE || edible == null || edible <= 0) return entry.ingredient.quantity
    return Math.round(entry.ingredient.quantity / edible).toDouble()
}

/** Part prise par les repas mangés du planning montré (FR-2728), dans la même unité que [purchased]. */
private fun purchasedEaten(entry: StockEntry): Double {
    if (entry.eaten <= 0) return 0.0
    val unit = entry.ingredient.measureUnit ?: MeasureUnit.G
    val edible = productId(entry)?.let { PriceCatalog.shared.purchasedFood(it)?.second }
    if (unit == MeasureUnit.PIECE || edible == null || edible <= 0) return entry.eaten
    return Math.round(entry.eaten / edible).toDouble()
}

/** Article : nom, origine, quantité, conservation ; appui pour corriger, menu « … » pour retirer. */
@Composable
private fun StockRow(entry: StockEntry, state: StockState, edit: (() -> Unit)?, remove: () -> Unit) {
    val manual = entry.manualId?.let { state.manual[it] }
    val last = LocalDate.ofEpochDay(entry.lastDay.toLong())
    var menu by remember { mutableStateOf(false) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f).heightIn(min = 52.dp).clickable(enabled = edit != null) { edit?.invoke() }.padding(vertical = 6.dp).testTag("stockRow"), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(app.shreddish.ui.FoodNames.label(ManualStock.shelfName(entry.ingredient.name, entry.ingredient.aisle)), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
                Text(stringResource(if (manual == null) R.string.reste_de_tes_courses else R.string.ajoute_a_la_main), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
            }
            Column(horizontalAlignment = Alignment.End) {
                Text((if (manual?.estimated == true) "~" else "") + quantityText(purchased(entry), entry.ingredient.measureUnit ?: MeasureUnit.G), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
                Text(
                    if (last.toEpochDay() - state.today.toEpochDay() > 60) stringResource(R.string.se_garde_encore_longtemps) else stringResource(R.string.bon_jusqu_au, Format.shortDate(last)),
                    style = MaterialTheme.typography.labelSmall, color = if (last.isBefore(state.today)) Theme.palette.tomato else Theme.palette.muted,
                )
            }
        }
        Box {
            IconButton(onClick = { menu = true }, modifier = Modifier.testTag("stockRowMenu")) {
                Icon(Icons.Outlined.MoreHoriz, stringResource(R.string.actions), tint = Theme.palette.muted)
            }
            DropdownMenu(menu, { menu = false }) {
                edit?.let { DropdownMenuItem({ Text(stringResource(R.string.modifier)) }, onClick = { menu = false; it() }) }
                DropdownMenuItem(
                    { Text(stringResource(if (edit == null) R.string.supprimer_1acf else R.string.je_n_en_ai_plus), color = Theme.palette.tomatoInk) },
                    onClick = { menu = false; remove() }, modifier = Modifier.testTag("removeStock"),
                )
            }
        }
    }
}

/** Article en cours de correction gardé à la rotation ; liste vide : aucun. */
private val entrySaver = androidx.compose.runtime.saveable.listSaver<StockEntry?, Any?>(
    save = { e -> if (e == null) emptyList() else listOf(Json.encodeToString(IngredientDTO.serializer(), e.ingredient), e.lastDay, e.manualId, e.eaten) },
    restore = { v -> if (v.isEmpty()) null else StockEntry(Json.decodeFromString(IngredientDTO.serializer(), v[0] as String), v[1] as Int, v[2] as String?, v[3] as Double) },
)

/** Remplissage d'un paquet entamé : plein, ¾, ½, ¼, un fond. */
private val FILLS = listOf(1.0, 0.75, 0.5, 0.25, 0.1)

@Composable
private fun fillLabel(fill: Double) = stringResource(
    when (fill) {
        1.0 -> R.string.plein
        0.75 -> R.string.aux_trois_quarts
        0.5 -> R.string.a_moitie
        0.25 -> R.string.au_quart
        else -> R.string.un_fond
    },
)

/** Ajout ou correction (`StockEditSheet` iOS) : produit du catalogue (autocomplétion), quantité exacte ou estimée. */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun StockEditDialog(entry: StockEntry?, manual: ManualStockItem?, dismiss: () -> Unit, save: (String, Double, Boolean, Boolean) -> Unit) {
    val initial = entry?.let { productId(it) }?.let { PriceCatalog.shared.product(it) }
    // Article ajouté : son option ; viande à la coupe congelée sur la ligne du frais (FR-2726).
    var frozen by rememberSaveable { mutableStateOf(manual?.frozen ?: entry?.let(::isFrozen) ?: false) }
    var productKey by rememberSaveable { mutableStateOf(initial?.id) }
    val product = productKey?.let { PriceCatalog.shared.product(it) }
    var query by rememberSaveable { mutableStateOf("") }
    var estimated by rememberSaveable { mutableStateOf(entry == null) }
    // Sans séparateur de milliers (« 1 500 » ne se relit pas) ; article estimé gardé tel quel : reste « ~ ».
    val prefilled = remember { entry?.let { Format.input(purchased(it)) } }
    var exact by rememberSaveable { mutableStateOf(prefilled ?: "") }
    var pieces by rememberSaveable { mutableIntStateOf(1) }
    var packSize by rememberSaveable { mutableStateOf(initial?.let { sizes(it, frozen).last() } ?: 500.0) }
    // Surgelé : formats des sachets surgelés ; frais : ceux du catalogue.
    fun setFrozen(on: Boolean, p: PurchaseProduct) {
        frozen = on
        if (packSize !in sizes(p, on)) packSize = sizes(p, on).last()
    }
    var fill by rememberSaveable { mutableStateOf(1.0) }
    val context = androidx.compose.ui.platform.LocalContext.current
    val typed = TextNormalizer.basic(query)
    val suggestions = if (typed.isEmpty()) emptyList() else PriceCatalog.shared.productsById.values
        // Nom français ou nom affiché (traduit) : la recherche marche dans la langue de l'app (iOS `StockView`).
        .map { it to TextNormalizer.basic(app.shreddish.ui.FoodNames.label(context, it.label)) }
        .filter { it.second.contains(typed) || TextNormalizer.basic(it.first.label).contains(typed) }
        .sortedWith(compareBy({ if (it.second.startsWith(typed)) 0 else 1 }, { it.second })).take(6).map { it.first }
    fun quantity(p: PurchaseProduct): Double? {
        if (!estimated) return Format.parseInput(exact)?.takeIf { it > 0 }
        pieceWeight(p)?.let { return if (p.unit == MeasureUnit.PIECE) pieces.toDouble() else pieces * it }
        return Math.round(packSize * fill).toDouble().takeIf { it > 0 }
    }
    AlertDialog(
        onDismissRequest = dismiss,
        title = { Text(stringResource(if (entry == null) R.string.ajouter_au_stock else R.string.corriger_la_quantite)) },
        text = {
            Column(Modifier.heightIn(max = 520.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                val p = product
                if (p == null) {
                    OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth().testTag("stockProductField"), placeholder = { Text(stringResource(R.string.riz_lentilles_huile)) }, singleLine = true)
                    suggestions.forEach { candidate ->
                        Text(app.shreddish.ui.FoodNames.label(candidate.label), Modifier.fillMaxWidth().clickable { productKey = candidate.id; frozen = false; packSize = sizes(candidate, false).last() }.padding(horizontal = 12.dp, vertical = 10.dp).testTag("stockProduct-${candidate.id}"), color = Theme.palette.ink)
                    }
                } else {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(app.shreddish.ui.FoodNames.label(p.label), Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
                        if (entry == null) TextButton(onClick = { productKey = null; query = "" }) { Text(stringResource(R.string.changer)) }
                    }
                    if (ManualStock.canFreeze(p)) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Choice(stringResource(R.string.frais), !frozen) { setFrozen(false, p) }
                        // Viande à la coupe : congelée à la maison, pas achetée surgelée (FR-2726).
                        Choice(stringResource(if (p.weighed) R.string.congele else R.string.surgele), frozen, Modifier.testTag("stockFrozen")) { setFrozen(true, p) }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Choice(stringResource(R.string.estimee), estimated) { estimated = true }
                        Choice(stringResource(R.string.exacte), !estimated) { estimated = false }
                    }
                    if (estimated) {
                        val pieceG = pieceWeight(p)
                        if (pieceG != null) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                TextButton(onClick = { if (pieces > 1) pieces-- }) { Text("−") }
                                Text(if (pieces == 1) stringResource(R.string.t_1_piece) else pluralStringResource(R.plurals.pieces_9703, pieces, pieces), color = Theme.palette.ink)
                                TextButton(onClick = { if (pieces < 60) pieces++ }) { Text("+") }
                            }
                            if (p.unit != MeasureUnit.PIECE) Text(stringResource(R.string.environ, quantityText(pieces * pieceG, p.unit)), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                        } else {
                            Text(stringResource(R.string.paquet), style = MaterialTheme.typography.labelMedium, color = Theme.palette.muted)
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { sizes(p, frozen).forEach { size -> Choice(quantityText(size, p.unit), packSize == size) { packSize = size } } }
                            Text(stringResource(R.string.rempli), style = MaterialTheme.typography.labelMedium, color = Theme.palette.muted)
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { FILLS.forEach { f -> Choice(fillLabel(f), fill == f) { fill = f } } }
                        }
                    } else {
                        OutlinedTextField(
                            exact, { exact = it }, Modifier.fillMaxWidth().testTag("stockExactQuantity"), singleLine = true,
                            suffix = { Text(if (p.unit == MeasureUnit.PIECE) stringResource(R.string.pieces_02e0) else p.unit.raw) },
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                        )
                    }
                    Text(stringResource(R.string.emballage_entame_difficile_a_peser_une_estimation), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                }
            }
        },
        confirmButton = {
            val p = product
            val q = p?.let { quantity(it) }
            TextButton(onClick = { if (p != null && q != null) { save(p.id, q, estimated || (manual?.estimated == true && exact == prefilled), frozen && ManualStock.canFreeze(p)); dismiss() } }, enabled = q != null, modifier = Modifier.testTag("saveStock")) {
                Text(stringResource(R.string.enregistrer))
            }
        },
        dismissButton = { TextButton(onClick = dismiss) { Text(stringResource(R.string.annuler)) } },
    )
}

@Composable
private fun Choice(label: String, selected: Boolean, modifier: Modifier = Modifier, select: () -> Unit) {
    Text(
        label,
        // Pastille non choisie sur la piste grise des contrôles : distincte du fond du dialogue.
        modifier.heightIn(min = 36.dp).background(if (selected) Theme.palette.accent else app.shreddish.ui.controlTrack(), RoundedCornerShape(50)).clickable(onClick = select)
            .padding(horizontal = 14.dp, vertical = 8.dp),
        color = if (selected) Theme.palette.onAccent else Theme.palette.ink, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.bodyMedium,
    )
}

/** Pièce entière : produit à la pièce ou vendu en vrac (FR-2724). */
private fun pieceWeight(p: PurchaseProduct): Double? = if (p.unit == MeasureUnit.PIECE) p.pieceG ?: 1.0 else p.loose?.pieceG

/** Formats du catalogue, sinon formats courants. */
private fun sizes(p: PurchaseProduct, frozen: Boolean) = if (frozen && !p.weighed) ShoppingListBuilder.FROZEN_PACKS else p.packs.ifEmpty { listOf(250.0, 500.0, 1000.0) }
