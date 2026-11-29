package app.shreddish

import android.app.Application
import app.shreddish.data.ShreddishDatabase

class ShreddishApplication : Application() {
    val database by lazy { ShreddishDatabase.open(this) }
}
