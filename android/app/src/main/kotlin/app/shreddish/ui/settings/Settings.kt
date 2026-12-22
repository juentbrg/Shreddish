package app.shreddish.ui.settings

import app.shreddish.ui.pressScaleClick
import app.shreddish.ui.cascadeIn
import androidx.compose.material.icons.filled.FitnessCenter
import androidx.compose.material.icons.filled.PieChart
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import androidx.compose.material.icons.outlined.ConfirmationNumber
import androidx.compose.material.icons.outlined.Contrast
import androidx.compose.material.icons.outlined.Delete
import androidx.compose.material.icons.outlined.FitnessCenter
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.NotificationsActive
import androidx.compose.material.icons.outlined.People
import androidx.compose.material.icons.outlined.WaterDrop
import androidx.compose.material.icons.outlined.Restaurant
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.material.icons.outlined.UnfoldMore
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.data.DeviceSettings
import app.shreddish.data.MemberEntity
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.ProfileEntity
import app.shreddish.ui.Format
import app.shreddish.ui.Labels
import app.shreddish.ui.PickerRow
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.SectionHeader
import app.shreddish.ui.theme.Theme
import java.time.LocalDate

/** Destinations des Réglages. */
class SettingsActions(
    val notifications: () -> Unit = {},
    val notificationsOn: Boolean = true,
    /** Hydratation (spec 034). */
    val hydration: () -> Unit = {},
    val hydrationOn: Boolean = false,
    val preferences: () -> Unit,
    val household: () -> Unit,
    val privacy: () -> Unit,
    val profile: () -> Unit,
    val macros: () -> Unit,
    val eraseAll: () -> Unit,
    val subscription: () -> Unit = {},
    /** Détail de la ligne Abonnement. */
    val subscriptionDetail: String = "",
    /** Mode serveur en dev (spec 031) : ligne « Code d'invitation » ; null sinon. */
    val invite: (() -> Unit)? = null,
    /** Détail de la ligne Code d'invitation (fin d'accès). */
    val inviteDetail: String = "",
)

