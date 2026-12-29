package app.shreddish.ui.settings

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.FoodArt
import app.shreddish.core.PriceCatalog
import app.shreddish.core.Variety
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.PreferencesEntity.ListField
import app.shreddish.ui.FoodNames
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.Suggestions
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.LocalDate

private enum class Taste { NEUTRAL, LIKED, BANNED }

/** Goûts : façon de manger (spec 027, FR-2719), aliments aimés et bannis d'un toucher. */
@Composable
fun TastesPage(
    preferences: PreferencesEntity, save: (PreferencesEntity) -> Unit, variety: Variety?, adapted: Variety?, setVariety: (Variety?) -> Unit, back: () -> Unit,
) {
    val p = preferences
    var searching by rememberSaveable { mutableStateOf(false) }
    val liked = p.likedFoods
    val banned = p.excludedFoods
    SubPage(stringResource(R.string.gouts), back, tint = Theme.palette.leaf, spacing = 28.dp) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            SectionHead(stringResource(R.string.comment_tu_veux_manger))
            VarietyCard(variety, adapted, setVariety)
        }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            val counts = stringResource(R.string.aimes_bannis, liked.size, banned.size)
            SectionHead(stringResource(R.string.aimes_et_bannis), trailing = {
                Row(Modifier.clearAndSetSemantics { contentDescription = counts }, Arrangement.spacedBy(6.dp)) {
                    Tag("${liked.size}", icon = "heart", tint = Theme.palette.leaf)
                    Tag("${banned.size}", icon = "ban", tint = Theme.palette.action)
                }
            })
            NoteText(stringResource(R.string.touche_une_fois_aime_deux_fois_jamais), Modifier.padding(horizontal = 4.dp))
            // Ordre stable : aliments ajoutés par la recherche ou bannis ailleurs, puis suggestions.
            val popular = Suggestions.foods.take(30)
            TileGrid(100.dp, spacing = 12.dp) {
                for (food in (liked + banned).filterNot(popular::has) + popular) {
                    val taste = if (liked.has(food)) Taste.LIKED else if (banned.has(food)) Taste.BANNED else Taste.NEUTRAL
                    TasteTile(food, taste) {
                        val clean = p.withList(ListField.LIKED, liked.without(food)).withList(ListField.EXCLUDED, banned.without(food))
                        save(when (taste) {
                            Taste.NEUTRAL -> clean.withList(ListField.LIKED, liked.without(food) + food)
                            Taste.LIKED -> clean.withList(ListField.EXCLUDED, banned.without(food) + food)
                            Taste.BANNED -> clean
                        })
                    }
                }
            }
            MarketButton(stringResource(R.string.chercher_un_aliment), Modifier.testTag("searchTaste"), icon = "search", kind = ButtonKind.Card) { searching = true }
            NoteText(stringResource(R.string.tu_peux_aussi_bannir_par_appui_long), Modifier.padding(horizontal = 4.dp))
        }
    }
    if (searching) {
        val foods = remember { (Suggestions.foods + PriceCatalog.shared.productsById.values.map { it.label }).distinct() }
        AddItemSheet(stringResource(R.string.chercher_un_aliment), stringResource(R.string.ex_baguette), foods, liked + banned, { searching = false }, showsArt = true) { save(p.withList(ListField.LIKED, liked + it)) }
    }
}

