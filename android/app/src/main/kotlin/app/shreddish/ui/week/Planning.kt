package app.shreddish.ui.week

import kotlinx.coroutines.launch
import app.shreddish.ui.week.SectionTitle
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.RadioButtonUnchecked
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.draw.alpha
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.material.icons.filled.Warning
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Aisle
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MeasureUnit
import app.shreddish.data.PlanWithDays
import app.shreddish.data.SavedRecipeEntity
import app.shreddish.ui.Format
import app.shreddish.ui.InlineField
import app.shreddish.ui.PickerRow
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.SectionHeader
import app.shreddish.ui.Segmented
import app.shreddish.ui.theme.Theme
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

/** « Des ingrédients à écouler ? » : restes proposés à cocher puis saisies libres (`PantryQuestion`). */
@Composable
fun PantryQuestion(hasPantry: Boolean, rows: List<PantryRow>, suggestions: List<IngredientDTO>, suggestionsTitle: String, onChange: (Boolean, List<PantryRow>) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(stringResource(R.string.des_ingredients_a_ecouler), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
        Segmented(hasPantry, listOf(false, true), { stringResource(if (it) R.string.oui else R.string.non) }, Modifier.testTag("hasPantry")) { on ->
            onChange(on, if (on && rows.isEmpty()) (if (suggestions.isEmpty()) listOf(PantryRow()) else suggestions.map(PantryRow::of)) else rows)
        }
        if (!hasPantry) return@Column
        Text(stringResource(R.string.restes_conserves_feculents_l_ia_s_en), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        fun update(row: PantryRow) = onChange(true, rows.map { if (it.id == row.id) row else it })
        if (rows.any { it.isSuggested }) {
            Text(suggestionsTitle, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
            Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(22.dp)).padding(horizontal = 14.dp)) {
                for (row in rows.filter { it.isSuggested }) {
                    // Ligne décochée : estompée, quantité non modifiable (`PantrySuggestionRow` iOS).
                    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).alpha(if (row.isSelected) 1f else 0.6f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Row(Modifier.weight(1f).clickable { update(row.copy(isSelected = !row.isSelected)) }.testTag("pantrySuggestion"), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            Icon(if (row.isSelected) Icons.Outlined.CheckCircle else Icons.Outlined.RadioButtonUnchecked, null, tint = if (row.isSelected) Theme.palette.success else Theme.palette.muted)
                            Text(row.name, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = if (row.isSelected) Theme.palette.ink else Theme.palette.muted)
                        }
                        InlineField(row.quantity, { update(row.copy(quantity = it)) }, stringResource(R.string.qte), Modifier.width(80.dp), number = true, align = TextAlign.End, enabled = row.isSelected)
                        Text(if (row.unit == MeasureUnit.PIECE) stringResource(R.string.piece_a25e) else row.unit.raw, color = Theme.palette.muted)
                    }
                }
            }
            Text(stringResource(R.string.autres_ingredients), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
        }
        for (row in rows.filter { !it.isSuggested }) {
            Row(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(18.dp)).padding(end = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                InlineField(row.name, { update(row.copy(name = it)) }, stringResource(R.string.ingredient), Modifier.weight(1f).testTag("pantryName"))
                InlineField(row.quantity, { update(row.copy(quantity = it)) }, stringResource(R.string.qte), Modifier.width(80.dp).testTag("pantryQuantity"), number = true, align = TextAlign.End)
                androidx.compose.foundation.layout.Box(Modifier.width(96.dp)) {
                    PickerRow("", row.unit, MeasureUnit.entries, { if (it == MeasureUnit.PIECE) stringResource(R.string.piece_a25e) else it.raw }) { update(row.copy(unit = it)) }
                }
                IconButton(onClick = { onChange(true, rows.filter { it.id != row.id }) }) { Icon(Icons.Outlined.Close, stringResource(R.string.retirer), tint = Theme.palette.muted) }
            }
        }
        TextButton(onClick = { onChange(true, rows + PantryRow()) }, modifier = Modifier.testTag("addPantry")) {
            Icon(Icons.Outlined.Add, null, tint = Theme.palette.accent)
            Text(stringResource(R.string.ajouter_un_ingredient), color = Theme.palette.accent)
        }
    }
}

