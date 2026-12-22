package app.shreddish.notifications

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import app.shreddish.MainActivity
import app.shreddish.R
import app.shreddish.ShreddishApplication
import app.shreddish.core.HydrationPlan
import app.shreddish.core.HydrationReminderMode
import app.shreddish.core.HydrationSettings
import app.shreddish.core.MealStatus
import app.shreddish.core.MealType
import app.shreddish.core.PrepSessionDTO
import app.shreddish.core.clockMinutes
import app.shreddish.data.PlanStore
import app.shreddish.data.ShoppingStore
import app.shreddish.data.ShreddishDatabase
import app.shreddish.data.HydrationStore
import app.shreddish.data.dayOf
import app.shreddish.data.key
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId

/** Réglages des rappels (portage de `NotificationSettings`, spec 016), propres à l'appareil. */
@Serializable
data class NotificationSettings(
    val mealsEnabled: Boolean = true,
    val mealLeadMinutes: Int = 0,
    val weighInEnabled: Boolean = true,
    val weighInMinutes: Int = 8 * 60,
    val planNextEnabled: Boolean = true,
    val planNextMinutes: Int = 18 * 60,
    val prepEnabled: Boolean = true,
    val prepMinutes: Int = 10 * 60,
    val shoppingEnabled: Boolean = true,
    val shoppingMinutes: Int = 10 * 60,
    val recapEnabled: Boolean = true,
    val recapMinutes: Int = 20 * 60,
) {
    val active get() = listOf(mealsEnabled, weighInEnabled, planNextEnabled, prepEnabled, shoppingEnabled, recapEnabled).count { it }
    val anyEnabled get() = active > 0

    companion object { val LEAD_OPTIONS = listOf(0, 10, 15, 30, 45, 60) }
}

/** Nature d'un rappel : onglet ouvert au toucher. */
enum class ReminderKind { MEAL, WEIGH_IN, PLAN_NEXT, PREP, SHOPPING, RECAP, HYDRATION }

data class PlannedReminder(val id: String, val kind: ReminderKind, val at: LocalDateTime, val title: String, val body: String, val dayKey: Int? = null, val order: Int? = null)

/**
 * Planning du rappel « Bilan » : celui qui se termine le jour du rappel (`endKey`), même archivé depuis ; à défaut
 * (ancien rappel sans jour), le dernier terminé au plus tard aujourd'hui, sinon le plus récent.
 */
fun recapPlan(plans: List<app.shreddish.data.PlanWithDays>, endKey: Int, today: LocalDate): app.shreddish.data.PlanWithDays? {
    val latest = compareBy<app.shreddish.data.PlanWithDays>({ it.plan.startDayKey }, { it.plan.createdAtMillis })
    return plans.filter { it.endDay.key == endKey }.maxWithOrNull(latest)
        ?: plans.filter { !it.endDay.isAfter(today) }.maxWithOrNull(compareBy<app.shreddish.data.PlanWithDays> { it.endDay }.then(latest))
        ?: plans.maxWithOrNull(latest)
}

/** Données du planning utiles aux rappels. */
data class ReminderInput(val meals: List<MealSlot>, val plans: List<PlanSlot>, val weighedDays: Set<LocalDate>) {
    data class MealSlot(val day: LocalDate, val order: Int, val time: String?, val name: String, val type: MealType, val status: MealStatus)
    data class PlanSlot(val startDay: LocalDate, val endDay: LocalDate, val prepSessions: List<PrepSessionDTO>, val uncheckedItems: Int)
}

/** Rappels des 7 prochains jours (portage de `NotificationPlanner`). */
class NotificationPlanner(private val context: Context) {
    private fun text(id: Int, vararg args: Any) = context.getString(id, *args)

    private fun typeLabel(type: MealType) = text(
        when (type) { MealType.BREAKFAST -> R.string.petit_dejeuner; MealType.LUNCH -> R.string.dejeuner; MealType.SNACK -> R.string.collation_71fd; MealType.DINNER -> R.string.diner },
    )

