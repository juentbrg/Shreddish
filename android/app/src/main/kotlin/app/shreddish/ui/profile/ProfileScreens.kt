package app.shreddish.ui.profile

import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import app.shreddish.R
import app.shreddish.data.ProfileEntity
import app.shreddish.ui.Format
import app.shreddish.ui.PageHero
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.Labels
import app.shreddish.ui.onboarding.ProfileDraft
import app.shreddish.ui.onboarding.ProfileForm
import app.shreddish.ui.onboarding.draftSaver
import app.shreddish.ui.onboarding.profileFormError
import app.shreddish.ui.theme.Theme
import java.time.LocalDate

/** « Modifier mon profil » (`ProfileEditView`). Pesées dans l'onglet Suivi. */
@Composable
fun ProfileEditScreen(
    profile: ProfileEntity, save: (ProfileDraft) -> Unit, back: () -> Unit,
) {
    val today = LocalDate.now()
    val state = rememberSaveable(stateSaver = draftSaver) {
        mutableStateOf(
            ProfileDraft(
                profile.sex, profile.birthDateEpochDay, Format.number(profile.heightCm), Format.number(profile.weightKg),
                profile.dailyActivity ?: app.shreddish.core.DailyActivity.SEDENTARY, profile.training ?: app.shreddish.core.TrainingLoad.DEFAULT, profile.goal,
            ),
        )
    }
    val valid = state.value.input(today) != null && profileFormError(state.value, today) == null
    PushedScreen(stringResource(R.string.modifier_mon_profil), back) {
        PageHero(app.shreddish.ui.ShreddishIcons.Strength, Theme.palette.accent, Labels.goal(profile.goal), stringResource(R.string.tes_cibles_se_recalculent_a_chaque_changement))
        ProfileForm(state, today)
        // « Enregistrer » en bas du formulaire, bouton principal plein comme iOS.
        app.shreddish.ui.PillButton(stringResource(R.string.enregistrer), Modifier.testTag("saveProfile"), enabled = valid) { save(state.value); back() }
    }
}
