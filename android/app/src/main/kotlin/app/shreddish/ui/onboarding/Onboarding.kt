package app.shreddish.ui.onboarding

import androidx.compose.runtime.remember
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.clickable
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenu
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.automirrored.outlined.KeyboardArrowRight
import app.shreddish.ui.cascadeIn
import app.shreddish.core.MealType
import androidx.compose.foundation.background
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.drawBehind
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.outlined.Calculate
import androidx.compose.material.icons.outlined.ErrorOutline
import androidx.compose.material.icons.outlined.HealthAndSafety
import androidx.compose.material.icons.outlined.MedicalServices
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.DailyActivity
import app.shreddish.core.Goal
import app.shreddish.core.NutritionCalculator
import app.shreddish.core.ProfileInput
import app.shreddish.core.ProfileValidationError
import app.shreddish.core.Sex
import app.shreddish.core.TrainingIntensity
import app.shreddish.core.TrainingLoad
import app.shreddish.ui.Card
import app.shreddish.ui.Format
import app.shreddish.ui.PillButton
import app.shreddish.ui.SectionHeader
import app.shreddish.ui.theme.Theme
import java.time.LocalDate

/**
 * Premier lancement : avertissement, profil (US1, FR-005), puis courses : budget, magasin et façon de manger (spec 027,
 * FR-2721), puis accord pour l'envoi à OpenAI (spec 017) si pas encore donné, comme l'app iOS : la première génération
 * n'est pas interrompue. `shopping` : réglages des courses ; `onSave` : profil saisi, à la fin (accord ou refus).
 */
@Composable
fun OnboardingScreen(
    today: LocalDate, shopping: @Composable ColumnScope.() -> Unit, consentNeeded: Boolean, grantConsent: () -> Unit,
    onSave: (ProfileDraft) -> Unit,
) {
    var accepted by rememberSaveable { mutableStateOf(false) }
    // Saisie gardée au niveau de l'écran (comme iOS) : « Retour » depuis les courses et la rotation ne la perdent pas.
    val draft = rememberSaveable(stateSaver = draftSaver) { mutableStateOf(ProfileDraft(birthEpochDay = today.minusYears(30).toEpochDay())) }
    var profileDone by rememberSaveable { mutableStateOf(false) }
    var asksConsent by rememberSaveable { mutableStateOf(false) }
    when {
        !accepted -> Disclaimer { accepted = true }
        !profileDone -> ProfileStep(draft, today, back = { accepted = false }) { profileDone = true }
        asksConsent -> {
            androidx.activity.compose.BackHandler { asksConsent = false }
            app.shreddish.ui.week.AIConsentScreen(
                accept = { grantConsent(); onSave(draft.value) },
                later = { onSave(draft.value) },
                back = { asksConsent = false },
            )
        }
        else -> ShoppingStep(shopping, consentNeeded, back = { profileDone = false }) {
            if (consentNeeded) asksConsent = true else onSave(draft.value)
        }
    }
}

/** Courses du premier lancement : réglages modifiables ensuite dans Préférences repas ; bouton toujours visible. */
@Composable
private fun ShoppingStep(content: @Composable ColumnScope.() -> Unit, consentNeeded: Boolean, back: () -> Unit, done: () -> Unit) {
    androidx.activity.compose.BackHandler(onBack = back)
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        app.shreddish.ui.LargeTitleColumn(stringResource(R.string.tes_courses), Modifier.weight(1f), back = back, spacing = 14.dp, content = content)
        Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            PillButton(stringResource(if (consentNeeded) R.string.continuer else R.string.calculer_mes_besoins), Modifier.widthIn(max = 460.dp).testTag("computeTargets"), onClick = done)
            Text(stringResource(R.string.modifiable_a_tout_moment_dans_preferences_repas), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
        }
    }
}

/**
 * Accueil du premier lancement : promesse de l'app et avertissements à accepter (FR-005). Bloc centré à largeur de
 * lecture, bouton toujours visible en bas : même rendu sur un téléphone classique et sur un grand écran.
 */
