package app.shreddish.ui.profile

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import app.shreddish.ui.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.ActivityLevel
import app.shreddish.core.DailyActivity
import app.shreddish.core.Goal
import app.shreddish.core.NutritionCalculator
import app.shreddish.core.ProfileInput
import app.shreddish.core.Sex
import app.shreddish.core.TrainingIntensity
import app.shreddish.core.TrainingLoad
import app.shreddish.data.ProfileEntity
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.Labels
import app.shreddish.ui.RollingText
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import java.time.LocalDate
import java.time.Period

/** Saisie du profil (`ProfileDraft` iOS), partagée entre le premier lancement et « Mon profil ». */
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

    fun age(today: LocalDate) = Period.between(birthDate, today).years

    fun input(today: LocalDate): ProfileInput? {
        val h = Format.parse(height) ?: return null
        val w = Format.parse(weight) ?: return null
        return ProfileInput(sex = sex, age = age(today), heightCm = h, weightKg = w, activity = ActivityLevel.MODERATE, goal = goal, dailyActivity = dailyActivity, training = training)
    }

    fun isValid(today: LocalDate) = input(today)?.let { runCatching { NutritionCalculator.validate(it) }.isSuccess } ?: false

    /** Profil enregistré avec cette saisie, réglages personnels et calibration gardés ; null si un nombre manque. */
    fun applied(to: ProfileEntity, today: LocalDate): ProfileEntity? = input(today)?.let { input ->
        to.copy(
            sexRaw = input.sex.raw, birthDateEpochDay = birthEpochDay, heightCm = input.heightCm, weightKg = input.weightKg, goalRaw = input.goal.raw,
            dailyActivityRaw = input.dailyActivity?.raw, trainingSessionsPerWeek = input.training?.sessionsPerWeek,
            trainingMinutes = input.training?.minutesPerSession, trainingIntensityRaw = input.training?.intensity?.raw,
            // Ajustement choisi pour l'ancien objectif : −30 % de sèche n'a pas de sens en maintien (comme iOS).
            calorieAdjustment = if (to.goalRaw == input.goal.raw) to.calorieAdjustment else null,
        )
    }
}

val draftSaver = androidx.compose.runtime.saveable.listSaver<ProfileDraft, Any>(
    save = { listOf(it.sex.name, it.birthEpochDay, it.height, it.weight, it.dailyActivity.name, it.training.sessionsPerWeek,
        it.training.minutesPerSession, it.training.intensity.name, it.goal.name) },
    restore = {
        ProfileDraft(Sex.valueOf(it[0] as String), it[1] as Long, it[2] as String, it[3] as String, DailyActivity.valueOf(it[4] as String),
            TrainingLoad(it[5] as Int, it[6] as Int, TrainingIntensity.valueOf(it[7] as String)), Goal.valueOf(it[8] as String))
    },
)

// MARK: Objectif

val Goal.glyph: Glyph get() = when (this) {
    Goal.CUT -> Glyph.Food("balance")
    Goal.RECOMP -> Glyph.Icon("target")
    Goal.MAINTAIN -> Glyph.Icon("shield")
    Goal.BULK -> Glyph.Food("boeuf")
}

private val Goal.tint: Tint @Composable get() = when (this) {
    Goal.CUT -> Theme.palette.action
    Goal.RECOMP -> Theme.palette.leaf
    Goal.MAINTAIN -> Theme.palette.fat
    Goal.BULK -> Theme.palette.budget
}

