package app.shreddish.data

import app.shreddish.core.PlanHacks

import androidx.room.Dao
import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Index
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.withTransaction
import app.shreddish.core.Aisle
import app.shreddish.core.BudgetMath
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MealStatus
import app.shreddish.core.MeasureUnit
import app.shreddish.core.PriceLevel
import app.shreddish.core.PriceRegion
import app.shreddish.core.ReceiptSample
import app.shreddish.core.ShoppingLine
import app.shreddish.core.ShoppingListBuilder
import app.shreddish.core.StockItem
import app.shreddish.core.ShoppingSummary
import app.shreddish.core.TextNormalizer
import kotlinx.coroutines.flow.Flow

/** Article de la liste de courses (`ShoppingItem` iOS) ; `key` garde la coche entre deux reconstructions. */
@Entity(
    tableName = "shopping_item",
    foreignKeys = [ForeignKey(entity = PlanEntity::class, parentColumns = ["id"], childColumns = ["planId"], onDelete = ForeignKey.CASCADE)],
    indices = [Index("planId")],
)
data class ShoppingItemEntity(
    @PrimaryKey(autoGenerate = true) val id: Long = 0,
    val planId: String,
    val name: String,
    val key: String,
    val totalQuantity: Double,
    val unitRaw: String,
    val aisleRaw: String,
    val costEur: Double,
    val isChecked: Boolean = false,
) {
    val unit get() = MeasureUnit.of(unitRaw) ?: MeasureUnit.G
    val aisle get() = Aisle.of(aisleRaw) ?: Aisle.AUTRE
    val line get() = ShoppingLine(key, name, totalQuantity, unit, aisle, costEur)
    fun packing(accepted: Set<String>) = ShoppingListBuilder.packing(key, totalQuantity, unit, accepted = accepted)
    /** Produit du catalogue (début de la clé). */
    val productId get() = key.substringBefore('|')
}

/** Courses d'un planning validées (spec 019) : liste figée telle qu'achetée. */
@Entity(tableName = "shopping_validation")
data class ShoppingValidationEntity(@PrimaryKey val planId: String, val validatedAtMillis: Long)

/** Montant payé en caisse pour un planning (`ShoppingReceipt`, spec 017 FR-1718), devise locale. */
@Entity(tableName = "shopping_receipt")
data class ReceiptEntity(@PrimaryKey val planId: String, val amount: Double, val recordedAtMillis: Long) {
    companion object { val AMOUNT_RANGE = 1.0..2000.0 }
}

/** Réponse à un achat malin (spec 027) par produit d'origine : accepté ou refusé ; absent : pas encore proposé. */
@Entity(tableName = "smart_buy_choice")
data class SmartBuyChoiceEntity(@PrimaryKey val productId: String, val accepted: Boolean)

@Dao
interface ShoppingDao {
    @Query("SELECT * FROM shopping_item ORDER BY id") fun observeItems(): Flow<List<ShoppingItemEntity>>
    @Query("SELECT * FROM shopping_item WHERE planId = :planId ORDER BY id") suspend fun items(planId: String): List<ShoppingItemEntity>
    @Query("DELETE FROM shopping_item WHERE planId = :planId") suspend fun clear(planId: String)
    @Query("DELETE FROM shopping_item WHERE planId = :planId AND isChecked = 0") suspend fun clearUnchecked(planId: String)
    @Insert suspend fun insert(items: List<ShoppingItemEntity>)
    @Query("UPDATE shopping_item SET isChecked = :checked WHERE id = :id") suspend fun setChecked(id: Long, checked: Boolean)
    @Query("UPDATE shopping_item SET isChecked = 0 WHERE planId = :planId") suspend fun uncheckAll(planId: String)

    @Query("SELECT * FROM shopping_validation") fun observeValidations(): Flow<List<ShoppingValidationEntity>>
    @Query("SELECT * FROM shopping_validation WHERE planId = :planId") suspend fun validation(planId: String): ShoppingValidationEntity?
    @Insert(onConflict = OnConflictStrategy.IGNORE) suspend fun validate(validation: ShoppingValidationEntity)
    @Query("DELETE FROM shopping_validation WHERE planId = :planId") suspend fun reopen(planId: String)

