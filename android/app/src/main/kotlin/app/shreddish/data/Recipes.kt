package app.shreddish.data

import androidx.room.Dao
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MealDTO
import app.shreddish.core.MealType
import app.shreddish.core.TextNormalizer
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import java.util.UUID

/** Recette sauvegardée depuis un repas qui a plu (`SavedRecipe` iOS, spec 014) : copie, survit au planning. */
@Entity(tableName = "saved_recipe")
data class SavedRecipeEntity(
    @PrimaryKey val id: String = UUID.randomUUID().toString(),
    val typeRaw: String,
    val name: String,
    val ingredientsJson: String,
    val stepsJson: String,
    val prepMinutes: Int,
    val costEur: Double,
    val kcal: Double,
    val proteinG: Double,
    val carbsG: Double,
    val fatG: Double,
    val savedAtMillis: Long,
    /** À replacer dans la prochaine semaine planifiée. */
    val isQueued: Boolean = false,
) {
    val type get() = MealType.of(typeRaw) ?: MealType.LUNCH
    @delegate:androidx.room.Ignore
    val ingredients: List<IngredientDTO> by lazy {
        runCatching { storeJson.decodeFromString(ListSerializer(IngredientDTO.serializer()), ingredientsJson) }.getOrDefault(emptyList())
    }
    @delegate:androidx.room.Ignore
    val steps: List<String> by lazy { runCatching { storeJson.decodeFromString(ListSerializer(String.serializer()), stepsJson) }.getOrDefault(emptyList()) }
    val dto get() = MealDTO(type, name, ingredients, steps, prepMinutes, costEur, kcal, proteinG, carbsG, fatG)

    /** Contenu remplacé par une recette modifiée (spec 017). */
    fun applying(meal: MealDTO) = of(meal, savedAtMillis).copy(id = id, isQueued = isQueued)

    companion object {
        fun of(meal: MealDTO, savedAtMillis: Long) = SavedRecipeEntity(
            typeRaw = meal.type.raw, name = meal.name,
            ingredientsJson = storeJson.encodeToString(ListSerializer(IngredientDTO.serializer()), meal.ingredients),
            stepsJson = storeJson.encodeToString(ListSerializer(String.serializer()), meal.steps),
            prepMinutes = meal.prepMinutes, costEur = meal.costEur, kcal = meal.kcal, proteinG = meal.proteinG,
            carbsG = meal.carbsG, fatG = meal.fatG, savedAtMillis = savedAtMillis,
        )

        /** Clé de rapprochement par nom (`RecipeBook.key`). */
        fun key(name: String) = TextNormalizer.singular(name)
    }
}

@Dao
interface SavedRecipeDao {
    @Query("SELECT * FROM saved_recipe ORDER BY savedAtMillis DESC")
    fun observe(): Flow<List<SavedRecipeEntity>>

    @Query("SELECT * FROM saved_recipe ORDER BY savedAtMillis DESC")
    suspend fun all(): List<SavedRecipeEntity>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun save(recipe: SavedRecipeEntity)

    @Query("DELETE FROM saved_recipe WHERE id = :id")
    suspend fun delete(id: String)
}

/** Sauvegarde ou retrait d'une recette par son nom (`RecipeBook.toggle`). Renvoie l'état final. */
suspend fun SavedRecipeDao.toggle(meal: MealDTO, atMillis: Long = System.currentTimeMillis()): Boolean {
    val existing = all().firstOrNull { SavedRecipeEntity.key(it.name) == SavedRecipeEntity.key(meal.name) }
    if (existing != null) {
        delete(existing.id)
        return false
    }
    save(SavedRecipeEntity.of(meal, atMillis))
    return true
}
