package app.shreddish.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Restaurant
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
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
import app.shreddish.core.DaySlot
import app.shreddish.core.DayStructure
import app.shreddish.core.Diets
import app.shreddish.core.EatingWindow
import app.shreddish.core.IngredientAvailability
import app.shreddish.core.MealType
import app.shreddish.core.SupplementInfo
import app.shreddish.core.SupplementKind
import app.shreddish.core.SupplementUnit
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.PreferencesEntity.ListField
import app.shreddish.ui.EditableListSection
import app.shreddish.ui.Format
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.InlineField
import app.shreddish.ui.Labels
import app.shreddish.ui.NumberRow
import app.shreddish.ui.PageHero
import app.shreddish.ui.PickerRow
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.Segmented
import app.shreddish.ui.StepperRow
import app.shreddish.ui.Suggestions
import app.shreddish.ui.TimeRow
import app.shreddish.ui.ToggleRow
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.week.mealTypeLabel

private val TOLERANCES = listOf(0.0, 0.05, 0.10, 0.15, 0.20)

/** Préférences de génération (portage de `PreferencesView` iOS). Chaque changement est enregistré. */
@Composable
fun PreferencesScreen(
    preferences: PreferencesEntity, save: (PreferencesEntity) -> Unit, level: app.shreddish.core.PriceLevel, resetPrices: () -> Unit,
    openSupplement: (String) -> Unit, back: () -> Unit, budgetMinimum: Double? = null,
    habits: app.shreddish.core.ShoppingHabits = app.shreddish.core.ShoppingHabits.STANDARD, setHabits: (app.shreddish.core.ShoppingHabits) -> Unit = {},
    hackChoices: Map<String, Boolean> = emptyMap(), decideHack: (String, Boolean) -> Unit = { _, _ -> },
    variety: app.shreddish.core.Variety? = null, adaptedVariety: app.shreddish.core.Variety? = null, setVariety: (app.shreddish.core.Variety?) -> Unit = {},
    /** Portions du foyer : bornes du budget (FR-2409). */
    portions: Double = 1.0,
) {
    val p = preferences
    PushedScreen(stringResource(R.string.preferences_repas), back) {
        PageHero(Icons.Outlined.Restaurant, Theme.palette.accent, pluralStringResource(R.plurals.repas_par_jour_a458, p.mealsPerDay, p.mealsPerDay), stringResource(R.string.budget_regimes_allergies_structure_l_ia_les))
        FormSection(stringResource(R.string.repas_12ab), stringResource(R.string.collations_incluses_4_3_repas_1_collation)) {
            StepperRow(pluralStringResource(R.plurals.repas_par_jour_a458, p.mealsPerDay, p.mealsPerDay), p.mealsPerDay, 2..5) { count ->
                // Structure manuelle recalée sur le nouveau nombre de repas.
                save(if (p.dayStructure != null) p.copy(mealsPerDay = count).withDayStructure(DayStructure.suggested(count, p.eatingWindow)) else p.copy(mealsPerDay = count))
            }
            RowDivider()
            StepperRow(stringResource(R.string.min_max_par_repas, p.maxPrepMinutes), p.maxPrepMinutes, 5..90, step = 5) { save(p.copy(maxPrepMinutes = it)) }
            RowDivider()
            ToggleRow(stringResource(R.string.batch_cooking_31e9), p.batchCooking, Modifier.testTag("batchCookingToggle")) { save(p.copy(batchCooking = it)) }
        }
        VarietySection(variety, adaptedVariety, setVariety)
        DayStructureSection(p, save)
        FastingSection(p, save)
        FormSection(stringResource(R.string.regime), stringResource(R.string.cumulables_respectes_dans_chaque_ingredient_comme_les)) {
            Diets.all.forEachIndexed { index, diet ->
                if (index > 0) RowDivider()
                ToggleRow(Labels.diet(diet), diet.id in p.dietIds, Modifier.testTag("diet-${diet.id}")) { on ->
                    val chosen = (p.dietIds - diet.id + if (on) listOf(diet.id) else emptyList()).toSet()
                    save(p.withList(ListField.DIETS, Diets.all.map { it.id }.filter { it in chosen }))
                }
            }
        }
        BudgetSection(p, save, level, resetPrices, budgetMinimum, portions)
        ShoppingHabitsSection(habits, setHabits)
        BudgetHacksSection(hackChoices, decideHack)
        FormSection(stringResource(R.string.ingredients_e753), Labels.availabilityDetail(p.availability)) {
            PickerRow(stringResource(R.string.ingredients_e753), p.availability, IngredientAvailability.entries, { Labels.availability(it) }, Modifier.testTag("availability")) {
                save(p.copy(availabilityRaw = it.name.lowercase()))
            }
        }
        EditableListSection(
            stringResource(R.string.allergies_276d), stringResource(R.string.ex_arachide), p.allergies,
            stringResource(R.string.verifiees_sur_chaque_repas_ingredients_recette_produits), Suggestions.allergens, label = { Suggestions.label(it) },
        ) { save(p.withList(ListField.ALLERGIES, it)) }
        EditableListSection(
            stringResource(R.string.aliments_bannis), stringResource(R.string.ex_baguette), p.excludedFoods,
            stringResource(R.string.jamais_proposes_ajoute_en_aussi_par_appui), Suggestions.foods,
        ) { save(p.withList(ListField.EXCLUDED, it)) }
        EditableListSection(stringResource(R.string.aliments_apprecies), stringResource(R.string.ex_poulet), p.likedFoods, null, Suggestions.foods) {
            save(p.withList(ListField.LIKED, it))
        }
        EditableListSection(
            stringResource(R.string.equipement), stringResource(R.string.ex_airfryer), p.equipment,
            stringResource(R.string.plaques_casserole_poele_et_four_inclus), Suggestions.equipment, label = { Suggestions.label(it) },
        ) { save(p.withList(ListField.EQUIPMENT, it)) }
        val summaries = p.supplements.associateWith { supplementSummary(p.supplementInfo(it), it) }
        EditableListSection(
            stringResource(R.string.complements_possedes), stringResource(R.string.ex_whey), p.supplements,
            stringResource(R.string.touche_pour_preciser_comptes_a_0_hors), Suggestions.supplements,
            detail = { summaries[it] }, open = openSupplement,
        ) { save(p.withList(ListField.SUPPLEMENTS, it)) }
        FormSection(stringResource(R.string.entrainement), stringResource(R.string.pour_placer_la_collation_proteinee)) {
            ToggleRow(stringResource(R.string.heure_fixe), p.trainingTimeMinutes != null, Modifier.testTag("trainingTimeToggle")) {
                save(p.copy(trainingTimeMinutes = if (it) 18 * 60 else null))
            }
            p.trainingTimeMinutes?.let { minutes ->
                RowDivider()
                TimeRow(stringResource(R.string.seance_vers), minutes) { save(p.copy(trainingTimeMinutes = it)) }
            }
        }
    }
}

