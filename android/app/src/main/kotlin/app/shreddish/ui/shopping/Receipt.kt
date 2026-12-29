package app.shreddish.ui.shopping

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import app.shreddish.ui.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.ShoppingListBuilder
import app.shreddish.data.PlanWithDays
import app.shreddish.data.ReceiptEntity
import app.shreddish.data.ShoppingItemEntity
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type

@Composable
private fun verdict(difference: Double): String {
    val gap = Format.money(kotlin.math.abs(difference))
    return when {
        kotlin.math.abs(difference) < 0.5 -> stringResource(R.string.pile_l_estimation)
        difference < 0 -> stringResource(R.string.de_moins_que_prevu, gap)
        else -> stringResource(R.string.de_plus_que_prevu, gap)
    }
}

/** Ticket réel (spec 017 FR-1718) : montant payé en caisse, comparé au ticket estimé, partageable ; facultatif (`ReceiptButton`). */
@Composable
internal fun ReceiptRow(plan: PlanWithDays, data: ShoppingData, budget: Double, items: List<ShoppingItemEntity>, actions: ShoppingActions) {
    val receipt = data.receipts.firstOrNull { it.planId == plan.plan.id }
    var open by rememberSaveable(plan.plan.id) { mutableStateOf(false) }
    // Estimation dans la devise locale, recalée sur les autres tickets seulement (spec 024).
    val estimated by produceState(0.0, plan.plan.id, receipt, items) {
        value = actions.comparedLevel(plan.plan.id).local(ShoppingListBuilder.summary(items.map { it.line }).checkoutEur)
    }
    val gap = receipt?.let { it.amount - estimated }
    MarketCard(Modifier.tap(pressed = 0.98f) { open = true }.testTag("openReceipt"), 10.dp) {
        MarketRow(
            receipt?.let { stringResource(R.string.ticket_reel_ba53, Format.money(it.amount)) } ?: stringResource(R.string.saisir_le_ticket_reel), detail = gap?.let { verdict(it) } ?: stringResource(R.string.facultatif_pour_ajuster_les_prix),
            detailColor = gap?.let { if (it < 0.5) Theme.palette.success else Theme.palette.tomatoInk } ?: Theme.palette.muted,
            leading = { FoodImage("ticket", 44.dp) },
        ) { RowChevron() }
    }
    if (open) MarketSheet({ open = false }) { ReceiptContent(plan, receipt, estimated, budget, data.portions) { actions.recordReceipt(plan.plan.id, it) } }
}

/** Saisie du ticket sur un pavé de caisse : le montant s'imprime, l'écart avec l'estimation se lit aussitôt (`ReceiptSheet`). */
@Composable
private fun ReceiptContent(plan: PlanWithDays, receipt: ReceiptEntity?, estimated: Double, budget: Double, portions: Double, record: (Double) -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    // Centimes tapés, sans séparateur.
    var digits by rememberSaveable { mutableStateOf("") }
    var editing by rememberSaveable { mutableStateOf(false) }
    var sharing by remember { mutableStateOf(false) }
    val typing = receipt == null || editing
    val typed = (digits.toDoubleOrNull() ?: 0.0) / 100
    val shown = if (typing) typed else receipt?.amount ?: 0.0
    val difference = shown - estimated
    SheetPage(stringResource(R.string.ticket_reel_f5d6), footer = {
        if (typing) MarketButton(stringResource(R.string.enregistrer), Modifier.testTag("saveReceipt"), enabled = typed in ReceiptEntity.AMOUNT_RANGE) { record(typed); Haptics.confirm(view); editing = false }
        else {
            MarketButton(stringResource(R.string.partager_mon_ticket), Modifier.testTag("shareReceipt"), icon = "share") { sharing = true }
            MarketButton(stringResource(R.string.corriger_le_montant_5368), Modifier.testTag("editReceipt"), kind = ButtonKind.Calm) { digits = ""; editing = true }
        }
    }) {
        Column(Modifier.receiptPaper(20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            SpreadRow {
                Text(stringResource(R.string.paye_en_caisse), Modifier.padding(end = 8.dp), style = Type.sub(), color = p.muted)
                Text(stringResource(R.string.estime, Format.money(estimated)), style = Type.sub(), color = p.muted)
            }
            FitText(Format.money(shown), Type.display(56), Modifier.padding(top = 16.dp, bottom = 8.dp).testTag("receiptAmount"), color = if (typing && digits.isEmpty()) p.muted.copy(alpha = 0.5f) else p.ink, minScale = 0.4f, textAlign = TextAlign.Center)
            Text(
                if (shown > 0) verdict(difference) else stringResource(R.string.tape_le_total_de_ton_ticket), style = Type.body(FontWeight.Bold), textAlign = TextAlign.Center,
                color = if (shown == 0.0) p.muted else if (difference < 0.5) p.success else p.tomatoInk,
            )
        }
        if (typing) Keypad(digits) { digits = it } else NoteText(stringResource(R.string.les_prix_de_l_app_s_ajustent), Modifier.fillMaxWidth(), align = TextAlign.Center)
    }
    if (sharing && receipt != null) {
        val verdict = verdict(receipt.amount - estimated)
        app.shreddish.ui.share.ShareCardSheet(stringResource(R.string.mon_ticket), listOf({
            app.shreddish.ui.share.ReceiptShareCard(estimated, receipt.amount, budget, verdict, plan.days.sumOf { it.meals.size }, portions, Format.shortRange(plan.days.first().day.day, plan.days.last().day.day))
        }), close = { sharing = false })
    }
}

@Composable
private fun Keypad(digits: String, change: (String) -> Unit) = CapFont(1.3f) {
    val view = rememberHapticView()
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        for (row in listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "00", "0", "⌫").chunked(3)) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            for (key in row) {
                val erase = key == "⌫"
                val base = Modifier.weight(1f)
                Box(
                    (if (erase) base.repeatingTap(stringResource(R.string.effacer)) { change(digits.dropLast(1)) } else base.tap { Haptics.tick(view); change((digits + key).trimStart('0').take(6)) })
                        .cardBackground(22.dp).heightIn(min = 56.dp).testTag(if (erase) "key-delete" else "key-$key"),
                    contentAlignment = Alignment.Center,
                ) { if (erase) Ico("left", 24.dp, tint = Theme.palette.ink) else Text(key, style = Type.display(25, FontWeight.Bold), color = Theme.palette.ink) }
            }
        }
    }
}
