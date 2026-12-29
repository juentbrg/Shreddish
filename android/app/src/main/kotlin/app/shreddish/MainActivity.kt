package app.shreddish

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.lifecycle.lifecycleScope
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.dialog
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import app.shreddish.data.DeviceSettings
import app.shreddish.data.PlanStore
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.ProfileEntity
import app.shreddish.data.ShreddishDatabase
import app.shreddish.data.WeightEntryEntity
import app.shreddish.data.key
import app.shreddish.ui.StoreErrorScreen
import app.shreddish.ui.Text
import app.shreddish.ui.journal.AddExtraScreen
import app.shreddish.ui.journal.JournalActions
import app.shreddish.ui.journal.QuickAddScreen
import app.shreddish.ui.journal.WeeklySummaryScreen
import app.shreddish.ui.market.*
import app.shreddish.ui.meal.MealActions
import app.shreddish.ui.meal.MealDetailScreen
import app.shreddish.ui.meal.MealEditScreen
import app.shreddish.ui.meals.MealsScreen
import app.shreddish.ui.onboarding.OnboardingScreen
import app.shreddish.ui.onboarding.ShoppingStep
import app.shreddish.ui.profile.*
import app.shreddish.ui.recipes.BLANK_RECIPE
import app.shreddish.ui.recipes.RecipesScreen
import app.shreddish.ui.recipes.SavedRecipeScreen
import app.shreddish.ui.settings.*
import app.shreddish.ui.shopping.FlyingFoods
import app.shreddish.ui.shopping.ShoppingActions
import app.shreddish.ui.shopping.ShoppingData
import app.shreddish.ui.shopping.ShoppingScreen
import app.shreddish.ui.targets.TrackingActions
import app.shreddish.ui.targets.TrackingScreen
import app.shreddish.ui.theme.ShreddishTheme
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.week.BusyOverlay
import app.shreddish.ui.week.DayExtras
import app.shreddish.ui.week.NewWeekScreen
import app.shreddish.ui.week.PrepSessionScreen
import app.shreddish.ui.week.RegenerateDayScreen
import app.shreddish.ui.week.WeekActions
import app.shreddish.ui.week.WeekGenerationScreen
import com.google.android.play.core.ktx.launchReview
import com.google.android.play.core.ktx.requestReview
import java.time.LocalDate
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** Autorisation des rappels déjà demandée (une seule fois, comme iOS). */
/** Fiche d'un repas : « Remplacer ce repas » choisi après un signalement. */
private const val REPLACE_AFTER_REPORT = "replaceAfterReport"
private const val NOTIFICATIONS_ASKED = "notificationsPermissionAsked"

class MainActivity : ComponentActivity() {
    /** Base ouverte : l'app tourne ; sinon écran de reprise, rien d'autre ne touche à la base. */
    private var ready = false

    private fun readDeepLink(intent: Intent?) {
        if (!ready) return
        val kind = intent?.getStringExtra("reminderKind") ?: return
        (application as ShreddishApplication).model.deepLink.value = AppModel.DeepLink(kind, intent.getIntExtra("dayKey", -1), intent.getIntExtra("order", -1))
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readDeepLink(intent)
    }

