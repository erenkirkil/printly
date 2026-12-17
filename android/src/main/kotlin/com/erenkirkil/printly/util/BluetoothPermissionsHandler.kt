package com.erenkirkil.printly.util

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.plugin.common.PluginRegistry

/**
 * Native runtime-permission coordinator for Android Bluetooth APIs, replacing
 * the third-party `permission_handler` dependency.
 *
 * ### API-level split
 * - **API 31+ (Android 12+):** requires `BLUETOOTH_SCAN` and
 *   `BLUETOOTH_CONNECT`. Legacy permissions are capped at `maxSdkVersion="30"`
 *   in `AndroidManifest.xml` and would always read as denied on API 31+.
 * - **API <= 30 (Android 7–11):** requires `BLUETOOTH` (normal install-time
 *   permission) and `ACCESS_FINE_LOCATION` (runtime permission).
 *
 * ### `denied` vs `permanentlyDenied`
 * Android's `shouldShowRequestPermissionRationale()` returns `false` both
 * before a permission has ever been requested (fresh install) and after the
 * user permanently suppresses the prompt ("Don't ask again" / double denial).
 * Recording completed requests in app-private `SharedPreferences` separates
 * those two states during prompt-free [check] calls, while interrupted OS
 * requests (`grantResults.isEmpty()`) do not mark a permission as requested.
 */
