package app.shreddish.ui.shopping

import android.content.Intent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Aisle
import app.shreddish.core.FoodArt
import app.shreddish.core.MealStatus
import app.shreddish.core.MeasureUnit
import app.shreddish.core.Packing
import app.shreddish.core.PlanHacks
import app.shreddish.core.PriceCatalog
import app.shreddish.core.PriceLevel
import app.shreddish.core.ShoppingListBuilder
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanHackStore
import app.shreddish.data.PlanWithDays
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.ReceiptEntity
import app.shreddish.data.ShoppingItemEntity
import app.shreddish.data.ShoppingStore
import app.shreddish.data.ShoppingValidationEntity
import app.shreddish.data.SmartBuyChoiceEntity
import app.shreddish.ui.rememberTabScrollState
import app.shreddish.ui.FoodNames
import app.shreddish.ui.Format
import app.shreddish.ui.Text
import app.shreddish.ui.market.*
import app.shreddish.ui.meal.aisleLabel
import app.shreddish.ui.meal.quantityText
import app.shreddish.ui.meals.WeekNavigator
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch

/** Actions de l'onglet Courses. */
class ShoppingActions(
    val toggle: (ShoppingItemEntity, PlanWithDays) -> Unit,
    val uncheckAll: (PlanWithDays) -> Unit,
    val validate: (String) -> Unit,
    val reopen: (String) -> Unit,
    /** Réponse à la carte d'un achat malin : planning, produit d'origine, oui ou non (FR-2718). */
    val decide: (String, String, Boolean) -> Unit,
    val ban: suspend (String) -> List<MealEntity>,
    val replaceAll: (List<Long>) -> Unit,
    val recordReceipt: (String, Double) -> Unit,
    val comparedLevel: suspend (String) -> PriceLevel,
    /** « Gérer mon stock » pour le planning affiché (null : aucun), FR-2725. */
    val openStock: (String?) -> Unit = {},
    /** « Réduire le coût » d'un planning au-dessus du plafond. */
    val reduceCost: (String) -> Unit = {},
    /** Repas à venir qui contiennent cet aliment. */
    val upcoming: suspend (String) -> Int = { 0 },
)

/** Données des courses lues en base. */
class ShoppingData(
    val items: List<ShoppingItemEntity>, val validations: List<ShoppingValidationEntity>, val receipts: List<ReceiptEntity>,
    val choices: List<SmartBuyChoiceEntity>, val preferences: PreferencesEntity?, val level: PriceLevel,
    /** Personnes du foyer en portions (coût par repas de la carte ticket). */
    val portions: Double = 1.0,
)

/**
 * Liste de courses agrégée par rayon (US5, FR-015), en étals de marché (spec 035, `ShoppingListView` iOS) : ticket estimé en tête, un
 * étal par rayon, articles qui sautent dans le panier posé en bas.
 */
