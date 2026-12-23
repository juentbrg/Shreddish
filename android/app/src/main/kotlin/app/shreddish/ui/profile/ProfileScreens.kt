package app.shreddish.ui.profile

import androidx.compose.ui.focus.focusRequester
import androidx.compose.foundation.clickable
import androidx.compose.material.icons.outlined.ShowChart
import androidx.compose.material.icons.filled.PieChart
import androidx.compose.material.icons.filled.FitnessCenter
import androidx.compose.material.icons.outlined.IosShare
import androidx.compose.material.icons.outlined.PhotoCamera
import app.shreddish.ui.Feedback
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.Haptics
import androidx.compose.material.icons.outlined.Share
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.RemoveCircle
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.outlined.AddAPhoto
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.FitnessCenter
import androidx.compose.material.icons.outlined.PieChart
import androidx.compose.material.icons.outlined.Straighten
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.CalibrationOutcome
import app.shreddish.core.EnergyCalibration
import app.shreddish.core.Goal
import app.shreddish.core.MonthlyReport
import app.shreddish.core.NutritionCalculator
import app.shreddish.core.WeightPoint
import app.shreddish.core.WeightTrend
import app.shreddish.data.MeasurementEntity
import app.shreddish.data.PhotoEntity
import app.shreddish.data.ProfileEntity
import app.shreddish.data.WeightEntryEntity
import app.shreddish.data.dayOf
import app.shreddish.data.key
import app.shreddish.ui.ChevronRow
import app.shreddish.ui.Format
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.InlineField
import app.shreddish.ui.PageHero
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.StepButton
import app.shreddish.ui.ToggleRow
import app.shreddish.ui.Labels
import app.shreddish.ui.onboarding.ProfileDraft
import app.shreddish.ui.onboarding.ProfileForm
import app.shreddish.ui.onboarding.draftSaver
import app.shreddish.ui.onboarding.profileFormError
import app.shreddish.ui.theme.Theme
import java.io.File
import java.time.LocalDate

private fun WeightEntryEntity.point() = WeightPoint(dayOf(dayKey), weightKg)

/** Pesée dont le recalcul a été remis à plus tard (« jour=poids »). */
private const val RECALC_DISMISSED = "weightRecalcDismissed"

/** Jours passés acceptés pour une pesée oubliée (`WeightEntry.pastDays` iOS). */
private const val WEIGHT_PAST_DAYS = 365L

