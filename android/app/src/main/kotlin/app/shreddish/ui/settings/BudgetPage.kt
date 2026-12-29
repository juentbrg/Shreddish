package app.shreddish.ui.settings

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.BudgetHack
import app.shreddish.core.FoodArt
import app.shreddish.core.PriceLevel
import app.shreddish.core.ShoppingHabits
import app.shreddish.data.PreferencesEntity
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import kotlin.math.ceil
import kotlin.math.roundToInt

private val TOLERANCES = listOf(0.0, 0.05, 0.10, 0.15, 0.20)

/** Réponses des astuces d'achat, habitudes et niveau des prix, lus et changés par la page Budget. */
class BudgetControls(
    val level: PriceLevel, val resetPrices: () -> Unit, val habits: ShoppingHabits, val setHabits: (ShoppingHabits) -> Unit,
    val hacks: Map<String, Boolean>, val decideHack: (String, Boolean) -> Unit,
)

/** Budget : montant par semaine et par portion, plafond (FR-201, FR-202), magasin et gamme (spec 024), astuces (spec 027). */
@Composable
fun BudgetPage(preferences: PreferencesEntity, save: (PreferencesEntity) -> Unit, controls: BudgetControls, minimum: Double?, portions: Double, back: () -> Unit) {
    val p = preferences
    val settings = p.settings()
    val habits = controls.habits
    SubPage(stringResource(R.string.budget_7aeb), back, spacing = 28.dp) {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            BudgetAmountCard(p, save, controls.level)
            // Minimum du foyer comparé au plafond du foyer, montré par portion comme le budget saisi.
            if (minimum != null && settings.budgetCeiling(7, portions) < minimum) NoticeCard(
                stringResource(R.string.minimum_estime_pour_tes_cibles_environ_par, Format.money(minimum / maxOf(portions, 1.0), whole = true)), Modifier.testTag("budgetFloorNote"), icon = "alert",
            )
            MarketCard(spacing = 12.dp) {
                Text(stringResource(R.string.depassement_tolere), style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
                SegmentBar(TOLERANCES.map { Segment(it, if (it == 0.0) "=" else "+" + Format.percent(it), "tolerance-${(it * 100).roundToInt()}") }, p.tolerance, Modifier.testTag("budgetTolerance")) { save(p.copy(tolerance = it)) }
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    // Budget du foyer : le montant saisi vaut pour une portion, le total suit le nombre de portions (2026-12-15).
                    NoteText(
                        if (portions > 1) stringResource(R.string.pour_ton_foyer_de_budget_de_par, Format.portion(portions), Format.money(settings.budget(7, portions)), Format.money(settings.budgetCeiling(7, portions)))
                        else stringResource(R.string.montant_pour_une_personne_si_ton_foyer),
                        Modifier.testTag("budgetHouseholdNote"),
                    )
                    NoteText(stringResource(R.string.paquets_entiers_une_semaine_peut_depasser_la))
                }
            }
        }
        PageSection(stringResource(R.string.magasin)) {
            RowCard {
                OptionRow(stringResource(R.string.hyper_ou_supermarche), habits.store == ShoppingHabits.Store.SUPERMARKET, Modifier.testTag("store-supermarket"), stringResource(R.string.prix_moyens)) { controls.setHabits(habits.copy(store = ShoppingHabits.Store.SUPERMARKET)) }
                OptionRow(stringResource(R.string.proximite_centre_ville), habits.store == ShoppingHabits.Store.CONVENIENCE, Modifier.testTag("store-convenience"), stringResource(R.string.environ_8)) { controls.setHabits(habits.copy(store = ShoppingHabits.Store.CONVENIENCE)) }
            }
        }
        PageSection(stringResource(R.string.gamme)) {
            RowCard {
                OptionRow(stringResource(R.string.premier_prix_marque_du_magasin), habits.range == ShoppingHabits.Range.BUDGET, Modifier.testTag("range-budget"), stringResource(R.string.environ_9)) { controls.setHabits(habits.copy(range = ShoppingHabits.Range.BUDGET)) }
                OptionRow(stringResource(R.string.un_peu_de_tout), habits.range == ShoppingHabits.Range.MIXED, Modifier.testTag("range-mixed"), stringResource(R.string.prix_moyens)) { controls.setHabits(habits.copy(range = ShoppingHabits.Range.MIXED)) }
                OptionRow(stringResource(R.string.grandes_marques), habits.range == ShoppingHabits.Range.BRANDS, Modifier.testTag("range-brands"), stringResource(R.string.environ_28)) { controls.setHabits(habits.copy(range = ShoppingHabits.Range.BRANDS)) }
            }
        }
        // Mêmes réponses que la carte des courses (FR-2715).
        PageSection(stringResource(R.string.astuces_pour_payer_moins)) {
            RowCard {
                for (hack in BudgetHack.available()) {
                    val on = controls.hacks[hack.id] == true
                    OptionRow(HackText.title(hack), on, Modifier.testTag("hack-${hack.id}"), HackText.detail(hack), leading = { FoodImage(remember(hack.id) { FoodArt.art(hack.label) }, 42.dp) }) { controls.decideHack(hack.id, !on) }
                }
            }
            SideNote(stringResource(R.string.proposees_jamais_imposees_les_repas_n_en))
        }
        PriceOrigin(controls.level, controls.resetPrices)
    }
}

