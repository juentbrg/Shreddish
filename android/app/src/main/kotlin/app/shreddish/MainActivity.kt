package app.shreddish

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import app.shreddish.data.ProfileEntity
import app.shreddish.data.ShreddishDatabase
import app.shreddish.data.WeightEntryEntity
import app.shreddish.data.key
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AccountCircle
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import android.net.Uri
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import app.shreddish.data.DeviceSettings
import app.shreddish.data.PlanStore
import app.shreddish.data.PreferencesEntity
import app.shreddish.ui.settings.HouseholdScreen
import app.shreddish.ui.settings.MemberEditScreen
import app.shreddish.ui.settings.PreferencesScreen
import app.shreddish.ui.settings.PrivacyScreen
import app.shreddish.ui.settings.SettingsActions
import app.shreddish.ui.settings.SettingsScreen
import app.shreddish.ui.settings.SupplementScreen
import app.shreddish.ui.week.AIConsentScreen
import app.shreddish.ui.week.BusyOverlay
import app.shreddish.ui.week.WeekActions
import app.shreddish.ui.week.WeekGenerationScreen
import app.shreddish.ui.week.WeekScreen
import app.shreddish.ui.onboarding.OnboardingScreen
import app.shreddish.ui.targets.TargetsScreen
import app.shreddish.ui.theme.ShreddishTheme
import app.shreddish.ui.theme.Theme
import kotlinx.coroutines.launch
import java.time.LocalDate

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val app = application as ShreddishApplication
        // Debug : réponses simulées, aucun appel réseau (`adb shell am start … --ez stub true`).
        if (BuildConfig.DEBUG && intent.getBooleanExtra("stub", false)) app.model.stub = true
        setContent {
            val appearance by app.model.appearance.collectAsState()
            val dark = when (appearance) {
                DeviceSettings.Appearance.SYSTEM -> isSystemInDarkTheme()
                DeviceSettings.Appearance.LIGHT -> false
                DeviceSettings.Appearance.DARK -> true
            }
            ShreddishTheme(dark) { Root(app.database, app.model) }
        }
    }
}

/** Accueil tant qu'aucun profil n'existe, puis l'app. */
@Composable
private fun Root(database: ShreddishDatabase, model: AppModel) {
    val profiles = database.profiles()
    val profile by profiles.observe().collectAsState(initial = Loading)
    val scope = rememberCoroutineScope()
    val today = LocalDate.now()
    Box(Modifier.fillMaxSize().background(Theme.palette.paper)) {
        when (val current = profile) {
            Loading -> Unit
            null -> OnboardingScreen(today) { draft ->
                val input = draft.input(today) ?: return@OnboardingScreen
                scope.launch {
                    profiles.save(
                        ProfileEntity(
                            sexRaw = input.sex.raw, birthDateEpochDay = draft.birthEpochDay, heightCm = input.heightCm,
                            weightKg = input.weightKg, goalRaw = input.goal.raw, dailyActivityRaw = input.dailyActivity?.raw,
                            trainingSessionsPerWeek = input.training?.sessionsPerWeek, trainingMinutes = input.training?.minutesPerSession,
                            trainingIntensityRaw = input.training?.intensity?.raw, disclaimerAcceptedAtMillis = System.currentTimeMillis(),
                        ),
                    )
                    profiles.saveWeight(WeightEntryEntity(today.key, input.weightKg, System.currentTimeMillis()))
                }
            }
            else -> AppNavigation(database, model, current, today)
        }
    }
}

/** Écrans de l'app : onglets, puis écrans poussés (réglages…). */
private object Route {
    const val TABS = "tabs"
    const val SETTINGS = "settings"
    const val PREFERENCES = "settings/preferences"
    const val SUPPLEMENT = "settings/supplement/{name}"
    const val HOUSEHOLD = "settings/household"
    const val MEMBER = "settings/member?id={id}"
    const val PRIVACY = "settings/privacy"
}

