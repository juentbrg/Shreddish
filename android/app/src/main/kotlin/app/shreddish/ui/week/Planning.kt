package app.shreddish.ui.week

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitTouchSlopOrCancellation
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Aisle
import app.shreddish.core.FoodArt
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MeasureUnit
import app.shreddish.core.StockEntry
import app.shreddish.data.PlanWithDays
import app.shreddish.data.SavedRecipeEntity
import app.shreddish.data.key
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.RollingText
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import kotlinx.coroutines.launch
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters

/** Ingrédient à écouler saisi avant la génération (`PantryRow` iOS). */
data class PantryRow(
    val id: Long = System.nanoTime(),
    val name: String = "",
    val quantity: String = "",
    val unit: MeasureUnit = MeasureUnit.G,
    val foodCode: Int? = null,
    val pieceG: Double? = null,
    /** Proposé par l'application : coché ou décoché, jamais supprimé. */
    val isSuggested: Boolean = false,
    val isSelected: Boolean = true,
) {
    val ingredient: IngredientDTO?
        get() {
            val value = Format.parse(quantity.filter { !it.isWhitespace() && it != ' ' && it != ' ' }) ?: return null
            if (!isSelected || name.isBlank() || value <= 0) return null
            return IngredientDTO(name.trim(), value, unit.raw, Aisle.AUTRE, 0.0, pieceG = pieceG, foodCode = foodCode)
        }

    companion object {
        fun of(i: IngredientDTO) = PantryRow(
            name = i.name, quantity = Math.round(i.quantity).toString(), unit = i.measureUnit ?: MeasureUnit.G,
            foodCode = i.foodCode, pieceG = i.pieceG, isSuggested = true,
        )
    }
}

/** Lignes saisies gardées à la rotation. */
private val pantrySaver = androidx.compose.runtime.saveable.listSaver<List<PantryRow>, ArrayList<Any?>>(
    save = { rows -> rows.map { arrayListOf(it.id, it.name, it.quantity, it.unit.name, it.foodCode, it.pieceG, it.isSuggested, it.isSelected) } },
    restore = { rows ->
        rows.map { v ->
            PantryRow(v[0] as Long, v[1] as String, v[2] as String, MeasureUnit.valueOf(v[3] as String), v[4] as Int?, v[5] as Double?, v[6] as Boolean, v[7] as Boolean)
        }
    },
)

/** Calendrier limité à un intervalle de jours. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DayPickerDialog(value: LocalDate, from: LocalDate, to: LocalDate, close: () -> Unit, onChange: (LocalDate) -> Unit) {
    val utc = java.time.ZoneOffset.UTC
    val state = androidx.compose.material3.rememberDatePickerState(
        initialSelectedDateMillis = value.atStartOfDay(utc).toInstant().toEpochMilli(),
        selectableDates = object : androidx.compose.material3.SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long): Boolean {
                val day = java.time.Instant.ofEpochMilli(utcTimeMillis).atZone(utc).toLocalDate()
                return !day.isBefore(from) && !day.isAfter(to)
            }
        },
    )
    androidx.compose.material3.DatePickerDialog(
        onDismissRequest = close,
        confirmButton = {
            TextButton(onClick = {
                close()
                state.selectedDateMillis?.let { onChange(java.time.Instant.ofEpochMilli(it).atZone(utc).toLocalDate()) }
            }) { Text(stringResource(R.string.ok)) }
        },
        dismissButton = { TextButton(onClick = close) { Text(stringResource(R.string.annuler)) } },
    ) { androidx.compose.material3.DatePicker(state) }
}

/** « Des ingrédients à écouler ? » : restes proposés à cocher puis saisies libres (`PantryQuestion`). */
@Composable
fun PantryQuestion(hasPantry: Boolean, rows: List<PantryRow>, suggestions: List<IngredientDTO>, suggestionsTitle: String, onChange: (Boolean, List<PantryRow>) -> Unit) {
    fun update(row: PantryRow) = onChange(hasPantry, rows.map { if (it.id == row.id) row else it })
    Column(Modifier.animateContentSize(), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SwitchRow(stringResource(R.string.des_ingredients_a_ecouler), hasPantry, Modifier.testTag("hasPantry")) { on ->
            onChange(on, if (on && rows.isEmpty()) (if (suggestions.isEmpty()) listOf(PantryRow()) else suggestions.map(PantryRow::of)) else rows)
        }
        if (!hasPantry) return@Column
        NoteText(stringResource(R.string.restes_conserves_feculents_l_ia_s_en))
        val suggested = rows.filter { it.isSuggested }
        if (suggested.isNotEmpty()) {
            SectionHead(suggestionsTitle, size = 20)
            for (pair in suggested.chunked(2)) EvenRow(spacing = 10.dp) {
                for (row in pair) SuggestedPantryTile(row, ::update)
                if (pair.size == 1) Box(Modifier)
            }
        }
        for (row in rows.filter { !it.isSuggested }) CustomPantryRow(row, ::update) { onChange(true, rows.filter { it.id != row.id }) }
        MarketButton(stringResource(R.string.ajouter_un_ingredient), Modifier.testTag("addPantry"), icon = "plus", kind = ButtonKind.Card) { onChange(true, rows + PantryRow()) }
    }
}

