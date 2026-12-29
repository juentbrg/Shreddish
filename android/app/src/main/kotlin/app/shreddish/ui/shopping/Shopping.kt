package app.shreddish.ui.shopping

import androidx.compose.ui.unit.sp
import app.shreddish.ui.Feedback
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.Haptics
import app.shreddish.ui.pressScaleClick
import android.content.Intent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.AcUnit
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.RadioButtonUnchecked
import androidx.compose.material.icons.outlined.Receipt
import androidx.compose.material.icons.outlined.Restaurant
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.IosShare
import androidx.compose.material.icons.outlined.ShoppingCart
import androidx.compose.material.icons.outlined.Inventory2
import androidx.compose.material.icons.outlined.Verified
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MealStatus
import app.shreddish.core.MeasureUnit
import app.shreddish.core.Packing
import app.shreddish.core.PriceCatalog
import app.shreddish.core.PriceLevel
import app.shreddish.core.ShoppingListBuilder
import app.shreddish.core.ShoppingSummary
import app.shreddish.core.SmartBuy
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.ReceiptEntity
import app.shreddish.data.ShoppingItemEntity
import app.shreddish.data.ShoppingStore
import app.shreddish.data.ShoppingValidationEntity
import app.shreddish.data.SmartBuyChoiceEntity
import app.shreddish.ui.Format
import app.shreddish.ui.FoodNames
import app.shreddish.ui.InlineField
import app.shreddish.ui.PillButton
import app.shreddish.ui.journal.Bar
import app.shreddish.ui.meal.aisleColor
import app.shreddish.ui.meal.aisleLabel
import app.shreddish.ui.meal.quantityText
import app.shreddish.ui.theme.Theme
import kotlinx.coroutines.launch
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.ui.focus.onFocusEvent
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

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
)

/** Données des courses lues en base. */
class ShoppingData(
    val items: List<ShoppingItemEntity>, val validations: List<ShoppingValidationEntity>, val receipts: List<ReceiptEntity>,
    val choices: List<SmartBuyChoiceEntity>, val preferences: PreferencesEntity?, val level: PriceLevel,
    /** Personnes du foyer en portions (coût par repas de la carte ticket). */
    val portions: Double = 1.0,
)