/** Objectifs en cartes, celui choisi cerclé. */
@Composable
fun GoalPicker(goal: Goal, onChange: (Goal) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val view = rememberHapticView()
    for (option in listOf(Goal.CUT, Goal.RECOMP, Goal.MAINTAIN, Goal.BULK)) {
        val on = option == goal
        val tint = option.tint
        val scale by animateFloatAsState(if (on) 1.08f else 1f, spring(dampingRatio = 0.5f, stiffness = 400f), label = "goal")
        val interaction = remember { MutableInteractionSource() }
        Row(
            Modifier.springPress(interaction).selectable(on, interaction, null, role = Role.RadioButton) { Haptics.tick(view); onChange(option) }.testTag("goal-${option.raw}")
                .fillMaxWidth().then(if (on) Modifier.background(tint.soft, RoundedCornerShape(26.dp)).border(2.5.dp, tint.ink, RoundedCornerShape(26.dp)) else Modifier.cardBackground())
                .padding(18.dp),
            Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
        ) {
            Box(Modifier.size(46.dp).graphicsLayer { scaleX = scale; scaleY = scale }, contentAlignment = Alignment.Center) {
                when (val glyph = option.glyph) {
                    is Glyph.Food -> FoodImage(glyph.name, 46.dp)
                    is Glyph.Icon -> Ico(glyph.name, 32.dp, tint = tint.ink)
                }
            }
            Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                Text(Labels.goal(option), style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink)
                NoteText(when (option) {
                    Goal.CUT -> stringResource(R.string.perdre_du_gras_garder_le_muscle)
                    Goal.RECOMP -> stringResource(R.string.meme_poids_plus_de_muscle)
                    Goal.MAINTAIN -> stringResource(R.string.garder_son_poids_et_ses_muscles)
                    Goal.BULK -> stringResource(R.string.prendre_du_muscle)
                })
            }
            CheckCircle(on)
        }
    }
}

// MARK: Activité, sport

/** Activité hors sport : quatre niveaux, barres qui montent. */
@Composable
fun DailyActivityPicker(level: DailyActivity, modifier: Modifier = Modifier, onChange: (DailyActivity) -> Unit) = RowCard(modifier) {
    DailyActivity.entries.forEachIndexed { index, option ->
        OptionRow(
            Labels.dailyActivity(option), option == level, Modifier.testTag("activity-${option.raw}"),
            detail = when (option) {
                DailyActivity.SEDENTARY -> stringResource(R.string.bureau_moins_de_5_000_pas)
                DailyActivity.LIGHT -> stringResource(R.string.t_5_000_a_7_500_pas)
                DailyActivity.ACTIVE -> stringResource(R.string.t_7_500_a_10_000_pas_ou)
                DailyActivity.VERY_ACTIVE -> stringResource(R.string.plus_de_10_000_pas_ou_metier)
            },
            leading = { ActivityBars(index + 1, option == level) },
        ) { onChange(option) }
    }
}

@Composable
private fun ActivityBars(count: Int, isOn: Boolean) {
    val scale by animateFloatAsState(if (isOn) 1.06f else 1f, label = "bars")
    Row(
        Modifier.size(58.dp, 38.dp).graphicsLayer { scaleX = scale; scaleY = scale; transformOrigin = TransformOrigin(0.5f, 1f) },
        Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally), Alignment.Bottom,
    ) { for (bar in 1..4) Box(Modifier.size(11.dp, (4 + bar * 8).dp).background(Theme.palette.carbs.bar.copy(alpha = if (bar <= count) 1f else 0.22f), CircleShape)) }
}

