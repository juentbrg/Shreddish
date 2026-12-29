package app.shreddish.ui.settings

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Goal
import app.shreddish.core.MemberActivity
import app.shreddish.core.Sex
import app.shreddish.data.MemberEntity
import app.shreddish.data.MemberWeightEntity
import app.shreddish.data.dayOf
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.market.*
import app.shreddish.ui.profile.BodyCard
import app.shreddish.ui.profile.DailyActivityPicker
import app.shreddish.ui.profile.GoalPicker
import app.shreddish.ui.profile.ProfileDraft
import app.shreddish.ui.profile.TrainingCard
import app.shreddish.ui.profile.draftSaver
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.LocalDate

/** Ajout ou modification d'une personne : portion choisie sur l'assiette, ou calculée depuis son profil. */
@Composable
fun MemberSheet(member: MemberEntity?, mainKcal: Int, save: (MemberEntity) -> Unit, delete: (MemberEntity) -> Unit, back: () -> Unit, weights: List<MemberWeightEntity>) {
    val today = LocalDate.now()
    val base = remember { member ?: MemberEntity() }
    var name by rememberSaveable { mutableStateOf(base.name) }
    var portion by rememberSaveable { mutableStateOf(base.portion) }
    var useProfile by rememberSaveable { mutableStateOf(base.hasProfile) }
    var allergies by rememberSaveable { mutableStateOf(base.allergies) }
    var body by rememberSaveable(stateSaver = draftSaver) {
        val activity = MemberActivity.decode(base.activityRaw) ?: MemberActivity.STANDARD
        mutableStateOf(ProfileDraft(
            Sex.entries.firstOrNull { it.raw == base.sexRaw } ?: Sex.FEMALE, base.birthEpochDay ?: today.minusYears(30).toEpochDay(),
            base.heightCm?.let { Format.number(it, 0) } ?: "", base.weightKg?.let { Format.number(it) } ?: "", activity.daily, activity.training, base.goalRaw?.let(Goal::of) ?: Goal.RECOMP,
        ))
    }
    var removing by rememberSaveable { mutableStateOf(false) }
    // Valeur enregistrée reprise : une activité non modifiée garde son calcul (ancien niveau compris).
    fun filled(target: MemberEntity) = target.copy(
        sexRaw = body.sex.raw, birthEpochDay = body.birthEpochDay, heightCm = Format.parse(body.height), weightKg = Format.parse(body.weight),
        activityRaw = MemberActivity.encode(MemberActivity(body.dailyActivity, body.training), base.activityRaw), goalRaw = body.goal.raw,
    )
    val draft = filled(base).takeIf { it.targets(today) != null }
    val subtitle = if (!useProfile) null else draft?.targets(today)?.let {
        stringResource(R.string.par_jour_ed50, Format.kcal(it.targetKcal.toDouble()), Format.portion(draft.refreshedPortion(mainKcal, today).portion))
    } ?: stringResource(R.string.taille_et_poids_pour_calculer_sa_portion)
    SheetPage(if (member == null) stringResource(R.string.nouvelle_personne) else stringResource(R.string.modifier), subtitle = subtitle, closeLabel = stringResource(R.string.annuler), close = back, spacing = 22.dp, footer = {
        MarketButton(stringResource(R.string.enregistrer), Modifier.testTag("saveMember"), enabled = name.isNotBlank() && (!useProfile || draft != null)) {
            val named = base.copy(name = name.trim()).withAllergies(allergies)
            save(if (useProfile) filled(named).refreshedPortion(mainKcal, today) else named.copy(sexRaw = null, heightCm = null, weightKg = null, portion = portion))
            back()
        }
    }) {
        FieldBox(name, { name = it }, Modifier.testTag("memberName"), label = stringResource(R.string.prenom), placeholder = stringResource(R.string.prenom), keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, imeAction = ImeAction.Done))
        if (!useProfile) Plate(portion) { portion = it }
        RowCard { SwitchRow(stringResource(R.string.calculer_sa_portion), useProfile, Modifier.testTag("memberUseProfile"), stringResource(R.string.depuis_sa_taille_son_poids_et_son)) { useProfile = it } }
        if (useProfile) {
            BodyCard(body, today) { body = it }
            SheetSection(stringResource(R.string.objectif_47d1)) { GoalPicker(body.goal) { body = body.copy(goal = it) } }
            // Même échelle que l'onboarding : activité hors sport, puis entraînement.
            SheetSection(stringResource(R.string.au_quotidien_hors_sport)) { DailyActivityPicker(body.dailyActivity, Modifier.testTag("memberDailyActivity")) { body = body.copy(dailyActivity = it) } }
            SheetSection(stringResource(R.string.entrainement)) { TrainingCard(body.training, Format.parse(body.weight)) { body = body.copy(training = it) } }
        }
        SheetSection(stringResource(R.string.ses_allergies)) {
            AllergyPicker(allergies) { allergies = it }
            SideNote(stringResource(R.string.memes_repas_pour_tout_le_foyer_ses))
        }
        if (weights.isNotEmpty()) MemberWeights(weights)
        if (member != null) MarketButton(stringResource(R.string.retirer_du_foyer_94b3, member.name.ifEmpty { stringResource(R.string.sans_nom) }), Modifier.testTag("deleteMember"), kind = ButtonKind.Danger) { removing = true }
    }
    if (removing && member != null) ConfirmSheet(
        Glyph.Icon("trash"), stringResource(R.string.retirer_du_foyer_0175, member.name.ifEmpty { stringResource(R.string.sans_nom) }), stringResource(R.string.son_journal_et_ses_pesees_sont_supprimes), { removing = false },
        confirm = stringResource(R.string.retirer), tag = "confirmDeleteMember",
    ) { removing = false; delete(member); back() }
}

