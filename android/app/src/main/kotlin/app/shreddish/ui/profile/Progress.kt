package app.shreddish.ui.profile

import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Goal
import app.shreddish.core.MonthlyReport
import app.shreddish.data.MeasurementEntity
import app.shreddish.data.PhotoEntity
import app.shreddish.data.dayOf
import app.shreddish.data.key
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.Text
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.targets.rememberPhoto
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import java.io.File
import java.time.LocalDate

/** Mesure du corps, dans l'ordre d'enregistrement historique ; `typical` : point de départ sans mesure précédente. */
enum class Measure(val typical: Double, val read: (MeasurementEntity) -> Double?) {
    WAIST(85.0, { it.waistCm }), HIPS(95.0, { it.hipsCm }), CHEST(98.0, { it.chestCm }), ARM(33.0, { it.armCm }), THIGH(55.0, { it.thighCm }),
}

@Composable
private fun Measure.label() = when (this) {
    Measure.WAIST -> stringResource(R.string.tour_de_taille)
    Measure.HIPS -> stringResource(R.string.hanches)
    Measure.CHEST -> stringResource(R.string.poitrine)
    Measure.ARM -> stringResource(R.string.bras)
    Measure.THIGH -> stringResource(R.string.cuisse)
}

/** Ce qui figure sur la carte partagée. */
private enum class ProgressShare { CURVE, NUMBERS, PHOTOS }

/** Suivi des progrès (`BodyProgressView`, spec 017 FR-1708) : bilan des 30 jours, photos privées, mensurations. */
@Composable
fun BodyProgressScreen(
    report: MonthlyReport, measurements: List<MeasurementEntity>, photos: List<PhotoEntity>, photosDir: File,
    addMeasurement: () -> Unit, deleteMeasurement: (String) -> Unit, addPhoto: (android.net.Uri) -> Unit, deletePhoto: (PhotoEntity) -> Unit, back: () -> Unit,
    goal: Goal? = null,
) {
    // Partage : courbe seule, chiffres ou photos sur choix (FR-1718).
    var choosing by remember { mutableStateOf(false) }
    var share by remember { mutableStateOf<ProgressShare?>(null) }
    val sorted = remember(photos) { photos.sortedBy { it.dayKey } }
    if (choosing) ShareProgressSheet(sorted.size > 1, { choosing = false }) { share = it }
    share?.let { choice ->
        val images = remember(choice, sorted) {
            if (choice == ProgressShare.PHOTOS && sorted.size > 1) listOf(sorted.first(), sorted.last()).map { photo -> BitmapFactory.decodeFile(File(photosDir, photo.fileName).path)?.let { app.shreddish.ui.share.ShareShot(it, dayOf(photo.dayKey)) } } else listOf(null, null)
        }
        app.shreddish.ui.share.ShareCardSheet(stringResource(R.string.mes_progres), listOf({
            app.shreddish.ui.share.ProgressShareCard(report, LocalDate.now(), images[0], images[1], choice == ProgressShare.NUMBERS, goal)
        }), close = { share = null })
    }
    SubPage(stringResource(R.string.mes_progres), back, subtitle = stringResource(R.string.t_30_derniers_jours), art = "metre", spacing = 26.dp, actions = {
        RoundButton(stringResource(R.string.partager), "share", Modifier.testTag("shareProgress")) { choosing = true }
    }) {
        EvenRow {
            FigureCard(stringResource(R.string.poids), report.weightChange?.let { "${Format.signed(it, 1)}\u00A0kg" } ?: pluralStringResource(R.plurals.pesees_08f7, report.weighIns, report.weighIns))
            FigureCard(stringResource(R.string.tour_de_taille), report.waistChange?.let { "${Format.signed(it, 1)}\u00A0cm" } ?: "—")
        }
        PhotosSection(sorted, photosDir, addPhoto, deletePhoto)
        MeasurementsSection(measurements.sortedByDescending { it.dayKey }, addMeasurement, deleteMeasurement)
    }
}

