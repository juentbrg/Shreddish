package app.shreddish.ui.market

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.core.view.WindowCompat
import app.shreddish.R
import app.shreddish.ui.FitText
import app.shreddish.ui.FullScreenDialogProperties
import app.shreddish.ui.LocalBottomInset
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.LocalSheetContentHeight
import app.shreddish.ui.LocalSheetDrag
import app.shreddish.ui.LocalSheetStyle
import app.shreddish.ui.SheetContainer
import app.shreddish.ui.SheetDetent
import app.shreddish.ui.Text
import app.shreddish.ui.findActivity
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberTabScrollState
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type

// Pages du marché (spec 035, portage de `Pages.swift`) : en-tête de couleur au bord festonné, contenu en cartes.

/** Largeur de lecture ; `wide` : deux colonnes à partir de 900 dp (`Theme.contentWidth` iOS). */
val ReadableWidth = 640.dp

/** Grande fenêtre (tablette) : barre latérale, le profil y est déjà. */
val LocalSideRail = staticCompositionLocalOf { false }

/** Ouvre le profil depuis l'en-tête d'un onglet. */
val LocalOpenProfile = staticCompositionLocalOf<() -> Unit> { {} }

/** Menu « + » ouvert : son voile papier couvre la page, barre d'état comprise. */
val LocalAddMenuOpen = compositionLocalOf { false }

/** Deux colonnes possibles dans cette fenêtre (barre latérale déduite). */
@Composable
fun isWide(): Boolean = LocalConfiguration.current.screenWidthDp - (if (LocalSideRail.current) RailWidth.value.toInt() else 0) >= 860

/** Colonne de lecture centrée, marges de 20 dp. */
fun Modifier.marketColumn(width: Dp = ReadableWidth) = fillMaxWidth().wrapContentWidth().widthIn(max = width).fillMaxWidth().padding(horizontal = 20.dp)

/** Contenu remonté sur le bloc du dessus ; la hauteur gagnée est rendue à la page. */
fun Modifier.pulledUp(by: Dp) = layout { measurable, constraints ->
    val item = measurable.measure(constraints)
    val shift = by.roundToPx()
    layout(item.width, (item.height - shift).coerceAtLeast(0)) { item.placeRelative(0, -shift) }
}

/** Bord festonné d'une teinte. */
@Composable
fun FieldEdge(tint: Tint, modifier: Modifier = Modifier) = Scallops(tint.soft, modifier)

/**
 * Page racine d'un onglet : défilement, en-tête de couleur sous la barre d'état, contenu en cartes. `overlap` : le contenu remonte
 * de cette hauteur sur le champ de couleur (assiette, balance). `stall` : store rayé au lieu du champ de couleur (Courses).
 * `accessory` : posé juste au-dessus de la barre du bas (panier). `overhang` : l'en-tête déborde sur le contenu (cadran).
 */