@Composable
private fun SheetSection(title: String, content: @Composable ColumnScope.() -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    SectionHead(title, size = 21)
    content()
}

/** Portion choisie : assiette plus ou moins remplie, quart par quart. */
@Composable
private fun Plate(portion: Double, set: (Double) -> Unit) = SoftCard(Theme.palette.leaf, spacing = 10.dp) {
    val p = Theme.palette
    val view = rememberHapticView()
    val range = MemberEntity.PORTION_RANGE
    val fill by animateDpAsState((46 + 78 * minOf(portion, 2.0) / 2).dp, spring(dampingRatio = 0.55f, stiffness = 320f), label = "portion")
    Box(Modifier.fillMaxWidth().height(190.dp).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
        Box(Modifier.size(172.dp).cardBackground(86.dp))
        Box(Modifier.size(134.dp).border(2.dp, p.line, CircleShape))
        Canvas(Modifier.size(fill)) { listOf(p.leaf.bar, p.protein.bar, p.carbs.bar).forEachIndexed { index, color -> drawArc(color, index * 120f - 90, 120f, true) } }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        val step = { delta: Double -> Haptics.tick(view); set(MemberEntity.clamp(portion + delta)) }
        RoundButton(stringResource(R.string.moins), "minus", side = 58.dp, enabled = portion > range.start) { step(-0.25) }
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}.testTag("memberPortion"), Arrangement.spacedBy(2.dp), Alignment.CenterHorizontally) {
            FitText(Format.portion(portion), Type.display(28), color = p.ink, minScale = 0.5f, textAlign = TextAlign.Center)
            Text(if (portion < 0.7) stringResource(R.string.enfant_ou_petit_appetit) else if (portion < 1) stringResource(R.string.un_peu_moins_que_toi) else if (portion == 1.0) stringResource(R.string.comme_toi) else stringResource(R.string.un_peu_plus_que_toi),
                style = Type.note(), color = p.leaf.ink, textAlign = TextAlign.Center)
        }
        RoundButton(stringResource(R.string.plus), "plus", side = 58.dp, enabled = portion < range.endInclusive) { step(0.25) }
    }
    NoteText(stringResource(R.string.t_1_meme_assiette_que_toi_0_5), Modifier.fillMaxWidth(), align = TextAlign.Center)
}

/** Pesées d'un membre : les dernières et l'évolution depuis la première. */
@Composable
private fun MemberWeights(weights: List<MemberWeightEntity>) = SheetSection(stringResource(R.string.pesees_9cf4)) {
    val sorted = weights.sortedByDescending { it.dayKey }
    RowCard {
        for (entry in sorted.take(5)) Row(Modifier.fillMaxWidth().heightIn(min = 50.dp).semantics(mergeDescendants = true) {}, Arrangement.SpaceBetween, Alignment.CenterVertically) {
            Text(Format.shortDate(dayOf(entry.dayKey)), style = Type.body(), color = Theme.palette.ink)
            Text("${Format.number(entry.weightKg)}\u00A0kg", style = Type.display(18, FontWeight.Bold), color = Theme.palette.ink)
        }
    }
    val first = sorted.last()
    SideNote(if (sorted.size > 1) stringResource(R.string.kg_depuis_le_7ddb, Format.signed(sorted.first().weightKg - first.weightKg, 1), Format.shortDate(dayOf(first.dayKey)))
        else stringResource(R.string.change_son_poids_plus_haut_pour_enregistrer))
}
