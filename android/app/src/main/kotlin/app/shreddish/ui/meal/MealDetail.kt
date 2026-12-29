package app.shreddish.ui.meal

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Autorenew
import androidx.compose.material.icons.outlined.Bookmark
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material.icons.outlined.Restaurant
import androidx.compose.material.icons.outlined.Undo
import androidx.compose.material.icons.outlined.WarningAmber
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.AllergyConflict
import app.shreddish.core.AllergyGuard
import app.shreddish.core.roundedSwift
import app.shreddish.data.Household
import app.shreddish.data.MealEntity
import app.shreddish.data.MemberEntity
import app.shreddish.data.SavedRecipeEntity
import app.shreddish.ui.Feedback
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.Segmented
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.mealTypeLabel
import kotlinx.coroutines.launch

/** Actions du détail d'un repas. */
class MealActions(
    /** Autre idée de l'IA selon les envies choisies (« Une envie particulière ? »). */
    val replace: (List<app.shreddish.core.Craving>) -> Unit,
    /** Envies et recettes sauvegardées proposées à la place du repas, et choix de l'une d'elles. */
    val replaceOptions: suspend (Long) -> ReplaceOptions = { ReplaceOptions(emptyList(), emptyList()) },
    val placeRecipe: (String) -> Unit = {},
    val toggleSaved: () -> Unit,
    val edit: () -> Unit,
    val prioritize: () -> Unit,
    /** Bannit l'aliment, renvoie les repas à venir qui le contiennent. */
    val ban: suspend (String) -> List<MealEntity>,
    val replaceAll: (List<Long>) -> Unit,
    val openSession: (() -> Unit)?,
    /** « Signaler ce repas » (contenu généré par IA, spec 032) ; null sans serveur. */
    val report: (() -> Unit)? = null,
)

/**
 * Riz cuit une fois pour deux repas qui se suivent (spec 033, FR-3307 ; `riceLeftoverNote` iOS), quantités du foyer ; riz
 * d'un repas de batch cooking mangé plus de 24 h après la session : cuit le jour même (FR-3313).
 */
@Composable
private fun RiceLeftoverNote(meal: MealEntity, plan: app.shreddish.data.PlanWithDays, members: List<MemberEntity>) {
    if (meal.dto.ingredients.none { app.shreddish.core.RigidStarch.kind(it) == app.shreddish.core.RigidStarch.Kind.Rice }) return
    val day = plan.days.firstOrNull { d -> d.meals.any { it.id == meal.id } } ?: return
    val index = day.meals.indexOfFirst { it.id == meal.id }
    val labels = rememberRiceLeftoverText(plan)
    val pairs = remember(plan) { app.shreddish.core.RigidStarch.leftovers(labels.days) }
    val portions = Household.portions(members)
    fun label(offset: Int, position: Int) = labels.label(offset, position)
    // Repas de batch cooking mangé plus de 24 h après la session : riz cuit ce jour-là (FR-3313).
    val session = meal.prepSessionRef?.let { ref -> plan.plan.prepSessions.firstOrNull { it.index == ref } }
    val sameDay = remember(plan, session) {
        session != null && app.shreddish.core.RigidStarch.sessionRice(labels.days, session)?.sameDay
            ?.contains(app.shreddish.core.RigidStarch.MealSlot(day.day.offset, index)) == true
    }
    if (session != null && !sameDay) return
    val text = if (sameDay) stringResource(R.string.cuis_le_riz_le_jour_meme_pas) else pairs.firstNotNullOfOrNull { pair ->
        when {
            pair.cookDay == day.day.offset && pair.cookIndex == index -> label(pair.reuseDay, pair.reuseIndex)?.let { other ->
                stringResource(
                    R.string.restes_prevus_cuis_aussi_le_riz_de, other,
                    quantityText((pair.reuseRawG * portions).roundedSwift(), app.shreddish.core.MeasureUnit.G),
                    quantityText(((pair.cookRawG + pair.reuseRawG) * portions).roundedSwift(), app.shreddish.core.MeasureUnit.G),
                )
            }
            pair.reuseDay == day.day.offset && pair.reuseIndex == index -> label(pair.cookDay, pair.cookIndex)?.let { other ->
                stringResource(R.string.riz_cuit_en_plus_rechauffe_le_bien, other)
            }
            else -> null
        }
    } ?: return
    Row(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(14.dp)).padding(12.dp).testTag("riceLeftover"),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(Icons.Outlined.Restaurant, null, tint = Theme.palette.accent)
        Text(text, style = MaterialTheme.typography.bodySmall, color = Theme.palette.ink)
    }
}