/** Façon de manger (spec 027, FR-2719, FR-2720) : automatique selon le budget, routine, équilibré, varié. */
@Composable
internal fun VarietySection(choice: app.shreddish.core.Variety?, adapted: app.shreddish.core.Variety?, setVariety: (app.shreddish.core.Variety?) -> Unit) {
    val shown = choice ?: adapted ?: app.shreddish.core.Variety.BALANCED
    val description = when (shown) {
        app.shreddish.core.Variety.ROUTINE -> if (choice == null) R.string.selon_ton_budget_serre_pour_l_instant else R.string.manger_souvent_la_meme_chose_ne_te
        app.shreddish.core.Variety.BALANCED -> if (choice == null) R.string.selon_ton_budget_quelques_repas_qui_reviennent else R.string.quelques_repas_qui_reviennent_des_proteines_qui
        app.shreddish.core.Variety.VARIED -> if (choice == null) R.string.selon_ton_budget_confortable_des_repas_toujours else R.string.des_repas_toujours_differents_et_plus_de
    }
    // Choix plus varié que ce que permet le budget : prévenu, comme pour les protéines.
    val warning = choice != null && adapted != null && choice.rank > adapted.rank
    FormSection(stringResource(R.string.comment_tu_veux_manger), footerContent = {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(stringResource(description), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
            Text(stringResource(R.string.plus_tu_manges_varie_plus_le_panier), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
            if (warning) Text(stringResource(R.string.avec_ce_reglage_ton_budget_risque_de_64b6), style = MaterialTheme.typography.bodySmall, color = Theme.palette.tomato)
        }
    }) {
        Segmented(choice, listOf(null) + app.shreddish.core.Variety.entries, {
            stringResource(when (it) {
                null -> R.string.auto
                app.shreddish.core.Variety.ROUTINE -> R.string.routine
                app.shreddish.core.Variety.BALANCED -> R.string.equilibre
                app.shreddish.core.Variety.VARIED -> R.string.varie
            })
        }, Modifier.testTag("varietyPicker"), onChange = setVariety)
    }
}

/** Structure de la journée (spec 026) : automatique ou manuelle, un repas par ligne. */
@Composable
private fun DayStructureSection(p: PreferencesEntity, save: (PreferencesEntity) -> Unit) {
    // Ordre d'édition : une ligne ne saute pas quand son heure change (structure lue triée ailleurs).
    val slots = p.editedDayStructure?.takeIf { it.isNotEmpty() }
    FormSection(
        stringResource(R.string.structure_de_la_journee),
        stringResource(if (slots != null) R.string.calee_sur_ton_nombre_de_repas_et else R.string.l_ia_choisit_les_repas_et_leurs),
    ) {
        Segmented(slots != null, listOf(false, true), { stringResource(if (it) R.string.manuel else R.string.automatique) }, Modifier.testTag("dayStructureMode")) { manual ->
            save(p.withDayStructure(if (manual) DayStructure.suggested(p.mealsPerDay, p.eatingWindow) else null))
        }
        slots?.forEachIndexed { index, slot ->
            RowDivider()
            Row(Modifier.fillMaxWidth().testTag("daySlot-$index"), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) {
                    PickerRow("", slot.type, MealType.entries, { mealTypeLabel(it) }) { type ->
                        save(p.withDayStructure(slots.toMutableList().also { it[index] = slot.copy(type = type) }))
                    }
                }
                Box(Modifier.width(140.dp)) {
                    TimeRow(stringResource(R.string.heure), slot.minutes) { minutes ->
                        save(p.withDayStructure(slots.toMutableList().also { it[index] = DaySlot(slot.type, minutes) }))
                    }
                }
            }
        }
    }
}