/** Pesée du jour, ou d'un jour passé oublié (2026-12-23, FR-016b), et proposition de recalcul des cibles (`WeightEntrySection`). */
@Composable
fun WeightEntrySection(entries: List<WeightEntryEntity>, profile: ProfileEntity, save: (Double, LocalDate) -> Unit, recalc: (Double) -> Unit, focus: Boolean = false) {
    var input by rememberSaveable { mutableStateOf("") }
    // Jour passé choisi (AAAAMMJJ) ; null : aujourd'hui.
    var pastKey by rememberSaveable { mutableStateOf<Int?>(null) }
    var picking by rememberSaveable { mutableStateOf(false) }
    val today = LocalDate.now()
    val day = pastKey?.let(::dayOf) ?: today
    // Ouvert par « Peser » ou le rappel de pesée : champ du poids prêt à la saisie (comme iOS).
    val focusRequester = remember { androidx.compose.ui.focus.FocusRequester() }
    if (focus) androidx.compose.runtime.LaunchedEffect(Unit) {
        kotlinx.coroutines.delay(400)
        runCatching { focusRequester.requestFocus() }
    }
    // Pesée enregistrée : coche qui saute avec un anneau (`SavedCheckmark` iOS), tant que le champ reste vide.
    var savedTick by rememberSaveable { mutableStateOf(0) }
    // « Plus tard » gardé sur l'appareil (`@AppStorage` iOS) : la même pesée n'est plus reproposée.
    val device = androidx.compose.ui.platform.LocalContext.current.getSharedPreferences("device", android.content.Context.MODE_PRIVATE)
    var dismissed by remember { mutableStateOf(device.getString(RECALC_DISMISSED, "") ?: "") }
    val parsed = Format.parse(input)?.takeIf { it in NutritionCalculator.WEIGHT }
    val last = entries.lastOrNull()
    val replaced = pastKey?.let { key -> entries.firstOrNull { it.dayKey == key } }
    if (picking) app.shreddish.ui.week.DayPickerDialog(day, today.minusDays(WEIGHT_PAST_DAYS), today, close = { picking = false }) { pastKey = it.key.takeIf { key -> key < today.key } }
    FormSection(
        stringResource(R.string.pesee),
        replaced?.let { stringResource(R.string.deja_kg_ce_jour_la_remplace_a, Format.number(it.weightKg)) } ?: last?.let { stringResource(R.string.derniere_pesee_kg_une_par_jour_le, Format.number(it.weightKg), Format.weekdayLong(dayOf(it.dayKey))) }
            ?: stringResource(R.string.une_pesee_par_jour_le_matin_a),
    ) {
        FormRow(stringResource(R.string.date), Modifier.testTag("weightDate"), onClick = { picking = true }) {
            Text(if (day == today) stringResource(R.string.aujourd_hui_baca) else Format.capitalizedFirst(Format.day(day)), color = Theme.palette.accent, style = MaterialTheme.typography.bodyLarge)
        }
        RowDivider()
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(end = 12.dp, top = 4.dp, bottom = 4.dp)) {
            InlineField(input, { input = it }, stringResource(if (pastKey == null) R.string.poids_du_jour_kg else R.string.poids_kg), Modifier.weight(1f).focusRequester(focusRequester).testTag("weightInput"), number = true)
            androidx.compose.animation.AnimatedVisibility(
                savedTick > 0 && input.isEmpty(),
                enter = androidx.compose.animation.scaleIn() + androidx.compose.animation.fadeIn(),
                exit = androidx.compose.animation.scaleOut() + androidx.compose.animation.fadeOut(),
            ) {
                Icon(
                    Icons.Filled.CheckCircle, stringResource(R.string.pesee_enregistree), tint = Theme.palette.success,
                    modifier = Modifier.padding(end = 10.dp).size(24.dp).feedbackOn(savedTick, Theme.palette.success, playOnStart = true) { Feedback.BURST },
                )
            }
            val view = rememberHapticView()
            app.shreddish.ui.CompactButton(stringResource(R.string.enregistrer), Modifier.testTag("saveWeight"), enabled = parsed != null) {
                parsed?.let { Haptics.confirm(view); save(it, day); input = ""; pastKey = null; savedTick++ }
            }
        }
    }
    // Dernière pesée différente du poids du profil : recalcul proposé.
    if (last != null && kotlin.math.abs(profile.weightKg - last.weightKg) >= 0.1 && dismissed != "${last.dayKey}=${last.weightKg}") {
        FormSection {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.recalculer_tes_cibles_avec_kg, Format.number(last.weightKg)), style = MaterialTheme.typography.titleMedium, color = Theme.palette.ink)
                profile.targets(LocalDate.now())?.let {
                    Text(stringResource(R.string.cible_actuelle_calculee_sur_kg, Format.kcal(it.targetKcal.toDouble()), Format.number(profile.weightKg)), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    app.shreddish.ui.CompactButton(stringResource(R.string.recalculer_mes_cibles), Modifier.testTag("recalcTargets")) { recalc(last.weightKg) }
                    app.shreddish.ui.CompactButton(stringResource(R.string.plus_tard), prominent = false) {
                        dismissed = "${last.dayKey}=${last.weightKg}"
                        device.edit().putString(RECALC_DISMISSED, dismissed).apply()
                    }
                }
            }
        }
    }
}

