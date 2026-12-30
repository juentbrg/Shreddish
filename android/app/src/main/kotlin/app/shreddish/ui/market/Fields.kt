package app.shreddish.ui.market

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Slider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ui.FitText
import app.shreddish.ui.Haptics
import app.shreddish.ui.Text
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import kotlin.math.roundToInt

/**
 * Champ de saisie arrondi (`FieldBox` iOS) : libellé au-dessus, unité à droite, liseré bleu au focus. `modifier` porte sur le champ
 * lui-même (étiquettes de test, focus).
 */
@Composable
fun FieldBox(
    value: String, onChange: (String) -> Unit, modifier: Modifier = Modifier, label: String? = null, placeholder: String = "", unit: String? = null,
    icon: String? = null, singleLine: Boolean = true, minLines: Int = 1, style: TextStyle = Type.body(FontWeight.Medium), enabled: Boolean = true,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default, keyboardActions: KeyboardActions = KeyboardActions.Default,
    visualTransformation: VisualTransformation = VisualTransformation.None, spoken: String? = null, error: Boolean = false,
    outer: Modifier = Modifier, trailing: (@Composable RowScope.() -> Unit)? = null,
) {
    val p = Theme.palette
    var focused by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    Column(outer.fillMaxWidth(), Arrangement.spacedBy(6.dp)) {
        label?.let { Text(it, Modifier.padding(start = 6.dp), style = Type.note(FontWeight.SemiBold), color = p.muted) }
        Row(
            Modifier.fillMaxWidth().cardBackground(27.dp)
                .then(if (error) Modifier.border(2.5.dp, p.accent, RoundedCornerShape(27.dp)) else if (focused) Modifier.border(2.5.dp, p.fatBar, RoundedCornerShape(27.dp)) else Modifier)
                .clickable(remember { MutableInteractionSource() }, null, enabled) { focus.requestFocus() }.padding(horizontal = 18.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            icon?.let { Ico(it, 21.dp, tint = p.muted) }
            Box(Modifier.weight(1f).heightIn(min = 54.dp).padding(vertical = 14.dp), contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) {
                    if (singleLine) FitText(placeholder, style, color = p.muted.copy(alpha = 0.8f), minScale = 0.6f)
                    else Text(placeholder, style = style, color = p.muted.copy(alpha = 0.8f), maxLines = 3)
                }
                val name = spoken ?: label ?: placeholder
                BasicTextField(
                    value, onChange, Modifier.fillMaxWidth().focusRequester(focus).onFocusChanged { focused = it.isFocused }.semantics { contentDescription = name }.then(modifier),
                    enabled = enabled, textStyle = style.copy(color = p.ink), singleLine = singleLine, minLines = minLines, keyboardOptions = keyboardOptions,
                    keyboardActions = keyboardActions, visualTransformation = visualTransformation, cursorBrush = SolidColor(p.accent),
                )
            }
            unit?.let { Text(it, style = Type.sub(), color = p.muted) }
            trailing?.invoke(this)
        }
    }
}

/** Poignée à glisser pour changer l'ordre ; « Monter » et « Descendre » pour TalkBack. */
@Composable
fun ReorderGrip(index: Int, count: Int, up: String, down: String, rowHeight: Dp = 58.dp, move: (Int, Int) -> Unit) {
    val view = rememberHapticView()
    val act by rememberUpdatedState(move)
    val now by rememberUpdatedState(index)
    val total by rememberUpdatedState(count)
    var origin by remember { mutableFloatStateOf(0f) }
    var from by remember { mutableStateOf(0) }
    Box(
        Modifier.size(36.dp, 44.dp).pointerInput(Unit) {
            detectVerticalDragGestures(onDragStart = { from = now; origin = 0f }) { change, amount ->
                change.consume()
                origin += amount
                val target = (from + (origin / rowHeight.toPx()).roundToInt()).coerceIn(0, total - 1)
                if (target != now) { Haptics.tick(view); act(now, target) }
            }
        }.semantics {
            customActions = listOfNotNull(
                CustomAccessibilityAction(up) { move(index, index - 1); true }.takeIf { index > 0 },
                CustomAccessibilityAction(down) { move(index, index + 1); true }.takeIf { index < count - 1 },
            )
        },
        contentAlignment = Alignment.Center,
    ) { Ico("grip", 20.dp, tint = Theme.palette.muted, label = stringResource(R.string.android_changer_ordre)) }
}

