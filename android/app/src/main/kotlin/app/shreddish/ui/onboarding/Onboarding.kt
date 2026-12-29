package app.shreddish.ui.onboarding

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import app.shreddish.R
import app.shreddish.core.NutritionCalculator
import app.shreddish.core.PriceLevel
import app.shreddish.core.Sex
import app.shreddish.core.ShoppingHabits
import app.shreddish.core.TrainingLoad
import app.shreddish.core.Variety
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.ProfileEntity
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.Labels
import app.shreddish.ui.LocalBottomInset
import app.shreddish.ui.RollingText
import app.shreddish.ui.Text
import app.shreddish.ui.market.*
import app.shreddish.ui.profile.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.settings.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import java.time.DayOfWeek
import java.time.LocalDate
import java.util.Locale
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/** Étapes du premier lancement, dans l'ordre. */
private enum class Step { WELCOME, GOAL, BODY, ACTIVITY, SPORT, SHOPPING, CONSENT, TARGET }

/**
 * Premier lancement (spec 035, `OnboardingView`) : accueil et avertissements (FR-005), une question par écran (US1), courses (spec 027,
 * FR-2721), accord pour l'envoi à OpenAI (spec 017) si pas encore donné, puis la cible : la première génération n'est pas interrompue.
 * `shopping` : réglages des courses ; `onSave` : profil saisi, accord ou refus ; `profile` : profil enregistré, pour la cible.
 */
@Composable
fun OnboardingScreen(
    today: LocalDate, shopping: @Composable ColumnScope.() -> Unit, consentNeeded: Boolean, grantConsent: () -> Unit, profile: ProfileEntity?,
    onSave: (ProfileDraft) -> Unit, compose: () -> Unit, tracking: () -> Unit,
) {
    var step by rememberSaveable { mutableStateOf(Step.WELCOME) }
    // Accord déjà donné : étape sautée, et compte des étapes fixé au départ.
    val asksConsent = rememberSaveable { consentNeeded }
    // Saisie gardée au niveau de l'écran : « Retour » et la rotation ne la perdent pas.
    var draft by rememberSaveable(stateSaver = draftSaver) { mutableStateOf(ProfileDraft(birthEpochDay = today.minusYears(30).toEpochDay())) }
    val steps = remember(asksConsent) { Step.entries.filter { it != Step.WELCOME && it != Step.TARGET && (asksConsent || it != Step.CONSENT) } }
    val view = rememberHapticView()
    val focus = LocalFocusManager.current
    fun go(next: Step) { focus.clearFocus(); Haptics.tick(view); step = next }
    fun finish() {
        if (draft.input(today) == null) return
        onSave(draft)
        go(Step.TARGET)
    }
    val back = { val index = steps.indexOf(step); go(if (index <= 0) Step.WELCOME else steps[index - 1]) }
    val next = { val index = steps.indexOf(step); if (index + 1 < steps.size) go(steps[index + 1]) else finish() }
    BackHandler(step in steps) { back() }
    val reduce = reduceMotion()
    // Marge du bas des actions : barre de navigation du téléphone.
    CompositionLocalProvider(LocalBottomInset provides WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()) { AnimatedContent(
        step, Modifier.fillMaxSize().background(Theme.palette.paper), label = "step",
        transitionSpec = {
            val way = if (targetState > initialState) 1 else -1
            if (reduce) fadeIn(tween(150)) togetherWith fadeOut(tween(150))
            else (slideInHorizontally(spring(0.9f, 300f)) { it * way } + fadeIn()) togetherWith (slideOutHorizontally(spring(0.9f, 300f)) { -it * way } + fadeOut())
        },
    ) { shown ->
        val page = @Composable { title: String, subtitle: String?, tint: Tint, content: @Composable ColumnScope.() -> Unit ->
            StepPage(title, subtitle, tint, steps.indexOf(shown) + 1, steps.size, back, {
                MarketButton(stringResource(R.string.continuer), Modifier.testTag(if (shown == Step.SHOPPING) "computeTargets" else "profileNext"), enabled = shown != Step.BODY || draft.isValid(today), onClick = next)
                if (shown == Step.SHOPPING) NoteText(stringResource(R.string.modifiable_a_tout_moment_dans_preferences_repas), Modifier.fillMaxWidth(), align = TextAlign.Center)
            }, content)
        }
        when (shown) {
            Step.WELCOME -> Welcome { go(Step.GOAL) }
            Step.GOAL -> page(stringResource(R.string.tu_vises_quoi), stringResource(R.string.modifiable_a_tout_moment), Theme.palette.action) { GoalPicker(draft.goal) { draft = draft.copy(goal = it) } }
            Step.BODY -> page(stringResource(R.string.parle_moi_de_toi), stringResource(R.string.android_stays_on_phone), Theme.palette.fat) { BodyStep(draft, today) { draft = it } }
            Step.ACTIVITY -> page(stringResource(R.string.tu_bouges_beaucoup), stringResource(R.string.hors_sport_au_quotidien), Theme.palette.carbs) {
                DailyActivityPicker(draft.dailyActivity) { draft = draft.copy(dailyActivity = it) }
                NoteText(stringResource(R.string.android_step_hint), Modifier.padding(horizontal = 4.dp))
            }
            Step.SPORT -> page(stringResource(R.string.et_le_sport), null, Theme.palette.plum) {
                WeekBars(draft.training)
                TrainingCard(draft.training, Format.parse(draft.weight)) { draft = draft.copy(training = it) }
            }
            Step.SHOPPING -> page(stringResource(R.string.tes_courses_combien), stringResource(R.string.par_semaine_et_par_portion_18dc), Theme.palette.budget, shopping)
            // Accord ou refus : le profil est enregistré dans les deux cas ; sans accord, la feuille revient à la génération.
            Step.CONSENT -> StepPage(stringResource(R.string.tes_donnees_et_l_ia), stringResource(R.string.l_ia_compose_tes_repas_voici_ce), Theme.palette.leaf, steps.size, steps.size, back, {
                AIConsentButtons({ grantConsent(); finish() }, ::finish)
            }) { AIConsentDetails() }
            Step.TARGET -> TargetReveal(profile, today, compose, tracking)
        }
    } }
}

