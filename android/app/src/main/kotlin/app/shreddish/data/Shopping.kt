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
import app.shreddish.core.ShoppingSummary
import app.shreddish.core.TextNormalizer
import kotlinx.coroutines.flow.Flow
import java.util.UUID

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
}

/**
 * Listes de courses (portage des fonctions de courses de `PlanStore` iOS et de `ShoppingCarryOver`) : avant validation,
 * repas mangés ou sautés retirés ; quantités pour tout le foyer ; restes déjà achetés la semaine d'avant déduits.
 */
/**
 * Astuces d'achat par planning (spec 027, FR-2718), réglage de l'appareil comme sur iOS (`PlanHacks`, UserDefaults) :
 * planning → produit d'origine → usage. Sans stockage (tests) : aucune.
 */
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

    /** Restes non périssables des articles cochés du planning précédent, hors ingrédients déjà déclarés à écouler. */
    suspend fun carriedStock(plan: PlanEntity): List<IngredientDTO> {
        val previous = previousPlan(plan) ?: return emptyList()
        return carriedStock(previous, plan.pantry)
    }

    /** Restes du planning qui précède un planning à venir commençant `startDay` (génération, spec 027 FR-2714). */
    suspend fun carriedStock(startDay: java.time.LocalDate, declared: List<IngredientDTO>): List<IngredientDTO> {
        val previous = allPlans()
            .filter { it.plan.startDay.isBefore(startDay) && !it.endDay.isBefore(startDay.minusDays(8)) }
            .maxWithOrNull(compareBy({ it.plan.startDayKey }, { it.plan.createdAtMillis })) ?: return emptyList()
        return carriedStock(previous, declared)
    }

    private suspend fun carriedStock(previous: PlanWithDays, declared: List<IngredientDTO>): List<IngredientDTO> {
        val accepted = PlanHackStore.accepted(previous.plan.id)
        val bought = dao.items(previous.plan.id).filter { it.isChecked && !it.packing(accepted).perishable }
        val names = declared.map { TextNormalizer.singular(it.name) }.toSet()
        return ShoppingListBuilder.leftovers(bought.map { it.line }, accepted = accepted).filter { TextNormalizer.singular(it.name) !in names }
    }

    /** Lignes de courses ; `allMeals` : tous les repas (coût de la semaine face au budget). */
    suspend fun lines(plan: PlanWithDays, allMeals: Boolean = false): List<ShoppingLine> {
        val owned = database.preferences().read()?.supplements ?: emptyList()
        val portions = Household.portions(database.members().all())
        val ingredients = plan.days.flatMap { it.meals }.filter { allMeals || it.status == MealStatus.PLANNED }.flatMap { it.ingredients }
            .map { if (portions == 1.0) it else it.copy(quantity = it.quantity * portions, costEur = it.costEur * portions) }
        return ShoppingListBuilder.build(ingredients, owned, plan.plan.pantry + carriedStock(plan.plan), accepted = PlanHackStore.accepted(plan.plan.id))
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

    /** Reconstruit la liste depuis le planning ; coches conservées par clé (clé actuelle comprise). */
    suspend fun rebuild(planId: String) = database.withTransaction {
        if (isValidated(planId)) return@withTransaction
        val entity = plans.plan(planId) ?: return@withTransaction
        val plan = plans.withDays(entity)
        val states = HashMap<String, MutableList<Boolean>>()
        for (item in dao.items(planId)) {
            states.getOrPut(item.key) { mutableListOf() } += item.isChecked
            ShoppingListBuilder.currentKey(item.name, item.unit, item.aisle)?.takeIf { it != item.key }?.let { states.getOrPut(it) { mutableListOf() } += item.isChecked }
        }
        val checked = states.filterValues { it.isNotEmpty() && it.all { c -> c } }.keys
        dao.clear(planId)
        dao.insert(lines(plan).map { ShoppingItemEntity(planId = planId, name = it.name, key = it.key, totalQuantity = it.totalQuantity, unitRaw = it.unit.raw, aisleRaw = it.aisle.raw, costEur = it.costEur, isChecked = it.key in checked) })
    }

    suspend fun rebuildActive() { for (plan in plans.activePlans()) rebuild(plan.id) }

    /** Liste faite avec d'autres repas, quantités ou prix : reconstruite. */
    suspend fun rebuildIfStale(plan: PlanWithDays) {
        if (isValidated(plan.plan.id)) return
        val lines = lines(plan)
        val items = dao.items(plan.plan.id)
        val stale = lines.map { it.key }.toSet() != items.map { it.key }.toSet() ||
            (plan.plan.isCurrent && lines.map { "${it.key}=${it.totalQuantity}=${it.costEur}" }.toSet() != items.map { "${it.key}=${it.totalQuantity}=${it.costEur}" }.toSet())
        if (stale) rebuild(plan.plan.id)
    }

    /** Courses du planning suivant recalculées après une coche (reste déjà acheté). */
    suspend fun rebuildFollowing(after: PlanEntity) {
        for (next in plans.activePlans().filter { it.startDay.isAfter(after.startDay) }) {
            if (previousPlan(next)?.plan?.id == after.id) rebuild(next.id)
        }
    }

    /** Ticket de tous les repas, mangés compris : coût de la semaine face au budget (spec 019). */
    suspend fun fullSummary(plan: PlanWithDays): ShoppingSummary =
        ShoppingListBuilder.summary(lines(plan, allMeals = true), accepted = PlanHackStore.accepted(plan.plan.id))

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
        fun level(region: PriceRegion, samples: List<ReceiptSample>, excluding: String? = null) = PriceLevel.calibrated(region, samples, excluding)
    }
}
