package app.shreddish.ui.market

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import app.shreddish.ui.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ui.FillingBar
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.RollingText
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// Composants « marché » (spec 035, portage de `Kit.swift`) : bord festonné, cartes, lignes, boutons, puces, jauges.

/** Texte plafonné à une échelle (ronds, barres, cases de taille fixe). */
@Composable
fun CapFont(max: Float, content: @Composable () -> Unit) {
    val density = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(density.density, density.fontScale.coerceAtMost(max)), content = content)
}

// MARK: Fonds

/** Bord festonné d'un store de marché, posé sous un champ de couleur. */
@Composable
fun Scallops(color: Color, modifier: Modifier = Modifier, pitch: Dp = 27.dp, height: Dp = 16.dp) {
    Canvas(modifier.fillMaxWidth().height(height)) {
        val count = maxOf(1, (size.width / pitch.toPx()).roundToInt())
        val step = size.width / count
        val path = Path().apply {
            moveTo(0f, 0f)
            for (i in 0 until count) quadraticTo((i + 0.5f) * step, size.height * 2, (i + 1) * step, 0f)
            close()
        }
        // Un pixel sous le champ : jamais de filet de papier entre les deux.
        drawRect(color, Offset(0f, -1f), Size(size.width, 1.5f))
        drawPath(path, color)
    }
}

/** Bande rayée de store, festons ronds (Courses). */
@Composable
fun Awning(modifier: Modifier = Modifier, pitch: Dp = 26.dp, height: Dp = 25.dp) {
    val cloth = Theme.palette.awning
    val stripe = Theme.palette.awningStripe
    Canvas(modifier.fillMaxWidth().height(height)) {
        val count = maxOf(2, (size.width / pitch.toPx()).roundToInt()) / 2 * 2 + 1
        val step = size.width / count
        for (i in 0 until count) {
            val r = CornerRadius(step / 2)
            drawPath(
                Path().apply { addRoundRect(RoundRect(i * step, 0f, (i + 1) * step + 0.5f, size.height, bottomLeftCornerRadius = r, bottomRightCornerRadius = r)) },
                if (i % 2 == 0) cloth else stripe,
            )
        }
    }
}

/** Fond arrondi et son ombre douce, floutée comme sur iOS (l'élévation Android se voit au travers des fonds clairs). */
fun Modifier.shadowed(fill: Color, corner: Dp, shadow: Color, blur: Dp, y: Dp): Modifier = drawWithCache {
    val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
        color = fill.toArgb()
        setShadowLayer(blur.toPx(), 0f, y.toPx(), shadow.toArgb())
    }
    val radius = minOf(corner.toPx(), size.minDimension / 2)
    onDrawBehind { drawIntoCanvas { it.nativeCanvas.drawRoundRect(0f, 0f, size.width, size.height, radius, radius, paint) } }
}

/** Fond d'une carte et son ombre ; à peine visible la nuit. */
@Composable
fun Modifier.cardBackground(corner: Dp = 26.dp, fill: Color = Theme.palette.card) =
    shadowed(fill, corner, Theme.palette.shadow.copy(alpha = 0.09f), 20.dp, 8.dp)

/** Fond d'un élément flottant (barre, bouton rond). */
@Composable
fun Modifier.floatingBackground(corner: Dp, fill: Color = Theme.palette.card) =
    shadowed(fill, corner, Theme.palette.shadow.copy(alpha = 0.2f), 32.dp, 12.dp)

/** Comptoir du bas : fond de carte aux coins hauts arrondis, ombre vers le haut. */
@Composable
fun Modifier.dockBackground(): Modifier {
    val fill = Theme.palette.card
    val shadow = Theme.palette.shadow.copy(alpha = 0.12f)
    return drawWithCache {
        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = fill.toArgb(); setShadowLayer(16.dp.toPx(), 0f, (-4).dp.toPx(), shadow.toArgb()) }
        val r = 30.dp.toPx()
        // Bas hors de l'écran : seuls les coins hauts sont arrondis.
        onDrawBehind { drawIntoCanvas { it.nativeCanvas.drawRoundRect(0f, 0f, size.width, size.height + 2 * r, r, r, paint) } }
    }
}

/** Carte blanche, grand arrondi et ombre douce. `grows` : hauteur animée, sans couper l'ombre. */
@Composable
fun MarketCard(
    modifier: Modifier = Modifier, padding: Dp = 18.dp, corner: Dp = 26.dp, spacing: Dp = 8.dp, grows: Boolean = false, content: @Composable ColumnScope.() -> Unit,
) = Column(modifier.fillMaxWidth().cardBackground(corner).then(if (grows) Modifier.animateContentSize() else Modifier).padding(padding), Arrangement.spacedBy(spacing), content = content)

/** Carte de couleur, sans ombre. */
@Composable
fun SoftCard(
    tint: Tint, modifier: Modifier = Modifier, padding: Dp = 18.dp, corner: Dp = 26.dp, spacing: Dp = 8.dp, content: @Composable ColumnScope.() -> Unit,
) = Column(modifier.fillMaxWidth().background(tint.soft, RoundedCornerShape(corner)).padding(padding), Arrangement.spacedBy(spacing), content = content)