@Composable
private fun AppNavigation(database: ShreddishDatabase, model: AppModel, profile: ProfileEntity, today: LocalDate) {
    val nav = rememberNavController()
    val state by model.state.collectAsState()
    val preferences by remember { database.preferences().observe() }.collectAsState(initial = null)
    val members by remember { database.members().observe() }.collectAsState(initial = emptyList())
    val prefs = preferences ?: PreferencesEntity()
    val back: () -> Unit = { nav.popBackStack() }
    NavHost(nav, Route.TABS, Modifier.fillMaxSize().background(Theme.palette.paper)) {
        composable(Route.TABS) { Tabs(database, model, profile, today, openSettings = { nav.navigate(Route.SETTINGS) }) }
        composable(Route.SETTINGS) {
            val appearance by model.appearance.collectAsState()
            Box(Modifier.statusBarsPadding().navigationBarsPadding()) {
                SettingsScreen(
                    profile, prefs, members, appearance, model::setAppearance,
                    SettingsActions(
                        preferences = { nav.navigate(Route.PREFERENCES) }, household = { nav.navigate(Route.HOUSEHOLD) },
                        privacy = { nav.navigate(Route.PRIVACY) }, profile = {}, macros = {},
                        eraseAll = { model.eraseAll(); nav.popBackStack(Route.TABS, false) },
                    ),
                    back,
                )
            }
        }
        composable(Route.PREFERENCES) {
            Box(Modifier.statusBarsPadding().navigationBarsPadding()) {
                PreferencesScreen(prefs, model::savePreferences, openSupplement = { nav.navigate("settings/supplement/" + Uri.encode(it)) }, back)
            }
        }
        composable(Route.SUPPLEMENT, listOf(navArgument("name") { type = NavType.StringType })) { entry ->
            Box(Modifier.statusBarsPadding().navigationBarsPadding()) {
                SupplementScreen(entry.arguments?.getString("name").orEmpty(), prefs, model::savePreferences, back)
            }
        }
        composable(Route.HOUSEHOLD) {
            Box(Modifier.statusBarsPadding().navigationBarsPadding()) {
                HouseholdScreen(members, edit = { id -> nav.navigate("settings/member" + (id?.let { "?id=$it" } ?: "")) }, back)
            }
        }
        composable(Route.MEMBER, listOf(navArgument("id") { type = NavType.StringType; nullable = true })) { entry ->
            val id = entry.arguments?.getString("id")
            Box(Modifier.statusBarsPadding().navigationBarsPadding()) {
                MemberEditScreen(members.firstOrNull { it.id == id }, profile.targets(today)?.targetKcal ?: 0, model::saveMember, model::deleteMember, back)
            }
        }
        composable(Route.PRIVACY) {
            val consent by model.consentGranted.collectAsState()
            Box(Modifier.statusBarsPadding().navigationBarsPadding()) { PrivacyScreen(consent, model::setConsent, back) }
        }
    }
    val week = state.liveWeek
    when {
        week != null && state.busyMessage != null -> WeekGenerationScreen(week, state.liveMeals, state.weekReady)
        state.busyMessage != null -> BusyOverlay(state.busyMessage!!)
    }
    if (state.needsConsent) AIConsentScreen(accept = model::grantConsent, later = model::dismissConsent)
    state.errorMessage?.let { message ->
        AlertDialog(
            onDismissRequest = model::dismissError,
            title = { Text(stringResource(R.string.generation_impossible)) },
            text = { Text(message, modifier = Modifier.testTag("errorMessage")) },
            confirmButton = { TextButton(onClick = model::dismissError) { Text(stringResource(R.string.ok)) } },
        )
    }
}

private enum class Tab { WEEK, PROFILE }

@Composable
private fun Tabs(database: ShreddishDatabase, model: AppModel, profile: ProfileEntity, today: LocalDate, openSettings: () -> Unit) {
    var tab by rememberSaveable { mutableStateOf(Tab.WEEK) }
    val state by model.state.collectAsState()
    val store = remember { PlanStore(database) }
    val plans by remember(store) { store.observeActive() }.collectAsState(initial = emptyList())
    Scaffold(
        containerColor = Theme.palette.paper,
        bottomBar = {
            NavigationBar(containerColor = Theme.palette.card) {
                val colors = NavigationBarItemDefaults.colors(
                    selectedIconColor = Theme.palette.accent, selectedTextColor = Theme.palette.accent,
                    indicatorColor = Theme.palette.tomatoSoft, unselectedIconColor = Theme.palette.muted, unselectedTextColor = Theme.palette.muted,
                )
                NavigationBarItem(tab == Tab.WEEK, { tab = Tab.WEEK }, { Icon(Icons.Outlined.CalendarMonth, null) },
                    label = { Text(stringResource(R.string.semaine)) }, colors = colors, modifier = Modifier.testTag("tab-week"))
                NavigationBarItem(tab == Tab.PROFILE, { tab = Tab.PROFILE }, { Icon(Icons.Outlined.AccountCircle, null) },
                    label = { Text(stringResource(R.string.profil)) }, colors = colors, modifier = Modifier.testTag("tab-profile"))
            }
        },
    ) { padding ->
        Box(Modifier.fillMaxSize().padding(padding).consumeWindowInsets(padding).statusBarsPadding()) {
            when (tab) {
                Tab.WEEK -> WeekScreen(
                    plans, today, model.hasAPIKey, state.isBusy, state.warningMessage,
                    WeekActions(plan = { start -> model.generateWeek(start) }, delete = model::deletePlan),
                )
                Tab.PROFILE -> profile.targets(today)?.let { TargetsScreen(profile, it, openSettings) }
            }
        }
    }
}

/** Profil pas encore lu : rien n'est affiché (évite l'accueil furtif). */
private val Loading = ProfileEntity(id = -1, sexRaw = "", birthDateEpochDay = 0, heightCm = 0.0, weightKg = 0.0, goalRaw = "")