/** Choix de la carte à partager : courbe seule, chiffres ou photos. */
@Composable
private fun ShareProgressSheet(hasPhotos: Boolean, dismiss: () -> Unit, choose: (ProgressShare) -> Unit) = MarketSheet(dismiss) {
    val close = LocalSheetClose.current ?: dismiss
    val p = Theme.palette
    SheetPage(stringResource(R.string.partager_mes_progres)) {
        @Composable fun row(choice: ProgressShare, title: String, detail: String, icon: String, tint: Tint) =
            LinkRow(title, Modifier.testTag("share-${choice.name.lowercase()}"), detail, icon, tint = tint) { choose(choice); close() }
        RowCard {
            row(ProgressShare.CURVE, stringResource(R.string.ma_courbe_seule), stringResource(R.string.sans_echelle_ni_chiffre), "chart", p.leaf)
            row(ProgressShare.NUMBERS, stringResource(R.string.avec_mes_chiffres), stringResource(R.string.poids_et_tour_de_taille), "target", p.budget)
            if (hasPhotos) row(ProgressShare.PHOTOS, stringResource(R.string.avec_mes_photos), stringResource(R.string.avant_et_maintenant), "cam", p.action)
        }
        NoteText(stringResource(R.string.chiffres_et_photos_n_apparaissent_que_si), Modifier.padding(horizontal = 4.dp))
    }
}

// MARK: Photos

@Composable
private fun PhotosSection(photos: List<PhotoEntity>, dir: File, add: (android.net.Uri) -> Unit, delete: (PhotoEntity) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val p = Theme.palette
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> uri?.let(add) }
    SectionHead(stringResource(R.string.photos)) {
        Ico("lock", 16.dp, tint = p.muted)
        NoteText(stringResource(R.string.privees))
    }
    val first = photos.firstOrNull()
    if (first != null) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        PhotoTile(first, dir, if (photos.size > 1) stringResource(R.string.avant) else null, p.well, Modifier.weight(1f), delete)
        if (photos.size > 1) PhotoTile(photos.last(), dir, stringResource(R.string.maintenant), p.leaf.soft, Modifier.weight(1f), delete)
    }
    MarketButton(stringResource(R.string.ajouter_une_photo), Modifier.testTag("addProgressPhoto"), icon = "cam", kind = ButtonKind.Card) {
        picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
    }
    NoteText(stringResource(R.string.android_photos_private), Modifier.padding(horizontal = 4.dp))
}

/** Photo datée ; appui long : suppression, annoncée au lecteur d'écran (spec 032 S-23). */
@Composable
private fun PhotoTile(photo: PhotoEntity, dir: File, label: String?, fill: Color, modifier: Modifier, delete: (PhotoEntity) -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val image = rememberPhoto(File(dir, photo.fileName), 700)
    val spoken = stringResource(R.string.photo_du, Format.day(photo.day))
    Box(
        modifier.height(230.dp).clip(RoundedCornerShape(26.dp)).background(fill)
            .clearAndSetSemantics { contentDescription = spoken }.longPress(stringResource(R.string.supprimer_la_photo)) { menu = true },
    ) {
        image?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
        label?.let { Caption(it, Modifier.align(Alignment.TopStart)) }
        Caption(Format.shortDate(photo.day), Modifier.align(Alignment.BottomStart))
        MarketMenu(menu, { menu = false }) { MenuItem(stringResource(R.string.supprimer_la_photo), icon = "trash", danger = true) { menu = false; delete(photo) } }
    }
}

@Composable
private fun Caption(text: String, modifier: Modifier) = Box(
    modifier.padding(10.dp).background(Theme.palette.card, RoundedCornerShape(50)).heightIn(min = 30.dp).padding(horizontal = 12.dp, vertical = 5.dp), contentAlignment = Alignment.Center,
) { Text(text, style = Type.note(FontWeight.SemiBold), color = Theme.palette.ink) }

// MARK: Mensurations