    @Query("SELECT * FROM shopping_receipt") fun observeReceipts(): Flow<List<ReceiptEntity>>
    @Query("SELECT * FROM shopping_receipt") suspend fun receipts(): List<ReceiptEntity>
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun saveReceipt(receipt: ReceiptEntity)

    @Query("SELECT * FROM smart_buy_choice") fun observeChoices(): Flow<List<SmartBuyChoiceEntity>>
    @Query("SELECT * FROM smart_buy_choice") suspend fun choices(): List<SmartBuyChoiceEntity>
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun setChoice(choice: SmartBuyChoiceEntity)
    @Query("DELETE FROM smart_buy_choice WHERE productId = :productId") suspend fun clearChoice(productId: String)
}

/**
 * Listes de courses (portage des fonctions de courses de `PlanStore` iOS et de `ShoppingCarryOver`) : avant validation,
 * repas mangés ou sautés retirés ; quantités pour tout le foyer ; restes déjà achetés la semaine d'avant déduits.
 */
/**
 * Astuces d'achat par planning (spec 027, FR-2718), réglage de l'appareil comme sur iOS (`PlanHacks`, UserDefaults) :
 * planning → produit d'origine → usage. Sans stockage (tests) : aucune.
 */
/**
 * Stock tenu à la main (spec 027, FR-2725, `ManualStock` iOS) : articles ajoutés et stock calculé déclaré épuisé (clé de
 * ligne → jour). Réglages de l'appareil (mêmes préférences que les astuces), pas de table.
 */
object ManualStockStore {
    private const val ITEMS = "manualStock"
    private const val REMOVALS = "stockRemovals"
    private val json = kotlinx.serialization.json.Json { ignoreUnknownKeys = true }
    private val _revision = kotlinx.coroutines.flow.MutableStateFlow(0)
    /** Change à chaque modification : courses et page du stock recalculées. */
    val revision: kotlinx.coroutines.flow.StateFlow<Int> = _revision

    fun items(): List<app.shreddish.core.ManualStockItem> = runCatching {
        json.decodeFromString(kotlinx.serialization.builtins.ListSerializer(app.shreddish.core.ManualStockItem.serializer()), PlanHackStore.prefs?.getString(ITEMS, null) ?: "[]")
    }.getOrDefault(emptyList())

    fun save(items: List<app.shreddish.core.ManualStockItem>) {
        val prefs = PlanHackStore.prefs ?: return
        prefs.edit().putString(ITEMS, json.encodeToString(kotlinx.serialization.builtins.ListSerializer(app.shreddish.core.ManualStockItem.serializer()), items)).apply()
        _revision.value += 1
    }

    fun removals(): Map<String, Int> = runCatching {
        val obj = org.json.JSONObject(PlanHackStore.prefs?.getString(REMOVALS, null) ?: "{}")
        obj.keys().asSequence().associateWith { obj.getInt(it) }
    }.getOrDefault(emptyMap())

    /** Stock calculé d'un produit déclaré épuisé au jour `day` (achats suivants gardés). */
    fun remove(key: String, day: Int) {
        val prefs = PlanHackStore.prefs ?: return
        val all = removals().toMutableMap()
        all[key] = maxOf(all[key] ?: day, day)
        prefs.edit().putString(REMOVALS, org.json.JSONObject(all as Map<*, *>).toString()).apply()
        _revision.value += 1
    }

    fun clear() {
        PlanHackStore.prefs?.edit()?.remove(ITEMS)?.remove(REMOVALS)?.apply()
        _revision.value += 1
    }

    /** Export (RGPD). */
    /**
     * Export (même forme qu'iOS) : `manualStock` en liste, `stockRemovals` à part ; jours comptés comme iOS (numéro de
     * jour julien, `LocalDay.julianDayNumber`), ici gardés en jours depuis 1970.
     */
    fun exportItems(): org.json.JSONArray = org.json.JSONArray(items().map {
        org.json.JSONObject().put("product", it.productId).put("quantity", it.quantity).put("addedDay", it.addedDay + JULIAN_1970)
            .put("estimated", it.estimated).put("frozen", it.frozen)
    })

