package app.shreddish.ui.profile

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.CalibrationOutcome
import app.shreddish.core.EnergyCalibration
import app.shreddish.core.EnergyEstimate
import app.shreddish.data.ProfileEntity
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type

/** État et réglages de la calibration par les pesées (`CalibrationView`, spec 002) : balance à fléau entre la formule et la dépense réelle. */
@Composable
fun CalibrationScreen(
    profile: ProfileEntity, outcome: CalibrationOutcome?, formula: Double?, setAuto: (Boolean) -> Unit, recalibrate: (Double) -> Unit, reset: () -> Unit, back: () -> Unit,
) = SubPage(stringResource(R.string.calibration), back, tint = Theme.palette.leaf, spacing = 16.dp) {
    val p = Theme.palette
    val view = rememberHapticView()
    Text(stringResource(R.string.l_app_compare_ce_que_tu_as), style = Type.sub(), color = p.muted)
    when (outcome) {
        is CalibrationOutcome.Estimate -> Estimated(outcome.estimate, formula)
        is CalibrationOutcome.InsufficientData -> Waiting(outcome.completeDays, outcome.weightSpanDays)
        is CalibrationOutcome.Implausible -> SoftCard(p.leaf) {
            BeamBalance(11f)
            Heading(stringResource(R.string.estimation_ecartee))
            Text(stringResource(R.string.depense_de_trop_loin_du_calcul_des, Format.kcal(outcome.observedTdee)), Modifier.fillMaxWidth(), style = Type.sub(), color = p.leaf.ink, textAlign = TextAlign.Center)
        }
        null -> NoticeCard(stringResource(R.string.profil_incomplet_c971), tint = p.neutral, icon = "info")
    }
    RowCard {
        SwitchRow(stringResource(R.string.ajuster_chaque_semaine), profile.autoCalibrate ?: true, Modifier.testTag("autoCalibration"), detail = stringResource(R.string.la_moitie_de_l_ecart_150_kcal), onChange = setAuto)
        ValueRow(stringResource(R.string.ajustement_actuel), Modifier.testTag("currentAdjustment")) {
            Text("${Format.signed(profile.tdeeAdjustmentKcal ?: 0.0)}\u00A0kcal", style = Type.display(19, FontWeight.Bold), color = p.ink)
        }
        profile.lastCalibrationAtMillis?.let {
            val day = java.time.Instant.ofEpochMilli(it).atZone(java.time.ZoneId.systemDefault()).toLocalDate()
            ValueRow(stringResource(R.string.dernier_ajustement)) { Text(Format.shortDate(day), style = Type.sub(), color = p.muted) }
        }
    }
    if (outcome is CalibrationOutcome.Estimate) MarketButton(stringResource(R.string.recalibrer_maintenant), Modifier.testTag("recalibrate"), icon = "refresh") {
        Haptics.confirm(view)
        recalibrate(outcome.estimate.observedTdee)
    }
    if (profile.tdeeAdjustmentKcal != null) MarketButton(stringResource(R.string.reinitialiser_l_ajustement), Modifier.testTag("resetCalibration"), kind = ButtonKind.Danger, onClick = reset)
    NoteText(stringResource(R.string.sur_les_4_dernieres_semaines_l_app), Modifier.padding(horizontal = 4.dp))
}

@Composable
private fun ValueRow(title: String, modifier: Modifier = Modifier, value: @Composable () -> Unit) = Box(modifier.heightIn(min = 54.dp).semantics(mergeDescendants = true) {}, contentAlignment = Alignment.CenterStart) {
    SpreadRow {
        Text(title, style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
        value()
    }
}

@Composable
private fun Heading(text: String) = Text(text, Modifier.fillMaxWidth().semantics { heading() }, style = Type.display(21, FontWeight.Bold), color = Theme.palette.ink, textAlign = TextAlign.Center)

@Composable
private fun Estimated(estimate: EnergyEstimate, formula: Double?) {
    val p = Theme.palette
    val gap = formula?.let { (estimate.observedTdee - it) / it } ?: 0.0
    SoftCard(p.leaf, spacing = 14.dp) {
        BeamBalance((-gap * 90).coerceIn(-11.0, 11.0).toFloat())
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            if (formula != null) {
                Side(stringResource(R.string.formule), formula, Modifier.weight(1f))
                Tag(Format.percent(gap, signed = true), tint = Tint(p.card, p.ink, p.ink))
            }
            Side(stringResource(R.string.depense_reelle), estimate.observedTdee, Modifier.weight(1f).testTag("observedTdee"))
        }
    }
    EvenRow(spacing = 10.dp) {
        Fact(Format.number(estimate.averageIntake, 0), stringResource(R.string.kcal_mangees))
        Fact("${Format.signed(estimate.weeklyChangeKg, 2)}\u00A0kg", stringResource(R.string.par_semaine_4e55))
        Fact(stringResource(R.string.j, estimate.completeDays), stringResource(R.string.complets))
    }
}