/** Régénérer un jour, avec des ingrédients à écouler (`RegenerateDaySheet`). */
@Composable
fun RegenerateDayScreen(suggestions: List<IngredientDTO>, start: (List<IngredientDTO>) -> Unit, back: () -> Unit) {
    var hasPantry by rememberSaveable { mutableStateOf(false) }
    var rows by rememberSaveable(stateSaver = pantrySaver) { mutableStateOf(emptyList<PantryRow>()) }
    PushedScreen(stringResource(R.string.regenerer_la_journee), back, inline = true, actions = {
        app.shreddish.ui.ToolbarConfirmButton(stringResource(R.string.regenerer_af5d), Modifier.testTag("confirmRegenerateDay")) { start(if (hasPantry) rows.mapNotNull { it.ingredient } else emptyList()) }
    }) {
        Text(stringResource(R.string.seule_cette_journee_change), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        PantryQuestion(hasPantry, rows, suggestions, stringResource(R.string.pas_manges_ces_derniers_jours)) { on, list -> hasPantry = on; rows = list }
    }
}

/**
 * Période à planifier (`NewWeekSheet`) : premier jour (aujourd'hui à J+13) et dernier jour (1 à 7 jours), ingrédients à
 * écouler, recettes sauvegardées à replacer. Seuls les jours prévus de la période sont remplacés.
 */
@OptIn(ExperimentalMaterial3Api::class, androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
fun NewWeekScreen(
    today: LocalDate, active: List<PlanWithDays>, recipes: List<SavedRecipeEntity>,
    start: (LocalDate, Int, List<IngredientDTO>, List<SavedRecipeEntity>) -> Unit, back: () -> Unit,
    /** Plafond hebdo du foyer (budget saisi par portion × portions, 2026-12-15), comparé au minimum du foyer. */
    budgetCeiling: Double = 0.0, minimum: suspend (Int) -> Double? = { null }, floorNote: suspend (Int) -> Double? = { null },
    offers: suspend (Int) -> Pair<Double, List<Pair<app.shreddish.core.BudgetHack, Double>>>? = { null },
    checkHack: suspend (String, Boolean) -> Unit = { _, _ -> },
    /** Stock de la période (début, fin) et ouverture de « Gérer mon stock » (FR-2725). */
    stock: suspend (LocalDate, LocalDate) -> List<app.shreddish.core.StockEntry> = { _, _ -> emptyList() },
    openStock: () -> Unit = {},
) {
    // Réponses aux astuces proposées : minimum et propositions recalculés (FR-2715).
    var hackAnswers by remember { mutableStateOf(0) }
    // Astuces proposées à l'ouverture, gardées tant que l'écran est ouvert : en cocher une ne retire pas les autres.
    var offered by remember { mutableStateOf<List<Pair<app.shreddish.core.BudgetHack, Double>>?>(null) }
    var checked by remember { mutableStateOf(emptySet<String>()) }
    val hackScope = androidx.compose.runtime.rememberCoroutineScope()
    val following = active.maxOfOrNull { it.endDay }?.plusDays(1)?.takeIf { it.isAfter(today) && !it.isAfter(today.plusDays(13)) }
    var startDay by rememberSaveable { mutableStateOf<Long?>(null) }
    var endDay by rememberSaveable { mutableStateOf<Long?>(null) }
    var picked by rememberSaveable { mutableStateOf<Set<String>?>(null) }
    val chosen = startDay?.let(LocalDate::ofEpochDay) ?: following ?: today
    val end = endDay?.let(LocalDate::ofEpochDay)
    val lastDay = if (end != null && !end.isBefore(chosen) && !end.isAfter(chosen.plusDays(6))) end else chosen.plusDays(6)
    val dayCount = ChronoUnit.DAYS.between(chosen, lastDay).toInt() + 1
    val replaced = active.flatMap { it.days }.map { it.day.day }.filter { !it.isBefore(chosen) && !it.isAfter(lastDay) }
    fun next(day: DayOfWeek, after: LocalDate) = after.with(TemporalAdjusters.next(day))
    val shortcuts = buildList<Pair<String, LocalDate>> {
        following?.let { add(stringResource(R.string.suite_du_planning) to it) }
        for ((label, day) in listOf(
            stringResource(R.string.aujourd_hui_baca) to today, stringResource(R.string.demain) to today.plusDays(1),
            stringResource(R.string.lundi_prochain) to next(DayOfWeek.MONDAY, today), stringResource(R.string.dimanche_prochain) to next(DayOfWeek.SUNDAY, today),
        )) if (none { it.second == day }) add(label to day)
    }.sortedBy { it.second }
    val endShortcuts = buildList<Pair<String, LocalDate>> {
        for ((label, day) in listOf(
            stringResource(R.string.t_7_jours) to chosen.plusDays(6),
            stringResource(R.string.jusqu_a_dimanche) to next(DayOfWeek.SUNDAY, chosen),
            stringResource(R.string.avant_le_planning_suivant) to active.map { it.plan.startDay }.filter { it.isAfter(chosen) }.minOrNull()?.minusDays(1),
        )) if (day != null && !day.isBefore(chosen) && !day.isAfter(chosen.plusDays(6)) && none { it.second == day }) add(label to day)
    }.sortedBy { it.second }
    val defaultPicked = recipes.filter { it.isQueued }.map { it.id }.toSet()
    PushedScreen(stringResource(R.string.planifier), back, inline = true, actions = {
        app.shreddish.ui.ToolbarTextButton(modifier = Modifier.testTag("startGeneration"), onClick = {
            val ids = picked ?: defaultPicked
            start(chosen, dayCount, emptyList(), recipes.filter { it.id in ids })
        }) { Text(stringResource(R.string.generer), color = Theme.palette.accent, fontWeight = FontWeight.Bold) }
    }) {
        SectionTitle(stringResource(R.string.premier_jour))
        DayGrid(shortcuts, chosen, "startDay") { startDay = it.toEpochDay(); endDay = null }
        DateField(stringResource(R.string.autre_date), chosen, today, today.plusDays(13)) { startDay = it.toEpochDay(); endDay = null }
        SectionTitle(stringResource(R.string.dernier_jour))
        DayGrid(endShortcuts, lastDay, "endDay") { endDay = it.toEpochDay() }
        DateField(stringResource(R.string.autre_date), lastDay, chosen, chosen.plusDays(6)) { endDay = it.toEpochDay() }
        val period = if (dayCount == 1) stringResource(R.string.le_1_jour, Format.weekdayLong(chosen))
        else androidx.compose.ui.res.pluralStringResource(R.plurals.du_au_jours, dayCount, Format.weekdayLong(chosen), Format.weekdayLong(lastDay), dayCount)
        val effect = when {
            replaced.isEmpty() -> stringResource(R.string.aucun_jour_prevu_remplace)
            replaced.size == 1 -> stringResource(R.string.t_1_jour_prevu_remplace_les_autres_restent)
            else -> pluralStringResource(R.plurals.jours_prevus_remplaces_les_autres_restent, replaced.size, replaced.size)
        } + if (today in replaced) " " + stringResource(R.string.repas_deja_coches_aujourd_hui_gardes) else ""
        Text(
            "$period $effect", style = MaterialTheme.typography.bodySmall, fontWeight = if (replaced.isNotEmpty()) FontWeight.SemiBold else FontWeight.Normal,
            color = if (replaced.isNotEmpty()) Theme.palette.tomato else Theme.palette.muted, modifier = Modifier.testTag("periodSummary"),
        )
        val floor by produceState<Double?>(null, dayCount, budgetCeiling, hackAnswers) { value = minimum(dayCount) }
        // Minimum de ce qui est mangé : le stock acheté ne compte pas comme un dépassement (FR-2723).
        val eaten by produceState<Double?>(null, dayCount, budgetCeiling, hackAnswers) { value = floorNote(dayCount) }
        // Budget serré (FR-2718) : astuces proposées ; sous le minimum, minimum montré aussi.
        val tight = floor?.let { app.shreddish.core.PlanHacks.isTight(budgetCeiling * dayCount / 7, it) } == true
        if (tight) eaten?.takeIf { budgetCeiling * dayCount / 7 < it }?.let { BudgetFloorNote(it) }
        if (tight && offered == null) {
            androidx.compose.runtime.LaunchedEffect(dayCount) { offered = offers(dayCount)?.let { (base, list) -> list.map { it.first to base - it.second } } ?: emptyList() }
        }
        offered?.takeIf { tight || it.isNotEmpty() }?.let { list ->
            app.shreddish.ui.settings.HackOffers(list, checked) { id, on ->
                checked = if (on) checked + id else checked - id
                hackScope.launch { checkHack(id, on); hackAnswers++ }
            }
        }
        // Stock à la place des ingrédients à écouler (FR-2725) : utilisé en priorité, déduit des courses.
        val entries by produceState(emptyList<app.shreddish.core.StockEntry>(), chosen, lastDay) { value = stock(chosen, lastDay) }
        PlanStockCard(entries, openStock)
        if (recipes.isNotEmpty()) RecipePicker(recipes, picked ?: defaultPicked) { picked = it }
    }
}

@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun DayGrid(items: List<Pair<String, LocalDate>>, selected: LocalDate, tag: String, select: (LocalDate) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp), maxItemsInEachRow = 2) {
        for ((label, day) in items) {
            val isSelected = day == selected
            Column(
                Modifier.weight(1f).heightIn(min = 56.dp).background(if (isSelected) Theme.palette.accent else Theme.palette.card, RoundedCornerShape(16.dp))
                    .clickable { select(day) }.padding(horizontal = 12.dp, vertical = 8.dp).testTag(tag),
            ) {
                val ink = if (isSelected) Theme.palette.onAccent else Theme.palette.ink
                Text(label, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = ink)
                Text(Format.weekdayLong(day), style = MaterialTheme.typography.labelSmall, color = ink)
            }
        }
    }
}

