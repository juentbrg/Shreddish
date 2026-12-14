package app.shreddish.ui.share

import androidx.compose.material.icons.outlined.IosShare
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Restaurant
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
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
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.FileProvider
import app.shreddish.R
import app.shreddish.core.Goal
import app.shreddish.core.MealType
import app.shreddish.core.MonthlyReport
import app.shreddish.core.Totals
import app.shreddish.data.DayWithMeals
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.Format
import app.shreddish.ui.PillButton
import app.shreddish.ui.theme.Display
import app.shreddish.ui.theme.LightPalette
import app.shreddish.ui.theme.ShreddishTheme
import app.shreddish.ui.theme.Theme
import kotlinx.coroutines.launch
import java.io.File
import kotlin.math.abs

/** Cartes partageables au format story 9:16 (spec 017, FR-1718), sans donnée sensible par défaut (`ShareCards.swift`). */
private val CARD_W = 360.dp
private val CARD_H = 640.dp

/** Couleurs fixes des cartes story (même rendu en mode clair ou sombre). */
private object Story {
    val night = Color(0xFF14201A)
    val paper = Color(0xFFFFF8F0)
    val tomato = Color(0xFFEE6A3C)
    val wheat = Color(0xFFF3C76A)
    val sage = Color(0xFF8ED1A8)
    val sky = Color(0xFF8DB8E8)
    val glass = Color.White.copy(alpha = 0.08f)
}

private fun display(size: Int, color: Color, weight: FontWeight = FontWeight.ExtraBold) =
    TextStyle(fontFamily = app.shreddish.ui.theme.displayAt(size), fontWeight = weight, fontSize = size.sp, lineHeight = (size * 1.1).sp, color = color)

/** DM Sans comme le reste de l'app (sans famille : Roboto du système). */
private fun text(size: Int, color: Color, weight: FontWeight = FontWeight.SemiBold) =
    TextStyle(fontFamily = app.shreddish.ui.theme.Text, fontSize = size.sp, fontWeight = weight, color = color)

