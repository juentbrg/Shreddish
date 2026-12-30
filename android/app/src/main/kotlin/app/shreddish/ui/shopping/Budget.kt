package app.shreddish.ui.shopping

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.BudgetStanding
import app.shreddish.core.ShoppingSummary
import app.shreddish.data.PreferencesEntity
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.RollingText
import app.shreddish.ui.Text
import app.shreddish.ui.market.*
import app.shreddish.ui.meal.FrancePriceNote
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type

/**
 * Ticket de tête des courses : total estimé, face au budget ; détail à dérouler (`ShoppingBudgetCard`, specs 013, 018, 035). `reduce` :
 * au-dessus du plafond, repas à remplacer par des moins chers.
 */
@Composable
internal fun BudgetCard(summary: ShoppingSummary, preferences: PreferencesEntity?, days: Int, portions: Double, stamped: Boolean, busy: Boolean = false, reduce: (() -> Unit)? = null) {
    var open by rememberSaveable { mutableStateOf(false) }
    val turn by animateFloatAsState(if (open) 180f else 0f, tween(if (reduceMotion()) 0 else 350), label = "chevron")
    val p = Theme.palette
    Box {
        Column(Modifier.receiptPaper().animateContentSize(tween(if (reduceMotion()) 0 else 350))) {
            Column(Modifier.tap(pressed = 0.98f) { open = !open }.testTag("openCostDetails"), Arrangement.spacedBy(2.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.estime_en_caisse), Modifier.weight(1f).padding(end = 8.dp), style = Type.sub(), color = p.muted)
                    Ico("down", 20.dp, Modifier.graphicsLayer { rotationZ = turn; alpha = if (stamped) 0f else 1f }, tint = p.muted, label = if (open) stringResource(R.string.replie_le_detail) else stringResource(R.string.deroule_le_detail))
                }
                SpreadRow(center = true) {
                    RollingText(Format.cost(summary.checkoutEur), Type.display(40).copy(color = p.ink), Modifier.padding(end = 8.dp).testTag("weekCost"))
                    preferences?.let { BudgetBadge(summary.checkoutEur, it, days, portions, summary.keptEur) }
                }
            }
            preferences?.let { prefs ->
                Box(Modifier.padding(top = 6.dp)) { BudgetBar(summary, prefs, days, portions) }
                // Repères de la barre : trait du budget, trait du plafond. Foyer de plusieurs portions : total du foyer, avec le
                // nombre de portions (2026-12-15).
                val total = Format.money(budget(prefs, days, portions), whole = true)
                val ceiling = Format.money(budget(prefs, days, portions) * (1 + prefs.tolerance), whole = true)
                SpreadRow(Modifier.padding(top = 4.dp).semantics(mergeDescendants = true) {}.testTag("budgetLegend")) {
                    Text(strong(if (portions > 1) stringResource(R.string.budget_pour, total, Format.portion(portions)) else stringResource(R.string.budget_655f, total), total), Modifier.padding(end = 12.dp), style = Type.note(), color = p.muted)
                    Text(strong(stringResource(R.string.plafond_c5cb, ceiling), ceiling), style = Type.note(), color = p.muted)
                }
            }
            FrancePriceNote(Modifier.padding(top = 8.dp))
            reduce?.let { MarketButton(stringResource(R.string.reduire_le_cout), Modifier.padding(top = 12.dp).testTag("reduceCostShopping"), icon = "swap", kind = ButtonKind.Tinted(p.action), small = true, enabled = !busy, onClick = it) }
            if (open) Column(verticalArrangement = Arrangement.spacedBy(9.dp)) {
                DashedLine(Modifier.padding(vertical = 8.dp))
                CostLine(stringResource(R.string.repas_de_la_semaine), summary.weekCostEur)
                // Barre claire : le stock pour la suite.
                if (summary.keptEur >= 0.5) CostLine(stringResource(R.string.en_reserve_pour_la_suite_a061), summary.keptEur, Modifier.testTag("budgetLegendStock"))
                if (summary.wastedEur >= 0.5) CostLine(stringResource(R.string.dont_restes_a_finir_vite_paquets_entames), summary.wastedEur, color = Theme.palette.tomatoInk)
                NoteText(stringResource(R.string.prix_moyens_en_france_paquets_entiers_coche), Modifier.padding(top = 2.dp))
            }
        }
        // Sous « Estimé en caisse », à hauteur du montant, même en grande police.
        if (stamped) ValidatedStamp(Modifier.align(Alignment.TopEnd).padding(top = 14.dp + with(LocalDensity.current) { Type.sub().lineHeight.toDp() }, end = 4.dp))
    }
}

