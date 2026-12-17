package app.shreddish.ui

import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.shreddish.R
import app.shreddish.data.ShreddishDatabase
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.displayAt

/**
 * Base locale illisible au lancement (StoreErrorView iOS, spec 032 S-13) : réessayer, exporter le fichier brut
 * (base, journal WAL, mémoire partagée), ou réinitialiser après confirmation. Remplace le plantage en boucle.
 */
@Composable
fun StoreErrorScreen(retry: () -> Unit, reset: () -> Boolean) {
    val context = LocalContext.current
    var confirmReset by remember { mutableStateOf(false) }
    var resetFailed by remember { mutableStateOf(false) }
    val files = remember { ShreddishDatabase.files(context).filter { it.isFile } }
    Box(Modifier.fillMaxSize().background(Theme.palette.paper).safeDrawingPadding(), contentAlignment = Alignment.TopCenter) {
        Column(
            Modifier.widthIn(max = 560.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp).padding(bottom = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Icon(Icons.Outlined.ErrorOutline, null, tint = Theme.palette.accent, modifier = Modifier.padding(top = 48.dp).size(44.dp))
            Text(
                stringResource(R.string.impossible_d_ouvrir_tes_donnees), color = Theme.palette.ink, textAlign = TextAlign.Center,
                style = MaterialTheme.typography.titleLarge.copy(fontFamily = displayAt(22), fontSize = 22.sp, fontWeight = FontWeight.Bold),
                modifier = Modifier.semantics { heading() },
            )
            Text(
                stringResource(R.string.tes_repas_pesees_et_reglages_n_ont), style = MaterialTheme.typography.bodyMedium,
                color = Theme.palette.muted, textAlign = TextAlign.Center,
            )
            if (resetFailed) Text(stringResource(R.string.la_reinitialisation_a_echoue), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.tomatoInk)
            PillButton(stringResource(R.string.reessayer), Modifier.padding(top = 8.dp).testTag("storeRetry"), onClick = retry)
            if (files.isNotEmpty()) {
                val title = stringResource(R.string.exporter_le_fichier_brut)
                PillButton(title, prominent = false) { shareFiles(context, files, title) }
            }
            Box(
                Modifier.fillMaxWidth().heightIn(min = 52.dp).background(Theme.palette.tomatoSoft, CircleShape)
                    .clickable { confirmReset = true }.testTag("storeReset"),
                contentAlignment = Alignment.Center,
            ) { Text(stringResource(R.string.reinitialiser), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, color = Theme.palette.tomatoInk) }
        }
    }
    if (confirmReset) {
        AlertDialog(
            onDismissRequest = { confirmReset = false },
            title = { Text(stringResource(R.string.reinitialiser_les_donnees)) },
            text = { Text(stringResource(R.string.repas_journal_pesees_et_reglages_seront_supprimes)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmReset = false
                    resetFailed = !reset()
                    if (!resetFailed) retry()
                }) { Text(stringResource(R.string.tout_supprimer), color = app.shreddish.ui.destructiveColor()) }
            },
            dismissButton = { TextButton(onClick = { confirmReset = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

/** Copie des fichiers de la base dans le cache partagé, proposée aux apps de partage. */
private fun shareFiles(context: Context, files: List<java.io.File>, title: String) {
    val folder = java.io.File(context.cacheDir, "shares/database").apply { deleteRecursively(); mkdirs() }
    val uris = ArrayList(files.map { source ->
        val copy = source.copyTo(java.io.File(folder, source.name), overwrite = true)
        androidx.core.content.FileProvider.getUriForFile(context, context.packageName + ".files", copy)
    })
    val send = Intent(Intent.ACTION_SEND_MULTIPLE).setType("application/octet-stream")
        .putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    context.startActivity(Intent.createChooser(send, title))
}