@Composable
fun ShoppingScreen(plans: List<PlanWithDays>, today: LocalDate, data: ShoppingData, store: ShoppingStore, busy: Boolean, actions: ShoppingActions) {
    val active = remember(plans) { plans.sortedBy { it.plan.startDayKey } }
    var selectedId by rememberSaveable { mutableStateOf<String?>(null) }
    // Par défaut la semaine la plus lointaine : on fait les courses pour la semaine à venir (spec 006).
    val plan = active.firstOrNull { it.plan.id == selectedId } ?: active.lastOrNull()
    val items = remember(data.items, plan?.plan?.id) { data.items.filter { it.planId == plan?.plan?.id } }
    var banned by remember { mutableStateOf<Pair<String, List<MealEntity>>?>(null) }
    var shown by remember { mutableStateOf<ShoppingItemEntity?>(null) }
    var reopening by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    // Panier posé au-dessus de la barre du bas. Grande fenêtre : sur la page.
    val dock = LocalDock.current
    val flight = dock?.flight ?: remember { BasketFlight() }
    val reduce = reduceMotion()
    // Astuces du planning affiché (FR-2718), relues à chaque réponse.
    val revision by PlanHackStore.revision.collectAsState()
    val hacks = remember(plan?.plan?.id, revision) { plan?.let { PlanHackStore.uses(it.plan.id) } ?: emptyMap() }
    val accepted = remember(hacks) { PlanHacks.accepted(hacks) }
    val validation = plan?.let { p -> data.validations.firstOrNull { it.planId == p.plan.id } }
    // Lignes à acheter : « Déjà chez toi » (quantité 0) n'a pas à être coché pour valider.
    val toBuy = remember(items) { items.filter { it.totalQuantity > 0 } }
    val listed = plan != null && items.isNotEmpty()
    val wide = listed && isWide()
    val scroll = rememberTabScrollState()
    val built by rememberBuilt(scroll, Aisle.entries.size)
    Box(Modifier.fillMaxSize()) {
        RootPage(
            Theme.palette.action, spacing = 16.dp, width = if (wide) 1080.dp else ReadableWidth, stall = true, scroll = scroll,
            accessory = if (plan == null || !listed) null else {
                {
                    val day = validation?.let { Format.weekdayLong(Instant.ofEpochMilli(it.validatedAtMillis).atZone(ZoneId.systemDefault()).toLocalDate()) }
                    BasketBar(store.remaining(items), toBuy.count { it.isChecked }, toBuy.size, day, flight, { actions.validate(plan.plan.id) }) { reopening = true }
                }
            },
            header = {
                val subtitle = plan?.takeIf { listed }?.let {
                    // Nombre et « articles » insécables : jamais « 7 / articles » sur deux lignes.
                    Format.shortRange(it.plan.startDay, it.endDay) + " · " + pluralStringResource(R.plurals.articles, items.size, items.size).replace(' ', '\u00A0')
                }
                RootTitle(stringResource(R.string.courses), subtitle = subtitle) {
                    if (plan != null && toBuy.any { !it.isChecked }) ShareButton(plan, items, accepted)
                }
            },
        ) {
            if (plan == null || !listed) {
                plan?.let { p -> LaunchedEffect(p.plan.id) { store.rebuildIfStale(p) } }
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                    FoodImage("panier", 180.dp, Modifier.padding(top = 34.dp).bob())
                    Text(stringResource(R.string.liste_vide), Modifier.padding(top = 24.dp).semantics { heading() }, style = Type.display(32), color = Theme.palette.ink)
                    Text(stringResource(R.string.la_liste_se_remplit_a_partir_de), Modifier.padding(top = 8.dp, bottom = 26.dp).padding(horizontal = 24.dp), style = Type.body(), color = Theme.palette.muted, textAlign = TextAlign.Center)
                    // Stock tenu à la main (FR-2725), même sans liste : ajouter ce qu'on a déjà avant de planifier.
                    StockButton(0) { actions.openStock(plan?.plan?.id) }
                }
                return@RootPage
            }
            // Repas cochés ou décochés ailleurs (journal) : liste recalculée à l'affichage (spec 019).
            val logged = plan.days.flatMap { it.meals }.count { it.status != MealStatus.PLANNED }
            LaunchedEffect(plan.plan.id, logged, plan.days.flatMap { it.meals }.map { it.ingredientsJson }.hashCode()) { store.rebuildIfStale(plan) }
            // Coût de la semaine face au budget : tous les repas, mangés compris (spec 019).
            val start = remember(plan.plan.id) { ShoppingListBuilder.summary(items.map { it.line }, accepted = accepted) }
            val summary by produceState(start, plan, data.items, data.level, revision) { value = store.fullSummary(plan) }
            // Stock montré : repas mangés retirés (FR-2728), relu quand un repas change.
            val carried by produceState(emptyList<app.shreddish.core.StockEntry>(), plan, data.items) { value = store.shownStock(store.stockEntries(plan.plan), plan) }
            // Jours du planning pour l'astuce du pain (spec 033, FR-3308).
            val planDays = remember(plan) { plan.days.map { it.dto } }
            // Restes de riz prévus par ligne de riz (spec 033, FR-3312), quantités du foyer.
            val riceText = app.shreddish.ui.meal.rememberRiceLeftoverText(plan)
            val rice = items.filter { it.totalQuantity > 0 && app.shreddish.core.RigidStarch.isRiceLine(it.key) }
                .associate { it.key to app.shreddish.ui.meal.riceShoppingLines(riceText, it.key, accepted, data.portions) }

            val top: @Composable () -> Unit = {
                if (active.size > 1) MarketCard(padding = 4.dp, corner = 30.dp) { WeekNavigator(active, plan, today, Theme.palette.neutral, null) { selectedId = it.plan.id } }
                val over = data.preferences?.let { BudgetState(summary.checkoutEur, it, plan.days.size, data.portions, summary.keptEur).over } == true
                BudgetCard(
                    summary, data.preferences, plan.days.size, data.portions, validation != null, busy,
                    reduce = if (validation == null && over && !plan.endDay.isBefore(today)) ({ actions.reduceCost(plan.plan.id) }) else null,
                )
                if (validation == null && logged > 0) Row(Modifier.padding(horizontal = 6.dp).semantics(mergeDescendants = true) {}.testTag("loggedMealsRemoved"), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                    Ico("check", 20.dp, tint = Theme.palette.success)
                    Text(if (logged == 1) stringResource(R.string.t_1_repas_deja_mange_ou_saute_retire) else pluralStringResource(R.plurals.repas_deja_manges_ou_sautes_retires_de, logged, logged), Modifier.weight(1f), style = Type.sub(), color = Theme.palette.ink)
                }
                // Achats malins : produits avec un équivalent moins cher, sans réponse pour ce planning. Un à la fois, le suivant après la réponse.
                if (validation == null) toBuy.firstNotNullOfOrNull { item -> item.productId.takeIf { it !in hacks }?.let { PriceCatalog.shared.smartBuy(it) } }?.let { offer ->
                    key(offer.original.id) { SmartBuyOffer(offer, data.level) { actions.decide(plan.plan.id, offer.original.id, it) } }
                }
                EvenRow(spacing = 12.dp) {
                    StockTile(carried.size) { actions.openStock(plan.plan.id) }
                    ReceiptTile(plan, data, data.preferences?.let { budget(it, plan.days.size, data.portions) } ?: 0.0, items, actions)
                }
            }
            val stalls: @Composable () -> Unit = {
                val aisles = remember(items) { items.groupBy { it.aisle }.toSortedMap(compareBy { it.sortIndex }) }
                // Un rayon de plus par image à l'ouverture.
                for ((aisle, group) in aisles.entries.take(built)) key(aisle) {
                    AisleStall(aisle, group, hacks, planDays, rice, toggle = { item, frame ->
                        // Courses validées : liste figée, coches comprises (spec 019).
                        if (validation == null) {
                            if (!item.isChecked) flight.launch(FoodArt.art(item.name), frame, reduce)
                            actions.toggle(item, plan)
                        }
                    }) { shown = it }
                }
                if (built >= aisles.size && validation == null && items.any { it.isChecked }) Box(Modifier.fillMaxWidth().tap { actions.uncheckAll(plan) }.heightIn(min = 44.dp).testTag("uncheckAll"), contentAlignment = Alignment.Center) {
                    Text(stringResource(R.string.tout_decocher), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.muted)
                }
            }
            // Grande fenêtre : budget, stock et ticket à gauche, rayons à droite.
            if (wide) Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(16.dp)) { top() }
                Column(Modifier.weight(1f), Arrangement.spacedBy(16.dp)) { stalls() }
            } else { top(); stalls() }
        }
        if (dock == null) FlyingFoods(flight)
    }
    shown?.let { item ->
        ItemActionsSheet(item, hacks, validation != null, actions.upcoming, ban = { food -> scope.launch { banned = food to actions.ban(food) } }, revert = { plan?.let { p -> actions.decide(p.plan.id, it.original.id, false) } }) { shown = null }
    }
    // Rouvrir : la liste suit de nouveau les repas restants, lignes cochées gardées (FR-2727).
    if (reopening && plan != null) ConfirmSheet(
        Glyph.Food("panier"), stringResource(R.string.rouvrir_la_liste), stringResource(R.string.elle_suivra_de_nouveau_les_repas_restants), { reopening = false }, stringResource(R.string.rouvrir), tint = Theme.palette.budget, tag = "confirmReopenShopping",
    ) { actions.reopen(plan.plan.id) }
    banned?.takeIf { shown == null }?.let { (food, meals) ->
        ConfirmSheet(
            Glyph.Food(FoodArt.art(food)), stringResource(R.string.banni_4d22, food),
            if (meals.isNotEmpty()) pluralStringResource(R.plurals.plus_jamais_propose_dans_tes_plannings_repas, meals.size, meals.size) else stringResource(R.string.plus_jamais_propose_dans_tes_plannings),
            { banned = null }, if (meals.isEmpty()) stringResource(R.string.ok) else if (meals.size == 1) stringResource(R.string.remplacer_ce_repas) else stringResource(R.string.remplacer_les_repas, meals.size),
            cancel = if (meals.isEmpty()) null else stringResource(R.string.plus_tard),
        ) { if (meals.isNotEmpty() && !busy) actions.replaceAll(meals.map { it.id }) }
    }
}