    fun exportRemovals(): org.json.JSONObject = org.json.JSONObject().apply { removals().forEach { (key, day) -> put(key, day + JULIAN_1970) } }

    /** Numéro de jour julien du 1er janvier 1970. */
    private const val JULIAN_1970 = 2_440_588
}

object PlanHackStore {
    @Volatile var prefs: android.content.SharedPreferences? = null
    private const val KEY = "planHacks"
    private val _revision = kotlinx.coroutines.flow.MutableStateFlow(0)
    /** Change à chaque réponse : écrans recalculés. */
    val revision: kotlinx.coroutines.flow.StateFlow<Int> = _revision

    private fun all(): org.json.JSONObject = runCatching { org.json.JSONObject(prefs?.getString(KEY, null) ?: "{}") }.getOrDefault(org.json.JSONObject())

    fun uses(planId: String): Map<String, PlanHacks.Use> {
        val plan = all().optJSONObject(planId) ?: return emptyMap()
        return plan.keys().asSequence().mapNotNull { key -> PlanHacks.Use.of(plan.optString(key))?.let { key to it } }.toMap()
    }

    fun accepted(planId: String) = PlanHacks.accepted(uses(planId))

    fun store(planId: String, uses: Map<String, PlanHacks.Use>) {
        val prefs = prefs ?: return
        val all = all()
        if (uses.isEmpty()) all.remove(planId) else all.put(planId, org.json.JSONObject(uses.mapValues { it.value.raw }))
        prefs.edit().putString(KEY, all.toString()).apply()
        _revision.value += 1
    }

    /** null : de nouveau proposée. */
    fun set(planId: String, productId: String, use: PlanHacks.Use?) =
        store(planId, uses(planId).toMutableMap().apply { if (use == null) remove(productId) else put(productId, use) })

    fun clear() { prefs?.edit()?.remove(KEY)?.apply(); _revision.value += 1 }
}

/** Bandeaux du budget effacés, par planning (2026-12-15, `BudgetNotice` iOS) : réglages de l'appareil. */
object BudgetNoticeStore {
    private const val KEY = "budgetNoticeDismissed"
    private val _revision = kotlinx.coroutines.flow.MutableStateFlow(0)
    /** Change à chaque effacement : bandeau recalculé. */
    val revision: kotlinx.coroutines.flow.StateFlow<Int> = _revision

    val notice = app.shreddish.core.BudgetNotice(
        load = {
            val json = runCatching { org.json.JSONObject(PlanHackStore.prefs?.getString(KEY, null) ?: "{}") }.getOrDefault(org.json.JSONObject())
            json.keys().asSequence().associateWith { json.optString(it) }
        },
        save = { all ->
            PlanHackStore.prefs?.edit()?.putString(KEY, org.json.JSONObject(all).toString())?.apply()
            _revision.value += 1
        },
    )

    fun clear() { PlanHackStore.prefs?.edit()?.remove(KEY)?.apply(); _revision.value += 1 }
}

class ShoppingStore(private val database: ShreddishDatabase) {
    private val dao = database.shopping()
    private val plans = database.plans()

    /** Réponses de l'appareil aux astuces (oui, non) : appliquées d'office sous le minimum seulement (FR-2718). */
    suspend fun choices() = dao.choices().associate { it.productId to it.accepted }

    /** Achats malins acceptés sur l'appareil (repères du minimum estimé, propositions avant de générer). */
    suspend fun accepted() = dao.choices().filter { it.accepted }.map { it.productId }.toSet()

    private suspend fun allPlans() = (plans.activePlans() + plans.pastPlans()).map { plans.withDays(it) }

    /** Planning qui précède directement `plan` (fini au plus 8 jours avant son début), actif ou archivé. */
    suspend fun previousPlan(plan: PlanEntity): PlanWithDays? = allPlans()
        .filter { it.plan.id != plan.id && it.plan.startDay.isBefore(plan.startDay) && !it.endDay.isBefore(plan.startDay.minusDays(8)) }
        .maxWithOrNull(compareBy({ it.plan.startDayKey }, { it.plan.createdAtMillis }))

