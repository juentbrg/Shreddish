package app.shreddish.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.BudgetGuide
import app.shreddish.core.BudgetHack
import app.shreddish.core.MacroTotals
import app.shreddish.core.PriceCatalog
import app.shreddish.core.ShoppingHabits
import app.shreddish.ui.Format
import app.shreddish.ui.FormSection
import app.shreddish.ui.PickerRow
import app.shreddish.ui.PillButton
import app.shreddish.ui.RowDivider
import app.shreddish.ui.ToggleRow
import app.shreddish.ui.shopping.prepText
import app.shreddish.ui.market.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type

/** Textes des astuces d'achat (portage de `HackText`, spec 027 FR-2715). */
object HackText {
    @Composable
    fun title(hack: BudgetHack) = when (hack.id) {
        "poulet filet" -> stringResource(R.string.poulet_entier_a_decouper)
        "porc filet mignon" -> stringResource(R.string.roti_de_porc_a_degraisser)
        "gluten ble" -> stringResource(R.string.seitan_maison)
        "soja texture" -> stringResource(R.string.soja_texture)
        else -> app.shreddish.ui.FoodNames.label(hack.label)
    }

    /** Préparation et prix : au kg préparé face au morceau courant, ou pour 100 g de protéines face au filet. */
    @Composable
    fun detail(hack: BudgetHack): String {
        val level = Format.level
        return when (hack.kind) {
            BudgetHack.Kind.CUT -> {
                val smartBuy = PriceCatalog.shared.smartBuy(hack.id) ?: return ""
                stringResource(R.string.au_lieu_de_environ_le_kg_une, app.shreddish.ui.FoodNames.label(smartBuy.original.label), Format.money(level.local(smartBuy.perKg)), Format.money(level.local(smartBuy.originalPerKg))) +
                    " " + prepText(smartBuy)
            }
            BudgetHack.Kind.HOMEMADE -> {
                val how = if (hack.id == "gluten ble") {
                    stringResource(R.string.gluten_de_ble_petri_avec_du_bouillon) + " " + stringResource(R.string.pas_de_gluten_en_rayon_farine_a)
                } else {
                    stringResource(R.string.proteines_de_soja_sechees_rehydratees_10_min)
                }
                val name = BudgetGuide.HACK_PRODUCTS[hack.id]
                val price = BudgetGuide.make(REFERENCE, accepted = setOf(hack.id)).proteins.firstOrNull { it.name == name }?.eurPer100gProtein
                val filet = BudgetGuide.make(REFERENCE).proteins.firstOrNull { it.name == "Filet de poulet" }?.eurPer100gProtein
                if (price == null || filet == null) how
                else how + " " + stringResource(R.string.environ_les_100_g_de_proteines_contre, Format.money(level.local(price)), Format.money(level.local(filet)))
            }
        }
    }

    /** Cibles quelconques : les prix pour 100 g de protéines n'en dépendent pas. */
    private val REFERENCE = MacroTotals(2000.0, 150.0, 200.0, 70.0)
}

/** Habitudes d'achat (spec 024, FR-2407) : magasin et gamme. */
@Composable
fun ShoppingHabitsSection(habits: ShoppingHabits, change: (ShoppingHabits) -> Unit) {
    // Pas « Tes courses » : déjà le titre de l'étape de l'onboarding qui montre cette section (comme iOS).
    FormSection(stringResource(R.string.magasin_et_gamme), stringResource(R.string.ajuste_les_prix_estimes_la_proximite_coute)) {
        PickerRow(stringResource(R.string.magasin), habits.store, ShoppingHabits.Store.entries, {
            stringResource(if (it == ShoppingHabits.Store.SUPERMARKET) R.string.hyper_ou_supermarche else R.string.proximite_centre_ville)
        }, Modifier.testTag("shoppingStore")) { change(habits.copy(store = it)) }
        RowDivider()
        PickerRow(stringResource(R.string.gamme), habits.range, ShoppingHabits.Range.entries, {
            stringResource(when (it) {
                ShoppingHabits.Range.BUDGET -> R.string.premier_prix_marque_du_magasin
                ShoppingHabits.Range.MIXED -> R.string.un_peu_de_tout
                ShoppingHabits.Range.BRANDS -> R.string.grandes_marques
            })
        }, Modifier.testTag("shoppingRange")) { change(habits.copy(range = it)) }
    }
}