/** Jeûne intermittent (spec 015) : premier et dernier repas. */
@Composable
private fun FastingSection(p: PreferencesEntity, save: (PreferencesEntity) -> Unit) {
    val window = p.eatingWindow
    fun update(next: EatingWindow?): PreferencesEntity {
        val updated = p.withEatingWindow(next)
        // Structure manuelle recalée sur la nouvelle fenêtre.
        return if (p.dayStructure != null) updated.withDayStructure(DayStructure.suggested(p.mealsPerDay, next)) else updated
    }
    FormSection(
        stringResource(R.string.jeune_2558),
        if (window != null) stringResource(R.string.repas_entre_et_de_jeune_s_applique, Format.clock(window.startMinutes), Format.clock(window.endMinutes), Format.duration(window.fastingMinutes))
        else stringResource(R.string.tous_les_repas_dans_une_fenetre_horaire),
    ) {
        ToggleRow(stringResource(R.string.jeune_intermittent), window != null, Modifier.testTag("fastingToggle")) {
            save(update(if (it) EatingWindow(12 * 60, 19 * 60 + 30) else null))
        }
        if (window != null) {
            RowDivider()
            TimeRow(stringResource(R.string.premier_repas), window.startMinutes, Modifier.testTag("fastingStart")) { save(update(EatingWindow(it, window.endMinutes))) }
            RowDivider()
            TimeRow(stringResource(R.string.dernier_repas), window.endMinutes, Modifier.testTag("fastingEnd")) { save(update(EatingWindow(window.startMinutes, it))) }
        }
    }
}