@Composable
private fun MeasurementsSection(entries: List<MeasurementEntity>, add: () -> Unit, delete: (String) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val p = Theme.palette
    SectionHead(stringResource(R.string.mensurations), note = entries.firstOrNull()?.let { Format.shortDate(it.day) })
    val known = Measure.entries.filter { measure -> entries.any { measure.read(it) != null } }
    if (known.isNotEmpty()) RowCard {
        for (measure in known) {
            // Dernière valeur et écart avec la précédente.
            val values = entries.mapNotNull(measure.read)
            Row(Modifier.fillMaxWidth().heightIn(min = 54.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                Text(measure.label(), Modifier.weight(1f), style = Type.body(FontWeight.SemiBold), color = p.ink)
                if (values.size > 1 && kotlin.math.abs(values[0] - values[1]) >= 0.05) Text(Format.signed(values[0] - values[1], 1), style = Type.note(FontWeight.SemiBold), color = p.success)
                Text("${Format.number(values[0])}\u00A0cm", style = Type.display(19, FontWeight.Bold), color = p.ink)
            }
        }
    }
    MarketButton(stringResource(R.string.ajouter_des_mensurations), Modifier.testTag("addMeasurement"), icon = "plus", onClick = add)
    NoteText(stringResource(R.string.le_matin_au_meme_endroit_ruban_a), Modifier.padding(horizontal = 4.dp))
    if (entries.isNotEmpty()) MeasurementHistory(entries, delete)
}

@Composable
private fun MeasurementHistory(entries: List<MeasurementEntity>, delete: (String) -> Unit) = Column(Modifier.padding(top = 10.dp), Arrangement.spacedBy(8.dp)) {
    var isEditing by rememberSaveable { mutableStateOf(false) }
    SectionHead(stringResource(R.string.historique), size = 21) {
        TextAction(if (isEditing) stringResource(R.string.termine) else stringResource(R.string.modifier), Modifier.testTag("editMeasurements")) { isEditing = !isEditing }
    }
    RowCard {
        for (entry in entries) key(entry.id) {
            Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(2.dp)) {
                    Text(Format.capitalizedFirst(Format.day(entry.day)), style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
                    NoteText(Measure.entries.mapNotNull { m -> m.read(entry)?.let { m.label() to it } }.joinToString(" · ") { (label, value) -> "$label ${Format.number(value)}\u00A0cm" })
                }
                if (isEditing) RoundButton(stringResource(R.string.supprimer_1acf), "trash", Modifier.offset(x = 12.dp), RoundKind.CLEAR, tint = Theme.palette.tomatoInk) { delete(entry.id) }
            }
        }
    }
}

/** Mensurations du jour (`MeasurementSheet`) : silhouette à ceindre, une mesure à la fois ; seules les mesures réglées sont gardées. */
@Composable
fun MeasurementScreen(past: List<MeasurementEntity>, save: (MeasurementEntity) -> Unit, back: () -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    val focus = LocalFocusManager.current
    val close = LocalSheetClose.current ?: back
    val sorted = remember(past) { past.sortedByDescending { it.dayKey } }
    var at by rememberSaveable { mutableIntStateOf(0) }
    var inputs by rememberSaveable { mutableStateOf(List(Measure.entries.size) { "" }) }
    fun value(index: Int) = Format.parse(inputs[index])?.takeIf { it in 10.0..250.0 }
    fun set(text: String) { inputs = inputs.toMutableList().also { it[at] = text } }
    val current = Measure.entries[at]
    // Mesure du jour, sinon la dernière connue en grisé.
    val shown = value(at) ?: sorted.firstNotNullOfOrNull(current.read) ?: current.typical
    fun nudge(delta: Double) {
        focus.clearFocus()
        set(Format.input((Math.rint((shown + delta) * 2) / 2).coerceIn(10.0, 250.0)))
        Haptics.tick(view)
    }
    fun select(index: Int) { focus.clearFocus(); at = index; Haptics.tick(view) }
    SheetPage(stringResource(R.string.mensurations), subtitle = stringResource(R.string.remplis_seulement_ce_que_tu_mesures), closeLabel = stringResource(R.string.annuler), footer = {
        MarketButton(stringResource(R.string.enregistrer), Modifier.testTag("saveMeasurement"), enabled = inputs.indices.any { value(it) != null }) {
            Haptics.confirm(view)
            save(MeasurementEntity(dayKey = LocalDate.now().key, waistCm = value(0), hipsCm = value(1), chestCm = value(2), armCm = value(3), thighCm = value(4)))
            close()
        }
    }) {
        Box(Modifier.fillMaxWidth().height(230.dp).clip(RoundedCornerShape(26.dp)).background(p.budget.soft), contentAlignment = Alignment.TopCenter) {
            Silhouette(current, Measure.entries.filterIndexed { index, _ -> value(index) != null }.toSet()) { select(it.ordinal) }
        }
        CapFont(1.3f) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                StepRound("minus", stringResource(R.string.moins)) { nudge(-0.5) }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    val style = Type.display(46).copy(color = p.ink, textAlign = TextAlign.Center)
                    Text(current.label(), style = Type.sub(FontWeight.SemiBold), color = p.muted, textAlign = TextAlign.Center)
                    Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                        PlainField(
                            inputs[at], { text -> set(text.filter { it.isDigit() || it == ',' || it == '.' }.take(5)) }, Format.number(shown),
                            Modifier.alignByBaseline().width(numberWidth(inputs[at].ifEmpty { Format.number(shown) }, style)).testTag("measureValue"), style, number = true, label = current.label(),
                        )
                        Text("cm", Modifier.alignByBaseline(), style = Type.display(21, FontWeight.Bold), color = p.muted)
                    }
                }
                StepRound("plus", stringResource(R.string.plus)) { nudge(0.5) }
            }
        }
        Wrap {
            for (measure in Measure.entries) Chip(measure.label(), measure == current, Modifier.testTag("measure-${measure.ordinal}"), icon = if (value(measure.ordinal) == null) null else "check", inset = true) { select(measure.ordinal) }
        }
    }
}

