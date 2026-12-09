package com.tideo.autobrightness.app.control

import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** D-157: the opt-in gate for the external intent-control surface must default OFF and round-trip. */
class ControlPrefsStoreTest {

    /** Fresh store on a unique temp file per test; the scope is cancelled after the block. */
    private fun withStore(body: suspend (ControlPrefsStore) -> Unit) {
        val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
        val file = File.createTempFile("control_prefs_test", ".preferences_pb").apply { delete() }
        val dataStore = PreferenceDataStoreFactory.create(scope = scope) { file }
        try {
            runBlocking { body(ControlPrefsStore(dataStore)) }
        } finally {
            scope.cancel()
            file.delete()
        }
    }

    @Test
    fun defaultsToDisabled() = withStore { store ->
        assertFalse(
            store.externalControlEnabled.first(),
            "external control must default OFF (opt-in, D-156 security posture)",
        )
    }

    @Test
    fun enableRoundTrips() = withStore { store ->
        store.setExternalControlEnabled(true)
        assertTrue(store.externalControlEnabled.first())
        store.setExternalControlEnabled(false)
        assertFalse(store.externalControlEnabled.first(), "opt-out must revert to disabled")
    }

    // D-172: the force-dark opt-in shares the store and the same default-OFF/round-trip contract.

    @Test
    fun forceDarkDefaultsToDisabled() = withStore { store ->
        assertFalse(store.forceDarkEnabled.first(), "force dark must default OFF (opt-in)")
    }

    @Test
    fun forceDarkRoundTrips() = withStore { store ->
        store.setForceDarkEnabled(true)
        assertTrue(store.forceDarkEnabled.first())
        store.setForceDarkEnabled(false)
        assertFalse(store.forceDarkEnabled.first(), "opt-out must revert to disabled")
    }

    @Test
    fun proximityDefaultsToEnabled() = withStore { store ->
        assertTrue(store.proximityEnabled.first(), "the proximity switch must default ON")
    }

    @Test
    fun proximityRoundTrips() = withStore { store ->
        store.setProximityEnabled(false)
        assertFalse(store.proximityEnabled.first())
        store.setProximityEnabled(true)
        assertTrue(store.proximityEnabled.first(), "switching back on must persist")
    }
}
