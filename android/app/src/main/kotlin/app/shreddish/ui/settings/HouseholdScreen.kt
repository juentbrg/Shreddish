package app.shreddish.ui.settings

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import app.shreddish.ui.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.data.Household
import app.shreddish.data.MemberEntity
import app.shreddish.ui.Format
import app.shreddish.ui.market.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.LocalDate

private val MemberEntity.shownName: String @Composable get() = name.ifEmpty { stringResource(R.string.sans_nom) }

/** Foyer (`HouseholdView`, spec 017 FR-1704) : une assiette par personne autour de la table, mêmes plats, courses pour tout le foyer. */
@Composable
fun HouseholdScreen(
    members: List<MemberEntity>, edit: (String?) -> Unit, back: () -> Unit, todayKcal: Map<String, Double> = emptyMap(), openJournal: (String) -> Unit = {},
) = SubPage(stringResource(R.string.mon_foyer), back, subtitle = stringResource(R.string.memes_repas_pour_tout_le_monde_quantites), tint = Theme.palette.plum, spacing = 28.dp) {
    Column(verticalArrangement = Arrangement.spacedBy(14.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Table(members, edit)
        if (members.isEmpty()) {
            MarketButton(stringResource(R.string.ajouter_une_personne), Modifier.testTag("addMember"), icon = "plus") { edit(null) }
            NoteText(stringResource(R.string.quantites_courses_et_budget_s_adaptent_a), align = TextAlign.Center)
        } else {
            NoteText(pluralStringResource(R.plurals.personnes_99ce, members.size + 1, members.size + 1) + ", " + stringResource(R.string.par_repas_5c08, Format.portion(Household.portions(members))), align = TextAlign.Center)
            NoteText(stringResource(R.string.tes_macros_restent_calculees_pour_ta_portion), align = TextAlign.Center)
        }
    }
    if (members.isNotEmpty()) PageSection(stringResource(R.string.journal_du_foyer), stringResource(R.string.aujourd_hui_baca)) {
        val today = LocalDate.now()
        RowCard {
            members.forEachIndexed { index, member ->
                val kcal = Format.kcal(todayKcal[member.id] ?: 0.0)
                val target = member.targets(today)?.targetKcal
                MarketRow(
                    member.shownName, Modifier.tap(pressed = 0.98f) { openJournal(member.id) }.testTag("memberJournal-${member.name}"),
                    detail = if (target == null) kcal else stringResource(R.string.sur_776b, kcal, Format.number(target.toDouble(), 0)), leading = { PersonBadge(member.name, index + 1, side = 44.dp) },
                ) { RowChevron() }
            }
        }
        SideNote(stringResource(R.string.ce_que_chacun_a_mange_aujourd_hui))
    }
}

@Composable
private fun Table(members: List<MemberEntity>, edit: (String?) -> Unit) = SoftCard(Theme.palette.budget) {
    val ink = Theme.palette.budget.ink
    val seats = buildList<@Composable () -> Unit> {
        add { Seat(stringResource(R.string.toi), 0, 1.0) }
        members.forEachIndexed { index, member -> add { Seat(member.shownName, index + 1, member.portion, Modifier.tap { edit(member.id) }.testTag("member-${member.name}")) } }
        if (members.isEmpty()) add { Box(Modifier.size(96.dp).dashedCircle(ink.copy(alpha = 0.5f))) }
        else add {
            val label = stringResource(R.string.ajouter_une_personne)
            Column(Modifier.tap(label = label) { edit(null) }.testTag("addMember"), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
                Box(Modifier.size(84.dp).dashedCircle(ink.copy(alpha = 0.5f)), contentAlignment = Alignment.Center) { Ico("plus", 26.dp, tint = ink) }
                Text(stringResource(R.string.ajouter_87c5), style = Type.body(FontWeight.Bold), color = ink)
            }
        }
    }
    Column(Modifier.animateContentSize(), Arrangement.spacedBy(18.dp)) {
        for (pair in seats.chunked(2)) Row(verticalAlignment = Alignment.CenterVertically) {
            pair.forEach { seat -> Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { seat() } }
            if (pair.size == 1) Spacer(Modifier.weight(1f))
        }
    }
}

private fun Modifier.dashedCircle(color: Color) = drawBehind {
    val line = 3.dp.toPx()
    drawCircle(color, size.minDimension / 2 - line / 2, style = Stroke(line, pathEffect = PathEffect.dashPathEffect(floatArrayOf(7.dp.toPx(), 7.dp.toPx()))))
}

/** Assiette dont la taille suit la portion. */
@Composable
private fun Seat(name: String, index: Int, portion: Double, modifier: Modifier = Modifier) {
    val side by animateDpAsState((74 + 48 * portion.coerceIn(0.25, 1.5) / 1.5 * 1.1).dp, spring(dampingRatio = 0.6f, stiffness = 300f), label = "seat")
    val p = Theme.palette
    Column(modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Box(Modifier.size(side).cardBackground(side / 2), contentAlignment = Alignment.Center) {
            Box(Modifier.size(side * 0.76f).border(2.dp, p.line, CircleShape))
            PersonBadge(name, index, side = side * 0.56f)
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(name, style = Type.body(FontWeight.Bold), color = p.ink, textAlign = TextAlign.Center)
            Text(Format.portion(portion), style = Type.note(), color = p.budget.ink)
        }
    }
}
