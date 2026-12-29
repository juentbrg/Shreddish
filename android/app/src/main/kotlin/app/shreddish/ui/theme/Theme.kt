package app.shreddish.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import app.shreddish.R

/** Direction « Marché » de l'app iOS (Theme.swift) : papier crème, vert sapin, tomate, une teinte par macro. */
@Immutable
data class Palette(
    val paper: Color, val card: Color, val ink: Color, val muted: Color, val line: Color,
    val tomato: Color, val tomatoSoft: Color, val tomatoInk: Color, val wheat: Color, val wheatInk: Color,
    val accent: Color, val onAccent: Color, val success: Color, val successSoft: Color,
    val proteinSoft: Color, val proteinInk: Color, val proteinBar: Color,
    val carbsSoft: Color, val carbsInk: Color, val carbsBar: Color,
    val fatSoft: Color, val fatInk: Color, val fatBar: Color,
    /** Dîner (`Theme.plum` iOS). */
    val plumSoft: Color = Color.Unspecified, val plumInk: Color = Color.Unspecified,
    /** Information au ton neutre (`Theme.sky` iOS), jamais une alerte. */
    val sky: Color = Color.Unspecified,
    /** Creux neutre : contrôles, pistes, boutons calmes (`Theme.well`). */
    val well: Color = Color.Unspecified,
    /** Vague du verre d'eau. */
    val wave: Color = Color.Unspecified,
    /** Jauge d'une réussite. */
    val leafBar: Color = Color.Unspecified,
    val plumBar: Color = Color.Unspecified,
    /** Ombre des cartes, avant transparence. */
    val shadow: Color = Color.Black,
    /** Toile du store et ses rayures : assez sombre la nuit pour que l'heure reste lisible. */
    val awning: Color = Color.Unspecified, val awningStripe: Color = Color.Unspecified,
    val isDark: Boolean = false,
) {
    /** Réussite, déjeuner. */
    val leaf get() = Tint(successSoft, success, leafBar)
    /** Action, alerte. */
    val action get() = Tint(tomatoSoft, tomatoInk, accent)
    /** Budget, écarts, conseils. */
    val budget get() = Tint(wheat, wheatInk, carbsBar)
    val neutral get() = Tint(well, ink, muted)
    val protein get() = Tint(proteinSoft, proteinInk, proteinBar)
    val carbs get() = Tint(carbsSoft, carbsInk, carbsBar)
    val fat get() = Tint(fatSoft, fatInk, fatBar)
    val plum get() = Tint(plumSoft, plumInk, plumBar)
    /** Coche posée : assez foncée pour un trait blanc, clair comme sombre. */
    val check get() = Color(0xFF2E7A46)
}

/** Teinte d'un bloc (`MacroPalette` iOS) : fond clair, encre, jauge. */
@Immutable
data class Tint(val soft: Color, val ink: Color, val bar: Color)

private fun c(hex: Long) = Color(0xFF000000 or hex)

val LightPalette = Palette(
    c(0xF5F1E8), c(0xFFFFFF), c(0x1E2A22), c(0x4F5B53), c(0xE9E2D4), c(0xC8461F), c(0xF7DCD2), c(0x9A3214),
    c(0xF3E3C3), c(0x8A5A12), c(0xB9471F), c(0xFFF8F0), c(0x1D5536), c(0xDDEFE2),
    c(0xFBE3D9), c(0x8E2E12), c(0xD9532B), c(0xFCEFCF), c(0x7A5205), c(0xE0A021), c(0xDEE8F5), c(0x234C7E), c(0x4A7FC1),
    plumSoft = c(0xEBE3F6), plumInk = c(0x5B3E86), sky = c(0xDCE6F0),
    well = c(0xEDE7DA), wave = c(0x6FA3DC), leafBar = c(0x3B9157), plumBar = c(0x7B5BB0), shadow = c(0x3C2814),
    awning = c(0xB9471F), awningStripe = c(0xFFFFFF),
)
val DarkPalette = Palette(
    c(0x131514), c(0x1F2220), c(0xEFEEEA), c(0xAEB2AE), c(0x2C2F2D), c(0xF08A63), c(0x45281E), c(0xF7B094),
    c(0x40341C), c(0xE9C27A), c(0xF08A63), c(0x1E0F08), c(0x8ED1A8), c(0x22382A),
    c(0x3A2420), c(0xF7B094), c(0xF08A63), c(0x3A3020), c(0xE9C27A), c(0xE9C27A), c(0x1F2E3D), c(0xA9C9F2), c(0x8FB8EC),
    plumSoft = c(0x2E2540), plumInk = c(0xC4AEEA), sky = c(0x1F2E3D),
    well = c(0x2A2E2B), wave = c(0x38648F), leafBar = c(0x6CC084), plumBar = c(0xC4AEEA),
    awning = c(0x8F3718), awningStripe = c(0x2A2E2B), isDark = true,
)

val LocalPalette = staticCompositionLocalOf { LightPalette }

/** `opsz` : taille optique ; iOS l'ajuste à la taille du texte (titres de navigation : instance 96 pt). */
@OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)
private fun display(weight: Int, opsz: Float = 96f) = Font(
    R.font.bricolage_grotesque, FontWeight(weight),
    variationSettings = FontVariation.Settings(FontVariation.weight(weight), FontVariation.Setting("opsz", opsz)),
)