    /** Stock laissé par les plannings précédents et ajouté à la main, encore bon jusqu'au dernier jour de `plan`, hors déclarés. */
    suspend fun carriedStock(plan: PlanEntity): List<IngredientDTO> = stockEntries(plan).map { it.ingredient }

    /**
     * Même stock avec le dernier jour où chaque article reste bon, pour le montrer (FR-2723, FR-2725). `goodOn` : stock
     * encore bon ce jour-là plutôt que jusqu'au dernier jour du planning (articles qui ne tiennent pas jusqu'au bout, déjà
     * diminués des repas d'avant).
     */
    suspend fun stockEntries(plan: PlanEntity, goodOn: java.time.LocalDate? = null): List<app.shreddish.core.StockEntry> = background {
        usableStock(history(previousPlan(plan)), plan.pantry, plans.withDays(plan).endDay, goodOn)
    }

    /**
     * Stock montré pour un planning (FR-2728, `PlanStore.shownStock` iOS) : `entries` (stock entrant) diminué de ce qu'ont
     * pris ses repas mangés (part mangée d'un repas mangé en partie), même clé d'achat et même part comestible que le
     * report ; produit épuisé retiré. Repas prévus ou sautés : rien. Calcul dérivé : un repas décoché rend sa part.
     */
    suspend fun shownStock(entries: List<app.shreddish.core.StockEntry>, plan: PlanWithDays): List<app.shreddish.core.StockEntry> = background {
        val meals = plan.days.flatMap { it.meals }.filter { it.status == MealStatus.EATEN }
        if (meals.isEmpty() || entries.isEmpty()) return@background entries
        val owned = database.preferences().read()?.supplements ?: emptyList()
        val portions = Household.portions(database.members().all())
        val ingredients = meals.flatMap { meal ->
            val part = (meal.eatenFraction ?: 1.0) * portions
            meal.ingredients.map { if (part == 1.0) it else it.copy(quantity = it.quantity * part, costEur = it.costEur * part) }
        }
        val accepted = PlanHackStore.accepted(plan.plan.id)
        val carried = entries.map { StockItem(it.ingredient, 0, it.manualId) }
        val lines = ShoppingListBuilder.build(ingredients, owned, plan.plan.pantry + carried.map { it.ingredient }, accepted = accepted)
        val left = ShoppingListBuilder.left(lines, carried, plan.plan.pantry, accepted = accepted)
        entries.zip(left).mapNotNull { (entry, item) ->
            item?.let { entry.copy(ingredient = entry.ingredient.copy(quantity = it.ingredient.quantity), eaten = maxOf(0.0, entry.ingredient.quantity - it.ingredient.quantity)) }
        }
    }

    /** Stock pour un planning à venir du `startDay` au `endDay` (génération, spec 027 FR-2714). */
    suspend fun carriedStock(startDay: java.time.LocalDate, endDay: java.time.LocalDate, declared: List<IngredientDTO>): List<IngredientDTO> =
        stockEntries(startDay, endDay, declared).map { it.ingredient }

    /** Stock d'un planning pas encore créé (page « Gérer mon stock » sans planning, génération). */
    suspend fun stockEntries(startDay: java.time.LocalDate, endDay: java.time.LocalDate, declared: List<IngredientDTO>, goodOn: java.time.LocalDate? = null): List<app.shreddish.core.StockEntry> = background {
        val previous = allPlans()
            .filter { it.plan.startDay.isBefore(startDay) && !it.endDay.isBefore(startDay.minusDays(8)) }
            .maxWithOrNull(compareBy({ it.plan.startDayKey }, { it.plan.createdAtMillis }))
        usableStock(history(previous), declared, endDay, goodOn)
    }

    /** Plannings suivis avant un planning : le précédent, puis le sien… (`CARRY_WEEKS` au plus). */
    private suspend fun history(previous: PlanWithDays?): List<PlanWithDays> {
        val list = mutableListOf<PlanWithDays>()
        var current = previous
        while (current != null && list.size < CARRY_WEEKS) {
            list += current
            current = previousPlan(current.plan)
        }
        return list
    }