/** Séances par semaine, durée moyenne, intensité (spec 002, FR-102). */
@Composable
fun TrainingCard(training: TrainingLoad, weightKg: Double?, onChange: (TrainingLoad) -> Unit) = MarketCard(spacing = 14.dp) {
    val sessions = training.sessionsPerWeek
    Column(Modifier.offset(y = (-8).dp)) {
        val label = stringResource(R.string.seances_par_semaine_8787)
        ControlRow(label) {
            MarketStepper(label, "$sessions", sessions > TrainingLoad.SESSIONS.first, sessions < TrainingLoad.SESSIONS.last, Modifier.testTag("sessions"),
                decrease = { onChange(training.copy(sessionsPerWeek = sessions - 1)) }, increase = { onChange(training.copy(sessionsPerWeek = sessions + 1)) })
        }
        if (sessions > 0) {
            val minutes = training.minutesPerSession
            val each = stringResource(R.string.minutes_par_seance)
            Box(Modifier.fillMaxWidth().height(1.dp).background(Theme.palette.line))
            ControlRow(each) {
                MarketStepper(each, "$minutes", minutes > TrainingLoad.MINUTES.first, minutes < TrainingLoad.MINUTES.last, Modifier.testTag("sessionMinutes"),
                    decrease = { onChange(training.copy(minutesPerSession = (minutes - 15).coerceAtLeast(TrainingLoad.MINUTES.first))) },
                    increase = { onChange(training.copy(minutesPerSession = (minutes + 15).coerceAtMost(TrainingLoad.MINUTES.last))) })
            }
        }
    }
    if (sessions > 0) {
        SegmentBar(TrainingIntensity.entries.map {
            Segment(it, when (it) {
                TrainingIntensity.LIGHT -> stringResource(R.string.legere)
                TrainingIntensity.MODERATE -> stringResource(R.string.moderee)
                TrainingIntensity.INTENSE -> stringResource(R.string.intense)
            }, "intensity-${it.raw}")
        }, training.intensity) { onChange(training.copy(intensity = it)) }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            NoteText(when (training.intensity) {
                TrainingIntensity.LIGHT -> stringResource(R.string.yoga_mobilite_muscu_legere)
                TrainingIntensity.MODERATE -> stringResource(R.string.muscu_classique_velo_course_tranquille)
                TrainingIntensity.INTENSE -> stringResource(R.string.muscu_a_l_echec_escalade_hiit_combat)
            }, Modifier.weight(1f))
            weightKg?.let {
                val burnt = Format.kcal(training.kcalPerSession(it))
                val spoken = stringResource(R.string.par_seance, burnt)
                Tag("≈ $burnt", Modifier.semantics { contentDescription = spoken }, icon = "flame", tint = Theme.palette.action)
            }
        }
    }
}

// MARK: Corps

/** Nombre à taper ou à régler par crans : « − 180 cm + ». */
@Composable
fun NumberStepper(label: String, text: String, unit: String, step: Double, range: ClosedFloatingPointRange<Double>, placeholder: Double, tag: String, onChange: (String) -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    val shown by rememberUpdatedState(text)
    val button = @Composable { icon: String, name: String, delta: Double ->
        Box(Modifier.size(44.dp).repeatingTap(name) {
            val value = Format.parse(shown) ?: placeholder
            Haptics.tick(view)
            onChange(Format.number((Math.rint((value + delta) / step) * step).coerceIn(range)))
        }, contentAlignment = Alignment.Center) { Ico(icon, 18.dp, tint = p.ink) }
    }
    val style = Type.body(FontWeight.Bold).copy(color = p.ink, textAlign = TextAlign.End)
    val hint = Format.number(placeholder)
    Row(Modifier.background(p.well, CircleShape), verticalAlignment = Alignment.CenterVertically) {
        button("minus", stringResource(R.string.moins), -step)
        NumberField(text, onChange, hint, Modifier.width(numberWidth(text.ifEmpty { hint }, style).coerceIn(30.dp, 90.dp)).testTag(tag), style, label)
        Text(unit, Modifier.padding(start = 3.dp).clearAndSetSemantics {}, style = Type.body(FontWeight.Bold), color = p.ink)
        button("plus", stringResource(R.string.plus), step)
    }
}

/** Genre, date de naissance, taille, poids. */
@Composable
fun BodyCard(draft: ProfileDraft, today: LocalDate, change: (ProfileDraft) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    SexBar(draft.sex) { change(draft.copy(sex = it)) }
    RowCard {
        ControlRow(stringResource(R.string.date_de_naissance)) { DatePill(stringResource(R.string.date_de_naissance), draft.birthDate, today, Modifier.testTag("birthDate")) { change(draft.copy(birthEpochDay = it.toEpochDay())) } }
        ControlRow(stringResource(R.string.taille)) {
            NumberStepper(stringResource(R.string.taille), draft.height, "cm", 1.0, NutritionCalculator.HEIGHT, if (draft.sex == Sex.MALE) 180.0 else 165.0, "height") { change(draft.copy(height = it)) }
        }
        ControlRow(stringResource(R.string.poids)) {
            NumberStepper(stringResource(R.string.poids), draft.weight, "kg", 0.5, NutritionCalculator.WEIGHT, if (draft.sex == Sex.MALE) 80.0 else 65.0, "weight") { change(draft.copy(weight = it)) }
        }
    }
    ProfileErrors(draft, today)
}

