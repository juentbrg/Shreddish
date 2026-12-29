package app.shreddish.ui.market

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.FoodArt
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MealType
import app.shreddish.data.MealEntity
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint

/** Dessin d'un aliment ou d'un objet du marché (spec 035). Décoratif : jamais lu. */
@Composable
fun FoodImage(name: String, size: Dp = 44.dp, modifier: Modifier = Modifier) =
    Image(painterResource(foodDrawables[name] ?: R.drawable.food_plat), null, modifier.size(size))

/** Pictogramme au trait, teinté par la couleur du contenu ; suit la taille de texte, jusqu'à 1,5×. */
@Composable
fun Ico(name: String, size: Dp = 22.dp, modifier: Modifier = Modifier, tint: Color = LocalContentColor.current, label: String? = null) {
    val scale = LocalDensity.current.fontScale.coerceIn(1f, 1.5f)
    Icon(painterResource(iconDrawables[name] ?: R.drawable.ico_info), label, modifier.size(size * scale), tint = tint)
}

/** Dessin ou pictogramme d'une tuile, d'une feuille de confirmation. */
sealed interface Glyph {
    data class Food(val name: String) : Glyph
    data class Icon(val name: String) : Glyph
}

/** Tuile carrée colorée avec un dessin ou un pictogramme. */
@Composable
fun ArtTile(glyph: Glyph, tint: Tint = Theme.palette.budget, size: Dp = 44.dp, modifier: Modifier = Modifier) {
    Box(modifier.size(size).background(tint.soft, RoundedCornerShape(size * 0.34f)), contentAlignment = Alignment.Center) {
        when (glyph) {
            is Glyph.Food -> FoodImage(glyph.name, size * 0.72f)
            is Glyph.Icon -> Icon(painterResource(iconDrawables[glyph.name] ?: R.drawable.ico_info), null, Modifier.size(size * 0.5f), tint = tint.ink)
        }
    }
}

/** Deux aliments qui se chevauchent (repas, recette). */
@Composable
fun PairArt(arts: List<String>, size: Dp = 54.dp, modifier: Modifier = Modifier) {
    Box(modifier.size(size), contentAlignment = Alignment.Center) {
        if (arts.size < 2) FoodImage(arts.firstOrNull() ?: "plat", size * 0.66f)
        else {
            FoodImage(arts[0], size * 0.6f, Modifier.align(Alignment.TopStart).padding(start = size * 0.07f, top = size * 0.07f))
            FoodImage(arts[1], size * 0.56f, Modifier.align(Alignment.BottomEnd).padding(end = size * 0.05f, bottom = size * 0.05f))
        }
    }
}

/** Tuile d'un repas : ses deux aliments principaux sur la teinte du moment. */
@Composable
fun MealArtTile(type: MealType, arts: List<String>, size: Dp = 54.dp, modifier: Modifier = Modifier) =
    PairArt(arts, size, modifier.background(type.tint, RoundedCornerShape(size * 0.34f)))

private val MealType.tint: Color @Composable get() = Theme.palette.of(this).soft

/** Teinte du moment : jaune, vert, rose, prune. */
fun app.shreddish.ui.theme.Palette.of(type: MealType): Tint = when (type) {
    MealType.BREAKFAST -> carbs
    MealType.LUNCH -> leaf
    MealType.SNACK -> protein
    MealType.DINNER -> plum
}

/** Dessins d'un plat (`FoodArt`), gardés tant que le nom et les ingrédients ne changent pas. */
@Composable
fun rememberArts(name: String, ingredients: List<IngredientDTO>, limit: Int = 3): List<String> =
    remember(name, ingredients, limit) { FoodArt.meal(name, ingredients, limit) }

@Composable
fun MealEntity.arts(limit: Int = 3): List<String> = rememberArts(name, ingredients, limit)

@Composable
fun app.shreddish.data.SavedRecipeEntity.arts(limit: Int = 3): List<String> = rememberArts(name, ingredients, limit)
