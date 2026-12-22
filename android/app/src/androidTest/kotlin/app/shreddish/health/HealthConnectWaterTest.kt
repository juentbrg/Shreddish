package app.shreddish.health

import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.HydrationRecord
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.shreddish.data.HydrationStore
import app.shreddish.data.WaterEntryEntity
import app.shreddish.data.key
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.time.LocalDate
import java.time.ZoneId

/**
 * Health Connect réel (FR-3408), sur un émulateur où les autorisations d'eau sont données (`pm grant`) : l'eau d'une
 * autre app compte une fois, une saisie de l'app écrite deux fois n'existe qu'une fois et n'est jamais relue comme « autre ».
 * Sans Health Connect ni autorisation : ignoré.
 */
@RunWith(AndroidJUnit4::class)
class HealthConnectWaterTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private val water = HealthConnectWater(context)

    @Test
    fun otherAppsCountOnceAndOwnEntriesAreNeverDoubled() = runBlocking {
        assumeTrue(water.availability == HealthConnectWater.Availability.AVAILABLE && water.hasPermissions())
        val client = HealthConnectClient.getOrCreate(context)
        val zone = ZoneId.systemDefault()
        val today = LocalDate.now()
        val range = TimeRangeFilter.between(today.minusDays(6).atStartOfDay(zone).toInstant(), today.plusDays(1).atStartOfDay(zone).toInstant())
        // Ne supprime que les enregistrements de l'app (Health Connect refuse ceux des autres).
        client.deleteRecords(HydrationRecord::class, range)
        suspend fun all() = client.readRecords(ReadRecordsRequest(HydrationRecord::class, range)).records
        val othersToday = all().filter { it.metadata.dataOrigin.packageName != context.packageName && it.startTime.atZone(zone).toLocalDate() == today }
            .sumOf { it.volume.inMilliliters }.let { Math.round(it).toInt() }

        val entry = WaterEntryEntity(dayKey = today.key, drankAtMillis = System.currentTimeMillis() - 60_000, ml = 250)
        water.write(listOf(entry))
        water.write(listOf(entry))
        val own = all().filter { it.metadata.dataOrigin.packageName == context.packageName }
        assertEquals(1, own.size)
        assertEquals(entry.clientRecordId, own.single().metadata.clientRecordId)

        val other = water.otherWater(today) ?: emptyMap()
        assertEquals(othersToday, other[today.key] ?: 0)
        // Journée : saisie de l'app + eau des autres apps, comptée une fois.
        assertEquals(250 + othersToday, HydrationStore.totals(listOf(entry), other)[today.key])
        InstrumentationRegistry.getArguments().getString("otherMl")?.toInt()?.let { assertEquals(it, othersToday) }

        water.delete(entry.clientRecordId)
        assertEquals(0, all().count { it.metadata.dataOrigin.packageName == context.packageName })

        // « Supprimer toutes mes données » : toute l'eau de l'app, celle des autres intacte.
        water.write(listOf(entry, WaterEntryEntity(dayKey = today.key, drankAtMillis = System.currentTimeMillis() - 120_000, ml = 330)))
        assertEquals(2, all().count { it.metadata.dataOrigin.packageName == context.packageName })
        water.deleteOwn()
        assertEquals(0, all().count { it.metadata.dataOrigin.packageName == context.packageName })
        assertEquals(othersToday, water.otherWater(today)?.get(today.key) ?: 0)
    }
}