/** Moyennes France, niveau de la région, ou recalage sur les tickets (automatique, discret ; spec 024). */
@Composable
private fun PriceOrigin(level: PriceLevel, reset: () -> Unit) {
    if (level.isCalibrated) SoftCard(Theme.palette.leaf, spacing = 12.dp) {
        Text(pluralStringResource(R.plurals.prix_ajustes_a_tes_derniers_tickets_de, level.receiptCount, level.receiptCount, Format.percent(level.adjustmentPercent / 100.0, signed = true)), style = Type.body(FontWeight.SemiBold), color = Theme.palette.leaf.ink)
        MarketButton(stringResource(R.string.revenir_aux_prix_moyens), Modifier.testTag("resetPriceCalibration"), kind = ButtonKind.Card, small = true, hugging = true, onClick = reset)
    }
    // Aucune incitation à saisir des tickets : recalage silencieux, seulement s'ils ont été saisis.
    else SideNote(stringResource(if (level.region.baseFactor != 1.0) R.string.prix_moyens_releves_en_france_open_prices_00fa else R.string.prix_moyens_releves_en_france_open_prices_c90a))
}

/** Budget dans les bornes d'une portion, quel que soit le foyer (2026-12-15) ; sous le minimum du pays, remonté (FR-2409). */
@Composable
internal fun rememberBudget(p: PreferencesEntity, save: (PreferencesEntity) -> Unit, level: PriceLevel): Pair<ClosedFloatingPointRange<Double>, (Double) -> Unit> {
    val range = level.budgetRange(1.0)
    LaunchedEffect(range.start) { if (p.weeklyBudget < range.start) save(p.copy(weeklyBudget = range.start)) }
    return range to { save(p.copy(weeklyBudget = Math.rint(it).coerceIn(range))) }
}

