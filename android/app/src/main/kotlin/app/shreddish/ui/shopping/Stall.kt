package app.shreddish.ui.shopping

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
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
import androidx.compose.foundation.shape.RoundedCornerShape
import app.shreddish.ui.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Aisle
import app.shreddish.core.FoodArt
import app.shreddish.core.MeasureUnit
import app.shreddish.core.Packing
import app.shreddish.core.PlanHacks
import app.shreddish.core.PriceCatalog
import app.shreddish.core.RigidStarch
import app.shreddish.core.SmartBuy
import app.shreddish.data.ShoppingItemEntity
import app.shreddish.ui.FoodNames
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.market.*
import app.shreddish.ui.meal.aisleColor
import app.shreddish.ui.meal.aisleLabel
import app.shreddish.ui.meal.quantityText
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type

/** Achat malin du planning : équivalent moins cher acheté à la place du produit de la recette (`ShoppingItem.smartBuy` iOS). */
internal fun ShoppingItemEntity.smartBuy(hacks: Map<String, PlanHacks.Use>): SmartBuy? =
    hacks[productId]?.takeIf { it != PlanHacks.Use.DECLINED }?.let { PriceCatalog.shared.smartBuy(productId) }

/** Accepté sur la carte : la ligne dit ce qu'elle remplace ; appliqué d'office, les recettes le nomment déjà. */
internal fun ShoppingItemEntity.replacesOriginal(hacks: Map<String, PlanHacks.Use>) = hacks[productId] == PlanHacks.Use.ACCEPTED

/** Étal d'un rayon : bande de sa couleur aux festons ronds, articles à toucher (`AisleStall` iOS). */
@Composable
internal fun AisleStall(
    aisle: Aisle, items: List<ShoppingItemEntity>, hacks: Map<String, PlanHacks.Use>, planDays: List<app.shreddish.core.DayPlanDTO>, riceLeftovers: Map<String, List<String>>,
    toggle: (ShoppingItemEntity, Rect) -> Unit, showActions: (ShoppingItemEntity) -> Unit,
) {
    val sorted = remember(items) { items.sortedWith(compareBy(java.text.Collator.getInstance()) { it.name }) }
    val color = aisleColor(aisle)
    Column(Modifier.fillMaxWidth().cardBackground().clip(RoundedCornerShape(26.dp))) {
        Box(Modifier.fillMaxWidth().height(11.dp).background(color))
        Scallops(color, pitch = 26.dp, height = 10.dp)
        SpreadRow(Modifier.padding(start = 18.dp, end = 18.dp, top = 8.dp, bottom = 2.dp)) {
            Text(aisleLabel(aisle), Modifier.padding(end = 8.dp).semantics { heading() }, style = Type.display(21, FontWeight.Bold), color = Theme.palette.ink)
            NoteText(stringResource(R.string.sur_bb23, items.count { it.isChecked }, items.size))
        }
        Column(Modifier.padding(start = 8.dp, end = 8.dp, bottom = 8.dp)) {
            for (item in sorted) key(item.key) { ShoppingRow(item, hacks, planDays, riceLeftovers[item.key].orEmpty(), { toggle(item, it) }) { showActions(item) } }
        }
    }
}

/** Conseil d'une ligne : une phrase courte, le détail à dérouler. `urgent` : denrée fragile, dit sur la ligne sans déplier. */
private class ShoppingNote(val text: String, val detail: String? = null, val urgent: String? = null, val tag: String? = null)

