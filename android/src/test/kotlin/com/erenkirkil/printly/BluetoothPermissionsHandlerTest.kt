package com.erenkirkil.printly

import android.Manifest
import android.content.pm.PackageManager
import com.erenkirkil.printly.util.BluetoothPermissionsHandler
import com.erenkirkil.printly.util.WireCodes
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.lang.reflect.Proxy
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

internal class BluetoothPermissionsHandlerTest {

    private class RecordingResult : MethodChannel.Result {
        var successValue: Any? = null
        var errorCode: String? = null
        var errorMessage: String? = null
        var callCount: Int = 0

        override fun success(result: Any?) {
            successValue = result
            callCount++
        }

        override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) {
            this.errorCode = errorCode
            this.errorMessage = errorMessage
            callCount++
        }

        override fun notImplemented() {
            throw AssertionError("Unexpected notImplemented()")
        }
    }

    private class Harness(
        var sdkInt: Int = 34,
        val granted: MutableSet<String> = mutableSetOf(),
        val rationale: MutableSet<String> = mutableSetOf(),
        val requestedHistory: MutableSet<String> = mutableSetOf(),
    ) {
        val registeredListeners =
            mutableSetOf<PluginRegistry.RequestPermissionsResultListener>()

        fun newBinding(): ActivityPluginBinding =
            Proxy.newProxyInstance(
                ActivityPluginBinding::class.java.classLoader,
                arrayOf(ActivityPluginBinding::class.java),
            ) { _, method, args ->
                when (method.name) {
                    "addRequestPermissionsResultListener" -> {
                        registeredListeners.add(
                            args[0] as PluginRegistry.RequestPermissionsResultListener,
                        )
                        null
                    }
                    "removeRequestPermissionsResultListener" -> {
                        registeredListeners.remove(
                            args[0] as PluginRegistry.RequestPermissionsResultListener,
                        )
                        null
                    }
                    else -> null
                }
            } as ActivityPluginBinding

        val binding: ActivityPluginBinding = newBinding()

        var requestDispatches: Int = 0
        var lastRequestedPermissions: Array<String>? = null
        var lastRequestCode: Int = -1
        var requestThrow: Throwable? = null

        val handler = BluetoothPermissionsHandler(
            sdkIntProvider = { sdkInt },
            checkSelf = { perm ->
                if (granted.contains(perm)) {
                    PackageManager.PERMISSION_GRANTED
                } else {
                    PackageManager.PERMISSION_DENIED
                }
            },
            shouldShowRationale = { _, perm -> rationale.contains(perm) },
            requestFromBinding = { _, perms, code ->
                requestThrow?.let { throw it }
                requestDispatches++
                lastRequestedPermissions = perms
                lastRequestCode = code
            },
            wasRequestedBefore = { perm -> requestedHistory.contains(perm) },
            markRequested = { perm -> requestedHistory.add(perm) },
            clearRequested = { perm -> requestedHistory.remove(perm) },
        )
    }

    @Test
    fun requiredPermissions_splitsAtApi31() {
        assertContentEquals(
            arrayOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            ),
            BluetoothPermissionsHandler.requiredPermissions(31),
        )
        assertContentEquals(
            arrayOf(
                Manifest.permission.BLUETOOTH,
                Manifest.permission.ACCESS_FINE_LOCATION,
            ),
            BluetoothPermissionsHandler.requiredPermissions(30),
        )
    }

    @Test
    fun check_freshInstallReportsDeniedNotPermanentlyDenied() {
        val h = Harness(sdkInt = 34)
        h.handler.attach(h.binding)

        assertEquals(WireCodes.PERM_DENIED, h.handler.check())
    }

    @Test
    fun check_distinguishesDeniedWithRationaleFromPermanentlyDenied() {
        val h = Harness(
            sdkInt = 34,
            requestedHistory = mutableSetOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            ),
            rationale = mutableSetOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            ),
        )
        h.handler.attach(h.binding)
        assertEquals(WireCodes.PERM_DENIED, h.handler.check())

        h.rationale.remove(Manifest.permission.BLUETOOTH_CONNECT)
        assertEquals(WireCodes.PERM_PERMANENTLY_DENIED, h.handler.check())
    }

    @Test
    fun check_allGrantedReturnsPermGranted() {
        val h = Harness(
            sdkInt = 30,
            granted = mutableSetOf(
                Manifest.permission.BLUETOOTH,
                Manifest.permission.ACCESS_FINE_LOCATION,
            ),
        )
        assertEquals(WireCodes.PERM_GRANTED, h.handler.check())
    }

    @Test
    fun request_shortCircuitsWhenAlreadyGrantedWithoutTouchingActivity() {
        val h = Harness(
            sdkInt = 34,
            granted = mutableSetOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            ),
        )
        val result = RecordingResult()

        h.handler.request(result)

        assertEquals(0, h.requestDispatches)
        assertEquals(1, result.callCount)
        assertEquals(WireCodes.PERM_GRANTED, result.successValue)
    }

    @Test
    fun request_coalescesConcurrentCallsAndResolvesAfterOsCallback() {
        val h = Harness(
            sdkInt = 34,
            granted = mutableSetOf(Manifest.permission.BLUETOOTH_SCAN),
        )
        h.handler.attach(h.binding)

        val result1 = RecordingResult()
        val result2 = RecordingResult()

        h.handler.request(result1)
        h.handler.request(result2)

        assertEquals(1, h.requestDispatches)
        assertContentEquals(
            arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
            h.lastRequestedPermissions,
        )

        assertFalse(
            h.handler.onRequestPermissionsResult(
                9999,
                arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
                intArrayOf(PackageManager.PERMISSION_GRANTED),
            ),
        )

        h.granted.add(Manifest.permission.BLUETOOTH_CONNECT)
        assertTrue(
            h.handler.onRequestPermissionsResult(
                h.lastRequestCode,
                arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
                intArrayOf(PackageManager.PERMISSION_GRANTED),
            ),
        )

        assertEquals(WireCodes.PERM_GRANTED, result1.successValue)
        assertEquals(WireCodes.PERM_GRANTED, result2.successValue)
    }

    @Test
    fun request_survivesConfigChangeRotationAndReportsPermanentDenial() {
        val h = Harness(sdkInt = 34)
        h.handler.attach(h.binding)
        assertEquals(1, h.registeredListeners.size)

        val result = RecordingResult()
        h.handler.request(result)

        // Simulate screen rotation while the system permission dialog is open.
        h.handler.detachForConfigChanges()
        assertEquals(0, h.registeredListeners.size)
        h.handler.attach(h.newBinding())
        assertEquals(1, h.registeredListeners.size)

        // User denies with "Don't ask again" (rationale = false).
        assertTrue(
            h.handler.onRequestPermissionsResult(
                h.lastRequestCode,
                arrayOf(
                    Manifest.permission.BLUETOOTH_SCAN,
                    Manifest.permission.BLUETOOTH_CONNECT,
                ),
                intArrayOf(
                    PackageManager.PERMISSION_DENIED,
                    PackageManager.PERMISSION_DENIED,
                ),
            ),
        )

        assertEquals(WireCodes.PERM_PERMANENTLY_DENIED, result.successValue)
    }

    @Test
    fun request_interruptedEmptyGrantResultsDoesNotMarkPermanentDenial() {
        val h = Harness(sdkInt = 34)
        h.handler.attach(h.binding)

        val result = RecordingResult()
        h.handler.request(result)

        assertTrue(
            h.handler.onRequestPermissionsResult(
                h.lastRequestCode,
                emptyArray(),
                intArrayOf(),
            ),
        )

        assertEquals(WireCodes.PERM_DENIED, result.successValue)
        assertTrue(h.requestedHistory.isEmpty())
    }

    @Test
    fun check_afterGrantThenSettingsRevokeReportsDeniedNotPermanentlyDenied() {
        val h = Harness(
            sdkInt = 34,
            granted = mutableSetOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            ),
            requestedHistory = mutableSetOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            ),
        )
        h.handler.attach(h.binding)

        assertEquals(WireCodes.PERM_GRANTED, h.handler.check())

        // User revokes BLUETOOTH_CONNECT in system settings (or Auto Backup
        // restores the request-history file onto a fresh install).
        h.granted.remove(Manifest.permission.BLUETOOTH_CONNECT)

        assertEquals(WireCodes.PERM_DENIED, h.handler.check())
    }

    @Test
    fun request_rollsBackPendingResultIfRequestFromBindingThrows() {
        val h = Harness(sdkInt = 34)
        h.handler.attach(h.binding)
        h.requestThrow = IllegalStateException("boom")

        val result1 = RecordingResult()
        h.handler.request(result1)

        assertEquals(WireCodes.Reasons.PERMISSION_DENIED, result1.errorCode)
        assertEquals("boom", result1.errorMessage)
        assertEquals(0, h.requestDispatches)

        // Subsequent requests must not be wedged behind the failed attempt.
        h.requestThrow = null
        val result2 = RecordingResult()
        h.handler.request(result2)

        assertEquals(1, h.requestDispatches)
        h.granted.addAll(
            listOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            ),
        )
        assertTrue(
            h.handler.onRequestPermissionsResult(
                h.lastRequestCode,
                h.lastRequestedPermissions ?: emptyArray(),
                intArrayOf(
                    PackageManager.PERMISSION_GRANTED,
                    PackageManager.PERMISSION_GRANTED,
                ),
            ),
        )
        assertEquals(null, result2.errorCode)
        assertEquals(WireCodes.PERM_GRANTED, result2.successValue)
    }
}