    /** Minuit passé ou heure changée, l'app ouverte : planning du nouveau jour. */
    private val dayChange = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: android.content.Context, intent: Intent) { (application as ShreddishApplication).model.refreshDay() }
    }

    override fun onResume() {
        super.onResume()
        if (!ready) return
        (application as ShreddishApplication).model.onResume()
        val filter = android.content.IntentFilter().apply {
            addAction(Intent.ACTION_DATE_CHANGED); addAction(Intent.ACTION_TIME_CHANGED); addAction(Intent.ACTION_TIMEZONE_CHANGED)
        }
        androidx.core.content.ContextCompat.registerReceiver(this, dayChange, filter, androidx.core.content.ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    override fun onPause() {
        super.onPause()
        if (!ready) return
        unregisterReceiver(dayChange)
    }

    override fun onStop() {
        super.onStop()
        if (!ready) return
        // Rappels recalculés à la sortie : plannings, coches et pesées à jour.
        (application as ShreddishApplication).model.reschedule()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val app = application as ShreddishApplication
        // Base illisible (migration ratée, fichier abîmé) : écran de reprise, comme iOS, plutôt qu'un plantage en boucle.
        if (app.openDatabase() == null) {
            setContent {
                ShreddishTheme(isSystemInDarkTheme()) {
                    // Base rouverte : activité relancée à neuf (après fermeture du dialogue), comme un lancement normal.
                    StoreErrorScreen(retry = {
                        if (app.openDatabase() != null) window.decorView.post {
                            // singleTop : tâche vidée pour obtenir une nouvelle instance.
                            startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
                            @Suppress("DEPRECATION") overridePendingTransition(0, 0)
                        }
                    }, reset = { app.deleteDatabase() })
                }
            }
            return
        }
        ready = true
        // Debug : réponses simulées, aucun appel réseau (`adb shell am start … --ez stub true`).
        if (BuildConfig.DEBUG && intent.getBooleanExtra("stub", false)) app.model.stub = true
        app.model.onLaunch()
        // Rappel lu une seule fois : pas à la rotation (activité recréée, même intent) ni depuis les récents.
        if (savedInstanceState == null && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) readDeepLink(intent)
        // Rappels (Android 13+) : autorisation demandée une fois, quand un profil existe (après l'accueil), comme iOS.
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            val ask = registerForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { app.model.reschedule() }
            val device = getSharedPreferences("device", MODE_PRIVATE)
            lifecycleScope.launch {
                app.database.profiles().observe().first { it != null }
                // Pas par-dessus la cible qui se dévoile.
                app.model.revealingTarget.first { !it }
                val granted = checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED
                if (granted || device.getBoolean(NOTIFICATIONS_ASKED, false) || !app.model.notificationSettings.value.anyEnabled) return@launch
                device.edit().putBoolean(NOTIFICATIONS_ASKED, true).apply()
                ask.launch(android.Manifest.permission.POST_NOTIFICATIONS)
            }
        }
        // Note Google Play : feuille du système, jamais garantie (quota de Google).
        lifecycleScope.launch {
            app.model.reviewRequests.collect {
                val manager = com.google.android.play.core.review.ReviewManagerFactory.create(this@MainActivity)
                runCatching { manager.launchReview(this@MainActivity, manager.requestReview()) }
            }
        }
        setContent {
            val appearance by app.model.appearance.collectAsState()
            val dark = when (appearance) {
                DeviceSettings.Appearance.SYSTEM -> isSystemInDarkTheme()
                DeviceSettings.Appearance.LIGHT -> false
                DeviceSettings.Appearance.DARK -> true
            }
            // Icônes système selon l'apparence de l'app, pas celle du téléphone : app claire sur téléphone sombre, heure
            // blanche sur fond crème sinon. Voiles : ceux d'`enableEdgeToEdge` par défaut (barre à boutons).
            androidx.compose.runtime.LaunchedEffect(dark) {
                enableEdgeToEdge(
                    SystemBarStyle.auto(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT) { dark },
                    SystemBarStyle.auto(android.graphics.Color.argb(0xe6, 0xFF, 0xFF, 0xFF), android.graphics.Color.argb(0x80, 0x1b, 0x1b, 0x1b)) { dark },
                )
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
    val today by model.today.collectAsState()
    // Accueil terminé : cible montrée, puis planification ou Suivi, comme iOS.
    var justOnboarded by rememberSaveable { mutableStateOf(false) }
    var revealing by rememberSaveable { mutableStateOf(false) }
    androidx.compose.runtime.SideEffect { model.revealingTarget.value = revealing }
    // Identifiants de test lisibles par les outils d'automatisation (UI Automator).
    @OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
    Box(Modifier.fillMaxSize().background(Theme.palette.paper).semantics { testTagsAsResourceId = true }) {
        // Lancement (Android seulement) : Room et les catalogues répondent après la première image ; écran de
        // chargement jusqu'à ce que le profil, les plannings et les catalogues soient lus.
        val plansLoaded = model.tabData.allPlans.collectAsState().value != null && model.tabData.activePlans.collectAsState().value != null
        val catalogsReady by model.catalogsReady.collectAsState()
        val current = profile
        when {
            current == Loading -> LaunchLoading()
            current is ProfileEntity && !revealing -> if (!plansLoaded || !catalogsReady) LaunchLoading()
                else AppNavigation(database, model, current, today, if (justOnboarded) Tab.TRACKING else Tab.MEALS)
            else -> {
                // Courses du premier lancement (FR-2721) : préférences enregistrées avec le profil. Budget et tolérance
                // saisis gardés à la rotation (seuls champs de cette étape).
                var onboardingPrefs by rememberSaveable(
                    stateSaver = androidx.compose.runtime.saveable.Saver<PreferencesEntity, DoubleArray>(
                        save = { doubleArrayOf(it.weeklyBudget, it.tolerance) },
                        restore = { model.newPreferences().copy(weeklyBudget = it[0], tolerance = it[1]) },
                    ),
                ) { mutableStateOf(model.newPreferences()) }
                val level by model.prices.level.collectAsState()
                val habits by model.prices.habitsFlow.collectAsState()
                val variety by model.variety.collectAsState()
                OnboardingScreen(today, shopping = {
                    ShoppingStep(onboardingPrefs, { onboardingPrefs = it }, level, habits, model::setHabits, variety, model::setVariety)
                }, consentNeeded = !model.consentGranted.collectAsState().value, grantConsent = model::grantConsent, profile = current as? ProfileEntity,
                    compose = { justOnboarded = false; revealing = false; model.deepLink.value = AppModel.DeepLink("PLAN_NEXT", today.key, 0) },
                    tracking = { justOnboarded = true; revealing = false }, onSave = { draft ->
                val input = draft.input(today) ?: return@OnboardingScreen
                revealing = true
                model.revealingTarget.value = true
                scope.launch {
                    if (database.preferences().read() == null) database.preferences().save(onboardingPrefs)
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
                })
            }
        }
    }
}

/** Écrans de l'app : onglets, puis écrans poussés (réglages…). */
private object Route {
    const val TABS = "tabs"
    const val SETTINGS = "settings"
    const val WEIGH_IN = "journal/weigh-in"
    const val TARGET_DETAIL = "profile/target"
    const val PREFERENCES = "settings/preferences"
    const val PREFERENCE_PAGE = "settings/preferences/{page}"
    const val SUPPLEMENT = "settings/supplement/{name}"
    const val HOUSEHOLD = "settings/household"
    const val MEMBER = "settings/member?id={id}"
    const val PRIVACY = "settings/privacy"
    const val MEAL = "meal/{id}"
    const val MEAL_EDIT = "meal/{id}/edit"
    const val MEAL_REPORT = "meal/{id}/report?replace={replace}"
    const val PREP = "prep/{plan}?session={session}"
    const val QUICK_ADD = "journal/add/{day}"
    const val NOTIFICATIONS = "settings/notifications"
    const val HYDRATION = "settings/hydration"
    const val PROFILE_EDIT = "profile/edit"
    const val WEIGHT = "profile/weight"
    const val PROGRESS = "profile/progress"
    const val MEASUREMENT = "profile/measurement"
    const val MACROS = "profile/macros"
    const val CALIBRATION = "profile/calibration"
    const val RECIPE = "recipe/{id}"
    const val RECIPE_EDIT = "recipe/edit?id={id}"
    const val EXTRA = "journal/extra/{day}"
    const val SUMMARY = "journal/summary/{plan}"
    const val NEW_WEEK = "plan/new"
    const val REGENERATE = "day/{id}/regenerate"
    const val HISTORY = "plan/history"
    const val PAYWALL = "subscription/paywall"
    const val SUBSCRIPTION = "settings/subscription"
    const val INVITE = "settings/invite"
    const val LEGAL = "settings/legal/{privacy}"
    const val MEMBER_JOURNAL = "settings/member/{id}/journal"
    const val PLAN_VIEW = "plan/view/{id}"
    const val STOCK = "shopping/stock?plan={plan}"
}

@Composable
private fun AppNavigation(database: ShreddishDatabase, model: AppModel, profile: ProfileEntity, today: LocalDate, initialTab: Tab = Tab.MEALS) {
    val nav = rememberNavController()
    val context = androidx.compose.ui.platform.LocalContext.current
    val state by model.state.collectAsState()
    val preferences by remember { database.preferences().observe() }.collectAsState(initial = null)
    val members by remember { database.members().observe() }.collectAsState(initial = emptyList())
    val prefs = preferences ?: model.newPreferences()
    // Jamais au-delà des onglets (repas disparu et retour demandé en même temps : un seul retour).
    val back: () -> Unit = { if (nav.previousBackStackEntry != null) nav.popBackStack() }
    val tabState = rememberSaveable { mutableStateOf(initialTab) }
    val meals = app.shreddish.ui.meals.rememberMealsState(today)
    val scrollToTop = remember { androidx.compose.runtime.mutableIntStateOf(0) }
    // Rappel touché : recette du repas, session, planification, pesée ou courses.
    // Lu en flux : un effet relancé par la remise à zéro du lien serait annulé avant d'avoir navigué.
    LaunchedEffect(Unit) { model.deepLink.collect { link ->
        val l = link ?: return@collect
        model.deepLink.value = null
        nav.popBackStack(Route.TABS, false)
        val plans = PlanStore(database).active()
        when (l.kind) {
            "MEAL" -> plans.flatMap { it.days }.firstOrNull { it.day.dayKey == l.dayKey }?.meals?.firstOrNull { it.order == l.order }?.let { tabState.value = Tab.MEALS; meals.dayKey = l.dayKey; nav.navigate("meal/${it.id}") }
            // Onglet concerné sous l'écran ouvert, comme iOS (`NotificationService.open`).
            "PREP" -> { tabState.value = Tab.MEALS; plans.firstOrNull { it.plan.startDayKey == l.dayKey }?.let { meals.showWeek(it, today); nav.navigate("prep/${it.plan.id}") } }
            "PLAN_NEXT" -> { tabState.value = Tab.MEALS; plans.maxByOrNull { it.endDay }?.let { meals.showWeek(it, today) }; nav.navigate("plan/new") }
            "WEIGH_IN" -> { tabState.value = Tab.TRACKING; nav.navigate(Route.WEIGH_IN) }
            "SHOPPING" -> tabState.value = Tab.SHOPPING
            "HYDRATION" -> { tabState.value = Tab.MEALS; meals.showToday() }
            // Bilan du planning qui se termine ce jour-là, même archivé depuis (toucher le lendemain).
            "RECAP" -> {
                tabState.value = Tab.MEALS
                meals.showToday()
                val dao = database.plans()
                val all = (dao.activePlans() + dao.pastPlans()).map { dao.withDays(it) }
                app.shreddish.notifications.recapPlan(all, l.dayKey, LocalDate.now())?.let { nav.navigate("journal/summary/${it.plan.id}") }
            }
            // Debug : écran ouvert directement pour les captures (`--es reminderKind route:settings`).
            else -> if (BuildConfig.DEBUG && l.kind.startsWith("route:")) nav.navigate(l.kind.removePrefix("route:"))
        }
    } }
    // Transitions iOS : écran poussé depuis la droite (l'ancien recule un peu), feuilles montant du bas.
    val sheets = emptySet<String>()
    // Feuilles (`.sheet` iOS) : dialogues plein écran, l'écran d'en dessous reste visible derrière le voile.
    val sheetDialog = app.shreddish.ui.FullScreenDialogProperties
    val iosSpring = androidx.compose.animation.core.tween<androidx.compose.ui.unit.IntOffset>(380, easing = androidx.compose.animation.core.CubicBezierEasing(0.2f, 0.9f, 0.2f, 1f))
    val reduce = app.shreddish.ui.reduceMotion()
    var tab by tabState
    var adding by rememberSaveable { mutableStateOf(false) }
    var toast by remember { mutableStateOf<String?>(null) }
    val noted: (Double) -> Unit = { toast = context.getString(R.string.ecart_note, app.shreddish.ui.Format.kcal(it)) }
    fun select(target: Tab) {
        val onTabs = nav.currentBackStackEntry?.destination?.route == Route.TABS
        // Onglet déjà affiché, sans écran poussé : son contenu remonte en haut (iOS).
        if (tab == target && onTabs) scrollToTop.intValue++
        tab = target
        if (!onTabs) nav.popBackStack(Route.TABS, false)
    }
    // Même fonction d'une recomposition à l'autre.
    val choose: (Tab) -> Unit = remember(nav) { ::select }
    val openSettings: () -> Unit = { nav.navigate(Route.SETTINGS) { launchSingleTop = true } }
    val navigationInset = androidx.compose.foundation.layout.WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxSize()) {
    // Fenêtre large et haute (tablette) : barre latérale à la place de la barre du bas.
    val rail = maxWidth >= 700.dp && maxHeight >= 620.dp
    androidx.compose.runtime.CompositionLocalProvider(LocalSideRail provides rail, LocalOpenProfile provides openSettings, LocalAddMenuOpen provides adding) {
    Row(Modifier.fillMaxSize()) {
    if (rail) MarketSideRail(tab, ::select, add = { adding = true }, profile = openSettings, Modifier.zIndex(1f))
    Box(Modifier.weight(1f)) {
    @OptIn(androidx.compose.animation.ExperimentalSharedTransitionApi::class)
    androidx.compose.animation.SharedTransitionLayout {
    androidx.compose.runtime.CompositionLocalProvider(app.shreddish.ui.LocalBottomInset provides navigationInset, app.shreddish.ui.LocalSharedScope provides this, app.shreddish.ui.LocalScrollToTop provides scrollToTop) {
    NavHost(
        nav, Route.TABS, Modifier.fillMaxSize().background(Theme.palette.paper),
        enterTransition = {
            if (targetState.destination.route == Route.MEAL && initialState.destination.route == Route.TABS) androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(350))
            else if (reduce) androidx.compose.animation.fadeIn()
            else if (targetState.destination.route in sheets) androidx.compose.animation.slideInVertically(iosSpring) { it }
            else androidx.compose.animation.slideInHorizontally(iosSpring) { it }
        },
        exitTransition = {
            if (targetState.destination.route == Route.MEAL && initialState.destination.route == Route.TABS) androidx.compose.animation.fadeOut(androidx.compose.animation.core.tween(350), targetAlpha = 0.99f)
            else if (reduce || targetState.destination.route in sheets) androidx.compose.animation.fadeOut(androidx.compose.animation.core.tween(380), targetAlpha = 0.9f)
            else androidx.compose.animation.slideOutHorizontally(iosSpring) { -it / 3 } + androidx.compose.animation.fadeOut(androidx.compose.animation.core.tween(380), targetAlpha = 0.85f)
        },
        popEnterTransition = {
            if (initialState.destination.route == Route.MEAL && targetState.destination.route == Route.TABS) androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(350), initialAlpha = 0.99f)
            else if (reduce || initialState.destination.route in sheets) androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(380), initialAlpha = 0.9f)
            else androidx.compose.animation.slideInHorizontally(iosSpring) { -it / 3 }
        },
        popExitTransition = {
            if (initialState.destination.route == Route.MEAL && targetState.destination.route == Route.TABS) androidx.compose.animation.fadeOut(androidx.compose.animation.core.tween(350))
            else if (reduce) androidx.compose.animation.fadeOut()
            else if (initialState.destination.route in sheets) androidx.compose.animation.slideOutVertically(iosSpring) { it }
            else androidx.compose.animation.slideOutHorizontally(iosSpring) { it }
        },
    ) {
        composable(Route.TABS) {
          val trackingActions = remember(nav, model) {
              TrackingActions(
                  edit = { nav.navigate(Route.PROFILE_EDIT) }, progress = { nav.navigate(Route.PROGRESS) }, macros = { nav.navigate(Route.MACROS) },
                  calibration = { nav.navigate(Route.CALIBRATION) }, weighIn = { nav.navigate(Route.WEIGH_IN) }, weightHistory = { nav.navigate(Route.WEIGHT) },
                  targetDetail = { nav.navigate(Route.TARGET_DETAIL) }, weekReview = { nav.navigate("journal/summary/$it") }, dismissCalibration = model::dismissCalibration, recalc = model::recalcTargets,
              )
          }
          val journal = remember(nav, model) {
              JournalActions(model::setStatus, addExtra = { nav.navigate("journal/add/$it") }, deleteExtra = model::deleteExtra, summary = { nav.navigate("journal/summary/$it") },
                  skipRemaining = model::skipRemaining, restorePlanned = model::restorePlanned)
          }
          androidx.compose.runtime.CompositionLocalProvider(app.shreddish.ui.LocalNavScope provides this) {
            Tabs(database, model, profile, today, members, prefs, openMeal = { nav.navigate("meal/$it") },
                plan = { nav.navigate(Route.NEW_WEEK) }, regenerate = { nav.navigate("day/$it/regenerate") },
                openPrep = { plan, session -> nav.navigate("prep/$plan" + (session?.let { "?session=$it" } ?: "")) },
                tab = tab, select = choose, add = { adding = true }, meals = meals, openHistory = { nav.navigate(Route.HISTORY) },
                openStock = { nav.navigate("shopping/stock?plan=" + Uri.encode(it ?: "")) },
                trackingActions = trackingActions,
                openRecipe = { id -> if (id == null) nav.navigate("recipe/edit") else nav.navigate("recipe/$id") },
                journal = journal)
          }
        }
        composable(Route.SETTINGS) {
            val appearance by model.appearance.collectAsState()
            val hydration by model.hydrationSettings.collectAsState()
            val water by model.automaticHydrationGoal.collectAsState()
            val allowed = app.shreddish.ui.settings.rememberNotificationsAllowed { model.reminders.areAllowed }
            LaunchedEffect(Unit) { model.refreshHydration() }
            SettingsScreen(
                profile, prefs, members, appearance, model::setAppearance,
                SettingsActions(
                    profile = { nav.navigate(Route.PROFILE_EDIT) }, preferences = { nav.navigate(Route.PREFERENCES) }, budget = { nav.navigate("settings/preferences/${PreferencePage.BUDGET.route}") },
                    household = { nav.navigate(Route.HOUSEHOLD) }, hydration = { nav.navigate(Route.HYDRATION) },
                    hydrationGoalMl = if (hydration.enabled) hydration.manualGoalMl ?: water else null, notifications = { nav.navigate(Route.NOTIFICATIONS) },
                    // Refusées dans Android : « Désactivées », même avec des rappels cochés.
                    reminders = if (allowed) model.notificationSettings.collectAsState().value.active else 0,
                    subscription = { nav.navigate(Route.SUBSCRIPTION) },
                    // Comme iOS : essai en cours, actif, sinon l'offre d'essai.
                    subscriptionDetail = model.subscriptions.active.collectAsState().value?.let {
                        stringResource(if (it.isTrial()) R.string.essai_en_cours else R.string.actif)
                    } ?: stringResource(R.string.essai_gratuit_de_7_jours),
                    privacy = { nav.navigate(Route.PRIVACY) },
                    // Codes d'invitation en dev seulement (spec 031, 2026-12-22).
                    invite = if (BuildConfig.INVITES && model.serverMode) ({ nav.navigate(Route.INVITE) }) else null,
                    inviteDetail = model.inviteAccessEnd.collectAsState().value?.takeIf { it.isAfter(java.time.Instant.now()) }?.let {
                        stringResource(R.string.acces_a_l_ia_jusqu_au, java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.MEDIUM)
                            .format(it.atZone(java.time.ZoneId.systemDefault()).toLocalDate()))
                    } ?: stringResource(R.string.j_ai_un_code_d_invitation),
                    eraseAll = { model.eraseAll(); nav.popBackStack(Route.TABS, false) },
                ), back,
            )
        }
        composable(Route.MEAL, listOf(navArgument("id") { type = NavType.LongType })) { entry ->
          androidx.compose.runtime.CompositionLocalProvider(app.shreddish.ui.LocalNavScope provides this) {
            val id = entry.arguments?.getLong("id") ?: 0
            val store = remember { PlanStore(database) }
            val plans by remember(store) { store.observeAll() }.collectAsState(initial = null)
            val saved by remember { database.recipes().observe() }.collectAsState(initial = emptyList())
            val preparing by model.recipes.preparing.collectAsState()
            val sessions by model.recipes.sessions.collectAsState()
            val plan = plans?.firstOrNull { p -> p.days.any { d -> d.meals.any { it.id == id } } }
            val meal = plan?.days?.flatMap { it.meals }?.firstOrNull { it.id == id }
            val scope = rememberCoroutineScope()
            // Nouveau repas (« Autre idée », recette) : sa fiche remplace celle du repas remplacé, comme iOS.
            // Appelé sur le fil principal (portée de l'AppModel), même si cette fiche est déjà fermée.
            val openReplacement: (Long) -> Unit = { newId ->
                nav.navigate("meal/$newId") { popUpTo(Route.MEAL) { inclusive = true } }
            }
            if (plans != null && meal == null) LaunchedEffect(Unit) { if (nav.currentBackStackEntry?.id == entry.id) back() }
            if (meal != null && plan != null) {
                // Jour passé : repas seulement cochés, pas d'autre idée (comme « Remplacer ce repas »).
                val replaceable = plan.plan.isCurrent && plan.days.firstOrNull { d -> d.meals.any { it.id == id } }?.day?.day?.isBefore(today) == false
                val askReplace by entry.savedStateHandle.getStateFlow(REPLACE_AFTER_REPORT, false).collectAsState()
                val session = meal.prepSessionRef?.let { ref -> plan.plan.prepSessions.firstOrNull { it.index == ref } }
                Box {
                    MealDetailScreen(
                        meal, plan.plan.isCurrent, state.isBusy,
                        meal.id in preparing || (meal.prepSessionRef != null && "${plan.plan.id}-${meal.prepSessionRef}" in sessions),
                        saved, members, prefs.settings(members.flatMap { it.allergies }).allergies, prefs.supplements, session?.title,
                        MealActions(
                            replace = { model.replaceMeal(meal.id, it, openReplacement) }, replaceOptions = model::replaceOptions, placeRecipe = { model.placeRecipe(meal.id, it, openReplacement) }, toggleSaved = { model.toggleSaved(meal.dto) }, edit = { nav.navigate("meal/${meal.id}/edit") },
                            prioritize = { model.recipes.prioritize(meal.id) }, ban = { model.ban(it) }, replaceAll = model::replaceAll,
                            openSession = session?.let { s -> { nav.navigate("prep/${plan.plan.id}?session=${s.index}") } },
                            // Mode serveur seulement : c'est lui qui reçoit le signalement.
                            report = if (model.serverMode) ({ model.openReport(); nav.navigate("meal/${meal.id}/report?replace=$replaceable") }) else null,
                        ),
                        back,
                        replaceable = replaceable, askReplace = askReplace, replaceAsked = { entry.savedStateHandle[REPLACE_AFTER_REPORT] = false },
                        undoable = state.undoable, undo = model::undoReplacement, dismissUndo = model::dismissUndo,
                        plan = plan,
                    )
                }
            }
          }
        }
        dialog(Route.MEAL_EDIT, listOf(navArgument("id") { type = NavType.LongType }), dialogProperties = sheetDialog) { entry ->
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.LARGE, dismiss = back) {
            val id = entry.arguments?.getLong("id") ?: 0
            var meal by remember { mutableStateOf<app.shreddish.data.MealEntity?>(null) }
            LaunchedEffect(id) { meal = database.plans().meal(id) }
            meal?.let { current ->
                Box(Modifier) {
                    MealEditScreen(
                        current.dto, model.resolver(prefs), prefs.settings(members.flatMap { it.allergies }).allergies,
                        stringResource(R.string.modifier_le_repas), save = { model.updateMeal(id, it) }, back,
                    )
                }
            }
        }
        }
        dialog(Route.MEAL_REPORT, listOf(navArgument("id") { type = NavType.LongType }, navArgument("replace") { type = NavType.BoolType; defaultValue = false }), dialogProperties = sheetDialog) { entry ->
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.FIT, dismiss = back) {
                val id = entry.arguments?.getLong("id") ?: 0
                var meal by remember { mutableStateOf<app.shreddish.data.MealEntity?>(null) }
                LaunchedEffect(id) { meal = database.plans().meal(id) }
                val report by model.report.collectAsState()
                meal?.let { current ->
                    app.shreddish.ui.meal.ReportMealScreen(current.name, report, send = { reason, comment -> model.sendReport(reason, current.dto, comment) }, back,
                        replace = if (entry.arguments?.getBoolean("replace") == true) ({ nav.previousBackStackEntry?.savedStateHandle?.set(REPLACE_AFTER_REPORT, true) }) else null)
                }
            }
        }
        composable(Route.PREP, listOf(navArgument("plan") { type = NavType.StringType }, navArgument("session") { type = NavType.IntType; defaultValue = -1 })) { entry ->
            val planId = entry.arguments?.getString("plan")
            val session = entry.arguments?.getInt("session")?.takeIf { it >= 0 }
            val store = remember { PlanStore(database) }
            // Historique compris : planning passé ouvert depuis l'historique ou devenu historique entre-temps.
            val plans by remember(store) { store.observeAll() }.collectAsState(initial = null)
            val writing by model.recipes.sessions.collectAsState()
            val plan = plans?.firstOrNull { it.plan.id == planId }
            // Planning introuvable (supprimé, remplacé) : retour, jamais de page vide.
            LaunchedEffect(plans != null, plan == null) { if (plans != null && plan == null) back() }
            plan?.let {
                Box {
                    PrepSessionScreen(it, session, today, app.shreddish.data.Household.portions(members), writing.isNotEmpty(), model.recipes::fillMissing,
                        openMeal = { nav.navigate("meal/$it") }, back)
                }
            }
        }
        composable(Route.RECIPE, listOf(navArgument("id") { type = NavType.StringType })) { entry ->
            val id = entry.arguments?.getString("id")
            val recipes by remember { database.recipes().observe() }.collectAsState(initial = null)
            recipes?.firstOrNull { it.id == id }?.let { recipe ->
                Box {
                    SavedRecipeScreen(recipe, prefs.supplements, prefs.settings(members.flatMap { it.allergies }).allergies, setQueued = { model.saveRecipe(recipe.copy(isQueued = it)) },
                        edit = { nav.navigate("recipe/edit?id=${recipe.id}") }, delete = { model.deleteRecipe(recipe.id) }, back)
                }
            }
        }
        dialog(Route.RECIPE_EDIT, listOf(navArgument("id") { type = NavType.StringType; nullable = true }), dialogProperties = sheetDialog) { entry ->
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.LARGE, dismiss = back) {
            val id = entry.arguments?.getString("id")
            val recipes by remember { database.recipes().observe() }.collectAsState(initial = null)
            // Nouvelle recette : ingrédients des 7 derniers jours planifiés, à ajouter d'un toucher.
            val recentIngredients by androidx.compose.runtime.produceState(emptyList<app.shreddish.core.IngredientDTO>(), id) {
                if (id == null) value = PlanStore(database).observeAll().first().flatMap { it.days }.sortedByDescending { it.day.day }.take(7).flatMap { it.meals }.flatMap { it.ingredients }
            }
            recipes?.let { list ->
                val existing = list.firstOrNull { it.id == id }
                Box(Modifier) {
                    MealEditScreen(
                        existing?.dto ?: BLANK_RECIPE, model.resolver(prefs), prefs.settings(members.flatMap { it.allergies }).allergies,
                        stringResource(if (existing == null) R.string.nouvelle_recette else R.string.modifier_la_recette),
                        save = { meal -> model.saveRecipe(existing?.applying(meal) ?: app.shreddish.data.SavedRecipeEntity.of(meal, System.currentTimeMillis())) }, back,
                        recipe = true, recent = recentIngredients,
                    )
                }
            }
        }
        }
        composable(Route.PROFILE_EDIT) {
            Box {
                ProfileEditScreen(profile, save = { draft ->
                    draft.applied(profile, today)?.let(model::saveProfile)
                }, back)
            }
        }
        // Pesée : feuille ouverte par « + », Suivi ou le rappel.
        dialog(Route.WEIGH_IN, dialogProperties = sheetDialog) {
            val weights by remember { database.profiles().weights() }.collectAsState(initial = null)
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.FIT, dismiss = back) {
                weights?.let { app.shreddish.ui.journal.WeighInSheet(it, profile.weightKg, today, profile.targets(today)?.targetKcal, model::recalcTargets, model::saveWeight) }
            }
        }
        composable(Route.WEIGHT) {
            val weights by remember { database.profiles().weights() }.collectAsState(initial = null)
            weights?.let { WeightScreen(profile, it, { nav.navigate(Route.WEIGH_IN) }, model::recalcTargets, model::deleteWeight, back) }
        }
        composable(Route.PROGRESS) {
            val weights by remember { database.profiles().weights() }.collectAsState(initial = emptyList())
            val measurements by remember { database.progress().observeMeasurements() }.collectAsState(initial = emptyList())
            val photos by remember { database.progress().observePhotos() }.collectAsState(initial = emptyList())
            val store = remember { PlanStore(database) }
            val plans by remember(store) { store.observeAll() }.collectAsState(initial = emptyList())
            val report = monthlyReport(today, weights, measurements, plans)
            Box {
                BodyProgressScreen(report, measurements, photos, model.photosDir, addMeasurement = { nav.navigate(Route.MEASUREMENT) }, deleteMeasurement = model::deleteMeasurement,
                    addPhoto = model::addPhoto, deletePhoto = model::deletePhoto, back, goal = profile.goal)
            }
        }
        dialog(Route.MEASUREMENT, dialogProperties = sheetDialog) {
            val past by remember { database.progress().observeMeasurements() }.collectAsState(initial = null)
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.FIT, dismiss = back) { past?.let { MeasurementScreen(it, model::saveMeasurement, back) } }
        }
        composable(Route.MACROS) { Box { MacroSettingsScreen(profile, model::saveProfile, back) } }
        composable(Route.CALIBRATION) {
            val outcome by androidx.compose.runtime.produceState<app.shreddish.core.CalibrationOutcome?>(null, profile) { value = model.calibration.outcome(profile) }
            Box {
                CalibrationScreen(profile, outcome, model.calibration.formulaTdee(profile), setAuto = { model.saveProfile(profile.copy(autoCalibrate = it)) },
                    recalibrate = model::recalibrate, reset = model::resetCalibration, back)
            }
        }
        composable(Route.HYDRATION) {
            val settings by model.hydrationSettings.collectAsState()
            val automatic by model.automaticHydrationGoal.collectAsState()
            LaunchedEffect(Unit) { model.refreshHydration() }
            Box {
                app.shreddish.ui.settings.HydrationScreen(settings, automatic, model.healthConnect, { model.reminders.areAllowed }, model::saveHydrationSettings, back)
            }
        }
        composable(Route.NOTIFICATIONS) {
            val settings by model.notificationSettings.collectAsState()
            Box { NotificationsScreen(settings, { model.reminders.areAllowed }, model::saveNotificationSettings, back, rescheduled = model::reschedule) }
        }
        dialog(Route.QUICK_ADD, listOf(navArgument("day") { type = NavType.LongType }), dialogProperties = sheetDialog) { entry ->
            // Ajustée au contenu : courte vide, grandit avec les résultats de la recherche.
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.FIT, dismiss = back) {
            val day = entry.arguments?.getLong("day") ?: 0
            Box(Modifier) {
                QuickAddScreen(database.journal(), day, prefs.settings(members.flatMap { it.allergies }).allergies, manual = { nav.navigate("journal/extra/$day") }, back, noted = { noted(it) })
            }
        }
        }
        dialog(Route.EXTRA, listOf(navArgument("day") { type = NavType.LongType }), dialogProperties = sheetDialog) { entry ->
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.FIT, dismiss = back) {
            val day = entry.arguments?.getLong("day") ?: 0
            Box(Modifier) {
                // Saisie libre enregistrée : retour à « Ajouter au journal », encore ouvert (iOS ne ferme que cette feuille).
                AddExtraScreen { name, quantity, macros -> model.addExtra(day, name, quantity, macros); noted(macros.kcal); back() }
            }
        }
        }
        composable(Route.STOCK, listOf(navArgument("plan") { type = NavType.StringType; defaultValue = "" })) { entry ->
            val planId = entry.arguments?.getString("plan")?.takeIf { it.isNotEmpty() }
            Box {
                app.shreddish.ui.shopping.StockScreen(
                    app.shreddish.ui.shopping.StockActions(
                        load = { model.stock(planId) }, remove = model::removeStock,
                        save = { product, quantity, estimated, frozen, replacing -> model.saveStock(product, quantity, estimated, frozen, replacing, planId) },
                    ), back,
                )
            }
        }
        composable(Route.HISTORY) {
            val store = remember { PlanStore(database) }
            val plans by remember(store) { store.observeAll() }.collectAsState(initial = emptyList())
            Box {
                app.shreddish.ui.week.HistoryScreen(plans, today, open = { nav.navigate("plan/view/$it") }, delete = model::deletePlan, back = back)
            }
        }
        composable(Route.PLAN_VIEW, listOf(navArgument("id") { type = NavType.StringType })) { entry ->
            val id = entry.arguments?.getString("id")
            val store = remember { PlanStore(database) }
            val plans by remember(store) { store.observeAll() }.collectAsState(initial = null)
            val plan = plans?.firstOrNull { it.plan.id == id }
            if (plans != null && plan == null) LaunchedEffect(Unit) { if (nav.currentBackStackEntry?.id == entry.id) back() }
            val state by model.state.collectAsState()
            plan?.let {
                Box {
                    // Planning en cours ouvert depuis l'historique : repas remplaçables et jours régénérables, comme dans l'onglet Repas.
                    app.shreddish.ui.week.HistoryPlanScreen(
                        it, today, state.isBusy,
                        app.shreddish.ui.week.WeekActions(
                            plan = {}, delete = {}, openMeal = { m -> nav.navigate("meal/$m") }, replaceMeal = model::replaceMeal,
                            replaceOptions = model::replaceOptions, placeRecipe = model::placeRecipe, regenerateDay = { d -> nav.navigate("day/$d/regenerate") },
                            undo = model::undoReplacement, dismissUndo = model::dismissUndo,
                            openPrep = { p, s -> nav.navigate("prep/$p" + (s?.let { i -> "?session=$i" } ?: "")) }, budget = model::weekBudget,
                            reduceCost = model::reduceCost, budgetNotice = model::budgetNoticeText, bannedMeals = model::bannedMeals, replaceAll = model::replaceAll,
                        ),
                        app.shreddish.ui.week.DayExtras(prefs.settings(members.flatMap { m -> m.allergies }).allergies, portions = app.shreddish.data.Household.portions(members)),
                        back,
                    )
                }
            }
        }
        composable(Route.SUMMARY, listOf(navArgument("plan") { type = NavType.StringType })) { entry ->
            val planId = entry.arguments?.getString("plan")
            val store = remember { PlanStore(database) }
            // Tous les plannings : le rappel « Bilan » peut viser un planning archivé depuis.
            val plans by remember(store) { store.observeAll() }.collectAsState(initial = emptyList())
            plans.firstOrNull { it.plan.id == planId }?.let { plan ->
                Box { WeeklySummaryScreen(plan, today, back) }
            }
        }
        // Feuille « Planifier » : début et restes calculés par la feuille elle-même (stock, FR-2725).
        dialog(Route.NEW_WEEK, dialogProperties = sheetDialog) {
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.LARGE, dismiss = back) {
            val store = remember { PlanStore(database) }
            val plans by remember(store) { store.observeActive() }.collectAsState(initial = emptyList())
            val saved by remember { database.recipes().observe() }.collectAsState(initial = emptyList())
            Box(Modifier) {
                NewWeekScreen(today, plans, saved, start = { start, days, pantry, recipes ->
                    back()
                    // Semaine créée : retour à aujourd'hui, puis sa vue si elle commence plus tard (comme iOS).
                    meals.showToday()
                    model.generateWeek(start, days, pantry, recipes)
                }, budgetCeiling = prefs.budgetCeilingPerPortion * app.shreddish.data.Household.portions(members), minimum = { model.budgetMinimum(it) }, floorNote = { model.budgetMinimum(it, basis = app.shreddish.core.BudgetBasis.EATEN) }, offers = model::hackOffers, checkHack = model::checkHack,
                    stock = { from, to -> model.shopping.stockEntries(from, to, emptyList()) }, openStock = { nav.navigate("shopping/stock?plan=") })
            }
        }
        }
        dialog(Route.REGENERATE, listOf(navArgument("id") { type = NavType.LongType }), dialogProperties = sheetDialog) { entry ->
            // Ajustée au contenu : grandit quand « Oui » ajoute les ingrédients à écouler.
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.FIT, dismiss = back) {
            val id = entry.arguments?.getLong("id") ?: 0
            val store = remember { PlanStore(database) }
            var suggestions by remember { mutableStateOf(emptyList<app.shreddish.core.IngredientDTO>()) }
            var target by remember { mutableStateOf<LocalDate?>(null) }
            LaunchedEffect(id) {
                val plan = store.active().firstOrNull { p -> p.days.any { it.day.id == id } } ?: return@LaunchedEffect
                target = plan.days.firstOrNull { it.day.id == id }?.day?.day
                suggestions = PlanStore.uneatenIngredients(listOfNotNull(store.previousPlan(plan.plan), plan), today)
            }
            Box(Modifier) {
                RegenerateDayScreen(suggestions, start = { pantry -> back(); model.regenerateDay(id, pantry) }, day = target)
            }
        }
        }
        composable(Route.TARGET_DETAIL) {
            Box { profile.targets(today)?.let { app.shreddish.ui.targets.TargetDetailScreen(profile, it, back) } }
        }
        composable(Route.PREFERENCES) {
            PreferencesScreen(prefs, model.prices.habitsFlow.collectAsState().value.store, model.variety.collectAsState().value, open = { nav.navigate("settings/preferences/${it.route}") }, back)
        }
        composable(Route.PREFERENCE_PAGE, listOf(navArgument("page") { type = NavType.StringType })) { entry ->
            when (PreferencePage.entries.firstOrNull { it.route == entry.arguments?.getString("page") } ?: PreferencePage.RHYTHM) {
                PreferencePage.RHYTHM -> RhythmPage(prefs, model::savePreferences, back)
                PreferencePage.TASTES -> TastesPage(prefs, model::savePreferences, model.variety.collectAsState().value, profile.adaptedVariety(LocalDate.now()), model::setVariety, back)
                PreferencePage.HEALTH -> HealthPreferencesPage(prefs, model::savePreferences, openSupplement = { nav.navigate("settings/supplement/" + Uri.encode(it)) }, back)
                PreferencePage.KITCHEN -> KitchenPage(prefs, model::savePreferences, back)
                PreferencePage.BUDGET -> {
                    val level by model.prices.level.collectAsState()
                    val choices by remember { database.shopping().observeChoices() }.collectAsState(initial = emptyList())
                    val minimum by androidx.compose.runtime.produceState<Double?>(null, prefs, choices, level) { value = model.budgetMinimum(7, prefs, basis = app.shreddish.core.BudgetBasis.EATEN) }
                    BudgetPage(
                        prefs, model::savePreferences,
                        BudgetControls(level, model::resetPriceCalibration, model.prices.habitsFlow.collectAsState().value, model::setHabits, choices.associate { it.productId to it.accepted }, model::decideSmartBuy),
                        minimum, app.shreddish.data.Household.portions(members), back,
                    )
                }
            }
        }
        dialog(Route.SUPPLEMENT, listOf(navArgument("name") { type = NavType.StringType }), dialogProperties = sheetDialog) { entry ->
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.FIT, dismiss = back) { SupplementSheet(entry.arguments?.getString("name").orEmpty(), prefs, model::savePreferences, back) }
        }
        composable(Route.HOUSEHOLD) {
            Box {
                val intakes by remember { database.members().observeIntakes() }.collectAsState(initial = emptyList())
                val todayKey = today.year * 10_000 + today.monthValue * 100 + today.dayOfMonth
                HouseholdScreen(members, edit = { id -> nav.navigate("settings/member" + (id?.let { "?id=$it" } ?: "")) }, back,
                    todayKcal = intakes.filter { it.dayKey == todayKey }.groupBy { it.memberId }.mapValues { (_, list) -> list.sumOf { it.kcal } },
                    openJournal = { nav.navigate("settings/member/$it/journal") })
            }
        }
        dialog(Route.MEMBER, listOf(navArgument("id") { type = NavType.StringType; nullable = true }), dialogProperties = sheetDialog) { entry ->
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.LARGE, dismiss = back) {
            val id = entry.arguments?.getString("id")
            Box(Modifier) {
                val weights by remember { database.members().observeWeights() }.collectAsState(initial = emptyList())
                MemberSheet(members.firstOrNull { it.id == id }, profile.targets(today)?.targetKcal ?: 0, model::saveMember, model::deleteMember, back,
                    weights = weights.filter { it.memberId == id })
            }
        }
        }
        composable(Route.MEMBER_JOURNAL, listOf(navArgument("id") { type = NavType.StringType })) { entry ->
            val id = entry.arguments?.getString("id")
            val store = remember { PlanStore(database) }
            val plans by remember(store) { store.observeActive() }.collectAsState(initial = emptyList())
            val intakes by remember { database.members().observeIntakes() }.collectAsState(initial = emptyList())
            members.firstOrNull { it.id == id }?.let { member ->
                Box {
                    app.shreddish.ui.settings.MemberJournalScreen(
                        member, intakes, plans.flatMap { it.days }, today,
                        app.shreddish.ui.settings.MemberJournalActions(
                            logMeal = { meal, day, fraction -> model.logMemberMeal(member, meal, day, fraction) },
                            unlogMeal = { day, order -> model.unlogMemberMeal(member.id, day, order) },
                            addExtra = { day, name, kcal, protein -> model.addMemberExtra(member.id, day, name, kcal, protein) },
                            delete = model::deleteMemberIntake,
                        ),
                        back,
                    )
                }
            }
        }
        composable(Route.PRIVACY) {
            val consent by model.consentGranted.collectAsState()
            val context = androidx.compose.ui.platform.LocalContext.current
            Box {
                PrivacyScreen(consent, model::setConsent, back, openLegal = { nav.navigate("settings/legal/$it") }, export = { model.exportData { context.startActivity(it) } },
                    eraseAll = { model.eraseAll(); nav.popBackStack(Route.TABS, false) })
            }
        }
        dialog(Route.PAYWALL, dialogProperties = sheetDialog) {
            app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.LARGE, dismiss = back) {
            Box(Modifier) {
                app.shreddish.ui.settings.PaywallScreen(model.subscriptions, close = back)
            }
        }
        }
        composable(Route.SUBSCRIPTION) {
            Box {
                app.shreddish.ui.settings.SubscriptionScreen(model.subscriptions, openPaywall = { nav.navigate(Route.PAYWALL) }, back = back)
            }
        }
        if (BuildConfig.INVITES) composable(Route.INVITE) {
            val end by model.inviteAccessEnd.collectAsState()
            Box {
                app.shreddish.ui.settings.InviteScreen(end, model::redeemInvite, back)
            }
        }
        composable(Route.LEGAL, listOf(navArgument("privacy") { type = NavType.BoolType })) { entry ->
            Box { app.shreddish.ui.settings.LegalTextScreen(entry.arguments?.getBoolean("privacy") ?: true, back) }
        }
    }
    }
    }
    }
    }
    if (adding) {
        val hydration = model.hydrationSettings.collectAsState().value
        AddMenu(
            QuickAction.entries.filter {
                when (it) {
                    QuickAction.PLAN -> model.hasAPIKey && !state.isBusy
                    QuickAction.WATER -> hydration.enabled
                    else -> true
                }
            },
            dismiss = { adding = false },
        ) { action ->
            when (action) {
                QuickAction.RECIPE -> { select(Tab.RECIPES); nav.navigate("recipe/edit") }
                QuickAction.PLAN -> { select(Tab.MEALS); nav.navigate(Route.NEW_WEEK) }
                QuickAction.WEIGH -> nav.navigate(Route.WEIGH_IN)
                QuickAction.WATER -> { model.addWaterAsync(null); toast = context.getString(R.string.un_verre_ajoute, app.shreddish.ui.journal.mlText(hydration.glassMl)) }
                QuickAction.EXTRA -> nav.navigate("journal/add/${model.todayId(today)}")
            }
        }
    }
    LaunchedEffect(toast) { if (toast != null) { kotlinx.coroutines.delay(2200); toast = null } }
    var lastToast by remember { mutableStateOf("") }
    toast?.let { lastToast = it }
    androidx.compose.animation.AnimatedVisibility(
        toast != null, Modifier.align(Alignment.TopCenter).statusBarsPadding(),
        enter = androidx.compose.animation.fadeIn() + if (reduce) androidx.compose.animation.EnterTransition.None else androidx.compose.animation.slideInVertically(androidx.compose.animation.core.spring(0.7f, 260f)) { -it * 2 },
        exit = androidx.compose.animation.fadeOut() + if (reduce) androidx.compose.animation.ExitTransition.None else androidx.compose.animation.slideOutVertically { -it * 2 },
    ) { ToastView(lastToast) }
    }
    }
    val week = state.liveWeek
    when {
        week != null && state.busyMessage != null -> WeekGenerationScreen(week, state.liveMeals, state.weekReady)
        state.busyMessage != null -> BusyOverlay(state.busyMessage!!, state.liveMeals.map { it.name })
    }
    // Action demandée sans abonnement : écran d'abonnement.
    LaunchedEffect(state.needsPaywall) {
        if (state.needsPaywall) { model.dismissPaywall(); nav.navigate(Route.PAYWALL) }
    }
    if (state.needsConsent) AIConsentSheet(accept = model::grantConsent, later = model::dismissConsent)
    state.errorMessage?.let { message ->
        ConfirmSheet(
            Glyph.Food("casserole"), stringResource(R.string.generation_impossible), message, model::dismissError,
            confirm = stringResource(R.string.ok), cancel = null, messageTag = "errorMessage",
        )
    }
}