@Composable
fun RootPage(
    tint: Tint, modifier: Modifier = Modifier, overlap: Dp = 0.dp, spacing: Dp = 28.dp, width: Dp = ReadableWidth, scroll: ScrollState = rememberTabScrollState(),
    stall: Boolean = false, overhang: Boolean = false, accessory: (@Composable () -> Unit)? = null, header: @Composable ColumnScope.() -> Unit, content: @Composable ColumnScope.() -> Unit,
) {
    var accessoryHeight by remember { mutableIntStateOf(0) }
    val dock = LocalDock.current
    // Courses seules : un autre onglet, en fondu au même moment, n'efface pas le panier ; liste vide, il se replie.
    if (dock != null && stall) SideEffect { dock.accessory = accessory }
    // Barre latérale : l'heure tombe sur le papier, à gauche du store.
    if (stall && !LocalSideRail.current) LightStatusIcons(scroll)
    // Couleur lue au dessin : la page n'est pas recomposée pendant le fondu.
    val field = animateColorAsState(tint.soft, tween(if (reduceMotion()) 0 else 500), label = "field")
    val inset = LocalBottomInset.current
    val density = LocalDensity.current
    // Place du bas (barre, panier, barre de gestes) lue à la mise en page.
    val padding = remember(dock, inset, density, accessory != null, overlap) {
        PagePadding(if (overlap > 0.dp) 0.dp else 14.dp) {
            val basket = if (accessory == null) 0 else dock?.accessoryHeight ?: accessoryHeight
            24.dp + with(density) { basket.toDp() } + pageInset(dock, inset, density)
        }
    }
    Box(modifier.fillMaxSize().background(Theme.palette.paper)) {
        Column(Modifier.fillMaxSize().verticalScroll(scroll)) {
            if (stall) {
                Spacer(Modifier.fillMaxWidth().background(Theme.palette.awning).statusBarsPadding())
                Awning(pitch = 33.dp, height = 28.dp)
                Column(Modifier.marketColumn(width).padding(top = 4.dp), content = header)
            } else {
                Column(Modifier.zIndex(if (overhang) 1f else 0f).fillMaxWidth().drawBehind { drawRect(field.value) }.statusBarsPadding()) {
                    Column(Modifier.marketColumn(width), content = header)
                    Spacer(Modifier.height(overlap))
                }
                Scallops({ field.value })
            }
            Column(
                // Au-dessus de l'en-tête qui déborde : une colonne peut remonter sur le champ (Suivi, grande fenêtre).
                Modifier.zIndex(if (overhang) 2f else 0f).pulledUp(if (overlap > 0.dp) overlap + 16.dp else 0.dp).marketColumn(width)
                    .padding(padding),
                Arrangement.spacedBy(spacing), content = content,
            )
        }
        StatusVeil(scroll)
        // Barre du bas : le panier se pose au-dessus d'elle. Grande fenêtre : au bas de la page.
        if (dock == null) accessory?.let { Box(Modifier.align(Alignment.BottomCenter).padding(bottom = inset).onSizeChanged { size -> accessoryHeight = size.height }) { it() } }
    }
}

/**
 * Blocs du bas d'une page à construire : aucun à l'ouverture, puis un de plus à chaque image ; l'onglet répond sans les attendre. Page
 * rouverte plus bas : tous d'un coup, pour retrouver sa place.
 */
@Composable
fun rememberBuilt(scroll: ScrollState, blocks: Int = 1): State<Int> {
    val built = remember { mutableIntStateOf(if (scroll.value > 0) Int.MAX_VALUE else 0) }
    LaunchedEffect(Unit) {
        withFrameNanos { }
        while (built.intValue < blocks) withFrameNanos { built.intValue++ }
        built.intValue = Int.MAX_VALUE
    }
    return built
}

/** Place de la barre du bas sous une page d'onglet, mesurée ; estimée avant, et sans barre celle de la page. À lire à la mise en page. */
fun pageInset(dock: DockState?, inset: Dp, density: Density): Dp = if (dock == null || dock.barHeight == 0) inset else with(density) { dock.barHeight.toDp() }

/** Marges d'une page dont le bas suit une hauteur mesurée, sans recomposer la page. */
class PagePadding(private val top: Dp, private val bottom: () -> Dp) : PaddingValues {
    override fun calculateLeftPadding(layoutDirection: LayoutDirection) = 0.dp
    override fun calculateRightPadding(layoutDirection: LayoutDirection) = 0.dp
    override fun calculateTopPadding() = top
    override fun calculateBottomPadding() = bottom()
}

/** Heure en blanc sur la toile du store ; selon l'apparence une fois l'en-tête passé ou couvert par le menu « + ». */
@Composable
private fun LightStatusIcons(scroll: ScrollState) {
    val window = LocalContext.current.findActivity()?.window ?: return
    val dark = Theme.palette.isDark
    val threshold = with(LocalDensity.current) { 60.dp.toPx() }
    val past by remember(scroll, threshold) { derivedStateOf { scroll.value > threshold } }
    val hidden = past || LocalAddMenuOpen.current || !LocalPageShown.current
    DisposableEffect(window, hidden, dark) {
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        bars.isAppearanceLightStatusBars = hidden && !dark
        onDispose { bars.isAppearanceLightStatusBars = !dark }
    }
}