/** Liste de courses agrégée par rayon (portage de `ShoppingListView`, US5 FR-015). */
@Composable
fun ShoppingScreen(plans: List<PlanWithDays>, today: LocalDate, data: ShoppingData, store: ShoppingStore, busy: Boolean, actions: ShoppingActions) {
    val active = plans.sortedBy { it.plan.startDayKey }
    var selectedId by rememberSaveable { mutableStateOf<String?>(null) }
    val plan = active.firstOrNull { it.plan.id == selectedId } ?: active.lastOrNull()
    val items = plan?.let { p -> data.items.filter { it.planId == p.plan.id } } ?: emptyList()
    var banned by remember { mutableStateOf<Pair<String, List<MealEntity>>?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    // Astuces du planning affiché (FR-2718), relues à chaque réponse.
    val revision by app.shreddish.data.PlanHackStore.revision.collectAsState()
    val hacks = remember(plan?.plan?.id, revision) { plan?.let { app.shreddish.data.PlanHackStore.uses(it.plan.id) } ?: emptyMap() }
    val accepted = app.shreddish.core.PlanHacks.accepted(hacks)
    app.shreddish.ui.LargeTitleLayout(stringResource(R.string.courses), actions = {
        if (plan != null && items.any { !it.isChecked && it.totalQuantity > 0 }) {
            val text = exportText(plan, items, accepted)
            app.shreddish.ui.CircleButton(Icons.Outlined.IosShare, stringResource(R.string.partager_la_liste), Modifier.testTag("shareShoppingList")) {
                context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
            }
        }
    }) { scroll ->
        Column(scroll.fillMaxSize()) {
        if (plan == null || items.isEmpty()) {
            plan?.let { p -> LaunchedEffect(p.plan.id) { store.rebuildIfStale(p) } }
            Column(Modifier.fillMaxSize().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Icon(Icons.Outlined.ShoppingCart, null, tint = Theme.palette.accent, modifier = Modifier.size(44.dp))
                Text(stringResource(R.string.liste_vide), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
                Text(stringResource(R.string.la_liste_se_remplit_a_partir_de), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted, textAlign = TextAlign.Center)
                // Stock tenu à la main (FR-2725), même sans liste : ajouter ce qu'on a déjà avant de planifier.
                StockButton(0, Modifier.padding(top = 20.dp)) { actions.openStock(plan?.plan?.id) }
            }
            return@Column
        }
        // Repas cochés ou décochés ailleurs (journal) : liste recalculée à l'affichage (spec 019).
        val logged = plan.days.flatMap { it.meals }.count { it.status != MealStatus.PLANNED }
        LaunchedEffect(plan.plan.id, logged, plan.days.flatMap { it.meals }.map { it.ingredientsJson }.hashCode()) { store.rebuildIfStale(plan) }
        val summary by produceState(ShoppingListBuilder.summary(items.map { it.line }, accepted = accepted), plan, data.items, data.level, revision) { value = store.fullSummary(plan) }
        val validation = data.validations.firstOrNull { it.planId == plan.plan.id }
        // Jours du planning pour l'astuce du pain (spec 033, FR-3308).
        val planDays = remember(plan) { plan.days.map { it.dto } }
        // Restes de riz prévus par ligne de riz (spec 033, FR-3312), quantités du foyer.
        val riceText = app.shreddish.ui.meal.rememberRiceLeftoverText(plan)
        val riceLeftovers = items.filter { it.totalQuantity > 0 && app.shreddish.core.RigidStarch.isRiceLine(it.key) }
            .associate { it.key to app.shreddish.ui.meal.riceShoppingLines(riceText, it.key, accepted, data.portions) }
        // Stock montré : repas mangés retirés (FR-2728), relu quand un repas change.
        val carried by produceState(emptyList<app.shreddish.core.StockEntry>(), plan, data.items) { value = store.shownStock(store.stockEntries(plan.plan), plan) }
        val checked = items.count { it.isChecked }
        // Lignes à acheter : « Déjà chez toi » (quantité 0) n'a pas à être coché pour valider.
        val toBuy = items.filter { it.totalQuantity > 0 }
        val bought = toBuy.count { it.isChecked }
        // Clavier ouvert (ticket réel) : zone défilante réduite au-dessus du clavier.
        Column(Modifier.fillMaxSize().imePadding().verticalScroll(app.shreddish.ui.rememberTabScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp + app.shreddish.ui.LocalBottomInset.current), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (active.size > 1) WeekSwitcher(active, plan, today) { selectedId = it }
            Subtitle(plan, items.size)
            BudgetCard(summary, data.preferences, plan.days.size, data.portions, if (validation == null) Progress(store.remaining(items), bought, toBuy.size) else null)
            Status(validation, logged, reopen = { actions.reopen(plan.plan.id) })
            StockButton(carried.size) { actions.openStock(plan.plan.id) }
            if (validation == null) {
                val seen = HashSet<String>()
                for (offer in items.filter { it.totalQuantity > 0 }.mapNotNull { item -> item.productId.takeIf { it !in hacks && seen.add(it) }?.let { PriceCatalog.shared.smartBuy(it) } }) {
                    SmartBuyOffer(offer, data.level) { actions.decide(plan.plan.id, offer.original.id, it) }
                }
            }
            for ((aisle, group) in items.groupBy { it.aisle }.toSortedMap(compareBy { it.sortIndex })) {
                // Courses validées : liste figée, coches comprises (spec 019).
                AisleCard(aisle, group, hacks, planDays, riceLeftovers, toggle = { if (validation == null) actions.toggle(it, plan) }, ban = { food ->
                    scope.launch { banned = food to actions.ban(food) }
                }, revert = { actions.decide(plan.plan.id, it.original.id, false) })
            }
            if (validation == null && bought == toBuy.size) {
                PillButton(stringResource(R.string.valider_les_courses), Modifier.testTag("validateShopping")) { actions.validate(plan.plan.id) }
            }
            if (checked > 0 && validation == null) {
                OutlinedButton(onClick = { actions.uncheckAll(plan) }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(50)) {
                    Text(stringResource(R.string.tout_decocher), color = Theme.palette.ink, modifier = Modifier.padding(vertical = 8.dp))
                }
            }
            ReceiptSection(plan, data, (data.preferences?.let { budget(it, plan.days.size, data.portions) } ?: 0.0), items, actions)
        }
    }
    }
    banned?.let { (food, meals) ->
        AlertDialog(
            onDismissRequest = { banned = null },
            title = { Text(stringResource(R.string.banni, food)) },
            text = { Text(if (meals.isNotEmpty()) pluralStringResource(R.plurals.plus_jamais_propose_dans_tes_plannings_repas, meals.size, meals.size) else stringResource(R.string.plus_jamais_propose_dans_tes_plannings)) },
            confirmButton = {
                if (meals.isNotEmpty()) TextButton(enabled = !busy, onClick = { banned = null; actions.replaceAll(meals.map { it.id }) }) {
                    Text(if (meals.size == 1) stringResource(R.string.remplacer_ce_repas) else stringResource(R.string.remplacer_les_repas, meals.size))
                } else TextButton(onClick = { banned = null }) { Text(stringResource(R.string.ok)) }
            },
            dismissButton = { if (meals.isNotEmpty()) TextButton(onClick = { banned = null }) { Text(stringResource(R.string.plus_tard)) } },
        )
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

@Composable
private fun WeekSwitcher(plans: List<PlanWithDays>, selected: PlanWithDays, today: LocalDate, select: (String) -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for (plan in plans) {
            val isSelected = plan.plan.id == selected.plan.id
            Column(
                Modifier.weight(1f).background(if (isSelected) Theme.palette.accent else Theme.palette.card, RoundedCornerShape(16.dp)).clickable { select(plan.plan.id) }.padding(10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                val ink = if (isSelected) Theme.palette.onAccent else Theme.palette.ink
                // État de la semaine (`WeekNavigator.status` iOS) : en cours, à venir ou passée.
                val status = when {
                    plan.contains(today) -> R.string.semaine_en_cours
                    plan.plan.startDay.isAfter(today) -> R.string.semaine_a_venir
                    else -> R.string.semaine_passee
                }
                Text(stringResource(status), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = ink)
                Text("${Format.shortDate(plan.plan.startDay)} → ${Format.shortDate(plan.endDay)}", style = MaterialTheme.typography.labelSmall, color = ink)
            }
        }
    }
}

@Composable
private fun Subtitle(plan: PlanWithDays, count: Int) {
    var help by remember { mutableStateOf(false) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        val range = Format.shortRange(plan.plan.startDay, plan.endDay)
        Text(androidx.compose.ui.res.pluralStringResource(R.plurals.articles_prix_moyens, count, range, count), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted)
        IconButton(onClick = { help = true }) { Icon(Icons.Outlined.Info, stringResource(R.string.comment_sont_calcules_les_prix), tint = Theme.palette.muted) }
    }
    if (help) AlertDialog(
        onDismissRequest = { help = false }, confirmButton = { TextButton(onClick = { help = false }) { Text(stringResource(R.string.ok)) } },
        text = { Text(stringResource(R.string.prix_moyens_en_france_paquets_entiers_coche)) },
    )
}

/** Articles cochés et reste à acheter (specs 018 et 019). */
private data class Progress(val remaining: Double, val checked: Int, val total: Int)

/** Carte de tête : ticket estimé, coût de la semaine face au budget (`ShoppingBudgetCard`). */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun BudgetCard(summary: ShoppingSummary, preferences: PreferencesEntity?, days: Int, portions: Double, progress: Progress?) {
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(26.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        // Titre et pastille sur une ligne ; en très grande police, la pastille passe dessous (mots jamais coupés, S-23).
        val title = @Composable { modifier: Modifier -> Text(stringResource(R.string.courses_estimees), modifier, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted) }
        if (androidx.compose.ui.platform.LocalDensity.current.fontScale >= 1.3f) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                title(Modifier)
                preferences?.let { BudgetBadge(summary.checkoutEur, it, days, portions, summary.keptEur) }
            }
        } else Row(verticalAlignment = Alignment.CenterVertically) {
            title(Modifier.weight(1f))
            preferences?.let { BudgetBadge(summary.checkoutEur, it, days, portions, summary.keptEur) }
        }
        app.shreddish.ui.RollingText(Format.cost(summary.checkoutEur), MaterialTheme.typography.displaySmall.copy(fontFamily = app.shreddish.ui.theme.displayAt(44), fontSize = 44.sp, lineHeight = 48.sp, color = Theme.palette.ink), Modifier.testTag("weekCost"))
        if (Format.pricesAreForeign) Text(stringResource(R.string.prix_estimation_france), Modifier.testTag("francePriceNote"), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
        preferences?.let { p ->
            BudgetBar(summary, p, days, portions)
            // Légende de la barre : plein, ce que l'on mange cette semaine ; clair, le stock pour la suite.
            if (summary.keptEur >= 0.5) {
                val fill = budgetFill(summary, p, days, portions)
                androidx.compose.foundation.layout.FlowRow(Modifier.testTag("budgetLegendStock"), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Legend(fill, stringResource(R.string.pour_les_repas_de_la_semaine, Format.cost(summary.weekCostEur)))
                    Legend(fill.copy(alpha = 0.45f), stringResource(R.string.en_reserve_pour_la_suite, Format.cost(summary.keptEur)))
                }
            }
            // Repères de la barre : trait du budget, zone de tolérance close par le trait du plafond (au moins 3:1, comme iOS).
            // Foyer de plusieurs portions : total du foyer, avec le nombre de portions (2026-12-15).
            val total = Format.money(budget(p, days, portions), whole = true)
            androidx.compose.foundation.layout.FlowRow(Modifier.testTag("budgetLegend"), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                MarkerLegend(null, Theme.palette.ink,
                    if (portions > 1) stringResource(R.string.budget_pour, total, Format.portion(portions)) else stringResource(R.string.budget_655f, total))
                MarkerLegend(Theme.palette.wheat, Theme.palette.wheatInk, stringResource(R.string.plafond_c5cb, Format.money(budget(p, days, portions) * (1 + p.tolerance), whole = true)))
            }
        }
        if (summary.wastedEur >= 0.5) Text(stringResource(R.string.dont_de_restes_a_finir_vite_paquets, Format.cost(summary.wastedEur)), style = MaterialTheme.typography.labelSmall, color = Theme.palette.tomatoInk)
        progress?.let {
            HorizontalDivider(color = Theme.palette.line)
            Row(verticalAlignment = Alignment.Bottom, modifier = Modifier.testTag("remainingCost")) {
                Column(Modifier.weight(1f)) {
                    Text(stringResource(if (it.checked == it.total) R.string.tout_est_coche else R.string.reste_a_acheter), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
                    Text(androidx.compose.ui.res.pluralStringResource(R.plurals.sur_articles_coches, it.total, it.checked, it.total), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
                }
                Text(Format.cost(it.remaining), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.ExtraBold, color = Theme.palette.ink)
            }
            Bar(it.checked.toDouble() / maxOf(it.total, 1), Theme.palette.ink, Theme.palette.line, 6)
        }
    }
}

/** Budget du foyer pour la période : budget saisi par portion × portions, au prorata (2026-12-15). */
internal fun budget(p: PreferencesEntity, days: Int, portions: Double) = p.settings().budget(days, portions)

/** Légende d'un repère : trait vertical comme sur la barre, précédé de sa zone s'il y en a une. */
@Composable
private fun MarkerLegend(zone: Color?, tick: Color, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            zone?.let { Box(Modifier.width(10.dp).height(8.dp).background(it)) }
            Box(Modifier.width(2.5.dp).height(12.dp).background(tick, RoundedCornerShape(1.dp)))
        }
        Text(text, style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
    }
}

@Composable
private fun Legend(color: Color, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.width(12.dp).height(8.dp).background(color, RoundedCornerShape(3.dp)))
        Text(text, style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
    }
}

/**
 * Position du coût face au budget et à la tolérance (`BudgetStatus` iOS). `stock` : restes gardés pour la suite compris
 * dans le coût (euros France), 0 si le budget porte sur le mangé ; dépassement qu'ils expliquent seuls : ambre (FR-2723).
 */
internal class BudgetState(franceCost: Double, preferences: PreferencesEntity, days: Int, portions: Double, stock: Double) {
    private val cost = Format.level.local(franceCost)
    /** Budget et plafond du foyer pour la période, devise locale. */
    val budget = budget(preferences, days, portions)
    val ceiling = budget * (1 + preferences.tolerance)
    val standing = app.shreddish.core.BudgetStanding.of(cost, Format.level.local(franceCost - stock), budget, ceiling)
    val inBudget = standing == app.shreddish.core.BudgetStanding.IN_BUDGET
    val stockOverCeiling = standing == app.shreddish.core.BudgetStanding.STOCK_OVER_CEILING
    val over = standing == app.shreddish.core.BudgetStanding.OVER_CEILING

    @Composable
    fun text() = when {
        inBudget -> stringResource(R.string.dans_le_budget)
        stockOverCeiling -> stringResource(R.string.hors_reserve_dans_le_plafond)
        // Dépassement compté depuis le plafond, comme l'avertissement de la semaine : une seule référence.
        over -> stringResource(R.string.au_dessus_du_plafond, Format.money(cost - ceiling))
        else -> stringResource(R.string.sous_le_plafond)
    }
}

@Composable
fun BudgetBadge(franceCost: Double, preferences: PreferencesEntity, days: Int, portions: Double, stock: Double = 0.0) {
    val state = BudgetState(franceCost, preferences, days, portions, stock)
    Text(
        state.text(), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
        color = if (state.inBudget) Theme.palette.success else if (state.over) Theme.palette.tomatoInk else Theme.palette.wheatInk,
        modifier = Modifier.background(
            if (state.inBudget) Theme.palette.successSoft else if (state.over) Theme.palette.tomatoSoft else Theme.palette.wheat.copy(alpha = 0.35f),
            RoundedCornerShape(50),
        ).padding(horizontal = 10.dp, vertical = 5.dp),
    )
}

/** Position face au budget en texte gras coloré (carte semaine, `BudgetStatus.text` iOS). */
@Composable
fun BudgetStatusText(franceCost: Double, preferences: PreferencesEntity, days: Int, portions: Double, stock: Double = 0.0) {
    val state = BudgetState(franceCost, preferences, days, portions, stock)
    Text(
        state.text(), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold,
        color = if (state.inBudget) Theme.palette.success else if (state.over) Theme.palette.tomatoInk else Theme.palette.wheatInk,
    )
}

/**
 * Coût face au budget : zone du budget, tolérance colorée, repères du budget et de la fin de tolérance, dépassés par la
 * barre au-delà ; plein : mangé, clair : stock (`BudgetBar`).
 */
/** Couleur de la barre : vert si le ticket tient dans le budget, ambre si le mangé tient sous le plafond, rouge sinon. */
@Composable
private fun budgetFill(summary: ShoppingSummary, preferences: PreferencesEntity, days: Int, portions: Double): Color {
    val level = Format.level
    val budget = maxOf(budget(preferences, days, portions), 1.0)
    val ceiling = maxOf(budget * (1 + preferences.tolerance), budget)
    return when {
        level.local(summary.checkoutEur) <= budget + 0.005 -> Theme.palette.success
        level.local(summary.weekCostEur) <= ceiling + 0.005 -> Theme.palette.wheatInk
        else -> Theme.palette.tomato
    }
}

@Composable
fun BudgetBar(summary: ShoppingSummary, preferences: PreferencesEntity, days: Int, portions: Double) {
    val level = Format.level
    val cost = level.local(summary.weekCostEur)
    val checkout = maxOf(level.local(summary.checkoutEur), cost)
    val budget = maxOf(budget(preferences, days, portions), 1.0)
    val ceiling = maxOf(budget * (1 + preferences.tolerance), budget)
    val scale = maxOf(ceiling, checkout) * 1.04
    val fill = budgetFill(summary, preferences, days, portions)
    // Jauge posée, remplie sur place depuis zéro à l'affichage (MotionKit).
    val reduce = app.shreddish.ui.reduceMotion()
    var shown by remember { mutableStateOf(reduce) }
    androidx.compose.runtime.LaunchedEffect(Unit) { shown = true }
    val grow by androidx.compose.animation.core.animateFloatAsState(if (shown) 1f else 0f, androidx.compose.animation.core.tween(if (reduce) 0 else 700), label = "budget")
    val line = Theme.palette.line
    val wheat = Theme.palette.wheat
    val ink = Theme.palette.ink
    val wheatInk = Theme.palette.wheatInk
    val card = Theme.palette.card
    Canvas(Modifier.fillMaxWidth().height(18.dp).padding(vertical = 4.dp)) {
        val w = size.width
        val h = size.height
        val radius = CornerRadius(h / 2, h / 2)
        drawRoundRect(line, size = Size(w, h), cornerRadius = radius)
        drawRect(wheat, topLeft = Offset((w * budget / scale).toFloat(), 0f), size = Size((w * (ceiling - budget) / scale).toFloat(), h))
        if (checkout > cost + 0.5) drawRoundRect(fill.copy(alpha = 0.45f), size = Size((w * minOf(checkout / scale, 1.0)).toFloat() * grow, h), cornerRadius = radius)
        drawRoundRect(fill, size = Size((w * minOf(cost / scale, 1.0)).toFloat() * grow, h), cornerRadius = radius)
        // Repère détaché de la barre par un liseré de la couleur de la carte.
        fun marker(value: Double, color: Color) {
            val x = (w * value / scale).toFloat()
            val stroke = 2f * density
            drawRect(card, topLeft = Offset(x - stroke, -4f * density), size = Size(stroke * 2, h + 8f * density))
            drawRect(color, topLeft = Offset(x - stroke / 2, -4f * density), size = Size(stroke, h + 8f * density))
        }
        marker(budget, ink)
        if (ceiling > budget + 0.5) marker(ceiling, wheatInk)
    }
}

@Composable
private fun Status(validation: ShoppingValidationEntity?, logged: Int, reopen: () -> Unit) {
    var confirmReopen by remember { mutableStateOf(false) }
    // Rouvrir : la liste suit de nouveau les repas restants, lignes cochées gardées (FR-2727).
    if (confirmReopen) {
        AlertDialog(
            onDismissRequest = { confirmReopen = false },
            title = { Text(stringResource(R.string.rouvrir_la_liste)) },
            text = { Text(stringResource(R.string.elle_suivra_de_nouveau_les_repas_restants)) },
            confirmButton = { TextButton(onClick = { confirmReopen = false; reopen() }, modifier = Modifier.testTag("confirmReopenShopping")) { Text(stringResource(R.string.rouvrir)) } },
            dismissButton = { TextButton(onClick = { confirmReopen = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
    if (validation != null) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.Verified, null, tint = Theme.palette.success)
            val day = Instant.ofEpochMilli(validation.validatedAtMillis).atZone(ZoneId.systemDefault()).toLocalDate()
            Text(stringResource(R.string.courses_validees_le, Format.weekdayLong(day)), Modifier.weight(1f).padding(start = 6.dp), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.success)
            TextButton(onClick = { confirmReopen = true }, modifier = Modifier.testTag("reopenShopping")) { Text(stringResource(R.string.rouvrir), color = Theme.palette.accent) }
        }
    } else if (logged > 0) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.testTag("loggedMealsRemoved")) {
            Icon(Icons.Outlined.Restaurant, null, tint = Theme.palette.muted, modifier = Modifier.size(16.dp))
            Text(if (logged == 1) stringResource(R.string.t_1_repas_deja_mange_ou_saute_retire) else pluralStringResource(R.plurals.repas_deja_manges_ou_sautes_retires_de, logged, logged), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        }
    }
}

/** Accès au stock (`StockButton` iOS, FR-2722, FR-2725) : bouton bien visible, le détail vit sur « Gérer mon stock ». */
@Composable
private fun StockButton(count: Int, modifier: Modifier = Modifier, open: () -> Unit) {
    Row(
        modifier.fillMaxWidth().testTag("manageStock").pressScaleClick(open)
            .background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.size(40.dp).background(Theme.palette.successSoft, RoundedCornerShape(12.dp)), contentAlignment = Alignment.Center) {
            Icon(Icons.Outlined.Inventory2, null, tint = Theme.palette.success, modifier = Modifier.size(20.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(stringResource(R.string.ton_stock), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
            Text(
                when (count) {
                    0 -> stringResource(R.string.ajoute_ce_que_tu_as_deja_il)
                    1 -> stringResource(R.string.t_1_produit_deduit_de_la_liste)
                    else -> pluralStringResource(R.plurals.produits_deduits_de_la_liste, count, count)
                },
                style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted,
            )
        }
        Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = Theme.palette.muted)
    }
}

/** Carte d'un rayon avec ses articles (`AisleCard`). */
@Composable
private fun AisleCard(aisle: app.shreddish.core.Aisle, items: List<ShoppingItemEntity>, hacks: Map<String, app.shreddish.core.PlanHacks.Use>, planDays: List<app.shreddish.core.DayPlanDTO>, riceLeftovers: Map<String, List<String>>, toggle: (ShoppingItemEntity) -> Unit, ban: (String) -> Unit, revert: (SmartBuy) -> Unit) {
    val sorted = items.sortedWith(compareBy(java.text.Collator.getInstance()) { it.name })
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(22.dp)).padding(horizontal = 14.dp, vertical = 6.dp)) {
        Row(Modifier.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.size(10.dp).background(aisleColor(aisle), CircleShape))
            Text(aisleLabel(aisle), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
            Text(stringResource(R.string.sur_bb23, items.count { it.isChecked }, items.size), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
        }
        sorted.forEachIndexed { index, item ->
            ShoppingRow(item, hacks, planDays, riceLeftovers[item.key].orEmpty(), { toggle(item) }, ban, revert)
            if (index < sorted.size - 1) HorizontalDivider(color = Theme.palette.line)
        }
    }
}

/** « Dégraisse, détaille en portions. Congèle ce qui ne sert pas dans les 3 jours. » (`SmartBuyText.prep`). */
@Composable
internal fun prepText(smartBuy: SmartBuy): String {
    val steps = smartBuy.prep.mapNotNull {
        when (it) {
            "degraisser" -> stringResource(R.string.degraisse); "detailler" -> stringResource(R.string.detaille_en_portions)
            "desosser" -> stringResource(R.string.desosse); "decouper" -> stringResource(R.string.decoupe_le_en_morceaux_blancs_cuisses_ailes)
            else -> null
        }
    }
    var text = steps.joinToString(", ")
    if (text.isNotEmpty()) text = text.replaceFirstChar { it.uppercase() } + "."
    if (smartBuy.freeze) text += (if (text.isEmpty()) "" else " ") +
        if (smartBuy.freshDays <= 1) stringResource(R.string.congele_ce_qui_ne_sert_pas_d) else stringResource(R.string.congele_ce_qui_ne_sert_pas_dans, smartBuy.freshDays)
    return text
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ShoppingRow(item: ShoppingItemEntity, hacks: Map<String, app.shreddish.core.PlanHacks.Use>, planDays: List<app.shreddish.core.DayPlanDTO>, riceLeftovers: List<String>, toggle: () -> Unit, ban: (String) -> Unit, revert: (SmartBuy) -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val use = hacks[item.productId]
    val smartBuy = item.productId.takeIf { use != null && use != app.shreddish.core.PlanHacks.Use.DECLINED }?.let { PriceCatalog.shared.smartBuy(it) }
    // Accepté sur la carte : la ligne dit ce qu'elle remplace ; appliqué d'office, les recettes le nomment déjà.
    val replaces = use == app.shreddish.core.PlanHacks.Use.ACCEPTED
    val packing = item.packing(app.shreddish.core.PlanHacks.accepted(hacks))
    val ink = if (item.isChecked) Theme.palette.muted else Theme.palette.ink
    val view = rememberHapticView()
    Box {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 44.dp).combinedClickable(onClick = { if (!item.isChecked) Haptics.confirm(view); toggle() }, onLongClick = { menu = true }).padding(vertical = 6.dp).testTag("shopping-${item.key}"),
            horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(
                if (item.isChecked) Icons.Outlined.CheckCircle else Icons.Outlined.RadioButtonUnchecked, null, tint = if (item.isChecked) Theme.palette.success else Theme.palette.muted,
                modifier = Modifier.feedbackOn(item.isChecked, Theme.palette.success) { if (it == true) Feedback.BURST else null },
            )
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(verticalAlignment = Alignment.Top) {
                    Text(FoodNames.label(item.name), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = ink, textDecoration = if (item.isChecked) TextDecoration.LineThrough else null)
                    Text(if (item.totalQuantity > 0) Format.cost(item.costEur) else stringResource(R.string.deja_chez_toi), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = ink)
                }
                if (item.totalQuantity > 0) Text(packingText(packing, item.totalQuantity, item.unit), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
                if (smartBuy != null && item.totalQuantity > 0) {
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Icon(Icons.Outlined.AutoAwesome, null, tint = Theme.palette.wheatInk, modifier = Modifier.size(14.dp))
                        Text(if (replaces) stringResource(R.string.au_lieu_de, FoodNames.label(smartBuy.original.label), prepText(smartBuy)) else prepText(smartBuy), style = MaterialTheme.typography.labelSmall, color = Theme.palette.wheatInk)
                    }
                }
                if (packing.leftover >= (if (item.unit == MeasureUnit.PIECE) 1.0 else 10.0)) {
                    val rest = quantityText(packing.leftover, item.unit)
                    Text(
                        // Conservation du produit une fois entamé (spec 027, FR-2723).
                        when {
                            !packing.perishable -> stringResource(R.string.reste_pour_la_suite, rest)
                            packing.keepsDays <= 1 -> stringResource(R.string.reste_a_finir_le_lendemain_de_son, rest)
                            else -> androidx.compose.ui.res.pluralStringResource(R.plurals.reste_se_garde_jours, packing.keepsDays, rest, packing.keepsDays)
                        },
                        style = MaterialTheme.typography.labelSmall, color = if (packing.perishable) Theme.palette.tomato else Theme.palette.muted,
                    )
                }
                // Pain à la semaine (spec 033, FR-3308) : jours du planning lus seulement pour le pain.
                val tip = if (item.totalQuantity > 0 && app.shreddish.core.RigidStarch.isBreadLine(item.key)) {
                    app.shreddish.core.RigidStarch.freezeTip(item.key, packing.leftover, packing.keepsDays, planDays, app.shreddish.core.PlanHacks.accepted(hacks))
                } else null
                if (tip != null) {
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.testTag("breadFreezeTip")) {
                        Icon(Icons.Outlined.AcUnit, null, tint = Theme.palette.muted, modifier = Modifier.size(14.dp))
                        Text(
                            if (tip == app.shreddish.core.RigidStarch.BreadTip.BAGUETTE) stringResource(R.string.congele_le_reste_en_morceaux_5_min)
                            else stringResource(R.string.congele_le_reste_les_tranches_passent_directement),
                            style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted,
                        )
                    }
                }
                // Riz cuit une fois pour deux repas qui se suivent (spec 033, FR-3312).
                if (riceLeftovers.isNotEmpty()) {
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.testTag("riceLeftoverShopping")) {
                        Icon(Icons.Outlined.Restaurant, null, tint = Theme.palette.muted, modifier = Modifier.size(14.dp))
                        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(stringResource(R.string.restes_prevus_cuis_le_riz_une_fois), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
                            riceLeftovers.forEach { Text(it, style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted) }
                        }
                    }
                }
            }
        }
        DropdownMenu(menu, onDismissRequest = { menu = false }) {
            DropdownMenuItem(text = { Text(stringResource(R.string.ne_plus_jamais_proposer), color = Theme.palette.tomatoInk) }, onClick = { menu = false; ban(smartBuy?.original?.label ?: item.name) })
            smartBuy?.takeIf { replaces }?.let { s -> DropdownMenuItem(text = { Text(stringResource(R.string.revenir_a, FoodNames.label(s.original.label))) }, onClick = { menu = false; revert(s) }) }
        }
    }
}