/** Aperçu des cartes (à faire défiler s'il y en a plusieurs) et partage de l'image de celle affichée. */
@Composable
fun ShareCardDialog(title: String, cards: List<@Composable () -> Unit>, close: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val pager = rememberPagerState { cards.size }
    val layers = remember { mutableStateMapOf<Int, GraphicsLayer>() }
    // Feuille pleine hauteur (`ShareCardSheet` iOS) : « Fermer », titre, cartes à faire défiler, bouton Partager.
    Dialog(onDismissRequest = close, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
      app.shreddish.ui.SheetContainer(app.shreddish.ui.SheetDetent.LARGE, dismiss = close) {
        val closeSheet = app.shreddish.ui.LocalSheetClose.current ?: close
        Column(Modifier.fillMaxSize().padding(bottom = 20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
          Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.fillMaxWidth().height(56.dp).padding(horizontal = 16.dp)) {
                app.shreddish.ui.ToolbarTextButton(onClick = closeSheet, modifier = Modifier.align(Alignment.CenterStart).testTag("closeShare")) {
                    Text(stringResource(R.string.fermer), style = androidx.compose.material3.MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
                }
                Text(title, Modifier.align(Alignment.Center), style = androidx.compose.material3.MaterialTheme.typography.titleMedium.copy(fontFamily = app.shreddish.ui.theme.displayAt(18)), fontWeight = FontWeight.Bold, color = Theme.palette.ink)
            }
            Spacer(Modifier.height(24.dp))
            HorizontalPager(pager, Modifier.fillMaxWidth().weight(1f)) { page ->
                androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    val layer = rememberGraphicsLayer()
                    layers[page] = layer
                    // Carte à sa taille réelle (image partagée), montrée réduite à la place disponible.
                    val k = minOf(0.8f, (maxHeight / CARD_H) * 0.96f)
                    Box(Modifier.size(CARD_W * k, CARD_H * k), contentAlignment = Alignment.Center) {
                        Box(
                            Modifier.requiredSize(CARD_W, CARD_H).graphicsLayer { scaleX = k; scaleY = k }
                                .clip(RoundedCornerShape(24.dp))
                                .drawWithContent { layer.record { this@drawWithContent.drawContent() }; drawLayer(layer) },
                        ) { ShreddishTheme(dark = false) { cards[page]() } }
                    }
                }
            }
            if (cards.size > 1) {
                Row(Modifier.padding(vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    repeat(cards.size) { i ->
                        Box(Modifier.size(if (i == pager.currentPage) 22.dp else 8.dp, 8.dp).background(if (i == pager.currentPage) Theme.palette.accent else Theme.palette.line, CircleShape))
                    }
                }
            }
          }
            PillButton(stringResource(R.string.partager), Modifier.padding(horizontal = 20.dp).testTag("shareCard"), icon = Icons.Outlined.IosShare) {
                val layer = layers[pager.currentPage] ?: return@PillButton
                scope.launch { shareImage(context, layer.toImageBitmap(), title) }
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

/** Déclinaisons de la carte semaine, chacune centrée sur une métrique. */
enum class WeekCardStyle { MENU, MACROS, BUDGET }

/**
 * « Ma semaine » : carte story à poster telle quelle. `cost` : courses de la semaine, tous les repas, en euros France ;
 * `budget` : budget de la période, devise locale.
 */
@Composable
fun WeekShareCard(plan: PlanWithDays, cost: Double, budget: Double, goal: Goal, style: WeekCardStyle) {
    val days = plan.days
    val meals = days.flatMap { it.meals }
    val targets = plan.plan.targets
    val glow = when (style) { WeekCardStyle.MACROS -> Story.sky; WeekCardStyle.BUDGET -> Story.wheat; WeekCardStyle.MENU -> Story.tomato }
    Column(
        Modifier.fillMaxSize().background(Story.night).drawWithContent {
            drawRect(Brush.radialGradient(listOf(glow.copy(alpha = 0.55f), Color.Transparent), center = Offset(size.width, 0f), radius = 320.dp.toPx()))
            drawRect(Brush.radialGradient(listOf(Story.sage.copy(alpha = 0.28f), Color.Transparent), center = Offset(0f, size.height), radius = 360.dp.toPx()))
            drawContent()
        }.padding(horizontal = 24.dp, vertical = 20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(22.dp).background(Story.tomato, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.Outlined.Restaurant, null, tint = Story.night, modifier = Modifier.size(13.dp))
            }
            Text("SHREDDISH", Modifier.padding(start = 6.dp).weight(1f), style = text(12, Story.paper, FontWeight.Black).copy(letterSpacing = 2.sp))
            if (days.isNotEmpty()) {
                val first = days.first().day.day
                val last = days.last().day.day
                Text("${Format.weekdayShort(first)} ${first.dayOfMonth} → ${Format.weekdayShort(last)} ${last.dayOfMonth}".uppercase(), style = text(11, Story.paper.copy(alpha = 0.7f), FontWeight.Bold).copy(letterSpacing = 1.sp))
            }
        }
        Column {
            Text(stringResource(R.string.ma_semaine), style = display(40, Story.paper), maxLines = 1)
            Text(
                stringResource(when (goal) { Goal.CUT -> R.string.de_seche; Goal.BULK -> R.string.de_prise_de_masse; Goal.RECOMP -> R.string.de_recomposition }),
                style = display(40, Story.wheat).copy(brush = Brush.horizontalGradient(listOf(Story.wheat, Story.tomato))), maxLines = 1, softWrap = false,
            )
        }
        when (style) {
            WeekCardStyle.MENU -> {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    GlassStat("${meals.size}", stringResource(R.string.repas_e8a0))
                    if (targets != null) {
                        GlassStat(Format.number(targets.targetKcal.toDouble(), 0), stringResource(R.string.kcal_jour))
                        GlassStat("${targets.proteinG}\u00A0g", stringResource(R.string.proteines_jour))
                    }
                }
                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) { days.forEach { DayRow(it) } }
                Spacer(Modifier.weight(1f))
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    CostFooter(cost, budget)
                    Signature()
                }
            }
            WeekCardStyle.MACROS -> {
                MacrosContent(days, targets?.targetKcal?.toDouble() ?: 0.0)
                Spacer(Modifier.weight(1f))
                Signature()
            }
            WeekCardStyle.BUDGET -> {
                BudgetContent(days, meals.size, cost, budget)
                Spacer(Modifier.weight(1f))
                Signature()
            }
        }
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.GlassStat(value: String, label: String) {
    Column(Modifier.weight(1f).background(Story.glass, RoundedCornerShape(16.dp)).padding(horizontal = 12.dp, vertical = 10.dp)) {
        Text(value, style = display(24, Story.paper), maxLines = 1)
        Text(label, style = text(11, Story.paper.copy(alpha = 0.65f)), maxLines = 1)
    }
}

/** Jour : pastille (jour, date) et plats principaux (déjeuner, dîner). */
@Composable
private fun DayRow(day: DayWithMeals) {
    val mains = day.meals.filter { it.type == MealType.LUNCH || it.type == MealType.DINNER }
    val names = (mains.ifEmpty { day.meals }).map { it.name }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(Modifier.size(36.dp).background(Story.glass, RoundedCornerShape(11.dp)), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
            Text(Format.weekdayShort(day.day.day).take(3).uppercase(), style = text(10, Story.tomato, FontWeight.Black))
            Text("${day.day.day.dayOfMonth}", style = display(15, Story.paper))
        }
        Column {
            Text(names.firstOrNull() ?: "", style = text(13, Story.paper, FontWeight.Bold).copy(lineHeight = 16.sp), maxLines = 1)
            if (names.size > 1) Text(names.drop(1).joinToString(" · "), style = text(11, Story.paper.copy(alpha = 0.65f), FontWeight.Normal).copy(lineHeight = 14.sp), maxLines = 1)
        }
    }
}

@Composable
private fun CostFooter(cost: Double, budget: Double) {
    val local = Format.level.local(cost)
    Row(Modifier.fillMaxWidth().background(Story.glass, RoundedCornerShape(18.dp)).padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(Format.cost(cost), style = display(22, Story.paper))
            Text(stringResource(R.string.de_courses_pour_la_semaine), style = text(11, Story.paper.copy(alpha = 0.65f)))
        }
        if (budget > 0 && local <= budget) Pill(stringResource(R.string.dans_le_budget), Story.sage)
    }
}

@Composable
private fun Signature() {
    Text(stringResource(R.string.planifie_avec_shreddish), Modifier.fillMaxWidth(), style = text(11, Story.paper.copy(alpha = 0.5f)), textAlign = TextAlign.Center)
}

@Composable
private fun Pill(label: String, color: Color) {
    Row(Modifier.background(color, RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Outlined.Check, null, tint = Story.night, modifier = Modifier.size(14.dp))
        Text(label, Modifier.padding(start = 4.dp), style = text(12, Story.night, FontWeight.Bold))
    }
}

@Composable
private fun MacrosContent(days: List<DayWithMeals>, target: Double) {
    val count = maxOf(days.size, 1).toDouble()
    val kcal = days.sumOf { it.plannedTotals.kcal } / count
    val protein = days.sumOf { it.plannedTotals.proteinG } / count
    val carbs = days.sumOf { it.plannedTotals.carbsG } / count
    val fat = days.sumOf { it.plannedTotals.fatG } / count
    val energy = maxOf(protein * 4 + carbs * 4 + fat * 9, 1.0)
    val onTarget = days.count { target > 0 && abs(it.plannedTotals.kcal / target - 1) <= Totals.OFF_TARGET_THRESHOLD }
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column {
            Text(Format.number(kcal, 0), style = display(64, Story.paper))
            Text(stringResource(R.string.kcal_par_jour_en_moyenne), style = text(13, Story.paper.copy(alpha = 0.65f)))
        }
        Canvas(Modifier.fillMaxWidth().height(10.dp)) {
            val gap = 3.dp.toPx()
            val w = size.width - 2 * gap
            var x = 0f
            for ((share, color) in listOf(protein * 4 / energy to Story.tomato, carbs * 4 / energy to Story.wheat, fat * 9 / energy to Story.sky)) {
                val part = (w * share).toFloat()
                drawRoundRect(color, Offset(x, 0f), Size(part, size.height), CornerRadius(size.height / 2))
                x += part + gap
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            MacroStat(Format.grams(protein), stringResource(R.string.proteines_9a53), Story.tomato)
            MacroStat(Format.grams(carbs), stringResource(R.string.glucides_0b64), Story.wheat)
            MacroStat(Format.grams(fat), stringResource(R.string.lipides_da2a), Story.sky)
        }
        DayBars(days.map { it.plannedTotals.kcal }, target, days, Story.sky)
        if (target > 0) Pill(androidx.compose.ui.res.pluralStringResource(R.plurals.jours_sur_dans_la_cible, onTarget, onTarget, days.size), Story.sage)
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.MacroStat(value: String, label: String, color: Color) {
    Column(Modifier.weight(1f).background(Story.glass, RoundedCornerShape(16.dp)).padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Box(Modifier.size(8.dp).background(color, CircleShape))
        Text(value, style = display(22, Story.paper), maxLines = 1)
        Text(label, style = text(11, Story.paper.copy(alpha = 0.65f)), maxLines = 1)
    }
}

@Composable
private fun BudgetContent(days: List<DayWithMeals>, mealCount: Int, cost: Double, budget: Double) {
    val level = Format.level
    val total = level.local(cost)
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column {
            Text(Format.money(total, whole = total >= 100), style = display(60, Story.paper), maxLines = 1)
            Text(pluralStringResource(R.plurals.de_courses_pour_repas, mealCount, mealCount), style = text(13, Story.paper.copy(alpha = 0.65f)))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            GlassStat(Format.money(if (mealCount == 0) 0.0 else total / mealCount), stringResource(R.string.par_repas))
            GlassStat(Format.money(if (days.isEmpty()) 0.0 else total / days.size), stringResource(R.string.par_jour_156b))
        }
        DayBars(days.map { level.local(it.plannedCostEur) }, 0.0, days, Story.wheat)
        if (budget > 0) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Canvas(Modifier.fillMaxWidth().height(10.dp)) {
                    val ceiling = maxOf(budget, total) * 1.05
                    val r = CornerRadius(size.height / 2)
                    drawRoundRect(Story.glass, cornerRadius = r)
                    drawRoundRect(if (total <= budget) Story.sage else Story.tomato, size = Size((size.width * total / ceiling).toFloat(), size.height), cornerRadius = r)
                    drawRect(Story.paper, Offset((size.width * budget / ceiling).toFloat() - 1, -4.dp.toPx()), Size(2.dp.toPx(), size.height + 8.dp.toPx()))
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.budget_655f, Format.money(budget, whole = true)), Modifier.weight(1f), style = text(12, Story.paper.copy(alpha = 0.7f)))
                    if (total <= budget) Pill(stringResource(R.string.dans_le_budget), Story.sage)
                }
            }
        }
    }
}