/** Voile sous la barre d'état une fois l'en-tête passé : l'heure reste lisible sur le contenu. */
@Composable
fun BoxScope.StatusVeil(scroll: ScrollState) {
    val threshold = with(LocalDensity.current) { 60.dp.toPx() }
    val past by remember(scroll, threshold) { derivedStateOf { scroll.value > threshold } }
    val alpha by animateFloatAsState(if (past) 1f else 0f, tween(200), label = "veil")
    val paper = Theme.palette.paper
    Column(Modifier.align(Alignment.TopCenter).fillMaxWidth().graphicsLayer { this.alpha = alpha }) {
        Spacer(Modifier.fillMaxWidth().background(paper).statusBarsPadding())
        Spacer(Modifier.fillMaxWidth().height(14.dp).background(Brush.verticalGradient(listOf(paper, paper.copy(alpha = 0f)))))
    }
}

/** Titre d'un onglet et ses actions, profil compris. */
@Composable
fun RootTitle(title: String, modifier: Modifier = Modifier, subtitle: String? = null, ink: androidx.compose.ui.graphics.Color = Theme.palette.muted, size: Int = 34, actions: @Composable RowScope.() -> Unit = {}) {
    CapFont(1.6f) {
        Row(modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(Modifier.weight(1f)) {
                FitText(title, Type.display(size), Modifier.semantics { heading() }.testTag("rootTitle"), color = Theme.palette.ink, minScale = 0.45f)
                subtitle?.let { Text(it, style = Type.note(), color = ink) }
            }
            actions()
            if (!LocalSideRail.current) RoundButton(stringResource(R.string.profil_et_reglages), "user", Modifier.testTag("openProfile"), onClick = LocalOpenProfile.current)
        }
    }
}

/**
 * Sous-page : grand titre sur un champ de couleur, dessin posé sur le bord ; retour toujours visible, titre rappelé dans la barre une
 * fois l'en-tête passé. `pinned` : action du bas, sur un voile de papier. `icon` : grand pictogramme à la place du dessin. `hero` :
 * bandeau pleine largeur sous le titre, à la place du bord dentelé.
 */
