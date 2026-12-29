package app.shreddish.ui.meal

import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import app.shreddish.AppModel.ReportState
import app.shreddish.R
import app.shreddish.core.BackendProtocol
import app.shreddish.core.ReportReason
import app.shreddish.ui.Haptics
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme

/**
 * « Signaler ce repas » (spec 032, 2026-12-22 ; règle Google Play sur le contenu généré par IA) : un motif, un
 * commentaire facultatif, envoyés au serveur avec le contenu du repas. `replace` : remplacer le repas après l'envoi.
 */
@Composable
fun ReportMealScreen(mealName: String, state: ReportState, send: (ReportReason, String) -> Unit, back: () -> Unit, replace: (() -> Unit)? = null) {
    var reason by rememberSaveable { mutableStateOf<ReportReason?>(null) }
    var comment by rememberSaveable { mutableStateOf("") }
    val view = rememberHapticView()
    val close = LocalSheetClose.current ?: back
    val sending = state == ReportState.SENDING
    SheetPage(stringResource(R.string.qu_est_ce_qui_ne_va_pas), subtitle = mealName, footer = {
        MarketButton(stringResource(R.string.envoyer), Modifier.testTag("sendReport"), enabled = reason != null && !sending, loading = sending) { reason?.let { send(it, comment) } }
    }) {
        RowCard {
            for (option in ReportReason.entries) MarketRow(
                reasonLabel(option),
                Modifier.selectable(reason == option, remember { MutableInteractionSource() }, null, !sending, Role.RadioButton) { Haptics.tick(view); reason = option }.testTag("reportReason-${option.raw}"),
                leading = { ArtTile(Glyph.Icon(reasonIcon(option)), Theme.palette.neutral) },
            ) { CheckCircle(reason == option) }
        }
        FieldBox(
            comment, { comment = it.take(BackendProtocol.MAX_REPORT_COMMENT) }, Modifier.testTag("reportComment"), placeholder = stringResource(R.string.commentaire_facultatif),
            singleLine = false, minLines = 2, enabled = !sending, keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences),
        )
        NoteText(stringResource(R.string.le_contenu_du_repas_et_ton_commentaire), Modifier.padding(horizontal = 4.dp))
        if (state == ReportState.FAILED) NoticeCard(
            stringResource(R.string.envoi_impossible_reessaie_plus_tard), Modifier.fillMaxWidth().semantics { liveRegion = LiveRegionMode.Polite }.testTag("reportError"), icon = "alert",
        )
    }
    if (state == ReportState.SENT) {
        var replacing by remember { mutableStateOf(false) }
        ConfirmSheet(
            Glyph.Icon("flag"), stringResource(R.string.merci_signalement_envoye), if (replace == null) stringResource(R.string.on_verifie_ce_repas) else stringResource(R.string.on_verifie_ce_repas_tu_peux_le),
            { if (replacing) replace?.invoke(); close() }, confirm = if (replace == null) stringResource(R.string.ok) else stringResource(R.string.remplacer_ce_repas), cancel = if (replace == null) null else stringResource(R.string.fermer),
            tint = Theme.palette.leaf, tag = "reportSent",
        ) { replacing = replace != null }
    }
}

private fun reasonIcon(reason: ReportReason) = when (reason) {
    ReportReason.DANGEROUS -> "alert"
    ReportReason.ALLERGEN -> "shield"
    ReportReason.OFFENSIVE -> "ban"
    ReportReason.WRONG -> "list"
    ReportReason.OTHER -> "dots"
}

@Composable
private fun reasonLabel(reason: ReportReason) = stringResource(
    when (reason) {
        ReportReason.DANGEROUS -> R.string.dangereux_ou_immangeable
        ReportReason.ALLERGEN -> R.string.allergene_ou_aliment_exclu
        ReportReason.OFFENSIVE -> R.string.contenu_choquant
        ReportReason.WRONG -> R.string.quantites_ou_recette_incoherentes
        ReportReason.OTHER -> R.string.autre_raison
    },
)
