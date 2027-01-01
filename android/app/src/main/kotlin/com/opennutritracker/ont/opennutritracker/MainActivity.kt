package com.opennutritracker.ont.opennutritracker

import android.app.LocaleManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.LocaleList
import android.provider.Settings
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

// FlutterFragmentActivity (rather than FlutterActivity) is required by the
// health plugin: Health Connect permission requests go through
// registerForActivityResult, which needs a ComponentActivity host.
class MainActivity : FlutterFragmentActivity() {
    private val localeChannelName = "com.opennutritracker/locale"
    private val healthRationaleChannelName = "com.opennutritracker/health_rationale"
    private val healthConnectChannelName = "com.opennutritracker/health_connect"
    private val deviceChannelName = "com.opennutritracker/device"
    private val quickActionChannelName = "com.opennutritracker/quick_action"
    private val openedFileChannelName = "com.opennutritracker/opened_file"

    /** Tells Dart that a file is waiting in [OpenedFileInbox]. */
    private var openedFileListener: (() -> Unit)? = null

    /**
     * Scope for the Health Connect reads, which are suspend functions.
     *
     * Main dispatcher because a MethodChannel result has to be posted from the
     * platform thread; the client's own reads move themselves off it. A
     * SupervisorJob so one failed import cannot cancel the scope and leave
     * every later read dead, and cancelled in [onDestroy] so a read in flight
     * when the activity goes away does not answer into a dead channel.
     */
    private val healthConnectScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    /**
     * Whether Health Connect started us to ask what the app wants health data
     * for, and Dart has not picked it up yet.
     *
     * A flag that Dart pulls, rather than a call pushed at Dart, because the
     * intent is known in onCreate while the Flutter engine and the widget tree
     * that has to react to it are not ready until later. Pushing would mean
     * racing engine startup for the one launch that most needs to work.
     */
    private var healthRationalePending = false

    /** The folder the automatic export writes to (#1356). */
    private val autoExportFolder = AutoExportFolderChannel(this)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        autoExportFolder.register(flutterEngine.dartExecutor.binaryMessenger)