/** Papier de ticket : haut arrondi, bas en dents de scie (`receiptPaper` iOS). */
@Composable
fun Modifier.receiptPaper(padding: Dp = 18.dp): Modifier {
    val fill = Theme.palette.card
    val shadow = Theme.palette.shadow.copy(alpha = 0.09f)
    return fillMaxWidth().drawWithCache {
        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = fill.toArgb(); setShadowLayer(20.dp.toPx(), 0f, 8.dp.toPx(), shadow.toArgb()) }
        val tooth = 8.dp.toPx()
        val count = maxOf(4, (size.width / (tooth * 2)).roundToInt())
        val step = size.width / count
        val r = 24.dp.toPx()
        val path = android.graphics.Path().apply {
            moveTo(0f, size.height - tooth)
            lineTo(0f, r)
            quadTo(0f, 0f, r, 0f)
            lineTo(size.width - r, 0f)
            quadTo(size.width, 0f, size.width, r)
            lineTo(size.width, size.height - tooth)
            for (i in 0 until count) {
                val x = size.width - i * step
                lineTo(x - step / 2, size.height)
                lineTo(x - step, size.height - tooth)
            }
            close()
        }
        onDrawBehind { drawIntoCanvas { it.nativeCanvas.drawPath(path, paint) } }
    }.padding(padding).padding(bottom = 8.dp)
}

/** Trait pointillé d'un ticket. */
@Composable
fun DashedLine(modifier: Modifier = Modifier) {
    val line = Theme.palette.line
    Canvas(modifier.fillMaxWidth().height(2.dp)) {
        drawLine(line, Offset(0f, center.y), Offset(size.width, center.y), 2.dp.toPx(), pathEffect = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx())))
    }
}

/** Deux éléments aux bords d'une ligne, posés sur la même ligne de texte (ou centrés) ; l'un sous l'autre si la largeur manque. */
@Composable
fun SpreadRow(modifier: Modifier = Modifier, center: Boolean = false, content: @Composable () -> Unit) = Layout(content, modifier.fillMaxWidth()) { children, constraints ->
    val width = constraints.maxWidth
    val placed = children.map { it.measure(Constraints(maxWidth = width)) }
    if (placed.sumOf { it.width } <= width && center) {
        val height = placed.maxOfOrNull { it.height } ?: 0
        layout(width, height) { placed.forEachIndexed { i, p -> p.placeRelative(if (i == 0) 0 else width - p.width, (height - p.height) / 2) } }
    } else if (placed.sumOf { it.width } <= width) {
        fun base(p: androidx.compose.ui.layout.Placeable) = p[androidx.compose.ui.layout.FirstBaseline].takeIf { it != androidx.compose.ui.layout.AlignmentLine.Unspecified } ?: p.height
        val line = placed.maxOfOrNull { base(it) } ?: 0
        layout(width, placed.maxOfOrNull { line - base(it) + it.height } ?: 0) {
            placed.forEachIndexed { i, p -> p.placeRelative(if (i == 0) 0 else width - p.width, line - base(p)) }
        }
    } else {
        val gap = 4.dp.roundToPx()
        layout(width, placed.sumOf { it.height } + gap * (placed.size - 1)) {
            var y = 0
            for (p in placed) { p.placeRelative(0, y); y += p.height + gap }
        }
    }
}

// MARK: Toucher

/** Enfoncement franc avec ressort (`SpringPressStyle`) ; animations réduites : léger voile. */
fun Modifier.springPress(interaction: MutableInteractionSource, pressed: Float = 0.93f): Modifier = composed {
    val down by interaction.collectIsPressedAsState()
    val reduce = reduceMotion()
    val scale by animateFloatAsState(if (down && !reduce) pressed else 1f, spring(dampingRatio = 0.5f, stiffness = 500f), label = "press")
    graphicsLayer { scaleX = scale; scaleY = scale; alpha = if (down && reduce) 0.7f else 1f }
}

/** Toucher avec enfoncement, sans onde Material. `label` : lu quand le contenu n'a pas de texte. */
fun Modifier.tap(
    enabled: Boolean = true, label: String? = null, pressed: Float = 0.93f, onLongClick: (() -> Unit)? = null, onClick: () -> Unit,
): Modifier = composed {
    val interaction = remember { MutableInteractionSource() }
    @OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
    springPress(interaction, pressed)
        .combinedClickable(interactionSource = interaction, indication = null, enabled = enabled, role = Role.Button, onLongClick = onLongClick, onClick = onClick)
        .then(if (label != null) Modifier.semantics { contentDescription = label } else Modifier)
}

/** Appui long seul (menu d'une ligne) ; annoncé au lecteur d'écran. */
fun Modifier.longPress(label: String, action: () -> Unit): Modifier = composed {
    val run by rememberUpdatedState(action)
    semantics { onLongClick(label) { run(); true } }.pointerInput(Unit) { detectTapGestures(onLongPress = { run() }) }
}

