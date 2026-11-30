package app.shreddish.data

import androidx.room.Dao
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import kotlinx.coroutines.flow.Flow
import java.util.UUID

/** Mensurations d'un jour (`BodyMeasurement` iOS, spec 017 FR-1708), en cm. */
@Entity(tableName = "body_measurement")
data class MeasurementEntity(
    @PrimaryKey val id: String = UUID.randomUUID().toString(),
    val dayKey: Int,
    val waistCm: Double? = null,
    val hipsCm: Double? = null,
    val chestCm: Double? = null,
    val armCm: Double? = null,
    val thighCm: Double? = null,
    val recordedAtMillis: Long = System.currentTimeMillis(),
) {
    val day get() = dayOf(dayKey)
    val isEmpty get() = listOf(waistCm, hipsCm, chestCm, armCm, thighCm).all { it == null }
}

/** Photo de progrès privée (`ProgressPhoto` iOS) : fichier JPEG dans le stockage interne de l'app. */
@Entity(tableName = "progress_photo")
data class PhotoEntity(
    @PrimaryKey val id: String = UUID.randomUUID().toString(),
    val dayKey: Int,
    val pose: String = "front",
    /** Nom du fichier dans `filesDir/photos`. */
    val fileName: String,
    val createdAtMillis: Long = System.currentTimeMillis(),
) {
    val day get() = dayOf(dayKey)
}

@Dao
interface ProgressDao {
    @Query("SELECT * FROM body_measurement ORDER BY dayKey DESC, recordedAtMillis DESC") fun observeMeasurements(): Flow<List<MeasurementEntity>>
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun save(measurement: MeasurementEntity)
    @Query("SELECT * FROM body_measurement") suspend fun measurements(): List<MeasurementEntity>
    @Query("DELETE FROM body_measurement WHERE id = :id") suspend fun deleteMeasurement(id: String)

    @Query("SELECT * FROM progress_photo ORDER BY dayKey, createdAtMillis") fun observePhotos(): Flow<List<PhotoEntity>>
    @Query("SELECT * FROM progress_photo") suspend fun photos(): List<PhotoEntity>
    @Insert(onConflict = OnConflictStrategy.REPLACE) suspend fun save(photo: PhotoEntity)
    @Query("DELETE FROM progress_photo WHERE id = :id") suspend fun deletePhoto(id: String)
}