@Composable
fun SubPage(
    title: String, back: (() -> Unit)?, modifier: Modifier = Modifier, subtitle: String? = null, tint: Tint = Theme.palette.budget, art: String? = null,
    icon: String? = null, hero: (@Composable () -> Unit)? = null, width: Dp = ReadableWidth, spacing: Dp = 20.dp, scroll: ScrollState = rememberScrollState(), actions: @Composable RowScope.() -> Unit = {},
    closeLabel: String? = null, pinned: (@Composable ColumnScope.() -> Unit)? = null, content: @Composable ColumnScope.() -> Unit,
) {
    // Ouverte en feuille : la poignée prend la couleur de l'en-tête tant qu'il est visible.
    LocalSheetStyle.current?.let { sheet ->
        val top by remember(scroll) { derivedStateOf { scroll.value < 20 } }
        LaunchedEffect(top, tint) { sheet.fill(if (top) tint.soft else null) }
        DisposableEffect(Unit) { onDispose { sheet.fill(null) } }
    }
    Box(modifier.fillMaxSize().background(Theme.palette.paper)) {
        var pinnedHeight by remember { mutableIntStateOf(0) }
        Column(Modifier.fillMaxSize().imePadding().verticalScroll(scroll)) {
            val drawn = art != null || icon != null
            Box(Modifier.fillMaxWidth().background(tint.soft)) {
                icon?.let { Box(Modifier.align(Alignment.BottomCenter).marketColumn(width), contentAlignment = Alignment.BottomEnd) { Ico(it, 78.dp, Modifier.offset(x = (-4).dp, y = (-8).dp).sway(), tint = tint.bar) } }
                Column(Modifier.statusBarsPadding().padding(top = 60.dp).marketColumn(width).padding(end = if (drawn) 108.dp else 0.dp, bottom = if (subtitle == null) 14.dp else 18.dp).heightIn(min = if (drawn) 62.dp else 40.dp), Arrangement.spacedBy(7.dp, Alignment.CenterVertically)) {
                    Text(title, Modifier.semantics { heading() }, style = Type.display(34), color = Theme.palette.ink)
                    subtitle?.let { Text(it, style = Type.sub(), color = tint.ink) }
                }
            }
            hero?.invoke()
            Box {
                if (hero == null) FieldEdge(tint)
                // Dessin posé à cheval sur le bord.
                if (art != null) Box(Modifier.marketColumn(width).pulledUp(76.dp).height(104.dp), contentAlignment = Alignment.BottomEnd) {
                    FoodImage(art, 104.dp, Modifier.offset(x = 6.dp).bob())
                }
                Column(
                    Modifier.padding(top = if (hero == null) 16.dp else 0.dp).marketColumn(width).padding(top = if (drawn) 22.dp else 16.dp, bottom = 32.dp + LocalBottomInset.current + with(LocalDensity.current) { pinnedHeight.toDp() }),
                    Arrangement.spacedBy(spacing), content = content,
                )
            }
        }
        PageBar(title, back, scroll, tint, closeLabel = closeLabel, actions = actions)
        pinned?.let { PinnedAction(Modifier.align(Alignment.BottomCenter).onSizeChanged { pinnedHeight = it.height }, width, it) }
    }
}

