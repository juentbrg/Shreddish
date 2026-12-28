package app.shreddish.ui

import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import kotlinx.coroutines.launch
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBackIos
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.shreddish.R
import app.shreddish.ui.theme.Display
import app.shreddish.ui.theme.Theme

/**
 * Habillage iOS de l'app : grand titre qui se replie en titre centré au défilement, boutons ronds de barre d'outils,
 * contrôles (segmenté, compteur, interrupteur) et barre d'onglets flottante, comme l'app iOS (iOS 26).
 */
val LargeTitleStyle = TextStyle(fontFamily = Display, fontWeight = FontWeight.ExtraBold, fontSize = 34.sp, lineHeight = 40.sp)

/** Thème sombre : papier foncé. */
@Composable
fun isDarkPalette() = Theme.palette.paper.luminance() < 0.5f

/** Action destructrice d'une alerte (`role: .destructive` iOS) : rouge système, clair ou sombre. */
@Composable
fun destructiveColor() = if (isDarkPalette()) Color(0xFFFF453A) else Color(0xFFFF3B30)

/** Piste des contrôles (segmenté, compteur, interrupteur éteint) : gris système sur la carte. */
@Composable
fun controlTrack() = if (isDarkPalette()) Color(0xFF3A3D3B) else Color(0xFFE9E7E2)

/** Bouton rond de barre d'outils (fond carte, liseré léger). */
@Composable
fun CircleButton(icon: ImageVector, label: String?, modifier: Modifier = Modifier, tint: Color = Theme.palette.accent, onClick: () -> Unit) {
    Box(
        modifier.size(44.dp).shadow(3.dp, CircleShape, ambientColor = Color.Black.copy(alpha = 0.08f), spotColor = Color.Black.copy(alpha = 0.08f))
            .background(Theme.palette.card, CircleShape).border(0.5.dp, Theme.palette.line, CircleShape).clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Icon(icon, label, tint = tint, modifier = Modifier.size(22.dp)) }
}

/** Groupe de boutons de barre d'outils dans une même capsule (modifier, enregistrer…). */
@Composable
fun CircleCluster(content: @Composable RowScope.() -> Unit) {
    Row(
        Modifier.height(44.dp).shadow(3.dp, CircleShape, ambientColor = Color.Black.copy(alpha = 0.08f), spotColor = Color.Black.copy(alpha = 0.08f))
            .background(Theme.palette.card, CircleShape).border(0.5.dp, Theme.palette.line, CircleShape).padding(horizontal = 4.dp),
        verticalAlignment = Alignment.CenterVertically, content = content,
    )
}

/** Icône dans une capsule de barre d'outils. */
@Composable
fun ClusterIcon(icon: ImageVector, label: String?, modifier: Modifier = Modifier, tint: Color = Theme.palette.accent, enabled: Boolean = true, onClick: () -> Unit) {
    Box(Modifier.size(40.dp).clickable(enabled = enabled, onClick = onClick).then(modifier), contentAlignment = Alignment.Center) {
        Icon(icon, label, tint = if (enabled) tint else Theme.palette.muted.copy(alpha = 0.5f), modifier = Modifier.size(22.dp))
    }
}

/** Repli du grand titre : décalage en pixels (0 : déplié, `-max` : replié). */
@Stable
class LargeTitleState {
    var offset by mutableFloatStateOf(0f)
    var max by mutableFloatStateOf(0f)
    val fraction get() = if (max <= 0f) 0f else (-offset / max).coerceIn(0f, 1f)

    val connection = object : NestedScrollConnection {
        override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
            if (available.y >= 0) return Offset.Zero
            val new = (offset + available.y).coerceIn(-max, 0f)
            val consumed = new - offset
            offset = new
            return Offset(0f, consumed)
        }

        override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
            if (available.y <= 0) return Offset.Zero
            val new = (offset + available.y).coerceIn(-max, 0f)
            val used = new - offset
            offset = new
            return Offset(0f, used)
        }
    }
}

@Composable
fun rememberLargeTitleState(): LargeTitleState {
    val state = remember { LargeTitleState() }
    // Onglet actif touché de nouveau : grand titre déplié avec le contenu remonté.
    val tick = LocalScrollToTop.current.value
    var seen by remember { androidx.compose.runtime.mutableIntStateOf(tick) }
    androidx.compose.runtime.LaunchedEffect(tick) { if (tick != seen) { seen = tick; state.offset = 0f } }
    return state
}

/** Compteur des touchers sur l'onglet déjà affiché (`AppNavigation`) : son contenu remonte en haut, comme iOS. */
val LocalScrollToTop = androidx.compose.runtime.staticCompositionLocalOf<androidx.compose.runtime.State<Int>> { androidx.compose.runtime.mutableIntStateOf(0) }