    fun reminders(settings: NotificationSettings, input: ReminderInput, now: LocalDateTime): List<PlannedReminder> {
        val today = now.toLocalDate()
        fun upcoming(day: LocalDate, minutes: Int): LocalDateTime? {
            val at = day.atStartOfDay().plusMinutes(minutes.toLong())
            return at.takeIf { it.isAfter(now) && day.isBefore(today.plusDays(HORIZON_DAYS.toLong())) }
        }
        val list = mutableListOf<PlannedReminder>()
        if (settings.mealsEnabled) for (meal in input.meals) {
            val minutes = clockMinutes(meal.time) ?: continue
            if (meal.status != MealStatus.PLANNED) continue
            val at = upcoming(meal.day, minutes - settings.mealLeadMinutes) ?: continue
            val lead = if (settings.mealLeadMinutes > 0) " " + text(R.string.dans_min, settings.mealLeadMinutes).trim() else ""
            list += PlannedReminder("meal-${meal.day.key}-${meal.order}", ReminderKind.MEAL, at, "${typeLabel(meal.type)}$lead · ${meal.time ?: ""}", meal.name, meal.day.key, meal.order)
        }
        if (settings.weighInEnabled) for (offset in 0 until HORIZON_DAYS) {
            val day = today.plusDays(offset.toLong())
            if (day in input.weighedDays) continue
            val at = upcoming(day, settings.weighInMinutes) ?: continue
            list += PlannedReminder("weighin-${day.key}", ReminderKind.WEIGH_IN, at, text(R.string.pesee_du_matin), text(R.string.au_reveil_a_jeun_pour_suivre_ton))
        }
        if (settings.planNextEnabled) input.plans.maxOfOrNull { it.endDay }?.let { end ->
            val id = "plannext-${end.key}"
            val before = upcoming(end.minusDays(1), settings.planNextMinutes)
            if (before != null) list += PlannedReminder(id, ReminderKind.PLAN_NEXT, before, text(R.string.ton_planning_se_termine_demain), text(R.string.planifie_la_suite_pour_garder_le_rythme))
            else upcoming(end, settings.planNextMinutes)?.let { list += PlannedReminder(id, ReminderKind.PLAN_NEXT, it, text(R.string.dernier_jour_de_ton_planning), text(R.string.planifie_la_suite_pour_demain)) }
        }
        if (settings.prepEnabled) for (plan in input.plans) for (session in plan.prepSessions) {
            val day = plan.startDay.plusDays(session.dayOffset.toLong())
            val at = upcoming(day, settings.prepMinutes) ?: continue
            list += PlannedReminder("prep-${day.key}-${session.index}", ReminderKind.PREP, at, text(R.string.batch_cooking_aujourd_hui), "${session.title} · ${session.durationMinutes} min", plan.startDay.key)
        }
        if (settings.shoppingEnabled) for (plan in input.plans) {
            if (plan.uncheckedItems <= 0) continue
            val at = upcoming(plan.startDay, settings.shoppingMinutes) ?: continue
            val body = if (plan.uncheckedItems > 1) text(R.string.articles_a_acheter_sur_ta_liste, plan.uncheckedItems) else text(R.string.article_a_acheter_sur_ta_liste, plan.uncheckedItems)
            list += PlannedReminder("shopping-${plan.startDay.key}", ReminderKind.SHOPPING, at, text(R.string.courses_de_la_semaine), body)
        }
        if (settings.recapEnabled) for (plan in input.plans) {
            val at = upcoming(plan.endDay, settings.recapMinutes) ?: continue
            // Jour de fin joint : le toucher ouvre le bilan de ce planning (`recapPlan`).
            list += PlannedReminder("recap-${plan.endDay.key}", ReminderKind.RECAP, at, text(R.string.bilan_de_ta_semaine), text(R.string.repas_suivis_poids_budget_vois_comment_s), plan.endDay.key)
        }
        return list.sortedBy { it.at }.take(MAX_REMINDERS)
    }

    /** Données de l'hydratation utiles aux rappels (`HydrationInput` iOS, spec 034). */
    data class Hydration(val settings: HydrationSettings, val goalTodayMl: Int, val goalLaterMl: Int, val drunkTodayMl: Int, val snoozedUntil: LocalDateTime?)

    /** Rappels du planning, puis rappels pour boire dans la place restante (FR-3407 : les repas d'abord). */
    fun reminders(settings: NotificationSettings, input: ReminderInput, hydration: Hydration?, now: LocalDateTime): List<PlannedReminder> {
        val planned = reminders(settings, input, now)
        if (hydration == null || !hydration.settings.enabled) return planned
        val room = MAX_REMINDERS - planned.size
        if (room <= 0) return planned
        return planned + hydration(hydration, planned.filter { it.kind == ReminderKind.MEAL }, now).take(room)
    }

