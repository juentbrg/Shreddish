package app.shreddish.ui.meal

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import app.shreddish.AppModel.ReportState
import app.shreddish.R
import app.shreddish.core.BackendProtocol
import app.shreddish.core.ReportReason
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.PillButton
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.theme.Theme

/**
 * « Signaler ce repas » (spec 032, 2026-12-22 ; règle Google Play sur le contenu généré par IA) : un motif, un
 * commentaire facultatif, envoyés au serveur avec le contenu du repas.
 */
@Composable
fun ReportMealScreen(mealName: String, state: ReportState, send: (ReportReason, String) -> Unit, back: () -> Unit) {
    var reason by rememberSaveable { mutableStateOf<ReportReason?>(null) }
    var comment by rememberSaveable { mutableStateOf("") }
    PushedScreen(stringResource(R.string.signaler_ce_repas), back, inline = true, closeLabel = if (state == ReportState.SENT) stringResource(R.string.fermer) else null) {
        if (state == ReportState.SENT) {
            FormSection {
                FormRow(
                    stringResource(R.string.merci_signalement_envoye), Modifier.semantics { liveRegion = LiveRegionMode.Polite }.testTag("reportSent"),
                    leading = Icons.Outlined.CheckCircle,
                )
            }
            return@PushedScreen
        }
        Text(mealName, style = MaterialTheme.typography.titleMedium, color = Theme.palette.ink)
        FormSection(stringResource(R.string.qu_est_ce_qui_ne_va_pas)) {
            ReportReason.entries.forEachIndexed { index, option ->
                if (index > 0) RowDivider()
                FormRow(
                    reasonLabel(option),
                    Modifier.selectable(reason == option, enabled = state != ReportState.SENDING, role = Role.RadioButton) { reason = option }.testTag("reportReason-${option.raw}"),
                ) { if (reason == option) Icon(Icons.Outlined.Check, null, tint = Theme.palette.accent) }
            }
        }
        FormSection(footer = stringResource(R.string.le_contenu_du_repas_et_ton_commentaire)) {
            androidx.compose.material3.TextField(
                comment, { comment = it.take(BackendProtocol.MAX_REPORT_COMMENT) }, Modifier.fillMaxWidth().heightIn(min = 96.dp).testTag("reportComment"),
                enabled = state != ReportState.SENDING, placeholder = { Text(stringResource(R.string.commentaire_facultatif), color = Theme.palette.muted) },
                colors = androidx.compose.material3.TextFieldDefaults.colors(
                    focusedContainerColor = androidx.compose.ui.graphics.Color.Transparent, unfocusedContainerColor = androidx.compose.ui.graphics.Color.Transparent,
                    disabledContainerColor = androidx.compose.ui.graphics.Color.Transparent,
                    focusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent, unfocusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent,
                    disabledIndicatorColor = androidx.compose.ui.graphics.Color.Transparent,
                ),
            )
        }
        if (state == ReportState.FAILED) Text(
            stringResource(R.string.envoi_impossible_reessaie_plus_tard), Modifier.padding(horizontal = 4.dp).semantics { liveRegion = LiveRegionMode.Polite }.testTag("reportError"),
            style = MaterialTheme.typography.bodyMedium, color = Theme.palette.tomatoInk,
        )
        PillButton(stringResource(R.string.envoyer), Modifier.testTag("sendReport"), enabled = reason != null && state != ReportState.SENDING, loading = state == ReportState.SENDING) {
            reason?.let { send(it, comment) }
        }
    }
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