/** Réglages (portage de `SettingsView` iOS) : profil, programme, application, compte. */
@Composable
fun SettingsScreen(
    profile: ProfileEntity?, preferences: PreferencesEntity?, members: List<MemberEntity>, appearance: DeviceSettings.Appearance,
    setAppearance: (DeviceSettings.Appearance) -> Unit, actions: SettingsActions, back: () -> Unit,
) {
    var confirmErase by remember { mutableStateOf(false) }
    PushedScreen(stringResource(R.string.reglages), back) {
        profile?.let { ProfileCard(it, actions.profile) }
        Group(stringResource(R.string.mon_programme), 1) {
            val meals = preferences?.let {
                listOfNotNull(
                    androidx.compose.ui.res.pluralStringResource(R.plurals.repas_f580, it.mealsPerDay, it.mealsPerDay), stringResource(R.string.min_max, it.maxPrepMinutes),
                    if (it.batchCooking) stringResource(R.string.batch_cooking_931a) else null,
                    if (it.eatingWindow != null) stringResource(R.string.jeune_37a0) else null,
                ).joinToString(" · ")
            } ?: ""
            SettingRow(stringResource(R.string.preferences_repas), meals, Icons.Outlined.Restaurant, Theme.palette.accent, "preferencesSettings", actions.preferences)
            RowDivider()
            val targets = profile?.targets(LocalDate.now())
            SettingRow(
                stringResource(R.string.ajuster_les_macros), targets?.let { stringResource(R.string.p_g_g_g_l_g, it.proteinG, it.carbsG, it.fatG) } ?: "",
                Icons.Filled.PieChart, Theme.palette.proteinInk, "macroSettings", actions.macros,
            )
            RowDivider()
            SettingRow(
                stringResource(R.string.mon_foyer),
                if (members.isEmpty()) stringResource(R.string.toi_seul) else androidx.compose.ui.res.pluralStringResource(R.plurals.personnes_99ce, members.size + 1, members.size + 1),
                Icons.Outlined.People, Theme.palette.carbsInk, "householdSettings", actions.household,
            )
            RowDivider()
            SettingRow(
                stringResource(R.string.hydratation), stringResource(if (actions.hydrationOn) R.string.activee else R.string.desactivee),
                Icons.Outlined.WaterDrop, Theme.palette.fatInk, "hydrationSettings", actions.hydration,
            )
        }
        Group(stringResource(R.string.application), 2) {
            SettingRow(
                stringResource(R.string.notifications), stringResource(if (actions.notificationsOn) R.string.activees else R.string.desactivees),
                androidx.compose.material.icons.Icons.Outlined.NotificationsActive, Theme.palette.tomatoInk, "notificationSettings", actions.notifications,
            )
            RowDivider()
            AppearanceRow(appearance, setAppearance)
        }
        Group(stringResource(R.string.compte), 3) {
            SettingRow(stringResource(R.string.abonnement), actions.subscriptionDetail, Icons.Outlined.AutoAwesome, Theme.palette.wheatInk, "subscriptionSettings", actions.subscription)
            RowDivider()
            actions.invite?.let { open ->
                SettingRow(stringResource(R.string.code_d_invitation), actions.inviteDetail, Icons.Outlined.ConfirmationNumber, Theme.palette.accent, "inviteSettings", open)
                RowDivider()
            }
            SettingRow(
                stringResource(R.string.confidentialite), stringResource(R.string.export_consentement_conditions),
                Icons.Outlined.Lock, Theme.palette.success, "privacySettings", actions.privacy,
            )
        }
        Row(
            Modifier.fillMaxWidth().heightIn(min = 50.dp).background(Theme.palette.tomatoSoft, RoundedCornerShape(18.dp))
                .clickable { confirmErase = true }.testTag("eraseAll"),
            horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Outlined.Delete, null, tint = Theme.palette.tomatoInk)
            Text(stringResource(R.string.supprimer_toutes_mes_donnees), color = Theme.palette.tomatoInk, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(start = 8.dp))
        }
        Text(
            listOf(
                stringResource(R.string.android_settings_footer), stringResource(R.string.valeurs_nutritionnelles_table_ciqual_2025_anses_licence),
                stringResource(R.string.prix_releves_open_prices_open_food_facts), stringResource(R.string.produits_emballes_open_food_facts_odbl),
            ).joinToString(" "),
            style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted,
        )
    }
    if (confirmErase) {
        AlertDialog(
            onDismissRequest = { confirmErase = false },
            title = { Text(stringResource(R.string.supprimer_toutes_tes_donnees)) },
            // Spec 032 S-10 : ce que l'effacement touche hors de l'appareil.
            text = { Text(stringResource(R.string.irreversible_efface_aussi_l_identifiant_de_cet)) },
            confirmButton = { TextButton(onClick = { confirmErase = false; actions.eraseAll() }) { Text(stringResource(R.string.tout_supprimer), color = app.shreddish.ui.destructiveColor()) } },
            dismissButton = { TextButton(onClick = { confirmErase = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

@Composable
private fun ProfileCard(profile: ProfileEntity, open: () -> Unit) {
    Row(
        Modifier.cascadeIn(0).pressScaleClick(open).fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(24.dp)).padding(16.dp).testTag("profileSettings"),
        horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(56.dp).background(Theme.palette.accent, RoundedCornerShape(18.dp)), contentAlignment = Alignment.Center) {
            Icon(app.shreddish.ui.ShreddishIcons.Strength, null, tint = Theme.palette.onAccent, modifier = Modifier.size(32.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(Labels.goal(profile.goal), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
            val target = profile.targets(LocalDate.now())?.let { Format.kcal(it.targetKcal.toDouble()) }
            Text(listOfNotNull(target, "${Format.number(profile.weightKg)}\u00A0kg").joinToString(" · "), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted)
            Text(stringResource(R.string.modifier_mon_profil), style = MaterialTheme.typography.labelMedium, color = Theme.palette.accent)
        }
        Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = Theme.palette.muted)
    }
}

/** Groupe de réglages ; `index` : rang d'apparition en cascade. */
@Composable
private fun Group(title: String, index: Int, content: @Composable () -> Unit) {
    Column(Modifier.cascadeIn(index)) {
        SectionHeader(title)
        Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(22.dp))) { content() }
    }
}

@Composable
private fun IconTile(icon: ImageVector, tint: Color) {
    Box(Modifier.size(32.dp).background(tint, RoundedCornerShape(9.dp)), contentAlignment = Alignment.Center) {
        Icon(icon, null, tint = Color.White, modifier = Modifier.size(18.dp))
    }
}

/** « Apparence » : même gabarit que les autres lignes (icône, titre en gras), choix dans un menu. */
@Composable
private fun AppearanceRow(appearance: DeviceSettings.Appearance, change: (DeviceSettings.Appearance) -> Unit) {
    var open by remember { mutableStateOf(false) }
    @Composable fun label(value: DeviceSettings.Appearance) = stringResource(
        when (value) {
            DeviceSettings.Appearance.SYSTEM -> R.string.automatique
            DeviceSettings.Appearance.LIGHT -> R.string.clair
            DeviceSettings.Appearance.DARK -> R.string.sombre
        },
    )
    Row(
        Modifier.fillMaxWidth().clickable { open = true }.padding(horizontal = 14.dp, vertical = 11.dp).testTag("appearancePicker"),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        IconTile(Icons.Outlined.Contrast, Theme.palette.ink)
        Text(stringResource(R.string.apparence), Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
        Box {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(label(appearance), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.muted)
                Icon(Icons.Outlined.UnfoldMore, null, tint = Theme.palette.muted, modifier = Modifier.size(18.dp))
            }
            DropdownMenu(open, onDismissRequest = { open = false }) {
                for (option in DeviceSettings.Appearance.entries) DropdownMenuItem(
                    text = { Text(label(option)) }, onClick = { open = false; change(option) },
                    trailingIcon = { if (option == appearance) Icon(Icons.Outlined.Check, null, tint = Theme.palette.accent) },
                )
            }
        }
    }
}

@Composable
private fun SettingRow(title: String, detail: String, icon: ImageVector, tint: Color, tag: String, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 11.dp).testTag(tag),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        IconTile(icon, tint)
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
            if (detail.isNotEmpty()) Text(detail, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted, maxLines = 1)
        }
        Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = Theme.palette.muted)
    }
}
