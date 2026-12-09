package com.tideo.autobrightness.app.runtime

import com.tideo.autobrightness.platform.sensor.ProximitySensorSource
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.withIndex

class SwitchedProximitySource(
    private val source: ProximitySensorSource,
    private val enabled: Flow<Boolean>,
    private val onFlip: () -> Unit,
) : ProximitySensorSource {
    @OptIn(ExperimentalCoroutinesApi::class)
    override fun near(): Flow<Boolean> = enabled.distinctUntilChanged().withIndex().flatMapLatest { (i, on) ->
        val flipped = i > 0
        if (on) {
            source.near().onStart { if (flipped) onFlip() }
        } else {
            flow {
                emit(false)
                if (flipped) onFlip()
            }
        }
    }
}
