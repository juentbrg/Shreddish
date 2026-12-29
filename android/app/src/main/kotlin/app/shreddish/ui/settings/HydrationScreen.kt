package app.shreddish.ui.settings

import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.WaterDrop
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.health.connect.client.PermissionController
import androidx.lifecycle.compose.LifecycleResumeEffect
import app.shreddish.R
import app.shreddish.core.HydrationGoal
import app.shreddish.core.HydrationReminderMode
import app.shreddish.core.HydrationSettings
import app.shreddish.health.HealthConnectWater
import app.shreddish.ui.FitText
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.PageHero
import app.shreddish.ui.PickerRow
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RollingText
import app.shreddish.ui.RowDivider
import app.shreddish.ui.StepperRow
import app.shreddish.ui.TimeRow
import app.shreddish.ui.ToggleRow
import app.shreddish.ui.journal.mlText
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import kotlin.math.ceil
import kotlin.math.sqrt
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
    val p = Theme.palette
    val goal = s.manualGoalMl ?: automaticGoal
    SubPage(
        stringResource(R.string.hydratation), back, tint = p.fat, hero = if (s.enabled) ({ GoalHero(goal, s.glassMl) }) else null, spacing = 24.dp,
        actions = { HeaderSwitch(stringResource(R.string.suivre_mon_hydratation), s.enabled, "hydrationToggle") { save(s.copy(enabled = it)) } },
    ) {
        if (!s.enabled) return@SubPage Off { save(s.copy(enabled = true)) }
        if (!allowed) NotificationsDenied()
        ManualGoal(s, automaticGoal, save)
        PageSection(stringResource(R.string.ton_verre)) {
            Glasses(s.glassMl) { save(s.copy(glassMl = it)) }
            SideNote(stringResource(R.string.contenance_en_ml))
        }
        PageSection(stringResource(R.string.rappels_pour_boire)) {
            Reminders(s, save)
            SideNote(stringResource(R.string.rien_une_fois_l_objectif_atteint_ni))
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

/** Interrupteur de la barre d'une page. */
@Composable
private fun HeaderSwitch(label: String, checked: Boolean, tag: String, onChange: (Boolean) -> Unit) {
    val view = rememberHapticView()
    Box(
        Modifier.semantics { contentDescription = label }.toggleable(checked, remember { MutableInteractionSource() }, null, role = Role.Switch) { Haptics.tick(view); onChange(it) }
            .testTag(tag).heightIn(min = 44.dp),
        contentAlignment = Alignment.Center,
    ) { MarketSwitch(checked) }
}

// MARK: Objectif

@Composable
private fun GoalHero(goal: Int, glassMl: Int) {
    val glasses = ceil(goal.toDouble() / glassMl.coerceAtLeast(1)).toInt()
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(bottomStart = 32.dp, bottomEnd = 32.dp)).background(Theme.palette.fat.soft)) {
        app.shreddish.ui.journal.WaterLevel(0.62, Modifier.matchParentSize())
        Column(Modifier.marketColumn().padding(top = 4.dp, bottom = 62.dp), Arrangement.spacedBy(4.dp)) {
            CapFont(1.4f) { RollingText(Format.liters(goal), Type.display(60).copy(color = Theme.palette.ink), Modifier.testTag("hydrationAutoGoal")) }
            Text(pluralStringResource(R.plurals.soit_verres_par_jour, glasses), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.ink)
        }
    }
}

@Composable
private fun ManualGoal(s: HydrationSettings, automatic: Int, save: (HydrationSettings) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    val manual = s.manualGoalMl
    RowCard {
        SwitchRow(stringResource(R.string.objectif_manuel), manual != null, Modifier.testTag("hydrationManualGoal"), stringResource(R.string.sinon_24_ml_par_kg_plus_le)) {
            save(s.copy(manualGoalMl = if (it) HydrationGoal.roundToStep(automatic) else null))
        }
        if (manual != null) {
            val label = stringResource(R.string.objectif_47d1)
            val range = HydrationGoal.MANUAL_RANGE
            ControlRow(label) {
                MarketStepper(label, Format.liters(manual), manual > range.first, manual < range.last, Modifier.testTag("hydrationManualStepper"),
                    decrease = { save(s.copy(manualGoalMl = (manual - 250).coerceIn(range))) }, increase = { save(s.copy(manualGoalMl = (manual + 250).coerceIn(range))) })
            }
        }
    }
    if (manual == null) SideNote(stringResource(R.string.android_hydration_goal_footer))
}