/** Bouton maintenu : l'action se répète (compteurs, balance). */
fun Modifier.repeatingTap(label: String?, enabled: Boolean = true, onClick: () -> Unit): Modifier = composed {
    val action by rememberUpdatedState(onClick)
    val scope = rememberCoroutineScope()
    var down by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (down && !reduceMotion()) 0.9f else 1f, spring(dampingRatio = 0.5f, stiffness = 500f), label = "press")
    graphicsLayer { scaleX = scale; scaleY = scale }
        .semantics(mergeDescendants = true) {
            role = Role.Button
            label?.let { contentDescription = it }
            if (enabled) onClick { action(); true } else disabled()
        }
        .pointerInput(enabled) {
            if (!enabled) return@pointerInput
            awaitEachGesture {
                awaitFirstDown()
                down = true
                var repeated = false
                val job = scope.launch {
                    delay(420)
                    while (true) { repeated = true; action(); delay(80) }
                }
                val up = waitForUpOrCancellation()
                job.cancel()
                down = false
                if (up != null && !repeated) action()
            }
        }
}

// MARK: Titres et lignes

/** Titre d'un bloc, avec une note ou une action à droite ; dessous si la largeur manque. */
@Composable
fun SectionHead(title: String, modifier: Modifier = Modifier, size: Int = 24, note: String? = null, trailing: (@Composable RowScope.() -> Unit)? = null) {
    val end = trailing ?: note?.let { text -> { NoteText(text) } }
    Layout(
        {
            Text(title, Modifier.semantics { heading() }, style = Type.display(size), color = Theme.palette.ink)
            if (end != null) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp), content = end)
        },
        modifier.fillMaxWidth().padding(horizontal = 4.dp),
    ) { children, constraints ->
        val width = constraints.maxWidth
        val loose = Constraints(maxWidth = width)
        val gap = 10.dp.roundToPx()
        val side = children.getOrNull(1)?.measure(loose)
        val inline = side == null || children[0].maxIntrinsicWidth(Constraints.Infinity) + gap + side.width <= width
        val head = children[0].measure(if (inline && side != null) Constraints(maxWidth = width - gap - side.width) else loose)
        if (inline) {
            val height = maxOf(32.dp.roundToPx(), head.height, side?.height ?: 0)
            layout(width, height) {
                head.placeRelative(0, (height - head.height) / 2)
                side?.placeRelative(width - side.width, (height - side.height) / 2)
            }
        } else layout(width, head.height + 2.dp.roundToPx() + (side?.height ?: 0)) {
            head.placeRelative(0, 0)
            side?.placeRelative(0, head.height + 2.dp.roundToPx())
        }
    }
}

/** Action en texte, à droite d'un titre ou au pied d'une carte ; 44 dp sous le doigt. */
@Composable
fun TextAction(text: String, modifier: Modifier = Modifier, icon: String? = null, color: Color = Theme.palette.accent, style: TextStyle = Type.sub(FontWeight.SemiBold), onClick: () -> Unit) =
    Row(modifier.tap(onClick = onClick).heightIn(min = 44.dp), Arrangement.spacedBy(3.dp), Alignment.CenterVertically) {
        Text(text, style = style, color = color)
        icon?.let { Ico(it, 15.dp, tint = color) }
    }

/** Petite note grise. */
@Composable
fun NoteText(text: String, modifier: Modifier = Modifier, color: Color = Theme.palette.muted, align: TextAlign? = null) =
    Text(text, modifier, style = Type.note(), color = color, textAlign = align)

/** Lignes d'une même carte, séparées par un filet. */
@Composable
fun RowCard(modifier: Modifier = Modifier, padding: Dp = 18.dp, content: @Composable () -> Unit) {
    val line = Theme.palette.line
    // Positions des filets, posées à la mesure et lues au dessin.
    val breaks = remember { mutableStateOf(emptyList<Int>()) }
    Layout(
        content,
        modifier.fillMaxWidth().cardBackground().padding(horizontal = padding, vertical = 4.dp)
            .drawWithCache { onDrawBehind { breaks.value.forEach { drawRect(line, Offset(0f, it.toFloat()), Size(size.width, 1.dp.toPx())) } } },
    ) { children, constraints ->
        val placed = children.map { it.measure(constraints.copy(minHeight = 0)) }.filter { it.height > 0 }
        val gap = 1.dp.roundToPx()
        var y = 0
        val tops = placed.mapIndexed { i, row -> (if (i == 0) 0 else y + gap).also { y = it + row.height } }
        breaks.value = tops.drop(1).map { it - gap }
        layout(constraints.maxWidth, y) { placed.forEachIndexed { i, row -> row.placeRelative(0, tops[i]) } }
    }
}

/** Ligne : pastille, titre, détail, contrôle à droite. */
@Composable
fun MarketRow(
    title: String, modifier: Modifier = Modifier, detail: String? = null, detailColor: Color = Theme.palette.muted, minHeight: Dp = 60.dp,
    titleColor: Color = Theme.palette.ink, leading: (@Composable () -> Unit)? = null, trailing: (@Composable RowScope.() -> Unit)? = null,
) {
    Row(
        modifier.fillMaxWidth().heightIn(min = minHeight).padding(vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(13.dp),
    ) {
        leading?.invoke()
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Text(title, style = Type.body(FontWeight.SemiBold), color = titleColor)
            if (!detail.isNullOrEmpty()) Text(detail, style = Type.note(), color = detailColor)
        }
        trailing?.invoke(this)
    }
}