/** Dessin, nom, quantité et prix, rond à cocher : la même ligne que le menu du jour. */
@Composable
private fun ShoppingRow(
    item: ShoppingItemEntity, hacks: Map<String, PlanHacks.Use>, planDays: List<app.shreddish.core.DayPlanDTO>, rice: List<String>, toggle: (Rect) -> Unit, showActions: () -> Unit,
) {
    val p = Theme.palette
    var open by rememberSaveable { mutableStateOf(false) }
    // Cadre du dessin, d'où l'article s'envole ; relu au toucher sans redessiner la ligne à chaque défilement.
    val frame = remember { arrayOf<androidx.compose.ui.layout.LayoutCoordinates?>(null) }
    val packing = item.packing(PlanHacks.accepted(hacks))
    val notes = notes(item, packing, hacks, planDays, rice)
    val view = rememberHapticView()
    val turn by animateFloatAsState(if (open) 180f else 0f, tween(if (reduceMotion()) 0 else 200), label = "tip")
    val fade by animateFloatAsState(if (item.isChecked) 0.55f else 1f, label = "fade")
    // Marge dans la ligne : l'animation de hauteur coupe à son bord, le rond coché déborde un peu.
    Column(Modifier.animateContentSize(tween(if (reduceMotion()) 0 else 220)).padding(horizontal = 8.dp)) {
        Box {
            Row(
                Modifier.tap(pressed = 0.98f, onLongClick = showActions) {
                    Haptics.tick(view)
                    toggle(frame[0]?.takeIf { it.isAttached }?.boundsInWindow() ?: Rect.Zero)
                }.semantics { selected = item.isChecked }.testTag("shopping-${item.key}").fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 8.dp),
                Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
            ) {
                FoodImage(remember(item.name) { FoodArt.art(item.name) }, 44.dp, Modifier.onGloballyPositioned { frame[0] = it }.graphicsLayer { alpha = fade })
                Column(Modifier.weight(1f).padding(end = if (notes.isEmpty()) 0.dp else 30.dp).graphicsLayer { alpha = fade }, Arrangement.spacedBy(1.dp)) {
                    Text(FoodNames.label(item.name), style = Type.body(FontWeight.SemiBold), color = p.ink, textDecoration = if (item.isChecked) TextDecoration.LineThrough else null)
                    NoteText(if (item.totalQuantity > 0) "${packingText(packing, item.totalQuantity, item.unit)} · ${Format.cost(item.costEur)}" else stringResource(R.string.deja_chez_toi))
                    notes.firstNotNullOfOrNull { it.urgent }?.let { NoteText(it, color = p.tomatoInk) }
                }
                CheckCircle(item.isChecked)
            }
            // Reste du paquet, conservation, conseils : dépliés à la demande.
            if (notes.isNotEmpty()) Box(
                Modifier.align(Alignment.CenterEnd).padding(end = 32.dp).size(44.dp).tap(label = if (open) stringResource(R.string.replier_le_conseil) else stringResource(R.string.lire_le_conseil)) { open = !open }
                    .testTag("shoppingTip-${item.key}"),
                contentAlignment = Alignment.Center,
            ) { Ico("down", 18.dp, Modifier.graphicsLayer { rotationZ = turn }, tint = p.muted) }
        }
        if (open && notes.isNotEmpty()) Column(
            Modifier.padding(start = 56.dp, bottom = 8.dp).fillMaxWidth().background(p.budget.soft, RoundedCornerShape(16.dp)).padding(12.dp), Arrangement.spacedBy(8.dp),
        ) {
            for (note in notes) Column(Modifier.semantics(mergeDescendants = true) {}.testTag(note.tag ?: "shoppingTipText"), Arrangement.spacedBy(1.dp)) {
                Text(note.text, style = Type.note(FontWeight.Bold), color = p.budget.ink)
                note.detail?.let { NoteText(it, color = p.budget.ink) }
            }
        }
    }
}

@Composable
private fun notes(item: ShoppingItemEntity, packing: Packing, hacks: Map<String, PlanHacks.Use>, planDays: List<app.shreddish.core.DayPlanDTO>, rice: List<String>): List<ShoppingNote> {
    val notes = mutableListOf<ShoppingNote>()
    val bought = item.totalQuantity > 0
    if (bought) item.smartBuy(hacks)?.let { smartBuy ->
        val prep = prepText(smartBuy)
        notes += if (item.replacesOriginal(hacks)) ShoppingNote(stringResource(R.string.au_lieu_de_f7a2, FoodNames.label(smartBuy.original.label)), prep.ifEmpty { null }) else ShoppingNote(prep)
    }
    if (packing.leftover >= (if (item.unit == MeasureUnit.PIECE) 1.0 else 10.0)) {
        val rest = quantityText(packing.leftover, item.unit)
        // Conservation du produit une fois entamé (spec 027, FR-2723).
        notes += ShoppingNote(
            when {
                !packing.perishable -> stringResource(R.string.reste_pour_la_suite, rest)
                packing.keepsDays <= 1 -> stringResource(R.string.reste_a_finir_le_lendemain_de_son, rest)
                else -> pluralStringResource(R.plurals.reste_se_garde_jours, packing.keepsDays, rest, packing.keepsDays)
            },
            urgent = if (!packing.perishable) null else if (packing.keepsDays <= 1) stringResource(R.string.reste_a_finir_le_lendemain) else stringResource(R.string.reste_a_finir_sous_jours, packing.keepsDays),
        )
    }
    // Pain à la semaine (spec 033, FR-3308) : jours du planning lus seulement pour le pain.
    if (bought && RigidStarch.isBreadLine(item.key)) when (RigidStarch.freezeTip(item.key, packing.leftover, packing.keepsDays, planDays, PlanHacks.accepted(hacks))) {
        null -> {}
        RigidStarch.BreadTip.BAGUETTE -> notes += ShoppingNote(stringResource(R.string.congele_le_reste_en_morceaux), stringResource(R.string.congele_le_reste_en_morceaux_5_min), tag = "breadFreezeTip")
        else -> notes += ShoppingNote(stringResource(R.string.congele_le_reste_en_tranches), stringResource(R.string.congele_le_reste_les_tranches_passent_directement), tag = "breadFreezeTip")
    }
    // Riz cuit une fois pour deux repas qui se suivent (spec 033, FR-3312).
    if (rice.isNotEmpty()) notes += ShoppingNote(stringResource(R.string.cuis_le_une_fois_pour_deux_repas), (listOf(stringResource(R.string.restes_prevus_cuis_le_riz_une_fois)) + rice).joinToString("\n"), tag = "riceLeftoverShopping")
    return notes
}

