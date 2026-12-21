package app.shreddish.health

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.ui.Modifier
import app.shreddish.ui.settings.LegalTextScreen
import app.shreddish.ui.theme.ShreddishTheme

/** Politique de confidentialité ouverte par Health Connect (« Pourquoi cette app demande l'accès »), exigée par Health Connect. */
class HealthPermissionsRationaleActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        setContent {
            ShreddishTheme(isSystemInDarkTheme()) {
                Box(Modifier.statusBarsPadding().navigationBarsPadding()) { LegalTextScreen(privacy = true, back = ::finish) }
            }
        }
    }
}