/** Chevron d'une ligne qui ouvre un écran. */
@Composable
fun RowChevron() = Ico("right", 18.dp, tint = Theme.palette.muted)

/** Ligne qui ouvre un écran ou lance une action. */
@Composable
fun LinkRow(
    title: String, modifier: Modifier = Modifier, detail: String? = null, icon: String? = null, art: String? = null, tint: Tint = Theme.palette.neutral,
    value: String? = null, enabled: Boolean = true, chevron: Boolean = true, onClick: () -> Unit,
) = MarketRow(
    title, modifier.graphicsLayer { alpha = if (enabled) 1f else 0.5f }.tap(enabled, pressed = 0.98f, onClick = onClick), detail,
    leading = when {
        art != null -> ({ ArtTile(Glyph.Food(art), tint) })
        icon != null -> ({ ArtTile(Glyph.Icon(icon), tint) })
        else -> null
    },
) {
    value?.let { Text(it, Modifier.widthIn(max = 150.dp), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.muted, textAlign = TextAlign.End) }
    if (chevron) RowChevron()
}

/** Interrupteur vert du marché. */
@Composable
fun MarketSwitch(checked: Boolean, enabled: Boolean = true) {
    val reduce = reduceMotion()
    val track by animateColorAsState(if (checked) Color(0xFF3B9157) else Theme.palette.muted.copy(alpha = 0.32f), label = "track")
    val x by animateFloatAsState(if (checked) 22f else 2f, if (reduce) tween(0) else spring(dampingRatio = 0.65f, stiffness = Spring.StiffnessMedium), label = "thumb")
    Box(Modifier.size(52.dp, 32.dp).graphicsLayer { alpha = if (enabled) 1f else 0.4f }.background(track, CircleShape)) {
        Box(Modifier.offset(x = x.dp, y = 2.dp).size(28.dp).shadowed(Color.White, 14.dp, Color.Black.copy(alpha = 0.18f), 4.dp, 2.dp))
    }
}

/** Ligne d'interrupteur : titre, détail, bascule verte. */
@Composable
fun SwitchRow(
    title: String, checked: Boolean, modifier: Modifier = Modifier, detail: String? = null, enabled: Boolean = true,
    leading: (@Composable () -> Unit)? = null, onChange: (Boolean) -> Unit,
) {
    val view = rememberHapticView()
    MarketRow(
        title,
        modifier.toggleable(checked, remember { MutableInteractionSource() }, null, enabled, Role.Switch) { Haptics.tick(view); onChange(it) },
        detail, leading = leading,
    ) { MarketSwitch(checked, enabled) }
}

/** Compteur : moins, valeur, plus ; maintenu, il défile. */
@Composable
fun MarketStepper(
    label: String, value: String, canDecrease: Boolean, canIncrease: Boolean, modifier: Modifier = Modifier, fill: Color = Theme.palette.well,
    decrease: () -> Unit, increase: () -> Unit,
) {
    val view = rememberHapticView()
    Row(
        modifier.background(fill, CircleShape).semantics { contentDescription = label; stateDescription = value },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        StepButton("minus", stringResource(R.string.android_diminuer), canDecrease, "stepDown") { Haptics.tick(view); decrease() }
        Text(value, Modifier.widthIn(min = 40.dp).padding(horizontal = 2.dp), style = Type.body(FontWeight.Bold), color = Theme.palette.ink, textAlign = TextAlign.Center, maxLines = 1)
        StepButton("plus", stringResource(R.string.android_augmenter), canIncrease, "stepUp") { Haptics.tick(view); increase() }
    }
}

@Composable
private fun StepButton(icon: String, label: String, enabled: Boolean, tag: String, onClick: () -> Unit) =
    Box(Modifier.size(44.dp).repeatingTap(label, enabled, onClick).testTag(tag), contentAlignment = Alignment.Center) {
        Ico(icon, 18.dp, tint = if (enabled) Theme.palette.ink else Theme.palette.muted.copy(alpha = 0.5f))
    }

// MARK: Boutons

sealed interface ButtonKind {
    /** Action principale, tomate. */
    data object Primary : ButtonKind
    /** Carte blanche avec ombre. */
    data object Card : ButtonKind
    /** Creux beige. */
    data object Calm : ButtonKind
    /** Destructif. */
    data object Danger : ButtonKind
    /** Encre foncée. */
    data object Ink : ButtonKind
    /** Encre d'une teinte (« Un verre », « Remplacer les 2 repas »). */
    data class Tinted(val tint: Tint) : ButtonKind
}

