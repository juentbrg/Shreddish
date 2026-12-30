package app.shreddish.ui

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.ui.theme.Theme
import kotlinx.coroutines.launch

/** Thème sombre : papier foncé. */
@Composable
fun isDarkPalette() = Theme.palette.paper.luminance() < 0.5f

/** Compteur des touchers sur l'onglet déjà affiché (`AppNavigation`) : son contenu remonte en haut, comme iOS. */
val LocalScrollToTop = androidx.compose.runtime.staticCompositionLocalOf<androidx.compose.runtime.State<Int>> { androidx.compose.runtime.mutableIntStateOf(0) }

/** Défilement d'un onglet : remonte en haut quand l'onglet affiché est touché de nouveau. */
@Composable
fun rememberTabScrollState(): androidx.compose.foundation.ScrollState {
    val state = rememberScrollState()
    val tick = LocalScrollToTop.current.value
    var seen by remember { androidx.compose.runtime.mutableIntStateOf(tick) }
    val isShown = app.shreddish.ui.market.LocalPageShown.current
    androidx.compose.runtime.LaunchedEffect(tick) { if (tick != seen) { seen = tick; if (isShown) state.animateScrollTo(0) } }
    return state
}

/** Hauteur d'une feuille (`presentationDetents` iOS) ; `FIT` : ajustée au contenu, plafonnée comme `LARGE`. */
enum class SheetDetent(val fraction: Float) { LARGE(0.94f), FIT(0.94f) }

/** Hauteur naturelle du contenu d'une feuille `FIT` (px), remontée par la colonne défilante de l'écran. */
val LocalSheetContentHeight = androidx.compose.runtime.staticCompositionLocalOf<((Int) -> Unit)?> { null }

/** Contenu affiché dans une feuille : titre en ligne, « Annuler » en capsule à la place du retour. */
val LocalInSheet = androidx.compose.runtime.staticCompositionLocalOf { false }

/**
 * Propriétés des dialogues en plein écran, à associer à `FullScreenDialogWindow`. `usePlatformDefaultWidth = true` :
 * à `false`, Compose mesure le dialogue sur `screenHeightDp`, sans les barres système avant Android 15, et la feuille
 * s'arrête au-dessus du bas de l'écran. À `true`, la taille est celle de la fenêtre.
 */
val FullScreenDialogProperties = androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = true, decorFitsSystemWindows = false)

/**
 * Fenêtre du dialogue courant en plein écran réel, barres système transparentes (sinon décalée sous la barre d'état et
 * coupée en bas par la barre de navigation à trois boutons). Icônes des barres accordées au thème.
 */
@Composable
fun FullScreenDialogWindow() {
    val view = androidx.compose.ui.platform.LocalView.current
    val dark = isDarkPalette()
    androidx.compose.runtime.SideEffect {
        (view.parent as? androidx.compose.ui.window.DialogWindowProvider)?.window?.let { window ->
            window.setLayout(android.view.ViewGroup.LayoutParams.MATCH_PARENT, android.view.ViewGroup.LayoutParams.MATCH_PARENT)
            window.setDimAmount(0f)
            androidx.core.view.WindowCompat.setDecorFitsSystemWindows(window, false)
            @Suppress("DEPRECATION")
            window.statusBarColor = android.graphics.Color.TRANSPARENT
            @Suppress("DEPRECATION")
            window.navigationBarColor = android.graphics.Color.TRANSPARENT
            window.attributes = window.attributes.apply {
                if (android.os.Build.VERSION.SDK_INT >= 28) layoutInDisplayCutoutMode = android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                // Fenêtre posée sur tout l'écran, barre d'état comprise : sinon centrée entre les barres système, elle
                // laisse une bande claire en haut que le voile ne couvre pas.
                if (android.os.Build.VERSION.SDK_INT >= 30) fitInsetsTypes = 0
                gravity = android.view.Gravity.TOP or android.view.Gravity.START
            }
            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS)
            // Sans ce drapeau, le système peint une bande noire derrière la barre d'état d'une fenêtre plein écran.
            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS)
            androidx.core.view.WindowCompat.getInsetsController(window, view).apply {
                isAppearanceLightStatusBars = !dark
                isAppearanceLightNavigationBars = !dark
            }
        }
    }
}

/**
 * Feuille (`.sheet` iOS, spec 035) : voile, carte papier aux grands coins qui monte du bas, poignée ; glisser vers le bas ferme, depuis
 * la poignée, l'en-tête ou un contenu déjà en haut. `dismiss` : après l'animation de sortie, une seule fois.
 */