/** Une question : retour, avancement, titre sur fond de couleur, réponse, action en bas. */
@Composable
private fun StepPage(
    title: String, subtitle: String?, tint: Tint, index: Int, count: Int, back: () -> Unit, footer: @Composable ColumnScope.() -> Unit, content: @Composable ColumnScope.() -> Unit,
) = Box(Modifier.fillMaxSize().background(Theme.palette.paper)) {
    var pinned by remember { mutableIntStateOf(0) }
    Column(Modifier.fillMaxSize().imePadding().verticalScroll(rememberScrollState())) {
        Box(Modifier.fillMaxWidth().background(tint.soft)) {
            Column(Modifier.statusBarsPadding().marketColumn(520.dp).padding(top = 8.dp, bottom = 16.dp), Arrangement.spacedBy(7.dp)) {
                Row(Modifier.padding(bottom = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    RoundButton(stringResource(R.string.android_back), "left", Modifier.testTag("onboardingBack"), onClick = back)
                    Row(Modifier.weight(1f).clearAndSetSemantics {}, Arrangement.spacedBy(5.dp)) {
                        for (step in 1..count) Box(Modifier.weight(1f).height(7.dp).background(tint.ink.copy(alpha = if (step <= index) 1f else 0.25f), CircleShape))
                    }
                    Text("$index/$count", style = Type.note(FontWeight.Bold), color = tint.ink)
                }
                CapFont(1.5f) { Text(title, Modifier.semantics { heading() }, style = Type.display(34), color = Theme.palette.ink) }
                subtitle?.let { Text(it, style = Type.sub(), color = tint.ink) }
            }
        }
        FieldEdge(tint)
        Column(Modifier.marketColumn(520.dp).padding(top = 16.dp, bottom = 24.dp + with(LocalDensity.current) { pinned.toDp() }), Arrangement.spacedBy(14.dp), content = content)
    }
    PinnedAction(Modifier.align(Alignment.BottomCenter).onSizeChanged { pinned = it.height }, 480.dp, footer)
}

// MARK: Accueil

/** Promesse de l'app et avertissements à accepter (FR-005). */
@Composable
private fun Welcome(accept: () -> Unit) = Box(Modifier.fillMaxSize().background(Theme.palette.paper)) {
    val p = Theme.palette
    var pinned by remember { mutableIntStateOf(0) }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Box(Modifier.fillMaxWidth().background(p.action.soft).statusBarsPadding().padding(vertical = 26.dp), contentAlignment = Alignment.Center) { WelcomePlate() }
        FieldEdge(p.action)
        Column(Modifier.marketColumn(520.dp).padding(top = 14.dp, bottom = 14.dp + with(LocalDensity.current) { pinned.toDp() }), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            CapFont(1.5f) { Text(stringResource(R.string.bienvenue_sur_shreddish), Modifier.semantics { heading() }, style = Type.display(36), color = p.ink, textAlign = TextAlign.Center) }
            Text(stringResource(R.string.repas_simples_pas_chers_et_rapides_cales), style = Type.body(), color = p.muted, textAlign = TextAlign.Center)
            MarketCard(Modifier.padding(top = 10.dp), spacing = 14.dp) {
                Notice(stringResource(R.string.estimations_pas_un_avis_medical)) { Ico("info", 22.dp, tint = p.ink) }
                Notice(stringResource(R.string.cibles_valeurs_et_prix_des_estimations)) { FoodImage("balance", 26.dp) }
                Notice(stringResource(R.string.pathologie_grossesse_doute_vois_un_professionnel_de)) { Ico("heart", 22.dp, tint = p.ink) }
            }
        }
    }
    PinnedAction(Modifier.align(Alignment.BottomCenter).onSizeChanged { pinned = it.height }, 480.dp) {
        MarketButton(stringResource(R.string.j_ai_compris_continuer), Modifier.testTag("acceptDisclaimer"), onClick = accept)
    }
}

