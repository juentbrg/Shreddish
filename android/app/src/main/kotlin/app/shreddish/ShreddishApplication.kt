package app.shreddish

import android.app.Application
import app.shreddish.data.ShreddishDatabase

class ShreddishApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        app.shreddish.ui.Format.context = this
    }

    val database by lazy { ShreddishDatabase.open(this) }
    /** Actions IA à l'échelle de l'application (survivent aux rotations). */
    val model by lazy { AppModel(this, database, BuildConfig.OPENAI_API_KEY, BuildConfig.BACKEND_URL) }
}