/** Largeur d'un nombre géant saisi : le champ le suit au plus près, l'unité reste collée au chiffre. */
@Composable
fun numberWidth(text: String, style: TextStyle): Dp {
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    return remember(text, style, density) { with(density) { measurer.measure(text, style, maxLines = 1).size.width.toDp() + 6.dp } }
}

/** Champ sans cadre, posé dans une ligne ou une carte. */
@Composable
fun PlainField(value: String, onChange: (String) -> Unit, placeholder: String, modifier: Modifier, style: androidx.compose.ui.text.TextStyle, number: Boolean = false, enabled: Boolean = true, label: String = placeholder, singleLine: Boolean = true) =
    BasicTextField(
        value, onChange, modifier.semantics { contentDescription = label }, enabled = enabled, singleLine = singleLine, textStyle = style, cursorBrush = SolidColor(Theme.palette.accent),
        keyboardOptions = KeyboardOptions(keyboardType = if (number) KeyboardType.Decimal else KeyboardType.Text, capitalization = androidx.compose.ui.text.input.KeyboardCapitalization.Sentences),
        decorationBox = { inner ->
            Box(contentAlignment = if (style.textAlign == TextAlign.End) Alignment.CenterEnd else Alignment.CenterStart) {
                if (value.isEmpty()) FitText(placeholder, style, color = Theme.palette.muted.copy(alpha = 0.6f), minScale = 0.6f)
                inner()
            }
        },
    )

/** Nombre à taper sans cadre : vidé quand on le touche, valeur d'avant remise si rien n'est tapé. */
@Composable
fun NumberField(value: String, onChange: (String) -> Unit, placeholder: String, modifier: Modifier, style: androidx.compose.ui.text.TextStyle, label: String) {
    var before by remember { mutableStateOf<String?>(null) }
    PlainField(value, onChange, before?.ifEmpty { null } ?: placeholder, modifier.onFocusChanged {
        val kept = before
        if (it.isFocused && kept == null) { before = value; onChange("") }
        else if (!it.isFocused && kept != null) { before = null; if (value.isEmpty()) onChange(kept) }
    }, style, number = true, label = label)
}

/** Curseur : piste épaisse, rond blanc, un cran sous le doigt à chaque pas. La valeur suit le doigt, même si l'enregistrement tarde. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MarketSlider(value: Double, range: ClosedFloatingPointRange<Double>, step: Double, label: String, spoken: (Double) -> String, modifier: Modifier = Modifier, fill: Color = Theme.palette.accent, onChange: (Double) -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    var held by remember { mutableStateOf<Double?>(null) }
    val shown = held ?: value
    val state = spoken(shown)
    Slider(
        shown.toFloat(), { raw ->
            val next = (Math.rint(raw / step) * step).coerceIn(range)
            if (kotlin.math.abs(next - shown) > step / 2) { held = next; Haptics.tick(view); onChange(next) } else if (held == null) held = shown
        },
        modifier.semantics { contentDescription = label; stateDescription = state }, valueRange = range.start.toFloat()..range.endInclusive.toFloat(), onValueChangeFinished = { held = null },
        thumb = { Box(Modifier.size(28.dp).floatingBackground(14.dp, Color.White)) },
        track = { slider ->
            val share = (slider.value - slider.valueRange.start) / (slider.valueRange.endInclusive - slider.valueRange.start)
            Canvas(Modifier.fillMaxWidth().height(8.dp)) {
                drawRoundRect(p.well, cornerRadius = CornerRadius(size.height / 2))
                drawRoundRect(fill, size = Size(size.width * share, size.height), cornerRadius = CornerRadius(size.height / 2))
            }
        },
    )
}