    /** Aujourd'hui et demain seulement, recalculés à chaque passage dans l'app. */
    fun hydration(input: Hydration, meals: List<PlannedReminder>, now: LocalDateTime): List<PlannedReminder> {
        val glass = input.settings.glassMl
        return hydrationTimes(input, meals.map { it.at }, now).map { at ->
            val day = at.toLocalDate()
            val isToday = day == now.toLocalDate()
            val goal = if (isToday) input.goalTodayMl else input.goalLaterMl
            val body = if (isToday && input.settings.mode == HydrationReminderMode.SMART) text(R.string.un_verre_de_ml_pour_rester_sur, glass, input.drunkTodayMl, goal)
            else text(R.string.un_verre_de_ml_pour_suivre_ton, glass)
            PlannedReminder("hydration-${day.key}-${at.hour * 60 + at.minute}", ReminderKind.HYDRATION, at, text(R.string.c_est_le_moment_de_boire), body, day.key)
        }
    }

    companion object {
        const val HORIZON_DAYS = 7
        const val MAX_REMINDERS = 60
        const val HYDRATION_HORIZON_DAYS = 2

        /** Heures des rappels pour boire (`HydrationPlan` du core), à l'écart des rappels de repas du même jour. */
        fun hydrationTimes(input: Hydration, meals: List<LocalDateTime>, now: LocalDateTime): List<LocalDateTime> {
            val today = now.toLocalDate()
            return (0 until HYDRATION_HORIZON_DAYS).flatMap { offset ->
                val day = today.plusDays(offset.toLong())
                val isToday = offset == 0
                val goal = if (isToday) input.goalTodayMl else input.goalLaterMl
                val drunk = if (isToday) input.drunkTodayMl else 0
                val snooze = input.snoozedUntil?.takeIf { isToday && it.toLocalDate() == day }?.let { it.hour * 60 + it.minute }
                val mealMinutes = meals.filter { it.toLocalDate() == day }.map { it.hour * 60 + it.minute }
                HydrationPlan.reminderMinutes(input.settings, goal, drunk, if (isToday) now.hour * 60 + now.minute else null, mealMinutes, snooze)
                    .map { day.atStartOfDay().plusMinutes(it.toLong()) }.filter { it.isAfter(now) }
            }
        }
    }
}

