package app.shreddish.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * Réponses IA simulées (portage de `UITestAITransport`) : aucun appel réseau, réponses valides construites depuis
 * l'entrée de la requête. Tests et mode démonstration.
 */
object StubAI {
    private val json = Json { explicitNulls = false; encodeDefaults = true }

    /** Client qui répond depuis l'entrée JSON de chaque requête. */
    val client = AIClient { _, _, input, _ -> response(Json.parseToJsonElement(input).jsonObject) }

    @Serializable private data class WeekEnvelope(val infeasible: String? = null, @SerialName("prep_sessions") val prepSessions: List<PrepSessionDTO>, val days: List<DayPlanDTO>)
    @Serializable private data class DayEnvelope(val infeasible: String? = null, val day: DayPlanDTO)
    @Serializable private data class MealEnvelope(val infeasible: String? = null, val meal: MealDTO)
    @Serializable private data class RecipeEnvelope(val steps: List<String>)
    @Serializable private data class FoodMatchEnvelope(val matches: List<FoodChoice>)
    @Serializable private data class PrepMealSteps(val index: Int, val steps: List<String>)
    @Serializable private data class PrepEnvelope(@SerialName("duration_minutes") val durationMinutes: Int, val steps: List<String>, val meals: List<PrepMealSteps>)

    private fun JsonObject.int(key: String) = this[key]?.jsonPrimitive?.intOrNull

    fun response(input: JsonObject): String {
        val task = input["task"]?.jsonPrimitive?.content ?: "week"
        val targets = input["targets"] as? JsonObject ?: JsonObject(emptyMap())
        val preferences = input["preferences"] as? JsonObject ?: JsonObject(emptyMap())
        val target = MacroTotals(
            (targets.int("kcal") ?: 2000).toDouble(), (targets.int("protein_g") ?: 150).toDouble(),
            (targets.int("carbs_g") ?: 200).toDouble(), (targets.int("fat_g") ?: 60).toDouble(),
        )
        val types = mealTypes(preferences.int("meals_per_day") ?: 4)

        // Plats déjà au planning (jour régénéré, repas remplacé) : jamais redonnés.
        val avoid = input["avoid_meal_names"]?.let { it as? kotlinx.serialization.json.JsonArray }?.map { it.jsonPrimitive.content }?.toSet() ?: emptySet()

        /** `regenerated` : autre plat que ceux à éviter, sinon le plat du jour dans la semaine. */
        fun day(offset: Int, regenerated: Boolean): DayPlanDTO {
            val used = avoid.toMutableSet()
            return DayPlanDTO(offset, types.mapIndexed { index, type ->
                val occurrence = types.take(index).count { it == type }
                val name = if (regenerated) otherDish(type, offset + occurrence, used) else weekDish(type, offset, occurrence)
                used += name
                meal(type, 1.0 / types.size, target, name, draft = true, combo = offset * types.size + index)
            })
        }

        return when (task) {
            "recipe" -> json.encodeToString(RecipeEnvelope.serializer(), RecipeEnvelope(listOf(
                "Pèse les ingrédients.", "Cuis le riz 12 min à feu doux.", "Saisis le poulet 6 min.", "Sers chaud.",
            )))
            "food_match" -> json.encodeToString(FoodMatchEnvelope.serializer(), FoodMatchEnvelope(
                (input["items"]?.jsonArray ?: emptyList()).map { item ->
                    val o = item.jsonObject
                    FoodChoice(o.int("index") ?: 0, o["candidates"]?.jsonArray?.firstOrNull()?.jsonObject?.int("code"))
                },
            ))
            "day" -> json.encodeToString(DayEnvelope.serializer(), DayEnvelope(day = day(input.int("day_offset") ?: 0, regenerated = true)))
            "replace_meal" -> {
                val type = MealType.of(input["meal_type_to_replace"]?.jsonPrimitive?.content ?: "lunch") ?: MealType.LUNCH
                val name = otherDish(type, input.int("day_offset") ?: 0, avoid)
                json.encodeToString(MealEnvelope.serializer(), MealEnvelope(meal = meal(type, 1.0 / types.size, target, name)))
            }
            "prep_session" -> json.encodeToString(PrepEnvelope.serializer(), PrepEnvelope(
                80,
                listOf("Préchauffe le four à 200 °C.", "Cuis tout le riz en une fois.", "Rôtis le poulet 35 min.",
                    "Laisse refroidir moins de 2 h, puis mets en boîtes au réfrigérateur."),
                (input["meals"]?.jsonArray ?: emptyList()).map { PrepMealSteps(it.jsonObject.int("index") ?: 0, listOf("Réchauffe la boîte 2 min.", "Sers.")) },
            ))
            else -> {
                val count = input.int("day_count") ?: 7
                var days = (0 until count).map { day(it, regenerated = false) }
                var sessions = emptyList<PrepSessionDTO>()
                // Batch cooking (spec 025) : déjeuners et dîners des jours 0 à 2 en une session, 3 à 5 en une seconde.
                if (preferences["batch_cooking"]?.jsonPrimitive?.booleanOrNull == true) {
                    sessions = listOf(
                        PrepSessionDTO(0, 0, "Poulet et riz pour 3 jours", 75, listOf("Cuire le riz", "Rôtir le poulet", "Mettre en boîtes")),
                        PrepSessionDTO(1, 3, "Bœuf et pâtes pour 3 jours", 70, listOf("Cuire les pâtes", "Saisir le bœuf", "Mettre en boîtes")),
                    ).filter { it.dayOffset < count }
                    days = days.mapIndexed { dayIndex, d ->
                        if (dayIndex >= 6) d else d.copy(meals = d.meals.map { m ->
                            if (m.type == MealType.LUNCH || m.type == MealType.DINNER) m.copy(prepSessionRef = if (dayIndex < 3) 0 else 1) else m
                        })
                    }
                }
                json.encodeToString(WeekEnvelope.serializer(), WeekEnvelope(prepSessions = sessions, days = days))
            }
        }
    }

