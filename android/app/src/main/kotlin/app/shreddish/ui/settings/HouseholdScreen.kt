package app.shreddish.ui.settings

import androidx.compose.material.icons.outlined.IosShare
import androidx.compose.material.icons.filled.Shield
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.unit.dp
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.People
import androidx.compose.material.icons.outlined.PersonAdd
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.ActivityLevel
import app.shreddish.core.Goal
import app.shreddish.core.Sex
import app.shreddish.data.Household
import app.shreddish.data.MemberEntity
import app.shreddish.ui.EditableListSection
import app.shreddish.ui.Format
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.InlineField
import app.shreddish.ui.Labels
import app.shreddish.ui.PageHero
import app.shreddish.ui.PickerRow
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.StepButton
import app.shreddish.ui.Suggestions
import app.shreddish.ui.ToggleRow
import app.shreddish.ui.theme.Theme
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** Foyer (portage de `HouseholdView`, spec 017 FR-1704) : mêmes plats, une portion par personne. */
@Composable
fun HouseholdScreen(members: List<MemberEntity>, edit: (String?) -> Unit, back: () -> Unit, todayKcal: Map<String, Double> = emptyMap(), openJournal: (String) -> Unit = {}) {
    PushedScreen(stringResource(R.string.mon_foyer), back) {
        PageHero(
            Icons.Outlined.People, Theme.palette.carbsInk,
            if (members.isEmpty()) stringResource(R.string.toi_seul) else androidx.compose.ui.res.pluralStringResource(R.plurals.personnes_99ce, members.size + 1, members.size + 1),
            stringResource(R.string.memes_repas_pour_tout_le_monde_quantites),
        )
        FormSection(
            stringResource(R.string.personnes_357b),
            stringResource(R.string.memes_repas_pour_tout_le_monde_courses, Format.portion(Household.portions(members))),
        ) {
            FormRow(stringResource(R.string.toi)) { Text(Format.portion(1.0), color = Theme.palette.muted) }
            for (member in members) {
                RowDivider()
                FormRow(member.name.ifEmpty { stringResource(R.string.sans_nom) }, Modifier.testTag("member-${member.name}"), onClick = { edit(member.id) }) {
                    Text(Format.portion(member.portion), color = Theme.palette.muted)
                }
            }
            RowDivider()
            app.shreddish.ui.ActionRow(stringResource(R.string.ajouter_une_personne), Icons.Outlined.PersonAdd, Modifier.testTag("addMember")) { edit(null) }
        }
        if (members.isNotEmpty()) {
            FormSection(stringResource(R.string.journal_du_foyer), stringResource(R.string.ce_que_chacun_a_mange_aujourd_hui)) {
                members.forEachIndexed { index, member ->
                    if (index > 0) RowDivider()
                    app.shreddish.ui.ChevronRow(member.name.ifEmpty { stringResource(R.string.sans_nom) }, Modifier.testTag("memberJournal-${member.name}"),
                        value = Format.kcal(todayKcal[member.id] ?: 0.0)) { openJournal(member.id) }
                }
            }
        }
    }
}

