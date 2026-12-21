package app.shreddish.core

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Hydratation (spec 034) : mêmes cas que `HydrationTests` (iOS), `shared/fixtures/hydration_cases.json`. */
class HydrationCasesTest {
    private val file = Shared.json("fixtures/hydration_cases.json")

    private fun JsonObject.i(k: String) = this[k]?.takeIf { it !is JsonNull }?.jsonPrimitive?.intOrNull
    private fun JsonObject.s(k: String) = this[k]?.takeIf { it !is JsonNull }?.jsonPrimitive?.content
    private fun minutes(text: String?) = text?.split(":")?.let { it[0].toInt() * 60 + it[1].toInt() }
    private fun minutes(e: JsonElement) = minutes(e.jsonPrimitive.content)!!
    private fun clock(m: Int) = "%02d:%02d".format(m / 60, m % 60)

    @Test
    fun goals() {
        for (item in file["goal"]!!.jsonArray.map { it.jsonObject }) {
            val goal = HydrationGoal.dailyMl(
                item["weight_kg"]?.takeIf { it !is JsonNull }?.jsonPrimitive?.doubleOrNull, item.i("training_minutes") ?: 0,
                item.i("extra_active_kcal") ?: 0, item.i("manual_ml"),
            )
            assertEquals(item.i("expected"), goal, item.s("label"))
        }
    }

    @Test
    fun checkpoints() {
        for (item in file["checkpoints"]!!.jsonArray.map { it.jsonObject }) {
            val window = HydrationWindow(minutes(item.s("start"))!!, minutes(item.s("end"))!!)
            val expected = item["expected"]!!.jsonArray.map { p -> "${p.jsonArray[0].jsonPrimitive.content}=${p.jsonArray[1].jsonPrimitive.int}" }
            assertEquals(expected, HydrationPlan.checkpoints(item.i("goal_ml")!!, window).map { "${clock(it.first)}=${it.second}" }, item.s("label"))
        }
        for (item in file["expected_at"]!!.jsonArray.map { it.jsonObject }) {
            val window = HydrationWindow(minutes(item.s("start"))!!, minutes(item.s("end"))!!)
            assertEquals(item.i("expected"), HydrationPlan.expectedMl(minutes(item.s("at"))!!, item.i("goal_ml")!!, window), item.s("label"))
        }
    }

    @Test
    fun reminders() {
        for (item in file["reminders"]!!.jsonArray.map { it.jsonObject }) {
            val raw = item["settings"]!!.jsonObject
            val settings = HydrationSettings(
                enabled = true, mode = HydrationReminderMode.valueOf(raw.s("mode")!!.uppercase()),
                wakeStartMinutes = minutes(raw.s("start"))!!, wakeEndMinutes = minutes(raw.s("end"))!!, glassMl = raw.i("glass_ml")!!,
                intervalMinutes = raw.i("interval_minutes") ?: 120,
            )
            val times = HydrationPlan.reminderMinutes(
                settings, item.i("goal_ml")!!, item.i("drunk_ml")!!, minutes(item.s("now")),
                item["meals"]?.jsonArray?.map(::minutes) ?: emptyList(), minutes(item.s("snoozed_until")),
            )
            assertEquals(item["expected"]!!.jsonArray.map { it.jsonPrimitive.content }, times.map(::clock), item.s("label"))
        }
    }

    @Test
    fun defaultsAndWindow() {
        assertFalse(HydrationSettings().enabled)
        assertFalse(HydrationSettings().healthConnect)
        val window = HydrationSettings(wakeStartMinutes = 21 * 60, wakeEndMinutes = 20 * 60).window
        assertTrue(window.endMinutes - window.startMinutes >= 120)
    }
}
