package app.shreddish.ui.market

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.util.LruCache
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.FoodArt
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MealType
import app.shreddish.data.MealEntity
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Dessins vectoriels tracés une fois par taille, puis réutilisés tels quels par toutes les pages. */
private object Drawings {
    private val cache = object : LruCache<Long, ImageBitmap>(16 shl 20) {
        override fun sizeOf(key: Long, value: ImageBitmap) = value.width * value.height * 4
    }

    fun image(context: Context, @DrawableRes id: Int, side: Int): ImageBitmap {
        val key = id.toLong() shl 16 or side.toLong()
        cache[key]?.let { return it }
        val bitmap = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        context.getDrawable(id)?.run { setBounds(0, 0, side, side); draw(Canvas(bitmap)) }
        bitmap.prepareToDraw()
        return bitmap.asImageBitmap().also { cache.put(key, it) }
    }
}

/** Dessins d'une page encore jamais ouverte tracés d'avance, hors du fil principal : son ouverture n'a plus qu'à les poser. */
@Composable
fun PreparedDrawings(foods: List<String>, size: Dp) {
    val context = LocalContext.current
    val side = with(LocalDensity.current) { size.roundToPx() }
    LaunchedEffect(foods, side) {
        withContext(Dispatchers.Default) { for (food in foods) Drawings.image(context, foodDrawables[FoodArt.art(food)] ?: R.drawable.food_plat, side) }
    }
}

/** Dessin carré de `size`, depuis `Drawings`. */
@Composable
private fun drawing(@DrawableRes id: Int, size: Dp): ImageBitmap {
    val context = LocalContext.current
    val side = with(LocalDensity.current) { size.roundToPx() }.coerceIn(1, 4096)
    return remember(id, side) { Drawings.image(context, id, side) }
}

/** Dessin d'un aliment ou d'un objet du marché (spec 035). Décoratif : jamais lu. */
@Composable
fun FoodImage(name: String, size: Dp = 44.dp, modifier: Modifier = Modifier) =
    Image(drawing(foodDrawables[name] ?: R.drawable.food_plat, size), null, modifier.size(size))

/** Pictogramme au trait, teinté par la couleur du contenu ; suit la taille de texte, jusqu'à 1,5×. */
@Composable
fun Ico(name: String, size: Dp = 22.dp, modifier: Modifier = Modifier, tint: Color = LocalContentColor.current, label: String? = null) {
    val scale = LocalDensity.current.fontScale.coerceIn(1f, 1.5f)
    Icon(drawing(iconDrawables[name] ?: R.drawable.ico_info, size * scale), label, modifier.size(size * scale), tint = tint)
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
            is Glyph.Icon -> Icon(drawing(iconDrawables[glyph.name] ?: R.drawable.ico_info, size * 0.5f), null, Modifier.size(size * 0.5f), tint = tint.ink)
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