@Composable
private fun Notice(text: String, glyph: @Composable () -> Unit) = Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
    Box(Modifier.width(26.dp), contentAlignment = Alignment.Center) { glyph() }
    Text(text, Modifier.weight(1f), style = Type.sub(), color = Theme.palette.ink)
}

private class Piece(val art: String, val size: Int, val x: Int, val y: Int)

private val served = listOf(Piece("poulet", 82, -44, -34), Piece("riz", 88, 44, -30), Piece("brocoli", 84, 4, 44))
private val around = listOf(Piece("tomate", 52, -150, -100), Piece("avocat", 52, 150, -92), Piece("banane", 54, -146, 104), Piece("oeuf", 52, 148, 96))

/** Assiette servie aliment par aliment, d'autres autour. */
@Composable
private fun WelcomePlate() {
    val view = rememberHapticView()
    val reduce = reduceMotion()
    // Déjà servie après une rotation.
    var count by rememberSaveable { mutableIntStateOf(if (reduce) 7 else 0) }
    LaunchedEffect(Unit) { while (count < 7) { delay(if (count < 3) 220 else 90); count++; if (count <= 3) Haptics.tick(view) } }
    Box(Modifier.fillMaxWidth().height(268.dp).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
        Box(Modifier.size(256.dp).floatingBackground(128.dp))
        Box(Modifier.size(202.dp).border(3.dp, Theme.palette.line, CircleShape))
        served.forEachIndexed { index, piece ->
            val drop by animateFloatAsState(if (count > index) 1f else 0f, spring(0.6f, 200f), label = "piece")
            FoodImage(piece.art, piece.size.dp, Modifier.offset(piece.x.dp, piece.y.dp).graphicsLayer { translationY = (drop - 1) * 240.dp.toPx(); alpha = drop.coerceIn(0f, 1f) })
        }
        around.forEachIndexed { index, piece ->
            val grow by animateFloatAsState(if (count > index + 3) 1f else 0f, spring(0.6f, 200f), label = "piece")
            FoodImage(piece.art, piece.size.dp, Modifier.offset(piece.x.dp, piece.y.dp).bob().scale(grow))
        }
    }
}

// MARK: Toi

