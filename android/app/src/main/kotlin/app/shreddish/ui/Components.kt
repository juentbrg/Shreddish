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
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.unit.isSpecified
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import app.shreddish.ui.theme.Theme

/** Carte blanche à coins arrondis (`.card()` iOS). */
@Composable
fun Card(modifier: Modifier = Modifier, padding: Int = 16, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(padding.dp),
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

/** Titre de section en petites capitales (`ListHeader` iOS). */
@Composable
fun SectionHeader(text: String, modifier: Modifier = Modifier) {
    Text(
        text.uppercase(),
        style = MaterialTheme.typography.labelSmall,
        color = Theme.palette.muted,
        modifier = modifier.padding(start = 4.dp, top = 12.dp, bottom = 2.dp),
    )
}

/**
 * Texte sur plusieurs lignes, coupé entre les mots seulement : réduit juste assez pour que le mot le plus long tienne
 * sur une ligne (« Kalibrierung » dans une tuile, très grande police), jusqu'à `minScale`.
 */
@Composable
fun WordFitText(
    text: String, style: androidx.compose.ui.text.TextStyle, modifier: Modifier = Modifier, color: androidx.compose.ui.graphics.Color = androidx.compose.ui.graphics.Color.Unspecified,
    fontWeight: androidx.compose.ui.text.font.FontWeight? = null, minScale: Float = 0.6f,
) {
    // Réduction pas à pas tant qu'une ligne se termine au milieu d'un mot (sans sous-composition : les rangées de
    // tuiles mesurent leur hauteur intrinsèque).
    var scale by androidx.compose.runtime.remember(text, style) { androidx.compose.runtime.mutableFloatStateOf(1f) }
    Text(
        text, modifier, color = color, fontWeight = fontWeight,
        style = style.copy(fontSize = style.fontSize * scale, lineHeight = if (style.lineHeight.isSpecified) style.lineHeight * scale else style.lineHeight),
        onTextLayout = { layout ->
            val broken = (0 until layout.lineCount - 1).any { line ->
                val end = layout.getLineEnd(line)
                end in 1 until text.length && text[end - 1].isLetterOrDigit() && text[end].isLetterOrDigit()
            }
            if (broken && scale > minScale) scale = maxOf(minScale, scale - 0.05f)
        },
    )
}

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
    Text(
        text, modifier.heightIn(min = fullHeight).wrapContentHeight().drawWithContent { if (ready) drawContent() }, color = color, fontWeight = fontWeight, textAlign = textAlign,
        style = style.copy(fontSize = style.fontSize * scale, lineHeight = if (style.lineHeight.isSpecified) style.lineHeight * scale else style.lineHeight),
        maxLines = 1, softWrap = false, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
        onTextLayout = { layout ->
            if ((layout.didOverflowWidth || layout.isLineEllipsized(0)) && scale > minScale) scale = maxOf(minScale, scale - 0.05f) else ready = true
        },
    )
}
