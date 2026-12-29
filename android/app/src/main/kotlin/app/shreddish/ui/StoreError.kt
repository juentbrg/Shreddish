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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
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
import app.shreddish.ui.market.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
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
    val p = Theme.palette
    Column(Modifier.fillMaxSize().background(p.paper).verticalScroll(rememberScrollState())) {
        Box(Modifier.fillMaxWidth().background(p.neutral.soft).statusBarsPadding().padding(top = 60.dp, bottom = 34.dp), contentAlignment = Alignment.Center) { FoodImage("bocal", 150.dp, Modifier.rotate(-14f)) }
        FieldEdge(p.neutral)
        Column(Modifier.marketColumn(520.dp).navigationBarsPadding().padding(vertical = 18.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
            CapFont(1.5f) { Text(stringResource(R.string.impossible_d_ouvrir_tes_donnees), Modifier.semantics { heading() }, style = Type.display(32), color = p.ink, textAlign = TextAlign.Center) }
            Text(stringResource(R.string.tes_repas_pesees_et_reglages_n_ont), style = Type.body(), color = p.muted, textAlign = TextAlign.Center)
            if (resetFailed) NoticeCard(stringResource(R.string.la_reinitialisation_a_echoue), icon = "alert", tint = p.action)
            MarketButton(stringResource(R.string.reessayer), Modifier.padding(top = 10.dp).testTag("storeRetry"), onClick = retry)
            if (files.isNotEmpty()) {
                val title = stringResource(R.string.exporter_le_fichier_brut)
                MarketButton(title, icon = "share", kind = ButtonKind.Card) { shareFiles(context, files, title) }
            }
            TextAction(stringResource(R.string.reinitialiser), Modifier.testTag("storeReset"), color = p.tomatoInk) { confirmReset = true }
        }
    }
    if (confirmReset) ConfirmSheet(
        Glyph.Icon("trash"), stringResource(R.string.reinitialiser_les_donnees), stringResource(R.string.repas_journal_pesees_et_reglages_seront_supprimes), { confirmReset = false }, confirm = stringResource(R.string.tout_supprimer), tag = "confirmReset",
    ) {
        confirmReset = false
        resetFailed = !reset()
        if (!resetFailed) retry()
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