/** Bouton pleine largeur du marché, qui s'enfonce avec un ressort. `hugging` : largeur du contenu ; `detail` : seconde ligne. */
@Composable
fun MarketButton(
    text: String, modifier: Modifier = Modifier, icon: String? = null, kind: ButtonKind = ButtonKind.Primary, small: Boolean = false, hugging: Boolean = false,
    enabled: Boolean = true, loading: Boolean = false, detail: String? = null, ink: Color? = null, label: String? = null, art: String? = null, onClick: () -> Unit,
) {
    val p = Theme.palette
    val (fill, color) = when (kind) {
        ButtonKind.Primary -> p.accent to p.onAccent
        ButtonKind.Card -> p.card to p.ink
        ButtonKind.Calm -> p.well to p.ink
        ButtonKind.Danger -> p.tomatoSoft to p.tomatoInk
        ButtonKind.Ink -> p.ink to p.paper
        is ButtonKind.Tinted -> kind.tint.ink to kind.tint.soft
    }
    val content = if (enabled) ink ?: color else p.muted
    val corner = if (small) 22.dp else 28.dp
    Box(
        modifier.then(if (hugging) Modifier else Modifier.fillMaxWidth()).tap(enabled && !loading, label, pressed = 0.95f, onClick = onClick)
            .then(if (kind == ButtonKind.Card && enabled) Modifier.cardBackground(corner) else Modifier.background(if (enabled) fill else p.well, RoundedCornerShape(corner)))
            .heightIn(min = if (small) 44.dp else 56.dp)
            .padding(horizontal = if (small) 17.dp else if (hugging) 20.dp else 14.dp, vertical = if (small) 6.dp else 10.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (loading) CircularProgressIndicator(Modifier.size(22.dp), color = content, strokeWidth = 2.5.dp)
        else Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(if (detail == null) 9.dp else 10.dp)) {
            art?.let { FoodImage(it, 34.dp) }
            icon?.let { Ico(it, if (small) 18.dp else 21.dp, tint = content) }
            Column(horizontalAlignment = if (detail == null) Alignment.CenterHorizontally else Alignment.Start) {
                Text(text, style = if (small) Type.sub(FontWeight.Bold) else Type.body(FontWeight.Bold), color = content, textAlign = if (detail == null) TextAlign.Center else null)
                detail?.let { Text(it, style = Type.note(FontWeight.Medium), color = content) }
            }
        }
    }
}

enum class RoundKind { CARD, WELL, ACCENT, CLEAR }

/** Rond de 44 dp : pictogramme seul, libellé lu. */
@Composable
fun RoundButton(
    label: String, icon: String, modifier: Modifier = Modifier, kind: RoundKind = RoundKind.CARD, tint: Color? = null, side: Dp = 44.dp, iconSize: Dp = 22.dp,
    enabled: Boolean = true, onClick: () -> Unit,
) = RoundLabel(icon, modifier.tap(enabled, label, onClick = onClick), kind, tint?.let { if (enabled) it else it.copy(alpha = 0.35f) } ?: if (enabled) null else Theme.palette.muted.copy(alpha = 0.45f), side, iconSize)

/** Le rond seul, dans une ligne ou une carte déjà touchable. */
@Composable
fun RoundLabel(icon: String, modifier: Modifier = Modifier, kind: RoundKind = RoundKind.CARD, tint: Color? = null, side: Dp = 44.dp, iconSize: Dp = 22.dp) {
    val background = when (kind) {
        RoundKind.CARD -> Modifier.cardBackground(side / 2)
        RoundKind.WELL -> Modifier.background(Theme.palette.well, CircleShape)
        RoundKind.ACCENT -> Modifier.background(Theme.palette.accent, CircleShape)
        RoundKind.CLEAR -> Modifier
    }
    Box(modifier.size(side).then(background), contentAlignment = Alignment.Center) {
        CapFont(1.3f) { Ico(icon, iconSize, tint = tint ?: if (kind == RoundKind.ACCENT) Theme.palette.onAccent else Theme.palette.ink) }
    }
}

// MARK: Pastilles, puces, choix