@Composable
private fun Tabs(
    database: ShreddishDatabase, model: AppModel, profile: ProfileEntity, today: LocalDate, members: List<app.shreddish.data.MemberEntity>,
    preferences: PreferencesEntity, openMeal: (Long) -> Unit, plan: (LocalDate) -> Unit, regenerate: (Long) -> Unit,
    openPrep: (String, Int?) -> Unit, journal: JournalActions, openRecipe: (String?) -> Unit, trackingActions: TrackingActions,
    tab: Tab, select: (Tab) -> Unit, add: () -> Unit, meals: app.shreddish.ui.meals.MealsState, openHistory: () -> Unit, openStock: (String?) -> Unit = {},
) {
    // Valeurs lues ici, jamais dans les pages : une page cachée garde les siennes sans être redessinée.
    val state = model.state.collectAsState().value
    // Lu dès le lancement pour tous les onglets (`AppModel.TabData`), `null` tant que pas lu : loader, jamais d'état
    // vide furtif.
    val data = model.tabData
    val plans = data.activePlans.collectAsState().value
    val allPlans = data.allPlans.collectAsState().value
    val freeExtras = data.freeExtras.collectAsState().value
    val items = data.items.collectAsState().value
    val validations = data.validations.collectAsState().value
    val receipts = data.receipts.collectAsState().value
    val choices = data.choices.collectAsState().value
    val recipes = data.recipes.collectAsState().value
    val weights = data.weights.collectAsState().value
    val measurements = data.measurements.collectAsState().value
    val level = model.prices.level.collectAsState().value
    val calibration = model.calibrationMessage.collectAsState().value
    val online = model.network.isOnline.collectAsState().value
    var sharing by remember { mutableStateOf<app.shreddish.data.PlanWithDays?>(null) }
    sharing?.let { plan ->
        // Courses de la semaine (tous les repas) et budget de la période.
        val budget by androidx.compose.runtime.produceState<app.shreddish.ui.week.WeekBudget?>(null, plan) { value = model.weekBudget(plan) }
        budget?.let { b ->
            val limit = b.preferences.settings().budget(plan.days.size, b.portions)
            app.shreddish.ui.share.ShareCardSheet(
                stringResource(R.string.ma_semaine),
                app.shreddish.ui.share.WeekCardStyle.entries.map { style -> { app.shreddish.ui.share.WeekShareCard(plan, b.summary, limit, profile.goal, style) } },
                close = { sharing = null },
            )
        }
    }
    val rail = LocalSideRail.current
    val dock = remember { DockState() }
    val inset = app.shreddish.ui.LocalBottomInset.current
    // Mêmes objets tant que rien ne change : la page affichée ne se redessine pas pour rien.
    val targets = remember(profile, today) { profile.targets(today) }
    val portions = remember(members) { app.shreddish.data.Household.portions(members) }
    val weekActions = remember(model, plan, openMeal, regenerate, openPrep, openHistory, select) {
        WeekActions(
            plan = plan, delete = model::deletePlan, openMeal = openMeal, replaceMeal = model::replaceMeal, replaceOptions = model::replaceOptions, placeRecipe = model::placeRecipe,
            regenerateDay = regenerate, undo = model::undoReplacement, dismissUndo = model::dismissUndo, openPrep = openPrep,
            reduceCost = model::reduceCost, budgetNotice = model::budgetNoticeText,
            history = openHistory, share = { sharing = it }, bannedMeals = model::bannedMeals, replaceAll = model::replaceAll, budget = model::weekBudget,
            openShopping = { select(Tab.SHOPPING) },
        )
    }
    val dayExtras = remember(preferences, members, state.undoable, calibration, state.warningPlanId, state.alertPlanId) {
        DayExtras(preferences.settings(members.flatMap { it.allergies }).allergies, state.undoable, portions,
            calibration, model::dismissCalibration, model::dismissWarning, warningPlanId = state.warningPlanId, alertPlanId = state.alertPlanId,
            excludedFoods = preferences.excludedFoods)
    }
    val shoppingData = remember(items, validations, receipts, choices, preferences, level, portions) {
        if (items == null || validations == null || receipts == null || choices == null) null
        else ShoppingData(items, validations, receipts, choices, preferences, level, portions)
    }
    val shoppingActions = remember(model, openStock) {
        ShoppingActions(
            toggle = { item, plan -> model.toggleItem(item, plan.plan) }, uncheckAll = { model.uncheckAll(it.plan) },
            validate = model::validateShopping, reopen = model::reopenShopping, decide = model::decidePlanHack,
            ban = { model.ban(it) }, replaceAll = model::replaceAll, recordReceipt = model::recordReceipt,
            comparedLevel = { model.prices.level(it) },
            openStock = openStock, reduceCost = model::reduceCost, upcoming = { model.upcomingMeals(it) },
        )
    }
    PreparedDrawings(remember(items) { items.orEmpty().map { it.name }.distinct() }, 44.dp)
    Box(Modifier.fillMaxSize().background(Theme.palette.paper)) {
        // Place de la barre estimée ici ; chaque page suit la hauteur mesurée (`pageInset`) sans être redessinée.
        androidx.compose.runtime.CompositionLocalProvider(app.shreddish.ui.LocalBottomInset provides if (rail) inset else inset + TabBarInset, LocalDock provides dock.takeIf { !rail }) {
            TabPages(tab) { shown ->
                when (shown) {
                    Tab.MEALS -> if (allPlans == null || freeExtras == null) TabLoading() else MealsScreen(
                        allPlans, freeExtras, today, targets, hydrationUi(model, database),
                        // Phrase écrite à l'affichage, dans la langue courante (configuration lue : relue si elle change).
                        model.hasAPIKey, state.isBusy,
                        androidx.compose.ui.platform.LocalConfiguration.current.let { model.warningMessage(state, androidx.compose.ui.platform.LocalContext.current) },
                        weekActions, journal, meals, dayExtras,
                        offline = !online,
                        tip = {
                            // Même astuce le même jour que sur iPhone : jour julien.
                            val day = today.toEpochDay() + 2_440_588
                            if (model.savingTipHiddenDay.collectAsState().value != day) app.shreddish.ui.settings.SavingTipCard(day) { model.hideSavingTip(day) }
                        },
                    )
                    Tab.SHOPPING -> if (plans == null || shoppingData == null) TabLoading() else ShoppingScreen(plans, today, shoppingData, model.shopping, state.isBusy, shoppingActions)
                    Tab.RECIPES -> if (recipes == null) TabLoading() else RecipesScreen(
                        recipes, open = { openRecipe(it) }, create = { openRecipe(null) }, delete = model::deleteRecipe, setQueued = { recipe, on -> model.saveRecipe(recipe.copy(isQueued = on)) },
                    )
                    Tab.TRACKING -> if (targets == null) app.shreddish.ui.targets.IncompleteProfileScreen(trackingActions.edit) else {
                        val photos by remember { database.progress().observePhotos() }.collectAsState(initial = emptyList())
                        if (allPlans == null || weights == null || measurements == null) TabLoading() else {
                            // Semaine d'aujourd'hui, sinon la dernière commencée ; aucune avant le premier planning.
                            val week = remember(allPlans, today) {
                                val (active, past) = allPlans.partition { it.plan.isCurrent }
                                val weeks = PlanStore.browsableWeeks(active.sortedBy { it.plan.startDayKey }, past)
                                // Rien de terminé dans celle-ci : la précédente, plus parlante.
                                PlanStore.weekOf(today, weeks)?.takeIf { !it.plan.startDay.isAfter(today) }?.let { week ->
                                    if (app.shreddish.ui.journal.WeeklySummary.of(week.days, today).adherenceRate != null) week
                                    else weeks.lastOrNull { it.endDay.isBefore(week.plan.startDay) } ?: week
                                }
                            }
                            val report = remember(allPlans, weights, measurements, today) { monthlyReport(today, weights, measurements, allPlans) }
                            TrackingScreen(profile, targets, weights, week, report, today, calibration, trackingActions, photos, model.photosDir)
                        }
                    }
                }
            }
        }
        if (!rail) {
            MarketDock(tab, dock, select, add, Modifier.align(Alignment.BottomCenter))
            FlyingFoods(dock.flight)
        }
    }
}