/** « 2 × 400 g », « 1 × 1 kg + 1 × 500 g », en vrac « 2 pièces en vrac (~220 g) », ou la quantité au détail (`Format.packing`). */
@Composable
fun packingText(packing: Packing, quantity: Double, unit: MeasureUnit): String {
    packing.loosePieces?.let { pieces ->
        val weight = quantityText(packing.bought, unit)
        return if (pieces == 1) stringResource(R.string.t_1_piece_en_vrac, weight) else stringResource(R.string.pieces_en_vrac, pieces, weight)
    }
    if (packing.packs.isEmpty()) return quantityText(quantity, unit)
    return packing.packs.map { part ->
        stringResource(R.string.texte_10e5, part.count, if (unit == MeasureUnit.PIECE) Format.number(part.size) else quantityText(part.size, unit))
    }.joinToString(" + ")
}

/** Partage de la liste ; texte refait seulement quand la liste change. */
@Composable
private fun ShareButton(plan: PlanWithDays, items: List<ShoppingItemEntity>, accepted: Set<String>) {
    val context = LocalContext.current
    val text = exportText(plan, items, accepted)
    RoundButton(stringResource(R.string.partager_la_liste), "share", Modifier.testTag("shareShoppingList")) {
        context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
    }
}

/** Texte partagé : titre, puis un bloc par rayon (`ShoppingExport.text`). */
@Composable
private fun exportText(plan: PlanWithDays, items: List<ShoppingItemEntity>, accepted: Set<String>): String {
    val collator = remember { java.text.Collator.getInstance(java.util.Locale.getDefault()).apply { strength = java.text.Collator.SECONDARY } }
    val title = stringResource(R.string.courses_du_au, Format.shortDate(plan.plan.startDay), Format.shortDate(plan.endDay))
    val blocks = items.filter { !it.isChecked && it.totalQuantity > 0 }.groupBy { it.aisle }.toSortedMap(compareBy { it.sortIndex }).map { (aisle, group) ->
        // Ordre alphabétique de la langue (accents compris), comme `localizedStandardCompare` iOS.
        (listOf(aisleLabel(aisle)) + group.sortedWith(compareBy(collator) { it.name }).map { "• ${FoodNames.label(it.name)} — ${packingText(it.packing(accepted), it.totalQuantity, it.unit)}" }).joinToString("\n")
    }
    return (listOf(title) + blocks).joinToString("\n\n")
}