/** Montant en gras dans sa phrase. */
@Composable
private fun strong(text: String, amount: String) = buildAnnotatedString {
    append(text)
    val at = text.indexOf(amount)
    if (at >= 0) addStyle(SpanStyle(color = Theme.palette.ink, fontWeight = FontWeight.Bold), at, at + amount.length)
}

@Composable
private fun CostLine(title: String, amount: Double, modifier: Modifier = Modifier, color: Color = Theme.palette.ink) = Row(modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
    Text(title, Modifier.weight(1f), style = Type.sub(), color = color)
    Text(Format.cost(amount), style = Type.sub(FontWeight.Bold), color = color)
}

/** Tampon « Validé », qui tombe sur le ticket à la validation. */
@Composable
private fun ValidatedStamp(modifier: Modifier) {
    val reduce = reduceMotion()
    val fall = remember { Animatable(if (reduce) 1f else 0f) }
    val view = rememberHapticView()
    LaunchedEffect(Unit) { if (fall.value < 1f) { fall.animateTo(1f, spring(dampingRatio = 0.65f, stiffness = 320f)) { }; Haptics.confirm(view) } }
    val p = Theme.palette
    CapFont(1.3f) {
        Text(
            stringResource(R.string.valide),
            modifier.graphicsLayer { rotationZ = -11f; val s = 2.4f - 1.4f * fall.value; scaleX = s; scaleY = s; alpha = (fall.value * 2).coerceIn(0f, 1f) }
                .background(p.card.copy(alpha = 0.85f), RoundedCornerShape(15.dp)).border(4.5.dp, p.leaf.bar, RoundedCornerShape(15.dp)).padding(horizontal = 15.dp, vertical = 5.dp).clearAndSetSemantics { },
            style = Type.display(30), color = p.leaf.bar,
        )
    }
}

/** Budget du foyer pour la période : budget saisi par portion × portions, au prorata (2026-12-15). */
internal fun budget(p: PreferencesEntity, days: Int, portions: Double) = p.settings().budget(days, portions)

/**
 * Position du coût face au budget et à la tolérance (`BudgetStatus` iOS). `stock` : restes gardés pour la suite compris
 * dans le coût (euros France), 0 si le budget porte sur le mangé ; dépassement qu'ils expliquent seuls : ambre (FR-2723).
 */
internal class BudgetState(franceCost: Double, preferences: PreferencesEntity, days: Int, portions: Double, stock: Double) {
    private val cost = Format.level.local(franceCost)
    /** Budget et plafond du foyer pour la période, devise locale. */
    val budget = budget(preferences, days, portions)
    val ceiling = budget * (1 + preferences.tolerance)
    val standing = BudgetStanding.of(cost, Format.level.local(franceCost - stock), budget, ceiling)
    val inBudget = standing == BudgetStanding.IN_BUDGET
    val stockOverCeiling = standing == BudgetStanding.STOCK_OVER_CEILING
    val over = standing == BudgetStanding.OVER_CEILING

    /** Vert, ambre (tolérance, stock) ou rouge (au-delà du plafond). */
    val tint: Tint @Composable get() = if (inBudget) Theme.palette.leaf else if (over) Theme.palette.action else Theme.palette.budget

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
    Tag(state.text(), tint = state.tint)
}

/** Position face au budget en texte gras coloré (carte semaine, `BudgetStatus.text` iOS). */
@Composable
fun BudgetStatusText(franceCost: Double, preferences: PreferencesEntity, days: Int, portions: Double, stock: Double = 0.0) {
    val state = BudgetState(franceCost, preferences, days, portions, stock)
    Text(state.text(), style = Type.note(FontWeight.Bold), color = state.tint.ink)
}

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

/**
 * Coût face au budget : zone du budget, tolérance colorée, repères du budget et de la fin de tolérance, dépassés par la
 * barre au-delà ; plein : mangé, clair : stock (`BudgetBar`).
 */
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
    val reduce = reduceMotion()
    var shown by remember { mutableStateOf(reduce) }
    LaunchedEffect(Unit) { shown = true }
    val grow by animateFloatAsState(if (shown) 1f else 0f, tween(if (reduce) 0 else 700), label = "budget")
    val line = Theme.palette.line
    val wheat = Theme.palette.wheat
    val ink = Theme.palette.ink
    val wheatInk = Theme.palette.wheatInk
    val card = Theme.palette.card
    Canvas(Modifier.padding(top = 13.dp, bottom = 7.dp).fillMaxWidth().height(10.dp)) {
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
            val stroke = 3f * density
            drawRect(card, topLeft = Offset(x - stroke, -6f * density), size = Size(stroke * 2, h + 12f * density))
            drawRect(color, topLeft = Offset(x - stroke / 2, -6f * density), size = Size(stroke, h + 12f * density))
        }
        marker(budget, ink)
        if (ceiling > budget + 0.5) marker(ceiling, wheatInk)
    }
}
