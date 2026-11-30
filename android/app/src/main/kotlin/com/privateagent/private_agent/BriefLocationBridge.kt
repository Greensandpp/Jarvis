package com.privateagent.private_agent

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.location.Address
import android.location.Geocoder
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import androidx.core.util.Consumer
import androidx.lifecycle.Lifecycle
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.time.Duration
import java.time.Instant
import java.util.Locale
import java.util.concurrent.Executor

/**
 * Reconstructed from the owner-supplied ONE Complete QA 1.5.1 APK (DEX, jadx 1.5.6).
 *
 * One approximate fix for the Brief's local market, only while the activity is
 * resumed and only with ACCESS_COARSE_LOCATION already granted (Dart asks).
 * The platform Geocoder names the city/state/country; nothing is stored here.
 */
class BriefLocationBridge(private val activity: MainActivity, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private var active: MethodChannel.Result? = null
    private var signal: CancellationSignal? = null
    private val timeout = Runnable { finish(mapOf("status" to "UNAVAILABLE")) }

    init {
        MethodChannel(messenger, "greensoil/brief_location").setMethodCallHandler { call, result ->
            if (call.method == "detect") detect(result) else result.notImplemented()
        }
    }

    private fun detect(result: MethodChannel.Result) {
        if (!permissionGranted(activity) ||
            !activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
        ) {
            result.success(mapOf("status" to "PERMISSION_OR_FOREGROUND_REQUIRED"))
            return
        }
        if (active != null) {
            result.success(mapOf("status" to "BUSY"))
            return
        }
        val manager = activity.getSystemService(LocationManager::class.java)
        val provider = listOf("fused", "network").firstOrNull {
            manager.allProviders.contains(it) && manager.isProviderEnabled(it)
        }
        if (provider == null || !Geocoder.isPresent()) {
            result.success(mapOf("status" to "LOCATION_OR_GEOCODER_UNAVAILABLE"))
            return
        }
        active = result
        val cancellation = CancellationSignal()
        signal = cancellation
        main.postDelayed(timeout, 14_000L)
        try {
            LocationManagerCompat.getCurrentLocation(
                manager, provider, cancellation, mainExecutorCompat(activity),
                Consumer { location: Location? ->
                    if (active !== result) return@Consumer
                    if (location == null) {
                        finish(mapOf("status" to "UNAVAILABLE"))
                    } else {
                        geocode(location.latitude, location.longitude, result)
                    }
                },
            )
        } catch (_: Exception) {
            finish(mapOf("status" to "UNAVAILABLE"))
        }
    }

    private fun geocode(latitude: Double, longitude: Double, request: MethodChannel.Result) {
        val geocoder = Geocoder(activity.applicationContext, Locale.ENGLISH)

        fun accept(address: Address?) = main.post {
            if (active !== request) return@post
            val city = address?.locality
            val state = address?.adminArea
            val country = address?.countryCode
            val value = if (!permissionGranted(activity) || city.isNullOrBlank() ||
                state.isNullOrBlank() || country.isNullOrBlank()
            ) {
                mapOf("status" to "GEOCODER_UNAVAILABLE")
            } else {
                mapOf(
                    "status" to "VERIFIED",
                    "city" to city,
                    "state" to state,
                    "district" to address.subAdminArea,
                    "country" to country,
                )
            }
            finish(value)
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                try {
                    geocoder.getFromLocation(latitude, longitude, 1, object : Geocoder.GeocodeListener {
                        override fun onGeocode(addresses: MutableList<Address>) {
                            accept(addresses.firstOrNull())
                        }

                        override fun onError(errorMessage: String?) {
                            accept(null)
                        }
                    })
                } catch (_: Exception) {
                    accept(null)
                }
            } else {
                Thread {
                    val address = runCatching {
                        @Suppress("DEPRECATION")
                        geocoder.getFromLocation(latitude, longitude, 1)?.firstOrNull()
                    }.getOrNull()
                    accept(address)
                }.start()
            }
        } catch (_: Exception) {
        }
    }

    /** Called from MainActivity.onStop: a fix is never taken in the background. */
    fun stop() {
        finish(mapOf("status" to "FOREGROUND_REQUIRED"))
    }

    fun finish(value: Map<String, String?>) {
        val result = active ?: return
        active = null
        main.removeCallbacks(timeout)
        signal?.cancel()
        signal = null
        result.success(value)
    }

    private fun mainExecutorCompat(activity: MainActivity): Executor = ContextCompat.getMainExecutor(activity)

    companion object {
        fun permissionGranted(context: Context): Boolean =
            context.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED

        /**
         * The Brief market the owner saved in Dart (flutter.one_brief_location_v1):
         * India only; a manual choice always counts; an automatic one only while
         * permission is still granted, it was VERIFIED and is under 12 hours old.
         */
        fun currentMarket(context: Context): JSONObject? {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            return runCatching {
                val saved = JSONObject(prefs.getString("flutter.one_brief_location_v1", "{}") ?: "{}")
                val market = saved.getJSONObject("market")
                if (market.getString("country") != "IN") return null
                when (saved.getString("mode")) {
                    "manual" -> market
                    "auto" -> {
                        val age = Duration.between(Instant.parse(saved.getString("detectedAt")), Instant.now())
                        val fresh = permissionGranted(context) && saved.getString("status") == "VERIFIED" &&
                            !age.isNegative && age < Duration.ofHours(12)
                        if (fresh) market else null
                    }
                    else -> null
                }
            }.getOrNull()
        }
    }
}
