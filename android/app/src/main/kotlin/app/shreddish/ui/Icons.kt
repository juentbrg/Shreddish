package app.shreddish.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

/** Pictogrammes propres à l'app, dessinés comme les symboles SF de l'app iOS (trait 1,8). */
object ShreddishIcons {
    private fun outline(name: String, block: androidx.compose.ui.graphics.vector.PathBuilder.() -> Unit) =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f).apply {
            path(stroke = SolidColor(Color.Black), strokeLineWidth = 1.8f, strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round, pathBuilder = block)
        }.build()

    /** Collation (`carrot`). */
    val Carrot: ImageVector by lazy {
        outline("Carrot") {
            // Corps en biais, pointe en bas à gauche.
            moveTo(15.2f, 8.8f)
            curveTo(13.6f, 7.2f, 11.4f, 7.6f, 10.2f, 9.2f)
            lineTo(3.6f, 19.4f)
            curveTo(3.2f, 20.1f, 3.9f, 20.8f, 4.6f, 20.4f)
            lineTo(14.8f, 13.8f)
            curveTo(16.4f, 12.6f, 16.8f, 10.4f, 15.2f, 8.8f)
            close()
            // Stries.
            moveTo(8.6f, 12.4f); lineTo(10.2f, 13.6f)
            moveTo(6.6f, 15.6f); lineTo(8.0f, 16.6f)
            moveTo(11.2f, 10.0f); lineTo(12.2f, 10.8f)
            // Fanes.
            moveTo(15.4f, 8.6f); lineTo(19.6f, 4.4f)
            moveTo(14.6f, 7.6f); curveTo(14.6f, 5.6f, 15.4f, 4.0f, 16.6f, 3.2f)
            moveTo(16.4f, 9.4f); curveTo(18.4f, 9.4f, 20.0f, 8.6f, 20.8f, 7.4f)
        }
    }

    /** Petit-déjeuner (`sunrise`) : demi-soleil sur l'horizon, rayons, flèche montante. */
    val Sunrise: ImageVector by lazy {
        outline("Sunrise") {
            moveTo(2.5f, 19f); lineTo(21.5f, 19f)
            moveTo(7f, 16f); curveTo(7f, 13.2f, 9.2f, 11f, 12f, 11f); curveTo(14.8f, 11f, 17f, 13.2f, 17f, 16f)
            moveTo(3.8f, 16f); lineTo(5.2f, 16f)
            moveTo(18.8f, 16f); lineTo(20.2f, 16f)
            moveTo(5.9f, 10.1f); lineTo(6.9f, 11.1f)
            moveTo(18.1f, 10.1f); lineTo(17.1f, 11.1f)
            moveTo(12f, 2.5f); lineTo(12f, 7.5f)
            moveTo(9.8f, 4.6f); lineTo(12f, 2.5f); lineTo(14.2f, 4.6f)
        }
    }

    /** Dîner (`moon.stars`) : croissant de lune et deux étoiles. */
    val MoonStars: ImageVector by lazy {
        outline("MoonStars") {
            moveTo(13.2f, 6.2f)
            curveTo(10.2f, 6.6f, 7.9f, 9.2f, 7.9f, 12.3f)
            curveTo(7.9f, 15.7f, 10.7f, 18.5f, 14.1f, 18.5f)
            curveTo(16.0f, 18.5f, 17.7f, 17.6f, 18.8f, 16.2f)
            curveTo(15.3f, 16.4f, 12.4f, 13.6f, 12.4f, 10.1f)
            curveTo(12.4f, 8.7f, 12.7f, 7.3f, 13.2f, 6.2f)
            close()
            // Étoile à quatre branches.
            moveTo(18.2f, 3.4f); lineTo(18.2f, 7.4f)
            moveTo(16.2f, 5.4f); lineTo(20.2f, 5.4f)
            moveTo(20.6f, 9.2f); lineTo(20.6f, 11.2f)
            moveTo(19.6f, 10.2f); lineTo(21.6f, 10.2f)
        }
    }

    /** Objectif (`figure.strengthtraining.traditional`) : silhouette qui soulève une barre au-dessus de la tête. */
    val Strength: ImageVector by lazy {
        ImageVector.Builder("Strength", 24.dp, 24.dp, 24f, 24f).apply {
            path(fill = SolidColor(Color.Black)) {
                // Tête.
                moveTo(12f, 3.2f); arcToRelative(1.9f, 1.9f, 0f, true, true, 0f, 3.8f); arcToRelative(1.9f, 1.9f, 0f, true, true, 0f, -3.8f); close()
            }
            path(stroke = SolidColor(Color.Black), strokeLineWidth = 2.1f, strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round) {
                // Barre et disques.
                moveTo(3.2f, 4.6f); lineTo(20.8f, 4.6f)
                moveTo(3.2f, 2.8f); lineTo(3.2f, 6.4f)
                moveTo(20.8f, 2.8f); lineTo(20.8f, 6.4f)
                // Bras levés vers la barre.
                moveTo(7.2f, 4.8f); lineTo(8.6f, 9.4f); lineTo(12f, 9.8f); lineTo(15.4f, 9.4f); lineTo(16.8f, 4.8f)
                // Tronc et jambes.
                moveTo(12f, 9.8f); lineTo(12f, 14.6f)
                moveTo(12f, 14.6f); lineTo(8.8f, 17.6f); lineTo(8.8f, 21.2f)
                moveTo(12f, 14.6f); lineTo(15.2f, 17.6f); lineTo(15.2f, 21.2f)
            }
        }.build()
    }
}