/** Défilement d'un onglet : remonte en haut quand l'onglet affiché est touché de nouveau. */
@Composable
fun rememberTabScrollState(): androidx.compose.foundation.ScrollState {
    val state = rememberScrollState()
    val tick = LocalScrollToTop.current.value
    var seen by remember { androidx.compose.runtime.mutableIntStateOf(tick) }
    androidx.compose.runtime.LaunchedEffect(tick) { if (tick != seen) { seen = tick; state.animateScrollTo(0) } }
    return state
}

/**
 * Écran à grand titre (`navigationTitle` iOS, `.large`) : barre d'outils (retour rond à gauche, boutons ronds à
 * droite, titre centré une fois replié), grand titre qui se replie au défilement, en-tête épinglé facultatif, contenu
 * défilant (`content` reçoit le modificateur de défilement imbriqué, à poser sur son conteneur défilant).
 */
@Composable
fun LargeTitleLayout(
    title: String, modifier: Modifier = Modifier, back: (() -> Unit)? = null, actions: @Composable RowScope.() -> Unit = {},
    pinned: @Composable ColumnScope.() -> Unit = {}, state: LargeTitleState = rememberLargeTitleState(),
    /** Titre en ligne d'emblée (`navigationBarTitleDisplayMode(.inline)`). */
    inline: Boolean = false,
    /** Libellé du bouton de fermeture dans une feuille (« Annuler » par défaut). */
    closeLabel: String? = null,
    content: @Composable ColumnScope.(Modifier) -> Unit,
) {
    val density = LocalDensity.current
    // Dans une feuille : titre en ligne, « Annuler » à la place du retour (`.sheet` iOS).
    val inSheet = LocalInSheet.current
    val sheetClose = LocalSheetClose.current
    @Suppress("NAME_SHADOWING") val inline = inline || inSheet
    val titleHeight = if (title.isBlank() || inline) 0.dp else 52.dp
    state.max = with(density) { titleHeight.toPx() }
    val fraction = if (inline) 1f else state.fraction
    Column(modifier.fillMaxSize().background(Theme.palette.paper)) {
        // Feuille sans titre (abonnement) : pas de barre, le contenu commence en haut.
        // Barre : bouton de gauche, titre centré, actions à droite. Comme les barres iOS, texte plafonné à 1,3× en très
        // grande police (les boutons garderaient sinon toute la largeur).
        val base = LocalDensity.current
        androidx.compose.runtime.CompositionLocalProvider(LocalDensity provides androidx.compose.ui.unit.Density(base.density, base.fontScale.coerceAtMost(1.3f))) {
            ToolbarBar(
                Modifier.fillMaxWidth().height(if (inSheet && title.isBlank()) 4.dp else 56.dp).padding(horizontal = 16.dp),
                leading = {
                    // Feuille (QA 2026-12-14, comme iOS) : « Annuler » (ou « Fermer ») en texte à gauche, jamais de croix.
                    if (inSheet) back?.takeIf { title.isNotBlank() }?.let { cancel ->
                        ToolbarTextButton(onClick = sheetClose ?: cancel, modifier = Modifier.testTag("back")) {
                            Text(closeLabel ?: stringResource(R.string.annuler), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink, maxLines = 1)
                        }
                    } else back?.let { CircleButton(Icons.AutoMirrored.Outlined.ArrowBackIos, stringResource(R.string.android_back), Modifier.testTag("back"), tint = Theme.palette.ink, onClick = it) }
                },
                title = {
                    // Titre réduit plutôt que coupé (« Ajouter au stock » entier), comme `sheetTitle` iOS.
                    FitText(
                        title, MaterialTheme.typography.titleMedium.copy(fontFamily = Display, fontSize = 18.sp), Modifier.graphicsLayer { alpha = ((fraction - 0.6f) / 0.4f).coerceIn(0f, 1f) },
                        color = Theme.palette.ink, fontWeight = FontWeight.Bold, minScale = 0.6f, textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                    )
                },
                trailing = { Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically, content = actions) },
            )
        }
        if (titleHeight > 0.dp) {
            val visible = with(density) { (state.max + state.offset).coerceAtLeast(0f).toDp() }
            Box(Modifier.fillMaxWidth().height(visible).clipToBounds()) {
                Text(
                    title, Modifier.align(Alignment.BottomStart).padding(horizontal = 20.dp).padding(bottom = 4.dp).graphicsLayer { alpha = 1f - fraction },
                    style = LargeTitleStyle, color = Theme.palette.ink, maxLines = 1, overflow = TextOverflow.Ellipsis,
                )
            }
        }
        pinned()
        content(Modifier.nestedScroll(state.connection))
    }
}