/** Âge, taille, poids : trois règles à glisser, valeurs aussi tapées au clavier. */
@Composable
private fun ColumnScope.BodyStep(draft: ProfileDraft, today: LocalDate, change: (ProfileDraft) -> Unit) {
    val p = Theme.palette
    // Taille et poids laissés tels quels : suivent le genre choisi.
    var untouched by rememberSaveable { mutableStateOf(draft.height.isEmpty() && draft.weight.isEmpty()) }
    var picksDate by rememberSaveable { mutableStateOf(false) }
    fun prefilled(target: ProfileDraft) = target.copy(height = if (target.sex == Sex.MALE) "180" else "165", weight = if (target.sex == Sex.MALE) "80" else "65")
    LaunchedEffect(Unit) { if (untouched) change(prefilled(draft)) }
    SexBar(draft.sex) { sex -> draft.copy(sex = sex).let { change(if (untouched) prefilled(it) else it) } }
    RulerCard(stringResource(R.string.age), stringResource(R.string.ans), draft.age(today).toDouble(), 18.0..90.0, 1.0, p.carbs, "ageRuler", null) { change(draft.copy(birthEpochDay = today.minusYears(it.toLong()).toEpochDay())) }
    RulerCard(stringResource(R.string.taille), "cm", Format.parse(draft.height) ?: 180.0, NutritionCalculator.HEIGHT, 1.0, p.leaf, "height", draft.height, { untouched = false; change(draft.copy(height = it)) }) {
        untouched = false; change(draft.copy(height = Format.input(it)))
    }
    RulerCard(stringResource(R.string.poids), "kg", Format.parse(draft.weight) ?: 80.0, NutritionCalculator.WEIGHT, 0.5, p.action, "weight", draft.weight, { untouched = false; change(draft.copy(weight = it)) }) {
        untouched = false; change(draft.copy(weight = Format.input(it)))
    }
    if (picksDate) RowCard { ControlRow(stringResource(R.string.date_de_naissance)) { DatePill(stringResource(R.string.date_de_naissance), draft.birthDate, today, Modifier.testTag("birthDate")) { change(draft.copy(birthEpochDay = it.toEpochDay())) } } }
    else TextAction(stringResource(R.string.saisir_ma_date_de_naissance), Modifier.align(Alignment.CenterHorizontally).testTag("pickBirthDate"), color = p.muted) { picksDate = true }
    ProfileErrors(draft, today)
}

/** Valeur en grand et sa règle. `text` : texte à taper ; null : réglage par la règle seule. */
@Composable
private fun RulerCard(
    title: String, unit: String, value: Double, range: ClosedFloatingPointRange<Double>, tick: Double, tint: Tint, tag: String, text: String?, onText: (String) -> Unit = {}, onChange: (Double) -> Unit,
) = CapFont(1.35f) {
    val p = Theme.palette
    val focus = LocalFocusManager.current
    val style = Type.display(32).copy(color = p.ink, textAlign = TextAlign.End)
    val shown = Format.number(value)
    Column(Modifier.fillMaxWidth().cardBackground().clip(RoundedCornerShape(26.dp)), Arrangement.spacedBy(4.dp)) {
        Row(Modifier.padding(start = 18.dp, end = 18.dp, top = 10.dp), Arrangement.spacedBy(5.dp)) {
            Text(title, Modifier.weight(1f).alignByBaseline(), style = Type.body(FontWeight.SemiBold), color = p.ink)
            if (text == null) RollingText(shown, style, Modifier.alignByBaseline())
            else NumberField(text, onText, shown, Modifier.alignByBaseline().width(numberWidth(text.ifEmpty { shown }, style)).testTag(tag), style, title)
            Text(unit, Modifier.alignByBaseline(), style = Type.sub(), color = p.muted)
        }
        MarketRuler(value, range, tick, title, "$shown $unit", if (text == null) Modifier.testTag(tag) else Modifier, tint, 68.dp, onDrag = { focus.clearFocus() }, onChange = onChange)
    }
}

// MARK: Sport

/** Séances de la semaine, réparties du lundi au dimanche. */
@Composable
private fun WeekBars(training: TrainingLoad) {
    val p = Theme.palette
    val order = listOf(0, 2, 4, 1, 5, 3, 6)
    MarketCard(Modifier.clearAndSetSemantics {}) {
        Row(Modifier.fillMaxWidth().height(142.dp), Arrangement.spacedBy(8.dp), Alignment.Bottom) {
            for (day in 0..6) {
                val rank = order.indexOf(day)
                val sessions = (if (rank < training.sessionsPerWeek) 1 else 0) + (if (rank + 7 < training.sessionsPerWeek) 1 else 0)
                val height by animateDpAsState(if (sessions > 0) (44 + training.minutesPerSession / 240f * 80 + (sessions - 1) * 16).dp else 42.dp, spring(0.6f, 260f), label = "bar")
                val fill by animateColorAsState(if (sessions > 0) p.accent else p.well, label = "bar")
                Box(Modifier.weight(1f).height(height.coerceAtLeast(0.dp)).background(fill, RoundedCornerShape(21.dp)).padding(bottom = 10.dp), contentAlignment = Alignment.BottomCenter) {
                    CapFont(1.2f) { Text(DayOfWeek.of(day + 1).getDisplayName(java.time.format.TextStyle.NARROW_STANDALONE, Locale.getDefault()), style = Type.sub(FontWeight.Bold), color = if (sessions > 0) p.onAccent else p.muted, maxLines = 1) }
                }
            }
        }
    }
}

