package app.shreddish.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.unit.isSpecified
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.shreddish.ui.market.cardBackground
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type

/** Carte blanche à coins arrondis (`.card()` iOS). */
@Composable
fun Card(modifier: Modifier = Modifier, padding: Int = 18, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier.fillMaxWidth().cardBackground().padding(padding.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
        content = content,
    )
}

/** Pastille de choix aux couleurs de l'app (`FilterChip` Material, sélection tomate). */
@Composable
fun chipColors() = androidx.compose.material3.FilterChipDefaults.filterChipColors(
    selectedContainerColor = Theme.palette.accent,
    selectedLabelColor = Theme.palette.onAccent,
    labelColor = Theme.palette.ink,
)

/** Titre de section. */
@Composable
fun SectionHeader(text: String, modifier: Modifier = Modifier) {
    Text(
        text, style = Type.display(20, androidx.compose.ui.text.font.FontWeight.Bold), color = Theme.palette.ink,
        modifier = modifier.padding(start = 4.dp, top = 12.dp, bottom = 10.dp),
    )
}

/**
 * Texte de l'app : un mot plus large que sa ligne (« Kalibrierung » dans une tuile, très grande police) rétrécit au lieu d'être coupé en
 * deux. Même forme que le `Text` de Material, à importer à sa place.
 */
@Composable
fun Text(
    text: String, modifier: Modifier = Modifier, color: androidx.compose.ui.graphics.Color = androidx.compose.ui.graphics.Color.Unspecified,
    fontWeight: androidx.compose.ui.text.font.FontWeight? = null, textAlign: androidx.compose.ui.text.style.TextAlign? = null,
    overflow: androidx.compose.ui.text.style.TextOverflow = androidx.compose.ui.text.style.TextOverflow.Clip, maxLines: Int = Int.MAX_VALUE,
    minLines: Int = 1, textDecoration: androidx.compose.ui.text.style.TextDecoration? = null, style: androidx.compose.ui.text.TextStyle = androidx.compose.material3.LocalTextStyle.current,
) {
    val density = androidx.compose.ui.platform.LocalDensity.current
    var scale by androidx.compose.runtime.remember(text, style, density) { androidx.compose.runtime.mutableFloatStateOf(1f) }
    androidx.compose.material3.Text(
        text, modifier, color, fontWeight = fontWeight, textAlign = textAlign, overflow = overflow, maxLines = maxLines, minLines = minLines, textDecoration = textDecoration,
        style = if (scale == 1f) style else style.copy(fontSize = style.fontSize * scale, lineHeight = if (style.lineHeight.isSpecified) style.lineHeight * scale else style.lineHeight),
        onTextLayout = { layout ->
            val room = layout.layoutInput.constraints.maxWidth
            val word = layout.multiParagraph.minIntrinsicWidth
            if (maxLines > 1 && scale > 0.5f && room > 0 && word > room) scale = maxOf(0.5f, scale * room / word * 0.98f)
        },
    )
}

/** Texte à styles mêlés. */
@Composable
fun Text(
    text: androidx.compose.ui.text.AnnotatedString, modifier: Modifier = Modifier, color: androidx.compose.ui.graphics.Color = androidx.compose.ui.graphics.Color.Unspecified,
    textAlign: androidx.compose.ui.text.style.TextAlign? = null, style: androidx.compose.ui.text.TextStyle = androidx.compose.material3.LocalTextStyle.current,
) = androidx.compose.material3.Text(text, modifier, color, textAlign = textAlign, style = style)

/**
 * Texte sur une ligne qui rétrécit jusqu'à `minScale` plutôt que de couper un mot (`minimumScaleFactor` iOS) :
 * « Kohlenhydrate » dans une tuile étroite, « Ausgelassen » dans un bouton. Au-delà : points de suspension.
 */
@Composable
fun FitText(
    text: String, style: androidx.compose.ui.text.TextStyle, modifier: Modifier = Modifier, color: androidx.compose.ui.graphics.Color = androidx.compose.ui.graphics.Color.Unspecified,
    fontWeight: androidx.compose.ui.text.font.FontWeight? = null, minScale: Float = 0.7f,
    textAlign: androidx.compose.ui.text.style.TextAlign? = null,
) {
    var scale by androidx.compose.runtime.remember(text, style) { androidx.compose.runtime.mutableFloatStateOf(1f) }
    var ready by androidx.compose.runtime.remember(text, style) { androidx.compose.runtime.mutableStateOf(false) }
    // Hauteur de la ligne à taille normale gardée : une tuile au titre réduit reste alignée sur ses voisines.
    val measurer = androidx.compose.ui.text.rememberTextMeasurer()
    val full = androidx.compose.runtime.remember(text, style, fontWeight) {
        measurer.measure(text, style.copy(fontWeight = fontWeight ?: style.fontWeight), maxLines = 1, softWrap = false).size.height
    }
    val fullHeight = with(androidx.compose.ui.platform.LocalDensity.current) { full.toDp() }
    androidx.compose.material3.Text(
        text, modifier.heightIn(min = fullHeight).wrapContentHeight().drawWithContent { if (ready) drawContent() }, color = color, fontWeight = fontWeight, textAlign = textAlign,
        style = style.copy(fontSize = style.fontSize * scale, lineHeight = if (style.lineHeight.isSpecified) style.lineHeight * scale else style.lineHeight),
        maxLines = 1, softWrap = false, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
        onTextLayout = { layout ->
            if ((layout.didOverflowWidth || layout.isLineEllipsized(0)) && scale > minScale) scale = maxOf(minScale, scale - 0.05f) else ready = true
        },
    )
}