    /**
     * Stock entrant dans le planning visé (fini le `last`), `history` : plannings précédents du plus récent au plus ancien
     * (spec 027, FR-2722, FR-2725). Articles ajoutés à la main entrés une seule fois (`ManualStock.entryIndex`), stock
     * déclaré épuisé retiré à chaque étape ; stock consommé par chaque planning recalculé avec son stock entrant. `goodOn` :
     * dernier tri sur la conservation à ce jour plutôt qu'au `last`.
     */
    private suspend fun usableStock(history: List<PlanWithDays>, declared: List<IngredientDTO>, last: java.time.LocalDate, goodOn: java.time.LocalDate? = null): List<app.shreddish.core.StockEntry> {
        val chainEnds = listOf(last.toEpochDay().toInt()) + history.map { it.endDay.toEpochDay().toInt() }
        val manual = app.shreddish.core.ManualStock.entries(ManualStockStore.items(), chainEnds)
        val removals = ManualStockStore.removals()
        suspend fun carried(index: Int): List<StockItem> {
            val through = if (index == 0) goodOn?.toEpochDay()?.toInt() ?: chainEnds[0] else chainEnds[index]
            if (index >= history.size) return ShoppingListBuilder.usable(manual[index] ?: emptyList(), through)
            val source = history[index]
            val accepted = PlanHackStore.accepted(source.plan.id)
            val before = carried(index + 1)
            // Les articles enregistrés ne gardent pas la part prise dans le stock : lignes recalculées avec ce stock entrant.
            // Repas sautés exclus : ce qu'ils devaient prendre aux achats reste en stock (2026-12-20).
            val consumed = lines(source, allMeals = true, carried = before.map { it.ingredient })
            val items = dao.items(source.plan.id)
            // Article coché sous une ancienne clé (spec 020) : rattaché à sa clé actuelle, comparé aux repas.
            val keys = consumed.map { it.key }.toSet()
            val bought = items.filter { it.isChecked }.map { item ->
                val current = if (item.key in keys) null else ShoppingListBuilder.currentKey(item.name, item.unit, item.aisle)
                if (current != null) item.line.copy(key = current) else item.line
            }
            val after = ShoppingListBuilder.stockAfter(
                consumed, bought, before, source.plan.pantry, source.plan.startDay.toEpochDay().toInt(), accepted = accepted,
                skipped = skippedLines(source),
            )
            val present = app.shreddish.core.ManualStock.withoutRemoved(after + (manual[index] ?: emptyList()), removals, accepted = accepted)
            return ShoppingListBuilder.usable(present, through, accepted = accepted)
        }
        val names = declared.map { TextNormalizer.singular(it.name) }.toSet()
        val accepted = history.firstOrNull()?.let { PlanHackStore.accepted(it.plan.id) } ?: emptySet()
        return carried(0).filter { TextNormalizer.singular(it.ingredient.name) !in names }.map {
            app.shreddish.core.StockEntry(it.ingredient, it.boughtDay + (ShoppingListBuilder.keepsDays(it, accepted = accepted) ?: app.shreddish.core.ShelfLife.PANTRY_DAYS), it.manualId)
        }
    }

    /** Lignes de courses ; `allMeals` : tous les repas (coût de la semaine, stock consommé) ; `carried` : stock entrant déjà connu. */
    suspend fun lines(plan: PlanWithDays, allMeals: Boolean = false, carried: List<IngredientDTO>? = null): List<ShoppingLine> = background {
        val owned = database.preferences().read()?.supplements ?: emptyList()
        val portions = Household.portions(database.members().all())
        // Stock consommé (`carried` connu) : repas sautés exclus, leurs ingrédients restent chez soi (FR-2725).
        val ingredients = plan.days.flatMap { it.meals }
            .filter { if (carried != null) it.status != MealStatus.SKIPPED else allMeals || it.status == MealStatus.PLANNED }.flatMap { it.ingredients }
            .map { if (portions == 1.0) it else it.copy(quantity = it.quantity * portions, costEur = it.costEur * portions) }
        ShoppingListBuilder.build(ingredients, owned, plan.plan.pantry + (carried ?: carriedStock(plan.plan)), accepted = PlanHackStore.accepted(plan.plan.id))
    }