/** Avertissement allergène d'un plat ou d'un produit (`AllergyWarning` iOS). */
@Composable
fun AllergyWarningCard(conflict: AllergyConflict) = app.shreddish.ui.market.SoftCard(Theme.palette.action, Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.testTag("allergyWarning")) {
    val ink = Theme.palette.tomatoInk
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        app.shreddish.ui.market.Ico("alert", 22.dp, Modifier.padding(top = 1.dp), tint = ink)
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Text(stringResource(R.string.allergene_possible_9d34, conflict.allergy), style = Type.sub(FontWeight.Bold), color = Theme.palette.ink)
            Text(stringResource(R.string.trouve_dans_verifie_les_ingredients_et_les, conflict.food), style = Type.note(), color = ink)
            if (conflict.isTrace) Text(stringResource(R.string.l_emballage_indique_peut_contenir_des_traces), style = Type.note(), color = ink)
        }
    }
}

/** Détail d'un repas (portage de `MealDetailView`) : ingrédients, étapes, nutrition, remplacement, sauvegarde. */
@Composable
fun MealDetailScreen(
    meal: MealEntity, editable: Boolean, busy: Boolean, preparing: Boolean, saved: List<SavedRecipeEntity>, members: List<MemberEntity>,
    allergies: List<String>, owned: List<String>, sessionTitle: String?, actions: MealActions, back: () -> Unit,
    /** « Autre idée de repas » : même règle que « Remplacer ce repas » (jour d'aujourd'hui ou à venir). */
    replaceable: Boolean = editable,
    /** Fiche ouverte après « Autre idée » : l'ancien repas peut être remis d'ici, comme depuis la semaine (iOS). */
    undoable: app.shreddish.ReplacedMeal? = null, undo: () -> Unit = {}, dismissUndo: () -> Unit = {},
    /** Planning du repas : restes de riz prévus (spec 033, FR-3307). */
    plan: app.shreddish.data.PlanWithDays? = null,
) {
    val dto = meal.dto
    var confirmReplace by rememberSaveable { mutableStateOf(false) }
    var forHousehold by rememberSaveable { mutableStateOf(false) }
    var banned by remember { mutableStateOf<String?>(null) }
    var bannedMeals by remember { mutableStateOf<List<MealEntity>>(emptyList()) }
    val scope = rememberCoroutineScope()
    val isSaved = saved.any { SavedRecipeEntity.key(it.name) == SavedRecipeEntity.key(meal.name) }
    RecipePage(
        RecipeHeader(
            meal.type, listOfNotNull(mealTypeLabel(meal.type), meal.time).joinToString(" · "), meal.name, meal.prepMinutes, meal.costEur,
            meal.kcal, meal.proteinG, meal.carbsG, meal.fatG, meal.ingredients.size, meal.steps,
        ),
        back,
        zoomKey = "meal-${meal.id}",
        actions = {
            if (editable) {
                app.shreddish.ui.ClusterIcon(Icons.Outlined.Edit, stringResource(R.string.modifier), Modifier.testTag("editMeal"), enabled = meal.steps.isNotEmpty(), onClick = actions.edit)
            }
            val view = rememberHapticView()
            Box(Modifier.size(40.dp).clickable(enabled = meal.steps.isNotEmpty()) { if (!isSaved) Haptics.confirm(view); actions.toggleSaved() }.testTag("saveRecipe"), contentAlignment = Alignment.Center) {
                Icon(
                    if (isSaved) Icons.Outlined.Bookmark else Icons.Outlined.BookmarkBorder,
                    stringResource(if (isSaved) R.string.retirer_des_recettes else R.string.sauvegarder_la_recette),
                    tint = if (meal.steps.isNotEmpty()) Theme.palette.accent else Theme.palette.muted,
                    modifier = Modifier.feedbackOn(isSaved, Theme.palette.accent) { if (it == true) Feedback.BURST else null },
                )
            }
            actions.report?.let { report ->
                var menu by remember { mutableStateOf(false) }
                Box {
                    app.shreddish.ui.ClusterIcon(Icons.Outlined.MoreHoriz, stringResource(R.string.options), Modifier.testTag("mealMenu")) { menu = true }
                    androidx.compose.material3.DropdownMenu(menu, onDismissRequest = { menu = false }) {
                        androidx.compose.material3.DropdownMenuItem(
                            { Text(stringResource(R.string.signaler_ce_repas)) }, onClick = { menu = false; report() }, modifier = Modifier.testTag("reportMeal"),
                        )
                    }
                }
            }
        },
        top = {
            undoable?.takeIf { it.replacementId == meal.id }?.let { UndoReplacementCard(it.previous.name, undo, dismissUndo) }
            AllergyGuard.conflict(dto, allergies)?.let { AllergyWarningCard(it) }
            if (sessionTitle != null && actions.openSession != null) {
                Row(
                    Modifier.fillMaxWidth().background(Theme.palette.wheat, RoundedCornerShape(14.dp)).padding(10.dp).testTag("openPrepSession"),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    TextButton(onClick = actions.openSession) {
                        Text(stringResource(R.string.prepare_pendant, sessionTitle), color = Theme.palette.ink, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
            plan?.let { RiceLeftoverNote(meal, it, members) }
        },
        ingredients = {
            val portions = Household.portions(members)
            if (members.isNotEmpty()) {
                Segmented(forHousehold, listOf(false, true), {
                    if (it) stringResource(R.string.foyer, Format.portion(portions)) else stringResource(R.string.ma_portion)
                }, Modifier.padding(horizontal = 8.dp).testTag("householdQuantities")) { forHousehold = it }
            }
            val ingredients = if (forHousehold) meal.ingredients.map { it.copy(quantity = it.quantity * portions, costEur = it.costEur * portions) } else meal.ingredients
            IngredientGrid(ingredients, owned) { food ->
                scope.launch {
                    bannedMeals = actions.ban(food)
                    banned = food
                }
            }
        },
        pending = {
            LaunchedEffect(meal.id) { actions.prioritize() }
            Row(
                Modifier.padding(horizontal = 20.dp).fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(16.dp).testTag("pendingRecipe"),
                horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically,
            ) {
                if (preparing) CircularProgressIndicator(color = Theme.palette.accent, strokeWidth = 3.dp, modifier = Modifier.padding(2.dp))
                Text(
                    stringResource(if (preparing) R.string.recette_en_preparation else R.string.recette_indisponible_pour_l_instant),
                    Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.muted,
                )
                if (!preparing) TextButton(onClick = actions.prioritize) { Text(stringResource(R.string.reessayer), color = Theme.palette.accent) }
            }
        },
        bottom = {
            if (replaceable) {
                app.shreddish.ui.PillButton(
                    stringResource(R.string.remplacer_ce_repas), Modifier.padding(horizontal = 20.dp).testTag("replaceMeal"), enabled = !busy,
                    prominent = false, icon = Icons.Outlined.Autorenew,
                ) { confirmReplace = true }
            }
        },
    )
    if (confirmReplace) {
        ReplaceMealDialog(
            meal.id, meal.name, actions.replaceOptions, replace = { actions.replace(it); back() }, pick = { actions.placeRecipe(it); back() },
            dismiss = { confirmReplace = false },
        )
    }
    banned?.let { food ->
        AlertDialog(
            onDismissRequest = { banned = null },
            title = { Text(stringResource(R.string.banni, food)) },
            text = { Text(stringResource(R.string.plus_jamais_propose_dans_tes_plannings_tu)) },
            confirmButton = {
                if (bannedMeals.isNotEmpty()) {
                    TextButton(enabled = !busy, onClick = {
                        banned = null
                        actions.replaceAll(bannedMeals.map { it.id })
                        if (bannedMeals.any { it.id == meal.id }) back()
                    }) {
                        Text(if (bannedMeals.size == 1) stringResource(R.string.remplacer_ce_repas) else stringResource(R.string.remplacer_les_repas, bannedMeals.size))
                    }
                } else TextButton(onClick = { banned = null }) { Text(stringResource(R.string.ok)) }
            },
            dismissButton = { if (bannedMeals.isNotEmpty()) TextButton(onClick = { banned = null }) { Text(stringResource(R.string.plus_tard)) } },
        )
    }
}

/** Repas tout juste remplacé : remettre l'ancien ou fermer (`UndoReplacementCard`). */
@Composable
fun UndoReplacementCard(name: String, undo: () -> Unit, dismiss: () -> Unit) {
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(Icons.Outlined.Undo, null, tint = Theme.palette.accent)
            Text(stringResource(R.string.a_ete_remplace, name), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
            TextButton(onClick = dismiss) { Text(stringResource(R.string.fermer), color = Theme.palette.muted) }
        }
        app.shreddish.ui.PillButton(stringResource(R.string.remettre_l_ancien_repas), Modifier.testTag("undoReplacement"), onClick = undo)
    }
}