/** Appui long sur un article : revenir au produit de la recette, ou ne plus jamais le proposer (`ItemActionsSheet` iOS). */
@Composable
internal fun ItemActionsSheet(
    item: ShoppingItemEntity, hacks: Map<String, PlanHacks.Use>, locked: Boolean, upcoming: suspend (String) -> Int, ban: (String) -> Unit, revert: (SmartBuy) -> Unit, dismiss: () -> Unit,
) = MarketSheet(dismiss) {
    val p = Theme.palette
    val close = LocalSheetClose.current ?: dismiss
    val smartBuy = item.smartBuy(hacks)
    val banned = smartBuy?.original?.label ?: item.name
    val count by produceState(0, banned) { value = upcoming(banned) }
    SheetPage(FoodNames.label(item.name)) {
        SoftCard(p.action) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                FoodImage(remember(item.name) { FoodArt.art(item.name) }, 72.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                    val isBought = item.totalQuantity > 0
                    Text(if (isBought) packingText(item.packing(PlanHacks.accepted(hacks)), item.totalQuantity, item.unit) else stringResource(R.string.deja_chez_toi), style = Type.display(21, FontWeight.Bold), color = p.ink)
                    if (isBought) Text(Format.cost(item.costEur), style = Type.sub(), color = p.action.ink)
                }
            }
        }
        RowCard {
            if (smartBuy != null && item.replacesOriginal(hacks) && !locked) MarketRow(
                stringResource(R.string.revenir_a, FoodNames.label(smartBuy.original.label)), Modifier.tap(pressed = 0.98f) { revert(smartBuy); close() }.testTag("revertSmartBuy"), stringResource(R.string.astuce_acceptee),
                leading = { ArtTile(Glyph.Icon("swap"), p.budget, 42.dp) },
            )
            MarketRow(
                stringResource(R.string.ne_plus_jamais_proposer), Modifier.tap(pressed = 0.98f) { ban(banned); close() }.testTag("banItem"),
                when (count) { 0 -> null; 1 -> stringResource(R.string.t_1_repas_a_venir_en_contient); else -> stringResource(R.string.repas_a_venir_en_contiennent_857b, count) },
                leading = { ArtTile(Glyph.Icon("ban"), p.action, 42.dp) },
            )
        }
    }
}

/** Proposition d'achat malin : équivalent et prix au kg paré ; dépliée, préparation et réponse (`SmartBuyOffer` iOS). */
@Composable
internal fun SmartBuyOffer(smartBuy: SmartBuy, level: app.shreddish.core.PriceLevel, decide: (Boolean) -> Unit) {
    val tint = Theme.palette.budget
    var open by rememberSaveable(smartBuy.original.id) { mutableStateOf(false) }
    val turn by animateFloatAsState(if (open) 180f else 0f, tween(if (reduceMotion()) 0 else 200), label = "offer")
    val price = Format.money(level.local(smartBuy.perKg))
    val before = Format.money(level.local(smartBuy.originalPerKg))
    SoftCard(tint, Modifier.testTag("smartBuyOffer").animateContentSize(tween(if (reduceMotion()) 0 else 220)), 12.dp, spacing = 12.dp) {
        val hint = if (open) stringResource(R.string.replie_le_detail) else stringResource(R.string.deroule_le_detail)
        MarketRow(
            stringResource(R.string.prends_plutot_8bee, FoodNames.label(smartBuy.product.label)), Modifier.tap(pressed = 0.98f) { open = !open }.testTag("openSmartBuy"),
            stringResource(R.string.le_kg_au_lieu_de, price, before), detailColor = tint.ink, minHeight = 48.dp,
            leading = { FoodImage(remember(smartBuy) { FoodArt.art(smartBuy.product.label) }, 44.dp) },
        ) { Ico("down", 18.dp, Modifier.graphicsLayer { rotationZ = turn }, tint = tint.ink, label = hint) }
        if (open) Column(Modifier.padding(start = 4.dp, end = 4.dp, bottom = 4.dp), Arrangement.spacedBy(14.dp)) {
            Text(stringResource(R.string.environ_le_kg_une_fois_prepare_au, price, before, prepText(smartBuy)), style = Type.sub(), color = tint.ink)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                MarketButton(stringResource(R.string.oui_je_prends), Modifier.weight(1f).testTag("acceptSmartBuy"), kind = ButtonKind.Tinted(tint), small = true) { decide(true) }
                MarketButton(stringResource(R.string.non_merci), Modifier.testTag("declineSmartBuy"), kind = ButtonKind.Card, small = true, hugging = true) { decide(false) }
            }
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