/** Proposition d'achat malin : équivalent, prix au kg paré, préparation (`SmartBuyOffer`). */
@Composable
private fun SmartBuyOffer(smartBuy: SmartBuy, level: PriceLevel, decide: (Boolean) -> Unit) {
    Column(Modifier.fillMaxWidth().background(Theme.palette.wheat.copy(alpha = 0.35f), RoundedCornerShape(22.dp)).padding(16.dp).testTag("smartBuyOffer"), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Outlined.AutoAwesome, null, tint = Theme.palette.wheatInk, modifier = Modifier.size(16.dp))
            Text(stringResource(R.string.astuce_pour_payer_moins_cher), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.wheatInk)
        }
        Text(stringResource(R.string.prends_plutot, FoodNames.label(smartBuy.original.label), FoodNames.label(smartBuy.product.label)), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
        Text(stringResource(R.string.environ_le_kg_une_fois_prepare_au, Format.money(level.local(smartBuy.perKg)), Format.money(level.local(smartBuy.originalPerKg)), prepText(smartBuy)), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(Modifier.weight(1f)) { PillButton(stringResource(R.string.oui_je_prends), Modifier.testTag("acceptSmartBuy")) { decide(true) } }
            Box(Modifier.weight(1f)) {
                PillButton(stringResource(R.string.non_merci), Modifier.testTag("declineSmartBuy"), prominent = false) { decide(false) }
            }
        }
    }
}