/** Barre d'une sous-page : retour rond, titre qui apparaît au défilement, actions rondes. */
@Composable
fun BoxScope.PageBar(title: String, back: (() -> Unit)?, scroll: ScrollState, tint: Tint, threshold: Dp = 48.dp, closeLabel: String? = null, actions: @Composable RowScope.() -> Unit = {}) {
    val limit = with(LocalDensity.current) { threshold.toPx() }
    val past by remember(scroll, limit) { derivedStateOf { scroll.value > limit } }
    val shown by animateFloatAsState(if (past) 1f else 0f, tween(200), label = "bar")
    val paper = Theme.palette.paper
    CapFont(1.3f) {
        Column(Modifier.align(Alignment.TopCenter).fillMaxWidth()) {
            Box(Modifier.fillMaxWidth()) {
                Box(Modifier.matchParentSize().graphicsLayer { alpha = shown }.background(paper))
                Row(
                    Modifier.statusBarsPadding().fillMaxWidth().height(56.dp).padding(horizontal = 16.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    if (back != null) RoundButton(closeLabel ?: stringResource(R.string.android_back), if (closeLabel == null) "left" else "x", Modifier.testTag("back"), onClick = back)
                    Box(Modifier.weight(1f).graphicsLayer { alpha = shown }, contentAlignment = Alignment.Center) {
                        if (past) FitText(title, Type.display(17, FontWeight.Bold), color = Theme.palette.ink, minScale = 0.7f, textAlign = TextAlign.Center)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically, content = actions)
                    if (back != null) Spacer(Modifier.size(0.dp))
                }
            }
            Spacer(Modifier.fillMaxWidth().height(12.dp).graphicsLayer { alpha = shown }.background(Brush.verticalGradient(listOf(paper, paper.copy(alpha = 0f)))))
        }
    }
}

/** Action épinglée en bas d'une page, sur un voile de papier. */
@Composable
fun PinnedAction(modifier: Modifier = Modifier, width: Dp = ReadableWidth, content: @Composable ColumnScope.() -> Unit) {
    val paper = Theme.palette.paper
    Column(modifier.fillMaxWidth().background(Brush.verticalGradient(0f to paper.copy(alpha = 0f), 0.35f to paper, 1f to paper)).imePadding()) {
        Column(Modifier.marketColumn(width).padding(top = 18.dp, bottom = 10.dp + LocalBottomInset.current), Arrangement.spacedBy(8.dp), content = content)
    }
}

/** Dessin qui respire : flotte de quelques points ; immobile si les animations sont réduites. */
fun Modifier.bob(distance: Dp = 5.dp): Modifier = composed {
    if (reduceMotion() || !LocalPageShown.current) return@composed Modifier
    val y by rememberInfiniteTransition(label = "bob").animateFloat(0f, 1f, infiniteRepeatable(tween(1900, easing = FastOutSlowInEasing), RepeatMode.Reverse), label = "bob")
    graphicsLayer { translationY = -y * distance.toPx() }
}

/** Dessin qui se balance doucement. */
fun Modifier.sway(): Modifier = composed {
    if (reduceMotion() || !LocalPageShown.current) return@composed Modifier
    val angle by rememberInfiniteTransition(label = "sway").animateFloat(-3f, 3f, infiniteRepeatable(tween(2000, easing = FastOutSlowInEasing), RepeatMode.Reverse), label = "sway")
    graphicsLayer { rotationZ = angle }
}

/** Assiette qui tourne sans fin (attente de l'IA). */
@Composable
fun rememberTurn(period: Int = 9000): () -> Float {
    if (reduceMotion()) return { 0f }
    val turn = rememberInfiniteTransition(label = "turn").animateFloat(0f, 360f, infiniteRepeatable(tween(period, easing = LinearEasing)), label = "turn")
    return { turn.value }
}

// MARK: Feuilles

/**
 * Contenu d'une feuille : titre à gauche, fermer à droite, contenu, action pleine largeur en bas. Haute comme son contenu dans une
 * feuille ajustée (`SheetDetent.FIT`). `closeLabel` : « Annuler » pour une saisie, « Fermer » pour une consultation (lu).
 */
@Composable
fun SheetPage(
    title: String, modifier: Modifier = Modifier, subtitle: String? = null, closeLabel: String = stringResource(R.string.fermer), close: (() -> Unit)? = null,
    spacing: Dp = 16.dp, scroll: ScrollState = rememberScrollState(), footer: (@Composable ColumnScope.() -> Unit)? = null, content: @Composable ColumnScope.() -> Unit,
) {
    val sheetClose = LocalSheetClose.current
    val report = LocalSheetContentHeight.current
    val heights = remember { IntArray(3) }
    fun measured(slot: Int, height: Int) { heights[slot] = height; report?.invoke(heights.sum()) }
    Column(modifier.fillMaxSize().background(Theme.palette.paper)) {
        Column(Modifier.then(LocalSheetDrag.current).onSizeChanged { measured(0, it.height) }.marketColumn().padding(bottom = 2.dp), Arrangement.spacedBy(2.dp)) {
            Row(Modifier.heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(title, Modifier.weight(1f).semantics { heading() }, style = Type.display(26), color = Theme.palette.ink)
                RoundButton(closeLabel, "x", Modifier.testTag("back"), RoundKind.WELL) { (close ?: sheetClose)?.invoke() }
            }
            subtitle?.let { Text(it, style = Type.sub(), color = Theme.palette.muted) }
        }
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(scroll)) {
            Column(Modifier.onSizeChanged { measured(1, it.height) }.marketColumn().padding(top = 14.dp, bottom = 24.dp), Arrangement.spacedBy(spacing), content = content)
        }
        if (footer != null) Column(Modifier.onSizeChanged { measured(2, it.height) }.marketColumn().padding(top = 4.dp, bottom = 12.dp), Arrangement.spacedBy(8.dp), content = footer)
    }
}

/** Feuille ouverte par un écran : fenêtre à part, voile, poignée ; `dismiss` après l'animation de sortie. */
@Composable
fun MarketSheet(dismiss: () -> Unit, tall: Boolean = false, content: @Composable () -> Unit) {
    androidx.compose.ui.window.Dialog(dismiss, FullScreenDialogProperties) { SheetContainer(if (tall) SheetDetent.LARGE else SheetDetent.FIT, dismiss, content) }
}