    fun mealTypes(count: Int) = when (count) {
        2 -> listOf(MealType.LUNCH, MealType.DINNER)
        3 -> listOf(MealType.BREAKFAST, MealType.LUNCH, MealType.DINNER)
        4 -> listOf(MealType.BREAKFAST, MealType.LUNCH, MealType.SNACK, MealType.DINNER)
        else -> listOf(MealType.BREAKFAST, MealType.LUNCH, MealType.SNACK, MealType.DINNER, MealType.SNACK)
    }

    /** Protéine et féculent simulés, valeurs Ciqual pour 100 g. */
    private data class StubFood(val name: String, val protein: Double, val carbs: Double, val fat: Double, val price: Double, val aisle: Aisle)

    private val PROTEINS = listOf(
        StubFood("Poulet, filet sans peau cru", 23.4, 0.0, 1.5, 7.0, Aisle.VIANDE_POISSON),
        // Pas de thon : au plus 2 repas par semaine (FR-2719), la semaine simulée déclencherait des remplacements.
        StubFood("Dinde, escalope crue", 23.7, 0.0, 1.5, 9.0, Aisle.VIANDE_POISSON),
        StubFood("Boeuf, steak haché 5% MG cru", 21.9, 0.3, 4.6, 9.0, Aisle.VIANDE_POISSON),
    )
    private val STARCHES = listOf(
        StubFood("Riz thaï ou basmati cru", 7.1, 78.4, 0.6, 2.5, Aisle.EPICERIE),
        StubFood("Pâtes sèches, standard, crues", 12.0, 72.7, 1.6, 1.5, Aisle.EPICERIE),
        StubFood("Semoule de blé dur, crue", 11.8, 69.8, 1.3, 1.8, Aisle.EPICERIE),
    )
    /**
     * Plats simulés, réalistes et sans suffixe (`UITestAITransport.dishes` iOS) : les 7 premiers pour la semaine (un par
     * jour), les 7 suivants pour les jours régénérés, les remplacements et la seconde collation du jour.
     */
    val DISHES = mapOf(
        MealType.BREAKFAST to listOf(
            "Porridge au fromage blanc", "Tartines complètes et œufs brouillés", "Bol de skyr, flocons d'avoine et banane",
            "Pancakes à la banane", "Pain complet, jambon et kiwi", "Fromage blanc, muesli et pomme",
            "Omelette aux herbes et pain grillé", "Overnight oats à la pomme", "Crêpes de sarrasin et compote",
            "Yaourt grec, granola et poire", "Pain perdu à la cannelle", "Galettes de riz et fromage frais",
            "Smoothie banane et flocons d'avoine", "Tartine de ricotta et figues",
        ),
        MealType.LUNCH to listOf(
            "Poulet, riz et brocolis", "Bœuf sauté aux poivrons et nouilles", "Dinde à la provençale et semoule",
            "Pâtes bolognaise maison", "Chili con carne et riz", "Wok de poulet aux légumes", "Salade de pâtes à la dinde",
            "Couscous de poulet aux légumes", "Riz cantonais à la dinde", "Taboulé au poulet grillé", "Hachis parmentier",
            "Bœuf aux carottes et pâtes", "Poulet basquaise et riz", "Gratin de pâtes à la dinde",
        ),
        MealType.SNACK to listOf(
            "Skyr et amandes", "Yaourt grec et miel", "Fromage blanc aux fruits rouges", "Banane et noix",
            "Compote et biscuits secs", "Pomme et fromage frais", "Barre de céréales maison", "Cottage cheese et ananas",
            "Smoothie banane et lait", "Galettes de riz et chocolat noir", "Mélange de fruits secs",
            "Yaourt nature et granola", "Œuf dur et clémentine", "Riz au lait léger",
        ),
        MealType.DINNER to listOf(
            "Omelette aux pommes de terre", "Steak haché, purée et haricots verts", "Soupe de légumes et tartine au fromage",
            "Poulet rôti et semoule aux herbes", "Curry de dinde et riz basmati", "Gratin de courgettes au bœuf",
            "Pâtes au pesto et poulet", "Quiche sans pâte aux légumes", "Boulettes de bœuf à la tomate", "Fajitas au poulet",
            "Risotto aux champignons", "Dinde aux champignons et riz", "Ratatouille et œufs au plat",
            "Poêlée de légumes et poulet",
        ),
    )