/** Ticket réel (spec 017 FR-1718) : montant payé comparé au ticket estimé (`ReceiptSection`). */
@Composable
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
private fun ReceiptSection(plan: PlanWithDays, data: ShoppingData, budget: Double, items: List<ShoppingItemEntity>, actions: ShoppingActions) {
    val receipt = data.receipts.firstOrNull { it.planId == plan.plan.id }
    var expanded by rememberSaveable(plan.plan.id) { mutableStateOf(false) }
    var amount by rememberSaveable { mutableStateOf("") }
    var sharing by remember { mutableStateOf(false) }
    val estimated by produceState(0.0, plan.plan.id, receipt, items) {
        value = actions.comparedLevel(plan.plan.id).local(ShoppingListBuilder.summary(items.map { it.line }).checkoutEur)
    }
    if (receipt == null && !expanded) {
        Row(
            Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).clickable { expanded = true }.padding(16.dp).testTag("openReceipt"),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(Icons.Outlined.Receipt, null, tint = Theme.palette.ink)
            Text(stringResource(R.string.saisir_le_ticket_reel), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
            Text(stringResource(R.string.facultatif), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
        }
        return
    }
    val symbol = java.util.Currency.getInstance(Format.level.region.currency).getSymbol(java.util.Locale.getDefault())
    val parsed = Format.parse(amount)?.takeIf { it in ReceiptEntity.AMOUNT_RANGE }
    // Champ du montant touché : carte entière (champ et « Enregistrer ») remontée au-dessus du clavier.
    val bring = remember { androidx.compose.foundation.relocation.BringIntoViewRequester() }
    val scope = rememberCoroutineScope()
    Column(Modifier.fillMaxWidth().bringIntoViewRequester(bring).background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(stringResource(R.string.ticket_reel), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
        var verdict = ""
        if (receipt != null) {
            Row {
                Text(stringResource(R.string.paye_en_caisse), Modifier.weight(1f), color = Theme.palette.ink)
                Text(Format.money(receipt.amount), color = Theme.palette.ink, fontWeight = FontWeight.SemiBold)
            }
            val difference = receipt.amount - estimated
            verdict = when {
                kotlin.math.abs(difference) < 0.5 -> stringResource(R.string.pile_l_estimation)
                difference < 0 -> stringResource(R.string.de_moins_que_prevu, Format.money(kotlin.math.abs(difference)))
                else -> stringResource(R.string.de_plus_que_prevu, Format.money(kotlin.math.abs(difference)))
            }
            Text(verdict, color = if (difference <= 0) Theme.palette.success else Theme.palette.tomatoInk)
        }
        Box(
            Modifier.fillMaxWidth().background(Theme.palette.paper, RoundedCornerShape(12.dp)).onFocusEvent {
                // Après l'ouverture du clavier (zone défilante déjà réduite).
                if (it.hasFocus) scope.launch { kotlinx.coroutines.delay(350); bring.bringIntoView() }
            },
        ) {
            InlineField(amount, { amount = it }, stringResource(if (receipt == null) R.string.montant_paye else R.string.corriger_le_montant, symbol), Modifier.fillMaxWidth().testTag("receiptAmount"), number = true)
        }
        PillButton(stringResource(R.string.enregistrer), Modifier.testTag("saveReceipt"), enabled = parsed != null) {
            parsed?.let { actions.recordReceipt(plan.plan.id, it); amount = "" }
        }
        if (receipt != null) {
            OutlinedButton(onClick = { sharing = true }, modifier = Modifier.fillMaxWidth().testTag("shareReceipt"), shape = RoundedCornerShape(50)) {
                Text(stringResource(R.string.partager_mon_ticket), color = Theme.palette.ink, modifier = Modifier.padding(vertical = 8.dp))
            }
            if (sharing) {
                app.shreddish.ui.share.ShareCardDialog(stringResource(R.string.mon_ticket), listOf({
                    app.shreddish.ui.share.ReceiptShareCard(estimated, receipt.amount, budget, verdict, plan.days.sumOf { it.meals.size }, data.portions)
                }), close = { sharing = false })
            }
        }
    }
}