@Composable
private fun StepRound(icon: String, label: String, onClick: () -> Unit) =
    Box(Modifier.size(58.dp).repeatingTap(label, onClick = onClick).cardBackground(29.dp), contentAlignment = Alignment.Center) { Ico(icon, 22.dp, tint = Theme.palette.ink) }

/** Ruban d'une mesure sur la silhouette de 180 × 230 : largeur, décalage du milieu, hauteur. */
private class Band(val measure: Measure, val width: Float, val x: Float, val y: Float)

private val bands = listOf(
    Band(Measure.CHEST, 88f, 0f, 88f), Band(Measure.ARM, 26f, -59f, 108f), Band(Measure.WAIST, 72f, 0f, 124f), Band(Measure.HIPS, 86f, 0f, 152f), Band(Measure.THIGH, 38f, -23f, 186f),
)

/** Silhouette et rubans : le ruban de la mesure en cours est rouge ; toucher un ruban la choisit. */
@Composable
private fun Silhouette(current: Measure, done: Set<Measure>, select: (Measure) -> Unit) {
    val p = Theme.palette
    val pick by rememberUpdatedState(select)
    Canvas(Modifier.size(180.dp, 230.dp).pointerInput(Unit) {
        detectTapGestures { at ->
            val x = at.x.toDp().value - 90
            val y = at.y.toDp().value
            bands.filter { kotlin.math.abs(x - it.x) <= it.width / 2 + 14 && kotlin.math.abs(y - it.y - 5) <= 20 }.minByOrNull { kotlin.math.abs(y - it.y - 5) }?.let { pick(it.measure) }
        }
    }) {
        scale(1.dp.toPx(), Offset.Zero) {
            drawCircle(p.card, 24f, Offset(90f, 42f))
            drawRoundRect(p.card, Offset(44f, 72f), Size(92f, 96f), CornerRadius(20f))
            // Bras écartés, jambes jusqu'au bas du cadre.
            for (side in listOf(-1, 1)) {
                rotate(-side * 7.45f, Offset(90f + side * 51, 78f)) { drawRoundRect(p.card, Offset(79f + side * 51, 78f), Size(22f, 92f), CornerRadius(11f)) }
                drawRect(p.card, Offset(if (side < 0) 45f else 93f, 150f), Size(42f, 90f))
            }
            for (band in bands) {
                val height = if (band.measure == current) 12f else 9f
                drawRoundRect(
                    if (band.measure == current) p.accent else if (band.measure in done) p.leaf.bar else p.carbs.bar,
                    Offset(90 + band.x - band.width / 2, band.y), Size(band.width, height), CornerRadius(height / 2),
                )
            }
        }
    }
}
