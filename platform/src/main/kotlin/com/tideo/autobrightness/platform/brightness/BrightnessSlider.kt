package com.tideo.autobrightness.platform.brightness

import android.content.Context
import android.hardware.display.DisplayManager
import android.view.Display

interface BrightnessSlider {
    fun percent(): Double
    fun setPercent(percent: Double)
}

class AndroidBrightnessSlider private constructor(private val manager: DisplayManager, private val call: Call) : BrightnessSlider {
    override fun percent(): Double = (call.get.invoke(manager, Display.DEFAULT_DISPLAY, call.unit) as Float).toDouble()

    override fun setPercent(percent: Double) {
        call.set.invoke(manager, Display.DEFAULT_DISPLAY, percent.toFloat(), call.unit)
    }

    private class Call(val unit: Int, val get: java.lang.reflect.Method, val set: java.lang.reflect.Method)

    companion object {
        private val call: Call? by lazy {
            runCatching {
                val int = Int::class.javaPrimitiveType
                val manager = DisplayManager::class.java
                Call(
                    unit = manager.getField("BRIGHTNESS_UNIT_PERCENTAGE").getInt(null),
                    get = manager.getMethod("getBrightness", int, int),
                    set = manager.getMethod("setBrightness", int, Float::class.javaPrimitiveType, int),
                )
            }.getOrNull()
        }

        val isAvailable: Boolean get() = call != null

        fun of(context: Context): BrightnessSlider? =
            call?.let { AndroidBrightnessSlider(context.getSystemService(DisplayManager::class.java), it) }
    }
}
