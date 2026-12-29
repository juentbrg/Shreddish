package app.shreddish.ui.market

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import app.shreddish.ui.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ui.FitText
import app.shreddish.ui.Haptics
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Palette
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import kotlinx.coroutines.delay

/** Onglets de l'app (portage de `Navigation.swift`, spec 035) ; le profil s'ouvre depuis l'avatar de chaque onglet. */
enum class Tab(val label: Int, val icon: String, val tag: String) {
    MEALS(R.string.repas_12ab, "fork", "tab-meals"),
    SHOPPING(R.string.courses, "basket", "tab-shopping"),
    RECIPES(R.string.recettes, "book", "tab-recipes"),
    TRACKING(R.string.suivi, "chart", "tab-tracking"),
}

/** Place prise par la barre du bas, marge comprise. */
val TabBarInset = 74.dp

/** Barre flottante : quatre onglets, pastille qui glisse, bouton rond « + ». */
@Composable
fun MarketTabBar(selected: Tab, select: (Tab) -> Unit, add: () -> Unit, modifier: Modifier = Modifier) = CapFont(1.3f) {
    val reduce = reduceMotion()
    val shown by animateFloatAsState(selected.ordinal.toFloat(), if (reduce) tween(0) else spring(dampingRatio = 0.7f, stiffness = 200f), label = "tab")
    Row(modifier.padding(horizontal = 14.dp).testTag("tabBar"), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        BoxWithConstraints(Modifier.weight(1f, fill = false).widthIn(max = 440.dp).fillMaxWidth().height(64.dp).floatingBackground(32.dp).padding(5.dp)) {
            val cell = maxWidth / Tab.entries.size
            Box(Modifier.graphicsLayer { translationX = cell.toPx() * shown }.size(cell, 54.dp).background(Theme.palette.accent, CircleShape))
            Row { Tab.entries.forEach { TabCell(it, it == selected, Modifier.weight(1f).height(54.dp), 2.dp) { select(it) } } }
        }
        AddButton(64.dp, add)
    }
}

@Composable
private fun TabCell(tab: Tab, isOn: Boolean, modifier: Modifier, spacing: Dp, onClick: () -> Unit) {
    val view = rememberHapticView()
    val interaction = remember { MutableInteractionSource() }
    val color = if (isOn) Theme.palette.onAccent else Theme.palette.muted
    Column(
        modifier.springPress(interaction).selectable(isOn, interaction, null, role = Role.Tab) { if (!isOn) Haptics.tick(view); onClick() }.testTag(tab.tag),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(spacing, Alignment.CenterVertically),
    ) {
        CapFont(1f) { Ico(tab.icon, 22.dp, tint = color) }
        FitText(stringResource(tab.label), Type.caption(FontWeight.SemiBold).copy(fontSize = androidx.compose.ui.unit.TextUnit(11f, androidx.compose.ui.unit.TextUnitType.Sp)), Modifier.padding(horizontal = 3.dp), color = color, minScale = 0.6f)
    }
}

/** Bouton « + » : ouvre pesée, eau, écart, planification, recette. */
@Composable
private fun AddButton(side: Dp, onClick: () -> Unit) = Box(
    Modifier.tap(label = stringResource(R.string.ajouter_87c5), onClick = onClick).testTag("addMenu").size(side).floatingBackground(side / 2, Theme.palette.ink),
    contentAlignment = Alignment.Center,
) { CapFont(1f) { Ico("plus", 26.dp, tint = Theme.palette.paper) } }

/** Place prise par la barre latérale, marges comprises. */
val RailWidth = 134.dp

/** Barre latérale des grandes fenêtres : onglets, « + », profil. */
@Composable
fun MarketSideRail(selected: Tab, select: (Tab) -> Unit, add: () -> Unit, profile: () -> Unit, modifier: Modifier = Modifier) = CapFont(1.3f) {
    val shown by animateFloatAsState(selected.ordinal.toFloat(), if (reduceMotion()) tween(0) else spring(dampingRatio = 0.7f, stiffness = 200f), label = "rail")
    Column(
        modifier.fillMaxHeight().statusBarsPadding().navigationBarsPadding().padding(start = 20.dp, end = 14.dp).padding(vertical = 16.dp).width(100.dp).floatingBackground(46.dp).padding(12.dp).testTag("tabBar"),
        verticalArrangement = Arrangement.spacedBy(10.dp), horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
            Box(Modifier.graphicsLayer { translationY = 90.dp.toPx() * shown }.fillMaxWidth().height(80.dp).background(Theme.palette.accent, RoundedCornerShape(34.dp)))
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) { Tab.entries.forEach { TabCell(it, it == selected, Modifier.fillMaxWidth().height(80.dp), 6.dp) { select(it) } } }
        }
        AddButton(76.dp, add)
        Box(
            Modifier.tap(label = stringResource(R.string.profil_et_reglages), onClick = profile).testTag("openProfile").size(76.dp, 64.dp).background(Theme.palette.well, RoundedCornerShape(30.dp)),
            contentAlignment = Alignment.Center,
        ) { Ico("user", 24.dp, tint = Theme.palette.ink) }
    }
}