private val displayFamilies = HashMap<Int, FontFamily>()

/** Bricolage Grotesque à la taille optique de `size` (comme CoreText sur iOS). */
fun displayAt(size: Int): FontFamily = displayFamilies.getOrPut(size.coerceIn(12, 96)) {
    val opsz = size.coerceIn(12, 96).toFloat()
    FontFamily(display(400, opsz), display(600, opsz), display(700, opsz), display(800, opsz))
}

@OptIn(androidx.compose.ui.text.ExperimentalTextApi::class)
private fun text(weight: Int) = Font(
    R.font.dm_sans, FontWeight(weight), variationSettings = FontVariation.Settings(FontVariation.weight(weight)),
)

val Text = FontFamily(text(400), text(500), text(600), text(700))

private val typography = Typography(
    displaySmall = TextStyle(fontFamily = displayAt(34), fontWeight = FontWeight.ExtraBold, fontSize = 34.sp, lineHeight = 38.sp),
    headlineMedium = TextStyle(fontFamily = displayAt(28), fontWeight = FontWeight.ExtraBold, fontSize = 28.sp, lineHeight = 32.sp),
    headlineSmall = TextStyle(fontFamily = displayAt(24), fontWeight = FontWeight.ExtraBold, fontSize = 24.sp, lineHeight = 28.sp),
    titleLarge = TextStyle(fontFamily = displayAt(20), fontWeight = FontWeight.Bold, fontSize = 20.sp, lineHeight = 25.sp),
    titleMedium = TextStyle(fontFamily = Text, fontWeight = FontWeight.SemiBold, fontSize = 17.sp, lineHeight = 22.sp),
    bodyLarge = TextStyle(fontFamily = Text, fontSize = 17.sp, lineHeight = 24.sp),
    bodyMedium = TextStyle(fontFamily = Text, fontSize = 15.sp, lineHeight = 21.sp),
    bodySmall = TextStyle(fontFamily = Text, fontSize = 13.sp, lineHeight = 18.sp),
    labelLarge = TextStyle(fontFamily = Text, fontWeight = FontWeight.Bold, fontSize = 16.sp),
    labelMedium = TextStyle(fontFamily = Text, fontWeight = FontWeight.SemiBold, fontSize = 13.sp),
    labelSmall = TextStyle(fontFamily = Text, fontWeight = FontWeight.SemiBold, fontSize = 12.sp),
)

@Composable
fun ShreddishTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val p = if (dark) DarkPalette else LightPalette
    // Tous les rôles Material aux couleurs de la marque : aucun mauve ni lavande par défaut (sélecteurs d'heure et de
    // date, puces, menus, champs).
    val brand: androidx.compose.material3.ColorScheme.() -> androidx.compose.material3.ColorScheme = {
        copy(
            primary = p.accent, onPrimary = p.onAccent, primaryContainer = p.tomatoSoft, onPrimaryContainer = p.tomatoInk,
            inversePrimary = p.tomatoSoft,
            secondary = p.accent, onSecondary = p.onAccent, secondaryContainer = p.tomatoSoft, onSecondaryContainer = p.tomatoInk,
            tertiary = p.success, onTertiary = p.onAccent, tertiaryContainer = p.successSoft, onTertiaryContainer = p.success,
            background = p.paper, onBackground = p.ink, surface = p.card, onSurface = p.ink,
            surfaceVariant = p.paper, onSurfaceVariant = p.muted, surfaceTint = Color.Transparent,
            inverseSurface = p.ink, inverseOnSurface = p.paper,
            error = p.tomato, onError = p.onAccent, errorContainer = p.tomatoSoft, onErrorContainer = p.tomatoInk,
            outline = p.line, outlineVariant = p.line,
            // Dialogues, menus et sélecteurs de date : fond carte de l'app, pas le mauve Material par défaut.
            surfaceBright = p.card, surfaceDim = p.paper, surfaceContainerLowest = p.card, surfaceContainerLow = p.card,
            surfaceContainer = p.card, surfaceContainerHigh = p.card, surfaceContainerHighest = p.card,
        )
    }
    val scheme = (if (dark) darkColorScheme() else lightColorScheme()).brand()
    CompositionLocalProvider(LocalPalette provides p) {
        MaterialTheme(colorScheme = scheme, typography = typography, content = content)
    }
}

object Theme {
    val palette: Palette @Composable get() = LocalPalette.current
}

/** Tailles de texte du marché (spec 035), en `sp` : elles suivent la police du système. */
object Type {
    /** Titres et chiffres : Bricolage Grotesque, serrée. */
    fun display(size: Int, weight: FontWeight = FontWeight.ExtraBold) = TextStyle(
        fontFamily = displayAt(size), fontWeight = weight, fontSize = size.sp, lineHeight = (size * 1.14f).sp, letterSpacing = (-0.02f).em,
    )

    private fun text(size: Float, line: Float, weight: FontWeight) = TextStyle(fontFamily = Text, fontWeight = weight, fontSize = size.sp, lineHeight = line.sp)
    fun body(weight: FontWeight = FontWeight.Normal) = text(17f, 23f, weight)
    fun sub(weight: FontWeight = FontWeight.Normal) = text(15f, 20f, weight)
    fun note(weight: FontWeight = FontWeight.Normal) = text(13f, 18f, weight)
    fun caption(weight: FontWeight = FontWeight.Normal) = text(12f, 16f, weight)
}