@Composable
fun SexBar(sex: Sex, onChange: (Sex) -> Unit) =
    SegmentBar(listOf(Segment(Sex.MALE, stringResource(R.string.homme), "sex-male"), Segment(Sex.FEMALE, stringResource(R.string.femme), "sex-female")), sex, onChange = onChange)

/** Champs hors limites, un par ligne, dans l'ordre d'affichage. */
@Composable
fun ProfileErrors(draft: ProfileDraft, today: LocalDate) {
    val height = Format.parse(draft.height)
    val weight = Format.parse(draft.weight)
    val messages = listOfNotNull(
        stringResource(R.string.age_accepte_de_18_a_90_ans).takeIf { draft.age(today) !in NutritionCalculator.AGE },
        stringResource(R.string.taille_acceptee_de_120_a_230_cm).takeIf { height != null && height !in NutritionCalculator.HEIGHT },
        stringResource(R.string.poids_accepte_de_35_a_250_kg).takeIf { weight != null && weight !in NutritionCalculator.WEIGHT },
        stringResource(R.string.taille_et_poids_doivent_etre_des_nombres).takeIf { (height == null && draft.height.isNotEmpty()) || (weight == null && draft.weight.isNotEmpty()) },
    )
    for (message in messages) Row(Modifier.padding(horizontal = 6.dp).semantics(mergeDescendants = true) {}.testTag("validationError"), Arrangement.spacedBy(10.dp)) {
        Ico("alert", 20.dp, tint = Theme.palette.action.ink)
        Text(message, style = Type.sub(FontWeight.SemiBold), color = Theme.palette.action.ink)
    }
}

// MARK: Mon profil

/** « Mon profil » (`ProfileEditView`) : nouvelle cible recalculée sous les yeux. Pesées dans l'onglet Suivi. */
@Composable
fun ProfileEditScreen(profile: ProfileEntity, save: (ProfileDraft) -> Unit, back: () -> Unit) {
    val today = LocalDate.now()
    var draft by rememberSaveable(stateSaver = draftSaver) {
        mutableStateOf(ProfileDraft(
            profile.sex, profile.birthDateEpochDay, Format.number(profile.heightCm), Format.number(profile.weightKg),
            profile.dailyActivity ?: DailyActivity.SEDENTARY, profile.training ?: TrainingLoad.DEFAULT, profile.goal,
        ))
    }
    val section = @Composable { title: String, content: @Composable () -> Unit -> Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { SectionHead(title); content() } }
    SubPage(stringResource(R.string.mon_profil), back, subtitle = stringResource(R.string.tes_cibles_se_recalculent_a_chaque_changement), tint = Theme.palette.action, spacing = 28.dp, pinned = {
        // Cibles de la saisie, réglages personnels et calibration compris, sans rien enregistrer.
        val target = if (draft.isValid(today)) draft.applied(profile, today)?.targets(today)?.targetKcal else null
        SaveBar(target) { save(draft); back() }
    }) {
        section(stringResource(R.string.toi)) { BodyCard(draft, today) { draft = it } }
        section(stringResource(R.string.objectif_47d1)) { GoalPicker(draft.goal) { draft = draft.copy(goal = it) } }
        section(stringResource(R.string.au_quotidien_hors_sport)) { DailyActivityPicker(draft.dailyActivity) { draft = draft.copy(dailyActivity = it) } }
        section(stringResource(R.string.entrainement)) { TrainingCard(draft.training, Format.parse(draft.weight)) { draft = draft.copy(training = it) } }
    }
}

@Composable
private fun SaveBar(target: Int?, save: () -> Unit) {
    val p = Theme.palette
    Row(
        Modifier.fillMaxWidth().floatingBackground(38.dp, p.ink).padding(8.dp).padding(start = 14.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
            Text(stringResource(R.string.nouvelle_cible), style = Type.note(), color = p.paper.copy(alpha = 0.75f))
            if (target == null) Text("—", style = Type.display(22), color = p.paper)
            else RollingText(Format.kcal(target.toDouble()), Type.display(22).copy(color = p.paper))
        }
        MarketButton(stringResource(R.string.enregistrer), Modifier.testTag("saveProfile"), hugging = true, enabled = target != null, onClick = save)
    }
}