/** Écran à grand titre au contenu en colonne défilante (marges 20, espacement 18), comme les listes iOS. */
@Composable
fun LargeTitleColumn(
    title: String, modifier: Modifier = Modifier, back: (() -> Unit)? = null, actions: @Composable RowScope.() -> Unit = {},
    spacing: Dp = 18.dp, bottom: Dp = 32.dp, inline: Boolean = false, closeLabel: String? = null,
    scroll: androidx.compose.foundation.ScrollState = rememberScrollState(), content: @Composable ColumnScope.() -> Unit,
) {
    LargeTitleLayout(title, modifier, back, actions, inline = inline, closeLabel = closeLabel) { nested ->
        Column(
            nested.fillMaxSize().verticalScroll(scroll).imePadding()
                // Feuille ajustée au contenu : hauteur naturelle (marges comprises) remontée à la feuille.
                .then(LocalSheetContentHeight.current?.let { report -> Modifier.onSizeChanged { report(it.height) } } ?: Modifier)
                .padding(horizontal = 20.dp).padding(top = 8.dp, bottom = bottom + LocalBottomInset.current),
            verticalArrangement = Arrangement.spacedBy(spacing), content = content,
        )
    }
}

/** Interrupteur iOS : piste 51 × 31, pastille blanche, couleur de l'app une fois activé. */
@Composable
fun IOSSwitch(checked: Boolean, onChange: (Boolean) -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true) {
    val track by animateColorAsState(if (checked) Theme.palette.accent else controlTrack(), label = "track")
    val x by animateDpAsState(if (checked) 22.dp else 2.dp, spring(dampingRatio = 0.7f, stiffness = Spring.StiffnessMedium), label = "thumb")
    Box(
        modifier.size(51.dp, 31.dp).graphicsLayer { alpha = if (enabled) 1f else 0.4f }.background(track, CircleShape)
            .clickable(enabled = enabled, interactionSource = remember { MutableInteractionSource() }, indication = null) { onChange(!checked) },
    ) {
        Box(Modifier.offset(x = x, y = 2.dp).size(27.dp).shadow(2.dp, CircleShape).background(Color.White, CircleShape))
    }
}

/** Curseur iOS (`Slider`) : piste fine grise, remplie de la couleur de l'app jusqu'à la pastille blanche ronde. */
@Composable
fun IOSSlider(value: Float, onChange: (Float) -> Unit, range: ClosedFloatingPointRange<Float>, modifier: Modifier = Modifier) {
    val density = LocalDensity.current
    val change by androidx.compose.runtime.rememberUpdatedState(onChange)
    BoxWithConstraints(
        modifier.height(32.dp).semantics {
            progressBarRangeInfo = androidx.compose.ui.semantics.ProgressBarRangeInfo(value, range)
            setProgress { change(it.coerceIn(range)); true }
        },
    ) {
        val thumb = 28.dp
        val thumbPx = with(density) { thumb.toPx() }
        val usable = (constraints.maxWidth - thumbPx).coerceAtLeast(1f)
        val span = (range.endInclusive - range.start).takeIf { it > 0f } ?: 1f
        val fraction = ((value - range.start) / span).coerceIn(0f, 1f)
        fun valueAt(x: Float) = range.start + ((x - thumbPx / 2) / usable).coerceIn(0f, 1f) * span
        // Toucher ou glisser n'importe où sur la piste : la pastille suit le doigt.
        Box(
            Modifier.fillMaxSize()
                .pointerInput(range, usable) { detectTapGestures { change(valueAt(it.x)) } }
                .pointerInput(range, usable) { detectHorizontalDragGestures { input, _ -> input.consume(); change(valueAt(input.position.x)) } },
        ) {
            val filled = with(density) { (usable * fraction).toDp() }
            Box(Modifier.align(Alignment.CenterStart).padding(horizontal = thumb / 2).fillMaxWidth().height(4.dp).background(controlTrack(), CircleShape))
            Box(Modifier.align(Alignment.CenterStart).padding(start = thumb / 2).width(filled).height(4.dp).background(Theme.palette.accent, CircleShape))
            Box(
                Modifier.align(Alignment.CenterStart).offset(x = filled).size(thumb)
                    .shadow(4.dp, CircleShape, ambientColor = Color.Black.copy(alpha = 0.3f), spotColor = Color.Black.copy(alpha = 0.3f))
                    .background(Color.White, CircleShape).border(0.5.dp, Color.Black.copy(alpha = 0.08f), CircleShape),
            )
        }
    }
}

