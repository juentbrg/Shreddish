package app.shreddish.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.RedeemFailure
import app.shreddish.ui.FitText
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.PillButton
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.market.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.launch

/**
 * Profil → Code d'invitation (spec 031, FR-3110 ; `InviteCodeView` iOS) : saisie en capitales, activation auprès du
 * serveur, fin d'accès affichée une fois actif. `accessEnd` : fin d'accès connue ; `redeem` : null si activé.
 */
@Composable
fun InviteScreen(accessEnd: Instant?, redeem: suspend (String) -> RedeemFailure?, back: () -> Unit) {
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    var code by rememberSaveable { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf<RedeemFailure?>(null) }
    val active = accessEnd?.takeIf { it.isAfter(Instant.now()) }
    val p = Theme.palette
    fun activate() {
        // Code complet (12 caractères au moins) avant d'activer, comme iOS.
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
    val field = remember { FocusRequester() }
    if (active == null) LaunchedEffect(Unit) { runCatching { field.requestFocus() } }
    SubPage(stringResource(R.string.code_d_invitation), back, tint = p.plum, spacing = 16.dp) {
        active?.let { end ->
            Column(Modifier.fillMaxWidth().padding(vertical = 24.dp).semantics(mergeDescendants = true) {}.testTag("inviteAccess"), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
                Box(Modifier.size(128.dp).background(p.leaf.soft, CircleShape), contentAlignment = Alignment.Center) { Ico("check", 58.dp, tint = p.leaf.ink) }
                Text(stringResource(R.string.ia_activee), style = Type.display(29), color = p.ink)
                Text(stringResource(R.string.acces_a_l_ia_jusqu_au, date(end)), style = Type.body(), color = p.muted, textAlign = TextAlign.Center)
            }
        }
        Text(stringResource(R.string.saisis_le_code_recu_pour_activer_l), style = Type.body(), color = p.muted)
        val style = Type.display(25).copy(color = p.ink, textAlign = TextAlign.Center)
        BasicTextField(
            code, { code = it.uppercase() }, Modifier.fillMaxWidth().focusRequester(field).testTag("inviteCodeField"), singleLine = true, textStyle = style, cursorBrush = SolidColor(p.accent),
            // Capitales, ni correction ni suggestions : le code se tape tel quel.
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, autoCorrectEnabled = false, keyboardType = KeyboardType.Ascii, imeAction = ImeAction.Done),
            keyboardActions = KeyboardActions(onDone = { activate() }),
            decorationBox = { inner ->
                Box(Modifier.fillMaxWidth().cardBackground().heightIn(min = 82.dp).padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
                    if (code.isEmpty()) FitText("XXXX-XXXX-XXXX", style, color = p.muted.copy(alpha = 0.55f), minScale = 0.5f, textAlign = TextAlign.Center)
                    inner()
                }
            },
        )
        failure?.let {
            val message = when (it) {
                RedeemFailure.INVALID -> R.string.code_invalide_ou_deja_utilise
                RedeemFailure.TOO_MANY_ATTEMPTS -> R.string.trop_de_tentatives_reessaie_dans_une_heure
                RedeemFailure.UNREACHABLE -> R.string.connexion_impossible_reessaie_plus_tard
            }
            Row(Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }.testTag("inviteError"), Arrangement.spacedBy(10.dp)) {
                Ico("alert", 20.dp, tint = p.tomatoInk)
                Text(stringResource(message), style = Type.sub(FontWeight.SemiBold), color = p.tomatoInk)
            }
        }
        MarketButton(stringResource(R.string.activer), Modifier.testTag("redeemInvite"), enabled = code.trim().length >= 12 && !busy, loading = busy) { activate() }
        NoteText(stringResource(R.string.un_code_par_personne_valable_sur_un), Modifier.fillMaxWidth(), align = TextAlign.Center)
    }
}

/** Date de fin d'accès, dans la langue de l'appareil (« 3 janvier 2027 », `.long` iOS). */
private fun date(end: Instant): String =
    end.atZone(ZoneId.systemDefault()).toLocalDate().format(DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG))