/** Budget courses de la semaine et dépassement toléré (FR-201, FR-202). */
@Composable
internal fun BudgetSection(p: PreferencesEntity, save: (PreferencesEntity) -> Unit, level: app.shreddish.core.PriceLevel, resetPrices: () -> Unit, minimum: Double?, portions: Double = 1.0) {
    // Budget saisi pour une portion (2026-12-15) : bornes et raccourcis d'une portion, quel que soit le foyer.
    val BUDGET_RANGE = level.budgetRange(1.0)
    val BUDGET_PRESETS = level.budgetPresets(1.0)
    val settings = p.settings()
    // Budget sous le minimum du pays (ancien réglage, foyer agrandi) : remonté au minimum (FR-2409).
    androidx.compose.runtime.LaunchedEffect(BUDGET_RANGE.start) { if (p.weeklyBudget < BUDGET_RANGE.start) save(p.copy(weeklyBudget = BUDGET_RANGE.start)) }
    fun budget(value: Double) = save(p.copy(weeklyBudget = value.coerceIn(BUDGET_RANGE)))
    FormSection(stringResource(R.string.budget_courses), footerContent = {
        val note = androidx.compose.material3.MaterialTheme.typography.bodySmall
        Text(stringResource(R.string.plafond_par_portion_minimum_pour_tes_proteines, Format.money(p.budgetCeilingPerPortion), Format.money(BUDGET_RANGE.start, whole = true)), style = note, color = Theme.palette.muted)
        // Budget du foyer : le montant saisi vaut pour une portion, le total suit le nombre de portions.
        Text(
            if (portions > 1) stringResource(R.string.pour_ton_foyer_de_budget_de_par, Format.portion(portions), Format.money(settings.budget(7, portions)), Format.money(settings.budgetCeiling(7, portions)))
            else stringResource(R.string.montant_pour_une_personne_si_ton_foyer),
            style = note, color = Theme.palette.muted, modifier = Modifier.testTag("budgetHouseholdNote"),
        )
        // Minimum du foyer comparé au plafond du foyer, montré par portion comme le budget saisi.
        if (minimum != null && settings.budgetCeiling(7, portions) < minimum) {
            Text(stringResource(R.string.minimum_estime_pour_tes_cibles_environ_par, Format.money(minimum / maxOf(portions, 1.0), whole = true)), style = note, color = Theme.palette.tomato, modifier = Modifier.testTag("budgetFloorNote"))
        }
        Text(stringResource(R.string.paquets_entiers_une_semaine_peut_depasser_la), style = note, color = Theme.palette.muted)
        Text(
            when {
                level.isCalibrated -> androidx.compose.ui.res.pluralStringResource(R.plurals.prix_ajustes_a_tes_derniers_tickets_de, level.receiptCount, level.receiptCount, Format.percent(level.adjustmentPercent / 100.0, signed = true))
                level.region.baseFactor != 1.0 -> stringResource(R.string.prix_moyens_releves_en_france_open_prices_00fa)
                else -> stringResource(R.string.prix_moyens_releves_en_france_open_prices_c90a)
            },
            style = note, color = Theme.palette.muted,
        )
        if (level.isCalibrated) androidx.compose.material3.TextButton(onClick = resetPrices, modifier = Modifier.testTag("resetPriceCalibration")) {
            Text(stringResource(R.string.revenir_aux_prix_moyens), color = Theme.palette.accent)
        }
    }) {
        var text by remember(p.weeklyBudget) { mutableStateOf(Format.number(p.weeklyBudget, 2)) }
        FormRow(stringResource(R.string.par_semaine_et_par_portion_a880)) {
            // Symbole placé comme dans les montants de la langue (« €60 », « 60 € »), comme iOS.
            val symbol = java.util.Currency.getInstance(level.region.currency).getSymbol(java.util.Locale.getDefault())
            val leads = Format.currencyLeads
            // Symbole devant : champ à la largeur du montant mesurée (taille de police de l'utilisateur comprise),
            // collé au symbole (« €60 ») ; la largeur intrinsèque d'un champ aligné à droite le décalait (spec 032 S-23).
            val measurer = androidx.compose.ui.text.rememberTextMeasurer()
            val bodyLarge = MaterialTheme.typography.bodyLarge
            val amountWidth = with(androidx.compose.ui.platform.LocalDensity.current) {
                measurer.measure(text.ifEmpty { "60" }, bodyLarge, maxLines = 1, softWrap = false).size.width.toDp() + 4.dp
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(if (leads) 1.dp else 8.dp)) {
                if (leads) Text(symbol, style = MaterialTheme.typography.titleMedium, color = Theme.palette.ink)
                InlineField(text, { text = it; Format.parse(it)?.let { v -> if (v in BUDGET_RANGE) save(p.copy(weeklyBudget = v)) } }, "60",
                    (if (leads) Modifier.width(amountWidth.coerceIn(24.dp, 160.dp)) else Modifier.width(110.dp)).testTag("weeklyBudget"),
                    number = true, align = TextAlign.End)
                if (!leads) Text(symbol, style = MaterialTheme.typography.titleMedium, color = Theme.palette.ink)
            }
        }
        Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(Format.money(BUDGET_RANGE.start, whole = true), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
            app.shreddish.ui.IOSSlider(
                p.weeklyBudget.toFloat(), { budget(Math.rint(it.toDouble())) }, BUDGET_RANGE.start.toFloat()..BUDGET_RANGE.endInclusive.toFloat(),
                Modifier.weight(1f).padding(horizontal = 8.dp).testTag("budgetSlider"),
            )
            Text(Format.money(BUDGET_RANGE.endInclusive, whole = true), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            for (preset in BUDGET_PRESETS) {
                val selected = p.weeklyBudget == preset
                Box(
                    Modifier.weight(1f).heightIn(min = 40.dp).background(if (selected) Theme.palette.accent else Theme.palette.paper, RoundedCornerShape(50))
                        .clickable { budget(preset) }.testTag("budgetPreset-${preset.toInt()}"),
                    contentAlignment = Alignment.Center,
                ) {
                    // Grande police : montant réduit sur une ligne plutôt que coupé (« €10 / 0 »).
                    app.shreddish.ui.FitText(
                        Format.money(preset, whole = true), MaterialTheme.typography.bodyLarge, Modifier.padding(horizontal = 4.dp),
                        color = if (selected) Theme.palette.onAccent else Theme.palette.ink, fontWeight = FontWeight.SemiBold, minScale = 0.5f,
                    )
                }
            }
        }
        RowDivider()
        PickerRow(stringResource(R.string.plafond_527e), p.tolerance, TOLERANCES,
            { if (it == 0.0) stringResource(R.string.egal_au_budget) else "+" + Format.percent(it) }, Modifier.testTag("budgetTolerance")) { save(p.copy(tolerance = it)) }
    }
}

/** « Chocolat · Dose de 30 g · … » (`SupplementsSection.summary` iOS). */
@Composable
private fun supplementSummary(info: SupplementInfo, name: String): String {
    val values = when (info.resolvedKind(name)) {
        SupplementKind.MACRO -> {
            val serving = info.servingG
            if (serving == null) {
                info.proteinPerServingG?.let { stringResource(R.string.g_de_proteines_par_dose, Format.number(it)) } ?: stringResource(R.string.preciser_les_valeurs_par_dose)
            } else {
                // Abréviations traduites (P · G · L en français, P · C · F en anglais).
                val grams = { value: Double -> "${Format.number(value)}\u00A0g" }
                listOfNotNull(
                    stringResource(R.string.dose_de_g, Format.number(serving)), info.kcalPerServing?.let { "${Format.number(it, 0)} kcal" },
                    info.proteinPerServingG?.let { stringResource(R.string.p, grams(it)) }, info.carbsPerServingG?.let { stringResource(R.string.g_4c2d, grams(it)) },
                    info.fatPerServingG?.let { stringResource(R.string.l_4a79, grams(it)) },
                ).joinToString(" · ")
            }
        }
        SupplementKind.DOSE -> info.doseAmount?.let {
            val perDay = info.dosesPerDay ?: 1
            stringResource(R.string.par_prise_a84c, Labels.amount(info.doseUnit ?: SupplementUnit.G, it)) + ", " +
                pluralStringResource(R.plurals.fois_par_jour, perDay, perDay)
        } ?: stringResource(R.string.preciser_la_dose)
    }
    val flavor = info.flavor?.takeIf { it.isNotEmpty() } ?: return values
    return Format.capitalizedFirst(flavor) + " · " + values
}

/** Détail d'un complément selon sa nature (spec 007), enregistré à la saisie. */
@Composable
fun SupplementScreen(name: String, preferences: PreferencesEntity, save: (PreferencesEntity) -> Unit, back: () -> Unit) {
    val info = preferences.supplementInfo(name)
    fun update(next: SupplementInfo) = save(preferences.withSupplementInfo(name, next))
    val kind = info.resolvedKind(name)
    PushedScreen(app.shreddish.ui.FoodNames.label(name), back, inline = true) {
        FormSection(
            footer = stringResource(if (kind == SupplementKind.MACRO) R.string.calories_et_macros_comptees_gout_respecte_dans else R.string.aucune_calorie_prise_placee_dans_un_repas),
        ) {
            PickerRow(stringResource(R.string.type), kind, SupplementKind.entries,
                { stringResource(if (it == SupplementKind.MACRO) R.string.apporte_des_macros else R.string.dose_simple) }, Modifier.testTag("supplementKind")) { update(info.copy(kind = it)) }
            RowDivider()
            var flavor by remember { mutableStateOf(info.flavor ?: "") }
            InlineField(flavor, { flavor = it; update(info.copy(flavor = it.ifEmpty { null })) }, stringResource(R.string.gout_ex_chocolat_vanille),
                Modifier.fillMaxWidth().testTag("supplementFlavor"))
        }
        if (kind == SupplementKind.MACRO) {
            FormSection(stringResource(R.string.par_dose), stringResource(R.string.valeurs_de_l_etiquette)) {
                NumberRow(stringResource(R.string.taille_d_une_dose), info.servingG, "g", Modifier.testTag("servingSize")) { update(info.copy(servingG = it)) }
                RowDivider()
                NumberRow(stringResource(R.string.calories), info.kcalPerServing, "kcal", Modifier.testTag("kcalPerServing")) { update(info.copy(kcalPerServing = it)) }
                RowDivider()
                NumberRow(stringResource(R.string.proteines_3171), info.proteinPerServingG, "g", Modifier.testTag("proteinPerServing")) { update(info.copy(proteinPerServingG = it)) }
                RowDivider()
                NumberRow(stringResource(R.string.glucides_5e60), info.carbsPerServingG, "g", Modifier.testTag("carbsPerServing")) { update(info.copy(carbsPerServingG = it)) }
                RowDivider()
                NumberRow(stringResource(R.string.lipides_ad09), info.fatPerServingG, "g", Modifier.testTag("fatPerServing")) { update(info.copy(fatPerServingG = it)) }
            }
        } else {
            FormSection(stringResource(R.string.dose)) {
                NumberRow(stringResource(R.string.par_prise_804f), info.doseAmount, "", Modifier.testTag("doseAmount"), digits = 2) { update(info.copy(doseAmount = it)) }
                RowDivider()
                PickerRow(stringResource(R.string.unite), info.doseUnit ?: SupplementUnit.G, SupplementUnit.entries, { Labels.unit(it) }) { update(info.copy(doseUnit = it)) }
                RowDivider()
                val perDay = info.dosesPerDay ?: 1
                StepperRow(pluralStringResource(R.plurals.prises_par_jour_ad99, perDay, perDay), perDay, 1..4) { update(info.copy(dosesPerDay = it)) }
            }
        }
    }
}