@Composable
private fun Disclaimer(onAccept: () -> Unit) {
    val p = Theme.palette
    Box(
        Modifier.fillMaxSize().background(p.paper).drawBehind {
            drawRect(Brush.radialGradient(listOf(p.tomato.copy(alpha = 0.22f), Color.Transparent), center = Offset(size.width, 0f), radius = 420.dp.toPx()))
            drawRect(Brush.radialGradient(listOf(p.success.copy(alpha = 0.16f), Color.Transparent), center = Offset(0f, size.height), radius = 460.dp.toPx()))
        },
    ) {
        Column(Modifier.fillMaxSize().safeDrawingPadding()) {
            // Grand écran : bloc centré verticalement ; petit écran : défilement.
            Column(
                Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 16.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(22.dp, Alignment.CenterVertically),
            ) {
                WelcomeHero(Modifier.cascadeIn(0))
                Column(Modifier.widthIn(max = 460.dp).cascadeIn(1), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(stringResource(R.string.bienvenue_sur_shreddish), style = MaterialTheme.typography.displaySmall, color = p.ink, textAlign = TextAlign.Center)
                    Text(stringResource(R.string.repas_simples_pas_chers_et_rapides_cales), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Normal, color = p.muted, textAlign = TextAlign.Center)
                }
                Column(
                    Modifier.widthIn(max = 460.dp).fillMaxWidth().cascadeIn(2).background(p.card, RoundedCornerShape(24.dp)).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Point(Icons.Outlined.MedicalServices, stringResource(R.string.estimations_pas_un_avis_medical), p.tomatoInk, p.tomatoSoft)
                    Point(Icons.Outlined.Calculate, stringResource(R.string.cibles_valeurs_et_prix_des_estimations), p.wheatInk, p.wheat)
                    Point(Icons.Outlined.HealthAndSafety, stringResource(R.string.pathologie_grossesse_doute_vois_un_professionnel_de), p.success, p.successSoft)
                }
            }
            Box(Modifier.fillMaxWidth().padding(horizontal = 24.dp).padding(top = 12.dp, bottom = 8.dp), contentAlignment = Alignment.Center) {
                PillButton(stringResource(R.string.j_ai_compris_continuer), Modifier.widthIn(max = 460.dp).testTag("acceptDisclaimer"), onClick = onAccept)
            }
        }
    }
}

/** Grappe des quatre moments du repas autour du logo. */
@Composable
private fun WelcomeHero(modifier: Modifier) {
    val p = Theme.palette
    val tiles = listOf(
        Triple(MealType.BREAKFAST, -54 to -28, -8f), Triple(MealType.LUNCH, 52 to -36, 7f),
        Triple(MealType.SNACK, -46 to 38, 6f), Triple(MealType.DINNER, 56 to 34, -6f),
    )
    Box(modifier.size(210.dp, 150.dp), contentAlignment = Alignment.Center) {
        tiles.forEachIndexed { index, (type, offset, angle) ->
            Box(Modifier.offset(offset.first.dp, offset.second.dp).cascadeIn(index + 1).rotate(angle).shadow(8.dp, RoundedCornerShape(16.dp))) {
                app.shreddish.ui.week.MealTile(type, 54)
            }
        }
        Box(
            Modifier.size(72.dp).shadow(14.dp, CircleShape, ambientColor = p.accent, spotColor = p.accent).background(p.paper, CircleShape).padding(5.dp).background(p.accent, CircleShape),
            contentAlignment = Alignment.Center,
        ) { Icon(Icons.Filled.Restaurant, null, tint = p.onAccent, modifier = Modifier.size(30.dp)) }
    }
}

@Composable
private fun Point(icon: ImageVector, text: String, tint: Color, soft: Color) {
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(36.dp).background(soft, CircleShape), contentAlignment = Alignment.Center) { Icon(icon, null, tint = tint, modifier = Modifier.size(18.dp)) }
        Text(text, style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
    }
}

/** Saisie du profil (`ProfileDraft` iOS). */
data class ProfileDraft(
    val sex: Sex = Sex.MALE,
    val birthEpochDay: Long,
    val height: String = "",
    val weight: String = "",
    val dailyActivity: DailyActivity = DailyActivity.SEDENTARY,
    val training: TrainingLoad = TrainingLoad.DEFAULT,
    val goal: Goal = Goal.CUT,
) {
    val birthDate: LocalDate get() = LocalDate.ofEpochDay(birthEpochDay)

    fun input(today: LocalDate): ProfileInput? {
        val h = Format.parse(height) ?: return null
        val w = Format.parse(weight) ?: return null
        return ProfileInput(
            sex = sex, age = java.time.Period.between(birthDate, today).years, heightCm = h, weightKg = w,
            activity = app.shreddish.core.ActivityLevel.MODERATE, goal = goal, dailyActivity = dailyActivity, training = training,
        )
    }
}