/** Confirmation : une seule forme dans toute l'app. Dessin, question, conséquence, deux boutons. */
@Composable
fun ConfirmSheet(
    glyph: Glyph, title: String, message: String, dismiss: () -> Unit, confirm: String? = null, kind: ButtonKind = ButtonKind.Primary,
    cancel: String? = stringResource(R.string.annuler), tint: Tint = Theme.palette.action, tag: String? = null, messageTag: String? = null, onCancel: () -> Unit = {}, action: () -> Unit = {},
) = MarketSheet(dismiss) { ConfirmPage(glyph, title, message, dismiss, confirm, kind, cancel, tint, tag, messageTag, onCancel, action) }

/** Contenu d'une confirmation, posé dans une feuille déjà ouverte (recalcul après une pesée). */
@Composable
fun ConfirmPage(
    glyph: Glyph, title: String, message: String, dismiss: () -> Unit, confirm: String? = null, kind: ButtonKind = ButtonKind.Primary,
    cancel: String? = stringResource(R.string.annuler), tint: Tint = Theme.palette.action, tag: String? = null, messageTag: String? = null, onCancel: () -> Unit = {}, action: () -> Unit = {},
) {
    val close = LocalSheetClose.current ?: dismiss
    val report = LocalSheetContentHeight.current
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Column(Modifier.onSizeChanged { report?.invoke(it.height) }.marketColumn().padding(top = 16.dp, bottom = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.size(128.dp).background(tint.soft, CircleShape), contentAlignment = Alignment.Center) {
                when (glyph) {
                    is Glyph.Food -> FoodImage(glyph.name, 86.dp, Modifier.bob())
                    is Glyph.Icon -> CapFont(1f) { Ico(glyph.name, 58.dp, tint = tint.ink) }
                }
            }
            Text(title, Modifier.padding(top = 18.dp).semantics { heading() }, style = Type.display(29), color = Theme.palette.ink, textAlign = TextAlign.Center)
            Text(message, Modifier.padding(top = 10.dp, bottom = 22.dp).padding(horizontal = 8.dp).then(messageTag?.let { Modifier.testTag(it) } ?: Modifier), style = Type.body(), color = Theme.palette.muted, textAlign = TextAlign.Center)
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                confirm?.let { MarketButton(it, tag?.let { t -> Modifier.testTag(t) } ?: Modifier, kind = kind) { action(); close() } }
                cancel?.let { MarketButton(it, Modifier.testTag("cancelConfirm"), kind = ButtonKind.Calm) { onCancel(); close() } }
            }
        }
    }
}

/** État vide : assiette ou dessin, titre, phrase, action. */
@Composable
fun EmptyPlate(title: String, message: String, modifier: Modifier = Modifier, arts: List<String> = emptyList(), actions: @Composable ColumnScope.() -> Unit = {}) {
    Column(modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        StillPlate(arrange(arts), 210.dp, Modifier.bob())
        Text(title, Modifier.padding(top = 26.dp).semantics { heading() }, style = Type.display(30), color = Theme.palette.ink, textAlign = TextAlign.Center)
        Text(message, Modifier.padding(top = 8.dp, bottom = 20.dp), style = Type.body(), color = Theme.palette.muted, textAlign = TextAlign.Center)
        actions()
    }
}

/** Déborde des marges de la page ou de la feuille (rangée ou règle bord à bord). */
fun Modifier.bleed(margin: Dp = 20.dp) = layout { measurable, constraints ->
    val extra = margin.roundToPx()
    val item = measurable.measure(constraints.copy(minWidth = constraints.maxWidth + 2 * extra, maxWidth = constraints.maxWidth + 2 * extra))
    layout(constraints.maxWidth, item.height) { item.place(-extra, 0) }
}
