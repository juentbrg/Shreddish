package app.shreddish.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ui.Format
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import kotlinx.coroutines.launch

/** Confidentialité, conditions, export et retrait du consentement (spec 017, FR-1714). */
@Composable
fun PrivacyScreen(consent: Boolean, setConsent: (Boolean) -> Unit, back: () -> Unit, openLegal: (Boolean) -> Unit = {}, export: () -> Unit = {}, eraseAll: () -> Unit = {}) {
    var details by rememberSaveable { mutableStateOf(false) }
    val p = Theme.palette
    SubPage(stringResource(R.string.confidentialite), back, tint = p.leaf) {
        SoftCard(p.leaf) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Box(Modifier.size(60.dp).background(p.leaf.ink, CircleShape), contentAlignment = Alignment.Center) { Ico("lock", 27.dp, tint = p.leaf.soft) }
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(stringResource(R.string.android_data_stays), style = Type.display(21, FontWeight.Bold), color = p.ink)
                    Text(stringResource(R.string.android_privacy_hero), style = Type.sub(), color = p.leaf.ink)
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            RowCard {
                SwitchRow(stringResource(R.string.envoi_a_openai_autorise), consent, Modifier.testTag("aiConsentToggle"), stringResource(R.string.pour_creer_menus_et_recettes), onChange = setConsent)
                MarketRow(stringResource(R.string.ce_qui_est_envoye_ce_qui_ne), Modifier.tap(pressed = 0.98f) { details = true }.testTag("aiDataDetails")) { RowChevron() }
            }
            SideNote(stringResource(R.string.desactive_plus_aucun_envoi_les_menus_et))
        }
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            MarketButton(stringResource(R.string.exporter_mes_donnees), Modifier.testTag("exportData"), icon = "share", kind = ButtonKind.Card, onClick = export)
            SideNote(stringResource(R.string.android_export_footer))
        }
        RowCard {
            LinkRow(stringResource(R.string.politique_de_confidentialite), Modifier.testTag("privacyPolicy"), icon = "doc", tint = p.neutral) { openLegal(true) }
            LinkRow(stringResource(R.string.conditions_d_utilisation), Modifier.testTag("terms"), icon = "doc", tint = p.neutral) { openLegal(false) }
        }
        EraseButton(eraseAll)
    }
    if (details) MarketSheet({ details = false }) { SheetPage(stringResource(R.string.tes_donnees_et_l_ia)) { AIDataLists() } }
}

/** Ce qui part à OpenAI et ce qui n'y part jamais. */
@Composable
fun AIDataLists() {
    DataList(stringResource(R.string.envoye_a_openai), listOf(R.string.tes_cibles_calories_proteines_glucides_lipides_et, R.string.tes_preferences_budget_et_plafond_allergies_y, R.string.tes_repas_noms_des_plats_et_des), "check", Theme.palette.leaf)
    DataList(stringResource(R.string.jamais_envoye), listOf(R.string.ton_age_ton_sexe_ta_taille_ton, R.string.ton_journal_tes_pesees_tes_mensurations_tes), "x", Theme.palette.action)
}

@Composable
private fun DataList(title: String, items: List<Int>, icon: String, tint: Tint) = SoftCard(tint, spacing = 12.dp) {
    Text(title, Modifier.semantics { heading() }, style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink)
    for (item in items) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Ico(icon, 20.dp, tint = tint.ink)
        Text(stringResource(item), style = Type.sub(), color = Theme.palette.ink)
    }
}

/** Contenu de l'accord : feuille avant une action IA, ou dernière étape du premier lancement. */
@Composable
fun AIConsentDetails() {
    Text(stringResource(R.string.pour_composer_tes_menus_et_rediger_les), style = Type.sub(), color = Theme.palette.ink)
    AIDataLists()
    SideNote(stringResource(R.string.sans_accord_l_app_fonctionne_sauf_la_2795))
}

@Composable
fun AIConsentButtons(accept: () -> Unit, later: () -> Unit) {
    MarketButton(stringResource(R.string.j_accepte), Modifier.testTag("acceptAIConsent"), onClick = accept)
    MarketButton(stringResource(R.string.pas_maintenant), Modifier.testTag("declineAIConsent"), kind = ButtonKind.Calm, onClick = later)
}

/** Accord avant le premier envoi à OpenAI (spec 017, FR-1714), demandé au moment d'une action IA ; geste de fermeture : refus. */
@Composable
fun AIConsentSheet(accept: () -> Unit, later: () -> Unit) = MarketSheet(later, tall = true) {
    val close = LocalSheetClose.current ?: later
    SheetPage(stringResource(R.string.tes_donnees_et_l_ia), Modifier.testTag("aiConsent"), footer = { AIConsentButtons(accept, close) }) { AIConsentDetails() }
}

/** Titre d'une partie : quelques mots avant le premier deux-points, sans phrase ; mots inchangés. */
private class LegalPart(val title: String?, val body: String)

private fun legalParts(text: String) = text.split("\n\n").mapIndexed { index, paragraph ->
    val colon = paragraph.indexOf(':')
    val head = if (index > 0 && colon > 0) paragraph.take(colon).trim() else ""
    if (head.isEmpty() || head.length > 52 || '.' in head) LegalPart(null, paragraph) else LegalPart(head, Format.capitalizedFirst(paragraph.drop(colon + 1).trim()))
}

/** Texte juridique découpé à ses titres (« Abonnement : … »), sommaire en pastilles. À faire relire par un juriste avant publication. */
@Composable
fun LegalTextScreen(privacy: Boolean, back: () -> Unit) {
    val text = stringResource(if (privacy) R.string.android_privacy_text else R.string.android_terms_text)
    val parts = remember(text) { legalParts(text) }
    val scroll = rememberScrollState()
    val scope = rememberCoroutineScope()
    val reduce = reduceMotion()
    val tops = remember(text) { FloatArray(parts.size) }
    var current by rememberSaveable { mutableIntStateOf(0) }
    val bar = with(LocalDensity.current) { 110.dp.toPx() }
    SubPage(if (privacy) stringResource(R.string.politique_de_confidentialite) else stringResource(R.string.conditions_d_utilisation), back, tint = Theme.palette.neutral, spacing = 16.dp, scroll = scroll) {
        Wrap {
            parts.forEachIndexed { index, part ->
                part.title?.let { title ->
                    Chip(title, current == index) {
                        current = index
                        val target = (tops[index] - bar).toInt()
                        scope.launch { if (reduce) scroll.scrollTo(target) else scroll.animateScrollTo(target) }
                    }
                }
            }
        }
        SelectionContainer {
            MarketCard(spacing = 20.dp) {
                parts.forEachIndexed { index, part ->
                    Column(Modifier.onGloballyPositioned { tops[index] = it.positionInRoot().y + scroll.value }, Arrangement.spacedBy(6.dp)) {
                        part.title?.let { Text(it, Modifier.semantics { heading() }, style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink) }
                        Text(part.body, style = Type.body(), color = Theme.palette.ink)
                    }
                }
            }
        }
    }
}