/** Contrôle segmenté iOS : piste grise, pastille blanche qui glisse sous le choix. */
@Composable
fun <T> IOSSegmented(value: T, options: List<T>, text: @Composable (T) -> String, modifier: Modifier = Modifier, onChange: (T) -> Unit) {
    val index = options.indexOf(value).coerceAtLeast(0)
    // Sombre : pastille nettement plus claire que la piste (sélection lisible).
    val thumb = if (isDarkPalette()) Color(0xFF747875) else Color.White
    BoxWithConstraints(modifier.fillMaxWidth().heightIn(min = 34.dp).background(controlTrack(), RoundedCornerShape(17.dp)).padding(2.dp)) {
        val width = maxWidth / options.size
        val x by animateDpAsState(width * index, spring(dampingRatio = 0.8f, stiffness = Spring.StiffnessMediumLow), label = "segment")
        // Petit écran : libellé réduit jusqu'à 70 % (comme iOS). Toujours trop long (grande police, allemand) : plusieurs
        // mots passent à la ligne entre les mots ; un mot seul rétrécit encore (jusqu'à 50 %) ; césure typographique
        // (« Abwechslungs-reich ») en dernier recours seulement. Le contrôle s'agrandit, jamais de mot tronqué.
        val measurer = androidx.compose.ui.text.rememberTextMeasurer()
        val density = LocalDensity.current
        val base = MaterialTheme.typography.labelMedium.copy(fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
        val room = with(density) { (width - 12.dp).toPx() }.coerceAtLeast(1f)
        val labels = options.map { text(it) }
        val layouts = labels.map { label ->
            fun widthOf(t: String) = measurer.measure(t, base, maxLines = 1, softWrap = false).size.width.toFloat()
            val natural = widthOf(label)
            val longest = label.trim().split(' ').filter { it.isNotEmpty() }.maxOfOrNull { widthOf(it) } ?: natural
            val wraps = natural * 0.7f > room
            val scale = when {
                natural <= room || natural <= 0f -> 1f
                // Marge de 4 % : arrondis de la taille de police, jamais « Recompositio » coupé.
                !wraps -> room / natural * 0.96f
                else -> minOf(if (longest < natural) 0.85f else 1f, room / longest).coerceAtLeast(0.5f)
            }
            val hyphenate = wraps && longest * scale > room
            val style = base.copy(
                fontSize = 14.sp * scale, textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                hyphens = if (hyphenate) androidx.compose.ui.text.style.Hyphens.Auto else androidx.compose.ui.text.style.Hyphens.None,
            )
            val height = measurer.measure(label, style, constraints = androidx.compose.ui.unit.Constraints(maxWidth = room.toInt())).size.height
            Triple(style, wraps, height)
        }
        val rowHeight = maxOf(30.dp, with(density) { layouts.maxOf { it.third }.toDp() } + 8.dp)
        Box(Modifier.offset(x = x).width(width).height(rowHeight).shadow(2.dp, RoundedCornerShape(15.dp)).background(thumb, RoundedCornerShape(15.dp)))
        Row(Modifier.fillMaxWidth().height(rowHeight)) {
            options.forEachIndexed { i, option ->
                val (style, wraps) = layouts[i]
                Box(
                    Modifier.weight(1f).fillMaxHeight().padding(horizontal = 6.dp)
                        .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { onChange(option) },
                    contentAlignment = Alignment.Center,
                ) {
                    // Mesure faite avant le chargement de la police (très grande police) : si le texte déborde encore, il
                    // rétrécit pas à pas jusqu'à 60 %, plutôt que d'être coupé (« Moderat », spec 032 S-23).
                    var fit by remember(labels[i], style) { androidx.compose.runtime.mutableFloatStateOf(1f) }
                    Text(
                        labels[i], style = style.copy(fontSize = style.fontSize * fit),
                        fontWeight = if (option == value) FontWeight.SemiBold else FontWeight.Medium, color = Theme.palette.ink,
                        maxLines = if (wraps) 3 else 1, overflow = TextOverflow.Clip,
                        onTextLayout = { layout -> if (layout.hasVisualOverflow && fit > 0.6f) fit -= 0.05f },
                    )
                }
            }
        }
    }
}

/** Compteur iOS : capsule grise « − | + ». */
@Composable
fun StepperCapsule(canDecrease: Boolean, canIncrease: Boolean, decrease: () -> Unit, increase: () -> Unit) {
    Row(Modifier.size(100.dp, 36.dp).background(controlTrack(), CircleShape), verticalAlignment = Alignment.CenterVertically) {
        StepHalf("−", canDecrease, Modifier.weight(1f).testTag("stepDown"), decrease)
        Box(Modifier.width(1.dp).height(18.dp).background(Theme.palette.muted.copy(alpha = 0.3f)))
        StepHalf("+", canIncrease, Modifier.weight(1f).testTag("stepUp"), increase)
    }
}

@Composable
private fun StepHalf(symbol: String, enabled: Boolean, modifier: Modifier, onClick: () -> Unit) {
    Box(modifier.fillMaxHeight().clickable(enabled = enabled, onClick = onClick), contentAlignment = Alignment.Center) {
        Text(symbol, style = MaterialTheme.typography.titleLarge.copy(fontSize = 24.sp, fontWeight = FontWeight.Normal), color = if (enabled) Theme.palette.ink else Theme.palette.muted.copy(alpha = 0.35f))
    }
}

/** Onglet de la barre flottante. */
class TabItem(val label: String, val icon: ImageVector, val tag: String, val selected: Boolean, val onClick: () -> Unit)

/** Hauteur de la barre d'onglets flottante, marge du bas comprise : marge basse du contenu des onglets. */
val TabBarHeight = 70.dp

/**
 * Barre d'onglets flottante (iOS 26) : capsule au-dessus du contenu, onglet choisi sur une pastille. Fond opaque
 * (pas de flou sous Android) : le texte qui défile dessous ne se lit jamais au travers des libellés.
 */
@Composable
fun FloatingTabBar(items: List<TabItem>, modifier: Modifier = Modifier) {
    Row(
        modifier.padding(horizontal = 20.dp).padding(bottom = TabBarHeight - 64.dp).fillMaxWidth().height(64.dp)
            .shadow(12.dp, CircleShape, ambientColor = Color.Black.copy(alpha = 0.12f), spotColor = Color.Black.copy(alpha = 0.12f))
            .background(Theme.palette.card, CircleShape).border(BorderStroke(0.5.dp, Theme.palette.line), CircleShape).padding(4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        items.forEach { item ->
            val pill by animateFloatAsState(if (item.selected) 1f else 0f, spring(stiffness = Spring.StiffnessMediumLow), label = "tab")
            Column(
                Modifier.weight(1f).fillMaxHeight().background(Theme.palette.ink.copy(alpha = 0.07f * pill), CircleShape)
                    // Onglet annoncé comme tel, sélectionné ou non (lecteur d'écran, spec 032 S-23).
                    .selectable(
                        item.selected, interactionSource = remember { MutableInteractionSource() }, indication = null,
                        role = androidx.compose.ui.semantics.Role.Tab, onClick = item.onClick,
                    ).testTag(item.tag),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
            ) {
                val color = if (item.selected) Theme.palette.accent else Theme.palette.ink
                Icon(item.icon, null, tint = color, modifier = Modifier.size(26.dp))
                Spacer(Modifier.height(2.dp))
                // Grande police, allemand : libellé réduit sur une ligne plutôt que coupé en plein mot (« Tagebuch »).
                FitText(item.label, MaterialTheme.typography.labelSmall.copy(fontSize = 11.sp), Modifier.padding(horizontal = 2.dp),
                    color = color, fontWeight = FontWeight.SemiBold, minScale = 0.6f)
            }
        }
    }
}

/** Bouton pilule (`PillButtonStyle` iOS) : plein ou carte, icône et sous-titre facultatifs, enfoncé au toucher. */
@Composable
fun PillButton(
    text: String, modifier: Modifier = Modifier, enabled: Boolean = true, prominent: Boolean = true, icon: ImageVector? = null,
    subtitle: String? = null, loading: Boolean = false, onClick: () -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val reduce = reduceMotion()
    val scale by animateFloatAsState(if (pressed && !reduce) 0.96f else 1f, spring(dampingRatio = 0.6f, stiffness = Spring.StiffnessMedium), label = "pill")
    // Désactivé (génération en cours, formulaire incomplet) : gris lisible, texte secondaire sur fond neutre (comme iOS).
    val content = if (!enabled) Theme.palette.muted else if (prominent) Theme.palette.onAccent else Theme.palette.ink
    val fill = if (!enabled) (if (prominent) Theme.palette.ink.copy(alpha = 0.08f) else Theme.palette.card) else if (prominent) Theme.palette.accent else Theme.palette.card
    Box(
        modifier.fillMaxWidth().heightIn(min = 52.dp).graphicsLayer { scaleX = scale; scaleY = scale; alpha = if (pressed) 0.85f else 1f }
            .background(fill, RoundedCornerShape(50))
            .clickable(enabled = enabled && !loading, interactionSource = interaction, indication = null, onClick = onClick).padding(horizontal = 16.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        // En cours (achat…) : indicateur à la place du texte, comme `ProgressView` iOS.
        if (loading) androidx.compose.material3.CircularProgressIndicator(Modifier.size(22.dp), color = content, strokeWidth = 2.dp)
        else Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                icon?.let { Icon(it, null, tint = content, modifier = Modifier.size(20.dp)) }
                // Très grande police : texte sur deux lignes plutôt que coupé (« Remplacer les 18 repas »).
                Text(text, style = MaterialTheme.typography.bodyLarge, fontWeight = if (prominent) FontWeight.Bold else FontWeight.SemiBold, color = content, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            }
            subtitle?.let { Text(it, style = MaterialTheme.typography.labelSmall.copy(fontSize = 12.sp), fontWeight = FontWeight.Normal, color = content) }
        }
    }
}

/** Petit bouton en capsule (`CompactButtonStyle` iOS) : plein ou papier, icône facultative. */
@Composable
fun CompactButton(text: String, modifier: Modifier = Modifier, prominent: Boolean = true, enabled: Boolean = true, icon: ImageVector? = null, onClick: () -> Unit) {
    val content = if (prominent) Theme.palette.onAccent else Theme.palette.ink
    Row(
        modifier.heightIn(min = 36.dp).graphicsLayer { alpha = if (enabled) 1f else 0.4f }
            .background(if (prominent) Theme.palette.accent else Theme.palette.paper, CircleShape)
            .clickable(enabled = enabled, onClick = onClick).padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        icon?.let { Icon(it, null, tint = content, modifier = Modifier.size(18.dp)) }
        Text(text, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = content)
    }
}

/** Bouton texte de barre d'outils (Générer, Enregistrer…) : capsule claire comme les boutons ronds. */
@Composable
fun ToolbarTextButton(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, content: @Composable RowScope.() -> Unit) {
    Row(
        modifier.height(44.dp).shadow(3.dp, CircleShape, ambientColor = Color.Black.copy(alpha = 0.08f), spotColor = Color.Black.copy(alpha = 0.08f))
            .background(Theme.palette.card, CircleShape).border(0.5.dp, Theme.palette.line, CircleShape)
            .clickable(enabled = enabled, onClick = onClick).padding(horizontal = 16.dp).graphicsLayer { alpha = if (enabled) 1f else 0.5f },
        verticalAlignment = Alignment.CenterVertically, content = content,
    )
}

/**
 * Validation d'une feuille de saisie : texte en gras couleur de l'app, gris une fois désactivé (`SheetConfirmLabel` iOS,
 * QA 2026-12-14 : plus de coche).
 */
@Composable
fun ToolbarConfirmButton(label: String, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    ToolbarTextButton(onClick, modifier, enabled = enabled) {
        Text(label, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Bold, color = if (enabled) Theme.palette.accent else Theme.palette.muted, maxLines = 1)
    }
}

/**
 * Barre d'outils : bouton de gauche, titre centré sur l'écran dans la place laissée par le plus large des deux côtés
 * (titre décalé seulement si cette place manque), actions à droite.
 */
@Composable
fun ToolbarBar(modifier: Modifier, leading: @Composable () -> Unit, title: @Composable () -> Unit, trailing: @Composable () -> Unit) {
    androidx.compose.ui.layout.Layout(listOf(leading, title, trailing), modifier) { (lead, mid, trail), constraints ->
        val loose = constraints.copy(minWidth = 0, minHeight = 0)
        val l = lead.firstOrNull()?.measure(loose)
        val t = trail.firstOrNull()?.measure(loose)
        val gap = 8.dp.roundToPx()
        val lw = l?.width ?: 0
        val tw = t?.width ?: 0
        val side = maxOf(lw, tw)
        val centered = constraints.maxWidth - 2 * (side + gap)
        // Place centrée trop étroite : titre entre les deux boutons.
        val between = constraints.maxWidth - lw - tw - 2 * gap
        val isCentered = centered >= 80.dp.roundToPx()
        val titleWidth = if (isCentered) centered else between.coerceAtLeast(0)
        val m = mid.firstOrNull()?.measure(loose.copy(maxWidth = titleWidth.coerceAtLeast(0)))
        val height = constraints.maxHeight
        layout(constraints.maxWidth, height) {
            l?.placeRelative(0, (height - l.height) / 2)
            t?.placeRelative(constraints.maxWidth - t.width, (height - t.height) / 2)
            m?.let {
                val x = if (isCentered) (constraints.maxWidth - it.width) / 2 else lw + gap + (titleWidth - it.width) / 2
                it.placeRelative(x, (height - it.height) / 2)
            }
        }
    }
}

/** Toucher d'une carte : enfoncement léger (`PressableStyle` iOS) et action. */
fun Modifier.pressScaleClick(onClick: () -> Unit): Modifier = this.then(Modifier.composed {
    val interaction = remember { MutableInteractionSource() }
    Modifier.pressScale(interaction).clickable(interactionSource = interaction, indication = null, onClick = onClick)
})

/** Hauteur d'une feuille (`presentationDetents` iOS) ; `FIT` : ajustée au contenu, plafonnée comme `LARGE`. */
enum class SheetDetent(val fraction: Float) { MEDIUM(0.56f), LARGE(0.94f), FIT(0.94f) }

/** Hauteur naturelle du contenu d'une feuille `FIT` (px), remontée par la colonne défilante de l'écran. */
val LocalSheetContentHeight = androidx.compose.runtime.staticCompositionLocalOf<((Int) -> Unit)?> { null }

/** Contenu affiché dans une feuille : titre en ligne, « Annuler » en capsule à la place du retour. */
val LocalInSheet = androidx.compose.runtime.staticCompositionLocalOf { false }

/**
 * Propriétés des dialogues en plein écran, à associer à `FullScreenDialogWindow`. `usePlatformDefaultWidth = true` :
 * à `false`, Compose mesure le dialogue sur `screenHeightDp`, sans les barres système avant Android 15, et la feuille
 * s'arrête au-dessus du bas de l'écran. À `true`, la taille est celle de la fenêtre.
 */
val FullScreenDialogProperties = androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = true, decorFitsSystemWindows = false)

/**
 * Fenêtre du dialogue courant en plein écran réel, barres système transparentes (sinon décalée sous la barre d'état et
 * coupée en bas par la barre de navigation à trois boutons). Icônes des barres accordées au thème.
 */
@Composable
fun FullScreenDialogWindow() {
    val view = androidx.compose.ui.platform.LocalView.current
    val dark = isDarkPalette()
    androidx.compose.runtime.SideEffect {
        (view.parent as? androidx.compose.ui.window.DialogWindowProvider)?.window?.let { window ->
            window.setLayout(android.view.ViewGroup.LayoutParams.MATCH_PARENT, android.view.ViewGroup.LayoutParams.MATCH_PARENT)
            window.setDimAmount(0f)
            androidx.core.view.WindowCompat.setDecorFitsSystemWindows(window, false)
            @Suppress("DEPRECATION")
            window.statusBarColor = android.graphics.Color.TRANSPARENT
            @Suppress("DEPRECATION")
            window.navigationBarColor = android.graphics.Color.TRANSPARENT
            window.attributes = window.attributes.apply {
                if (android.os.Build.VERSION.SDK_INT >= 28) layoutInDisplayCutoutMode = android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                // Fenêtre posée sur tout l'écran, barre d'état comprise : sinon centrée entre les barres système, elle
                // laisse une bande claire en haut que le voile ne couvre pas.
                if (android.os.Build.VERSION.SDK_INT >= 30) fitInsetsTypes = 0
                gravity = android.view.Gravity.TOP or android.view.Gravity.START
            }
            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS)
            // Sans ce drapeau, le système peint une bande noire derrière la barre d'état d'une fenêtre plein écran.
            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
            androidx.core.view.WindowCompat.getInsetsController(window, view).apply {
                isAppearanceLightStatusBars = !dark
                isAppearanceLightNavigationBars = !dark
            }
        }
    }
}

