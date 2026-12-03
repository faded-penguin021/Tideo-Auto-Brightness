package com.tideo.autobrightness.app.runtime

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map

enum class FlashVisibility { EVERYWHERE, INSIDE_TIDEO, OFF }

// DE-062: own store, as D-157's, so no profile, export, import or context baseline carries it.
class FlashPrefsStore(private val dataStore: DataStore<Preferences>) {
    val visibility: Flow<FlashVisibility> = dataStore.data
        .map { prefs -> FlashVisibility.entries.firstOrNull { it.name == prefs[VISIBILITY] } ?: FlashVisibility.EVERYWHERE }
        .distinctUntilChanged()

    suspend fun setVisibility(value: FlashVisibility) {
        dataStore.edit { it[VISIBILITY] = value.name }
    }

    private companion object {
        val VISIBILITY = stringPreferencesKey("flash_visibility")
    }
}