/** Ajout ou modification d'une personne : portion choisie, ou calculée depuis son profil. */
@Composable
fun MemberEditScreen(member: MemberEntity?, mainKcal: Int, save: (MemberEntity) -> Unit, delete: (MemberEntity) -> Unit, back: () -> Unit, weights: List<app.shreddish.data.MemberWeightEntity> = emptyList()) {
    val base = member ?: MemberEntity()
    var name by rememberSaveable { mutableStateOf(base.name) }
    var portion by rememberSaveable { mutableStateOf(base.portion) }
    var useProfile by rememberSaveable { mutableStateOf(base.hasProfile) }
    var sex by rememberSaveable { mutableStateOf(Sex.entries.firstOrNull { it.raw == base.sexRaw } ?: Sex.FEMALE) }
    var birth by rememberSaveable { mutableStateOf(base.birthEpochDay ?: LocalDate.now().minusYears(30).toEpochDay()) }
    var height by rememberSaveable { mutableStateOf(base.heightCm?.let { Format.number(it, 0) } ?: "") }
    var weight by rememberSaveable { mutableStateOf(base.weightKg?.let { Format.number(it) } ?: "") }
    val initialActivity = app.shreddish.core.MemberActivity.decode(base.activityRaw) ?: app.shreddish.core.MemberActivity.STANDARD
    var daily by rememberSaveable { mutableStateOf(initialActivity.daily) }
    var sessions by rememberSaveable { mutableStateOf(initialActivity.training.sessionsPerWeek) }
    var minutes by rememberSaveable { mutableStateOf(initialActivity.training.minutesPerSession) }
    var intensity by rememberSaveable { mutableStateOf(initialActivity.training.intensity) }
    val training = app.shreddish.core.TrainingLoad(sessions, minutes, intensity)
    var goal by rememberSaveable { mutableStateOf(base.goalRaw?.let(Goal::of) ?: Goal.RECOMP) }
    var allergies by rememberSaveable { mutableStateOf(base.allergies) }
    val today = LocalDate.now()
    fun filled(target: MemberEntity) = target.copy(
        sexRaw = sex.raw, birthEpochDay = birth, heightCm = Format.parse(height), weightKg = Format.parse(weight),
        activityRaw = app.shreddish.core.MemberActivity.encode(app.shreddish.core.MemberActivity(daily, training), base.activityRaw), goalRaw = goal.raw,
    )
    val draft = filled(base).takeIf { it.targets(today) != null }
    val canSave = name.isNotBlank() && (!useProfile || draft != null)
    PushedScreen(
        if (member == null) stringResource(R.string.nouvelle_personne) else stringResource(R.string.modifier), back, inline = true,
        actions = {
            app.shreddish.ui.ToolbarConfirmButton(stringResource(R.string.enregistrer), Modifier.testTag("saveMember"), enabled = canSave) {
                val named = base.copy(name = name.trim()).withAllergies(allergies)
                save(if (useProfile) filled(named).refreshedPortion(mainKcal, today) else named.copy(sexRaw = null, heightCm = null, weightKg = null, portion = portion))
                back()
            }
        },
    ) {
        FormSection {
            InlineField(name, { name = it }, stringResource(R.string.prenom), Modifier.fillMaxWidth().testTag("memberName"))
            RowDivider()
            ToggleRow(stringResource(R.string.calculer_sa_portion), useProfile, Modifier.testTag("memberUseProfile")) { useProfile = it }
        }
        EditableListSection(
            stringResource(R.string.ses_allergies), stringResource(R.string.ex_arachide), allergies,
            stringResource(R.string.memes_repas_pour_tout_le_foyer_ses), Suggestions.allergens, label = { Suggestions.label(it) },
        ) { allergies = it }
        if (useProfile) {
            FormSection {
                app.shreddish.ui.Segmented(sex, listOf(Sex.MALE, Sex.FEMALE), { stringResource(if (it == Sex.MALE) R.string.homme else R.string.femme) }) { sex = it }
                RowDivider()
                BirthRow(birth) { birth = it }
                RowDivider()
                FormRow(stringResource(R.string.taille_cm)) { InlineField(height, { height = it }, "170", Modifier.fillMaxWidth(0.4f), number = true, align = TextAlign.End) }
                RowDivider()
                FormRow(stringResource(R.string.poids_kg)) { InlineField(weight, { weight = it }, "65", Modifier.fillMaxWidth(0.4f), number = true, align = TextAlign.End) }
            }
            // Même échelle que l'onboarding : activité hors sport, entraînement, objectif ; portion en pied de page.
            app.shreddish.ui.onboarding.ActivitySections(
                daily, training, goal, weight, { daily = it },
                { sessions = it.sessionsPerWeek; minutes = it.minutesPerSession; intensity = it.intensity }, { goal = it },
                dailyTag = "memberDailyActivity",
            )
            Text(
                draft?.targets(today)?.let {
                    stringResource(R.string.par_jour_ed50, Format.kcal(it.targetKcal.toDouble()), Format.portion(draft.refreshedPortion(mainKcal, today).portion))
                } ?: stringResource(R.string.taille_et_poids_pour_calculer_sa_portion),
                Modifier.padding(horizontal = 16.dp), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted,
            )
        } else {
            FormSection(footer = stringResource(R.string.t_1_meme_assiette_que_toi_0_5)) {
                FormRow(Format.portion(portion), Modifier.testTag("memberPortion")) {
                    app.shreddish.ui.StepperCapsule(portion - 0.25 >= MemberEntity.PORTION_RANGE.start, portion + 0.25 <= MemberEntity.PORTION_RANGE.endInclusive,
                        { portion = MemberEntity.clamp(portion - 0.25) }, { portion = MemberEntity.clamp(portion + 0.25) })
                }
            }
        }
        // Pesées : les dernières et l'évolution depuis la première.
        if (weights.isNotEmpty()) {
            val sorted = weights.sortedByDescending { it.dayKey }
            val first = sorted.last()
            val last = sorted.first()
            val change = last.weightKg - first.weightKg
            FormSection(stringResource(R.string.pesees_9cf4), if (sorted.size > 1) stringResource(R.string.kg_depuis_le_7ddb, Format.signed(change, 1), Format.shortDate(app.shreddish.data.dayOf(first.dayKey)))
                else stringResource(R.string.change_son_poids_plus_haut_pour_enregistrer)) {
                sorted.take(5).forEachIndexed { index, entry ->
                    if (index > 0) RowDivider()
                    FormRow(Format.shortDate(app.shreddish.data.dayOf(entry.dayKey))) { Text("${Format.number(entry.weightKg)}\u00A0kg", color = Theme.palette.muted) }
                }
            }
        }
        if (member != null) {
            // Personne, pesées et journal effacés : confirmation d'abord (bouton, pas un balayage délibéré comme iOS).
            var confirm by rememberSaveable { mutableStateOf(false) }
            TextButton(onClick = { confirm = true }, modifier = Modifier.fillMaxWidth().testTag("deleteMember")) {
                Text(stringResource(R.string.supprimer_1acf), color = Theme.palette.tomatoInk)
            }
            if (confirm) {
                androidx.compose.material3.AlertDialog(
                    onDismissRequest = { confirm = false },
                    title = { Text(stringResource(R.string.android_delete_member, member.name.ifEmpty { stringResource(R.string.sans_nom) })) },
                    text = { Text(stringResource(R.string.irreversible)) },
                    confirmButton = {
                        TextButton(onClick = { confirm = false; delete(member); back() }, modifier = Modifier.testTag("confirmDeleteMember")) {
                            Text(stringResource(R.string.supprimer_1acf), color = app.shreddish.ui.destructiveColor())
                        }
                    },
                    dismissButton = { TextButton(onClick = { confirm = false }) { Text(stringResource(R.string.annuler)) } },
                )
            }
        }
    }
}