/** Bilan des 30 derniers jours depuis la base. Tous les plannings, historique compris, un seul exemplaire par jour (`trackedMeals`). */
private fun monthlyReport(
    today: LocalDate, weights: List<app.shreddish.data.WeightEntryEntity>, measurements: List<app.shreddish.data.MeasurementEntity>, plans: List<app.shreddish.data.PlanWithDays>,
): app.shreddish.core.MonthlyReport {
    val days = plans.flatMap { p -> p.days.map { d -> app.shreddish.core.PlannedDayMeals(d.day.day, d.meals.map { it.status }, p.plan.isCurrent, p.plan.createdAtMillis) } }
    return app.shreddish.core.MonthlyReport.make(
        today, weights.map { app.shreddish.core.WeightPoint(app.shreddish.data.dayOf(it.dayKey), it.weightKg) },
        measurements.map { it.day to it.waistCm }, app.shreddish.core.MonthlyReport.trackedMeals(days, today),
    )
}

/** Écran de lancement : nom de l'app et loader, le temps de lire la base et les catalogues. */
@Composable
private fun LaunchLoading() {
    Column(
        Modifier.fillMaxSize().background(Theme.palette.paper).testTag("launchLoading"),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(20.dp, Alignment.CenterVertically),
    ) {
        Text(
            "Shreddish", color = Theme.palette.ink,
            style = MaterialTheme.typography.displaySmall.copy(fontFamily = app.shreddish.ui.theme.displayAt(40), fontSize = androidx.compose.ui.unit.TextUnit(40f, androidx.compose.ui.unit.TextUnitType.Sp)),
        )
        androidx.compose.material3.CircularProgressIndicator(color = Theme.palette.accent, strokeWidth = 3.dp, modifier = Modifier.size(28.dp))
    }
}

