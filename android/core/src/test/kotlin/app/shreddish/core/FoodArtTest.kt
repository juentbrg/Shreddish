package app.shreddish.core

import kotlin.test.Test
import kotlin.test.assertEquals

/** Dessin des aliments (spec 035) : mêmes attentes que `FoodArtTests.swift`. */
class FoodArtTest {
    private val repo = java.io.File(System.getProperty("shreddish.repo"))

    private fun names(folder: String, extension: String) =
        repo.resolve(folder).listFiles().orEmpty().filter { it.extension == extension }.map { it.nameWithoutExtension }.toSet()

    /** Chaque dessin de la table existe dans les illustrations partagées et dans les ressources de l'app. */
    @Test
    fun everyArtHasADrawing() {
        assertEquals(emptySet(), FoodArt.arts - names("shared/illustrations/food", "svg"))
        assertEquals(emptySet(), FoodArt.arts - names("android/app/src/main/res/drawable", "xml").map { it.removePrefix("food_") }.toSet())
    }

    @Test
    fun everyPricedProductIsDrawn() {
        assertEquals(emptyList(), PriceCatalog.shared.productsById.values.map { it.label }.filter { FoodArt.match(it) == null })
    }

    @Test
    fun namesPickTheirDrawing() {
        val cases = listOf(
            "Pommes de terre" to "patate", "Pommes" to "pomme", "Filet de poulet" to "dinde", "Cuisses de poulet" to "poulet",
            "Beurre de cacahuète" to "beurrecac", "Lait de coco" to "lait", "Haricots verts" to "haricotvert",
            "Chocolat noir 70 %" to "chocolat", "Huile d'olive" to "huile", "Œufs" to "oeufs", "Skyr nature" to "skyr",
            "Farine de pois chiches" to "farine", "Sauce tomate" to "coulis", "Pâtes complètes" to "pates",
            "Fruits rouges surgelés" to "fraise", "Maïs en conserve" to "mais", "Riz basmati" to "riz", "Graines de courge" to "graines",
            "Ail en poudre" to "epices", "Pain au chocolat" to "croissant", "Radis roses" to "radis", "Blancs d'œufs" to "oeufs",
            "Jus d'orange" to "jus", "Feuilles de laurier" to "herbes",
        )
        assertEquals(cases, cases.map { it.first to FoodArt.art(it.first) })
    }

    @Test
    fun unknownNamesFallBackToTheAisle() {
        assertEquals("legumes", FoodArt.art("Zorglub", Aisle.FRUITS_LEGUMES))
        assertEquals("plat", FoodArt.art("Zorglub"))
    }

    @Test
    fun mealShowsFoodsOfItsNameThenTheHeaviestWithoutCondiments() {
        fun line(name: String, quantity: Double, unit: String = "g") = IngredientDTO(name, quantity, unit, Aisle.EPICERIE)
        val foods = listOf(line("Huile d'olive", 10.0, "ml"), line("Riz basmati", 70.0), line("Filet de poulet", 180.0), line("Brocoli", 250.0), line("Tomate", 60.0))
        assertEquals(listOf("dinde", "riz", "brocoli"), FoodArt.meal("Poulet, riz", foods))
        assertEquals(listOf("brocoli", "dinde", "riz"), FoodArt.meal("Assiette complète", foods))
        assertEquals(listOf("riz", "dinde"), FoodArt.cited("Cuis le riz, puis ajoute le poulet.", foods))
        assertEquals(emptyList(), FoodArt.cited("Sers chaud.", foods))
        assertEquals(listOf("pizza"), FoodArt.meal("Pizza du vendredi", emptyList()))
        assertEquals(listOf("cafe"), FoodArt.meal("Café", listOf(line("Café", 10.0))))
    }
}