/** Date choisie dans un intervalle (`DatePicker` iOS). */
@Composable
private fun DateField(label: String, value: LocalDate, from: LocalDate, to: LocalDate, onChange: (LocalDate) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(18.dp)).clickable { open = true }.padding(16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, Modifier.weight(1f), color = Theme.palette.ink, style = MaterialTheme.typography.bodyLarge)
        Text(Format.shortDate(value), color = Theme.palette.accent, style = MaterialTheme.typography.bodyLarge)
    }
    if (open) DayPickerDialog(value, from, to, close = { open = false }, onChange)
}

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

/** Recettes sauvegardées à replacer (`RecipePicker`). */
@Composable
fun RecipePicker(recipes: List<SavedRecipeEntity>, picked: Set<String>, onChange: (Set<String>) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(stringResource(R.string.recettes_a_replacer), Modifier.weight(1f), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
            if (picked.isNotEmpty()) Text(pluralStringResource(R.plurals.choisies, picked.size, picked.size), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        }
        Text(stringResource(R.string.l_ia_les_place_dans_la_semaine), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        for (recipe in recipes) {
            val isPicked = recipe.id in picked
            Row(
                Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).clickable { onChange(if (isPicked) picked - recipe.id else picked + recipe.id) }
                    .padding(12.dp).testTag("pickRecipe"),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Icon(if (isPicked) Icons.Outlined.CheckCircle else Icons.Outlined.RadioButtonUnchecked, null, tint = if (isPicked) Theme.palette.accent else Theme.palette.muted)
                MealTile(recipe.type)
                Column(Modifier.weight(1f)) {
                    Text(recipe.name, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
                    Text("${mealTypeLabel(recipe.type)} · ${Format.kcal(recipe.kcal)}", style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
                }
            }
        }
    }
}

/** Plafond sous le coût minimum estimé (spec 027, FR-2709). */
@Composable
fun BudgetFloorNote(minimum: Double) {
    Row(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(16.dp)).padding(14.dp).testTag("budgetFloorNote"),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(Icons.Filled.Warning, null, tint = Theme.palette.tomato)
        androidx.compose.foundation.layout.Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(stringResource(R.string.budget_sous_le_minimum_estime_pour_tes, Format.money(minimum, whole = true)), style = MaterialTheme.typography.bodySmall, color = Theme.palette.ink)
        }
    }
}