@Composable
private fun PlainField(value: String, onChange: (String) -> Unit, placeholder: String, modifier: Modifier, style: androidx.compose.ui.text.TextStyle, number: Boolean = false, enabled: Boolean = true, label: String = placeholder) =
    BasicTextField(
        value, onChange, modifier.semantics { contentDescription = label }, enabled = enabled, singleLine = true, textStyle = style, cursorBrush = SolidColor(Theme.palette.accent),
        keyboardOptions = KeyboardOptions(keyboardType = if (number) KeyboardType.Decimal else KeyboardType.Text, capitalization = androidx.compose.ui.text.input.KeyboardCapitalization.Sentences),
        decorationBox = { inner ->
            Box(contentAlignment = if (style.textAlign == TextAlign.End) Alignment.CenterEnd else Alignment.CenterStart) {
                if (value.isEmpty()) Text(placeholder, style = style.copy(color = Theme.palette.muted.copy(alpha = 0.6f)), maxLines = 1)
                inner()
            }
        },
    )

@Composable
private fun CustomPantryRow(row: PantryRow, update: (PantryRow) -> Unit, remove: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    val style = Type.body().copy(color = Theme.palette.ink)
    val unit: @Composable (MeasureUnit) -> String = { if (it == MeasureUnit.PIECE) stringResource(R.string.piece_a25e) else it.raw }
    Row(
        Modifier.fillMaxWidth().cardBackground(27.dp).heightIn(min = 60.dp).padding(start = 12.dp, end = 4.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        FoodImage(remember(row.name) { FoodArt.match(row.name) } ?: "panier", 36.dp)
        PlainField(row.name, { update(row.copy(name = it)) }, stringResource(R.string.ingredient), Modifier.weight(1f).testTag("pantryName"), style)
        PlainField(row.quantity, { update(row.copy(quantity = it)) }, stringResource(R.string.qte), Modifier.width(56.dp).testTag("pantryQuantity"), style.copy(textAlign = TextAlign.End), number = true)
        Box {
            val hint = stringResource(R.string.unite)
            Row(Modifier.heightIn(min = 44.dp).tap(label = hint) { open = true }.padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(unit(row.unit), style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
                Ico("down", 16.dp, tint = Theme.palette.muted)
            }
            DropdownMenu(open, { open = false }) { for (option in MeasureUnit.entries) DropdownMenuItem({ Text(unit(option)) }, { open = false; update(row.copy(unit = option)) }) }
        }
        RoundButton(stringResource(R.string.retirer), "x", kind = RoundKind.CLEAR, tint = Theme.palette.muted, onClick = remove)
    }
}

/** Reste proposé : case à cocher, nom et quantité modifiable. Décoché, il reste en place, grisé. */
@Composable
private fun SuggestedPantryTile(row: PantryRow, update: (PantryRow) -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    // Teinte stable, tirée du nom.
    val tint = listOf(p.leaf, p.action, p.budget, p.fat, p.plum)[row.name.codePoints().toArray().fold(0) { a, c -> a + c } % 5]
    val fill by animateColorAsState(if (row.isSelected) tint.soft else p.card.copy(alpha = 0.6f), label = "tile")
    val quantity = stringResource(R.string.quantite_de, row.name)
    val name = app.shreddish.ui.FoodNames.label(row.name)
    Column(Modifier.graphicsLayer { alpha = if (row.isSelected) 1f else 0.7f }.background(fill, RoundedCornerShape(24.dp)).padding(14.dp)) {
        Column(
            Modifier.fillMaxWidth().semantics { selected = row.isSelected; contentDescription = name }.tap(pressed = 0.97f) { Haptics.tick(view); update(row.copy(isSelected = !row.isSelected)) }.testTag("pantrySuggestion"),
            Arrangement.spacedBy(8.dp),
        ) {
            Row {
                FoodImage(remember(row.name) { FoodArt.match(row.name) } ?: "panier", 48.dp)
                Box(Modifier.weight(1f))
                CheckCircle(row.isSelected)
            }
            Text(name, style = Type.body(FontWeight.SemiBold), color = p.ink)
        }
        Row(Modifier.heightIn(min = 36.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            val style = Type.body(FontWeight.Bold).copy(color = tint.ink)
            PlainField(row.quantity, { update(row.copy(quantity = it)) }, stringResource(R.string.qte), Modifier.width(androidx.compose.foundation.layout.IntrinsicSize.Min), style, number = true, enabled = row.isSelected, label = quantity)
            Text(if (row.unit == MeasureUnit.PIECE) stringResource(R.string.piece_a25e) else row.unit.raw, style = style)
        }
    }
}

/** Régénérer un jour, avec des ingrédients à écouler (`RegenerateDaySheet`). `day` : jour visé, une fois lu. */
@Composable
fun RegenerateDayScreen(suggestions: List<IngredientDTO>, start: (List<IngredientDTO>) -> Unit, day: LocalDate? = null) {
    var hasPantry by rememberSaveable { mutableStateOf(false) }
    var rows by rememberSaveable(stateSaver = pantrySaver) { mutableStateOf(emptyList<PantryRow>()) }
    SheetPage(
        day?.let { stringResource(R.string.regenerer_dd6a, Format.weekdayName(it)) } ?: stringResource(R.string.regenerer_la_journee), subtitle = stringResource(R.string.seule_cette_journee_change), closeLabel = stringResource(R.string.annuler),
        footer = {
            MarketButton(stringResource(R.string.regenerer_af5d), Modifier.testTag("confirmRegenerateDay"), icon = "refresh") { start(if (hasPantry) rows.mapNotNull { it.ingredient } else emptyList()) }
        },
    ) { PantryQuestion(hasPantry, rows, suggestions, stringResource(R.string.pas_manges_ces_derniers_jours)) { on, list -> hasPantry = on; rows = list } }
}

/** Raccourci de période ; `end` nul : 7 jours. */
private data class Shortcut(val title: String, val start: LocalDate, val end: LocalDate?)

/**
 * Période à planifier (`NewWeekSheet`) : jours choisis d'un glissement sur le calendrier (aujourd'hui à J+13, 1 à 7
 * jours), stock, recettes sauvegardées à replacer. Seuls les jours prévus de la période sont remplacés.
 */
@Composable
fun NewWeekScreen(
    today: LocalDate, active: List<PlanWithDays>, recipes: List<SavedRecipeEntity>,
    start: (LocalDate, Int, List<IngredientDTO>, List<SavedRecipeEntity>) -> Unit,
    /** Plafond hebdo du foyer (budget saisi par portion × portions, 2026-12-15), comparé au minimum du foyer. */
    budgetCeiling: Double = 0.0, minimum: suspend (Int) -> Double? = { null }, floorNote: suspend (Int) -> Double? = { null },
    offers: suspend (Int) -> Pair<Double, List<Pair<app.shreddish.core.BudgetHack, Double>>>? = { null },
    checkHack: suspend (String, Boolean) -> Unit = { _, _ -> },
    /** Stock de la période (début, fin) et ouverture de « Ton stock » (FR-2725). */
    stock: suspend (LocalDate, LocalDate) -> List<StockEntry> = { _, _ -> emptyList() },
    openStock: () -> Unit = {},
) {
    // Réponses aux astuces proposées : minimum et propositions recalculés (FR-2715).
    var hackAnswers by remember { mutableIntStateOf(0) }
    // Astuces proposées à l'ouverture, gardées tant que l'écran est ouvert : en cocher une ne retire pas les autres.
    var offered by remember { mutableStateOf<List<Pair<app.shreddish.core.BudgetHack, Double>>?>(null) }
    var checked by remember { mutableStateOf(emptySet<String>()) }
    val hackScope = rememberCoroutineScope()
    // Lendemain du dernier planning en cours, pour ne pas archiver la semaine en cours par erreur.
    val following = active.maxOfOrNull { it.endDay }?.plusDays(1)?.takeIf { it.isAfter(today) && !it.isAfter(today.plusDays(13)) }
    var startDay by rememberSaveable { mutableStateOf<Long?>(null) }
    var endDay by rememberSaveable { mutableStateOf<Long?>(null) }
    var picked by rememberSaveable { mutableStateOf<ArrayList<String>?>(null) }
    val chosen = startDay?.let(LocalDate::ofEpochDay) ?: following ?: today
    val end = endDay?.let(LocalDate::ofEpochDay)
    val lastDay = if (end != null && !end.isBefore(chosen) && !end.isAfter(chosen.plusDays(6))) end else chosen.plusDays(6)
    val dayCount = ChronoUnit.DAYS.between(chosen, lastDay).toInt() + 1
    val replaced = active.flatMap { it.days }.map { it.day.day }.filter { !it.isBefore(chosen) && !it.isAfter(lastDay) }
    fun next(day: DayOfWeek, after: LocalDate) = after.with(TemporalAdjusters.next(day))
    // Suite du planning en cours, aujourd'hui, demain, lundi prochain, puis fin le dimanche ou la veille du planning suivant.
    val shortcuts = buildList {
        following?.let { add(Shortcut(stringResource(R.string.suite_du_planning), it, null)) }
        for ((title, day) in listOf(stringResource(R.string.aujourd_hui_baca) to today, stringResource(R.string.demain) to today.plusDays(1), stringResource(R.string.lundi_prochain) to next(DayOfWeek.MONDAY, today))) {
            if (none { it.start == day }) add(Shortcut(title, day, null))
        }
        for ((title, day) in listOf(
            stringResource(R.string.jusqu_a_dimanche) to next(DayOfWeek.SUNDAY, chosen),
            stringResource(R.string.avant_le_planning_suivant) to active.map { it.plan.startDay }.filter { it.isAfter(chosen) }.minOrNull()?.minusDays(1),
        )) if (day != null && day.isAfter(chosen) && day.isBefore(chosen.plusDays(6)) && none { it.end == day }) add(Shortcut(title, chosen, day))
    }
    val chosenRecipes = picked?.toSet() ?: recipes.filter { it.isQueued }.map { it.id }.toSet()
    SheetPage(stringResource(R.string.planifier), subtitle = stringResource(R.string.glisse_sur_les_jours_a_remplir), closeLabel = stringResource(R.string.annuler), footer = {
        MarketButton(stringResource(R.string.generer), Modifier.testTag("startGeneration"), art = "toque") { start(chosen, dayCount, emptyList(), recipes.filter { it.id in chosenRecipes }) }
    }) {
        Column(Modifier.padding(horizontal = 4.dp), Arrangement.spacedBy(2.dp)) {
            RollingText(pluralStringResource(R.plurals.jours, dayCount, dayCount), Type.display(44).copy(color = Theme.palette.ink))
            Text(
                if (dayCount == 1) stringResource(R.string.le, Format.weekdayLong(chosen)) else stringResource(R.string.du_au, Format.weekdayLong(chosen), Format.weekdayLong(lastDay)),
                Modifier.testTag("periodSummary"), style = Type.sub(), color = Theme.palette.muted,
            )
        }
        RangeCalendar(today, active.flatMap { it.days }.map { it.day.dayKey }.toSet(), chosen, lastDay) { from, to -> startDay = from.toEpochDay(); endDay = to?.toEpochDay() }
        Wrap {
            for (item in shortcuts) Chip(item.title, item.start == chosen && (item.end ?: chosen.plusDays(6)) == lastDay, Modifier.testTag(if (item.end == null) "startDay" else "endDay")) {
                startDay = item.start.toEpochDay(); endDay = item.end?.toEpochDay()
            }
        }
        val effect = when (replaced.size) {
            0 -> stringResource(R.string.aucun_jour_prevu_remplace)
            1 -> stringResource(R.string.t_1_jour_prevu_remplace_les_autres_restent)
            else -> pluralStringResource(R.plurals.jours_prevus_remplaces_les_autres_restent, replaced.size, replaced.size)
        } + if (today in replaced) " " + stringResource(R.string.repas_deja_coches_aujourd_hui_gardes) else ""
        val ink = if (replaced.isEmpty()) Theme.palette.leaf.ink else Theme.palette.tomatoInk
        Row(Modifier.padding(horizontal = 4.dp).semantics(mergeDescendants = true) {}.testTag("periodEffect"), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Ico(if (replaced.isEmpty()) "check" else "alert", 18.dp, Modifier.padding(top = 1.dp), tint = ink)
            Text(effect, style = Type.sub(FontWeight.SemiBold), color = ink)
        }
        val floor by produceState<Double?>(null, dayCount, budgetCeiling, hackAnswers) { value = minimum(dayCount) }
        // Minimum de ce qui est mangé : le stock acheté ne compte pas comme un dépassement (FR-2723).
        val eaten by produceState<Double?>(null, dayCount, budgetCeiling, hackAnswers) { value = floorNote(dayCount) }
        // Budget serré (FR-2718) : astuces proposées ; sous le minimum, minimum montré aussi.
        val tight = floor?.let { app.shreddish.core.PlanHacks.isTight(budgetCeiling * dayCount / 7, it) } == true
        if (tight) eaten?.takeIf { budgetCeiling * dayCount / 7 < it }?.let { BudgetFloorNote(it) }
        if (tight && offered == null) LaunchedEffect(dayCount) { offered = offers(dayCount)?.let { (base, list) -> list.map { it.first to base - it.second } } ?: emptyList() }
        offered?.takeIf { tight || it.isNotEmpty() }?.let { list ->
            app.shreddish.ui.settings.HackOffers(list, checked) { id, on ->
                checked = if (on) checked + id else checked - id
                hackScope.launch { checkHack(id, on); hackAnswers++ }
            }
        }
        // Stock à la place des ingrédients à écouler (FR-2725) : utilisé en priorité, déduit des courses.
        val entries by produceState(emptyList<StockEntry>(), chosen, lastDay) { value = stock(chosen, lastDay) }
        PlanStockCard(entries, openStock)
        if (recipes.isNotEmpty()) RecipePicker(recipes, chosenRecipes) { picked = ArrayList(it) }
    }
}

private const val LAST_START = 13L

/**
 * Calendrier de 14 jours : un glissement choisit la période (7 jours au plus), un toucher son premier ou son dernier
 * jour ; point vert sur les jours déjà planifiés.
 */
@Composable
private fun RangeCalendar(today: LocalDate, planned: Set<Int>, start: LocalDate, end: LocalDate, choose: (LocalDate, LocalDate?) -> Unit) {
    val view = rememberHapticView()
    val pick by rememberUpdatedState(choose)
    LaunchedEffect(start, end) { Haptics.tick(view) }
    val rows = (maxOf(ChronoUnit.DAYS.between(today, end), LAST_START) / 7 + 1).toInt()
    // Jour touché : dernier jour s'il suit le premier de moins de 7 jours, sinon nouveau départ de 7 jours.
    fun tapDay(day: LocalDate) = if (day.isAfter(start) && !day.isAfter(start.plusDays(6)) && day != end) choose(start, day) else choose(day, if (day == start) day else null)
    CapFont(1.35f) {
        Column(Modifier.fillMaxWidth().cardBackground().padding(14.dp).testTag("rangeCalendar"), Arrangement.spacedBy(6.dp)) {
            Row(Modifier.clearAndSetSemantics {}) {
                for (column in 0L..6L) Text(Format.weekdayShort(today.plusDays(column)), Modifier.weight(1f), style = Type.note(), color = Theme.palette.muted, textAlign = TextAlign.Center, maxLines = 1)
            }
            Column(
                Modifier.pointerInput(today, rows) {
                    fun dayAt(point: Offset): LocalDate {
                        val column = (point.x / (size.width / 7f)).toInt().coerceIn(0, 6)
                        val row = (point.y / 54.dp.toPx()).toInt().coerceIn(0, rows - 1)
                        return today.plusDays(row * 7L + column)
                    }
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        val slop = awaitTouchSlopOrCancellation(down.id) { change, _ -> change.consume() } ?: return@awaitEachGesture
                        val from = dayAt(down.position)
                        fun select(to: LocalDate) {
                            val limit = today.plusDays(LAST_START)
                            val first = minOf(from, to, limit)
                            val last = minOf(maxOf(from, to), first.plusDays(6))
                            // Glissé vers l'arrière : la période finit là où le doigt est parti.
                            val begin = if (to.isBefore(from)) maxOf(first, minOf(from, limit).minusDays(6)) else first
                            pick(begin, maxOf(last, begin))
                        }
                        select(dayAt(slop.position))
                        drag(slop.id) { change -> select(dayAt(change.position)); change.consume() }
                    }
                },
                Arrangement.spacedBy(4.dp),
            ) {
                for (row in 0 until rows) Row {
                    for (column in 0..6) {
                        val day = today.plusDays(row * 7L + column)
                        val reachable = !day.isAfter(today.plusDays(LAST_START)) || (day.isAfter(start) && !day.isAfter(start.plusDays(6)))
                        RangeCell(day, !day.isBefore(start) && !day.isAfter(end), day == start || column == 0, day == end || column == 6, reachable, day.key in planned, Modifier.weight(1f).testTag("day-${row * 7 + column}")) { tapDay(day) }
                    }
                }
            }
        }
    }
}

@Composable
private fun RangeCell(day: LocalDate, isOn: Boolean, left: Boolean, right: Boolean, reachable: Boolean, planned: Boolean, modifier: Modifier, tap: () -> Unit) {
    val p = Theme.palette
    val spoken = Format.weekdayLong(day)
    val state = if (planned) stringResource(R.string.deja_planifie) else ""
    val ink = if (isOn) p.onAccent else if (reachable) p.ink else p.muted.copy(alpha = 0.4f)
    val l = if (left) 24.dp else 0.dp
    val r = if (right) 24.dp else 0.dp
    Column(
        modifier.height(50.dp).clearAndSetSemantics {
            contentDescription = spoken; stateDescription = state; selected = isOn
            if (reachable) onClick(label = null) { tap(); true }
        }.tap(reachable, pressed = 1f, onClick = tap).then(if (isOn) Modifier.background(p.accent, RoundedCornerShape(l, r, r, l)) else Modifier),
        Arrangement.spacedBy(2.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        Text("${day.dayOfMonth}", style = Type.display(19, FontWeight.Bold), color = ink)
        Box(Modifier.size(5.dp).then(if (planned) Modifier.background(if (isOn) p.onAccent else p.leaf.bar, CircleShape) else Modifier))
    }
}

/** Plafond sous le coût minimum estimé (spec 027, FR-2709). */
@Composable
fun BudgetFloorNote(minimum: Double) = NoticeCard(
    stringResource(R.string.budget_sous_le_minimum_estime_pour_tes, Format.money(minimum, whole = true)), Modifier.testTag("budgetFloorNote"), tint = Theme.palette.action, art = "ticket",
)

/** Stock proposé à l'IA avant de générer (`PlanStockCard` iOS, FR-2725) : articles, valeur, ouvre « Ton stock ». */
@Composable
private fun PlanStockCard(entries: List<StockEntry>, openStock: () -> Unit) {
    val prices = app.shreddish.core.PriceCatalog.shared
    val value = entries.sumOf { entry ->
        val id = app.shreddish.core.ShoppingListBuilder.lineKey(entry.ingredient)?.substringBefore("|") ?: return@sumOf 0.0
        val edible = prices.purchasedFood(id)?.second ?: 1.0
        val piece = entry.ingredient.measureUnit == MeasureUnit.PIECE
        prices.product(id)?.cost(if (piece || edible <= 0) entry.ingredient.quantity else entry.ingredient.quantity / edible) ?: 0.0
    }
    MarketRow(
        stringResource(R.string.ton_stock), Modifier.cardBackground().tap(pressed = 0.98f, onClick = openStock).padding(horizontal = 16.dp).testTag("planManageStock"),
        detail = if (entries.isEmpty()) stringResource(R.string.ajoute_ce_que_tu_as_deja_chez)
            else pluralStringResource(R.plurals.articles_deja_chez_toi_environ_l_ia, entries.size, entries.size, Format.cost(value)),
        leading = { FoodImage("bocal", 46.dp) },
    ) { RowChevron() }
}

/** Recettes sauvegardées à replacer : assiettes à cocher, à faire défiler (`RecipePicker`). */
@Composable
fun RecipePicker(recipes: List<SavedRecipeEntity>, picked: Set<String>, onChange: (Set<String>) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        SectionHead(stringResource(R.string.recettes_a_replacer)) { if (picked.isNotEmpty()) Tag(pluralStringResource(R.plurals.choisies, picked.size, picked.size), tint = Theme.palette.action) }
        NoteText(stringResource(R.string.l_ia_les_place_dans_la_semaine), Modifier.padding(horizontal = 4.dp))
        Row(Modifier.bleed().horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            for (recipe in recipes) PickedRecipe(recipe, recipe.id in picked) { onChange(if (recipe.id in picked) picked - recipe.id else picked + recipe.id) }
        }
    }
}

@Composable
private fun PickedRecipe(recipe: SavedRecipeEntity, isPicked: Boolean, toggle: () -> Unit) {
    val view = rememberHapticView()
    val spoken = "${recipe.name}, ${mealTypeLabel(recipe.type)}, ${Format.kcal(recipe.kcal)}"
    val ring by animateFloatAsState(if (isPicked) 1f else 0f, spring(dampingRatio = 0.55f, stiffness = 400f), label = "ring")
    Column(
        Modifier.width(96.dp).clearAndSetSemantics { contentDescription = spoken; selected = isPicked; onClick(label = null) { toggle(); true } }
            .tap(pressed = 0.94f) { Haptics.tick(view); toggle() }.testTag("pickRecipe"),
        Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally,
    ) {
        Box {
            Box(Modifier.size(92.dp).border((3 * ring).dp, Theme.palette.leaf.bar.copy(alpha = ring.coerceIn(0f, 1f)), CircleShape).padding(4.dp).background(Theme.palette.of(recipe.type).soft, CircleShape), contentAlignment = Alignment.Center) {
                PairArt(recipe.arts(2), 84.dp)
            }
            if (ring > 0.01f) Box(Modifier.align(Alignment.TopEnd).offset(4.dp, (-2).dp).graphicsLayer { scaleX = ring; scaleY = ring }) { CheckCircle(true) }
        }
        Text(recipe.name, style = Type.note(FontWeight.SemiBold), color = Theme.palette.ink, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}