/** Une barre par jour, ligne de référence (cible) si fournie. */
@Composable
private fun DayBars(values: List<Double>, reference: Double, days: List<DayWithMeals>, color: Color) {
    val top = maxOf((values + reference).maxOrNull() ?: 1.0, 1.0) * 1.1
    Box(Modifier.fillMaxWidth().background(Story.glass, RoundedCornerShape(18.dp)).padding(12.dp)) {
        Row(Modifier.fillMaxWidth().height(118.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Bottom) {
            values.forEachIndexed { index, value ->
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Box(Modifier.fillMaxWidth().height(maxOf(6.0, 96 * value / top).dp).background(color.copy(alpha = 0.9f), RoundedCornerShape(6.dp)))
                    Text(Format.weekdayShort(days[index].day.day).take(1).uppercase(), style = text(11, Story.paper.copy(alpha = 0.6f), FontWeight.Black))
                }
            }
        }
        if (reference > 0) {
            Box(Modifier.matchParentSize(), contentAlignment = Alignment.BottomStart) {
                Box(Modifier.fillMaxWidth().padding(bottom = (20 + 96 * reference / top).dp).height(1.dp).background(Story.paper.copy(alpha = 0.5f)))
            }
        }
    }
}

/** Progrès des 30 derniers jours ; photos avant / après et chiffres seulement si l'utilisateur les choisit. */
@Composable
fun ProgressShareCard(report: MonthlyReport, before: Bitmap?, after: Bitmap?, showNumbers: Boolean, goal: app.shreddish.core.Goal? = null) {
    val p = LightPalette
    Column(Modifier.fillMaxSize().background(p.accent).padding(22.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        // Titre selon l'objectif, comme iOS.
        val title = when (goal) {
            app.shreddish.core.Goal.BULK -> R.string.t_30_jours_de_prise_de_masse
            app.shreddish.core.Goal.RECOMP -> R.string.t_30_jours_de_recomposition
            else -> R.string.t_30_jours_de_seche
        }
        Text(stringResource(title), style = display(30, p.onAccent))
        if (before != null && after != null) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Photo(before, stringResource(R.string.avant))
                Photo(after, stringResource(R.string.maintenant))
            }
        }
        if (report.curve.size >= 2) {
            Column(Modifier.fillMaxWidth().background(p.card, RoundedCornerShape(20.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.courbe_de_poids_30_jours), style = text(12, p.muted, FontWeight.Bold))
                Canvas(Modifier.fillMaxWidth().height(110.dp)) {
                    val points = report.curve.map { Offset((it.x * size.width).toFloat(), ((1 - it.y) * size.height).toFloat()) }
                    val path = Path().apply { moveTo(points[0].x, points[0].y); points.drop(1).forEach { lineTo(it.x, it.y) } }
                    drawPath(path, p.accent, style = Stroke(3.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
                    drawCircle(p.accent, 5.dp.toPx(), points.last())
                }
            }
        }
        Column(Modifier.fillMaxWidth().background(p.card, RoundedCornerShape(20.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (showNumbers) report.weightChange?.let { BigStat("${Format.signed(it, 1)}\u00A0kg", stringResource(R.string.sur_la_balance)) }
            if (showNumbers) report.waistChange?.let { BigStat("${Format.signed(it, 1)}\u00A0cm", stringResource(R.string.de_tour_de_taille)) }
            report.adherence?.let { BigStat("${Math.round(it * 100)}\u00A0%", stringResource(R.string.des_repas_suivis)) }
        }
        Spacer(Modifier.weight(1f))
        Watermark()
    }
}

@Composable
private fun BigStat(value: String, label: String) {
    val p = LightPalette
    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(value, style = display(28, p.ink))
        Text(label, Modifier.padding(bottom = 3.dp), style = text(15, p.muted, FontWeight.Normal))
    }
}

@Composable
private fun Photo(bitmap: Bitmap, label: String) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Image(bitmap.asImageBitmap(), null, Modifier.size(150.dp, 200.dp).clip(RoundedCornerShape(14.dp)), contentScale = ContentScale.Crop)
        Text(label, style = text(12, LightPalette.onAccent, FontWeight.Bold))
    }
}