/** Onglet dont les données ne sont pas encore lues : loader, montré seulement au-delà de 150 ms (pas de clignotement). */
@Composable
private fun TabLoading() {
    var visible by remember { mutableStateOf(false) }
    androidx.compose.runtime.LaunchedEffect(Unit) { kotlinx.coroutines.delay(150); visible = true }
    if (visible) Box(Modifier.fillMaxSize().testTag("tabLoading"), contentAlignment = Alignment.Center) {
        androidx.compose.material3.CircularProgressIndicator(color = Theme.palette.accent, strokeWidth = 3.dp, modifier = Modifier.size(28.dp))
    }
}

/** Profil pas encore lu : rien n'est affiché (évite l'accueil furtif). */
private val Loading = ProfileEntity(id = -1, sexRaw = "", birthDateEpochDay = 0, heightCm = 0.0, weightKg = 0.0, goalRaw = "")

/** Carte de l'eau bue du journal (spec 034) : null tant que l'hydratation est désactivée. */
@Composable
private fun hydrationUi(model: AppModel, database: app.shreddish.data.ShreddishDatabase): app.shreddish.ui.journal.HydrationUi? {
    val settings by model.hydrationSettings.collectAsState()
    if (!settings.enabled) return null
    val entries by remember { database.water().observe() }.collectAsState(initial = emptyList())
    val other by model.otherWater.collectAsState()
    val goal by model.hydrationGoal.collectAsState()
    LaunchedEffect(settings) { model.refreshHydration() }
    val todayKey = LocalDate.now().let { it.year * 10_000 + it.monthValue * 100 + it.dayOfMonth }
    return remember(model, settings, entries, other, goal, todayKey) {
        app.shreddish.ui.journal.HydrationUi(
            settings, goal.takeIf { it > 0 } ?: app.shreddish.core.HydrationGoal.FLOOR_ML, app.shreddish.data.HydrationStore.totals(entries, other),
            entries.any { it.dayKey == todayKey }, add = model::addWaterAsync, undo = model::undoWater,
        )
    }
}