/** Saisie demandée par le bouton « + ». */
enum class QuickAction(val label: Int, val art: String, val tint: (Palette) -> Tint) {
    RECIPE(R.string.recette, "toque", { it.leaf }),
    PLAN(R.string.planifier, "panier", { it.budget }),
    WEIGH(R.string.pesee, "balance", { it.action }),
    WATER(R.string.verre_d_eau, "eau", { it.fat }),
    EXTRA(R.string.ecart, "chocolat", { it.protein }),
}

/** Menu du bouton « + » : pastilles colorées qui montent une à une. */
@Composable
fun AddMenu(actions: List<QuickAction>, dismiss: () -> Unit, run: (QuickAction) -> Unit) = CapFont(1.6f) {
    val reduce = reduceMotion()
    val rail = LocalSideRail.current
    val view = rememberHapticView()
    var isOpen by remember { mutableStateOf(false) }
    var closing by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { isOpen = true; Haptics.tick(view) }
    LaunchedEffect(closing) { if (closing) { isOpen = false; delay(if (reduce) 0 else 220); dismiss() } }
    BackHandler { closing = true }
    val veil by animateFloatAsState(if (isOpen) 0.92f else 0f, tween(if (reduce) 0 else 200), label = "veil")
    Box(Modifier.fillMaxSize(), contentAlignment = if (rail) Alignment.BottomStart else Alignment.BottomEnd) {
        Box(Modifier.fillMaxSize().graphicsLayer { alpha = veil }.background(Theme.palette.paper).clickable(remember { MutableInteractionSource() }, null) { closing = true })
        Column(
            Modifier.verticalScroll(rememberScrollState(), reverseScrolling = true).navigationBarsPadding().statusBarsPadding()
                .padding(start = if (rail) 32.dp else 14.dp, end = 14.dp, bottom = if (rail) 96.dp else 10.dp),
            horizontalAlignment = if (rail) Alignment.Start else Alignment.End, verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            actions.forEachIndexed { index, action ->
                val tint = action.tint(Theme.palette)
                // Départ décalé : du bas vers le haut.
                var started by remember { mutableStateOf(reduce) }
                LaunchedEffect(Unit) { delay((actions.size - 1 - index) * 45L); started = true }
                val shown by animateFloatAsState(
                    if (isOpen && started) 1f else 0f,
                    if (reduce) tween(0) else if (isOpen) spring(dampingRatio = 0.65f, stiffness = 260f) else tween(160), label = "rise",
                )
                Row(
                    Modifier.graphicsLayer { alpha = shown.coerceIn(0f, 1f); translationY = (1 - shown) * 60.dp.toPx() }
                        .tap { closing = true; run(action) }.testTag("add-${action.name.lowercase()}")
                        .background(tint.soft, CircleShape).heightIn(min = 76.dp).padding(start = 24.dp, end = 10.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    Text(stringResource(action.label), style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink)
                    Box(Modifier.size(56.dp).background(tint.bar.copy(alpha = 0.3f), CircleShape), contentAlignment = Alignment.Center) { FoodImage(action.art, 42.dp) }
                }
            }
            val turn by animateFloatAsState(if (isOpen) 45f else 0f, if (reduce) tween(0) else spring(dampingRatio = 0.7f, stiffness = 300f), label = "turn")
            Box(
                Modifier.padding(top = 10.dp).tap(label = stringResource(R.string.fermer)) { closing = true }.testTag("closeAddMenu").size(64.dp).background(Theme.palette.ink, CircleShape),
                contentAlignment = Alignment.Center,
            ) { Box(Modifier.graphicsLayer { rotationZ = turn }) { CapFont(1f) { Ico("plus", 26.dp, tint = Theme.palette.paper) } } }
        }
    }
}

/** Mot bref en haut de l'écran, qui s'efface seul (« Un verre ajouté, 250 ml »). */
@Composable
fun ToastView(text: String, modifier: Modifier = Modifier) = Text(
    text, modifier.padding(horizontal = 40.dp).padding(top = 8.dp).floatingBackground(26.dp, Theme.palette.ink).padding(horizontal = 22.dp, vertical = 14.dp)
        .semantics { liveRegion = LiveRegionMode.Polite }.testTag("toast"),
    style = Type.body(FontWeight.SemiBold), color = Theme.palette.paper, textAlign = TextAlign.Center,
)