        // A cold start: the launching intent is the one held by the activity.
        // Or-ing rather than assigning so an intent that arrived through
        // onNewIntent while the engine was being rebuilt is not dropped.
        healthRationalePending = healthRationalePending || isHealthRationaleIntent(intent)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, healthRationaleChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Reading clears the flag: the request is a one-shot event,
                    // and leaving it set would reopen the screen on every
                    // resume for the rest of the session.
                    "consumePendingRequest" -> {
                        result.success(healthRationalePending)
                        healthRationalePending = false
                    }
                    else -> result.notImplemented()
                }
            }

        // Finished workouts, read straight from Health Connect rather than
        // through the health plugin. See [HealthConnectWorkoutReader] for why:
        // in short, the plugin's workout read also reads distance and steps,
        // and Play's Health Connect permissions policy refused those two
        // permissions for this app.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, healthConnectChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readExerciseSessions" -> {
                        val from = call.argument<Number>("fromMillis")?.toLong()
                        val to = call.argument<Number>("toMillis")?.toLong()
                        if (from == null || to == null) {
                            result.error(
                                "invalid_arguments",
                                "readExerciseSessions needs fromMillis and toMillis",
                                null,
                            )
                            return@setMethodCallHandler
                        }
                        answerFromHealthConnect(result) {
                            HealthConnectWorkoutReader.readExerciseSessions(
                                applicationContext,
                                from,
                                to,
                            )
                        }
                    }
                    // The energy behind those sessions. Read here rather than
                    // through the health plugin, whose getData answers any
                    // failure, a rate limit included, with an empty list
                    // (#1459); here a refusal reaches Dart as an error.
                    "readTotalCaloriesBurned" -> {
                        val from = call.argument<Number>("fromMillis")?.toLong()
                        val to = call.argument<Number>("toMillis")?.toLong()
                        if (from == null || to == null) {
                            result.error(
                                "invalid_arguments",
                                "readTotalCaloriesBurned needs fromMillis and toMillis",
                                null,
                            )
                            return@setMethodCallHandler
                        }
                        answerFromHealthConnect(result) {
                            HealthConnectWorkoutReader.readTotalCaloriesBurned(
                                applicationContext,
                                from,
                                to,
                            )
                        }
                    }
                    // The same for active calories, which are optional: an
                    // empty answer when the grant is missing, an error for
                    // everything else.
                    "readActiveCaloriesBurned" -> {
                        val from = call.argument<Number>("fromMillis")?.toLong()
                        val to = call.argument<Number>("toMillis")?.toLong()
                        if (from == null || to == null) {
                            result.error(
                                "invalid_arguments",
                                "readActiveCaloriesBurned needs fromMillis and toMillis",
                                null,
                            )
                            return@setMethodCallHandler
                        }
                        answerFromHealthConnect(result) {
                            HealthConnectWorkoutReader.readActiveCaloriesBurned(
                                applicationContext,
                                from,
                                to,
                            )
                        }
                    }
                    "hasActiveCaloriesPermission" -> answerFromHealthConnect(result) {
                        HealthConnectWorkoutReader.hasActiveCaloriesPermission(
                            applicationContext,
                        )
                    }
                    // Whether the two grants a workout import needs are still
                    // held. Asked here rather than through the health plugin's
                    // `hasPermissions`, which calls `getGrantedPermissions()`
                    // in a coroutine with no handler: a rate-limited or dead
                    // Health Connect there is an uncaught exception on the
                    // main thread, which ends the process and cannot be caught
                    // from Dart.
                    "hasWorkoutReadPermissions" -> answerFromHealthConnect(result) {
                        HealthConnectWorkoutReader.hasWorkoutReadPermissions(
                            applicationContext,
                        )
                    }
                    // Both nutrition-export write grants, for the same reason.
                    "hasExportWritePermissions" -> answerFromHealthConnect(result) {
                        HealthConnectWorkoutReader.hasExportWritePermissions(
                            applicationContext,
                        )
                    }
                    else -> result.notImplemented()
                }
            }

        // The manifest declares the microphone optional, so the app installs
        // on tablets without one. Voice input asks here first and tells the
        // user dictation is unavailable instead of failing silently.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deviceChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasMicrophone" -> result.success(
                        packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE),
                    )
                    "openAppSettings" -> result.success(openAppSettings())
                    else -> result.notImplemented()
                }
            }

        // Taps on the widget buttons (#832), which Dart pulls like the health
        // rationale above and for the same reason.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, quickActionChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingRequest" ->
                        result.success(QuickActionActivity.takePending()?.id)
                    else -> result.notImplemented()
                }
            }

        // Keeps the app's own language picker and Android's per-app language
        // picker (Settings -> Apps -> OpenNutriTracker -> Language) telling
        // the same story. Without this the OS picker is visible but inert for
        // anyone who has ever chosen a language in the app, because Flutter
        // reads its locale from our saved config rather than from the system.
        //
        // The framework LocaleManager is used rather than AppCompatDelegate:
        // FlutterFragmentActivity extends FragmentActivity, not
        // AppCompatActivity, so AppCompatDelegate.setApplicationLocales would
        // silently do nothing. Below API 33 there is no OS picker to stay in
        // step with, so both calls answer harmlessly and the in-app picker
        // remains the only way to change language.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, localeChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getApplicationLocale" -> result.success(applicationLocaleTag())
                    "setApplicationLocale" -> {
                        setApplicationLocaleTag(call.argument<String?>("tag"))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Files other apps open with this one (#621), see [OpenFileActivity].
        OpenedFileInbox.deleteLeftovers(applicationContext)
        val openedFileChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, openedFileChannelName)
        openedFileChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeOpenedFile" -> result.success(OpenedFileInbox.take())
                else -> result.notImplemented()
            }
        }
        val listener = { openedFileChannel.invokeMethod("openedFileArrived", null) }
        openedFileListener = listener
        OpenedFileInbox.listen(listener)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        openedFileListener?.let(OpenedFileInbox::stopListening)
        openedFileListener = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /**
     * Opens this app's page in the system settings, where a denied permission
     * can be allowed again. False when the device has no such page.
     */
    private fun openAppSettings(): Boolean =
        try {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", packageName, null),
                ),
            )
            true
        } catch (e: ActivityNotFoundException) {
            false
        }

    /**
     * Runs a Health Connect read and answers [result] with its outcome, mapping
     * every failure to an error code Dart can act on instead of letting it
     * escape the coroutine.
     *
     *  * `permission_denied` for a revoked grant;
     *  * `health_connect_rate_limited` when Health Connect's request quota is
     *    spent ("Rate limited request quota has been exceeded"), which clears
     *    on its own and is worth backing off from rather than retrying;
     *  * `health_connect_unavailable` for anything else.
     */
    private fun answerFromHealthConnect(
        result: MethodChannel.Result,
        read: suspend () -> Any?,
    ) {
        healthConnectScope.launch {
            try {
                result.success(read())
            } catch (e: CancellationException) {
                // The activity went away mid-read and [onDestroy] cancelled the
                // scope. Cancellation is control flow, not a failure: rethrow
                // it so the coroutine actually ends, rather than catching it
                // below and answering a channel whose engine is gone.
                throw e
            } catch (e: SecurityException) {
                // A revoked grant. Distinguished from the rest so Dart can tell
                // the user to re-grant instead of reporting a generic failure.
                result.error("permission_denied", e.message, null)
            } catch (e: Exception) {
                if (isRateLimited(e)) {
                    result.error("health_connect_rate_limited", e.message, null)
                } else {
                    // Health Connect uninstalled or updating, a client that
                    // will not initialise, an IO fault.
                    result.error("health_connect_unavailable", e.message, null)
                }
            }
        }
    }

    /**
     * Health Connect reports an exhausted request quota as a RemoteException
     * ("Request rejected. Rate limited request quota has been exceeded...")
     * that the client may wrap, so the whole cause chain is searched.
     */
    private fun isRateLimited(error: Throwable): Boolean =
        generateSequence(error) { it.cause }.any {
            it.message?.contains("rate limited", ignoreCase = true) == true
        }

    /**
     * The activity is `launchMode="singleTask"`, so Health Connect reaching a
     * process that is already running delivers the intent here instead of
     * starting a new activity. Reading only the launching intent would work
     * exactly once per process and then quietly stop.
     */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (isHealthRationaleIntent(intent)) {
            healthRationalePending = true
        }
    }

    /**
     * Closes the keyboard as the app is left (#1325, #1673), and also when
     * something like a permission prompt only covers it.
     *
     * On Android 11 and later it does not survive the return anyway. This
     * Flutter's `FlutterView` does not report itself as a text editor, so
     * Android closes the keyboard when the window gets focus back, while the
     * window itself still asks for it. It opens and closes again within a
     * second, which moves the form under the user's finger, and Flutter can
     * miss the second change: it then keeps the space for a keyboard that is
     * no longer there. Closed on the way out, there is nothing to open, and
     * the form is already in place on return.
     *
     * Older versions are left alone: the part of Flutter that misses the
     * change only runs from Android 11 on.
     *
     * Remove this once the pinned Flutter contains flutter/flutter#193074,
     * which lets Android keep the keyboard open across the switch.
     */
    override fun onPause() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            WindowCompat.getInsetsController(window, window.decorView)
                .hide(WindowInsetsCompat.Type.ime())
        }
        super.onPause()
    }

    override fun onDestroy() {
        healthConnectScope.cancel()
        autoExportFolder.dispose()
        super.onDestroy()
    }

    /**
     * Both actions declared for this activity in the manifest mean the same
     * thing to a user: explain the health import. ACTION_SHOW_PERMISSIONS_RATIONALE
     * comes from the grant dialog, VIEW_PERMISSION_USAGE from Health Connect's
     * own settings for an app that already holds permissions.
     *
     * Matched as literals rather than through the Health Connect client's
     * constants, so this file stays independent of the plugin's dependencies
     * and can be read against the manifest side by side.
     */
    private fun isHealthRationaleIntent(intent: Intent?): Boolean =
        when (intent?.action) {
            ACTION_SHOW_PERMISSIONS_RATIONALE, ACTION_VIEW_PERMISSION_USAGE -> true
            else -> false
        }

    /**
     * The language the user picked in Android's settings, or null when they
     * have not overridden it and the app should follow the system.
     */
    private fun applicationLocaleTag(): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return null
        val locales = getSystemService(LocaleManager::class.java)?.applicationLocales
        if (locales == null || locales.isEmpty) return null
        return locales[0]?.toLanguageTag()
    }

    /**
     * Records [tag] as the app's language with the OS. A null tag clears the
     * override, which is what "System default" in our own picker means.
     */
    private fun setApplicationLocaleTag(tag: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val localeManager = getSystemService(LocaleManager::class.java) ?: return
        localeManager.applicationLocales =
            if (tag.isNullOrEmpty()) LocaleList.getEmptyLocaleList()
            else LocaleList.forLanguageTags(tag)
    }

    private companion object {
        const val ACTION_SHOW_PERMISSIONS_RATIONALE = "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE"
        const val ACTION_VIEW_PERMISSION_USAGE = "android.intent.action.VIEW_PERMISSION_USAGE"
    }
}