    /** Courses des repas sautés d'un planning, sans stock : part des achats qu'ils devaient prendre (2026-12-20). */
    private suspend fun skippedLines(plan: PlanWithDays): List<ShoppingLine> = background {
        val meals = plan.days.flatMap { it.meals }.filter { it.status == MealStatus.SKIPPED }
        if (meals.isEmpty()) return@background emptyList()
        val owned = database.preferences().read()?.supplements ?: emptyList()
        val portions = Household.portions(database.members().all())
        val ingredients = meals.flatMap { it.ingredients }
            .map { if (portions == 1.0) it else it.copy(quantity = it.quantity * portions, costEur = it.costEur * portions) }
        ShoppingListBuilder.build(ingredients, owned, emptyList(), accepted = PlanHackStore.accepted(plan.plan.id))
    }

    suspend fun isValidated(planId: String) = dao.validation(planId) != null

    /**
     * Courses des plannings terminés ou en historique figées (spec 019) : déjà faites, et la semaine suivante déduit
     * leurs restes cochés (`PlanStore.validatePastShopping`). Validation datée du premier jour du planning.
     */
    suspend fun validatePast(today: java.time.LocalDate) {
        val plans = (database.plans().activePlans() + database.plans().pastPlans()).map { database.plans().withDays(it) }
        for (plan in plans) {
            if (plan.plan.isCurrent && !plan.endDay.isBefore(today)) continue
            if (isValidated(plan.plan.id)) continue
            val start = plan.plan.startDay.atStartOfDay(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()
            dao.validate(ShoppingValidationEntity(plan.plan.id, start))
        }
    }

    /**
     * Reconstruit la liste depuis le planning (spec 027, FR-2727) : lignes cochées gardées telles qu'achetées (quantité,
     * paquets, prix), même si leurs repas sont mangés ou retirés ; seules les lignes non cochées sont recalculées, pour ce
     * que les achats ne couvrent pas.
     */
    suspend fun rebuild(planId: String) = database.withTransaction {
        if (isValidated(planId)) return@withTransaction
        val entity = plans.plan(planId) ?: return@withTransaction
        val lines = unboughtLines(plans.withDays(entity), dao.items(planId))
        dao.clearUnchecked(planId)
        dao.insert(lines.map { ShoppingItemEntity(planId = planId, name = it.name, key = it.key, totalQuantity = it.totalQuantity, unitRaw = it.unit.raw, aisleRaw = it.aisle.raw, costEur = it.costEur) })
    }

    /**
     * Lignes à acheter en plus des lignes cochées (FR-2727). Article coché enregistré sous une ancienne clé (spec 020 :
     * « tomate concassee en conserve » devenu « tomates conserve ») : rattaché à sa clé actuelle.
     */
    private suspend fun unboughtLines(plan: PlanWithDays, items: List<ShoppingItemEntity>): List<ShoppingLine> {
        val lines = lines(plan)
        val keys = lines.map { it.key }.toSet()
        val bought = items.filter { it.isChecked }.map { item ->
            val current = if (item.key in keys) null else ShoppingListBuilder.currentKey(item.name, item.unit, item.aisle)
            if (current != null) item.line.copy(key = current) else item.line
        }
        return ShoppingListBuilder.remaining(lines, bought, accepted = PlanHackStore.accepted(plan.plan.id))
    }

    suspend fun rebuildActive() { for (plan in plans.activePlans()) rebuild(plan.id) }

    /** Liste faite avec d'autres repas, quantités ou prix : reconstruite. Lignes cochées hors comparaison : achats figés. */
    suspend fun rebuildIfStale(plan: PlanWithDays): Unit = background {
        if (isValidated(plan.plan.id)) return@background
        val items = dao.items(plan.plan.id)
        val lines = unboughtLines(plan, items)
        val open = items.filter { !it.isChecked }
        val stale = lines.map { it.key }.sorted() != open.map { it.key }.sorted() ||
            (plan.plan.isCurrent && lines.map { "${it.key}=${it.totalQuantity}=${it.costEur}" }.sorted() != open.map { "${it.key}=${it.totalQuantity}=${it.costEur}" }.sorted())
        if (stale) rebuild(plan.plan.id)
    }

    /** Après une coche : ligne décochée (achat figé) recalculée avec les autres lignes non cochées (FR-2727). */
    suspend fun rebuildIfStale(planId: String) { plans.plan(planId)?.let { rebuildIfStale(plans.withDays(it)) } }

    /** Courses du planning suivant recalculées après une coche (reste déjà acheté). */
    suspend fun rebuildFollowing(after: PlanEntity) {
        for (next in plans.activePlans().filter { it.startDay.isAfter(after.startDay) }) {
            if (previousPlan(next)?.plan?.id == after.id) rebuild(next.id)
        }
    }

    /** Ticket de tous les repas, mangés compris : coût de la semaine face au budget (spec 019). */
    suspend fun fullSummary(plan: PlanWithDays): ShoppingSummary = background {
        ShoppingListBuilder.summary(lines(plan, allMeals = true), accepted = PlanHackStore.accepted(plan.plan.id))
    }

    /** Calculs de courses et de stock hors du fil principal (interface fluide sur les appareils lents). */
    private suspend fun <T> background(block: suspend () -> T): T =
        kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { block() }

    suspend fun toggle(item: ShoppingItemEntity) = dao.setChecked(item.id, !item.isChecked)

    suspend fun validate(planId: String) = dao.validate(ShoppingValidationEntity(planId, System.currentTimeMillis()))

    suspend fun reopen(planId: String) {
        dao.reopen(planId)
        rebuild(planId)
    }

    /** Astuce acceptée ou refusée sur l'appareil (Préférences, avant de générer) : appliquée d'office sous le minimum. */
    suspend fun decide(productId: String, accepted: Boolean) {
        dao.setChoice(SmartBuyChoiceEntity(productId, accepted))
    }

    /** Réponse retirée : astuce de nouveau proposée. */
    suspend fun undecide(productId: String) = dao.clearChoice(productId)

    /** Réponse de la carte des courses : pour ce planning, gardée aussi pour l'appareil ; liste recalculée (coches gardées). */
    suspend fun decide(planId: String, productId: String, accepted: Boolean) {
        PlanHackStore.set(planId, productId, if (accepted) PlanHacks.Use.ACCEPTED else PlanHacks.Use.DECLINED)
        dao.setChoice(SmartBuyChoiceEntity(productId, accepted))
        rebuild(planId)
    }

    /** Montant payé enregistré ou remplacé. */
    suspend fun recordReceipt(planId: String, amount: Double) {
        if (amount in ReceiptEntity.AMOUNT_RANGE) dao.saveReceipt(ReceiptEntity(planId, amount, System.currentTimeMillis()))
    }

    /** Tickets saisis depuis `sinceMillis`, avec le ticket estimé de leur planning (euros France). */
    suspend fun receiptSamples(sinceMillis: Long): List<ReceiptSample> {
        val receipts = dao.receipts().filter { it.recordedAtMillis >= sinceMillis }
        if (receipts.isEmpty()) return emptyList()
        return receipts.mapNotNull { receipt ->
            plans.plan(receipt.planId)?.let { ReceiptSample(receipt.planId, receipt.amount, ShoppingListBuilder.summary(dao.items(it.id).map { item -> item.line }).checkoutEur) }
        }
    }

    /** Reste à acheter : articles pas encore cochés (spec 018). */
    fun remaining(items: List<ShoppingItemEntity>) = BudgetMath.cents(items.filter { !it.isChecked }.sumOf { it.costEur })

    companion object {
        /** Plannings remontés au plus pour le stock (borne de récursion ; la conservation fait le tri, FR-2723). */
        const val CARRY_WEEKS = 4

        fun level(region: PriceRegion, samples: List<ReceiptSample>, excluding: String? = null) = PriceLevel.calibrated(region, samples, excluding)
    }
}