/**
 * Feuille iOS (`.sheet`) : voile sur l'écran d'en dessous, carte papier aux coins arrondis qui monte du bas, poignée ;
 * glisser vers le bas ferme (ou repasse en demi-hauteur), vers le haut agrandit. `dismiss` : après l'animation de sortie.
 */
@Composable
fun SheetContainer(detent: SheetDetent = SheetDetent.LARGE, dismiss: () -> Unit, content: @Composable () -> Unit) {
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val reduce = reduceMotion()
    var current by remember { androidx.compose.runtime.mutableStateOf(detent) }
    FullScreenDialogWindow()
    // Fenêtre à part : identifiants de test exposés ici aussi (UI Automator).
    @OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
    // Feuille ajustée : hauteur du contenu mesurée, plus poignée, barre d'outils et barre de navigation.
    var contentPx by remember { androidx.compose.runtime.mutableIntStateOf(0) }
    val navigation = navigationInset()
    // Clavier ouvert : la feuille ajustée grandit d'autant, la saisie et ses résultats restent visibles.
    val keyboard = WindowInsets.ime.getBottom(LocalDensity.current)
    BoxWithConstraints(Modifier.fillMaxSize().androidx_semantics()) {
        val full = with(LocalDensity.current) { maxHeight.toPx() }
        val chrome = with(LocalDensity.current) { (22.dp + 56.dp + navigation).toPx() }
        val keyboardExtra = (keyboard - with(LocalDensity.current) { navigation.toPx() }).coerceAtLeast(0f)
        val height = if (current == SheetDetent.FIT) {
            if (contentPx > 0) minOf(contentPx + chrome + keyboardExtra, full * current.fraction) else full * SheetDetent.MEDIUM.fraction
        } else full * current.fraction
        val offset = remember { androidx.compose.animation.core.Animatable(full) }
        val shown = 1f - (offset.value / full).coerceIn(0f, 1f)
        androidx.compose.runtime.LaunchedEffect(Unit) {
            if (reduce) offset.snapTo(0f) else offset.animateTo(0f, spring(dampingRatio = 0.9f, stiffness = Spring.StiffnessMediumLow))
        }
        fun close() = scope.launch {
            if (!reduce) offset.animateTo(full, androidx.compose.animation.core.tween(260))
            dismiss()
        }
        androidx.activity.compose.BackHandler { close() }
        // Voile : touché, ferme la feuille.
        Box(
            Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.3f * shown))
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { close() },
        )
        val sheetHeight by animateDpAsState(with(LocalDensity.current) { height.toDp() }, spring(dampingRatio = 0.85f, stiffness = Spring.StiffnessMediumLow), label = "detent")
        Column(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth().widthIn(max = 640.dp).height(sheetHeight)
                .graphicsLayer { translationY = offset.value }
                .shadow(16.dp, RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp))
                .background(Theme.palette.paper, RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp))
                .clipToBounds()
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {},
        ) {
            // Poignée : glisser pour agrandir, réduire ou fermer.
            Box(
                Modifier.fillMaxWidth().height(22.dp).androidxDrag(
                    onDrag = { dy -> scope.launch { offset.snapTo((offset.value + dy).coerceAtLeast(0f)) } },
                    onEnd = { velocity ->
                        scope.launch {
                            when {
                                offset.value > height * 0.3f || velocity > 1500f ->
                                    if (current == SheetDetent.LARGE && detent == SheetDetent.MEDIUM && offset.value < height * 0.6f) { current = SheetDetent.MEDIUM; offset.animateTo(0f) } else close()
                                velocity < -1200f && current == SheetDetent.MEDIUM -> { current = SheetDetent.LARGE; offset.animateTo(0f) }
                                else -> offset.animateTo(0f, spring(dampingRatio = 0.8f))
                            }
                        }
                    },
                ),
                contentAlignment = Alignment.Center,
            ) { if (detent != SheetDetent.LARGE) Box(Modifier.size(36.dp, 5.dp).background(Theme.palette.muted.copy(alpha = 0.35f), CircleShape)) }
            androidx.compose.runtime.CompositionLocalProvider(
                // Barre d'onglets sous la fenêtre de la feuille : pas de marge pour elle ici.
                LocalInSheet provides true, LocalSheetClose provides { close() }, LocalBottomInset provides 0.dp,
                LocalSheetContentHeight provides if (detent == SheetDetent.FIT) ({ contentPx = it }) else null,
            ) {
                Box(Modifier.weight(1f).fillMaxWidth().padding(bottom = navigation).imePadding()) { content() }
            }
        }
    }
}

