package app.shreddish.notifications

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import app.shreddish.MainActivity
import app.shreddish.R
import app.shreddish.ShreddishApplication
import app.shreddish.core.MealStatus
import app.shreddish.core.MealType
import app.shreddish.core.PrepSessionDTO
import app.shreddish.core.clockMinutes
import app.shreddish.data.PlanStore
import app.shreddish.data.ShreddishDatabase
import app.shreddish.data.dayOf
import app.shreddish.data.key
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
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
enum class ReminderKind { MEAL, WEIGH_IN, PLAN_NEXT, PREP, SHOPPING, RECAP }

data class PlannedReminder(val id: String, val kind: ReminderKind, val at: LocalDateTime, val title: String, val body: String, val dayKey: Int? = null, val order: Int? = null)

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
            list += PlannedReminder("recap-${plan.endDay.key}", ReminderKind.RECAP, at, text(R.string.bilan_de_ta_semaine), text(R.string.repas_suivis_poids_budget_vois_comment_s))
        }
        return list.sortedBy { it.at }.take(MAX_REMINDERS)
    }

    companion object {
        const val HORIZON_DAYS = 7
        const val MAX_REMINDERS = 60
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

    /** Recalcule et reprogramme tous les rappels (plannings, coches, pesées à jour). */
    suspend fun reschedule() {
        val alarms = context.getSystemService(AlarmManager::class.java)
        for (id in store.getStringSet(SCHEDULED, emptySet())!!) alarms.cancel(pending(id, null))
        val plans = PlanStore(database).active()
        val shopping = database.shopping()
        val input = ReminderInput(
            meals = plans.flatMap { p -> p.days.flatMap { d -> d.meals.map { m -> ReminderInput.MealSlot(d.day.day, m.order, m.time, m.name, m.type, m.status) } } },
            plans = plans.map { p -> ReminderInput.PlanSlot(p.plan.startDay, p.endDay, p.plan.prepSessions, shopping.items(p.plan.id).count { !it.isChecked && it.totalQuantity > 0 }) },
            weighedDays = database.profiles().allWeights().map { dayOf(it.dayKey) }.toSet(),
        )
        val reminders = NotificationPlanner(context).reminders(settings, input, LocalDateTime.now())
        for (reminder in reminders) {
            val millis = reminder.at.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, millis, pending(reminder.id, reminder))
        }
        store.edit().putStringSet(SCHEDULED, reminders.map { it.id }.toSet()).apply()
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
        private const val SETTINGS = "notificationSettings"
        private const val SCHEDULED = "scheduledReminders"
        const val CHANNEL = "reminders"

        fun ensureChannel(context: Context) {
            context.getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, context.getString(R.string.android_reminders_channel), NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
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
        val notification = NotificationCompat.Builder(context, Reminders.CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher).setContentTitle(intent.getStringExtra("title")).setContentText(intent.getStringExtra("body"))
            .setAutoCancel(true).setContentIntent(tap).build()
        runCatching { NotificationManagerCompat.from(context).notify(id.hashCode(), notification) }
    }
}

/** Redémarrage : rappels reprogrammés. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext as ShreddishApplication
        val pending = goAsync()
        CoroutineScope(SupervisorJob() + Dispatchers.IO).launch {
            runCatching { Reminders(context, app.database).reschedule() }
            pending.finish()
        }
    }
}
