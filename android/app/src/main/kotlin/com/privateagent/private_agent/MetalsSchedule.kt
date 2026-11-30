package com.privateagent.private_agent

import android.Manifest
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.time.Instant
import java.time.ZoneId
import java.util.UUID

/**
 * Reconstructed from the owner-supplied ONE Complete QA 1.5.1 APK (DEX, jadx 1.5.6;
 * compiled from MetalsSchedule.kt).
 *
 * Opt-in morning/afternoon local gold & silver review (IST, defaults 09:45 and
 * 15:45). A persisted JobScheduler job wakes a headless Flutter engine at
 * `metalsReviewMain`; Dart fetches from the owner-authorised source and asks this
 * side to post a notification only when a signal state changes. Every run is
 * bound to a settings generation so a stale job can never publish.
 */
object MetalsSchedule {
    const val CHANNEL = "greensoil/metals_schedule"
    private const val NOTIFICATION_CHANNEL = "one_metals_signal_changes_v1"
    private const val NOTIFICATION_ID = 18591
    const val VOICE_EXTRA = "com.greensoil.metals.VOICE_NONCE"

    private val zone: ZoneId = ZoneId.of("Asia/Kolkata")
    private val jobIds = listOf(41851, 41852)
    private val defaults = listOf(585, 945) // minutes after midnight IST
    private val states = setOf("buy", "smallBuy", "wait", "hold", "sellPressure", "strongSellPressure")

    private fun settings(context: Context): SharedPreferences =
        context.getSharedPreferences("greensoil_metals_schedule", Context.MODE_PRIVATE)

    private fun scheduler(context: Context): JobScheduler = context.getSystemService(JobScheduler::class.java)

    fun enabled(context: Context): Boolean = settings(context).getBoolean("enabled", false)

    fun nextRun(now: Instant, minute: Int): Instant {
        val today = now.atZone(zone).toLocalDate().atTime(minute / 60, minute % 60).atZone(zone)
        return (if (today.toInstant().isAfter(now)) today else today.plusDays(1)).toInstant()
    }

    fun activeRun(context: Context, params: JobParameters): Boolean =
        enabled(context) && jobIds.contains(params.jobId) &&
            params.extras.getString("generation") == settings(context).getString("generation", null)

    /** Runs only after its target, on the same IST day, and within three hours. */
    fun eligibleTime(params: JobParameters, now: Instant): Boolean {
        val target = Instant.ofEpochMilli(params.extras.getLong("target"))
        return !now.isBefore(target) &&
            now.atZone(zone).toLocalDate() == target.atZone(zone).toLocalDate() &&
            now.toEpochMilli() - target.toEpochMilli() < 10_800_000L
    }

    private fun minute(context: Context, index: Int): Int =
        settings(context).getInt("minute_$index", defaults[index])

    fun arm(context: Context, id: Int): Boolean {
        val index = jobIds.indexOf(id)
        if (index < 0 || !enabled(context)) return false
        val now = Instant.now()
        val target = nextRun(now, minute(context, index))
        val args = PersistableBundle().apply {
            putLong("target", target.toEpochMilli())
            putString("generation", settings(context).getString("generation", null))
        }
        val job = JobInfo.Builder(id, ComponentName(context, MetalsReviewJob::class.java))
            .setMinimumLatency(target.toEpochMilli() - now.toEpochMilli())
            .setExtras(args)
            .setPersisted(true)
            .build()
        return scheduler(context).schedule(job) == JobScheduler.RESULT_SUCCESS
    }

    fun configure(context: Context, active: Boolean, morning: Int, afternoon: Int): Map<String, Any?> {
        require(morning in 0 until 1440 && afternoon in 0 until 1440 && morning < afternoon)
        check(
            settings(context).edit()
                .putBoolean("enabled", active)
                .putInt("minute_0", morning)
                .putInt("minute_1", afternoon)
                .putString("generation", UUID.randomUUID().toString())
                .commit(),
        )
        jobIds.forEach { scheduler(context).cancel(it) }
        if (active) {
            val armed = runCatching { jobIds.all { arm(context, it) } }.getOrDefault(false)
            if (!armed) {
                settings(context).edit().putBoolean("enabled", false).commit()
                jobIds.forEach { scheduler(context).cancel(it) }
                throw IllegalStateException("Android rejected the schedule.")
            }
        }
        return status(context)
    }

