package app.shreddish.ui.share

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.FileProvider
import app.shreddish.R
import app.shreddish.core.Goal
import app.shreddish.core.MealType
import app.shreddish.core.MonthlyReport
import app.shreddish.core.ShoppingSummary
import app.shreddish.core.Totals
import app.shreddish.data.DayWithMeals
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.Text
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.ShreddishTheme
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import java.io.File
import java.time.LocalDate
import kotlin.math.abs
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

/**
 * Cartes partageables au format story 9:16 (spec 017, FR-1718 ; `ShareCards.swift`), sans donnée sensible par défaut. Toujours en clair et
 * à la même taille de texte : même rendu quel que soit le réglage du téléphone.
 */
private val CARD_W = 360.dp
private val CARD_H = 640.dp

/** Échelle de l'aperçu dans la feuille de partage. */
private const val PREVIEW = 0.62f

/** Fond de couleur, titre sur deux lignes, contenu centré, signature et dates. */
@Composable
private fun StoryCard(title: String, subtitle: String, tint: Tint, dates: String, content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.size(CARD_W, CARD_H).background(tint.soft).padding(start = 24.dp, end = 24.dp, top = 30.dp, bottom = 24.dp)) {
        FitText(title, Type.display(38), color = Theme.palette.ink, minScale = 0.6f)
        FitText(subtitle, Type.display(38), color = tint.ink, minScale = 0.6f)
        Column(Modifier.weight(1f).fillMaxWidth(), Arrangement.spacedBy(16.dp, Alignment.CenterVertically), content = content)
        Row {
            Text("Shreddish", Modifier.weight(1f).alignByBaseline(), style = Type.display(19), color = tint.ink)
            Text(dates, Modifier.alignByBaseline(), style = Type.note(), color = tint.ink)
        }
    }

/** Montant ou quantité en gros, libellé dessous. */
@Composable
private fun StoryFigure(value: String, label: String, color: Color, modifier: Modifier = Modifier) = Column(modifier) {
    FitText(value, Type.display(32), color = Theme.palette.ink, minScale = 0.7f)
    FitText(label, Type.sub(FontWeight.SemiBold), color = color, minScale = 0.7f)
}

/** Suite de « Ma semaine » ou « 30 jours », selon l'objectif. */
@Composable
private fun storyLine(goal: Goal?) = stringResource(when (goal) { Goal.BULK -> R.string.de_prise_de_masse; Goal.RECOMP -> R.string.de_recomposition; Goal.MAINTAIN -> R.string.de_maintien; else -> R.string.de_seche })

// MARK: Semaine

/** Déclinaisons de la carte semaine, chacune centrée sur une métrique. */
enum class WeekCardStyle { MENU, MACROS, BUDGET }

/** « Ma semaine », à poster telle quelle. `summary` : courses de la semaine, tous les repas, en euros France ; `budget` : budget de la période, devise locale. */
@Composable
fun WeekShareCard(plan: PlanWithDays, summary: ShoppingSummary, budget: Double, goal: Goal, style: WeekCardStyle) {
    val dates = if (plan.days.isEmpty()) "" else Format.shortRange(plan.days.first().day.day, plan.days.last().day.day)
    when (style) {
        WeekCardStyle.MENU -> MenuCard(plan, goal, dates)
        WeekCardStyle.MACROS -> MacrosCard(plan.days, plan.plan.targets?.targetKcal?.toDouble() ?: 0.0, dates)
        WeekCardStyle.BUDGET -> BudgetCard(plan, summary, budget, dates)
    }
}

