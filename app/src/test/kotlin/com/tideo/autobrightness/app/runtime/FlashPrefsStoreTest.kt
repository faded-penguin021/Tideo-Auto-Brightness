package com.tideo.autobrightness.app.runtime

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals

class FlashPrefsStoreTest {

    private fun withStore(body: suspend (FlashPrefsStore, DataStore<Preferences>) -> Unit) {
        val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
        val file = File.createTempFile("flash_prefs_test", ".preferences_pb").apply { delete() }
        val dataStore = PreferenceDataStoreFactory.create(scope = scope) { file }
        try {
            runBlocking { body(FlashPrefsStore(dataStore), dataStore) }
        } finally {
            scope.cancel()
            file.delete()
        }
    }

    @Test fun `a missing value reads as On`() = withStore { store, _ ->
        assertEquals(FlashVisibility.EVERYWHERE, store.visibility.first())
    }

    @Test fun `each state round-trips`() = withStore { store, _ ->
        for (state in FlashVisibility.entries) {
            store.setVisibility(state)
            assertEquals(state, store.visibility.first())
        }
    }

    @Test fun `an unrecognised stored value reads as On`() = withStore { store, dataStore ->
        dataStore.edit { it[stringPreferencesKey("flash_visibility")] = "SOMETIMES" }
        assertEquals(FlashVisibility.EVERYWHERE, store.visibility.first())
    }
}