/** Fermeture animée de la feuille en cours (bouton « Annuler »). */
val LocalSheetClose = androidx.compose.runtime.staticCompositionLocalOf<(() -> Unit)?> { null }

private fun Modifier.navigationBarsPaddingCompat() = this.navigationBarsPadding().imePadding()

/** Glisser vertical : déplacement en pixels, puis vitesse de lâcher (px/s). */
private fun Modifier.androidxDrag(onDrag: (Float) -> Unit, onEnd: (Float) -> Unit): Modifier = this.then(Modifier.composed {
    val state = androidx.compose.foundation.gestures.rememberDraggableState { onDrag(it) }
    Modifier.draggable(state, androidx.compose.foundation.gestures.Orientation.Vertical, onDragStopped = { onEnd(it) })
})

/** Marge du bas sous laquelle passe la barre d'onglets flottante (0 hors des onglets). */
val LocalBottomInset = androidx.compose.runtime.staticCompositionLocalOf { 0.dp }

/** Portée des transitions partagées (zoom carte → fiche, `navigationTransition(.zoom)` iOS). */
@OptIn(androidx.compose.animation.ExperimentalSharedTransitionApi::class)
val LocalSharedScope = androidx.compose.runtime.staticCompositionLocalOf<androidx.compose.animation.SharedTransitionScope?> { null }

