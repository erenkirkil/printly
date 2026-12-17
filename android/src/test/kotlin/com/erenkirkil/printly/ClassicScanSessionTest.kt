package com.erenkirkil.printly

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.content.Intent
import androidx.core.content.ContextCompat
import com.erenkirkil.printly.scan.ClassicScanSession
import com.erenkirkil.printly.util.WireCodes
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

internal class ClassicScanSessionTest {

    private class Harness {
        val bondedSeed = mutableListOf<Map<String, Any?>>()
        val emitted = mutableListOf<Map<String, Any?>>()

        var registeredActions: List<String>? = null
        var registeredFlags: Int? = null
        var registeredCallback: ((String?, Intent?) -> Unit)? = null
        var unregisterCount: Int = 0
        var discovering: Boolean = false
        var startDiscoveryCalls: Int = 0
        var cancelDiscoveryCalls: Int = 0
        var nextDecodedDevice: Map<String, Any?>? = null

        private val receiverToken = Any()

        val session = ClassicScanSession(
            onDevice = { emitted.add(it) },
            seedBonded = { bondedSeed.toList() },
            registerActions = { actions, flags, callback ->
                registeredActions = actions
                registeredFlags = flags
                registeredCallback = callback
                receiverToken
            },
            unregisterToken = { token ->
                assertEquals(receiverToken, token)
                unregisterCount++
            },
            isDiscovering = { discovering },
            startDiscovery = {
                discovering = true
                startDiscoveryCalls++
            },
            cancelDiscovery = {
                discovering = false
                cancelDiscoveryCalls++
            },
            decodeFoundIntent = { nextDecodedDevice },
        )
    }

    @Test
    fun start_registersReceiverAsExportedForBluetoothProcessPackageBroadcasts() {
        val h = Harness()

        h.session.start(inquire = true)

        assertContentEquals(
            listOf(
                BluetoothDevice.ACTION_FOUND,
                BluetoothAdapter.ACTION_DISCOVERY_FINISHED,
            ),
            h.registeredActions,
        )
        assertEquals(ContextCompat.RECEIVER_EXPORTED, h.registeredFlags)
        assertEquals(1, h.startDiscoveryCalls)
    }

    @Test
    fun start_withInquireFalseSeedsBondedDevicesWithoutRegisteringReceiver() {
        val h = Harness()
        val seeded = mapOf<String, Any?>(
            WireCodes.Keys.ADDRESS to "04:7F:0E:A0:3C:B1",
            WireCodes.Keys.TYPE to WireCodes.TYPE_CLASSIC,
            WireCodes.Keys.NAME to "PTP-II",
            WireCodes.Keys.IS_BONDED to true,
            WireCodes.Keys.SEEN_IN_SCAN to false,
        )
        h.bondedSeed.add(seeded)

        h.session.start(inquire = false)

        assertNull(h.registeredFlags)
        assertEquals(0, h.startDiscoveryCalls)
        assertEquals(listOf(seeded), h.emitted)
    }

    @Test
    fun discoveryFinished_reArmsUntilStoppedAndDropsLateEventsAfterStop() {
        val h = Harness()
        h.session.start(inquire = true)
        val callback = assertNotNull(h.registeredCallback)

        callback(BluetoothAdapter.ACTION_DISCOVERY_FINISHED, null)
        assertEquals(2, h.startDiscoveryCalls)

        h.session.stop()
        assertEquals(1, h.unregisterCount)
        assertEquals(1, h.cancelDiscoveryCalls)

        // Fence: late broadcasts queued before unregister must not re-arm or emit.
        h.nextDecodedDevice = mapOf(
            WireCodes.Keys.ADDRESS to "04:7F:0E:A0:3C:B1",
            WireCodes.Keys.TYPE to WireCodes.TYPE_CLASSIC,
            WireCodes.Keys.NAME to "PTP-II",
            WireCodes.Keys.SEEN_IN_SCAN to true,
        )
        callback(BluetoothAdapter.ACTION_DISCOVERY_FINISHED, null)
        assertEquals(2, h.startDiscoveryCalls)
        assertEquals(0, h.emitted.size)
    }
}