// MARK: Verre

@Composable
private fun Glasses(selection: Int, choose: (Int) -> Unit) {
    val view = rememberHapticView()
    val p = Theme.palette
    Row(Modifier.fillMaxWidth().testTag("hydrationGlass"), Arrangement.spacedBy(8.dp)) {
        for (ml in HydrationSettings.GLASS_OPTIONS) {
            val on = ml == selection
            val name = mlText(ml)
            val interaction = remember { MutableInteractionSource() }
            Column(
                Modifier.weight(1f).springPress(interaction).selectable(on, interaction, null, role = Role.RadioButton) { Haptics.confirm(view); choose(ml) }.semantics { contentDescription = name }.testTag("glass-$ml")
                    .height(124.dp).then(if (on) Modifier.background(p.fat.soft, RoundedCornerShape(24.dp)).border(2.5.dp, p.fat.ink, RoundedCornerShape(24.dp)) else Modifier.cardBackground(24.dp))
                    .padding(horizontal = 4.dp, vertical = 10.dp),
                Arrangement.spacedBy(8.dp, Alignment.Bottom), Alignment.CenterHorizontally,
            ) {
                // Verre dont la taille suit la contenance.
                val share = sqrt((ml / 750f).coerceIn(0.15f, 1f))
                Canvas(Modifier.size((20 + 20 * share).dp, (18 + 56 * share).dp)) {
                    val glass = Path().apply {
                        addRoundRect(RoundRect(Rect(Offset.Zero, size), CornerRadius(3.dp.toPx()), CornerRadius(3.dp.toPx()), CornerRadius(7.dp.toPx()), CornerRadius(7.dp.toPx())))
                    }
                    clipPath(glass) {
                        drawRect(p.wave)
                        drawRect(if (on) p.card else p.fat.soft, size = Size(size.width, 7.dp.toPx()))
                    }
                }
                CapFont(1.3f) { FitText("$ml", Type.sub(FontWeight.Bold), color = p.ink, minScale = 0.6f, textAlign = TextAlign.Center) }
            }
        }
    }
}

// MARK: Rappels

@Composable
private fun Reminders(s: HydrationSettings, save: (HydrationSettings) -> Unit) = MarketCard(Modifier.animateContentSize(), spacing = 14.dp) {
    val smart = s.mode == HydrationReminderMode.SMART
    SegmentBar(listOf(Segment(HydrationReminderMode.SMART, stringResource(R.string.intelligents)), Segment(HydrationReminderMode.INTERVAL, stringResource(R.string.intervalle_fixe))), s.mode, Modifier.testTag("hydrationMode")) { save(s.copy(mode = it)) }
    Text(stringResource(if (smart) R.string.seulement_quand_tu_as_au_moins_un_8468 else R.string.a_intervalle_regulier_pendant_la_journee_meme_0e14), style = Type.sub(), color = Theme.palette.muted)
    if (!smart) Wrap {
        for (minutes in HydrationSettings.INTERVAL_OPTIONS) Chip(duration(minutes), minutes == s.intervalMinutes, Modifier.testTag("interval-$minutes"), inset = true) { save(s.copy(intervalMinutes = minutes)) }
    }
    Box(Modifier.fillMaxWidth().height(1.dp).background(Theme.palette.line))
    EvenRow {
        Bound(stringResource(R.string.reveil), "sun", Theme.palette.carbs.bar, s.wakeStartMinutes) { save(s.copy(wakeStartMinutes = it)) }
        Bound(stringResource(R.string.coucher), "moon", Theme.palette.plum.ink, s.wakeEndMinutes) { save(s.copy(wakeEndMinutes = it)) }
    }
}