/** Portée animée de l'écran de navigation courant. */
val LocalNavScope = androidx.compose.runtime.staticCompositionLocalOf<androidx.compose.animation.AnimatedVisibilityScope?> { null }

/** Source ou cible d'un zoom : même `key` sur la carte et sur l'écran ouvert. */
@OptIn(androidx.compose.animation.ExperimentalSharedTransitionApi::class)
fun Modifier.zoom(key: String, corner: Dp = 20.dp): Modifier = this.then(Modifier.composed {
    val shared = LocalSharedScope.current
    val nav = LocalNavScope.current
    if (shared == null || nav == null || reduceMotion()) Modifier
    else with(shared) {
        Modifier.sharedBounds(
            rememberSharedContentState(key), nav,
            clipInOverlayDuringTransition = OverlayClip(RoundedCornerShape(corner)),
        )
    }
})

@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
private fun Modifier.androidx_semantics() = this.then(Modifier.semantics { testTagsAsResourceId = true })

/** Hauteur de la barre de navigation lue sur la fenêtre de l'activité (la fenêtre d'une feuille n'en reçoit pas). */
@Composable
private fun navigationInset(): Dp {
    val context = androidx.compose.ui.platform.LocalContext.current
    val density = LocalDensity.current
    val activity = context.findActivity()
    val insets = activity?.window?.decorView?.let { androidx.core.view.ViewCompat.getRootWindowInsets(it) }
    val bottom = insets?.getInsets(androidx.core.view.WindowInsetsCompat.Type.navigationBars())?.bottom ?: 0
    return with(density) { bottom.toDp() }
}

/**
 * Activité hôte : dans une feuille (`dialog()`) ou un `Dialog`, `LocalContext` est un `ContextWrapper` de la fenêtre,
 * pas l'activité ; les enveloppes sont remontées jusqu'à elle.
 */
fun android.content.Context.findActivity(): android.app.Activity? =
    generateSequence(this) { (it as? android.content.ContextWrapper)?.baseContext }.firstOrNull { it is android.app.Activity } as? android.app.Activity