    fun status(context: Context): Map<String, Any?> = mapOf(
        "enabled" to enabled(context),
        "morning" to minute(context, 0),
        "afternoon" to minute(context, 1),
        "nextMorning" to scheduler(context).getPendingJob(jobIds[0])?.extras?.getLong("target"),
        "nextAfternoon" to scheduler(context).getPendingJob(jobIds[1])?.extras?.getLong("target"),
        "lastAt" to settings(context).getLong("last_at", 0L),
        "lastOutcome" to settings(context).getString("last_outcome", null),
    )

    fun record(context: Context, outcome: String) {
        settings(context).edit()
            .putString("last_outcome", outcome.take(60))
            .putLong("last_at", System.currentTimeMillis())
            .apply()
    }

    /** A key only for a real change not already announced today. */
    fun transitionKey(day: String, metal: String, previous: String?, state: String, sent: Set<String>): String? {
        if (previous == state || (previous == null && state == "unavailable")) return null
        val key = "$day:$metal:$state"
        return if (sent.contains(key)) null else key
    }

    fun sourceKey(scope: String) = "flutter.one_metals_authorized_source_v1.$scope"
    fun fallbackKey(scope: String) = "flutter.one_metals_fallback_source_v1.$scope"
    fun snapshotKey(scope: String) = "flutter.one_metals_live_snapshot_v1.$scope"

    private data class Signal(val metal: String, val state: String, val actionable: Boolean, val message: String)