/** Montant de la semaine : à taper, à glisser, ou en raccourcis ; la pile de pièces suit. */
@Composable
private fun BudgetAmountCard(p: PreferencesEntity, save: (PreferencesEntity) -> Unit, level: PriceLevel) {
    val (range, set) = rememberBudget(p, save, level)
    MarketCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(Modifier.weight(1f)) {
                NoteText(stringResource(R.string.par_semaine_et_par_portion_a880))
                BudgetField(p.weeklyBudget, level, range, 46) { save(p.copy(weeklyBudget = it)) }
                NoteText(stringResource(R.string.plafond_c5cb, Format.money(p.budgetCeilingPerPortion)))
            }
            CoinStack((p.weeklyBudget - range.start) / (range.endInclusive - range.start).coerceAtLeast(1.0))
        }
        MarketSlider(p.weeklyBudget, range, 1.0, stringResource(R.string.budget_7aeb), { Format.money(it) }, Modifier.testTag("budgetSlider"), onChange = set)
        SpreadRow(Modifier.clearAndSetSemantics {}) { NoteText(Format.money(range.start, whole = true)); NoteText(Format.money(range.endInclusive, whole = true)) }
    }
    val view = rememberHapticView()
    EvenRow(spacing = 6.dp, stackFrom = 9f) {
        for (preset in level.budgetPresets(1.0)) {
            val on = p.weeklyBudget == preset
            Box(
                Modifier.tap { Haptics.tick(view); set(preset) }.semantics { selected = on }.testTag("budgetPreset-${preset.toInt()}")
                    .then(if (on) Modifier.background(Theme.palette.ink, CircleShape) else Modifier.cardBackground(22.dp)).heightIn(min = 44.dp).padding(horizontal = 4.dp),
                contentAlignment = Alignment.Center,
            ) { FitText(Format.money(preset, whole = true), Type.sub(FontWeight.Bold), color = if (on) Theme.palette.paper else Theme.palette.ink, minScale = 0.5f, textAlign = TextAlign.Center) }
        }
    }
}

/** Grand montant à taper, symbole placé comme dans les montants de la langue (« €60 », « 60 € »). Hors bornes : pas enregistré. */
@Composable
internal fun BudgetField(value: Double, level: PriceLevel, range: ClosedFloatingPointRange<Double>, size: Int, save: (Double) -> Unit) = CapFont(1.5f) {
    var text by remember(value) { mutableStateOf(Format.number(value, 2)) }
    val style = Type.display(size).copy(color = Theme.palette.ink)
    val symbol = java.util.Currency.getInstance(level.region.currency).getSymbol(java.util.Locale.getDefault())
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        if (Format.currencyLeads) Text(symbol, Modifier.alignByBaseline().clearAndSetSemantics {}, style = style)
        PlainField(text, { text = it; Format.parse(it)?.let { amount -> if (amount in range) save(amount) } }, "60",
            Modifier.width(numberWidth(text.ifEmpty { "60" }, style)).alignByBaseline().onFocusChanged { if (!it.isFocused) text = Format.number(value, 2) }.testTag("weeklyBudget"),
            style, number = true, label = stringResource(R.string.budget_7aeb))
        if (!Format.currencyLeads) Text(symbol, Modifier.alignByBaseline().clearAndSetSemantics {}, style = style)
    }
}

/** Pièces empilées, une de plus à chaque cran du budget. */
@Composable
private fun CoinStack(share: Double) {
    val count = 5 + (share.coerceIn(0.0, 1.0) * 7).roundToInt()
    val shown by animateFloatAsState(count.toFloat(), if (reduceMotion()) snap() else spring(dampingRatio = 0.6f, stiffness = 260f), label = "coins")
    Canvas(Modifier.size(76.dp, 118.dp).clearAndSetSemantics {}) {
        val coin = Size(62.dp.toPx(), 16.dp.toPx())
        val round = CornerRadius(8.dp.toPx())
        for (index in 0 until ceil(shown).toInt()) {
            val part = (shown - index).coerceIn(0f, 1f)
            val at = Offset((size.width - coin.width) / 2 + (if (index % 2 == 0) -2 else 2).dp.toPx(), size.height - coin.height - index * 9.dp.toPx() - (1 - part) * 18.dp.toPx())
            drawRoundRect(Color(0xFFE0A020), at, coin, round, alpha = part)
            drawRoundRect(Color(0xFFB57A10), at + Offset(1.dp.toPx(), 1.dp.toPx()), Size(coin.width - 2.dp.toPx(), coin.height - 2.dp.toPx()), round, Stroke(2.dp.toPx()), alpha = part)
        }
    }
}