/** Stock proposé à l'IA avant de générer (`PlanStockCard` iOS, FR-2725) : articles, valeur, lien vers « Gérer mon stock ». */
@Composable
private fun PlanStockCard(entries: List<app.shreddish.core.StockEntry>, openStock: () -> Unit) {
    val prices = app.shreddish.core.PriceCatalog.shared
    val value = entries.sumOf { entry ->
        val id = app.shreddish.core.ShoppingListBuilder.lineKey(entry.ingredient)?.substringBefore("|") ?: return@sumOf 0.0
        val edible = prices.purchasedFood(id)?.second ?: 1.0
        val piece = entry.ingredient.measureUnit == app.shreddish.core.MeasureUnit.PIECE
        prices.product(id)?.cost(if (piece || edible <= 0) entry.ingredient.quantity else entry.ingredient.quantity / edible) ?: 0.0
    }
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(14.dp).testTag("planStock"), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(stringResource(R.string.ton_stock), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
        Text(
            if (entries.isEmpty()) stringResource(R.string.ajoute_ce_que_tu_as_deja_chez)
            else androidx.compose.ui.res.pluralStringResource(R.plurals.articles_deja_chez_toi_environ_l_ia, entries.size, entries.size, app.shreddish.ui.Format.cost(value)),
            style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted,
        )
        app.shreddish.ui.PillButton(stringResource(R.string.gerer_ton_stock), Modifier.testTag("planManageStock"), prominent = false, onClick = openStock)
    }
}