/** Programmation des rappels locaux (portage de `NotificationService`) : alarmes, puis notification à l'heure. */
class Reminders(private val context: Context, private val database: ShreddishDatabase) {
    private val store = context.getSharedPreferences("device", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    var settings: NotificationSettings
        get() = store.getString(SETTINGS, null)?.let { runCatching { json.decodeFromString(NotificationSettings.serializer(), it) }.getOrNull() } ?: NotificationSettings()
        set(value) { store.edit().putString(SETTINGS, json.encodeToString(NotificationSettings.serializer(), value)).apply() }

    fun clear() = store.edit().remove(SETTINGS).apply()

    val areAllowed get() = NotificationManagerCompat.from(context).areNotificationsEnabled()

    /**
     * Recalcule et reprogramme tous les rappels (plannings, coches, pesées à jour). Un à la fois : deux passages mêlés
     * (« + 1 verre » touché vite) laissaient une alarme absente de la liste, donc jamais annulée.
     */
    suspend fun reschedule() = rescheduling.withLock { rescheduleNow() }

    private suspend fun rescheduleNow() {
        val alarms = context.getSystemService(AlarmManager::class.java)
        for (id in store.getStringSet(SCHEDULED, emptySet())!!) alarms.cancel(pending(id, null))
        // Sans profil (accueil, après « Tout supprimer ») : tout annulé, aucun rappel, pesée comprise.
        if (database.profiles().read() == null) { store.edit().remove(SCHEDULED).apply(); return }
        val plans = PlanStore(database).active()
        val shopping = database.shopping()
        val input = ReminderInput(
            meals = plans.flatMap { p -> p.days.flatMap { d -> d.meals.map { m -> ReminderInput.MealSlot(d.day.day, m.order, m.time, m.name, m.type, m.status) } } },
            plans = plans.map { p -> ReminderInput.PlanSlot(p.plan.startDay, p.endDay, p.plan.prepSessions, shopping.items(p.plan.id).count { !it.isChecked && it.totalQuantity > 0 }) },
            weighedDays = database.profiles().allWeights().map { dayOf(it.dayKey) }.toSet(),
        )
        val now = LocalDateTime.now()
        val reminders = NotificationPlanner(context).reminders(settings, input, hydrationInput(now), now)
        // Heure exacte quand le système le permet (Android 12+ : « Alarmes et rappels ») ; sinon alarme que le système
        // peut décaler jusqu'à une heure (fenêtre d'une alarme ordinaire ; `setWindow` la réduirait mais attendrait la fin
        // de la veille profonde).
        val exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()
        for (reminder in reminders) {
            val millis = reminder.at.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
            val intent = pending(reminder.id, reminder)
            if (!exact || runCatching { alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, millis, intent) }.isFailure) {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, millis, intent)
            }
        }
        store.edit().putStringSet(SCHEDULED, reminders.map { it.id }.toSet()).apply()
    }

    /** Hydratation (spec 034) : objectif, bu aujourd'hui (app et Health Connect lu en dernier), « Plus tard ». */
    private suspend fun hydrationInput(now: LocalDateTime): NotificationPlanner.Hydration? {
        val store = HydrationStore(context)
        val settings = store.settings
        if (!settings.enabled) return null
        val today = now.toLocalDate().key
        val drunk = HydrationStore.totals(database.water().between(today, today), if (settings.healthConnect) store.otherWater else emptyMap())[today] ?: 0
        val goal = HydrationStore.goalMl(database, settings)
        val snooze = store.snoozedUntilMillis.takeIf { it > 0 }?.let { LocalDateTime.ofInstant(java.time.Instant.ofEpochMilli(it), ZoneId.systemDefault()) }
        return NotificationPlanner.Hydration(settings, goal, goal, drunk, snooze?.takeIf { it.isAfter(now) })
    }

    private fun pending(id: String, reminder: PlannedReminder?): PendingIntent {
        val intent = Intent(context, ReminderReceiver::class.java).setAction("reminder:$id")
        if (reminder != null) {
            intent.putExtra("id", id).putExtra("title", reminder.title).putExtra("body", reminder.body).putExtra("kind", reminder.kind.name)
                .putExtra("dayKey", reminder.dayKey ?: -1).putExtra("order", reminder.order ?: -1)
        }
        return PendingIntent.getBroadcast(context, id.hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    companion object {
        /** Partagé : une instance de `Reminders` par récepteur, plus celle de l'app. */
        private val rescheduling = Mutex()
        private const val SETTINGS = "notificationSettings"
        private const val SCHEDULED = "scheduledReminders"
        /** Ancien canal unique, remplacé par un canal par type de rappel. */
        private const val OLD_CHANNEL = "reminders"

        /** Un canal par type de rappel : chacun se coupe ou se règle à part dans les réglages Android. */
        fun channel(kind: ReminderKind) = "reminders-${kind.name.lowercase()}"

        private fun channelName(kind: ReminderKind) = when (kind) {
            ReminderKind.MEAL -> R.string.repas_12ab
            ReminderKind.WEIGH_IN -> R.string.pesee
            ReminderKind.PLAN_NEXT -> R.string.suite_du_planning
            ReminderKind.PREP -> R.string.batch_cooking_31e9
            ReminderKind.SHOPPING -> R.string.courses
            ReminderKind.RECAP -> R.string.bilan
            ReminderKind.HYDRATION -> R.string.hydratation
        }

        fun ensureChannel(context: Context) {
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.deleteNotificationChannel(OLD_CHANNEL)
            manager.createNotificationChannels(ReminderKind.entries.map {
                NotificationChannel(channel(it), context.getString(channelName(it)), NotificationManager.IMPORTANCE_DEFAULT)
            })
        }

        /** Repas visé par un rappel (jour, rang), dans les plannings actifs. */
        fun meal(plans: List<app.shreddish.data.PlanWithDays>, dayKey: Int, order: Int) =
            plans.flatMap { it.days }.firstOrNull { it.day.dayKey == dayKey }?.meals?.firstOrNull { it.order == order }
    }
}

/** Rappel à l'heure : notification qui ouvre l'écran concerné. */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        Reminders.ensureChannel(context)
        val open = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra("reminderKind", intent.getStringExtra("kind")).putExtra("dayKey", intent.getIntExtra("dayKey", -1)).putExtra("order", intent.getIntExtra("order", -1))
        val id = intent.getStringExtra("id") ?: return
        val tap = PendingIntent.getActivity(context, id.hashCode(), open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val kind = intent.getStringExtra("kind")?.let { k -> ReminderKind.entries.firstOrNull { it.name == k } } ?: ReminderKind.MEAL
        val builder = NotificationCompat.Builder(context, Reminders.channel(kind))
            .setSmallIcon(R.drawable.ic_notification).setContentTitle(intent.getStringExtra("title")).setContentText(intent.getStringExtra("body"))
            .setAutoCancel(true).setContentIntent(tap)
        val dayKey = intent.getIntExtra("dayKey", -1)
        val order = intent.getIntExtra("order", -1)
        // Rappel de repas : « Mangé » et « Sauté » sans ouvrir l'app (FR-1611, comme iOS).
        if (kind == ReminderKind.MEAL && dayKey >= 0 && order >= 0) {
            for ((status, label) in listOf(MealStatus.EATEN to R.string.mange_8e1d, MealStatus.SKIPPED to R.string.saute)) {
                builder.addAction(0, context.getString(label), MealActionReceiver.intent(context, id, dayKey, order, status))
            }
        }
        // Rappel pour boire : « J'ai bu » et « Plus tard » sans ouvrir l'app (FR-3407).
        if (kind == ReminderKind.HYDRATION) {
            for ((action, label) in listOf(HydrationActionReceiver.DRANK to R.string.j_ai_bu, HydrationActionReceiver.LATER to R.string.plus_tard)) {
                builder.addAction(0, context.getString(label), HydrationActionReceiver.intent(context, id, action))
            }
        }
        // Android 13+ : notifications refusées, rien à afficher.
        val allowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        if (allowed) runCatching { NotificationManagerCompat.from(context).notify(id.hashCode(), builder.build()) }
        if (kind == ReminderKind.HYDRATION) rescheduleAfterHydration(context, this)
    }
}