@Composable
private fun validationMessage(draft: ProfileDraft, today: LocalDate): String? {
    val input = draft.input(today)
        ?: return if (draft.height.isEmpty() || draft.weight.isEmpty()) null else stringResource(R.string.taille_et_poids_doivent_etre_des_nombres)
    return when (runCatching { NutritionCalculator.validate(input) }.exceptionOrNull()) {
        null -> null
        ProfileValidationError.AgeOutOfRange -> stringResource(R.string.age_accepte_de_18_a_90_ans)
        ProfileValidationError.HeightOutOfRange -> stringResource(R.string.taille_acceptee_de_120_a_230_cm)
        ProfileValidationError.WeightOutOfRange -> stringResource(R.string.poids_accepte_de_35_a_250_kg)
        else -> stringResource(R.string.entrainement_de_0_a_14_seances_de)
    }
}

@Composable
private fun ProfileStep(state: androidx.compose.runtime.MutableState<ProfileDraft>, today: LocalDate, back: () -> Unit, onNext: (ProfileDraft) -> Unit) {
    // Retour à l'avertissement, saisie gardée ; sinon « Retour » quitte l'app et la perd.
    androidx.activity.compose.BackHandler(onBack = back)
    val draft by state
    val message = validationMessage(draft, today)
    Box(Modifier.fillMaxSize().safeDrawingPadding()) {
        app.shreddish.ui.LargeTitleColumn(stringResource(R.string.ton_profil), back = back, spacing = 14.dp) {
            ProfileForm(state, today)
            // Même bouton plein que les autres étapes (comme iOS).
            PillButton(stringResource(R.string.continuer), Modifier.testTag("profileNext"), enabled = draft.input(today) != null && message == null) { onNext(draft) }
        }
    }
}


