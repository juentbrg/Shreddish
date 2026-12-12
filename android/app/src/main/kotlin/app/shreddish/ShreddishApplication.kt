package app.shreddish

import android.app.Application
import app.shreddish.data.ShreddishDatabase

class ShreddishApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        app.shreddish.ui.Format.context = this
    }

    @Volatile private var opened: ShreddishDatabase? = null

    /**
     * Base ouverte et vérifiée (migrations passées, fichier lisible) ; `null` si elle ne s'ouvre pas : écran de reprise
     * au lieu d'un plantage en boucle (StoreErrorView iOS, spec 032 S-13). Corruption signalée la fois d'avant :
     * vérification complète (`quick_check`).
     */
    @Synchronized
    fun openDatabase(): ShreddishDatabase? {
        opened?.let { return it }
        val db = ShreddishDatabase.open(this)
        return try {
            val sqlite = db.openHelper.writableDatabase
            if (ShreddishDatabase.corruptionSuspected(this)) {
                val result = sqlite.query("PRAGMA quick_check").use { if (it.moveToFirst()) it.getString(0) else null }
                check(result == "ok") { "quick_check : $result" }
                ShreddishDatabase.clearCorruptionFlag(this)
            }
            db.also { opened = it }
        } catch (e: Exception) {
            android.util.Log.e("Shreddish", "Base illisible", e)
            runCatching { db.close() }
            null
        }
    }

    /** Efface les fichiers de la base (réinitialisation confirmée depuis l'écran de reprise). */
    @Synchronized
    fun deleteDatabase(): Boolean {
        opened?.close()
        opened = null
        ShreddishDatabase.clearCorruptionFlag(this)
        return deleteDatabase(ShreddishDatabase.NAME) || ShreddishDatabase.files(this).none { it.exists() }
    }

    /** Base de l'app ; à n'utiliser qu'après `openDatabase()` réussi (récepteurs : erreur interceptée). */
    val database: ShreddishDatabase get() = opened ?: openDatabase() ?: error("Base illisible")
    /** Actions IA à l'échelle de l'application (survivent aux rotations). */
    val model by lazy { AppModel(this, database, BuildConfig.OPENAI_API_KEY, BuildConfig.BACKEND_URL) }
}