// MARK: Courses

/** Budget : cagette qui se remplit, magasin, façon de manger. */
@Composable
fun ColumnScope.ShoppingStep(
    preferences: PreferencesEntity, save: (PreferencesEntity) -> Unit, level: PriceLevel, habits: ShoppingHabits, setHabits: (ShoppingHabits) -> Unit, variety: Variety?, setVariety: (Variety?) -> Unit,
) {
    val (range, set) = rememberBudget(preferences, save, level)
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
        Crate((preferences.weeklyBudget - range.start) / (range.endInclusive - range.start).coerceAtLeast(1.0))
        BudgetField(preferences.weeklyBudget, level, range, 44) { save(preferences.copy(weeklyBudget = it)) }
        NoteText(stringResource(R.string.environ_par_repas, Format.money(preferences.weeklyBudget / (preferences.mealsPerDay.coerceAtLeast(1) * 7))), align = TextAlign.Center)
    }
    MarketSlider(preferences.weeklyBudget, range, 1.0, stringResource(R.string.budget_7aeb), { Format.money(it) }, Modifier.testTag("budgetSlider"), onChange = set)
    SegmentBar(listOf(
        Segment(ShoppingHabits.Store.SUPERMARKET, stringResource(R.string.hyper_supermarche), "store-supermarket"), Segment(ShoppingHabits.Store.CONVENIENCE, stringResource(R.string.centre_ville), "store-convenience"),
    ), habits.store) { setHabits(habits.copy(store = it)) }
    Column(Modifier.padding(top = 4.dp), Arrangement.spacedBy(8.dp)) {
        Text(stringResource(R.string.variete_des_plats), Modifier.padding(start = 6.dp), style = Type.note(FontWeight.SemiBold), color = Theme.palette.muted)
        VarietyCard(variety, null, setVariety, compact = true)
    }
}

private val crateFoods = listOf("patate", "pates", "oeufs", "brocoli", "carotte", "tomate", "poulet", "banane", "fromage", "saumon", "avocat", "fraise")

/** Cagette de marché : plus le budget monte, plus elle déborde. */
@Composable
private fun Crate(share: Double) {
    val view = rememberHapticView()
    val count = 4 + (share.coerceIn(0.0, 1.0) * 8).roundToInt()
    var last by remember { mutableIntStateOf(count) }
    LaunchedEffect(count) { if (count != last) { last = count; Haptics.tick(view) } }
    Box(Modifier.fillMaxWidth().height(186.dp).clearAndSetSemantics {}, contentAlignment = Alignment.BottomCenter) {
        // Rangs du fond d'abord.
        for (index in crateFoods.indices.reversed()) {
            val row = index / 4
            val drop by animateFloatAsState(if (index < count) 1f else 0f, if (reduceMotion()) snap() else spring(0.6f, 240f), label = "food")
            if (drop > 0.01f) FoodImage(crateFoods[index], 56.dp, Modifier.offset((index % 4 * 52 - 78 + (if (row % 2 == 0) 0 else 22)).dp, (-58 - row * 34).dp).graphicsLayer { translationY = (drop - 1) * 90.dp.toPx(); alpha = drop.coerceIn(0f, 1f) })
        }
        Canvas(Modifier.size(232.dp, 80.dp)) {
            val inset = 11.dp.toPx()
            val low = CornerRadius(20.dp.toPx())
            drawPath(Path().apply { addRoundRect(RoundRect(Rect(inset, 0f, size.width - inset, size.height), CornerRadius.Zero, CornerRadius.Zero, low, low)) }, Color(0xFFD9A45B))
            for (row in 0..2) {
                val width = (178 - row * 8).dp.toPx()
                drawRoundRect(Color(0xFFB27A38), Offset((size.width - width) / 2, (24 + row * 21).dp.toPx() - 3.dp.toPx()), Size(width, 7.dp.toPx()), CornerRadius(3.5.dp.toPx()))
            }
            drawRoundRect(Color(0xFFC48B45), size = Size(size.width, 16.dp.toPx()), cornerRadius = CornerRadius(5.dp.toPx()))
        }
    }
}

// MARK: Cible