/** Saisie du profil, partagée entre l'accueil et « Modifier mon profil » (`ProfileFormView`). */
@Composable
fun ProfileForm(state: androidx.compose.runtime.MutableState<ProfileDraft>, today: LocalDate) {
    var draft by state
    val message = validationMessage(draft, today)
    app.shreddish.ui.FormSection(stringResource(R.string.toi)) {
        app.shreddish.ui.Segmented(draft.sex, listOf(Sex.MALE, Sex.FEMALE), { stringResource(if (it == Sex.MALE) R.string.homme else R.string.femme) }) { draft = draft.copy(sex = it) }
        app.shreddish.ui.RowDivider()
        BirthDateField(draft.birthDate, today) { draft = draft.copy(birthEpochDay = it.toEpochDay()) }
        app.shreddish.ui.RowDivider()
        app.shreddish.ui.FormRow(stringResource(R.string.taille_cm)) {
            app.shreddish.ui.InlineField(draft.height, { draft = draft.copy(height = it) }, "180", Modifier.width(120.dp).testTag("height"), number = true, align = androidx.compose.ui.text.style.TextAlign.End)
        }
        app.shreddish.ui.RowDivider()
        app.shreddish.ui.FormRow(stringResource(R.string.poids_kg)) {
            app.shreddish.ui.InlineField(draft.weight, { draft = draft.copy(weight = it) }, "80", Modifier.width(120.dp).testTag("weight"), number = true, align = androidx.compose.ui.text.style.TextAlign.End)
        }
    }
    ActivitySections(
        draft.dailyActivity, draft.training, draft.goal, draft.weight,
        { draft = draft.copy(dailyActivity = it) }, { draft = draft.copy(training = it) }, { draft = draft.copy(goal = it) },
    )
    if (message != null) {
        app.shreddish.ui.FormSection {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(16.dp).testTag("validationError")) {
                Icon(Icons.Outlined.ErrorOutline, null, tint = Theme.palette.tomato)
                Text(message, color = Theme.palette.tomato, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

/**
 * Activité hors sport, entraînement et objectif : mêmes sections à l'accueil, dans « Modifier mon profil » et pour une
 * personne du foyer (même échelle d'activité, QA 2026-12-14).
 */
@Composable
fun ActivitySections(
    daily: DailyActivity, training: TrainingLoad, goal: Goal, weight: String,
    onDaily: (DailyActivity) -> Unit, onTraining: (TrainingLoad) -> Unit, onGoal: (Goal) -> Unit, dailyTag: String = "dailyActivity",
) {
    val labels = mapOf(
        DailyActivity.SEDENTARY to (R.string.sedentaire to R.string.bureau_moins_de_5_000_pas),
        DailyActivity.LIGHT to (R.string.peu_actif to R.string.t_5_000_a_7_500_pas),
        DailyActivity.ACTIVE to (R.string.actif to R.string.t_7_500_a_10_000_pas_ou),
        DailyActivity.VERY_ACTIVE to (R.string.tres_actif to R.string.plus_de_10_000_pas_ou_metier),
    )
    app.shreddish.ui.FormSection(stringResource(R.string.activite_hors_sport)) {
        var open by remember { mutableStateOf(false) }
        Box {
            app.shreddish.ui.FormRow(stringResource(R.string.au_quotidien), Modifier.testTag(dailyTag), onClick = { open = true }) {
                labels[daily]?.let { (label, detail) ->
                    Column(horizontalAlignment = Alignment.Start, modifier = Modifier.widthIn(max = 190.dp)) {
                        Text(stringResource(label), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
                        // Précision entière, sur plusieurs lignes si besoin (grande police) : jamais tronquée.
                        Text(stringResource(detail), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                    }
                }
                Icon(Icons.AutoMirrored.Outlined.KeyboardArrowRight, null, tint = Theme.palette.muted)
            }
            // Menu assez large pour les précisions, lignes aérées (menu iOS).
            DropdownMenu(open, { open = false }, Modifier.widthIn(min = 280.dp), containerColor = Theme.palette.card) {
                for ((level, texts) in labels) {
                    DropdownMenuItem(
                        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 16.dp, vertical = 10.dp),
                        text = {
                            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(stringResource(texts.first), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
                                Text(stringResource(texts.second), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                            }
                        },
                        trailingIcon = { if (level == daily) Icon(Icons.Outlined.Check, null, tint = Theme.palette.accent) },
                        onClick = { open = false; onDaily(level) },
                    )
                }
            }
        }
    }
    val t = training
    val detail = when (t.intensity) {
        TrainingIntensity.LIGHT -> R.string.yoga_mobilite_muscu_legere
        TrainingIntensity.MODERATE -> R.string.muscu_classique_velo_course_tranquille
        TrainingIntensity.INTENSE -> R.string.muscu_a_l_echec_escalade_hiit_combat
    }
    val footer = if (t.sessionsPerWeek > 0) listOfNotNull(
        stringResource(detail),
        Format.parse(weight)?.let { stringResource(R.string.par_seance, Format.kcal(t.kcalPerSession(it))) },
    ).joinToString("\n") else null
    app.shreddish.ui.FormSection(stringResource(R.string.entrainement), footer) {
        val sessions = if (t.sessionsPerWeek > 1) stringResource(R.string.seances_par_semaine_8ad2, t.sessionsPerWeek) else stringResource(R.string.seance_par_semaine, t.sessionsPerWeek)
        app.shreddish.ui.FormRow(sessions) {
            app.shreddish.ui.StepperCapsule(t.sessionsPerWeek > 0, t.sessionsPerWeek < 14,
                { onTraining(t.copy(sessionsPerWeek = t.sessionsPerWeek - 1)) }, { onTraining(t.copy(sessionsPerWeek = t.sessionsPerWeek + 1)) })
        }
        if (t.sessionsPerWeek > 0) {
            app.shreddish.ui.RowDivider()
            app.shreddish.ui.FormRow(stringResource(R.string.min_par_seance, t.minutesPerSession)) {
                app.shreddish.ui.StepperCapsule(t.minutesPerSession > 15, t.minutesPerSession < 240,
                    { onTraining(t.copy(minutesPerSession = t.minutesPerSession - 15)) }, { onTraining(t.copy(minutesPerSession = t.minutesPerSession + 15)) })
            }
            app.shreddish.ui.RowDivider()
            app.shreddish.ui.Segmented(t.intensity, listOf(TrainingIntensity.LIGHT, TrainingIntensity.MODERATE, TrainingIntensity.INTENSE), {
                stringResource(when (it) { TrainingIntensity.LIGHT -> R.string.legere; TrainingIntensity.MODERATE -> R.string.moderee; TrainingIntensity.INTENSE -> R.string.intense })
            }) { onTraining(t.copy(intensity = it)) }
        }
    }
    app.shreddish.ui.FormSection(stringResource(R.string.objectif_47d1)) {
        app.shreddish.ui.Segmented(goal, listOf(Goal.CUT, Goal.BULK, Goal.RECOMP), {
            stringResource(when (it) { Goal.CUT -> R.string.seche; Goal.BULK -> R.string.prise_de_masse; Goal.RECOMP -> R.string.recomposition })
        }) { onGoal(it) }
    }
}

/** Profil invalide : message affiché sous le formulaire. */
@Composable
fun profileFormError(draft: ProfileDraft, today: LocalDate) = validationMessage(draft, today)

/** Date de naissance : sélecteur de date Material, jamais dans le futur. */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
private fun BirthDateField(value: LocalDate, today: LocalDate, onChange: (LocalDate) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    val shown = value.format(java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.LONG))
    val short = value.format(java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.MEDIUM))
    app.shreddish.ui.FormRow(stringResource(R.string.date_de_naissance)) {
        Text(
            short, style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink,
            modifier = Modifier.background(app.shreddish.ui.controlTrack(), RoundedCornerShape(50)).clickable { open = true }
                .padding(horizontal = 14.dp, vertical = 7.dp).testTag("birthDate"),
        )
    }
    if (!open) return
    val utc = java.time.ZoneOffset.UTC
    val state = androidx.compose.material3.rememberDatePickerState(
        initialSelectedDateMillis = value.atStartOfDay(utc).toInstant().toEpochMilli(),
        yearRange = (today.year - 100)..today.year,
        selectableDates = object : androidx.compose.material3.SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= today.atStartOfDay(utc).toInstant().toEpochMilli()
        },
    )
    androidx.compose.material3.DatePickerDialog(
        onDismissRequest = { open = false },
        confirmButton = {
            TextButton(onClick = {
                state.selectedDateMillis?.let { onChange(java.time.Instant.ofEpochMilli(it).atZone(utc).toLocalDate()) }
                open = false
            }) { Text(stringResource(android.R.string.ok)) }
        },
        dismissButton = { TextButton(onClick = { open = false }) { Text(stringResource(android.R.string.cancel)) } },
    ) { androidx.compose.material3.DatePicker(state) }
}

@Composable
private fun <T> Choice(options: List<Pair<T, String>>, selected: T, onSelect: (T) -> Unit) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for ((value, label) in options) {
            FilterChip(selected = value == selected, onClick = { onSelect(value) }, label = { Text(label) }, colors = app.shreddish.ui.chipColors())
        }
    }
}

@Composable
private fun Stepper(label: String, onMinus: () -> Unit, onPlus: () -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
        TextButton(onClick = onMinus) { Text("−", style = MaterialTheme.typography.titleLarge) }
        TextButton(onClick = onPlus) { Text("+", style = MaterialTheme.typography.titleLarge) }
    }
}

@Composable
private fun Field(label: String, value: String, placeholder: String, tag: String, onChange: (String) -> Unit) {
    OutlinedTextField(
        value = value, onValueChange = onChange, label = { Text(label) }, placeholder = { Text(placeholder) },
        singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
        modifier = Modifier.fillMaxWidth().testTag(tag),
    )
}

val draftSaver = androidx.compose.runtime.saveable.listSaver<ProfileDraft, Any>(
    save = { listOf(it.sex.name, it.birthEpochDay, it.height, it.weight, it.dailyActivity.name, it.training.sessionsPerWeek,
        it.training.minutesPerSession, it.training.intensity.name, it.goal.name) },
    restore = {
        ProfileDraft(Sex.valueOf(it[0] as String), it[1] as Long, it[2] as String, it[3] as String, DailyActivity.valueOf(it[4] as String),
            TrainingLoad(it[5] as Int, it[6] as Int, TrainingIntensity.valueOf(it[7] as String)), Goal.valueOf(it[8] as String))
    },
)