    /** Plat de la semaine : un par jour ; second repas du même type dans la journée (collation) pris plus loin. */
    fun weekDish(type: MealType, offset: Int, occurrence: Int = 0): String {
        val pool = DISHES[type] ?: listOf("Assiette complète")
        return pool[(offset % 7 + occurrence * 7) % pool.size]
    }

    /** Autre plat (jour régénéré, repas remplacé) : premier de la seconde moitié absent des plats à éviter. */
    fun otherDish(type: MealType, offset: Int, avoid: Set<String>): String {
        val pool = DISHES[type] ?: listOf("Assiette complète")
        val order = pool.indices.map { pool[(7 + offset + it) % pool.size] }
        return order.firstOrNull { it !in avoid } ?: order[0]
    }
    private val TIMES = mapOf(MealType.BREAKFAST to "08:00", MealType.LUNCH to "12:30", MealType.SNACK to "17:00", MealType.DINNER to "20:00")

    /** Pain de mie au premier petit-déjeuner de la semaine : ligne de pain entamée, astuce de congélation (spec 033). */
    private fun breakfastBread(type: MealType, combo: Int) =
        if (type == MealType.BREAKFAST && combo == 0) listOf(IngredientDTO("Pain de mie blanc, préemballé", 50.0, "g", Aisle.BOULANGERIE, 0.0, unitPriceEur = 3.6)) else emptyList()

    /** Repas simulé : protéine, féculent et huile dosés pour tomber sur la part de cible ; `combo` varie l'association. */
    fun meal(type: MealType, share: Double, target: MacroTotals, name: String, draft: Boolean = false, combo: Int = 0): MealDTO {
        val protein = (target.proteinG * share).roundedSwift()
        val carbs = (target.carbsG * share).roundedSwift()
        val fat = (target.fatG * share).roundedSwift()
        val meat = PROTEINS[combo % PROTEINS.size]
        val starch = STARCHES[(combo / PROTEINS.size) % STARCHES.size]
        val starchG = (carbs / (starch.carbs / 100)).roundedSwift()
        val meatG = maxOf(0.0, ((protein - starchG * starch.protein / 100) / (meat.protein / 100)).roundedSwift())
        val oil = maxOf(0.0, (fat - meatG * meat.fat / 100 - starchG * starch.fat / 100).roundedSwift())
        return MealDTO(
            type = type, name = name,
            ingredients = listOf(
                IngredientDTO(starch.name, starchG, "g", starch.aisle, 0.0, unitPriceEur = starch.price),
                IngredientDTO(meat.name, meatG, "g", meat.aisle, 0.0, unitPriceEur = meat.price),
                IngredientDTO("Huile de colza", oil, "ml", Aisle.EPICERIE, 0.0, unitPriceEur = 3.0),
            ) + breakfastBread(type, combo),
            steps = if (draft) emptyList() else listOf("Cuire le féculent.", "Saisir la protéine.", "Servir."),
            prepMinutes = 10, costEur = 1.45, kcal = 4 * protein + 4 * carbs + 9 * fat, proteinG = protein, carbsG = carbs, fatG = fat,
            time = TIMES[type],
        )
    }
}