@Composable
private fun Side(title: String, kcal: Double, modifier: Modifier) = Column(modifier.semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally) {
    Text(title, style = Type.note(FontWeight.SemiBold), color = Theme.palette.leaf.ink, textAlign = TextAlign.Center)
    FitText(Format.number(kcal, 0), Type.display(27), color = Theme.palette.ink, minScale = 0.6f)
}

@Composable
private fun Fact(value: String, title: String) = Column(
    Modifier.cardBackground(24.dp).padding(12.dp).fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(1.dp), Alignment.CenterHorizontally,
) {
    FitText(value, Type.display(21), color = Theme.palette.ink, minScale = 0.6f)
    NoteText(title, align = TextAlign.Center)
}

@Composable
private fun Waiting(days: Int, span: Int) {
    SoftCard(Theme.palette.leaf, spacing = 14.dp) {
        BeamBalance(0f)
        Heading(stringResource(R.string.encore_un_peu_de_donnees))
        EvenRow(spacing = 16.dp) {
            Progress(days, EnergyCalibration.REQUIRED_COMPLETE_DAYS, stringResource(R.string.jours_de_journal_complets_5f65))
            Progress(span, EnergyCalibration.REQUIRED_WEIGHT_SPAN_DAYS, stringResource(R.string.jours_couverts_par_les_pesees_bbed))
        }
    }
    NoteText(stringResource(R.string.coche_tous_tes_repas_et_pese_toi), Modifier.padding(horizontal = 4.dp))
}

@Composable
private fun Progress(value: Int, total: Int, title: String) = Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
    val p = Theme.palette
    Box(contentAlignment = Alignment.Center) {
        MarketRing(minOf(value, total).toDouble() / total, side = 96.dp, line = 10.dp, track = p.leaf.ink.copy(alpha = 0.18f))
        CapFont(1.25f) { Text("${minOf(value, total)}/$total", style = Type.display(21), color = p.ink) }
    }
    Text(title, style = Type.note(FontWeight.SemiBold), color = p.leaf.ink, textAlign = TextAlign.Center)
}

/** Balance à fléau : penche vers le côté le plus lourd (positif : à droite). */
@Composable
fun BeamBalance(tilt: Float, modifier: Modifier = Modifier) {
    val p = Theme.palette
    val reduce = reduceMotion()
    var isShown by remember { mutableStateOf(reduce) }
    LaunchedEffect(Unit) { isShown = true }
    val angle by animateFloatAsState(if (isShown) tilt else 0f, if (reduce) snap() else spring(dampingRatio = 0.4f, stiffness = 32f), label = "beam")
    Box(modifier.fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
        Canvas(Modifier.size(280.dp, 138.dp)) {
            val ink = p.leaf.ink
            val middle = size.width / 2
            fun bar(x: Float, y: Float, width: Float, height: Float) =
                drawRoundRect(ink, Offset(x, y), Size(width, height), CornerRadius(minOf(width, height) / 2))
            bar(middle - 4.5.dp.toPx(), 20.dp.toPx(), 9.dp.toPx(), 112.dp.toPx())
            bar(middle - 46.dp.toPx(), 126.dp.toPx(), 92.dp.toPx(), 8.dp.toPx())
            rotate(angle, Offset(middle, 20.5.dp.toPx())) {
                bar(middle - 108.dp.toPx(), 16.dp.toPx(), 216.dp.toPx(), 9.dp.toPx())
                for (side in listOf(-1, 1)) {
                    val x = middle + side * 107.dp.toPx()
                    val y = 20.dp.toPx()
                    // Les plateaux restent d'aplomb.
                    rotate(-angle * 0.7f, Offset(x, y)) {
                        val chains = Path().apply { moveTo(x - 26.dp.toPx(), y + 60.dp.toPx()); lineTo(x, y); lineTo(x + 26.dp.toPx(), y + 60.dp.toPx()) }
                        drawPath(chains, ink, style = Stroke(2.5.dp.toPx(), join = StrokeJoin.Round))
                        val round = CornerRadius(28.dp.toPx(), 26.dp.toPx())
                        val bowl = Path().apply {
                            addRoundRect(RoundRect(Rect(x - 33.dp.toPx(), y + 60.dp.toPx(), x + 33.dp.toPx(), y + 86.dp.toPx()), CornerRadius.Zero, CornerRadius.Zero, round, round))
                        }
                        drawPath(bowl, p.accent)
                    }
                }
            }
            drawCircle(p.card, 12.5.dp.toPx(), Offset(middle, 20.5.dp.toPx()))
            drawCircle(ink, 10.dp.toPx(), Offset(middle, 20.5.dp.toPx()), style = Stroke(5.dp.toPx()))
        }
    }
}