internal class BluetoothPermissionsHandler(
    private val sdkIntProvider: () -> Int = { Build.VERSION.SDK_INT },
    private val checkSelf: (String) -> Int,
    private val shouldShowRationale: (ActivityPluginBinding, String) -> Boolean =
        { b, perm -> ActivityCompat.shouldShowRequestPermissionRationale(b.activity, perm) },
    private val requestFromBinding: (ActivityPluginBinding, Array<String>, Int) -> Unit =
        { b, perms, code -> ActivityCompat.requestPermissions(b.activity, perms, code) },
    private val wasRequestedBefore: (String) -> Boolean,
    private val markRequested: (String) -> Unit,
    private val clearRequested: (String) -> Unit = {},
) : PluginRegistry.RequestPermissionsResultListener {

    constructor(appContext: Context) : this(
        appContext = appContext,
        prefs = lazy {
            appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        },
    )

    private constructor(
        appContext: Context,
        prefs: Lazy<SharedPreferences>,
    ) : this(
        checkSelf = { perm -> ContextCompat.checkSelfPermission(appContext, perm) },
        wasRequestedBefore = { perm -> prefs.value.getBoolean(perm, false) },
        markRequested = { perm -> prefs.value.edit().putBoolean(perm, true).apply() },
        clearRequested = { perm -> prefs.value.edit().remove(perm).apply() },
    )

    private var binding: ActivityPluginBinding? = null
    private val pendingResults: MutableList<Result> = mutableListOf()

    fun attach(activityBinding: ActivityPluginBinding) {
        binding?.removeRequestPermissionsResultListener(this)
        binding = activityBinding
        activityBinding.addRequestPermissionsResultListener(this)
    }

    /**
     * Detaches the old activity binding during a configuration change (such as
     * screen rotation while the system permission dialog is on screen) without
     * dropping [pendingResults], so [attach] on the recreated activity can
     * still receive and deliver [onRequestPermissionsResult].
     */
    fun detachForConfigChanges() {
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
    }

    /**
     * Full teardown when the activity or engine is destroyed. Any awaiting
     * callers receive the current [check] status so no Dart future hangs.
     */
    fun detach() {
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        if (pendingResults.isNotEmpty()) {
            val fallback = check()
            val toResolve = pendingResults.toList()
            pendingResults.clear()
            for (pending in toResolve) {
                pending.success(fallback)
            }
        }
    }

    /** Prompt-free aggregate permission check (`WireCodes.PERM_*`). */
    fun check(): Int {
        val currentBinding = binding
        var worst = WireCodes.PERM_GRANTED
        for (permission in requiredPermissions(sdkIntProvider())) {
            val status = statusFor(permission, currentBinding, afterCompletedPrompt = false)
            worst = worseOf(worst, status)
        }
        return worst
    }

    /**
     * Requests any ungranted required permissions, coalescing concurrent calls
     * behind a single OS dialog.
     */
    fun request(result: Result) {
        val required = requiredPermissions(sdkIntProvider())
        val missing = required
            .filter { checkSelf(it) != PackageManager.PERMISSION_GRANTED }
            .toTypedArray()
        if (missing.isEmpty()) {
            result.success(WireCodes.PERM_GRANTED)
            return
        }

        val currentBinding = binding
        if (currentBinding == null) {
            result.success(check())
            return
        }

        val isFirstInFlight = pendingResults.isEmpty()
        pendingResults.add(result)
        if (isFirstInFlight) {
            try {
                requestFromBinding(currentBinding, missing, REQUEST_CODE)
            } catch (e: Throwable) {
                pendingResults.remove(result)
                result.error(WireCodes.Reasons.PERMISSION_DENIED, e.message, null)
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_CODE) {
            return false
        }
        val toResolve = pendingResults.toList()
        pendingResults.clear()
        if (toResolve.isEmpty()) {
            return true
        }

        // Android reports an OS-interrupted dialog with empty arrays ("treated
        // as a cancellation"). Do not record history or escalate to permanent
        // denial on an interrupted prompt.
        if (grantResults.isEmpty()) {
            val status = check()
            for (pending in toResolve) {
                pending.success(status)
            }
            return true
        }

        for (i in permissions.indices) {
            val permission = permissions[i]
            val granted = i < grantResults.size &&
                grantResults[i] == PackageManager.PERMISSION_GRANTED
            if (granted) {
                clearRequested(permission)
            } else {
                markRequested(permission)
            }
        }

        val currentBinding = binding
        var worst = WireCodes.PERM_GRANTED
        for (permission in requiredPermissions(sdkIntProvider())) {
            val status = statusFor(permission, currentBinding, afterCompletedPrompt = true)
            worst = worseOf(worst, status)
        }
        for (pending in toResolve) {
            pending.success(worst)
        }
        return true
    }

    private fun statusFor(
        permission: String,
        currentBinding: ActivityPluginBinding?,
        afterCompletedPrompt: Boolean,
    ): Int {
        if (checkSelf(permission) == PackageManager.PERMISSION_GRANTED) {
            if (wasRequestedBefore(permission)) {
                clearRequested(permission)
            }
            return WireCodes.PERM_GRANTED
        }
        if (currentBinding == null) {
            return WireCodes.PERM_DENIED
        }
        if (shouldShowRationale(currentBinding, permission)) {
            return WireCodes.PERM_DENIED
        }
        return if (afterCompletedPrompt || wasRequestedBefore(permission)) {
            WireCodes.PERM_PERMANENTLY_DENIED
        } else {
            WireCodes.PERM_DENIED
        }
    }

    companion object {
        private const val REQUEST_CODE = 0x5052 // 'PR'
        private const val PREFS_NAME = "com.erenkirkil.printly.permissions"

        internal fun requiredPermissions(sdkInt: Int): Array<String> =
            if (sdkInt >= Build.VERSION_CODES.S) {
                arrayOf(
                    Manifest.permission.BLUETOOTH_SCAN,
                    Manifest.permission.BLUETOOTH_CONNECT,
                )
            } else {
                arrayOf(
                    Manifest.permission.BLUETOOTH,
                    Manifest.permission.ACCESS_FINE_LOCATION,
                )
            }

        private fun worseOf(a: Int, b: Int): Int =
            if (severity(a) >= severity(b)) a else b

        private fun severity(code: Int): Int = when (code) {
            WireCodes.PERM_PERMANENTLY_DENIED -> 3
            WireCodes.PERM_RESTRICTED -> 2
            WireCodes.PERM_DENIED -> 1
            else -> 0
        }
    }
}