@Composable
fun SheetContainer(detent: SheetDetent = SheetDetent.LARGE, dismiss: () -> Unit, content: @Composable () -> Unit) {
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val reduce = reduceMotion()
    val done by androidx.compose.runtime.rememberUpdatedState(dismiss)
    FullScreenDialogWindow()
    // Feuille ajustée : hauteur du contenu mesurée (`SheetPage`), plus poignée et barre de navigation.
    var contentPx by remember { androidx.compose.runtime.mutableIntStateOf(0) }
    val navigation = navigationInset()
    // Clavier ouvert : la feuille ajustée grandit d'autant, la saisie et ses résultats restent visibles.
    val keyboard = WindowInsets.ime.getBottom(LocalDensity.current)
    BoxWithConstraints(Modifier.fillMaxSize().androidx_semantics()) {
        val density = LocalDensity.current
        val full = with(density) { maxHeight.toPx() }
        val chrome = with(density) { (SheetHandle + navigation).toPx() }
        val keyboardExtra = (keyboard - with(density) { navigation.toPx() }).coerceAtLeast(0f)
        val height = if (detent == SheetDetent.LARGE) full * detent.fraction
            else if (contentPx > 0) minOf(contentPx + chrome + keyboardExtra, full * SheetDetent.LARGE.fraction) else full * 0.5f
        val offset = remember { androidx.compose.animation.core.Animatable(full) }
        val shown = 1f - (offset.value / full).coerceIn(0f, 1f)
        var closing by remember { androidx.compose.runtime.mutableStateOf(false) }
        // Saisie en cours : la feuille ne se ferme plus d'un geste, seulement par ses boutons ou « Retour ».
        var guarded by remember { androidx.compose.runtime.mutableStateOf(false) }
        var handleFill by remember { androidx.compose.runtime.mutableStateOf<Color?>(null) }
        androidx.compose.runtime.LaunchedEffect(Unit) {
            if (reduce) offset.snapTo(0f) else offset.animateTo(0f, spring(dampingRatio = 0.86f, stiffness = 260f))
        }
        fun close() {
            if (closing) return
            closing = true
            scope.launch {
                if (!reduce) offset.animateTo(full, androidx.compose.animation.core.tween(240))
                done()
            }
        }
        fun drag(dy: Float) { if (!closing) scope.launch { offset.snapTo((offset.value + dy).coerceAtLeast(0f)) } }
        fun settle(velocity: Float) {
            if (closing) return
            if (!guarded && (offset.value > height * 0.3f || velocity > 1500f)) close() else scope.launch { offset.animateTo(0f, spring(dampingRatio = 0.8f)) }
        }
        // Contenu déjà en haut, tiré vers le bas : la feuille suit le doigt.
        val pull = remember(height) {
            object : NestedScrollConnection {
                override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                    if (available.y >= 0 || offset.value <= 0f) return Offset.Zero
                    val used = maxOf(available.y, -offset.value)
                    drag(used)
                    return Offset(0f, used)
                }

                override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                    if (available.y <= 0 || source != NestedScrollSource.UserInput) return Offset.Zero
                    drag(available.y)
                    return Offset(0f, available.y)
                }

                override suspend fun onPreFling(available: androidx.compose.ui.unit.Velocity): androidx.compose.ui.unit.Velocity {
                    if (offset.value <= 0f) return androidx.compose.ui.unit.Velocity.Zero
                    settle(available.y)
                    return available
                }
            }
        }
        androidx.activity.compose.BackHandler { close() }
        // Voile : touché, ferme la feuille.
        Box(
            Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.34f * shown))
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) { if (!guarded) close() },
        )
        val sheetHeight by animateDpAsState(with(density) { height.toDp() }, if (reduce) androidx.compose.animation.core.snap() else spring(dampingRatio = 0.9f, stiffness = 500f), label = "detent")
        val shape = RoundedCornerShape(topStart = 36.dp, topEnd = 36.dp)
        val handle = Modifier.androidxDrag(onDrag = ::drag, onEnd = ::settle)
        Column(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth().widthIn(max = 640.dp).height(sheetHeight)
                .graphicsLayer { translationY = offset.value }.background(Theme.palette.paper, shape).clip(shape).nestedScroll(pull)
                .clickable(interactionSource = remember { MutableInteractionSource() }, indication = null) {},
        ) {
            Box(Modifier.fillMaxWidth().background(handleFill ?: Color.Transparent).height(SheetHandle).then(handle), contentAlignment = Alignment.TopCenter) {
                Box(Modifier.padding(top = 8.dp).size(38.dp, 5.dp).background(Theme.palette.muted.copy(alpha = 0.35f), CircleShape))
            }
            androidx.compose.runtime.CompositionLocalProvider(
                // Barre d'onglets sous la fenêtre de la feuille : pas de marge pour elle ici.
                LocalInSheet provides true, LocalSheetClose provides { close() }, LocalSheetStyle provides remember { SheetStyle({ handleFill = it }, { guarded = it }) }, LocalBottomInset provides 0.dp, LocalSheetDrag provides handle,
                LocalSheetContentHeight provides if (detent != SheetDetent.LARGE) ({ contentPx = it }) else null,
            ) {
                // La feuille commence sous la barre d'état.
                Box(Modifier.weight(1f).fillMaxWidth().consumeWindowInsets(WindowInsets.statusBars).padding(bottom = navigation).imePadding()) { content() }
            }
        }
    }
}

