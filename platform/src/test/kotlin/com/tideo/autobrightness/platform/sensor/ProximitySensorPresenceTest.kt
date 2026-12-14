package com.tideo.autobrightness.platform.sensor

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorManager
import androidx.test.core.app.ApplicationProvider
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.shadows.ShadowSensor
import kotlin.test.assertFalse
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class ProximitySensorPresenceTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    @Test
    fun absentWhereThePhoneHasNoProximitySensor() {
        assertFalse(hasProximitySensor(context))
    }

    @Test
    fun presentOnceThePhoneReportsOne() {
        val manager = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
        shadowOf(manager).addSensor(ShadowSensor.newInstance(Sensor.TYPE_PROXIMITY))
        assertTrue(hasProximitySensor(context))
    }
}