@Composable
private fun MenuCard(plan: PlanWithDays, goal: Goal, dates: String) = StoryCard(stringResource(R.string.ma_semaine), storyLine(goal), Theme.palette.leaf, dates) {
    val leaf = Theme.palette.leaf
    val count = plan.days.sumOf { it.meals.size }
    val figures = buildList {
        add(pluralStringResource(R.plurals.repas_f580, count, count))
        plan.plan.targets?.let { add(Format.kcal(it.targetKcal.toDouble())); add(stringResource(R.string.g_de_proteines, it.proteinG)) }
    }
    FitText(figures.joinToString(" · "), Type.sub(FontWeight.SemiBold), color = leaf.ink, minScale = 0.7f)
    MarketCard(padding = 0.dp, corner = 28.dp) {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 4.dp)) {
            plan.days.forEachIndexed { index, day ->
                if (index > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(Theme.palette.line))
                // Jour et son plat principal (déjeuner, sinon dîner).
                val main = day.meals.firstOrNull { it.type == MealType.LUNCH } ?: day.meals.firstOrNull { it.type == MealType.DINNER } ?: day.meals.firstOrNull()
                Row(Modifier.fillMaxWidth().height(47.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Text(Format.capitalizedFirst(Format.weekdayShort(day.day.day).take(3)), Modifier.width(38.dp), style = Type.display(16), color = leaf.ink, maxLines = 1)
                    FoodImage(main?.arts(1)?.firstOrNull() ?: "plat", 34.dp)
                    Text(main?.name ?: "—", Modifier.weight(1f), style = Type.sub(FontWeight.SemiBold).copy(fontSize = 14.sp, lineHeight = 17.sp), color = Theme.palette.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}

@Composable
private fun MacrosCard(days: List<DayWithMeals>, target: Double, dates: String) {
    val count = maxOf(days.size, 1).toDouble()
    val totals = days.map { it.plannedTotals }
    val grams = listOf(totals.sumOf { it.proteinG } / count, totals.sumOf { it.carbsG } / count, totals.sumOf { it.fatG } / count)
    val onTarget = totals.count { target > 0 && abs(it.kcal / target - 1) <= Totals.OFF_TARGET_THRESHOLD }
    val p = Theme.palette
    StoryCard(Format.kcal(totals.sumOf { it.kcal } / count), stringResource(R.string.par_jour_156b), p.budget, dates) {
        MacroDonut(listOf(grams[0] * 4, grams[1] * 4, grams[2] * 9), Modifier.align(Alignment.CenterHorizontally))
        Row(Modifier.fillMaxWidth().padding(top = 14.dp), Arrangement.SpaceBetween) {
            for ((index, macro) in listOf(stringResource(R.string.proteines_3171) to p.protein, stringResource(R.string.glucides_5e60) to p.carbs, stringResource(R.string.lipides_ad09) to p.fat).withIndex()) Column {
                Text(macro.first, style = Type.note(FontWeight.Bold), color = macro.second.ink)
                Text(Format.grams(grams[index]), style = Type.display(27), color = p.ink)
            }
        }
        if (target > 0) Text(pluralStringResource(R.plurals.jours_sur_dans_la_cible, onTarget, onTarget, days.size), style = Type.sub(FontWeight.SemiBold), color = p.ink)
    }
}

/** Assiette en anneau : part de chaque macro dans l'énergie, balance au centre. */
@Composable
private fun MacroDonut(energy: List<Double>, modifier: Modifier) {
    val p = Theme.palette
    val sum = energy.sum().coerceAtLeast(1.0)
    Box(modifier.size(262.dp).floatingBackground(131.dp), contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val line = 38.dp.toPx()
            val inset = 37.dp.toPx()
            var start = 0.0
            listOf(p.protein.bar, p.carbs.bar, p.fat.bar).forEachIndexed { index, color ->
                val share = energy[index] / sum
                if (share > 0.008) drawArc(color, ((start + 0.004) * 360 - 90).toFloat(), ((share - 0.008) * 360).toFloat(), false, Offset(inset, inset), Size(size.width - inset * 2, size.height - inset * 2), style = Stroke(line))
                start += share
            }
        }
        FoodImage("balance", 82.dp)
    }
}

@Composable
private fun BudgetCard(plan: PlanWithDays, summary: ShoppingSummary, budget: Double, dates: String) {
    val level = Format.level
    val total = level.local(summary.checkoutEur)
    val count = plan.days.sumOf { it.meals.size }
    val p = Theme.palette
    StoryCard(Format.money(total, whole = true), pluralStringResource(R.plurals.pour_repas, count, count), p.action, dates) {
        Column(Modifier.fillMaxWidth().receiptPaper()) {
            BudgetLine(stringResource(R.string.repas_de_la_semaine), "pates", level.local(summary.weekCostEur))
            DashedLine()
            BudgetLine(stringResource(R.string.en_reserve), "bocal", level.local(minOf(summary.keptEur, summary.checkoutEur)))
            DashedLine()
            Row(Modifier.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.total_estime), Modifier.weight(1f), style = Type.display(19, FontWeight.Bold), color = p.ink)
                Text(Format.money(total), style = Type.display(28), color = p.ink)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            StoryFigure(Format.money(total / maxOf(count, 1)), stringResource(R.string.par_repas_b810), p.action.ink, Modifier.weight(1f))
            StoryFigure(Format.money(total / maxOf(plan.days.size, 1)), stringResource(R.string.par_jour_156b), p.action.ink)
        }
        if (budget > 0 && total <= budget) Tag(stringResource(R.string.dans_le_budget_de_9b85, Format.money(budget, whole = true)), icon = "check", tint = p.leaf)
    }
}

@Composable
private fun BudgetLine(title: String, art: String, amount: Double) = Row(Modifier.fillMaxWidth().heightIn(min = 50.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    FoodImage(art, 34.dp)
    Text(title, Modifier.weight(1f), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.ink)
    Text(Format.money(amount), style = Type.display(18), color = Theme.palette.ink)
}

// MARK: Progrès

/** Photo de progrès et son jour, choisis par l'utilisateur. */
class ShareShot(val image: Bitmap, val day: LocalDate)

/**
 * Progrès des 30 derniers jours, photos avant / après seulement si l'utilisateur les ajoute. Sans donnée sensible par défaut (FR-1718) :
 * courbe sans kilos ; chiffres seulement si l'utilisateur le choisit.
 */
@Composable
fun ProgressShareCard(report: MonthlyReport, today: LocalDate, before: ShareShot?, after: ShareShot?, showNumbers: Boolean, goal: Goal? = null) =
    StoryCard(stringResource(R.string.t_30_jours), storyLine(goal), Theme.palette.leaf, Format.shortRange(today.minusDays(29), today)) {
        if (before != null && after != null) {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { Photo(before, -1.5f, Modifier.weight(1f)); Photo(after, 1.5f, Modifier.weight(1f)) }
            Curve(report, 66.dp)
        } else {
            Curve(report, if (showNumbers) 150.dp else 220.dp)
            if (showNumbers) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                report.weightChange?.let { Number("${Format.signed(it, 1)}\u00A0kg", stringResource(R.string.sur_la_balance), Modifier.weight(1f)) }
                report.waistChange?.let { Number("${Format.signed(it, 1)}\u00A0cm", stringResource(R.string.de_tour_de_taille), Modifier.weight(1f)) }
            } else if (report.curve.size >= 2) Text(stringResource(R.string.courbe_de_poids_30_jours_5c7a), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.leaf.ink)
        }
    }

@Composable
private fun Number(value: String, label: String, modifier: Modifier) = MarketCard(modifier, padding = 16.dp, spacing = 1.dp) {
    FitText(value, Type.display(28), color = Theme.palette.ink, minScale = 0.7f)
    FitText(label, Type.note(), color = Theme.palette.muted, minScale = 0.7f)
}

/** Courbe du poids sur 30 jours, sans axe ni valeur. */
@Composable
private fun Curve(report: MonthlyReport, height: Dp) {
    if (report.curve.size < 2) return
    val p = Theme.palette
    MarketCard {
        Canvas(Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 8.dp).height(height)) {
            val points = report.curve.map { Offset((it.x * size.width).toFloat(), ((1 - it.y) * size.height).toFloat()) }
            val path = Path().apply { moveTo(points[0].x, points[0].y); points.drop(1).forEach { lineTo(it.x, it.y) } }
            drawPath(path, p.leaf.bar, style = Stroke(6.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            drawCircle(p.card, 9.dp.toPx(), points.last())
            drawCircle(p.accent, 9.dp.toPx(), points.last(), style = Stroke(6.dp.toPx()))
        }
    }
}

@Composable
private fun Photo(shot: ShareShot, tilt: Float, modifier: Modifier) = Box(modifier.height(250.dp).rotate(tilt).clip(RoundedCornerShape(28.dp))) {
    Image(shot.image.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
    Tag(Format.shortDate(shot.day), Modifier.padding(10.dp), tint = Theme.palette.leaf)
}

// MARK: Ticket

/** Ticket de courses réel contre estimé, coût par repas : l'argument budget (FR-1718). Montants en devise locale ; `portions` : foyer en portions. */
@Composable
fun ReceiptShareCard(estimated: Double, paid: Double, budget: Double, verdict: String, meals: Int, portions: Double, dates: String) =
    StoryCard(stringResource(R.string.mes_courses), stringResource(R.string.de_la_semaine), Theme.palette.budget, dates) {
        val p = Theme.palette
        Column(Modifier.fillMaxWidth().receiptPaper()) {
            Row {
                Text(stringResource(R.string.estime_par_l_app), Modifier.weight(1f), style = Type.sub(), color = p.muted)
                Text(Format.money(estimated), style = Type.sub(FontWeight.Bold), color = p.ink)
            }
            DashedLine(Modifier.padding(vertical = 14.dp))
            Text(stringResource(R.string.paye_en_caisse), style = Type.sub(), color = p.muted)
            FitText(Format.money(paid), Type.display(54), color = p.ink, minScale = 0.6f)
            Text(verdict, Modifier.padding(top = 6.dp), style = Type.body(FontWeight.Bold), color = if (paid - estimated < 0.5) p.leaf.ink else p.tomatoInk)
            if (budget > 0) Text(
                if (paid <= budget) stringResource(R.string.dans_le_budget_de_8da6, Format.money(budget)) else stringResource(R.string.budget_prevu, Format.money(budget)), Modifier.padding(top = 2.dp), style = Type.note(), color = p.muted,
            )
        }
        if (meals > 0) Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
            FoodImage("panier", 76.dp)
            StoryFigure(Format.money(paid / (meals * maxOf(portions, 1.0))), pluralStringResource(R.plurals.par_repas_repas_planifies, meals, meals), p.budget.ink, Modifier.weight(1f))
        }
    }

// MARK: Feuille

/** Aperçu des cartes (à faire défiler s'il y en a plusieurs) et partage de l'image de celle affichée. */
@Composable
fun ShareCardSheet(title: String, cards: List<@Composable () -> Unit>, close: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val view = rememberHapticView()
    val pager = rememberPagerState { cards.size }
    val layers = remember { mutableStateMapOf<Int, GraphicsLayer>() }
    LaunchedEffect(pager) { snapshotFlow { pager.currentPage }.drop(1).collect { Haptics.tick(view) } }
    MarketSheet(close) {
        SheetPage(title, footer = {
            MarketButton(stringResource(R.string.partager), Modifier.testTag("shareCard"), icon = "share") {
                val layer = layers[pager.currentPage] ?: return@MarketButton
                scope.launch { shareImage(context, layer.toImageBitmap(), title) }
            }
        }) {
            BoxWithConstraints(Modifier.bleed().fillMaxWidth()) {
                HorizontalPager(
                    pager, Modifier.fillMaxWidth().height(CARD_H * PREVIEW + 40.dp), contentPadding = PaddingValues(horizontal = ((maxWidth - CARD_W * PREVIEW) / 2).coerceAtLeast(0.dp)),
                    pageSpacing = 14.dp, beyondViewportPageCount = cards.size,
                ) { page ->
                    val layer = rememberGraphicsLayer()
                    layers[page] = layer
                    Box(
                        Modifier.fillMaxSize().graphicsLayer {
                            val away = abs(pager.currentPage - page + pager.currentPageOffsetFraction).coerceAtMost(1f)
                            scaleX = 1 - 0.12f * away; scaleY = scaleX
                        }, contentAlignment = Alignment.Center,
                    ) {
                        // Carte à sa taille réelle (image partagée), montrée réduite.
                        Box(Modifier.size(CARD_W * PREVIEW, CARD_H * PREVIEW).floatingBackground(26.dp), contentAlignment = Alignment.Center) {
                            Box(
                                Modifier.requiredSize(CARD_W, CARD_H).graphicsLayer { scaleX = PREVIEW; scaleY = PREVIEW }.clip(RoundedCornerShape(40.dp))
                                    .drawWithContent { layer.record { this@drawWithContent.drawContent() }; drawLayer(layer) },
                            ) {
                                CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, 1f)) { ShreddishTheme(dark = false) { cards[page]() } }
                            }
                        }
                    }
                }
            }
            if (cards.size > 1) Row(Modifier.fillMaxWidth().clearAndSetSemantics {}, Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)) {
                repeat(cards.size) { index ->
                    val width by animateDpAsState(if (index == pager.currentPage) 24.dp else 8.dp, label = "dot")
                    Box(Modifier.size(width, 8.dp).background(if (index == pager.currentPage) Theme.palette.accent else Theme.palette.muted.copy(alpha = 0.4f), CircleShape))
                }
            }
        }
    }
}

/** Image enregistrée dans le cache de l'app puis proposée aux apps de partage. */
private fun shareImage(context: Context, image: ImageBitmap, title: String) {
    val dir = File(context.cacheDir, "shares").apply { mkdirs() }
    dir.listFiles()?.forEach { it.delete() }
    val file = File(dir, "shreddish-${System.currentTimeMillis()}.png")
    file.outputStream().use { image.asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it) }
    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
    val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    context.startActivity(Intent.createChooser(send, title))
}
