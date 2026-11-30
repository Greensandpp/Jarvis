package com.privateagent.private_agent

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.location.Address
import android.location.Geocoder
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Approximate location and on-device place names for Local Intelligence.
 * Never requests a permission (Dart asks, on an explicit owner action), never
 * runs in the background, never stores coordinates natively and makes no
 * network request of its own (Android's Geocoder is the platform service).
 */
class LocationBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private val lm get() = activity.getSystemService(Activity.LOCATION_SERVICE) as LocationManager

    init {
        MethodChannel(messenger, "greensoil/location").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(mapOf("granted" to granted(), "enabled" to enabled()))
                "current" -> current(result)
                "reverse" -> {
                    val lat = call.argument<Double>("lat")
                    val lon = call.argument<Double>("lon")
                    val lang = call.argument<String>("lang") ?: "en"
                    if (lat == null || lon == null) result.error("args", "lat/lon required", null)
                    else reverse(lat, lon, lang, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun granted() = activity.checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) ==
        PackageManager.PERMISSION_GRANTED

    private fun enabled() = try {
        lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER) || lm.isProviderEnabled(LocationManager.GPS_PROVIDER)
    } catch (_: Exception) { false }

    private fun fix(l: Location?): Map<String, Any>? = l?.let {
        mapOf("lat" to it.latitude, "lon" to it.longitude, "accuracy" to it.accuracy.toDouble(), "time" to it.time)
    }

    @Suppress("MissingPermission")
    private fun current(result: MethodChannel.Result) {
        if (!granted()) { result.error("permission", "Location permission not granted", null); return }
        val provider = when {
            lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
            else -> { result.error("disabled", "Location is switched off", null); return }
        }
        var done = false
        val finish = { l: Location? ->
            if (!done) {
                done = true
                val last = l ?: try { lm.getLastKnownLocation(provider) } catch (_: Exception) { null }
                if (last == null) result.error("unavailable", "No location fix yet", null) else result.success(fix(last))
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val cancel = CancellationSignal()
            main.postDelayed({ cancel.cancel(); finish(null) }, 15_000)
            try {
                lm.getCurrentLocation(provider, cancel, activity.mainExecutor) { l -> main.post { finish(l) } }
            } catch (_: Exception) { finish(null) }
        } else {
            finish(null)
        }
    }

    private fun place(a: Address): Map<String, String?> = mapOf(
        "city" to (a.locality ?: a.subAdminArea),
        "district" to a.subAdminArea,
        "state" to a.adminArea,
        "country" to a.countryName,
    )

    private fun reverse(lat: Double, lon: Double, lang: String, result: MethodChannel.Result) {
        if (!Geocoder.isPresent()) { result.success(null); return }
        val geocoder = Geocoder(activity, if (lang == "ta") Locale("ta", "IN") else Locale("en", "IN"))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            try {
                geocoder.getFromLocation(lat, lon, 1, object : Geocoder.GeocodeListener {
                    override fun onGeocode(list: MutableList<Address>) {
                        main.post { result.success(list.firstOrNull()?.let { place(it) }) }
                    }
                    override fun onError(message: String?) { main.post { result.success(null) } }
                })
            } catch (_: Exception) { result.success(null) }
        } else {
            io.execute {
                val a = try { @Suppress("DEPRECATION") geocoder.getFromLocation(lat, lon, 1)?.firstOrNull() } catch (_: Exception) { null }
                main.post { result.success(a?.let { place(it) }) }
            }
        }
    }
}