/** Pastille d'état. */
@Composable
fun Tag(text: String, modifier: Modifier = Modifier, icon: String? = null, tint: Tint = Theme.palette.budget) {
    Row(
        modifier.background(tint.soft, RoundedCornerShape(50)).heightIn(min = 28.dp).padding(horizontal = 11.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        icon?.let { Ico(it, 15.dp, tint = tint.ink) }
        Text(text, style = Type.note(FontWeight.Bold), color = tint.ink)
    }
}

/** Puce à toucher ; encre foncée quand elle est choisie. `inset` : sur une carte, fond creux au lieu du blanc. */
@Composable
fun Chip(
    text: String, isOn: Boolean = false, modifier: Modifier = Modifier, art: String? = null, icon: String? = null, inset: Boolean = false,
    enabled: Boolean = true, trailing: String? = null, onClick: () -> Unit,
) {
    val view = rememberHapticView()
    val p = Theme.palette
    val fill by animateColorAsState(if (isOn) p.ink else if (inset) p.well else p.card, tween(160), label = "chip")
    val interaction = remember { MutableInteractionSource() }
    val color = if (isOn) p.paper else p.ink
    // Pas de poids sur le texte : dans une rangée qui défile, la largeur est infinie et le texte tomberait à zéro.
    Box(
        modifier.springPress(interaction).selectable(isOn, interaction, null, enabled, Role.Button) { Haptics.tick(view); onClick() }
            .then(if (isOn || inset) Modifier.background(fill, RoundedCornerShape(22.dp)) else Modifier.cardBackground(22.dp, fill))
            .heightIn(min = 44.dp).padding(start = if (art == null) 16.dp else 10.dp, end = 16.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        Row(Modifier.padding(end = if (trailing == null) 0.dp else 23.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp)) {
            art?.let { FoodImage(it, 26.dp) }
            icon?.let { Ico(it, 18.dp, tint = color) }
            Text(text, style = Type.sub(FontWeight.SemiBold), color = color)
        }
        trailing?.let { Ico(it, 16.dp, Modifier.align(Alignment.CenterEnd), tint = color) }
    }
}

/** Puces à la ligne, autant que la largeur le permet. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun Wrap(modifier: Modifier = Modifier, spacing: Dp = 8.dp, content: @Composable () -> Unit) =
    FlowRow(modifier, Arrangement.spacedBy(spacing), Arrangement.spacedBy(spacing)) { content() }

class Segment<T>(val value: T, val text: String, val tag: String? = null)

/** Choix exclusif : pastille blanche qui glisse d'un segment à l'autre ; empilé si les libellés ne tiennent pas. */
@Composable
fun <T> SegmentBar(options: List<Segment<T>>, selection: T, modifier: Modifier = Modifier, onChange: (T) -> Unit) {
    val view = rememberHapticView()
    val measurer = rememberTextMeasurer()
    val style = Type.sub(FontWeight.SemiBold)
    val p = Theme.palette
    val index = options.indexOfFirst { it.value == selection }
    val reduce = reduceMotion()
    val shown by animateFloatAsState(index.coerceAtLeast(0).toFloat(), if (reduce) tween(0) else spring(dampingRatio = 0.72f, stiffness = 320f), label = "segment")
    val thumb = if (p.paper.luminance() < 0.5f) Color(0xFF4A514C) else p.card
    BoxWithConstraints(modifier.fillMaxWidth().background(p.well, RoundedCornerShape(24.dp)).padding(4.dp)) {
        val density = LocalDensity.current
        val cell = (constraints.maxWidth - with(density) { 2.dp.roundToPx() } * (options.size - 1)) / options.size
        val room = cell - with(density) { 8.dp.roundToPx() }
        // Un mot un peu trop long rétrécit à peine ; au-delà, une option par ligne.
        val stacked = options.any { measurer.measure(it.text, style, maxLines = 1, softWrap = false).size.width * 0.9f > room }
        val row = maxOf(44.dp, with(density) { (style.lineHeight.toPx() + 14.dp.toPx()).toDp() })
        val width = if (stacked) maxWidth else with(density) { cell.toDp() }
        if (index >= 0) Box(
            Modifier.graphicsLayer {
                if (stacked) translationY = shown * (row + 2.dp).toPx() else translationX = shown * (cell + 2.dp.toPx())
            }.size(width, row).shadowed(thumb, 20.dp, Color.Black.copy(alpha = 0.12f), 7.dp, 2.dp),
        )
        val cells: @Composable (Modifier) -> Unit = { size ->
            options.forEach { option ->
                val on = option.value == selection
                Box(
                    size.height(row).selectable(on, remember { MutableInteractionSource() }, null, role = Role.RadioButton) { if (!on) { Haptics.tick(view); onChange(option.value) } }
                        .then(option.tag?.let { Modifier.testTag(it) } ?: Modifier).padding(horizontal = 4.dp),
                    contentAlignment = Alignment.Center,
                ) { FitText(option.text, style, color = p.ink, minScale = 0.6f, textAlign = TextAlign.Center) }
            }
        }
        if (stacked) Column(verticalArrangement = Arrangement.spacedBy(2.dp)) { cells(Modifier.fillMaxWidth()) }
        else Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) { cells(Modifier.weight(1f)) }
    }
}

// MARK: Coche, jauges, macros

/** Rond à cocher : anneau vide, puis disque vert qui saute. */
@Composable
fun CheckCircle(isOn: Boolean, side: Dp = 28.dp, modifier: Modifier = Modifier) {
    val reduce = reduceMotion()
    val p = Theme.palette
    val on by animateFloatAsState(if (isOn) 1f else 0f, if (reduce) tween(0) else spring(dampingRatio = 0.45f, stiffness = 420f), label = "check")
    Box(
        modifier.size(side).graphicsLayer { val s = 1 + 0.08f * on; scaleX = s; scaleY = s }
            .background(if (isOn) p.check else p.card, CircleShape).border(2.5.dp, if (isOn) p.check else p.muted.copy(alpha = 0.45f), CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        CapFont(1f) { Ico("check", side * 0.6f, Modifier.graphicsLayer { alpha = on.coerceIn(0f, 1f); val s = 0.4f + 0.6f * on; scaleX = s; scaleY = s }, tint = Color.White) }
    }
}

/** Anneau de progression, rempli à l'apparition ; contenu au centre. */
@Composable
fun MarketRing(
    value: Double, modifier: Modifier = Modifier, side: Dp = 140.dp, line: Dp = 17.dp, color: Color = Theme.palette.leafBar, track: Color = Theme.palette.well,
    center: @Composable () -> Unit = {},
) {
    val reduce = reduceMotion()
    val shown = remember { Animatable(if (reduce) value.toFloat() else 0f) }
    LaunchedEffect(value) { if (reduce) shown.snapTo(value.toFloat()) else shown.animateTo(value.toFloat(), spring(dampingRatio = 0.8f, stiffness = 60f)) }
    Box(modifier.size(side), contentAlignment = Alignment.Center) {
        Canvas(Modifier.size(side)) {
            val stroke = Stroke(line.toPx(), cap = StrokeCap.Round)
            val inset = Offset(line.toPx() / 2, line.toPx() / 2)
            val arc = Size(size.width - line.toPx(), size.height - line.toPx())
            drawArc(track, 0f, 360f, false, inset, arc, style = stroke)
            val sweep = shown.value.coerceIn(0f, 1f) * 360
            if (sweep > 0.5f) drawArc(color, -90f, sweep, false, inset, arc, style = stroke)
        }
        Box(Modifier.padding(line + 6.dp)) { CapFont(1.25f, center) }
    }
}

/** Jauge pleine largeur, remplie à l'apparition. */
@Composable
fun MarketBar(value: Double, modifier: Modifier = Modifier, fill: Color = Theme.palette.leafBar, track: Color = Theme.palette.well, height: Int = 10) =
    FillingBar(value, fill, track, height, modifier)

/** Très grande taille de texte : colonnes empilées. */
private const val StackedFont = 1.6f

/** Une macro de `MacroGauges` : mangé, cible facultative. */
class GaugeValue(val title: String, val value: Double, val target: Double?, val tint: Tint)

/**
 * Macros en ligne : nom, mangé sur cible, filet de couleur. Même disposition pour toutes : quantités à droite des noms si chacune tient,
 * sinon toutes dessous. Choix fait cible atteinte (« 196/196 ») : la ligne ne change pas d'allure au fil des repas cochés.
 */
@Composable
fun MacroGauges(gauges: List<GaugeValue>, modifier: Modifier = Modifier) {
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val name = Type.caption(FontWeight.SemiBold)
    val eaten = Type.caption(FontWeight.Bold)
    val aim = Type.caption()
    val wide = remember(gauges.map { Triple(it.title, it.value.roundToInt().toString().length, it.target) }, density, name) {
        fun width(text: String, style: TextStyle) = measurer.measure(text, style, maxLines = 1, softWrap = false).size.width
        gauges.maxOf { gauge ->
            val target = gauge.target?.let { Format.number(it, 0) }
            val most = maxOf(width(Format.number(gauge.value, 0), eaten), target?.let { width(it, eaten) } ?: 0)
            width(gauge.title, name) + most + (target?.let { width("/$it", aim) } ?: 0)
        }
    }
    BoxWithConstraints(modifier.fillMaxWidth()) {
        val gap = 14.dp
        // 6 dp au moins entre le nom et la quantité.
        val stacked = density.fontScale >= StackedFont
        val inline = with(density) { wide.toDp() } + 6.dp <= if (stacked) maxWidth else (maxWidth - gap * (gauges.size - 1)) / gauges.size
        EvenRow(spacing = gap) { gauges.forEach { MacroGauge(it, inline, name, eaten, aim) } }
    }
}

@Composable
private fun MacroGauge(gauge: GaugeValue, inline: Boolean, name: TextStyle, eaten: TextStyle, aim: TextStyle) {
    val spoken = "${gauge.title}, ${Format.grams(gauge.value)}" + (gauge.target?.let { " / ${Format.grams(it)}" } ?: "")
    val amount: @Composable () -> Unit = {
        Row {
            RollingText(Format.number(gauge.value, 0), eaten.copy(color = Theme.palette.ink))
            gauge.target?.let { androidx.compose.material3.Text("/${Format.number(it, 0)}", style = aim, color = Theme.palette.muted, maxLines = 1, softWrap = false) }
        }
    }
    Column(Modifier.clearAndSetSemantics { contentDescription = spoken }, Arrangement.spacedBy(6.dp)) {
        if (inline) Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            Text(gauge.title, style = name, color = gauge.tint.ink, maxLines = 1)
            amount()
        } else Column {
            Text(gauge.title, style = name, color = gauge.tint.ink, maxLines = 1)
            amount()
        }
        if (gauge.target != null && gauge.target > 0) MarketBar(gauge.value / gauge.target, fill = gauge.tint.bar, height = 6)
    }
}

/** Tuile de macro : nom, grammes, cible, filet de couleur ; sans cible, nom et grammes seuls. */
@Composable
fun MacroTile(title: String, value: Double, target: Double?, tint: Tint, modifier: Modifier = Modifier, bar: Boolean = target != null) {
    val spoken = "$title, ${Format.grams(value)}" + (target?.let { " / ${Format.grams(it)}" } ?: "")
    Column(modifier.clearAndSetSemantics { contentDescription = spoken }.background(tint.soft, RoundedCornerShape(20.dp)).padding(horizontal = 13.dp, vertical = 13.dp), Arrangement.spacedBy(3.dp)) {
        app.shreddish.ui.FitText(title, Type.note(FontWeight.Bold), color = tint.ink)
        RollingText(Format.grams(value), Type.display(24).copy(color = Theme.palette.ink))
        if (target != null) androidx.compose.material3.Text("/ ${Format.grams(target)}", style = Type.note(), color = Theme.palette.ink, maxLines = 1, softWrap = false)
        if (bar && target != null && target > 0) MarketBar(value / target, Modifier.padding(top = 5.dp), fill = tint.bar, track = Theme.palette.card.copy(alpha = 0.7f), height = 6)
    }
}

/** Colonnes égales, de même hauteur ; empilées en très grande taille de texte. */
@Composable
fun EvenRow(modifier: Modifier = Modifier, spacing: Dp = 12.dp, stackFrom: Float = StackedFont, content: @Composable () -> Unit) {
    val stacked = LocalDensity.current.fontScale >= stackFrom
    Layout(content, modifier.fillMaxWidth()) { children, constraints ->
        val gap = spacing.roundToPx()
        val width = constraints.maxWidth
        if (children.isEmpty()) return@Layout layout(width, 0) {}
        if (stacked) {
            val placed = children.map { it.measure(Constraints.fixedWidth(width)) }
            layout(width, placed.sumOf { it.height } + gap * (placed.size - 1)) {
                var y = 0
                placed.forEach { it.placeRelative(0, y); y += it.height + gap }
            }
        } else {
            val cell = (width - gap * (children.size - 1)) / children.size
            val height = children.maxOf { it.maxIntrinsicHeight(cell) }
            val placed = children.map { it.measure(Constraints(cell, cell, height, Constraints.Infinity)) }
            layout(width, placed.maxOf { it.height }) { placed.forEachIndexed { i, item -> item.placeRelative(i * (cell + gap), 0) } }
        }
    }
}

/** Message coloré : pictogramme ou dessin, titre, texte, actions, croix facultative. */
@Composable
fun NoticeCard(
    message: String, modifier: Modifier = Modifier, tint: Tint = Theme.palette.action, art: String? = null, icon: String? = null, title: String? = null,
    dismiss: (() -> Unit)? = null, actions: (@Composable ColumnScope.() -> Unit)? = null,
) = SoftCard(tint, modifier, padding = 16.dp, spacing = 14.dp) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        art?.let { FoodImage(it, 44.dp) }
        icon?.let { Ico(it, 24.dp, tint = tint.ink) }
        Column(Modifier.weight(1f).align(Alignment.CenterVertically), Arrangement.spacedBy(3.dp)) {
            title?.let { Text(it, style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink) }
            Text(message, style = Type.sub(), color = if (title == null) Theme.palette.ink else tint.ink)
        }
        dismiss?.let { RoundButton(stringResource(R.string.fermer), "x", Modifier.offset(x = 8.dp, y = (-8).dp), RoundKind.CLEAR, onClick = it) }
    }
    actions?.invoke(this)
}

