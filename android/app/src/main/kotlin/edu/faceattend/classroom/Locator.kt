package edu.faceattend.classroom

import android.annotation.SuppressLint
import android.app.Activity
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper

/** One look at where the phone is, from every switched-on source. The caller has permission already. */
class Locator(private val activity: Activity) {
    private val main = Handler(Looper.getMainLooper())

    /** Answers with the first reading good to 40 m, or the best one after 12 seconds. Null when there is none. */
    @SuppressLint("MissingPermission")
    fun find(done: (Location?) -> Unit) {
        val manager = activity.getSystemService(LocationManager::class.java)
        val sources = manager.getProviders(true).filter { it != LocationManager.PASSIVE_PROVIDER }
        if (sources.isEmpty()) return done(null)
        var best: Location? = null
        var listener: LocationListener? = null
        fun finish() {
            val current = listener ?: return
            listener = null
            main.removeCallbacksAndMessages(null)
            manager.removeUpdates(current)
            done(best)
        }
        listener = object : LocationListener {
            override fun onLocationChanged(found: Location) {
                if (best == null || found.accuracy < best!!.accuracy) best = found
                if (found.accuracy <= 40) finish()
            }

            // Android 9 and older call these; without them the app stops.
            override fun onProviderEnabled(provider: String) = Unit
            override fun onProviderDisabled(provider: String) = Unit

            @Deprecated("Deprecated in Java")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit
        }
        main.postDelayed(::finish, 12000)
        val target = listener!!
        sources.forEach { if (listener != null) manager.requestLocationUpdates(it, 0L, 0f, target, Looper.getMainLooper()) }
    }

    companion object {
        @Suppress("DEPRECATION")
        fun fake(place: Location) = if (Build.VERSION.SDK_INT >= 31) place.isMock else place.isFromMockProvider
    }
}