/** Réglages d'une feuille par son contenu : couleur sous la poignée, fermeture d'un geste refusée. */
class SheetStyle(val fill: (Color?) -> Unit, val guard: (Boolean) -> Unit)

val LocalSheetStyle = androidx.compose.runtime.staticCompositionLocalOf<SheetStyle?> { null }

/** Hauteur de la poignée d'une feuille. */
private val SheetHandle = 20.dp

/** Glisser l'en-tête d'une feuille la déplace comme sa poignée. */
val LocalSheetDrag = androidx.compose.runtime.staticCompositionLocalOf<Modifier> { Modifier }

/** Fermeture animée de la feuille en cours (bouton « Annuler »). */
val LocalSheetClose = androidx.compose.runtime.staticCompositionLocalOf<(() -> Unit)?> { null }

/** Glisser vertical : déplacement en pixels, puis vitesse de lâcher (px/s). */
private fun Modifier.androidxDrag(onDrag: (Float) -> Unit, onEnd: (Float) -> Unit): Modifier = this.then(Modifier.composed {
    val state = androidx.compose.foundation.gestures.rememberDraggableState { onDrag(it) }
    Modifier.draggable(state, androidx.compose.foundation.gestures.Orientation.Vertical, onDragStopped = { onEnd(it) })
})

/** Marge du bas sous laquelle passe la barre d'onglets flottante (0 hors des onglets). */
val LocalBottomInset = androidx.compose.runtime.staticCompositionLocalOf { 0.dp }

/** Portée des transitions partagées (zoom carte → fiche, `navigationTransition(.zoom)` iOS). */
@OptIn(androidx.compose.animation.ExperimentalSharedTransitionApi::class)
val LocalSharedScope = androidx.compose.runtime.staticCompositionLocalOf<androidx.compose.animation.SharedTransitionScope?> { null }

/** Portée animée de l'écran de navigation courant. */
val LocalNavScope = androidx.compose.runtime.staticCompositionLocalOf<androidx.compose.animation.AnimatedVisibilityScope?> { null }

/** Source ou cible d'un zoom : même `key` sur la carte et sur l'écran ouvert. */
@OptIn(androidx.compose.animation.ExperimentalSharedTransitionApi::class)
fun Modifier.zoom(key: String, corner: Dp = 20.dp): Modifier = this.then(Modifier.composed {
    val shared = LocalSharedScope.current
    val nav = LocalNavScope.current
    if (shared == null || nav == null || reduceMotion()) Modifier
    else with(shared) {
        Modifier.sharedBounds(
            rememberSharedContentState(key), nav,
            clipInOverlayDuringTransition = OverlayClip(RoundedCornerShape(corner)),
        )
    }
})

@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
private fun Modifier.androidx_semantics() = this.then(Modifier.semantics { testTagsAsResourceId = true })

/** Hauteur de la barre de navigation lue sur la fenêtre de l'activité (la fenêtre d'une feuille n'en reçoit pas). */
@Composable
private fun navigationInset(): Dp {
    val context = androidx.compose.ui.platform.LocalContext.current
    val density = LocalDensity.current
    val activity = context.findActivity()
    val insets = activity?.window?.decorView?.let { androidx.core.view.ViewCompat.getRootWindowInsets(it) }
    val bottom = insets?.getInsets(androidx.core.view.WindowInsetsCompat.Type.navigationBars())?.bottom ?: 0
    return with(density) { bottom.toDp() }
}

/**
 * Activité hôte : dans une feuille (`dialog()`) ou un `Dialog`, `LocalContext` est un `ContextWrapper` de la fenêtre,
 * pas l'activité ; les enveloppes sont remontées jusqu'à elle.
 */
fun android.content.Context.findActivity(): android.app.Activity? =
    generateSequence(this) { (it as? android.content.ContextWrapper)?.baseContext }.firstOrNull { it is android.app.Activity } as? android.app.Activity