    /**
     * Posts at most one notification for gold/silver signal changes in the current
     * India market. Returns text to speak only for a foreground, unlocked request
     * with a supported voice; background runs never speak.
     */
    @Synchronized
    fun publish(context: Context, rows: List<*>, language: String, background: Boolean, scope: String?): Map<String, String>? {
        val market = BriefLocationBridge.currentMarket(context) ?: return null
        if (scope == null || market.optString("scope") != scope) return null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return null
        val manager = context.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return null
        val channel = NotificationChannel(NOTIFICATION_CHANNEL, "Local gold & silver signals", NotificationManager.IMPORTANCE_HIGH)
        channel.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
        manager.createNotificationChannel(channel)
        if (manager.getNotificationChannel(NOTIFICATION_CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return null

        val signals = rows.take(2).mapNotNull { row ->
            val map = row as? Map<*, *> ?: return@mapNotNull null
            val metal = map["metal"] as? String ?: return@mapNotNull null
            val state = map["signal"] as? String ?: return@mapNotNull null
            val message = map["message"] as? String ?: return@mapNotNull null
            if (metal in setOf("gold", "silver") && state in states && message.length in 1..110) {
                Signal(metal, state, map["actionable"] == true, message)
            } else {
                null
            }
        }.distinctBy { it.metal }

        val prefs = settings(context)
        val day = Instant.now().atZone(zone).toLocalDate().toString()
        val sent = (prefs.getStringSet("sent", emptySet()) ?: emptySet())
            .filter { it.startsWith("$day:") }.toMutableSet()
        val edit = prefs.edit()
        val changed = signals.filter { signal ->
            val key = "$scope:${signal.metal}"
            val previous = prefs.getString("state_$key", null)
            val state = if (signal.actionable) signal.state else "unavailable"
            val transition = transitionKey(day, key, previous, state, sent)
            edit.putString("state_$key", state)
            transition != null && sent.add(transition)
        }
        if (changed.isEmpty()) {
            edit.putStringSet("sent", sent).apply()
            return null
        }

        val text = market.getString("city") + " · " + changed.joinToString(" • ") { it.message }
        val voice = if (language == "ta-IN" || language == "en-IN") language else null
        val tamil = voice == "ta-IN"
        val title = if (tamil) "உள்ளூர் தங்கம் மற்றும் வெள்ளி · QA" else "Local gold & silver · QA"
        val publicText = if (tamil) "சமிக்ஞையைப் பார்க்க மொபைலைத் திறக்கவும்" else "Unlock to view the signal update"
        val builder = Notification.Builder(context, NOTIFICATION_CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(
                Notification.Builder(context, NOTIFICATION_CHANNEL)
                    .setSmallIcon(R.mipmap.ic_launcher)
                    .setContentTitle(title)
                    .setContentText(publicText)
                    .build(),
            )
            .setAutoCancel(true)
        if (voice != null) {
            val nonce = UUID.randomUUID().toString()
            val intent = Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP) // 0x30000000 in the APK
                .putExtra(VOICE_EXTRA, nonce)
            val pending = PendingIntent.getActivity(
                context, NOTIFICATION_ID, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            builder.addAction(Notification.Action.Builder(null as Icon?, if (tamil) "கேட்க" else "Listen", pending).build())
            edit.putString("voice_nonce", nonce)
                .putString("voice_text", text)
                .putString("voice_language", voice)
                .putString("voice_scope", scope)
                .putLong("voice_expiry", System.currentTimeMillis() + 10_800_000L)
        } else {
            edit.remove("voice_nonce").remove("voice_text").remove("voice_language")
                .remove("voice_expiry").remove("voice_scope")
        }
        if (!edit.putStringSet("sent", sent).commit()) return null
        manager.notify(NOTIFICATION_ID, builder.build())
        val locked = context.getSystemService(KeyguardManager::class.java).isDeviceLocked
        return if (background || voice == null || locked) null else mapOf("text" to text, "language" to voice)
    }

    /** One-time spoken text for a tapped "Listen" action, only when unlocked and still opted in. */
    @Synchronized
    fun takeVoice(context: Context, nonce: String?): Map<String, String>? {
        if (nonce == null || context.getSystemService(KeyguardManager::class.java).isDeviceLocked) return null
        val prefs = settings(context)
        if (nonce != prefs.getString("voice_nonce", null) ||
            System.currentTimeMillis() > prefs.getLong("voice_expiry", 0L)
        ) return null
        val scope = BriefLocationBridge.currentMarket(context)?.optString("scope") ?: return null
        if (scope != prefs.getString("voice_scope", null)) return null
        val text = prefs.getString("voice_text", null) ?: return null
        val language = prefs.getString("voice_language", null) ?: return null
        val controls = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        if (!controls.getBoolean("flutter.one_metals_alerts_opt_in", false) ||
            controls.getString("flutter.one_metals_alert_voice", "off") != language
        ) return null
        if (!prefs.edit().remove("voice_nonce").remove("voice_text").remove("voice_language")
                .remove("voice_expiry").remove("voice_scope").commit()
        ) return null
        return mapOf("text" to text, "language" to language)
    }
}

/** Headless review run. 30 s hard timeout; the next slot is re-armed after every run. */
class MetalsReviewJob : JobService() {
    private val handler = Handler(Looper.getMainLooper())
    private var running: JobParameters? = null
    private var engine: FlutterEngine? = null
    private val timeout = Runnable { complete("TIMEOUT") }

    override fun onStartJob(params: JobParameters): Boolean {
        if (!MetalsSchedule.activeRun(this, params)) return false
        if (running != null) {
            // Another slot is mid-run: skip this one but keep the schedule alive.
            handler.post { if (MetalsSchedule.activeRun(this, params)) MetalsSchedule.arm(this, params.jobId) }
            return false
        }
        running = params
        handler.postDelayed(timeout, 30_000L)
        handler.post {
            if (running !== params) return@post
            try {
                if (!MetalsSchedule.eligibleTime(params, Instant.now())) {
                    complete("SLOT_EXPIRED")
                    return@post
                }
                val loader = FlutterInjector.instance().flutterLoader()
                loader.startInitialization(this)
                loader.ensureInitializationComplete(this, null)
                val background = FlutterEngine(this, null, false)
                engine = background
                MethodChannel(background.dartExecutor.binaryMessenger, MetalsSchedule.CHANNEL)
                    .setMethodCallHandler { call, result -> handle(params, call.method, call, result) }
                background.dartExecutor.executeDartEntrypoint(
                    DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "metalsReviewMain"),
                )
            } catch (_: Exception) {
                complete("ENGINE_FAILED")
            }
        }
        return true
    }

    private fun handle(
        params: JobParameters,
        method: String?,
        call: io.flutter.plugin.common.MethodCall,
        result: MethodChannel.Result,
    ) {
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        when (method) {
            "feedSettings" -> {
                val scope = BriefLocationBridge.currentMarket(this)?.optString("scope")
                result.success(
                    if (scope != null && MetalsSchedule.activeRun(this, params)) {
                        mapOf(
                            "scope" to scope,
                            "source" to prefs.getString(MetalsSchedule.sourceKey(scope), null),
                            "fallback" to prefs.getString(MetalsSchedule.fallbackKey(scope), null),
                            "alerts" to prefs.getBoolean("flutter.one_metals_alerts_opt_in", false),
                            "language" to prefs.getString("flutter.one_metals_alert_voice", "off"),
                        )
                    } else {
                        null
                    },
                )
            }
            "saveFeedResult" -> {
                val source = call.argument<String>("source")
                val fallback = call.argument<String>("fallback")
                val payload = call.argument<String>("payload")
                val status = call.argument<String>("status") ?: "SOURCE_UNAVAILABLE"
                var saved = false
                val scope = call.argument<String>("scope")
                if (scope != null &&
                    scope == BriefLocationBridge.currentMarket(this)?.optString("scope") &&
                    (source != null || fallback != null) &&
                    source == prefs.getString(MetalsSchedule.sourceKey(scope), null) &&
                    fallback == prefs.getString(MetalsSchedule.fallbackKey(scope), null) &&
                    MetalsSchedule.activeRun(this, params)
                ) {
                    val previous = runCatching {
                        JSONObject(prefs.getString(MetalsSchedule.snapshotKey(scope), "") ?: "")
                    }.getOrNull()
                    fun prior(key: String): String? =
                        previous?.takeIf { !it.isNull(key) }?.optString(key)
                    // Keep the last good payload only while the configured sources are unchanged.
                    val oldPayload = if (prior("endpoint") == source && prior("fallback") == fallback) prior("payload") else null
                    val kept = (payload ?: oldPayload)?.takeIf { it.length <= 100_000 }
                    val entry = JSONObject()
                        .put("endpoint", source ?: JSONObject.NULL)
                        .put("fallback", fallback ?: JSONObject.NULL)
                        .put("payload", kept ?: JSONObject.NULL)
                        .put("status", status.take(56))
                    saved = prefs.edit().putString(MetalsSchedule.snapshotKey(scope), entry.toString()).commit()
                }
                result.success(saved)
            }
            "publish" -> {
                val signals = call.argument<List<*>>("signals") ?: emptyList<Any>()
                val locale = call.argument<String>("language") ?: "off"
                try {
                    val scope = call.argument<String>("scope")
                    if (scope != null &&
                        scope == BriefLocationBridge.currentMarket(this)?.optString("scope") &&
                        MetalsSchedule.activeRun(this, params) &&
                        prefs.getBoolean("flutter.one_metals_alerts_opt_in", false) &&
                        call.argument<String>("source") == prefs.getString(MetalsSchedule.sourceKey(scope), null) &&
                        call.argument<String>("fallback") == prefs.getString(MetalsSchedule.fallbackKey(scope), null)
                    ) {
                        val currentVoice = prefs.getString("flutter.one_metals_alert_voice", "off")
                        MetalsSchedule.publish(this, signals, if (currentVoice == locale) locale else "off", true, scope)
                    }
                    result.success(null)
                } catch (_: Exception) {
                    result.error("METALS_NOTIFICATION_ERROR", "Could not post the signal.", null)
                }
            }
            "finished" -> {
                val outcome = call.argument<String>("outcome") ?: "FAILED"
                result.success(null)
                handler.post { if (running === params) complete(outcome) }
            }
            else -> result.notImplemented()
        }
    }

    private fun stopEngine() {
        handler.removeCallbacks(timeout)
        engine?.destroy()
        engine = null
        running = null
    }

    private fun complete(outcome: String) {
        val params = running ?: return
        stopEngine()
        val active = MetalsSchedule.activeRun(this, params)
        if (active) MetalsSchedule.record(this, outcome)
        jobFinished(params, false)
        if (active) {
            val armed = runCatching { MetalsSchedule.arm(this, params.jobId) }.getOrDefault(false)
            if (!armed) MetalsSchedule.record(this, "REARM_FAILED")
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        if (running === params) {
            stopEngine()
            return MetalsSchedule.activeRun(this, params)
        }
        return false
    }

    override fun onDestroy() {
        stopEngine()
        super.onDestroy()
    }
}
