package app.shreddish.health

import android.content.Context
import android.content.Intent
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.HydrationRecord
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.health.connect.client.units.Volume
import app.shreddish.data.WaterEntryEntity
import app.shreddish.data.key
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * Health Connect pour l'eau bue seulement (spec 034, FR-3408), désactivé par défaut : eau des autres apps et gourdes
 * connectées lue, saisies de l'app écrites avec un identifiant client, les siennes exclues à la lecture.
 */
class HealthConnectWater(private val context: Context) {
    enum class Availability { AVAILABLE, UPDATE_REQUIRED, UNAVAILABLE }

    val availability: Availability
        get() = when (runCatching { HealthConnectClient.getSdkStatus(context) }.getOrDefault(HealthConnectClient.SDK_UNAVAILABLE)) {
            HealthConnectClient.SDK_AVAILABLE -> Availability.AVAILABLE
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> Availability.UPDATE_REQUIRED
            else -> Availability.UNAVAILABLE
        }

    private val client: HealthConnectClient?
        get() = if (availability == Availability.AVAILABLE) runCatching { HealthConnectClient.getOrCreate(context) }.getOrNull() else null

    suspend fun hasPermissions(): Boolean =
        runCatching { client?.permissionController?.getGrantedPermissions()?.containsAll(PERMISSIONS) }.getOrNull() == true

    /** Écran de Health Connect (la page des autorisations d'une app est réservée au système). */
    fun openSettings(from: Context) {
        runCatching { from.startActivity(Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }

    /** Eau des 7 derniers jours par jour (AAAAMMJJ → ml), source de l'app exclue. null : lecture impossible. */
    suspend fun otherWater(today: LocalDate = LocalDate.now(), zone: ZoneId = ZoneId.systemDefault()): Map<Int, Int>? {
        val client = client ?: return null
        if (!hasPermissions()) return null
        val start = today.minusDays(6).atStartOfDay(zone).toInstant()
        val end = today.plusDays(1).atStartOfDay(zone).toInstant()
        return runCatching {
            val records = mutableListOf<HydrationRecord>()
            var token: String? = null
            do {
                val response = client.readRecords(ReadRecordsRequest(HydrationRecord::class, TimeRangeFilter.between(start, end), pageToken = token))
                records += response.records
                token = response.pageToken
            } while (token != null)
            daily(records.filterNot { isOwn(it.metadata.dataOrigin.packageName, it.metadata.clientRecordId) }.map { it.startTime to it.volume.inMilliliters }, zone)
        }.getOrNull()
    }

    /** Saisies écrites dans Health Connect ; même identifiant client : remplacées, jamais doublées. */
    suspend fun write(entries: List<WaterEntryEntity>, zone: ZoneId = ZoneId.systemDefault()) {
        val client = client ?: return
        if (entries.isEmpty() || !hasPermissions()) return
        val records = entries.map { entry ->
            val start = Instant.ofEpochMilli(entry.drankAtMillis)
            val offset = zone.rules.getOffset(start)
            HydrationRecord(
                startTime = start, startZoneOffset = offset, endTime = start.plusSeconds(60), endZoneOffset = offset,
                volume = Volume.milliliters(entry.ml.toDouble()),
                metadata = Metadata.manualEntry(clientRecordId = entry.clientRecordId, clientRecordVersion = 1),
            )
        }
        runCatching { client.insertRecords(records) }
    }

    /** Saisie annulée : retirée de Health Connect aussi. */
    suspend fun delete(clientRecordId: String) {
        val client = client ?: return
        if (!hasPermissions()) return
        runCatching { client.deleteRecords(HydrationRecord::class, emptyList(), listOf(clientRecordId)) }
    }

    /** « Supprimer toutes mes données » : toute l'eau écrite par l'app (Health Connect ne touche pas à celle des autres). */
    suspend fun deleteOwn() {
        val client = client ?: return
        runCatching {
            if (HealthPermission.getWritePermission(HydrationRecord::class) !in client.permissionController.getGrantedPermissions()) return
            client.deleteRecords(HydrationRecord::class, TimeRangeFilter.before(Instant.now().plusSeconds(86_400)))
        }
    }

    private fun isOwn(packageName: String, clientRecordId: String?) =
        packageName == context.packageName || clientRecordId?.startsWith(WaterEntryEntity.SYNC_PREFIX) == true

    companion object {
        const val PROVIDER = "com.google.android.apps.healthdata"
        val PERMISSIONS = setOf(HealthPermission.getReadPermission(HydrationRecord::class), HealthPermission.getWritePermission(HydrationRecord::class))

        /** Volumes par jour local, arrondis au ml. */
        fun daily(samples: List<Pair<Instant, Double>>, zone: ZoneId): Map<Int, Int> =
            samples.groupBy { it.first.atZone(zone).toLocalDate().key }.mapValues { (_, list) -> Math.round(list.sumOf { it.second }).toInt() }
    }
}
