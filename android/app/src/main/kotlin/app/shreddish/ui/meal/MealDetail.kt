package app.shreddish.ui.meal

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
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.AllergyConflict
import app.shreddish.core.AllergyGuard
import app.shreddish.core.FoodArt
import app.shreddish.core.roundedSwift
import app.shreddish.data.Household
import app.shreddish.data.MealEntity
import app.shreddish.data.MemberEntity
import app.shreddish.data.SavedRecipeEntity
import app.shreddish.ui.Feedback
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.market.*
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
    SoftCard(Theme.palette.fat, Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.testTag("riceLeftover"), padding = 14.dp) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            FoodImage("riz", 38.dp)
            Text(text, Modifier.weight(1f), style = Type.sub(), color = Theme.palette.ink)
        }
    }
}

/** Avertissement allergène d'un plat ou d'un produit (`AllergyWarning` iOS). */
@Composable
fun AllergyWarningCard(conflict: AllergyConflict) = SoftCard(Theme.palette.action, Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.testTag("allergyWarning")) {
    val ink = Theme.palette.tomatoInk
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Ico("alert", 22.dp, Modifier.padding(top = 1.dp), tint = ink)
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
    /** « Remplacer ce repas » : jour d'aujourd'hui ou à venir. */
    replaceable: Boolean = editable,
    /** Fiche ouverte après « Autre idée » : l'ancien repas peut être remis d'ici, comme depuis les repas (iOS). */
    undoable: app.shreddish.ReplacedMeal? = null, undo: () -> Unit = {}, dismissUndo: () -> Unit = {},
    /** Planning du repas : restes de riz prévus (spec 033, FR-3307). */
    plan: app.shreddish.data.PlanWithDays? = null,
    /** Signalement envoyé, « Remplacer ce repas » touché : feuille « Une envie particulière ? » ouverte au retour. */
    askReplace: Boolean = false, replaceAsked: () -> Unit = {},
) {
    val dto = meal.dto
    var confirmReplace by rememberSaveable { mutableStateOf(false) }
    var forHousehold by rememberSaveable { mutableStateOf(false) }
    var banned by remember { mutableStateOf<String?>(null) }
    var bannedMeals by remember { mutableStateOf<List<MealEntity>>(emptyList()) }
    val scope = rememberCoroutineScope()
    val written = meal.steps.isNotEmpty()
    val isSaved = saved.any { SavedRecipeEntity.key(it.name) == SavedRecipeEntity.key(meal.name) }
    LaunchedEffect(askReplace) { if (askReplace) { confirmReplace = true; replaceAsked() } }
    RecipePage(
        RecipeHeader(
            meal.type, listOfNotNull(mealTypeLabel(meal.type), meal.time).joinToString(" · "), meal.name, meal.prepMinutes, meal.costEur,
            meal.kcal, meal.proteinG, meal.carbsG, meal.fatG, meal.ingredients, meal.steps,
        ),
        back,
        zoomKey = "meal-${meal.id}",
        actions = {
            if (editable) RoundButton(stringResource(R.string.modifier), "pen", Modifier.testTag("editMeal"), enabled = written, onClick = actions.edit)
            val view = rememberHapticView()
            Box(Modifier.feedbackOn(isSaved, Theme.palette.accent) { if (it == true) Feedback.BURST else null }) {
                RoundButton(
                    if (isSaved) stringResource(R.string.retirer_des_recettes) else stringResource(R.string.sauvegarder_la_recette), if (isSaved) "bookf" else "book", Modifier.testTag("saveRecipe"),
                    tint = Theme.palette.accent, enabled = written,
                ) { if (!isSaved) Haptics.confirm(view); actions.toggleSaved() }
            }
        },
        top = {
            undoable?.takeIf { it.replacementId == meal.id }?.let { UndoReplacementCard(it.previous.name, undo, dismissUndo) }
            AllergyGuard.conflict(dto, allergies)?.let { AllergyWarningCard(it) }
            if (sessionTitle != null && actions.openSession != null) SoftCard(Theme.palette.leaf, Modifier.fillMaxWidth().tap(pressed = 0.98f, onClick = actions.openSession).testTag("openPrepSession"), padding = 12.dp) {
                Row(Modifier.heightIn(min = 44.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    FoodImage("casserole", 36.dp)
                    Text(stringResource(R.string.prepare_pendant, sessionTitle), Modifier.weight(1f), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.ink)
                    RowChevron()
                }
            }
            plan?.let { RiceLeftoverNote(meal, it, members) }
        },
        ingredients = { ready, change ->
            val portions = Household.portions(members)
            if (members.isNotEmpty()) SegmentBar(
                listOf(Segment(false, stringResource(R.string.ma_portion)), Segment(true, stringResource(R.string.foyer, Format.portion(portions)))), forHousehold, Modifier.testTag("householdQuantities"),
            ) { forHousehold = it }
            val ingredients = if (forHousehold) meal.ingredients.map { it.copy(quantity = it.quantity * portions, costEur = it.costEur * portions) } else meal.ingredients
            IngredientGrid(ingredients, owned, ready, change) { food ->
                scope.launch {
                    bannedMeals = actions.ban(food)
                    banned = food
                }
            }
        },
        pending = {
            LaunchedEffect(meal.id) { actions.prioritize() }
            MarketCard(Modifier.testTag("pendingRecipe")) {
                Column(Modifier.fillMaxWidth().padding(vertical = 4.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                    if (preparing) FoodImage("toque", 92.dp, Modifier.sway()) else FoodImage("casserole", 92.dp)
                    Text(
                        if (preparing) stringResource(R.string.recette_en_preparation) else stringResource(R.string.recette_indisponible_pour_l_instant), style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink,
                        textAlign = TextAlign.Center,
                    )
                    if (preparing) NoteText(stringResource(R.string.elle_s_ecrit_en_arriere_plan), align = TextAlign.Center)
                    else MarketButton(stringResource(R.string.reessayer), Modifier.padding(top = 8.dp), icon = "refresh", kind = ButtonKind.Calm, onClick = actions.prioritize)
                }
            }
        },
        bottom = {
            Row(Modifier.padding(top = 4.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                if (replaceable) MarketButton(stringResource(R.string.remplacer_ce_repas), Modifier.weight(1f).testTag("replaceMeal"), icon = "swap", kind = ButtonKind.Card, enabled = !busy) { confirmReplace = true }
                actions.report?.let { report ->
                    if (replaceable) RoundButton(stringResource(R.string.signaler_ce_repas), "flag", Modifier.testTag("reportMeal"), side = 56.dp, onClick = report)
                    else MarketButton(stringResource(R.string.signaler_ce_repas), Modifier.testTag("reportMeal"), icon = "flag", kind = ButtonKind.Card, onClick = report)
                }
            }
        },
    )
    if (confirmReplace) ReplaceMealDialog(
        meal.id, meal.name, meal.type, actions.replaceOptions, replace = { actions.replace(it); back() }, pick = { actions.placeRecipe(it); back() },
        dismiss = { confirmReplace = false },
    )
    banned?.let { food ->
        val count = bannedMeals.size
        val gone = stringResource(R.string.plus_jamais_propose_dans_tes_plannings_tu)
        ConfirmSheet(
            Glyph.Food(remember(food) { FoodArt.art(food) }), stringResource(R.string.banni_4d22, food),
            if (count == 0) gone else gone + "\n" + pluralStringResource(R.plurals.repas_a_venir_en_contiennent_08c1, count, count), { banned = null },
            confirm = if (count == 0) stringResource(R.string.ok) else if (count == 1) stringResource(R.string.remplacer_ce_repas) else stringResource(R.string.remplacer_les_repas, count),
            cancel = if (count == 0) null else stringResource(R.string.plus_tard),
        ) {
            if (count > 0 && !busy) {
                actions.replaceAll(bannedMeals.map { it.id })
                if (bannedMeals.any { it.id == meal.id }) back()
            }
        }
    }
}

/** Repas tout juste remplacé : remettre l'ancien ou fermer (`UndoReplacementCard`). */
@Composable
fun UndoReplacementCard(name: String, undo: () -> Unit, dismiss: () -> Unit) =
    NoticeCard(stringResource(R.string.a_ete_remplace, name), Modifier.fillMaxWidth(), Theme.palette.leaf, icon = "swap", dismiss = dismiss) {
        MarketButton(stringResource(R.string.remettre_l_ancien_repas), Modifier.testTag("undoReplacement"), kind = ButtonKind.Tinted(Theme.palette.leaf), onClick = undo)
    }