/** Accès au stock (FR-2722, FR-2725) : ce qu'on a déjà, déduit de la liste. */
@Composable
private fun StockButton(count: Int, open: () -> Unit) = MarketCard(Modifier.tap(pressed = 0.98f, onClick = open).testTag("manageStock"), 10.dp) {
    MarketRow(stringResource(R.string.ton_stock), detail = stockDetail(count), leading = { FoodImage("bocal", 46.dp) }) { RowChevron() }
}

@Composable
private fun StockTile(count: Int, open: () -> Unit) = ShoppingTile("bocal", stringResource(R.string.ton_stock), stockDetail(count), Modifier.tap(pressed = 0.97f, onClick = open).testTag("manageStock"))

@Composable
private fun stockDetail(count: Int) = when (count) {
    0 -> stringResource(R.string.ajoute_ce_que_tu_as_deja_il)
    1 -> stringResource(R.string.t_1_produit_deduit_de_la_liste)
    else -> pluralStringResource(R.plurals.produits_deduits_de_la_liste, count, count)
}

/** Petite carte des courses : dessin, titre, détail (`ShoppingTile` iOS). */
@Composable
internal fun ShoppingTile(art: String, title: String, detail: String, modifier: Modifier, detailColor: Color = Theme.palette.muted) =
    Column(modifier.cardBackground().padding(14.dp), Arrangement.spacedBy(2.dp)) {
        Row(Modifier.fillMaxWidth().padding(bottom = 4.dp), Arrangement.SpaceBetween) { FoodImage(art, 40.dp); RowChevron() }
        Text(title, style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
        NoteText(detail, color = detailColor)
    }
