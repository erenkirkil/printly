package com.erenkirkil.printly.scan

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import androidx.core.content.ContextCompat
import com.erenkirkil.printly.util.WireCodes

/**
 * Drives a Classic (BR/EDR) discovery cycle. `BluetoothAdapter.startDiscovery`
 * auto-stops after ~12 s, so the session re-arms itself on
 * `ACTION_DISCOVERY_FINISHED` until [stop] is called — otherwise a printer
 * powered on (or brought into range) a few seconds late would never appear even
 * though the UI still says it is scanning.
 *
 * Bonded devices are emitted eagerly on start so users see already-paired
 * printers immediately, without waiting for a fresh inquiry response.
 */
internal class ClassicScanSession internal constructor(
    private val onDevice: (Map<String, Any?>) -> Unit,
    private val seedBonded: () -> List<Map<String, Any?>>,
    private val registerActions: (
        actions: List<String>,
        flags: Int,
        onReceive: (action: String?, intent: Intent?) -> Unit,
    ) -> Any,
    private val unregisterToken: (Any) -> Unit,
    private val isDiscovering: () -> Boolean,
    private val startDiscovery: () -> Unit,
    private val cancelDiscovery: () -> Unit,
    private val decodeFoundIntent: (Intent) -> Map<String, Any?>?,
) {
    @SuppressLint("MissingPermission")
    constructor(
        appContext: Context,
        adapter: BluetoothAdapter,
        onDevice: (Map<String, Any?>) -> Unit,
    ) : this(
        onDevice = onDevice,
        seedBonded = {
            try {
                adapter.bondedDevices?.map { encodeDevice(it, null, seenInScan = false) }
                    ?: emptyList()
            } catch (_: SecurityException) {
                // BLUETOOTH_CONNECT missing — skip bonded seed.
                emptyList()
            }
        },
        registerActions = { actions, flags, callback ->
            val r = object : BroadcastReceiver() {
                override fun onReceive(ctx: Context, intent: Intent) {
                    callback(intent.action, intent)
                }
            }
            val filter = IntentFilter().apply {
                actions.forEach(::addAction)
            }
            ContextCompat.registerReceiver(appContext, r, filter, flags)
            r
        },
        unregisterToken = { token ->
            try {
                appContext.unregisterReceiver(token as BroadcastReceiver)
            } catch (_: IllegalArgumentException) {}
        },
        isDiscovering = {
            try { adapter.isDiscovering } catch (_: SecurityException) { false }
        },
        startDiscovery = {
            try { adapter.startDiscovery() } catch (_: SecurityException) {}
        },
        cancelDiscovery = {
            try { adapter.cancelDiscovery() } catch (_: SecurityException) {}
        },
        decodeFoundIntent = ::decodeFound,
    )

    private var receiverToken: Any? = null

    /**
     * Starts discovery. When [inquire] is false only the bonded devices are
     * seeded and no inquiry is run — used while a connection is open, because
     * Classic inquiry monopolises the radio and can stall/drop an active link.
     */
    fun start(inquire: Boolean = true) {
        if (receiverToken != null) return

        seedBonded().forEach(onDevice)
        if (!inquire) return

        // RECEIVER_EXPORTED is mandatory on Android 14+ (API 34+): the system
        // Bluetooth process (`com.android.bluetooth`, UID 1002 — distinct from
        // `system_server` UID 1000) sends `ACTION_FOUND` as an explicit
        // package-targeted broadcast (`intent.setPackage(consumerPkg)`). Under
        // `RECEIVER_NOT_EXPORTED`, `BroadcastSkipPolicy` drops every
        // package-targeted cross-UID broadcast at enqueue with "Exported
        // Denial", making unpaired Classic printers invisible and preventing
        // dual-mode printers from merging `classic+ble`. Safe because both
        // `ACTION_FOUND` and `ACTION_DISCOVERY_FINISHED` are platform
        // `<protected-broadcast>` actions that third-party apps cannot send.
        receiverToken = registerActions(
            listOf(
                BluetoothDevice.ACTION_FOUND,
                BluetoothAdapter.ACTION_DISCOVERY_FINISHED,
            ),
            ContextCompat.RECEIVER_EXPORTED,
        ) { action, intent ->
            when (action) {
                BluetoothDevice.ACTION_FOUND -> {
                    if (receiverToken != null && intent != null) {
                        decodeFoundIntent(intent)?.let(onDevice)
                    }
                }
                BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> reArm()
            }
        }

        if (isDiscovering()) {
            cancelDiscovery()
        }
        startDiscovery()
    }

    private fun reArm() {
        // Discovery ended on its own; restart it unless we've been stopped so
        // late-appearing devices keep surfacing for the whole scan window.
        if (receiverToken == null) return
        startDiscovery()
    }

    fun stop() {
        receiverToken?.let(unregisterToken)
        receiverToken = null
        if (isDiscovering()) {
            cancelDiscovery()
        }
    }

    internal companion object {
        @SuppressLint("MissingPermission")
        private fun decodeFound(intent: Intent): Map<String, Any?>? {
            val device: BluetoothDevice? =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(
                        BluetoothDevice.EXTRA_DEVICE,
                        BluetoothDevice::class.java,
                    )
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                }
            val rssi: Int? = intent.getShortExtra(
                BluetoothDevice.EXTRA_RSSI,
                Short.MIN_VALUE,
            ).takeIf { it != Short.MIN_VALUE }?.toInt()
            return device?.let { encodeDevice(it, rssi, seenInScan = true) }
        }

        @SuppressLint("MissingPermission")
        private fun encodeDevice(
            device: BluetoothDevice,
            rssi: Int?,
            seenInScan: Boolean,
        ): Map<String, Any?> {
            val name: String? = try { device.name } catch (_: SecurityException) { null }
            val bonded: Boolean = try {
                device.bondState == BluetoothDevice.BOND_BONDED
            } catch (_: SecurityException) { false }
            return buildMap {
                put(WireCodes.Keys.ADDRESS, device.address)
                put(WireCodes.Keys.TYPE, WireCodes.TYPE_CLASSIC)
                if (name != null) put(WireCodes.Keys.NAME, name)
                if (rssi != null) put(WireCodes.Keys.RSSI, rssi)
                put(WireCodes.Keys.IS_BONDED, bonded)
                put(WireCodes.Keys.SEEN_IN_SCAN, seenInScan)
            }
        }
    }
}
