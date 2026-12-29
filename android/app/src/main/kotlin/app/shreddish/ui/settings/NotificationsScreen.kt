package app.shreddish.ui.settings

import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.NotificationsActive
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.compose.LifecycleResumeEffect
import app.shreddish.R
import app.shreddish.notifications.NotificationSettings
import app.shreddish.ui.FormSection
import app.shreddish.ui.Haptics
import app.shreddish.ui.PageHero
import app.shreddish.ui.PickerRow
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.TimeRow
import app.shreddish.ui.ToggleRow
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type

/** Réglages des rappels (portage de `NotificationSettingsView`, spec 016) : chaque rappel activable, avec son heure. */
@Composable
fun NotificationsScreen(settings: NotificationSettings, isAllowed: () -> Boolean, save: (NotificationSettings) -> Unit, back: () -> Unit, rescheduled: () -> Unit = {}) {
    val context = LocalContext.current
    val s = settings
    // Autorisations relues au retour des réglages du système : « Notifications refusées » disparaît une fois
    // autorisées. « Alarmes et rappels » (Android 12+) refusé : rappels possiblement décalés.
    var allowed by remember { mutableStateOf(isAllowed()) }
    var exactAllowed by remember { mutableStateOf(canScheduleExact(context)) }
    LifecycleResumeEffect(Unit) {
        allowed = isAllowed()
        exactAllowed = canScheduleExact(context)
        onPauseOrDispose { }
    }
    // Autorisation demandée à l'ouverture si elle manque, comme iOS (`requestAuthorizationIfNeeded`) ; refus définitif :
    // le système ne montre plus rien, le lien vers les réglages reste.
    val ask = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { granted ->
        allowed = isAllowed()
        if (granted) rescheduled()
    }
    androidx.compose.runtime.LaunchedEffect(Unit) {
        // Jamais demandée (`.notDetermined` iOS) : un refus déjà donné n'est pas redemandé ici.
        val device = context.getSharedPreferences("device", Context.MODE_PRIVATE)
        if (Build.VERSION.SDK_INT >= 33 && !allowed && s.anyEnabled && !device.getBoolean("notificationsPermissionAsked", false)) {
            device.edit().putBoolean("notificationsPermissionAsked", true).apply()
            ask.launch(android.Manifest.permission.POST_NOTIFICATIONS)
        }
    }
    var picksLead by rememberSaveable { mutableStateOf(false) }
    val p = Theme.palette
    SubPage(stringResource(R.string.rappels), back, subtitle = remindersSummary(if (allowed) s.active else 0), tint = if (allowed) p.carbs else p.neutral, icon = if (allowed) "bell" else null, spacing = 16.dp) {
        if (!allowed) NotificationsDenied()
        if (allowed && !exactAllowed && s.anyEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            NoticeCard(stringResource(R.string.android_exact_alarms_footer), tint = p.budget, icon = "clock", title = stringResource(R.string.android_exact_alarms_title)) {
                MarketButton(stringResource(R.string.android_allow_in_settings), Modifier.testTag("exactAlarms"), kind = ButtonKind.Tinted(p.budget)) {
                    runCatching {
                        context.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, "package:${context.packageName}".toUri()).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                }
            }
        }
        RowCard(if (allowed) Modifier else Modifier.alpha(0.5f)) {
            Reminder(stringResource(R.string.repas_12ab), leadText(s.mealLeadMinutes), Glyph.Icon("fork"), p.carbs, s.mealsEnabled, allowed, "mealReminders", { save(s.copy(mealsEnabled = it)) }) {
                RoundButton(stringResource(R.string.moment_du_rappel), "down", Modifier.testTag("mealLead"), RoundKind.WELL, enabled = allowed) { picksLead = true }
            }
            Timed(stringResource(R.string.pesee), stringResource(R.string.chaque_jour), Glyph.Food("balance"), p.action, s.weighInEnabled, s.weighInMinutes, allowed, { save(s.copy(weighInEnabled = it)) }) { save(s.copy(weighInMinutes = it)) }
            Timed(stringResource(R.string.planifier), stringResource(R.string.la_veille_de_la_fin), Glyph.Icon("cal"), p.leaf, s.planNextEnabled, s.planNextMinutes, allowed, { save(s.copy(planNextEnabled = it)) }) { save(s.copy(planNextMinutes = it)) }
            Timed(stringResource(R.string.batch_cooking_31e9), stringResource(R.string.jour_de_session), Glyph.Food("casserole"), p.plum, s.prepEnabled, s.prepMinutes, allowed, { save(s.copy(prepEnabled = it)) }) { save(s.copy(prepMinutes = it)) }
            Timed(stringResource(R.string.courses), stringResource(R.string.premier_jour), Glyph.Food("panier"), p.budget, s.shoppingEnabled, s.shoppingMinutes, allowed, { save(s.copy(shoppingEnabled = it)) }) { save(s.copy(shoppingMinutes = it)) }
            Timed(stringResource(R.string.bilan), stringResource(R.string.dernier_soir), Glyph.Icon("chart"), p.fat, s.recapEnabled, s.recapMinutes, allowed, { save(s.copy(recapEnabled = it)) }) { save(s.copy(recapMinutes = it)) }
        }
        if (allowed) NoticeCard(stringResource(R.string.depuis_le_rappel_d_un_repas_mange), tint = p.carbs, icon = "fork")
        SideNote(stringResource(R.string.pas_de_rappel_si_la_pesee_est))
    }
    if (picksLead) MarketSheet({ picksLead = false }) {
        SheetPage(stringResource(R.string.rappel_des_repas)) {
            RowCard {
                for (option in NotificationSettings.LEAD_OPTIONS) OptionRow(leadText(option), option == s.mealLeadMinutes, Modifier.testTag("lead-$option")) {
                    save(s.copy(mealLeadMinutes = option))
                    picksLead = false
                }
            }
        }
    }
}

