package app.shreddish.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import app.shreddish.ui.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.data.DeviceSettings
import app.shreddish.data.MemberEntity
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.ProfileEntity
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Labels
import app.shreddish.ui.market.*
import app.shreddish.ui.profile.glyph
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.LocalDate

/** Destinations et résumés du Profil. */
class SettingsActions(
    val profile: () -> Unit,
    val preferences: () -> Unit,
    val budget: () -> Unit,
    val household: () -> Unit,
    val hydration: () -> Unit,
    /** Objectif d'eau du jour ; null : hydratation désactivée (spec 034). */
    val hydrationGoalMl: Int?,
    val notifications: () -> Unit,
    /** Rappels actifs ; 0 aussi quand Android les refuse. */
    val reminders: Int,
    val subscription: () -> Unit,
    val subscriptionDetail: String,
    val privacy: () -> Unit,
    /** Mode serveur en dev (spec 031) : ligne « Code d'invitation » ; null sinon. */
    val invite: (() -> Unit)? = null,
    val inviteDetail: String = "",
    val eraseAll: () -> Unit,
)

/**
 * Profil, ouvert par l'avatar de chaque onglet (`SettingsView`, spec 035) : fiche, programme en tuiles, application, compte. Chemin cité
 * par les textes de l'app et de la confidentialité (« Profil → Confidentialité »).
 */
@Composable
fun SettingsScreen(
    profile: ProfileEntity, preferences: PreferencesEntity, members: List<MemberEntity>, appearance: DeviceSettings.Appearance,
    setAppearance: (DeviceSettings.Appearance) -> Unit, actions: SettingsActions, back: () -> Unit,
) {
    val p = Theme.palette
    SubPage(stringResource(R.string.profil), back, spacing = 26.dp) {
        ProfileCard(profile, actions.profile)
        PageSection(stringResource(R.string.mon_programme)) { Program(preferences, members, actions) }
        PageSection(stringResource(R.string.application)) {
            MarketCard(Modifier.testTag("appearancePicker"), padding = 16.dp, spacing = 10.dp) {
                Text(stringResource(R.string.apparence), style = Type.body(FontWeight.SemiBold), color = p.ink)
                SegmentBar(listOf(
                    Segment(DeviceSettings.Appearance.SYSTEM, stringResource(R.string.auto)), Segment(DeviceSettings.Appearance.LIGHT, stringResource(R.string.clair)), Segment(DeviceSettings.Appearance.DARK, stringResource(R.string.sombre)),
                ), appearance, onChange = setAppearance)
            }
            RowCard {
                LinkRow(stringResource(R.string.abonnement), Modifier.testTag("subscriptionSettings"), actions.subscriptionDetail, "card", tint = p.budget, onClick = actions.subscription)
                LinkRow(stringResource(R.string.confidentialite), Modifier.testTag("privacySettings"), stringResource(R.string.export_consentement_conditions), "shield", tint = p.leaf, onClick = actions.privacy)
                actions.invite?.let { LinkRow(stringResource(R.string.code_d_invitation), Modifier.testTag("inviteSettings"), actions.inviteDetail, "mail", tint = p.plum, onClick = it) }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            EraseButton(actions.eraseAll)
            NoteText(listOf(
                stringResource(R.string.android_settings_footer), stringResource(R.string.valeurs_nutritionnelles_table_ciqual_2025_anses_licence),
                stringResource(R.string.prix_releves_open_prices_open_food_facts), stringResource(R.string.produits_emballes_open_food_facts_odbl),
            ).joinToString(" "))
        }
    }
}

/** Tout effacer, après confirmation ; spec 032 S-10 : ce que l'effacement touche hors de l'appareil. */
@Composable
internal fun EraseButton(erase: () -> Unit) {
    var asking by rememberSaveable { mutableStateOf(false) }
    MarketButton(stringResource(R.string.supprimer_toutes_mes_donnees), Modifier.testTag("eraseAll"), icon = "trash", kind = ButtonKind.Danger) { asking = true }
    if (asking) ConfirmSheet(
        Glyph.Icon("trash"), stringResource(R.string.supprimer_toutes_tes_donnees), stringResource(R.string.irreversible_efface_aussi_l_identifiant_de_cet), { asking = false },
        confirm = stringResource(R.string.tout_supprimer), tag = "confirmErase",
    ) { asking = false; erase() }
}

@Composable
private fun ProfileCard(profile: ProfileEntity, open: () -> Unit) = MarketCard(Modifier.pulledUp(40.dp).tap(pressed = 0.97f, onClick = open).semantics(mergeDescendants = true) {}.testTag("profileSettings")) {
    val p = Theme.palette
    Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        ArtTile(profile.goal.glyph, p.action, 82.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            FitText(Labels.goal(profile.goal), Type.display(26), color = p.ink, minScale = 0.6f)
            val body = stringResource(R.string.cm_ans, Format.number(profile.heightCm, 0), profile.age(LocalDate.now()))
            Text("$body · ${Format.number(profile.weightKg)}\u00A0kg", style = Type.sub(), color = p.muted)
            Text(stringResource(R.string.modifier_mon_profil), style = Type.sub(FontWeight.SemiBold), color = p.accent)
        }
    }
}