/** Astuces d'achat activées ou non (FR-2715) : mêmes réponses que la carte des courses. */
@Composable
fun BudgetHacksSection(choices: Map<String, Boolean>, decide: (String, Boolean) -> Unit) {
    FormSection(stringResource(R.string.astuces_pour_payer_moins), stringResource(R.string.proposees_jamais_imposees_les_repas_n_en)) {
        BudgetHack.available().forEachIndexed { index, hack ->
            if (index > 0) RowDivider()
            ToggleRow(HackText.title(hack), choices[hack.id] == true, Modifier.testTag("hack-${hack.id}"), detail = HackText.detail(hack)) { decide(hack.id, it) }
        }
    }
}

/**
 * Astuces proposées avant de générer quand le budget est serré (FR-2715), à cocher selon ce que l'utilisateur se sent
 * de faire. `offers` : astuce et baisse du minimum estimée à l'ouverture, liste figée.
 */
@Composable
fun HackOffers(offers: List<Pair<BudgetHack, Double>>, checked: Set<String>, check: (String, Boolean) -> Unit) {
    if (offers.isEmpty()) return
    val tint = Theme.palette.budget
    SoftCard(tint, Modifier.testTag("hackOffers")) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                Ico("bulb", 24.dp, tint = tint.ink)
                Text(stringResource(R.string.astuces_pour_tenir_ce_budget), Modifier.semantics { heading() }, style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink)
            }
            Text(stringResource(R.string.coche_celles_que_tu_te_sens_de), style = Type.note(), color = tint.ink)
            for ((hack, gain) in offers) {
                val on = hack.id in checked
                Row(
                    Modifier.fillMaxWidth().semantics(mergeDescendants = true) { selected = on }.tap(pressed = 0.98f) { check(hack.id, !on) }.testTag("acceptHack-${hack.id}"),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    CheckCircle(on)
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                        Text(HackText.title(hack), style = Type.body(FontWeight.Bold), color = Theme.palette.ink)
                        Text(HackText.detail(hack), style = Type.sub(), color = Theme.palette.muted)
                        Text(stringResource(R.string.environ_de_moins_sur_le_minimum, Format.money(gain, whole = true)), style = Type.note(FontWeight.SemiBold), color = Theme.palette.ink)
                    }
                }
            }
        }
    }
}

/** Astuce d'économie du jour sur l'accueil (FR-2716) : une par jour, masquée jusqu'au lendemain. */
@Composable
fun SavingTipCard(dayNumber: Long, hide: () -> Unit) {
    val tips = listOf(
        R.string.premier_prix_ou_marque_du_magasin_riz, R.string.legumes_surgeles_meme_apport_que_le_frais,
        R.string.lentilles_pois_chiches_haricots_secs_environ_4, R.string.rayon_des_dates_courtes_viande_et_laitages,
        R.string.gros_formats_pour_ce_qui_se_garde, R.string.whey_pratique_mais_a_son_prix_courant,
        R.string.poulet_entier_roti_de_porc_seitan_maison,
    )
    val ink = Theme.palette.budget.ink
    Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp).testTag("savingTip"), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Ico("bulb", 22.dp, tint = ink)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(stringResource(R.string.astuce_economie), style = Type.note(FontWeight.Bold), color = ink)
            Text(stringResource(tips[(dayNumber % tips.size).toInt()]), style = Type.note(), color = Theme.palette.muted)
        }
        RoundButton(stringResource(R.string.masquer), "x", Modifier.offset(y = (-11).dp), RoundKind.CLEAR, tint = Theme.palette.muted, onClick = hide)
    }
}
