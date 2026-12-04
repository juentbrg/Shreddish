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
        var inputTokens = 0L
        var cachedTokens = 0L
        var outputTokens = 0L
        var reasoningTokens = 0L
        val started = System.currentTimeMillis()
        val timeline = mutableListOf<String>()
        var constraints: GenerationConstraints? = null
        override suspend fun generate(kind: ResponseKind, instructions: String, input: String, onText: ((String) -> Unit)?): String {
            synchronized(this) { calls++; byKind.merge(kind.name, 1, Int::plus) }
            val t0 = System.currentTimeMillis() - started
            var usage = ""
            try {
                val text = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { call(kind, instructions, input).let { usage = it.second; it.first } }
                if (kind == ResponseKind.WEEK) constraints?.let { c ->
                    val fatal = runCatching { AIOutputValidator.validate(AIResponseDecoder.decodeWeek(text), c.copy(dayCount = 7)).fatal }
                        .getOrElse { listOf(it.message) }
                    if (fatal.isNotEmpty()) usage += " REJET $fatal"
                }
                return text
            } finally {
                val t1 = System.currentTimeMillis() - started
                val reason = Regex("\"previous_attempt_feedback\":\"([^\"]{0,60})").find(input)?.groupValues?.get(1)?.let { " « $it »" } ?: ""
                synchronized(this) { timeline += "${kind.name} ${t0 / 1000}→${t1 / 1000} s [$usage]$reason" }
            }
        }

        private fun call(kind: ResponseKind, instructions: String, input: String): Pair<String, String> {
            val connection = (URL("${OpenAIProtocol.BASE_URL}/responses").openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"; doOutput = true; connectTimeout = 15_000; readTimeout = 180_000
                setRequestProperty("Authorization", "Bearer $key"); setRequestProperty("Content-Type", "application/json")
            }
            connection.outputStream.use { it.write(OpenAIProtocol.requestBody(kind, instructions, input, stream = false).toByteArray()) }
            val status = connection.responseCode
            if (status !in 200..299) OpenAIProtocol.check(status, connection.errorStream?.bufferedReader()?.use { it.readText() })
            val body = connection.inputStream.bufferedReader().use { it.readText() }
            val usage = kotlinx.serialization.json.Json.parseToJsonElement(body).let { (it as kotlinx.serialization.json.JsonObject)["usage"] as? kotlinx.serialization.json.JsonObject }
            fun n(o: kotlinx.serialization.json.JsonObject?, k: String) = (o?.get(k) as? kotlinx.serialization.json.JsonPrimitive)?.content?.toLongOrNull() ?: 0
            val line: String
            synchronized(this) {
                inputTokens += n(usage, "input_tokens")
                cachedTokens += n(usage?.get("input_tokens_details") as? kotlinx.serialization.json.JsonObject, "cached_tokens")
                outputTokens += n(usage, "output_tokens")
                val reasoning = n(usage?.get("output_tokens_details") as? kotlinx.serialization.json.JsonObject, "reasoning_tokens")
                reasoningTokens += reasoning
                line = "in ${n(usage, "input_tokens")}/cache ${n(usage?.get("input_tokens_details") as? kotlinx.serialization.json.JsonObject, "cached_tokens")}/out ${n(usage, "output_tokens")}/raison $reasoning"
            }
            return OpenAIProtocol.outputText(body) to line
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
        val budget = System.getenv("SHREDDISH_EVAL_BUDGET")?.toDoubleOrNull() ?: 55.0
        val accepted = System.getenv("SHREDDISH_EVAL_ACCEPT")?.split(",")?.map { it.trim() }?.filter { it.isNotEmpty() }?.toSet() ?: emptySet()
        val profile = ProfileInput(Sex.MALE, 30, 188.0, 86.8, ActivityLevel.MODERATE, Goal.CUT,
            dailyActivity = DailyActivity.LIGHT, training = TrainingLoad(5, 60, TrainingIntensity.MODERATE))
        // Protéines adaptées au budget (FR-2717) si SHREDDISH_EVAL_ADAPT=1, comme l'application.
        val adapted = if (System.getenv("SHREDDISH_EVAL_ADAPT") == "1")
            BudgetProtein.perKg(profile, BudgetProtein.Budget(budget * 1.1, accepted = accepted)) else null
        val targets = NutritionCalculator.targets(profile.copy(proteinPerKg = adapted))
        val weeks = System.getenv("SHREDDISH_EVAL_WEEKS")?.toIntOrNull() ?: 1
        val excluded = System.getenv("SHREDDISH_EVAL_EXCLUDE")?.split(",")?.map { it.trim() }?.filter { it.isNotEmpty() } ?: emptyList()
        // Variété : réglage, sinon automatique selon le budget comme l'application (FR-2720).
        val variety = Variety.choice(System.getenv("SHREDDISH_EVAL_VARIETY"))
            ?: BudgetProtein.adaptedVariety(profile.copy(proteinPerKg = adapted), BudgetProtein.Budget(budget * 1.1, accepted = accepted))
        val settings = GenerationSettings(
            mealsPerDay = 4, maxPrepMinutes = 20, weeklyBudget = budget, tolerance = 0.10, excludedFoods = excluded,
            acceptedSmartBuys = accepted, variety = variety,
        )
        // Astuces comme l'application (FR-2718) : « oui » appliqués d'office seulement en budget serré sans achats malins.
        val withoutCuts = BudgetGuide.make(targets.macros, excluded, accepted = accepted.filter { PriceCatalog.shared.smartBuy(it) == null }.toSet(), variety = variety)
        val uses = PlanHacks.atGeneration(accepted.associateWith { true }, PlanHacks.isTight(budget * 1.1, withoutCuts.minimumEur(7)))
        val planAccepted = PlanHacks.accepted(uses)
        val out = StringBuilder("Cibles : ${targets.targetKcal} kcal, P ${targets.proteinG} g · G ${targets.carbsG} g · L ${targets.fatG} g\n")
        out.append("Protéines ${adapted ?: "objectif"} g/kg · Budget ${budget} € · ${weeks} semaine(s) enchaînée(s) · exclus ${excluded} · astuces ${accepted} · appliquées ${uses} · variété ${variety.raw}\n")
        val report = File(System.getenv("SHREDDISH_EVAL_OUT") ?: "build/budget-eval.txt")
        report.parentFile?.mkdirs()
        repeat(runs) { run ->
          // Restes non périssables reportés d'une semaine à l'autre, comme `PlanStore.carriedStock`.
          var stock = emptyList<StockItem>()
          for (week in 1..weeks) try {
            val client = Client(key)
            val base = settings.context(targets.macros, Goal.CUT, 5, null, MemoryCache())
            // Semaines enchaînées : jour 7 × (semaine − 1), stock encore bon jusqu'au dernier jour (FR-2723).
            val firstDay = 7 * (week - 1)
            val carriedIn = ShoppingListBuilder.usable(stock, firstDay + 6, accepted = planAccepted)
            val ctx = base.copy(
                hacks = PlanHacks.applied(uses), shoppingAccepted = planAccepted, carried = carriedIn.map { it.ingredient },
                preferences = base.preferences.copy(acceptedSmartBuys = PlanHacks.guideAccepted(accepted.associateWith { true }, uses).sorted()),
            )
            client.constraints = ctx.constraints
            val started = System.currentTimeMillis()
            val result = PlanGenerator(client).generateWeek(ctx, 7)
            val lines = ShoppingListBuilder.buildFromDays(result.plan.days, emptyList(), carriedIn.map { it.ingredient }, accepted = planAccepted)
            stock = ShoppingListBuilder.stockAfter(lines, lines, carriedIn, emptyList(), firstDay, accepted = planAccepted)
            val summary = ShoppingListBuilder.summary(lines, accepted = planAccepted)
            val kcal = result.plan.days.map { d -> d.meals.sumOf { it.kcal } }
            val protein = result.plan.days.map { d -> d.meals.sumOf { it.proteinG } }
            out.append("\n# Essai ${run + 1}.${week} : ticket ${"%.2f".format(summary.checkoutEur)} € · mangé ${"%.2f".format(summary.weekCostEur)} € · " +
                "${client.calls} appels ${client.byKind} · ${(System.currentTimeMillis() - started) / 1000} s\n")
            out.append("kcal/jour ${kcal.joinToString { "%.0f".format(it) }} · protéines ${protein.joinToString { "%.0f".format(it) }}\n")
            out.append("Avertissements : ${result.warnings}\n")
            out.append("Jetons : entrée ${client.inputTokens} (dont cache ${client.cachedTokens}) · sortie ${client.outputTokens} (dont raisonnement ${client.reasoningTokens})\n")
            out.append("Chronologie : ${client.timeline.joinToString(" | ")}\n")
            val guide = BudgetGuide.make(targets.macros, excluded, accepted = accepted)
            val proteinNames = guide.proteins.map { it.name }.toSet()
            val split = lines.groupBy { line ->
                when (line.name) { in proteinNames -> "protéines"; in guide.cheap -> "courants"; in guide.pricey -> "chers"; else -> "autres" }
            }.mapValues { (_, l) -> "%.2f".format(l.sumOf { it.costEur }) }
            out.append("Répartition du ticket : $split · niveau ${guide.level(budget / 7)?.raw}\n")
            for (line in lines.sortedByDescending { it.costEur }.take(8)) out.append("  ${line.name} : ${"%.2f".format(line.costEur)} €\n")
            // Paquets entamés : reste par ligne (gardé ou perdu), valeur du reste, stock reporté utilisé.
            out.append("Restes : gardés ${"%.2f".format(summary.keptEur)} € · perdus ${"%.2f".format(summary.wastedEur)} € · stock reçu ${carriedIn.size} lignes, laissé ${stock.size}\n")
            for ((line, packing) in lines.map { it to ShoppingListBuilder.packing(it.key, it.totalQuantity, it.unit, accepted = planAccepted) }
                .filter { it.second.leftoverValue >= 0.3 }.sortedByDescending { it.second.leftoverValue }) {
                out.append("  ${line.name} : besoin ${"%.0f".format(line.totalQuantity)} ${line.unit.raw} (stock ${"%.0f".format(line.fromPantry)}) · acheté ${"%.0f".format(packing.bought)} " +
                    "${packing.packs.joinToString("+") { "${it.count}×${"%.0f".format(it.size)}" }} · reste ${"%.2f".format(packing.leftoverValue)} € ${if (packing.perishable) "PERDU" else "gardé"}\n")
            }
            // Variété (FR-2719) : protéine principale des déjeuners et dîners ; coût des repas face au ticket (FR-2718).
            val mains = result.plan.days.flatMap { d -> d.meals.filter { it.type == MealType.LUNCH || it.type == MealType.DINNER } }
            out.append("Protéines principales : ${mains.groupingBy { VarietyCheck.mainProtein(it) ?: "—" }.eachCount().toList().sortedByDescending { it.second }} · " +
                "coût des repas ${"%.2f".format(result.plan.days.sumOf { d -> d.meals.sumOf { it.costEur } })} € · " +
                "variété restante ${VarietyCheck.repeatedMeals(result.plan.days, variety).size} repas · maximum ${variety.proteinCap(mains.size)}\n")
            out.append("Ingrédients protéinés : ${mains.flatMap { m -> m.ingredients.filter { (it.grams ?: 0.0) >= 60 && it.aisle == Aisle.VIANDE_POISSON }.map { it.name } }.groupingBy { it }.eachCount()}\n")
            out.append("Plats : ${result.plan.days.flatMap { d -> d.meals.map { it.name } }.distinct().joinToString(" | ")}\n")
          } catch (e: Exception) {
            out.append("\n# Essai ${run + 1}.${week} : échec ${e::class.simpleName} ${e.message}\n")
          }
            report.writeText(out.toString())
        }
        println(out)
    }
}
