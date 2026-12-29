package app.shreddish.ui.shopping

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.FoodArt
import app.shreddish.core.IngredientDTO
import app.shreddish.core.ManualStock
import app.shreddish.core.ManualStockItem
import app.shreddish.core.MeasureUnit
import app.shreddish.core.PriceCatalog
import app.shreddish.core.PurchaseProduct
import app.shreddish.core.ShoppingListBuilder
import app.shreddish.core.StockEntry
import app.shreddish.core.TextNormalizer
import app.shreddish.ui.FitText
import app.shreddish.ui.FoodNames
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.market.*
import app.shreddish.ui.meal.aisleLabel
import app.shreddish.ui.meal.quantityText
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.LocalDate
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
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
 * « Ton stock » (spec 027, FR-2725, `StockView` iOS), produits posés sur des étagères : ajouter ce qu'on a déjà, corriger une quantité,
 * déclarer un produit épuisé.
 */
@Composable
fun StockScreen(actions: StockActions, back: () -> Unit) {
    val revision by app.shreddish.data.ManualStockStore.revision.collectAsState()
    val state by produceState<StockState?>(null, revision) { value = actions.load() }
    var editing by rememberSaveable(stateSaver = entrySaver) { mutableStateOf<StockEntry?>(null) }
    var adding by rememberSaveable { mutableStateOf(false) }
    val s = state
    val entries = s?.entries.orEmpty()
    SubPage(
        stringResource(R.string.ton_stock), back, subtitle = if (entries.isEmpty()) null else pluralStringResource(R.plurals.articles_deja_chez_toi, entries.size, entries.size), spacing = 26.dp,
        actions = {
            if (entries.isNotEmpty()) {
                val value = Format.cost(entries.sumOf { entry -> productId(entry)?.let { PriceCatalog.shared.product(it)?.cost(purchased(entry)) } ?: 0.0 })
                val label = stringResource(R.string.valeur_du_stock, value)
                Text(value, Modifier.semantics { contentDescription = label }.testTag("stockValue"), style = Type.display(20), color = Theme.palette.ink)
            }
        },
    ) {
        if (s == null) return@SubPage
        if (entries.isEmpty()) {
            Column(Modifier.padding(top = 44.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Row(Modifier.graphicsLayer { alpha = 0.28f }.offset(y = 8.dp)) { for (art in listOf("riz", "bocal", "huile")) Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { FoodImage(art, 82.dp) } }
                Plank()
                Text(stringResource(R.string.etagere_vide), Modifier.padding(top = 46.dp).semantics { heading() }, style = Type.display(32), color = Theme.palette.ink)
                Text(stringResource(R.string.ajoute_ce_que_tu_as_deja_ou), Modifier.padding(start = 12.dp, end = 12.dp, top = 8.dp, bottom = 24.dp), style = Type.body(), color = Theme.palette.muted, textAlign = TextAlign.Center)
                MarketButton(stringResource(R.string.ajouter_au_stock), Modifier.testTag("addStock"), icon = "plus") { adding = true }
            }
        } else {
            Text(stringResource(R.string.deduit_de_la_liste_de_courses_et_ce89), style = Type.sub(), color = Theme.palette.muted)
            MarketButton(stringResource(R.string.ajouter_au_stock), Modifier.testTag("addStock"), icon = "plus") { adding = true }
            entries.groupBy { it.ingredient.aisle }.toSortedMap(compareBy { it.sortIndex }).forEach { (aisle, group) ->
                Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                    SectionHead(aisleLabel(aisle), note = "${group.size}")
                    StockShelves(remember(group) { group.sortedWith(compareBy(java.text.Collator.getInstance()) { it.ingredient.name }) }, s) { editing = it }
                }
            }
        }
        if (s.tooShort.isNotEmpty()) SoftCard(Theme.palette.action, spacing = 6.dp) {
            val ink = Theme.palette.action.ink
            Text(stringResource(R.string.ne_tient_pas_jusqu_a_la_fin), Modifier.semantics { heading() }, style = Type.display(21, FontWeight.Bold), color = Theme.palette.ink)
            Text(stringResource(R.string.pas_deduit_des_courses_a_manger_avant), Modifier.padding(bottom = 4.dp), style = Type.sub(), color = ink)
            for (entry in s.tooShort) Row(Modifier.heightIn(min = 54.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                val name = shelfName(entry)
                FoodImage(remember(entry) { FoodArt.art(entry.ingredient.name) }, 40.dp)
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(1.dp)) {
                    Text("$name, ${shownQuantity(entry, s)}", style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
                    NoteText(untilText(entry, s.today), color = ink)
                }
                RoundButton(stringResource(R.string.supprimer_d144, name), "trash", Modifier.offset(x = 10.dp).testTag("removeStock"), RoundKind.CLEAR, tint = ink) { actions.remove(entry) }
            }
        }
    }
    if (adding) StockEditSheet(null, null, { adding = false }, {}) { id, quantity, estimated, frozen -> actions.save(id, quantity, estimated, frozen, null) }
    editing?.let { entry ->
        // Quantité saisie = quantité montrée : la part déjà prise par les repas mangés, retirée à l'affichage, est rajoutée
        // pour ne pas la retirer deux fois (FR-2728).
        StockEditSheet(entry, state?.manual?.get(entry.manualId ?: ""), { editing = null }, { actions.remove(entry) }) { id, quantity, estimated, frozen ->
            actions.save(id, quantity + purchasedEaten(entry), estimated, frozen, entry)
        }
    }
}

/** Identifiant du produit d'un article du stock. */
private fun productId(entry: StockEntry) = ShoppingListBuilder.lineKey(entry.ingredient)?.let { ShoppingListBuilder.productOfKey(it).first }

/** Version surgelée d'un produit frais, ou viande à la coupe congelée (même ligne que le frais, FR-2726). */
private fun isFrozen(entry: StockEntry, state: StockState) = entry.manualId?.let { state.manual[it] }?.frozen ?: isFrozen(entry)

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

@Composable
private fun shelfName(entry: StockEntry) = FoodNames.label(ManualStock.shelfName(entry.ingredient.name, entry.ingredient.aisle))

/** « ~500 g » si la quantité est estimée. */
@Composable
private fun shownQuantity(entry: StockEntry, state: StockState) =
    (if (entry.manualId?.let { state.manual[it] }?.estimated == true) "~" else "") + quantityText(purchased(entry), entry.ingredient.measureUnit ?: MeasureUnit.G)

/** Jours restants avant la fin de conservation. */
private fun daysLeft(entry: StockEntry, today: LocalDate) = entry.lastDay - today.toEpochDay()

@Composable
private fun untilText(entry: StockEntry, today: LocalDate) =
    if (daysLeft(entry, today) > 60) stringResource(R.string.se_garde_encore_longtemps) else stringResource(R.string.bon_jusqu_au, Format.shortDate(LocalDate.ofEpochDay(entry.lastDay.toLong())))

/** Planche d'étagère. */
@Composable
private fun Plank(modifier: Modifier = Modifier) {
    val dark = Theme.palette.paper.luminance() < 0.5f
    val top = Color(if (dark) 0xFF8A6233 else 0xFFB98444)
    val edge = Color(if (dark) 0xFF6B4B26 else 0xFF9A6A33)
    Box(modifier.fillMaxWidth().height(19.dp).cardBackground(5.dp, top).clip(RoundedCornerShape(5.dp)), contentAlignment = Alignment.BottomStart) {
        Box(Modifier.fillMaxWidth().height(6.dp).background(edge))
    }
}

private val JarSide = 78.dp

/** Étagères de cuisine : trois produits par planche, quantité et conservation dessous ; toucher pour corriger (`StockShelves`). */
@Composable
private fun StockShelves(entries: List<StockEntry>, state: StockState, edit: (StockEntry) -> Unit) = BoxWithConstraints(Modifier.fillMaxWidth()) {
    val perShelf = if (LocalDensity.current.fontScale >= 1.5f) 2 else maxOf(3, (maxWidth / 130.dp).toInt())
    Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
        for (shelf in entries.chunked(perShelf)) Box {
            Plank(Modifier.padding(top = JarSide - 7.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (entry in shelf) StockJar(entry, state, Modifier.weight(1f)) { edit(entry) }
                repeat(perShelf - shelf.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** Produit sur l'étagère. */
@Composable
private fun StockJar(entry: StockEntry, state: StockState, modifier: Modifier, edit: () -> Unit) {
    val p = Theme.palette
    val left = daysLeft(entry, state.today)
    val name = shelfName(entry)
    val quantity = shownQuantity(entry, state)
    val until = untilText(entry, state.today)
    val hint = stringResource(R.string.corriger_la_quantite)
    Column(
        modifier.tap(onClick = edit).clearAndSetSemantics { contentDescription = "$name, $quantity"; stateDescription = until; onClick(hint) { edit(); true }; this[androidx.compose.ui.semantics.SemanticsProperties.TestTag] = "stockRow" },
        Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally,
    ) {
        Box(Modifier.padding(bottom = 24.dp)) {
            FoodImage(remember(entry) { FoodArt.art(entry.ingredient.name) }, JarSide)
            val badge = Modifier.align(Alignment.TopEnd).offset(12.dp, (-4).dp)
            if (isFrozen(entry, state)) Box(badge.size(26.dp).background(p.fat.soft, CircleShape), contentAlignment = Alignment.Center) { CapFont(1f) { Ico("snow", 15.dp, tint = p.fat.ink) } }
            else if (left in 0..4) CapFont(1.3f) {
                Text(stringResource(R.string.j, left.toInt()), badge.background(p.action.soft, RoundedCornerShape(50)).padding(horizontal = 8.dp, vertical = 3.dp), style = Type.caption(FontWeight.Bold), color = p.action.ink)
            }
        }
        Text(name, style = Type.sub(FontWeight.SemiBold), color = p.ink, textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis)
        FitText(quantity, Type.display(18), color = p.ink, textAlign = TextAlign.Center)
        NoteText(if (left > 60) stringResource(R.string.des_mois) else Format.shortDate(LocalDate.ofEpochDay(entry.lastDay.toLong())), color = if (left < 0) p.tomatoInk else p.muted, align = TextAlign.Center)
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

/**
 * Ajout ou correction (`StockEditSheet` iOS) : produit du catalogue (recherche), puis quantité : bocal à remplir au doigt, pièces
 * comptées ou poids exact.
 */
@Composable
private fun StockEditSheet(entry: StockEntry?, manual: ManualStockItem?, dismiss: () -> Unit, remove: () -> Unit, save: (String, Double, Boolean, Boolean) -> Unit) {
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
    var fill by rememberSaveable { mutableStateOf(0.5) }
    // Surgelé : formats des sachets surgelés ; frais : ceux du catalogue.
    fun setFrozen(on: Boolean, p: PurchaseProduct) {
        frozen = on
        if (packSize !in sizes(p, on)) packSize = sizes(p, on).last()
    }
    fun quantity(p: PurchaseProduct): Double? {
        if (!estimated) return Format.parseInput(exact)?.takeIf { it > 0 }
        pieceWeight(p)?.let { return if (p.unit == MeasureUnit.PIECE) pieces.toDouble() else pieces * it }
        return Math.round(packSize * fill).toDouble().takeIf { it > 0 }
    }
    MarketSheet(dismiss, tall = product == null) {
        val close = LocalSheetClose.current ?: dismiss
        if (product == null) SearchPage(query, { query = it }) { productKey = it.id; frozen = false; estimated = true; fill = 0.5; packSize = sizes(it, false).last() }
        else SheetPage(
            FoodNames.label(product.label), subtitle = entry?.let { if (manual == null) stringResource(R.string.reste_de_tes_courses) else stringResource(R.string.ajoute_a_la_main) }, closeLabel = stringResource(R.string.annuler),
            footer = {
                val q = quantity(product)
                MarketButton(stringResource(R.string.enregistrer), Modifier.testTag("saveStock"), enabled = q != null) {
                    if (q != null) { save(product.id, q, estimated || (manual?.estimated == true && exact == prefilled), frozen && ManualStock.canFreeze(product)); close() }
                }
                if (entry != null) MarketButton(stringResource(R.string.je_n_en_ai_plus), Modifier.testTag("removeStock"), kind = ButtonKind.Danger) { remove(); close() }
            },
        ) {
            // Viande à la coupe : congelée à la maison, pas achetée surgelée (FR-2726).
            if (ManualStock.canFreeze(product)) SegmentBar(listOf(Segment(false, stringResource(R.string.frais)), Segment(true, if (product.weighed) stringResource(R.string.congele) else stringResource(R.string.surgele), "stockFrozen")), frozen) { setFrozen(it, product) }
            SegmentBar(listOf(Segment(true, stringResource(R.string.estimee)), Segment(false, stringResource(R.string.exacte), "stockExact")), estimated) { estimated = it }
            val pieceG = pieceWeight(product)
            if (!estimated) ExactField(product, exact) { exact = it }
            else if (pieceG != null) PiecesCard(product, pieces, pieceG) { pieces = it }
            else {
                FillJar(fill, product.unit == MeasureUnit.ML, "~" + quantityText(Math.round(packSize * fill).toDouble(), product.unit)) { fill = it }
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(R.string.paquet), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.ink)
                    Wrap { for (size in sizes(product, frozen)) Chip(quantityText(size, product.unit), packSize == size, inset = true) { packSize = size } }
                }
                NoteText(stringResource(R.string.emballage_entame_difficile_a_peser_une_estimation))
            }
            if (entry == null) Box(Modifier.fillMaxWidth().tap { productKey = null; query = "" }.heightIn(min = 44.dp).testTag("changeStockProduct"), contentAlignment = Alignment.Center) {
                Text(stringResource(R.string.changer_de_produit), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.muted)
            }
        }
    }
}

@Composable
private fun SearchPage(query: String, change: (String) -> Unit, choose: (PurchaseProduct) -> Unit) {
    val context = LocalContext.current
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { delay(350); runCatching { focus.requestFocus() } }
    val typed = TextNormalizer.basic(query)
    val found = remember(typed) {
        if (typed.isEmpty()) emptyList() else PriceCatalog.shared.productsById.values
            // Nom français ou nom affiché (traduit) : la recherche marche dans la langue de l'app (iOS `StockView`).
            .map { it to TextNormalizer.basic(FoodNames.label(context, it.label)) }
            .filter { it.second.contains(typed) || TextNormalizer.basic(it.first.label).contains(typed) }
            .sortedWith(compareBy({ if (it.second.startsWith(typed)) 0 else 1 }, { it.second })).take(8).map { it.first }
    }
    SheetPage(stringResource(R.string.ajouter_au_stock), closeLabel = stringResource(R.string.annuler)) {
        FieldBox(query, change, Modifier.focusRequester(focus).testTag("stockProductField"), placeholder = stringResource(R.string.riz_lentilles_huile), icon = "search", spoken = stringResource(R.string.produit_en_stock))
        if (found.isNotEmpty()) RowCard {
            for (candidate in found) MarketRow(
                FoodNames.label(candidate.label), Modifier.tap(pressed = 0.98f) { choose(candidate) }.testTag("stockProduct-${candidate.id}"), aisleLabel(candidate.aisle),
                leading = { FoodImage(remember(candidate) { FoodArt.art(candidate.label) }, 40.dp) },
            ) { Ico("plus", 20.dp, tint = Theme.palette.muted) }
        } else if (query.length > 1) NoteText(stringResource(R.string.aucun_produit_a_ce_nom), Modifier.fillMaxWidth(), align = TextAlign.Center)
    }
}

@Composable
private fun ExactField(product: PurchaseProduct, value: String, change: (String) -> Unit) = Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
    val focus = remember { FocusRequester() }
    FoodImage(remember(product) { FoodArt.art(product.label) }, 110.dp, Modifier.sway())
    CapFont(1.3f) {
        Row(Modifier.fillMaxWidth().tap(pressed = 1f) { focus.requestFocus() }, Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally)) {
            val style = Type.display(56)
            PlainField(
                value, change, "0", Modifier.alignByBaseline().width(numberWidth(value.ifEmpty { "0" }, style)).focusRequester(focus).testTag("stockExactQuantity"), style.copy(color = Theme.palette.ink), number = true, label = stringResource(R.string.quantite),
            )
            Text(if (product.unit == MeasureUnit.PIECE) stringResource(R.string.pieces_02e0) else product.unit.raw, Modifier.alignByBaseline(), style = Type.display(24, FontWeight.Bold), color = Theme.palette.muted)
        }
    }
    NoteText(stringResource(R.string.emballage_entame_difficile_a_peser_une_estimation), align = TextAlign.Center)
}

@Composable
private fun PiecesCard(product: PurchaseProduct, pieces: Int, pieceG: Double, change: (Int) -> Unit) = SoftCard(Theme.palette.fat, spacing = 18.dp) {
    val art = remember(product) { FoodArt.art(product.label) }
    val view = rememberHapticView()
    val unit = stringResource(R.string.pieces_ea07)
    fun step(delta: Int) { val next = (pieces + delta).coerceIn(1, 60); if (next != pieces) { Haptics.tick(view); change(next) } }
    Row(Modifier.fillMaxWidth().height(96.dp), Arrangement.spacedBy(if (pieces > 3) (-22).dp else 4.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        repeat(minOf(pieces, 6)) { index ->
            val pop = remember { Animatable(if (index == 0) 1f else 0.4f) }
            LaunchedEffect(Unit) { pop.animateTo(1f, spring(dampingRatio = 0.55f, stiffness = 420f)) }
            FoodImage(art, if (pieces > 2) 72.dp else 96.dp, Modifier.graphicsLayer { scaleX = pop.value; scaleY = pop.value })
        }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        RoundButton(stringResource(R.string.moins), "minus", Modifier.testTag("stockPiecesMinus"), side = 58.dp, enabled = pieces > 1) { step(-1) }
        Column(
            Modifier.weight(1f).semantics(mergeDescendants = true) {
                contentDescription = unit
                progressBarRangeInfo = ProgressBarRangeInfo(pieces.toFloat(), 1f..60f, 58)
                setProgress { change(it.roundToInt().coerceIn(1, 60)); true }
            }, Arrangement.spacedBy(2.dp), Alignment.CenterHorizontally,
        ) {
            FitText(if (pieces == 1) stringResource(R.string.t_1_piece) else pluralStringResource(R.plurals.pieces_9703, pieces, pieces), Type.display(34), color = Theme.palette.ink, minScale = 0.6f, textAlign = TextAlign.Center)
            if (product.unit != MeasureUnit.PIECE) Text(stringResource(R.string.environ, quantityText(pieces * pieceG, product.unit)), style = Type.sub(), color = Theme.palette.fat.ink)
        }
        RoundButton(stringResource(R.string.plus), "plus", Modifier.testTag("stockPiecesPlus"), side = 58.dp, enabled = pieces < 60) { step(1) }
    }
}

/** Bocal à remplir : le niveau suit le doigt, cinq crans (`FillJar` iOS). */
@Composable
private fun FillJar(fill: Double, liquid: Boolean, quantity: String, change: (Double) -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    val label = stringResource(R.string.remplissage_du_paquet)
    val value = fillLabel(fill)
    val now by rememberUpdatedState(fill)
    val act by rememberUpdatedState(change)
    val level by animateFloatAsState(fill.toFloat(), if (reduceMotion()) snap() else spring(dampingRatio = 0.6f, stiffness = 260f), label = "level")
    fun set(target: Double) { if (target != now) { Haptics.tick(view); act(target) } }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(22.dp)) {
        Canvas(
            Modifier.size(152.dp, 236.dp).pointerInput(Unit) {
                awaitEachGesture {
                    fun move(y: Float) = set(FILLS.minBy { abs(it - (1 - (y - 34.dp.toPx()) / (size.height - 40.dp.toPx()))) })
                    val down = awaitFirstDown()
                    down.consume(); move(down.position.y)
                    drag(down.id) { it.consume(); move(it.position.y) }
                }
            }.clearAndSetSemantics {
                contentDescription = label; stateDescription = value; this[androidx.compose.ui.semantics.SemanticsProperties.TestTag] = "stockJar"
                val index = FILLS.indexOf(fill)
                progressBarRangeInfo = ProgressBarRangeInfo((FILLS.size - 1 - index).toFloat(), 0f..(FILLS.size - 1).toFloat(), FILLS.size - 2)
                setProgress { change(FILLS[(FILLS.size - 1 - it.roundToInt()).coerceIn(FILLS.indices)]); true }
            },
        ) {
            val lid = Size(118.dp.toPx(), 28.dp.toPx())
            val top = 24.dp.toPx()
            val glass = Path().apply { addRoundRect(RoundRect(0f, top, size.width, size.height, CornerRadius(28.dp.toPx()))) }
            drawPath(glass, p.card)
            clipPath(glass) {
                // Grains ou liquide, surface ondulée.
                val height = size.height - top
                val y0 = top + height * (1 - level * 0.88f) + 6.dp.toPx()
                val step = size.width / 4
                val surface = Path().apply {
                    moveTo(0f, y0)
                    for (i in 0 until 4) quadraticTo(step * (i + 0.5f), y0 + (if (i % 2 == 0) -14 else 14).dp.toPx(), step * (i + 1), y0)
                    lineTo(size.width, size.height); lineTo(0f, size.height); close()
                }
                drawPath(surface, Color(if (liquid) 0xFFEFC03C else 0xFFE7C989))
                if (!liquid) for (i in 0 until 34) {
                    val x = ((i * 103 + (i / 6) * 17) % 128 + 12).dp.toPx()
                    val y = ((i * 37 + (i / 5) * 9) % 192 + 16).dp.toPx() + y0
                    if (y < size.height - 8.dp.toPx()) rotate((i * 47 % 180).toFloat(), Offset(x, y)) {
                        drawRoundRect(Color.White.copy(alpha = 0.75f), Offset(x - 5.dp.toPx(), y - 2.dp.toPx()), Size(10.dp.toPx(), 4.dp.toPx()), CornerRadius(2.dp.toPx()))
                    }
                }
            }
            val edge = 5.dp.toPx()
            drawRoundRect(p.well, Offset(edge / 2, top + edge / 2), Size(size.width - edge, size.height - top - edge), CornerRadius(26.dp.toPx()), style = Stroke(edge))
            drawRoundRect(Color.White.copy(alpha = 0.55f), Offset(16.dp.toPx(), top + 24.dp.toPx()), Size(7.dp.toPx(), 70.dp.toPx()), CornerRadius(4.dp.toPx()))
            drawRoundRect(p.accent, Offset((size.width - lid.width) / 2, 0f), lid, CornerRadius(9.dp.toPx()))
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
            FitText(quantity, Type.display(32), color = p.ink, minScale = 0.5f)
            Text(value, style = Type.body(FontWeight.SemiBold), color = p.ink)
            NoteText(stringResource(R.string.glisse_dans_le_bocal_pour_regler_le), Modifier.padding(top = 4.dp))
        }
    }
}

/** Pièce entière : produit à la pièce ou vendu en vrac (FR-2724). */
private fun pieceWeight(p: PurchaseProduct): Double? = if (p.unit == MeasureUnit.PIECE) p.pieceG ?: 1.0 else p.loose?.pieceG

/** Formats du catalogue, sinon formats courants. */
private fun sizes(p: PurchaseProduct, frozen: Boolean) = if (frozen && !p.weighed) ShoppingListBuilder.FROZEN_PACKS else p.packs.ifEmpty { listOf(250.0, 500.0, 1000.0) }
