package app.shreddish.ui.settings

import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.NotificationsActive
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.core.net.toUri
import androidx.lifecycle.compose.LifecycleResumeEffect
import app.shreddish.R
import app.shreddish.notifications.NotificationSettings
import app.shreddish.ui.FormSection
import app.shreddish.ui.PageHero
import app.shreddish.ui.PickerRow
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.TimeRow
import app.shreddish.ui.ToggleRow
import app.shreddish.ui.theme.Theme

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
    PushedScreen(stringResource(R.string.notifications), back) {
        PageHero(
            Icons.Outlined.NotificationsActive, Theme.palette.tomatoInk,
            if (s.active == 0) stringResource(R.string.aucun_rappel) else pluralStringResource(R.plurals.rappels_sur_6_actifs, s.active, s.active),
            stringResource(R.string.repas_pesee_suite_du_planning_batch_cooking),
        )
        if (!allowed) NotificationsDenied()
        if (allowed && !exactAllowed && s.anyEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            FormSection(stringResource(R.string.android_exact_alarms_title), stringResource(R.string.android_exact_alarms_footer)) {
                TextButton(onClick = {
                    runCatching {
                        context.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, "package:${context.packageName}".toUri()).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                }, Modifier.testTag("exactAlarms")) { Text(stringResource(R.string.android_allow_in_settings), color = Theme.palette.accent) }
            }
        }
        FormSection(stringResource(R.string.repas_12ab)) {
            ToggleRow(stringResource(R.string.rappel_a_chaque_repas), s.mealsEnabled, Modifier.testTag("mealReminders")) { save(s.copy(mealsEnabled = it)) }
            if (s.mealsEnabled) {
                RowDivider()
                PickerRow(stringResource(R.string.moment), s.mealLeadMinutes, NotificationSettings.LEAD_OPTIONS,
                    { if (it == 0) stringResource(R.string.a_l_heure) else stringResource(R.string.min_avant, it) }) { save(s.copy(mealLeadMinutes = it)) }
            }
        }
        Reminder(stringResource(R.string.pesee), stringResource(R.string.rappel_de_pesee), s.weighInEnabled, s.weighInMinutes, stringResource(R.string.chaque_jour_sauf_si_ta_pesee_du),
            { save(s.copy(weighInEnabled = it)) }) { save(s.copy(weighInMinutes = it)) }
        Reminder(stringResource(R.string.suite_du_planning), stringResource(R.string.planifier_la_semaine_suivante), s.planNextEnabled, s.planNextMinutes, stringResource(R.string.la_veille_du_dernier_jour_planifie),
            { save(s.copy(planNextEnabled = it)) }) { save(s.copy(planNextMinutes = it)) }
        Reminder(stringResource(R.string.batch_cooking_31e9), stringResource(R.string.jour_de_preparation), s.prepEnabled, s.prepMinutes, stringResource(R.string.les_jours_de_session_si_le_batch),
            { save(s.copy(prepEnabled = it)) }) { save(s.copy(prepMinutes = it)) }
        Reminder(stringResource(R.string.courses), stringResource(R.string.liste_de_courses), s.shoppingEnabled, s.shoppingMinutes, stringResource(R.string.premier_jour_du_planning_s_il_reste),
            { save(s.copy(shoppingEnabled = it)) }) { save(s.copy(shoppingMinutes = it)) }
        Reminder(stringResource(R.string.bilan), stringResource(R.string.bilan_de_la_semaine), s.recapEnabled, s.recapMinutes, stringResource(R.string.le_soir_du_dernier_jour_planifie),
            { save(s.copy(recapEnabled = it)) }) { save(s.copy(recapMinutes = it)) }
    }
}

/** Notifications refusées dans Android : aucun rappel affiché, lien vers le réglage du système. */
@Composable
fun NotificationsDenied() {
    val context = LocalContext.current
    FormSection(footer = stringResource(R.string.notifications_refusees_pour_shreddish_aucun_rappel_ne)) {
        TextButton(onClick = {
            context.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }, Modifier.testTag("notificationsDenied")) { Text(stringResource(R.string.android_allow_in_settings), color = Theme.palette.accent) }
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

@Composable
private fun Reminder(title: String, toggle: String, enabled: Boolean, minutes: Int, footer: String, setEnabled: (Boolean) -> Unit, setMinutes: (Int) -> Unit) {
    FormSection(title, footer) {
        ToggleRow(toggle, enabled, onChange = setEnabled)
        if (enabled) {
            RowDivider()
            TimeRow(stringResource(R.string.heure), minutes, onChange = setMinutes)
        }
    }
}

private fun canScheduleExact(context: Context) =
    Build.VERSION.SDK_INT < Build.VERSION_CODES.S || context.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()