@Composable
private fun Program(preferences: PreferencesEntity, members: List<MemberEntity>, actions: SettingsActions) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val p = Theme.palette
    val meals = listOfNotNull(
        pluralStringResource(R.plurals.repas_f580, preferences.mealsPerDay, preferences.mealsPerDay), stringResource(R.string.min_max, preferences.maxPrepMinutes),
        if (preferences.batchCooking) stringResource(R.string.batch_cooking_931a) else null, if (preferences.eatingWindow != null) stringResource(R.string.jeune_37a0) else null,
    ).joinToString(" · ")
    ThemeTile(stringResource(R.string.preferences_repas), meals, p.leaf, Modifier.testTag("preferencesSettings"), minHeight = 126.dp, inset = 112.dp, onClick = actions.preferences) {
        Box(Modifier.size(118.dp, 116.dp), contentAlignment = Alignment.Center) {
            FoodImage("brocoli", 58.dp, Modifier.offset(6.dp, (-34).dp))
            FoodImage("riz", 66.dp, Modifier.offset((-58).dp, 22.dp))
            FoodImage("tomate", 60.dp, Modifier.offset(14.dp, 26.dp))
        }
    }
    EvenRow {
        ThemeTile(stringResource(R.string.budget_7aeb), stringResource(R.string.par_semaine_a6e1, Format.money(preferences.weeklyBudget, whole = true)), p.action, Modifier.testTag("budgetSettings"), onClick = actions.budget) {
            FoodImage("ticket", 62.dp, Modifier.padding(14.dp).bob(3.dp))
        }
        ThemeTile(stringResource(R.string.mon_foyer), if (members.isEmpty()) stringResource(R.string.toi_seul) else pluralStringResource(R.plurals.personnes_99ce, members.size + 1, members.size + 1), p.plum, Modifier.testTag("householdSettings"), onClick = actions.household) {
            // Jusqu'à trois personnes, puis « + ».
            Row(Modifier.fillMaxWidth().padding(18.dp), Arrangement.spacedBy((-10).dp)) {
                PersonBadge(stringResource(R.string.toi), 0)
                members.take(2).forEachIndexed { index, member -> PersonBadge(member.name, index + 1) }
                Box(Modifier.size(42.dp).background(p.card, CircleShape), contentAlignment = Alignment.Center) { Ico("plus", 19.dp, tint = p.ink) }
            }
        }
    }
    EvenRow {
        ThemeTile(stringResource(R.string.hydratation), actions.hydrationGoalMl?.let { stringResource(R.string.par_jour_ae61, Format.liters(it)) } ?: stringResource(R.string.desactivee), p.fat, Modifier.testTag("hydrationSettings"), onClick = actions.hydration) {
            FoodImage("eau", 66.dp, Modifier.padding(14.dp).bob(3.dp))
        }
        ThemeTile(stringResource(R.string.rappels), remindersSummary(actions.reminders), p.carbs, Modifier.testTag("notificationSettings"), onClick = actions.notifications) {
            Ico("bell", 54.dp, Modifier.padding(18.dp).sway(), tint = p.carbs.bar)
        }
    }
}

/** « 6 actifs sur 6 », « Aucun rappel ». */
@Composable
internal fun remindersSummary(active: Int) = if (active == 0) stringResource(R.string.aucun_rappel) else pluralStringResource(R.plurals.actifs_sur_6, active, active)
