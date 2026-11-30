package app.shreddish.core

import kotlinx.coroutines.runBlocking
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import kotlin.test.Test

/**
 * Banc d'évaluation du budget (spec 027) : vraies générations OpenAI, ticket mesuré comme l'onglet Courses.
 * Lancé seulement à la demande (`SHREDDISH_EVAL=3 ./gradlew :core:test --tests '*BudgetEval*'`), jamais en CI :
 * chaque essai est facturé. Clé lue dans `ios/Config/Secrets.xcconfig` ou `OPENAI_API_KEY`, jamais affichée.
 * Profil de référence : homme 30 ans, 188 cm, 86,8 kg, sèche, peu actif, 5 séances de 60 min ; 4 repas, 20 min,
 * budget 55 € sur le ticket, tolérance 10 %.
 */
class BudgetEval {
    private fun key(): String? = System.getenv("OPENAI_API_KEY")?.takeIf { it.isNotBlank() }
        ?: generateSequence(File("").absoluteFile) { it.parentFile }.map { File(it, "ios/Config/Secrets.xcconfig") }.firstOrNull { it.exists() }
            ?.readLines()?.firstOrNull { it.trimStart().startsWith("OPENAI_API_KEY") }?.substringAfter("=")?.trim()?.takeIf { it.isNotBlank() }

    /** Client minimal (même protocole que l'app), avec compteur d'appels. */
    private class Client(private val key: String) : AIClient {
        var calls = 0
        val byKind = sortedMapOf<String, Int>()
        override suspend fun generate(kind: ResponseKind, instructions: String, input: String, onText: ((String) -> Unit)?): String {
            synchronized(this) { calls++; byKind.merge(kind.name, 1, Int::plus) }
            val connection = (URL("${OpenAIProtocol.BASE_URL}/responses").openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"; doOutput = true; connectTimeout = 15_000; readTimeout = 180_000
                setRequestProperty("Authorization", "Bearer $key"); setRequestProperty("Content-Type", "application/json")
            }
            connection.outputStream.use { it.write(OpenAIProtocol.requestBody(kind, instructions, input, stream = false).toByteArray()) }
            val status = connection.responseCode
            if (status !in 200..299) OpenAIProtocol.check(status, connection.errorStream?.bufferedReader()?.use { it.readText() })
            return OpenAIProtocol.outputText(connection.inputStream.bufferedReader().use { it.readText() })
        }
    }

    private class MemoryCache : FoodMatchCache {
        private val map = HashMap<String, FoodMatchCache.Known>()
        override fun code(key: String) = map[key]
        override fun store(code: Int?, key: String) { map[key] = FoodMatchCache.Known(code) }
    }

    @Test fun week() = runBlocking {
        val runs = System.getenv("SHREDDISH_EVAL")?.toIntOrNull() ?: return@runBlocking
        val key = key() ?: error("Clé OpenAI absente")
        val targets = NutritionCalculator.targets(
            ProfileInput(Sex.MALE, 30, 188.0, 86.8, ActivityLevel.MODERATE, Goal.CUT,
                dailyActivity = DailyActivity.LIGHT, training = TrainingLoad(5, 60, TrainingIntensity.MODERATE)),
        )
        val settings = GenerationSettings(mealsPerDay = 4, maxPrepMinutes = 20, weeklyBudget = 55.0, tolerance = 0.10, budgetBasis = BudgetBasis.CHECKOUT)
        val out = StringBuilder("Cibles : ${targets.targetKcal} kcal, P ${targets.proteinG} g · G ${targets.carbsG} g · L ${targets.fatG} g\n")
        val report = File(System.getenv("SHREDDISH_EVAL_OUT") ?: "build/budget-eval.txt")
        report.parentFile?.mkdirs()
        repeat(runs) { run ->
          try {
            val client = Client(key)
            val ctx = settings.context(targets.macros, Goal.CUT, 5, null, MemoryCache())
            val started = System.currentTimeMillis()
            val result = PlanGenerator(client).generateWeek(ctx, 7)
            val lines = ShoppingListBuilder.buildFromDays(result.plan.days, emptyList(), emptyList())
            val summary = ShoppingListBuilder.summary(lines)
            val kcal = result.plan.days.map { d -> d.meals.sumOf { it.kcal } }
            val protein = result.plan.days.map { d -> d.meals.sumOf { it.proteinG } }
            out.append("\n# Essai ${run + 1} : ticket ${"%.2f".format(summary.checkoutEur)} € · mangé ${"%.2f".format(summary.weekCostEur)} € · " +
                "${client.calls} appels ${client.byKind} · ${(System.currentTimeMillis() - started) / 1000} s\n")
            out.append("kcal/jour ${kcal.joinToString { "%.0f".format(it) }} · protéines ${protein.joinToString { "%.0f".format(it) }}\n")
            out.append("Avertissements : ${result.warnings}\n")
            for (line in lines.sortedByDescending { it.costEur }.take(8)) out.append("  ${line.name} : ${"%.2f".format(line.costEur)} €\n")
            out.append("Plats : ${result.plan.days.flatMap { d -> d.meals.map { it.name } }.distinct().joinToString(" | ")}\n")
          } catch (e: Exception) {
            out.append("\n# Essai ${run + 1} : échec ${e::class.simpleName} ${e.message}\n")
          }
            report.writeText(out.toString())
        }
        println(out)
    }
}
