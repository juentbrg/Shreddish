package app.shreddish

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import app.shreddish.data.ProfileEntity
import app.shreddish.data.ShreddishDatabase
import app.shreddish.data.WeightEntryEntity
import app.shreddish.data.key
import app.shreddish.ui.Format
import app.shreddish.ui.onboarding.OnboardingScreen
import app.shreddish.ui.targets.TargetsScreen
import app.shreddish.ui.theme.ShreddishTheme
import app.shreddish.ui.theme.Theme
import kotlinx.coroutines.launch
import java.time.LocalDate

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val database = (application as ShreddishApplication).database
        setContent { ShreddishTheme { Root(database) } }
    }
}

/** Accueil tant qu'aucun profil n'existe, puis l'écran des cibles (onglets à venir). */
@Composable
private fun Root(database: ShreddishDatabase) {
    val profiles = database.profiles()
    val profile by profiles.observe().collectAsState(initial = Loading)
    val scope = rememberCoroutineScope()
    val today = LocalDate.now()
    Box(Modifier.fillMaxSize().background(Theme.palette.paper)) {
        when (val current = profile) {
            Loading -> Unit
            null -> OnboardingScreen(today) { draft ->
                val input = draft.input(today) ?: return@OnboardingScreen
                scope.launch {
                    profiles.save(
                        ProfileEntity(
                            sexRaw = input.sex.raw, birthDateEpochDay = draft.birthEpochDay, heightCm = input.heightCm,
                            weightKg = input.weightKg, goalRaw = input.goal.raw, dailyActivityRaw = input.dailyActivity?.raw,
                            trainingSessionsPerWeek = input.training?.sessionsPerWeek, trainingMinutes = input.training?.minutesPerSession,
                            trainingIntensityRaw = input.training?.intensity?.raw, disclaimerAcceptedAtMillis = System.currentTimeMillis(),
                        ),
                    )
                    profiles.saveWeight(WeightEntryEntity(today.key, input.weightKg, System.currentTimeMillis()))
                }
            }
            else -> current.targets(today)?.let { TargetsScreen(current, it) }
        }
    }
}

/** Profil pas encore lu : rien n'est affiché (évite l'accueil furtif). */
private val Loading = ProfileEntity(id = -1, sexRaw = "", birthDateEpochDay = 0, heightCm = 0.0, weightKg = 0.0, goalRaw = "")

@Suppress("unused")
private val unusedFormat = Format
