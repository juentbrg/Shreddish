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