@Composable
private fun leadText(minutes: Int) = if (minutes == 0) stringResource(R.string.a_l_heure) else stringResource(R.string.min_avant, minutes)

/** Notifications refusées dans Android : aucun rappel affiché, lien vers le réglage du système. */
@Composable
fun NotificationsDenied() {
    val context = LocalContext.current
    NoticeCard(stringResource(R.string.aucun_rappel_ne_s_affichera_pour_shreddish), icon = "bell", title = stringResource(R.string.notifications_refusees)) {
        MarketButton(stringResource(R.string.android_allow_in_settings), Modifier.testTag("notificationsDenied")) {
            context.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }
}

/** Autorisation des notifications relue à chaque retour dans l'écran (réglages du système). */
@Composable
fun rememberNotificationsAllowed(isAllowed: () -> Boolean): Boolean {
    var allowed by remember { mutableStateOf(isAllowed()) }
    LifecycleResumeEffect(Unit) {
        allowed = isAllowed()
        onPauseOrDispose { }
    }
    return allowed
}

/** Rappel : pastille, titre, réglage (heure ou avance), interrupteur ; réglage sous le titre en grande police. */
@Composable
private fun Reminder(
    title: String, detail: String, glyph: Glyph, tint: Tint, enabled: Boolean, active: Boolean, tag: String?, setEnabled: (Boolean) -> Unit, setting: @Composable () -> Unit,
) {
    val view = rememberHapticView()
    val stacked = LocalDensity.current.fontScale >= 1.3f
    Column(Modifier.fillMaxWidth().heightIn(min = 68.dp).padding(vertical = 9.dp), Arrangement.spacedBy(8.dp, Alignment.CenterVertically)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            ArtTile(glyph, tint)
            Column(Modifier.weight(1f).clearAndSetSemantics {}, Arrangement.spacedBy(1.dp)) {
                Text(title, style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
                NoteText(detail)
            }
            if (enabled && !stacked) setting()
            Box(
                Modifier.semantics { contentDescription = "$title, $detail" }
                    .toggleable(enabled, remember { MutableInteractionSource() }, null, active, Role.Switch) { Haptics.tick(view); setEnabled(it) }
                    .then(tag?.let { Modifier.testTag(it) } ?: Modifier).heightIn(min = 44.dp),
                contentAlignment = Alignment.Center,
            ) { MarketSwitch(enabled, active) }
        }
        if (enabled && stacked) setting()
    }
}

@Composable
private fun Timed(title: String, detail: String, glyph: Glyph, tint: Tint, enabled: Boolean, minutes: Int, active: Boolean, setEnabled: (Boolean) -> Unit, setMinutes: (Int) -> Unit) =
    Reminder(title, detail, glyph, tint, enabled, active, null, setEnabled) { TimePill(stringResource(R.string.heure), minutes, onChange = setMinutes) }

private fun canScheduleExact(context: Context) =
    Build.VERSION.SDK_INT < Build.VERSION_CODES.S || context.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()
