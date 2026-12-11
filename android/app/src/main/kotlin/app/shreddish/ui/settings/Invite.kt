package app.shreddish.ui.settings

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.ConfirmationNumber
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.RedeemFailure
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.PageHero
import app.shreddish.ui.PillButton
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.theme.Theme
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/**
 * Réglages → Code d'invitation (spec 031, FR-3110 ; `InviteCodeView` iOS) : saisie en capitales, activation auprès du
 * serveur, fin d'accès affichée une fois actif. `accessEnd` : fin d'accès connue ; `redeem` : null si activé.
 */
@Composable
fun InviteScreen(accessEnd: Instant?, redeem: suspend (String) -> RedeemFailure?, back: () -> Unit) {
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    var code by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf<RedeemFailure?>(null) }
    val active = accessEnd?.takeIf { it.isAfter(Instant.now()) }
    fun activate() {
        if (code.trim().length < 12 || busy) return
        focus.clearFocus()
        busy = true
        failure = null
        scope.launch {
            failure = redeem(code)
            busy = false
            if (failure == null) code = ""
        }
    }
    PushedScreen(stringResource(R.string.code_d_invitation), back) {
        PageHero(Icons.Outlined.ConfirmationNumber, Theme.palette.wheatInk, stringResource(R.string.code_d_invitation), stringResource(R.string.saisis_le_code_recu_pour_activer_l))
        active?.let { end ->
            FormSection {
                FormRow(stringResource(R.string.acces_a_l_ia_jusqu_au, date(end)), Modifier.testTag("inviteAccess"), leading = Icons.Outlined.CheckCircle)
            }
        }
        FormSection(footer = stringResource(R.string.un_code_par_personne_valable_sur_un)) {
            val style = MaterialTheme.typography.titleMedium.copy(color = Theme.palette.ink, fontFamily = FontFamily.Monospace)
            BasicTextField(
                code, { code = it.uppercase() }, Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 14.dp).testTag("inviteCodeField"),
                singleLine = true, textStyle = style, cursorBrush = SolidColor(Theme.palette.accent),
                // Capitales, ni correction ni suggestions : le code se tape tel quel.
                keyboardOptions = KeyboardOptions(
                    capitalization = KeyboardCapitalization.Characters, autoCorrectEnabled = false,
                    keyboardType = KeyboardType.Ascii, imeAction = ImeAction.Done,
                ),
                keyboardActions = KeyboardActions(onDone = { activate() }),
                decorationBox = { inner ->
                    Box(contentAlignment = Alignment.CenterStart) {
                        if (code.isEmpty()) Text("XXXX-XXXX-XXXX", style = style.copy(color = Theme.palette.muted.copy(alpha = 0.55f)))
                        inner()
                    }
                },
            )
        }
        // Code complet (12 caractères au moins) avant d'activer, comme iOS.
        PillButton(stringResource(R.string.activer), Modifier.testTag("redeemInvite"), enabled = code.trim().length >= 12 && !busy) { activate() }
        failure?.let {
            Text(
                stringResource(
                    when (it) {
                        RedeemFailure.INVALID -> R.string.code_invalide_ou_deja_utilise
                        RedeemFailure.TOO_MANY_ATTEMPTS -> R.string.trop_de_tentatives_reessaie_dans_une_heure
                        RedeemFailure.UNREACHABLE -> R.string.connexion_impossible_reessaie_plus_tard
                    },
                ),
                style = MaterialTheme.typography.bodySmall, color = Theme.palette.tomato, modifier = Modifier.testTag("inviteError"),
            )
        }
    }
}

/** Date de fin d'accès, dans la langue de l'appareil (« 3 janv. 2027 »). */
private fun date(end: Instant): String =
    end.atZone(ZoneId.systemDefault()).toLocalDate().format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM))
