package com.tideo.autobrightness.platform.privilege

import org.junit.Test
import kotlin.test.assertEquals

class HdrFormatsBinderTest {
    class Android17DisplayService(var types: List<Int> = emptyList(), var allowed: Boolean = true) {
        var onDisplay = if (allowed) emptyList() else types

        fun setUserDisabledHdrTypes(disabled: IntArray) {
            if (disabled.toList() == types) return
            types = disabled.toList()
            if (!allowed) onDisplay = types
        }

        fun setAreUserDisabledHdrTypesAllowed(now: Boolean) {
            if (now == allowed) return
            allowed = now
            if (types.isEmpty()) return
            onDisplay = if (allowed) emptyList() else types
        }
    }

    class NoAllowedSwitch {
        var touched = false
        fun setUserDisabledHdrTypes(@Suppress("UNUSED_PARAMETER") disabled: IntArray) {
            touched = true
        }
    }

    class Refusing {
        fun setUserDisabledHdrTypes(@Suppress("UNUSED_PARAMETER") disabled: IntArray): Unit = throw SecurityException("no")
        fun setAreUserDisabledHdrTypesAllowed(@Suppress("UNUSED_PARAMETER") now: Boolean) = Unit
    }

    @Test
    fun disabling_reachesTheDisplay_andClearingTakesItBack() {
        val service = Android17DisplayService()
        assertEquals("", HdrFormatsBinder.setDisabled(true) { service })
        assertEquals(listOf(1, 2, 3, 4), service.onDisplay)
        assertEquals("", HdrFormatsBinder.setDisabled(false) { service })
        assertEquals(emptyList(), service.onDisplay)
        assertEquals(true to emptyList<Int>(), service.allowed to service.types)
    }

    @Test
    fun eitherWay_worksFromAnyStateTheServiceWasLeftIn() {
        for (types in listOf(emptyList(), listOf(1, 2), listOf(1, 2, 3, 4))) for (allowed in listOf(true, false)) {
            val on = Android17DisplayService(types, allowed)
            HdrFormatsBinder.setDisabled(true) { on }
            assertEquals(listOf(1, 2, 3, 4), on.onDisplay, "disable from $types, allowed=$allowed")
            val off = Android17DisplayService(types, allowed)
            HdrFormatsBinder.setDisabled(false) { off }
            assertEquals(emptyList(), off.onDisplay, "clear from $types, allowed=$allowed")
        }
    }

    @Test
    fun aMissingMethod_isNamed_andNothingIsHalfApplied() {
        val service = NoAllowedSwitch()
        assertEquals("NoSuchMethodException", HdrFormatsBinder.setDisabled(true) { service })
        assertEquals(false, service.touched)
    }

    @Test
    fun aRefusal_isNamedByItsOwnClass_notTheReflectionWrapper() {
        assertEquals("SecurityException", HdrFormatsBinder.setDisabled(true) { Refusing() })
    }
}