@Composable
private fun TasteTile(food: String, taste: Taste, cycle: () -> Unit) {
    val view = rememberHapticView()
    val p = Theme.palette
    val tint = if (taste == Taste.LIKED) p.leaf else p.action
    val spoken = when (taste) { Taste.LIKED -> stringResource(R.string.aime); Taste.BANNED -> stringResource(R.string.banni_4bc5); Taste.NEUTRAL -> "" }
    Box(
        Modifier.tap { Haptics.tick(view); cycle() }.semantics(mergeDescendants = true) { stateDescription = spoken }.testTag("taste-$food")
            .fillMaxWidth().heightIn(min = 112.dp).then(if (taste == Taste.NEUTRAL) Modifier.cardBackground(24.dp) else Modifier.background(tint.soft, RoundedCornerShape(24.dp))),
        contentAlignment = Alignment.Center,
    ) {
        Column(Modifier.padding(horizontal = 6.dp, vertical = 10.dp), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
            FoodImage(remember(food) { FoodArt.art(food) }, 48.dp, if (taste == Taste.BANNED) Modifier.alpha(0.5f) else Modifier)
            Text(FoodNames.label(food), style = Type.sub(FontWeight.SemiBold), color = p.ink, textAlign = TextAlign.Center)
        }
        if (taste != Taste.NEUTRAL) Ico(if (taste == Taste.LIKED) "heart" else "ban", 20.dp, Modifier.align(Alignment.TopEnd).padding(10.dp), tint = tint.ink)
    }
}

/**
 * Façon de manger (FR-2719, FR-2720) : automatique selon le budget, routine, équilibré, varié ; une pastille par jour montre combien de
 * plats changent. `compact` : premier lancement, choix seul.
 */
@Composable
fun VarietyCard(choice: Variety?, adapted: Variety?, setVariety: (Variety?) -> Unit, compact: Boolean = false) {
    val shown = choice ?: adapted ?: Variety.BALANCED
    val bar = @Composable {
        SegmentBar(listOf(
            Segment<Variety?>(null, stringResource(R.string.auto), "variety-auto"), Segment(Variety.ROUTINE, stringResource(R.string.routine), "variety-routine"),
            Segment(Variety.BALANCED, stringResource(R.string.equilibre), "variety-balanced"), Segment(Variety.VARIED, stringResource(R.string.varie), "variety-varied"),
        ), choice, Modifier.testTag("varietyPicker"), setVariety)
    }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        if (compact) bar() else MarketCard(spacing = 14.dp) {
            VarietyWeek(shown)
            bar()
            Text(when (shown) {
                Variety.ROUTINE -> if (choice == null) stringResource(R.string.selon_ton_budget_serre_pour_l_instant) else stringResource(R.string.manger_souvent_la_meme_chose_ne_te)
                Variety.BALANCED -> if (choice == null) stringResource(R.string.selon_ton_budget_quelques_repas_qui_reviennent) else stringResource(R.string.quelques_repas_qui_reviennent_des_proteines_qui)
                Variety.VARIED -> if (choice == null) stringResource(R.string.selon_ton_budget_confortable_des_repas_toujours) else stringResource(R.string.des_repas_toujours_differents_et_plus_de)
            }, style = Type.sub(), color = Theme.palette.muted)
        }
        // Choix plus varié que ce que permet le budget : prévenu, comme pour les protéines.
        if (choice != null && adapted != null && choice.rank > adapted.rank) {
            NoticeCard(stringResource(R.string.avec_ce_reglage_ton_budget_risque_de_57b3), icon = "alert")
        }
    }
}

private val DOTS = listOf(0xFFDB5630, 0xFFE0A020, 0xFF3B9157, 0xFF4A80C4, 0xFF7A56B8, 0xFFC98A34, 0xFFD97F6C)

@Composable
private fun VarietyWeek(variety: Variety) {
    val days = when (variety) {
        Variety.ROUTINE -> listOf(0, 1, 0, 1, 0, 1, 0)
        Variety.BALANCED -> listOf(0, 1, 2, 0, 1, 3, 2)
        Variety.VARIED -> listOf(0, 1, 2, 3, 4, 5, 6)
    }
    val today = LocalDate.now()
    Row(Modifier.fillMaxWidth().clearAndSetSemantics {}) {
        days.forEachIndexed { index, dish ->
            val color by animateColorAsState(Color(DOTS[dish]), tween(320, delayMillis = index * 30), label = "dot")
            Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
                Box(Modifier.size(38.dp).background(Theme.palette.well, CircleShape).padding(6.dp).background(color, CircleShape))
                CapFont(1.4f) { Text(Format.weekdayShort(today.plusDays(index.toLong())).take(2), style = Type.note(), color = Theme.palette.muted) }
            }
        }
    }
}