@Composable
private fun Watermark() {
    Text("Shreddish", Modifier.fillMaxWidth(), style = display(16, LightPalette.onAccent.copy(alpha = 0.8f), FontWeight.Bold), textAlign = TextAlign.End)
}

/** Ticket réel contre estimé, coût par repas (montants en devise locale). */
@Composable
fun ReceiptShareCard(estimated: Double, paid: Double, budget: Double, verdict: String, meals: Int, portions: Double) {
    val p = LightPalette
    val difference = paid - estimated
    Column(Modifier.fillMaxSize().background(p.accent).padding(22.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(stringResource(R.string.mes_courses_de_seche), style = display(30, p.onAccent))
        Column(Modifier.fillMaxWidth().background(p.card, RoundedCornerShape(20.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            ReceiptRow(stringResource(R.string.estime_par_l_app), Format.money(estimated), muted = true)
            ReceiptRow(stringResource(R.string.paye_en_caisse), Format.money(paid), muted = false)
            HorizontalDivider(color = p.line)
            Text(verdict, style = text(17, if (difference <= 0) p.accent else p.tomatoInk, FontWeight.Bold))
            if (budget > 0) {
                Text(
                    stringResource(if (paid <= budget) R.string.dans_le_budget_de else R.string.budget_prevu, Format.money(budget)),
                    style = text(15, p.muted, FontWeight.Normal),
                )
            }
        }
        if (meals > 0) {
            Column {
                Text(Format.money(paid / (meals * maxOf(portions, 1.0))), style = display(56, p.onAccent))
                Text(pluralStringResource(R.plurals.par_repas_repas_planifies, meals, meals), style = text(15, p.onAccent.copy(alpha = 0.9f)))
            }
        }
        Spacer(Modifier.weight(1f))
        Watermark()
    }
}

@Composable
private fun ReceiptRow(label: String, value: String, muted: Boolean) {
    val p = LightPalette
    Row(verticalAlignment = Alignment.Bottom) {
        Text(label, Modifier.weight(1f), style = text(15, p.muted, FontWeight.Normal))
        Text(value, style = display(if (muted) 22 else 28, if (muted) p.muted else p.ink))
    }
}