@Composable
private fun Bound(title: String, icon: String, tint: Color, minutes: Int, change: (Int) -> Unit) = TimeTile(title, minutes, change) { time ->
    Column(Modifier.fillMaxWidth().background(Theme.palette.well, RoundedCornerShape(22.dp)).padding(14.dp), Arrangement.spacedBy(2.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(7.dp), verticalAlignment = Alignment.CenterVertically) {
            Ico(icon, 19.dp, tint = tint)
            Text(title, style = Type.sub(), color = Theme.palette.muted)
        }
        Text(time, style = Type.display(23), color = Theme.palette.ink)
    }
}

@Composable
private fun Off(enable: () -> Unit) = Column(Modifier.fillMaxWidth().padding(top = 20.dp), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
    FoodImage("eau", 210.dp, Modifier.bob())
    Text(stringResource(R.string.un_verre_au_bon_moment), Modifier.semantics { heading() }, style = Type.display(32), color = Theme.palette.ink, textAlign = TextAlign.Center)
    Text(stringResource(R.string.un_objectif_d_eau_pour_la_journee), style = Type.body(), color = Theme.palette.muted, textAlign = TextAlign.Center)
    MarketButton(stringResource(R.string.suivre_mon_hydratation), Modifier.padding(top = 8.dp).testTag("enableHydration"), onClick = enable)
    NoteText(stringResource(R.string.desactivee_les_rappels_pour_boire_sont_retires), align = TextAlign.Center)
}

/** Health Connect (FR-3408) : interrupteur à part, désactivé par défaut ; indisponible ou à installer : expliqué. */
@Composable
private fun HealthConnectSection(
    s: HydrationSettings, availability: HealthConnectWater.Availability, granted: Boolean, refused: Boolean,
    save: (HydrationSettings) -> Unit, ask: () -> Unit, openSettings: () -> Unit, install: () -> Unit,
) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    val title = stringResource(R.string.android_health_connect)
    val icon = @Composable { ArtTile(Glyph.Icon("heart"), Theme.palette.action) }
    when (availability) {
        HealthConnectWater.Availability.UNAVAILABLE -> {
            RowCard { MarketRow(title, detail = stringResource(R.string.desactive), leading = icon) }
            SideNote(stringResource(R.string.android_health_connect_unavailable))
        }
        HealthConnectWater.Availability.UPDATE_REQUIRED -> {
            RowCard { MarketRow(title, detail = stringResource(R.string.desactive), leading = icon) }
            SideNote(stringResource(R.string.android_health_connect_update))
            MarketButton(stringResource(R.string.android_health_connect_install), kind = ButtonKind.Card, onClick = install)
        }
        HealthConnectWater.Availability.AVAILABLE -> {
            val denied = !granted && (refused || s.healthConnect)
            RowCard {
                SwitchRow(title, s.healthConnect && granted, Modifier.testTag("healthConnectToggle"), stringResource(R.string.android_health_connect_toggle), leading = icon) { on ->
                    if (!on) save(s.copy(healthConnect = false)) else if (granted) save(s.copy(healthConnect = true)) else ask()
                }
            }
            if (denied) NoticeCard(stringResource(R.string.android_health_connect_denied), icon = "alert") {
                MarketButton(stringResource(R.string.android_health_connect_open), Modifier.testTag("openHealthConnect"), kind = ButtonKind.Tinted(Theme.palette.action), small = true, onClick = openSettings)
            } else SideNote(stringResource(R.string.android_health_connect_footer))
        }
    }
}

@Composable
private fun duration(minutes: Int): String = when {
    minutes < 60 -> stringResource(R.string.min_b619, minutes)
    minutes % 60 == 0 -> stringResource(R.string.h, minutes / 60)
    else -> "${stringResource(R.string.h, minutes / 60)} ${stringResource(R.string.min_b619, minutes % 60)}"
}
