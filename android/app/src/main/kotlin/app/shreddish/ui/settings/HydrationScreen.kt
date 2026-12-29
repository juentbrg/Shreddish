package app.shreddish.ui.settings

import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.WaterDrop
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.core.net.toUri
import androidx.health.connect.client.PermissionController
import androidx.lifecycle.compose.LifecycleResumeEffect
import app.shreddish.R
import app.shreddish.core.HydrationGoal
import app.shreddish.core.HydrationReminderMode
import app.shreddish.core.HydrationSettings
import app.shreddish.health.HealthConnectWater
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.PageHero
import app.shreddish.ui.PickerRow
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.StepperRow
import app.shreddish.ui.TimeRow
import app.shreddish.ui.ToggleRow
import app.shreddish.ui.journal.mlText
import app.shreddish.ui.theme.Theme
import kotlinx.coroutines.launch

/** Réglages de l'hydratation (portage de `HydrationSettingsView` iOS, spec 034) : désactivée par défaut. */
@Composable
fun HydrationScreen(
    settings: HydrationSettings, automaticGoal: Int, healthConnect: HealthConnectWater, isAllowed: () -> Boolean,
    save: (HydrationSettings) -> Unit, back: () -> Unit,
) {
    val s = settings
    val currentSettings by rememberUpdatedState(settings)
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var allowed by remember { mutableStateOf(isAllowed()) }
    // Notifications : demandées à l'activation, comme les rappels de repas (Android 13+).
    val askNotifications = rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { allowed = isAllowed() }
    LaunchedEffect(s.enabled) {
        if (s.enabled && android.os.Build.VERSION.SDK_INT >= 33 && !isAllowed()) askNotifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
    }
    // Health Connect : état relu au retour (installé, autorisations données dans son app).
    var availability by remember { mutableStateOf(healthConnect.availability) }
    var granted by remember { mutableStateOf(false) }
    // Demande refusée : expliquée ici. Au bout de deux refus Android ne montre plus la demande, d'où le lien vers ses réglages.
    var refused by rememberSaveable { mutableStateOf(false) }
    LifecycleResumeEffect(Unit) {
        availability = healthConnect.availability
        allowed = isAllowed()
        scope.launch {
            granted = healthConnect.hasPermissions()
            // Autorisée depuis Health Connect après un refus : la demande de l'interrupteur aboutit.
            if (granted && refused) { refused = false; save(currentSettings.copy(healthConnect = true)) }
        }
        onPauseOrDispose { }
    }
    val askHealth = rememberLauncherForActivityResult(PermissionController.createRequestPermissionResultContract()) { result ->
        val ok = result.containsAll(HealthConnectWater.PERMISSIONS)
        granted = ok
        refused = !ok
        if (ok) save(s.copy(healthConnect = true))
    }
    PushedScreen(stringResource(R.string.hydratation), back) {
        PageHero(
            Icons.Outlined.WaterDrop, Theme.palette.fatInk,
            stringResource(if (s.enabled) R.string.hydratation_activee else R.string.hydratation_desactivee),
            stringResource(R.string.un_objectif_d_eau_pour_la_journee),
        )
        FormSection(footer = if (s.enabled) null else stringResource(R.string.desactivee_les_rappels_pour_boire_sont_retires)) {
            ToggleRow(stringResource(R.string.suivre_mon_hydratation), s.enabled, Modifier.testTag("hydrationToggle")) { save(s.copy(enabled = it)) }
        }
        if (!s.enabled) return@PushedScreen
        if (!allowed) NotificationsDenied()
        FormSection(stringResource(R.string.objectif_du_jour), stringResource(R.string.android_hydration_goal_footer)) {
            val manual = s.manualGoalMl
            ToggleRow(stringResource(R.string.objectif_manuel), manual != null, Modifier.testTag("hydrationManualGoal")) {
                save(s.copy(manualGoalMl = if (it) HydrationGoal.roundToStep(automaticGoal) else null))
            }
            RowDivider()
            if (manual != null) {
                StepperRow("${stringResource(R.string.objectif_47d1)} : ${mlText(manual)}", manual, HydrationGoal.MANUAL_RANGE, step = 250) {
                    save(s.copy(manualGoalMl = it))
                }
            } else {
                FormRow(stringResource(R.string.objectif_automatique), Modifier.testTag("hydrationAutoGoal")) {
                    Text(mlText(automaticGoal), color = Theme.palette.muted)
                }
            }
        }
        FormSection(stringResource(R.string.verre_ou_gourde)) {
            PickerRow(stringResource(R.string.contenance), s.glassMl, HydrationSettings.GLASS_OPTIONS, { mlText(it) }, Modifier.testTag("hydrationGlass")) { save(s.copy(glassMl = it)) }
        }
        FormSection(
            stringResource(R.string.rappels_pour_boire),
            stringResource(if (s.mode == HydrationReminderMode.SMART) R.string.seulement_quand_tu_as_au_moins_un_8468 else R.string.a_intervalle_regulier_pendant_la_journee_meme_0e14),
        ) {
            PickerRow(
                stringResource(R.string.rappels), s.mode, HydrationReminderMode.entries,
                { stringResource(if (it == HydrationReminderMode.SMART) R.string.intelligents else R.string.intervalle_fixe) }, Modifier.testTag("hydrationMode"),
            ) { save(s.copy(mode = it)) }
            if (s.mode == HydrationReminderMode.INTERVAL) {
                RowDivider()
                PickerRow(stringResource(R.string.toutes_les), s.intervalMinutes, HydrationSettings.INTERVAL_OPTIONS, { duration(it) }) { save(s.copy(intervalMinutes = it)) }
            }
            RowDivider()
            TimeRow(stringResource(R.string.reveil), s.wakeStartMinutes) { save(s.copy(wakeStartMinutes = it)) }
            RowDivider()
            TimeRow(stringResource(R.string.coucher), s.wakeEndMinutes) { save(s.copy(wakeEndMinutes = it)) }
        }
        HealthConnectSection(s, availability, granted, refused, save, ask = { askHealth.launch(HealthConnectWater.PERMISSIONS) }, openSettings = { healthConnect.openSettings(context) }) {
            runCatching {
                context.startActivity(
                    Intent(Intent.ACTION_VIEW, "market://details?id=${HealthConnectWater.PROVIDER}&url=healthconnect%3A%2F%2Fonboarding".toUri())
                        .setPackage("com.android.vending").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
            }
        }
    }
}

/** Health Connect (FR-3408) : interrupteur à part, désactivé par défaut ; indisponible ou à installer : expliqué. */
@Composable
private fun HealthConnectSection(
    s: HydrationSettings, availability: HealthConnectWater.Availability, granted: Boolean, refused: Boolean,
    save: (HydrationSettings) -> Unit, ask: () -> Unit, openSettings: () -> Unit, install: () -> Unit,
) {
    when (availability) {
        HealthConnectWater.Availability.UNAVAILABLE -> FormSection(stringResource(R.string.android_health_connect), stringResource(R.string.android_health_connect_unavailable)) {
            FormRow(stringResource(R.string.android_health_connect_toggle)) { Text(stringResource(R.string.desactive), color = Theme.palette.muted) }
        }
        HealthConnectWater.Availability.UPDATE_REQUIRED -> FormSection(stringResource(R.string.android_health_connect), stringResource(R.string.android_health_connect_update)) {
            TextButton(onClick = install) { Text(stringResource(R.string.android_health_connect_install), color = Theme.palette.accent) }
        }
        HealthConnectWater.Availability.AVAILABLE -> FormSection(
            stringResource(R.string.android_health_connect),
            stringResource(if (!granted && (refused || s.healthConnect)) R.string.android_health_connect_denied else R.string.android_health_connect_footer),
        ) {
            ToggleRow(stringResource(R.string.android_health_connect_toggle), s.healthConnect && granted, Modifier.testTag("healthConnectToggle")) { on ->
                if (!on) save(s.copy(healthConnect = false)) else if (granted) save(s.copy(healthConnect = true)) else ask()
            }
            if (!granted && (refused || s.healthConnect)) {
                RowDivider()
                TextButton(onClick = openSettings, Modifier.testTag("openHealthConnect")) { Text(stringResource(R.string.android_health_connect_open), color = Theme.palette.accent) }
            }
        }
    }
}

@Composable
private fun duration(minutes: Int): String = when {
    minutes < 60 -> stringResource(R.string.min_b619, minutes)
    minutes % 60 == 0 -> stringResource(R.string.h, minutes / 60)
    else -> "${stringResource(R.string.h, minutes / 60)} ${stringResource(R.string.min_b619, minutes % 60)}"
}