// MARK: Menus et grilles

/** Menu d'une ligne ou d'un bouton : carte aux grands coins. */
@Composable
fun MarketMenu(open: Boolean, dismiss: () -> Unit, content: @Composable ColumnScope.() -> Unit) =
    DropdownMenu(open, dismiss, containerColor = Theme.palette.card, shape = RoundedCornerShape(22.dp), content = content)

@Composable
fun MenuItem(text: String, modifier: Modifier = Modifier, icon: String? = null, danger: Boolean = false, selected: Boolean = false, onClick: () -> Unit) {
    val color = if (danger) Theme.palette.tomatoInk else Theme.palette.ink
    DropdownMenuItem(
        { Text(text, style = Type.body(FontWeight.Medium), color = color) }, onClick, modifier,
        leadingIcon = icon?.let { { Ico(it, 20.dp, tint = color) } }, trailingIcon = if (selected) ({ Ico("check", 18.dp, tint = Theme.palette.check) }) else null,
    )
}

/** Tuiles de même hauteur par rangée, autant de colonnes que la largeur en tient (`GridItem(.adaptive)` iOS). */
@Composable
fun TileGrid(min: Dp, modifier: Modifier = Modifier, spacing: Dp = 10.dp, content: @Composable () -> Unit) = Layout(content, modifier.fillMaxWidth()) { measurables, constraints ->
    val gap = spacing.roundToPx()
    // Très grande police : tuiles plus larges, donc moins nombreuses.
    val least = (min.toPx() * if (fontScale >= 1.6f) 1.5f else 1f).toInt()
    val columns = ((constraints.maxWidth + gap) / (least + gap)).coerceAtLeast(1)
    val width = (constraints.maxWidth - gap * (columns - 1)) / columns
    val rows = measurables.chunked(columns).map { row ->
        val height = row.maxOf { it.minIntrinsicHeight(width) }
        row.map { it.measure(Constraints.fixed(width, height)) }
    }
    val total = rows.sumOf { it.first().height } + gap * (rows.size - 1).coerceAtLeast(0)
    layout(constraints.maxWidth, total) {
        var y = 0
        for (row in rows) {
            row.forEachIndexed { i, tile -> tile.placeRelative(i * (width + gap), y) }
            y += row.first().height + gap
        }
    }
}