/** La cible, en anneau de macros, avant de composer la première semaine. */
@Composable
private fun TargetReveal(profile: ProfileEntity?, today: LocalDate, compose: () -> Unit, tracking: () -> Unit) = Box(Modifier.fillMaxSize().background(Theme.palette.paper)) {
    val p = Theme.palette
    val view = rememberHapticView()
    val reduce = reduceMotion()
    val targets = profile?.targets(today)
    // Déjà montrée après une rotation.
    var revealed by rememberSaveable { mutableStateOf(false) }
    val progress = remember { Animatable(if (revealed || reduce) 1f else 0f) }
    LaunchedEffect(targets != null) {
        if (targets == null || revealed) return@LaunchedEffect
        if (!reduce) { delay(350); progress.animateTo(1f, spring(0.85f, 24f, 0.001f)) }
        revealed = true
        Haptics.confirm(view)
    }
    var pinned by remember { mutableIntStateOf(0) }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Column(Modifier.zIndex(1f).fillMaxWidth().background(p.leaf.soft).statusBarsPadding().padding(start = 20.dp, end = 20.dp, top = 34.dp, bottom = 22.dp), Arrangement.spacedBy(22.dp), Alignment.CenterHorizontally) {
            CapFont(1.5f) { Text(stringResource(R.string.ta_cible_est_prete), Modifier.semantics { heading() }, style = Type.display(34), color = p.ink, textAlign = TextAlign.Center) }
            Box(Modifier.size(286.dp).floatingBackground(143.dp), contentAlignment = Alignment.Center) {
                if (targets != null) {
                    val parts = listOf(targets.proteinG * 4.0, targets.carbsG * 4.0, targets.fatG * 9.0)
                    val sum = parts.sum().coerceAtLeast(1.0)
                    Canvas(Modifier.size(240.dp)) {
                        val line = 26.dp.toPx()
                        var start = 0.0
                        listOf(p.protein.bar, p.carbs.bar, p.fat.bar).forEachIndexed { index, color ->
                            val share = parts[index] / sum
                            val from = (start + 0.006) * progress.value; val to = (start + share - 0.006) * progress.value
                            if (to > from) drawArc(color, (from * 360 - 90).toFloat(), ((to - from) * 360).toFloat(), false, Offset(line / 2, line / 2), Size(size.width - line, size.height - line), style = Stroke(line))
                            start += share
                        }
                    }
                    CapFont(1.15f) {
                        Column(Modifier.width(176.dp).semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally) {
                            FitText(Format.number(targets.targetKcal * progress.value.toDouble().coerceAtMost(1.0), 0), Type.display(54), Modifier.testTag("targetKcal"), p.ink, minScale = 0.6f, textAlign = TextAlign.Center)
                            Text(stringResource(R.string.kcal_par_jour), style = Type.sub(), color = p.muted)
                        }
                    }
                }
            }
        }
        FieldEdge(p.leaf)
        if (profile != null && targets != null) Column(Modifier.marketColumn(520.dp).padding(top = 22.dp, bottom = 22.dp + with(LocalDensity.current) { pinned.toDp() }), Arrangement.spacedBy(18.dp), Alignment.CenterHorizontally) {
            EvenRow(spacing = 10.dp, stackFrom = 1.4f) {
                Macro(stringResource(R.string.proteines_3171), targets.proteinG, p.protein)
                Macro(stringResource(R.string.glucides_5e60), targets.carbsG, p.carbs)
                Macro(stringResource(R.string.lipides_ad09), targets.fatG, p.fat)
            }
            Text(Labels.goal(profile.goal) + ". " + stringResource(R.string.l_app_l_ajuste_avec_tes_pesees), style = Type.sub(), color = p.muted, textAlign = TextAlign.Center)
        }
    }
    PinnedAction(Modifier.align(Alignment.BottomCenter).onSizeChanged { pinned = it.height }, 480.dp) {
        MarketButton(stringResource(R.string.composer_ma_premiere_semaine), Modifier.testTag("composeFirstWeek"), onClick = compose)
        MarketButton(stringResource(R.string.voir_mon_suivi), Modifier.testTag("seeTracking"), kind = ButtonKind.Calm, onClick = tracking)
    }
}

@Composable
private fun Macro(title: String, grams: Int, tint: Tint) = Column(Modifier.fillMaxWidth().background(tint.soft, RoundedCornerShape(20.dp)).padding(14.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(6.dp)) {
    FitText(title, Type.note(FontWeight.SemiBold), color = tint.ink, minScale = 0.6f)
    Text(Format.grams(grams.toDouble()), style = Type.display(23), color = Theme.palette.ink, maxLines = 1)
    MarketBar(1.0, fill = tint.bar)
}