/** Rappel pour boire affiché : rappels reprogrammés, l'horizon de deux jours avance même sans ouvrir l'app. */
private fun rescheduleAfterHydration(context: Context, receiver: BroadcastReceiver) {
    val app = context.applicationContext as ShreddishApplication
    val pending = receiver.goAsync()
    CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
        runCatching { app.openDatabase()?.let { Reminders(context, it).reschedule() } }
        pending.finish()
    }
}

/** « Mangé » ou « Sauté » touché sur un rappel de repas : statut du repas, notification retirée, rappels reprogrammés. */
class MealActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getStringExtra("status")?.let { s -> MealStatus.entries.firstOrNull { it.name == s } } ?: return
        val id = intent.getStringExtra("id") ?: return
        val dayKey = intent.getIntExtra("dayKey", -1)
        val order = intent.getIntExtra("order", -1)
        val app = context.applicationContext as ShreddishApplication
        val pending = goAsync()
        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            runCatching {
                val store = PlanStore(app.database)
                Reminders.meal(store.active(), dayKey, order)?.let { meal ->
                    store.setStatus(meal.id, status, null)
                    // Repas sauté : courses du planning suivant recalculées (stock entrant, FR-2725).
                    store.planOfMeal(meal.id)?.let { plan -> ShoppingStore(app.database).rebuildFollowing(plan) }
                }
                NotificationManagerCompat.from(context).cancel(id.hashCode())
                Reminders(context, app.database).reschedule()
            }
            pending.finish()
        }
    }

    companion object {
        fun intent(context: Context, id: String, dayKey: Int, order: Int, status: MealStatus): PendingIntent {
            val intent = Intent(context, MealActionReceiver::class.java).setAction("meal:$id:${status.name}")
                .putExtra("id", id).putExtra("dayKey", dayKey).putExtra("order", order).putExtra("status", status.name)
            return PendingIntent.getBroadcast(context, "$id:${status.name}".hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }
}

/** « J'ai bu » (un verre ajouté, écrit dans Health Connect s'il est actif) ou « Plus tard » (30 min) touché sur un rappel. */
class HydrationActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra("id") ?: return
        val action = intent.getStringExtra("action") ?: return
        val app = context.applicationContext as ShreddishApplication
        val pending = goAsync()
        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            runCatching {
                val database = app.openDatabase() ?: return@runCatching
                val store = HydrationStore(context)
                if (action == DRANK) HydrationStore.addWater(context, database, null) else store.snooze()
                NotificationManagerCompat.from(context).cancel(id.hashCode())
                Reminders(context, database).reschedule()
            }
            pending.finish()
        }
    }

    companion object {
        const val DRANK = "drank"
        const val LATER = "later"

        fun intent(context: Context, id: String, action: String): PendingIntent {
            val intent = Intent(context, HydrationActionReceiver::class.java).setAction("water:$id:$action").putExtra("id", id).putExtra("action", action)
            return PendingIntent.getBroadcast(context, "$id:$action".hashCode(), intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
    }
}

/** Redémarrage, fuseau ou heure changés (app fermée) : rappels reprogrammés sur l'heure locale. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action !in ACTIONS) return
        val app = context.applicationContext as ShreddishApplication
        val pending = goAsync()
        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            runCatching { Reminders(context, app.database).reschedule() }
            pending.finish()
        }
    }

    private companion object {
        val ACTIONS = setOf(
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_TIME_CHANGED,
            "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED",
        )
    }
}