/** Date de naissance : sélecteur de date Material. */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
private fun BirthRow(epochDay: Long, onChange: (Long) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    val date = LocalDate.ofEpochDay(epochDay)
    FormRow(stringResource(R.string.date_de_naissance), onClick = { open = true }) {
        Text(date.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)), color = Theme.palette.ink, style = MaterialTheme.typography.bodyLarge)
    }
    if (open) {
        val state = androidx.compose.material3.rememberDatePickerState(initialSelectedDateMillis = epochDay * 86_400_000L)
        androidx.compose.material3.DatePickerDialog(
            onDismissRequest = { open = false },
            confirmButton = {
                TextButton(onClick = { open = false; state.selectedDateMillis?.let { onChange(it / 86_400_000L) } }) { Text(stringResource(R.string.ok)) }
            },
            dismissButton = { TextButton(onClick = { open = false }) { Text(stringResource(R.string.annuler)) } },
        ) { androidx.compose.material3.DatePicker(state) }
    }
}

/** Confidentialité (portage de `PrivacySettingsView`) : textes, retrait du consentement, export RGPD (spec 017, FR-1714). */
@Composable
fun PrivacyScreen(consent: Boolean, setConsent: (Boolean) -> Unit, back: () -> Unit, openLegal: (Boolean) -> Unit = {}, export: () -> Unit = {}) {
    PushedScreen(stringResource(R.string.confidentialite), back) {
        PageHero(Icons.Filled.Shield, Theme.palette.success, stringResource(R.string.android_data_stays), stringResource(R.string.android_privacy_hero))
        FormSection {
            app.shreddish.ui.ChevronRow(stringResource(R.string.politique_de_confidentialite), Modifier.testTag("privacyPolicy")) { openLegal(true) }
            RowDivider()
            app.shreddish.ui.ChevronRow(stringResource(R.string.conditions_d_utilisation), Modifier.testTag("terms")) { openLegal(false) }
        }
        FormSection(footer = stringResource(R.string.desactive_plus_aucun_envoi_les_menus_et)) {
            ToggleRow(stringResource(R.string.envoi_a_openai_autorise), consent, Modifier.testTag("aiConsentToggle"), onChange = setConsent)
        }
        FormSection(footer = stringResource(R.string.android_export_footer)) {
            app.shreddish.ui.ActionRow(stringResource(R.string.exporter_mes_donnees), Icons.Outlined.IosShare, Modifier.testTag("exportData"), onClick = export)
        }
    }
}

/** Texte juridique. À faire relire par un juriste avant publication. */
@Composable
fun LegalTextScreen(privacy: Boolean, back: () -> Unit) {
    PushedScreen(stringResource(if (privacy) R.string.politique_de_confidentialite else R.string.conditions), back, inline = true) {
        Text(stringResource(if (privacy) R.string.android_privacy_text else R.string.android_terms_text), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
    }
}