/** Rythme de perte ou de prise et alerte si trop rapide (`WeightTrendSection`). */
@Composable
fun WeightTrendSection(entries: List<WeightEntryEntity>, goal: Goal?) {
    val points = entries.map { it.point() }
    val rate = WeightTrend.weeklyLossRate(points) ?: return
    FormSection(stringResource(R.string.rythme)) {
        FormRow(stringResource(if (rate >= 0) R.string.perte_moyenne else R.string.prise_moyenne)) {
            Text(stringResource(R.string.semaine_2e9c, Format.number(kotlin.math.abs(rate), 2)), color = Theme.palette.muted)
        }
        if (goal != null && WeightTrend.isTooFast(points, goal)) {
            Row(Modifier.padding(16.dp).testTag("tooFast"), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Outlined.WarningAmber, null, tint = Theme.palette.tomato)
                Text(stringResource(R.string.rythme_rapide_plus_de_1_du_poids), color = Theme.palette.tomato, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

/** « Modifier mon profil » (`ProfileEditView`) : pesée, rythme, historique, profil. */
@Composable
fun ProfileEditScreen(
    profile: ProfileEntity, entries: List<WeightEntryEntity>, saveWeight: (Double, LocalDate) -> Unit, recalc: (Double) -> Unit,
    openWeight: () -> Unit, save: (ProfileDraft) -> Unit, back: () -> Unit,
) {
    val today = LocalDate.now()
    val state = rememberSaveable(stateSaver = draftSaver) {
        mutableStateOf(
            ProfileDraft(
                profile.sex, profile.birthDateEpochDay, Format.number(profile.heightCm), Format.number(profile.weightKg),
                profile.dailyActivity ?: app.shreddish.core.DailyActivity.SEDENTARY, profile.training ?: app.shreddish.core.TrainingLoad.DEFAULT, profile.goal,
            ),
        )
    }
    // Poids du profil changé hors du formulaire (« Recalculer mes cibles ») : repris dans le brouillon, sinon
    // « Enregistrer » remettrait l'ancien poids et annulerait le recalcul.
    var seenWeight by rememberSaveable { mutableStateOf(profile.weightKg) }
    androidx.compose.runtime.LaunchedEffect(profile.weightKg) {
        if (profile.weightKg != seenWeight) {
            seenWeight = profile.weightKg
            state.value = state.value.copy(weight = Format.number(profile.weightKg))
        }
    }
    val valid = state.value.input(today) != null && profileFormError(state.value, today) == null
    PushedScreen(stringResource(R.string.modifier_mon_profil), back) {
        PageHero(app.shreddish.ui.ShreddishIcons.Strength, Theme.palette.accent, Labels.goal(profile.goal), stringResource(R.string.pesees_mensurations_et_profil_tes_cibles_se))
        WeightEntrySection(entries, profile, saveWeight, recalc)
        WeightTrendSection(entries, profile.goal)
        FormSection { ChevronRow(stringResource(R.string.courbe_et_historique_des_pesees), Modifier.testTag("weightHistory"), leading = Icons.Outlined.ShowChart, onClick = openWeight) }
        ProfileForm(state, today)
        // « Enregistrer » en bas du formulaire, bouton principal plein comme iOS.
        app.shreddish.ui.PillButton(stringResource(R.string.enregistrer), Modifier.testTag("saveProfile"), enabled = valid) { save(state.value); back() }
    }
}

/** Suivi du poids (`WeightView`) : pesée, rythme, courbe, historique. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun WeightScreen(profile: ProfileEntity, entries: List<WeightEntryEntity>, saveWeight: (Double, LocalDate) -> Unit, recalc: (Double) -> Unit, delete: (Int) -> Unit, back: () -> Unit, focusEntry: Boolean = false) {
    PushedScreen(stringResource(R.string.suivi_du_poids), back) {
        WeightEntrySection(entries, profile, saveWeight, recalc, focus = focusEntry)
        WeightTrendSection(entries, profile.goal)
        if (entries.size >= 2) {
            FormSection(stringResource(R.string.evolution)) { WeightChart(entries, Modifier.fillMaxWidth().height(200.dp).padding(16.dp)) }
        }
        FormSection(stringResource(R.string.historique)) {
            entries.reversed().forEachIndexed { index, entry ->
                if (index > 0) RowDivider()
                // Jour au mois abrégé (`Format.day` iOS), bouton de suppression rouge comme `DeleteRowButton`.
                FormRow(Format.capitalizedFirst(Format.day(dayOf(entry.dayKey)))) {
                    Text("${Format.number(entry.weightKg)}\u00A0kg", color = Theme.palette.muted)
                    IconButton(onClick = { delete(entry.dayKey) }, Modifier.testTag("deleteWeight")) { Icon(Icons.Filled.RemoveCircle, stringResource(R.string.supprimer_la_pesee), tint = Theme.palette.tomato) }
                }
            }
        }
    }
}

/** Courbe des pesées avec axe du poids (min, max) et points. */
@Composable
private fun WeightChart(entries: List<WeightEntryEntity>, modifier: Modifier) {
    val ink = Theme.palette.accent
    val line = Theme.palette.line
    val low = entries.minOf { it.weightKg }
    val high = entries.maxOf { it.weightKg }
    Row(modifier) {
        Column(Modifier.padding(end = 8.dp), verticalArrangement = Arrangement.SpaceBetween) {
            Text(Format.number(high), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
            Text(Format.number(low), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
        }
        Canvas(Modifier.weight(1f).height(170.dp)) {
            val first = dayOf(entries.first().dayKey)
            val span = maxOf(java.time.temporal.ChronoUnit.DAYS.between(first, dayOf(entries.last().dayKey)).toFloat(), 1f)
            val range = maxOf(high - low, 0.5)
            val points = entries.map {
                Offset(size.width * java.time.temporal.ChronoUnit.DAYS.between(first, dayOf(it.dayKey)) / span, (size.height * ((high - it.weightKg) / range)).toFloat())
            }
            drawLine(line, Offset(0f, size.height), Offset(size.width, size.height))
            for (i in 1 until points.size) drawLine(ink, points[i - 1], points[i], 2.5f * density, StrokeCap.Round)
            for (p in points) drawCircle(ink, 3.5f * density, p)
        }
    }
}

/** Suivi des progrès (`BodyProgressView`, spec 017 FR-1708) : bilan des 30 jours, mensurations, photos privées. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun BodyProgressScreen(
    report: MonthlyReport, measurements: List<MeasurementEntity>, photos: List<PhotoEntity>, photosDir: File,
    addMeasurement: () -> Unit, deleteMeasurement: (String) -> Unit, addPhoto: (android.net.Uri) -> Unit, deletePhoto: (PhotoEntity) -> Unit, back: () -> Unit,
    goal: Goal? = null,
) {
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let(addPhoto) }
    // Partage : courbe seule par défaut ; chiffres ou photos sur choix (FR-1718).
    var menu by remember { mutableStateOf(false) }
    var share by remember { mutableStateOf<Pair<Boolean, Boolean>?>(null) }
    share?.let { (numbers, withPhotos) ->
        val sorted = photos.sortedBy { it.dayKey }
        val images = remember(withPhotos, sorted) {
            if (withPhotos && sorted.size > 1) listOf(sorted.first(), sorted.last()).map { android.graphics.BitmapFactory.decodeFile(File(photosDir, it.fileName).path) } else listOf(null, null)
        }
        app.shreddish.ui.share.ShareCardDialog(stringResource(R.string.mes_progres), listOf({
            app.shreddish.ui.share.ProgressShareCard(report, images[0], images[1], numbers, goal)
        }), close = { share = null })
    }
    PushedScreen(stringResource(R.string.mes_progres), back, actions = {
        Box {
            app.shreddish.ui.CircleButton(Icons.Outlined.IosShare, stringResource(R.string.partager), Modifier.testTag("shareProgress")) { menu = true }
            DropdownMenu(menu, { menu = false }) {
                DropdownMenuItem({ Text(stringResource(R.string.partager_ma_courbe)) }, { menu = false; share = false to false })
                DropdownMenuItem({ Text(stringResource(R.string.partager_avec_mes_chiffres)) }, { menu = false; share = true to false })
                if (photos.size > 1) DropdownMenuItem({ Text(stringResource(R.string.partager_avec_mes_photos)) }, { menu = false; share = false to true })
            }
        }
    }) {
        FormSection(stringResource(R.string.t_30_derniers_jours), stringResource(R.string.repas_suivis_coches_mange_parmi_ceux_prevus)) {
            FormRow(stringResource(R.string.poids)) {
                Text(report.weightChange?.let { "${Format.signed(it, 1)}\u00A0kg" } ?: pluralStringResource(R.plurals.pesees_08f7, report.weighIns, report.weighIns), color = Theme.palette.muted)
            }
            report.waistChange?.let { RowDivider(); FormRow(stringResource(R.string.tour_de_taille)) { Text("${Format.signed(it, 1)}\u00A0cm", color = Theme.palette.muted) } }
            report.adherence?.let {
                RowDivider()
                FormRow(stringResource(R.string.repas_suivis), Modifier.testTag("adherence")) { Text("${Math.round(it * 100)}\u00A0% (${report.mealsEaten}/${report.mealsPlanned})", color = Theme.palette.muted) }
            }
        }
        FormSection(stringResource(R.string.mensurations), stringResource(R.string.le_matin_au_meme_endroit_ruban_a)) {
            for (entry in measurements) {
                FormRow(Format.capitalizedFirst(Format.weekdayLong(entry.day)), detail = measurementSummary(entry)) {
                    IconButton(onClick = { deleteMeasurement(entry.id) }) { Icon(Icons.Outlined.Close, stringResource(R.string.supprimer_1acf), tint = Theme.palette.muted) }
                }
                RowDivider()
            }
            TextButton(onClick = addMeasurement, modifier = Modifier.testTag("addMeasurement")) {
                Icon(Icons.Outlined.Straighten, null, tint = Theme.palette.ink); Text(modifier = Modifier.padding(start = 10.dp), text = stringResource(R.string.ajouter_des_mensurations), color = Theme.palette.ink, style = MaterialTheme.typography.bodyLarge)
            }
        }
        FormSection(stringResource(R.string.photos), stringResource(R.string.android_photos_private)) {
            val first = photos.firstOrNull()
            val last = photos.lastOrNull()
            if (first != null && last != null && first.id != last.id) {
                Row(Modifier.padding(8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    PhotoTile(first, photosDir, stringResource(R.string.avant), Modifier.weight(1f), deletePhoto)
                    PhotoTile(last, photosDir, stringResource(R.string.maintenant), Modifier.weight(1f), deletePhoto)
                }
            } else if (first != null) {
                Box(Modifier.padding(8.dp)) { PhotoTile(first, photosDir, Format.capitalizedFirst(Format.weekdayLong(first.day)), Modifier.fillMaxWidth(), deletePhoto) }
            }
            TextButton(onClick = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }, modifier = Modifier.testTag("addProgressPhoto")) {
                Icon(Icons.Outlined.PhotoCamera, null, tint = Theme.palette.ink); Text(modifier = Modifier.padding(start = 10.dp), text = stringResource(R.string.ajouter_une_photo), color = Theme.palette.ink, style = MaterialTheme.typography.bodyLarge)
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun PhotoTile(photo: PhotoEntity, dir: File, label: String, modifier: Modifier, delete: (PhotoEntity) -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val bitmap = remember(photo.fileName) { BitmapFactory.decodeFile(File(dir, photo.fileName).path)?.asImageBitmap() }
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Box {
            bitmap?.let {
                // Lecteur d'écran : photo datée, appui long annoncé (suppression), comme iOS (spec 032 S-23).
                Image(
                    it, stringResource(R.string.photo_du, Format.day(photo.day)),
                    Modifier.fillMaxWidth().height(200.dp).clip(RoundedCornerShape(14.dp))
                        .combinedClickable(onClick = {}, onLongClickLabel = stringResource(R.string.supprimer_la_photo), onLongClick = { menu = true }),
                    contentScale = ContentScale.Crop,
                )
            }
            DropdownMenu(menu, onDismissRequest = { menu = false }) {
                DropdownMenuItem(text = { Text(stringResource(R.string.supprimer_la_photo), color = Theme.palette.tomatoInk) }, onClick = { menu = false; delete(photo) })
            }
        }
        Text(label, style = MaterialTheme.typography.labelMedium, color = Theme.palette.muted)
    }
}

@Composable
private fun measurementSummary(entry: MeasurementEntity) = listOf(
    stringResource(R.string.tour_de_taille) to entry.waistCm, stringResource(R.string.hanches) to entry.hipsCm, stringResource(R.string.poitrine) to entry.chestCm,
    stringResource(R.string.bras) to entry.armCm, stringResource(R.string.cuisse) to entry.thighCm,
).mapNotNull { (label, value) -> value?.let { "$label ${Format.number(it)}\u00A0cm" } }.joinToString(" · ")

/** Saisie des mensurations du jour (`MeasurementEditView`). */
@Composable
fun MeasurementScreen(save: (MeasurementEntity) -> Unit, back: () -> Unit) {
    val labels = listOf(stringResource(R.string.tour_de_taille), stringResource(R.string.hanches), stringResource(R.string.poitrine), stringResource(R.string.bras), stringResource(R.string.cuisse))
    var values by rememberSaveable { mutableStateOf(List(5) { "" }) }
    fun parse(text: String) = Format.parse(text)?.takeIf { it in 10.0..250.0 }
    val can = values.any { parse(it) != null }
    PushedScreen(stringResource(R.string.mensurations), back, inline = true, actions = {
        app.shreddish.ui.ToolbarConfirmButton(stringResource(R.string.enregistrer), Modifier.testTag("saveMeasurement"), enabled = can) {
            save(MeasurementEntity(dayKey = LocalDate.now().key, waistCm = parse(values[0]), hipsCm = parse(values[1]), chestCm = parse(values[2]), armCm = parse(values[3]), thighCm = parse(values[4])))
            back()
        }
    }) {
        FormSection(footer = stringResource(R.string.remplis_seulement_ce_que_tu_mesures)) {
            labels.forEachIndexed { index, label ->
                if (index > 0) RowDivider()
                FormRow(stringResource(R.string.android_measure_cm, label)) {
                    InlineField(values[index], { v -> values = values.toMutableList().also { it[index] = v } }, "—", Modifier.width(100.dp).testTag("measure-$index"), number = true, align = TextAlign.End)
                }
            }
        }
    }
}

/** Réglage manuel des protéines, lipides et de l'ajustement calorique (`MacroSettingsView`, FR-003). */
@Composable
fun MacroSettingsScreen(profile: ProfileEntity, save: (ProfileEntity) -> Unit, back: () -> Unit) {
    val today = LocalDate.now()
    val targets = profile.targets(today)
    PushedScreen(stringResource(R.string.macros), back) {
        targets?.let {
            PageHero(Icons.Filled.PieChart, Theme.palette.proteinInk, stringResource(R.string.par_jour_ae61, Format.kcal(it.targetKcal.toDouble())),
                // D'où viennent les valeurs : jamais « par défaut » quand le budget ou un réglage les a changées (comme iOS).
                stringResource(R.string.p_g_g_g_l_g, it.proteinG, it.carbsG, it.fatG) + " · " + stringResource(when {
                    profile.proteinPerKg != null || profile.fatPerKg != null || profile.calorieAdjustment != null -> R.string.avec_tes_reglages_modifiables_ci_dessous
                    profile.budgetProteinPerKg(today) != null -> R.string.calculees_pour_ton_objectif_proteines_ajustees_a
                    else -> R.string.valeurs_par_defaut_calculees_pour_ton_objectif
                }))
        }
        // Protéines (spec 027, FR-2717) : sèche sous 1,6 g/kg, réduites par le budget, ou réglage manuel au-dessus du budget.
        val adjusted = profile.budgetProteinPerKg(today)
        val note = when {
            app.shreddish.core.BudgetProtein.risksMuscleLoss(profile.goal, profile.proteinPerKg) -> stringResource(R.string.attention_perte_musculaire_en_seche_sous_1)
            adjusted != null -> stringResource(R.string.reduites_pour_tenir_ton_budget_jamais_sous)
            profile.manualProteinExceedsBudget(today) -> stringResource(R.string.avec_ce_reglage_ton_budget_ne_suffit)
            else -> null
        }
        Override(
            stringResource(R.string.proteines_3171), profile.proteinPerKg, profile.goal.defaultProteinPerKg, NutritionCalculator.PROTEIN_PER_KG, 0.1, { "${Format.number(it)} g/kg" },
            adjusted = adjusted, note = note,
        ) { save(profile.copy(proteinPerKg = it)) }
        Override(stringResource(R.string.lipides_ad09), profile.fatPerKg, NutritionCalculator.DEFAULT_FAT_PER_KG, NutritionCalculator.FAT_PER_KG, 0.1, { "${Format.number(it)} g/kg" }) { save(profile.copy(fatPerKg = it)) }
        Override(stringResource(R.string.ajustement_calorique), profile.calorieAdjustment, profile.goal.defaultCalorieAdjustment, NutritionCalculator.CALORIE_ADJUSTMENT, 0.01, { Format.percent(it, signed = true) }) { save(profile.copy(calorieAdjustment = it)) }
        targets?.let {
            FormSection(stringResource(R.string.resultat)) {
                FormRow(stringResource(R.string.cible_bebd)) { Text(Format.kcal(it.targetKcal.toDouble()), color = Theme.palette.ink) }
                RowDivider()
                Text(stringResource(R.string.p_g_l_7a15, Format.kcal(it.targetKcal.toDouble()), Format.grams(it.proteinG.toDouble()), Format.grams(it.carbsG.toDouble()), Format.grams(it.fatG.toDouble())), Modifier.padding(16.dp), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
            }
        }
    }
}

@Composable
private fun Override(
    title: String, value: Double?, default: Double, range: ClosedFloatingPointRange<Double>, step: Double, format: (Double) -> String,
    adjusted: Double? = null, note: String? = null, change: (Double?) -> Unit,
) {
    FormSection(title, footerContent = note?.let { text ->
        { Text(text, style = MaterialTheme.typography.bodySmall, color = if (adjusted == null) Theme.palette.tomato else Theme.palette.muted) }
    }) {
        ToggleRow(stringResource(R.string.personnaliser), value != null) { change(if (it) default else null) }
        RowDivider()
        if (value != null) {
            FormRow(format(value)) {
                StepButton("−", value - step >= range.start - 1e-9) { change((Math.rint((value - step) / step) * step).coerceIn(range)) }
                StepButton("+", value + step <= range.endInclusive + 1e-9) { change((Math.rint((value + step) / step) * step).coerceIn(range)) }
            }
        } else if (adjusted != null) FormRow(stringResource(R.string.ajustees_a_ton_budget)) { Text(format(adjusted), color = Theme.palette.muted) }
        else FormRow(stringResource(R.string.par_defaut)) { Text(format(default), color = Theme.palette.muted) }
    }
}

/** État et réglages de la calibration par les pesées (`CalibrationView`, spec 002). */
@Composable
fun CalibrationScreen(
    profile: ProfileEntity, outcome: CalibrationOutcome?, formula: Double?, setAuto: (Boolean) -> Unit, recalibrate: (Double) -> Unit, reset: () -> Unit, back: () -> Unit,
) {
    PushedScreen(stringResource(R.string.calibration), back) {
        when (outcome) {
            is CalibrationOutcome.Estimate -> {
                val e = outcome.estimate
                FormSection(stringResource(R.string.estimation)) {
                    FormRow(stringResource(R.string.depense_reelle), Modifier.testTag("observedTdee")) { Text(Format.kcal(e.observedTdee), color = Theme.palette.muted) }
                    formula?.let {
                        RowDivider(); FormRow(stringResource(R.string.formule)) { Text(Format.kcal(it), color = Theme.palette.muted) }
                        RowDivider(); FormRow(stringResource(R.string.ecart)) { Text(Format.percent((e.observedTdee - it) / it, signed = true), color = Theme.palette.muted) }
                    }
                    RowDivider(); FormRow(stringResource(R.string.apport_moyen)) { Text(Format.kcal(e.averageIntake), color = Theme.palette.muted) }
                    RowDivider(); FormRow(stringResource(R.string.poids)) { Text(stringResource(R.string.kg_semaine, Format.signed(e.weeklyChangeKg, 2)), color = Theme.palette.muted) }
                    RowDivider(); FormRow(stringResource(R.string.jours_de_journal_complets)) { Text("${e.completeDays}", color = Theme.palette.muted) }
                }
            }
            is CalibrationOutcome.InsufficientData -> FormSection(stringResource(R.string.pas_encore_assez_de_donnees), stringResource(R.string.coche_tous_tes_repas_et_pese_toi)) {
                ProgressRow(stringResource(R.string.jours_de_journal_complets), outcome.completeDays, EnergyCalibration.REQUIRED_COMPLETE_DAYS)
                RowDivider()
                ProgressRow(stringResource(R.string.jours_couverts_par_les_pesees), outcome.weightSpanDays, EnergyCalibration.REQUIRED_WEIGHT_SPAN_DAYS)
            }
            is CalibrationOutcome.Implausible -> FormSection(stringResource(R.string.estimation_ecartee)) {
                Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(Icons.Outlined.WarningAmber, null, tint = Theme.palette.tomato)
                    Text(stringResource(R.string.depense_de_trop_loin_du_calcul_des, Format.kcal(outcome.observedTdee)), color = Theme.palette.tomato)
                }
            }
            null -> FormSection { Text(stringResource(R.string.profil_incomplet_c971), Modifier.padding(16.dp), color = Theme.palette.ink) }
        }
        FormSection(stringResource(R.string.reglages)) {
            ToggleRow(stringResource(R.string.ajuster_automatiquement_chaque_semaine), profile.autoCalibrate ?: true, onChange = setAuto)
            RowDivider()
            val adjustment = profile.tdeeAdjustmentKcal ?: 0.0
            FormRow(stringResource(R.string.ajustement_actuel), Modifier.testTag("currentAdjustment")) { Text("${Format.signed(adjustment)}\u00A0kcal", color = Theme.palette.muted) }
            profile.lastCalibrationAtMillis?.let {
                RowDivider()
                FormRow(stringResource(R.string.dernier_ajustement)) { Text(Format.shortDate(java.time.Instant.ofEpochMilli(it).atZone(java.time.ZoneId.systemDefault()).toLocalDate()), color = Theme.palette.muted) }
            }
            if (outcome is CalibrationOutcome.Estimate) {
                RowDivider(); TextButton(onClick = { recalibrate(outcome.estimate.observedTdee) }) { Text(stringResource(R.string.recalibrer_maintenant), color = Theme.palette.accent) }
            }
            if (profile.tdeeAdjustmentKcal != null) {
                RowDivider(); TextButton(onClick = reset) { Text(stringResource(R.string.reinitialiser_l_ajustement), color = Theme.palette.tomatoInk) }
            }
        }
        // Explication dans une carte, comme iOS.
        FormSection {
            Text(stringResource(R.string.sur_les_4_dernieres_semaines_l_app), Modifier.padding(horizontal = 16.dp, vertical = 10.dp), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        }
    }
}

@Composable
private fun ProgressRow(title: String, value: Int, total: Int) {
    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row {
            Text(title, Modifier.weight(1f), color = Theme.palette.ink)
            Text(stringResource(R.string.texte_f8d8, minOf(value, total), total), color = Theme.palette.muted)
        }
        app.shreddish.ui.FillingBar(minOf(value, total).toDouble() / total, Theme.palette.accent, Theme.palette.line, 4)
    }
}

