package com.tideo.autobrightness.platform.privilege

import android.os.IBinder
import java.lang.reflect.InvocationTargetException

internal object HdrFormatsBinder {
    private val ALL_HDR_TYPES = listOf(1, 2, 3, 4)

    fun setDisabled(disabled: Boolean, service: () -> Any = ::displayManager): String = failureName {
        val manager = service()
        val types = manager.javaClass.getMethod("setUserDisabledHdrTypes", IntArray::class.java)
        val allowed = manager.javaClass.getMethod("setAreUserDisabledHdrTypesAllowed", Boolean::class.javaPrimitiveType)
        if (disabled) {
            types.invoke(manager, ALL_HDR_TYPES.toIntArray())
            allowed.invoke(manager, false)
        } else {
            allowed.invoke(manager, true)
            types.invoke(manager, IntArray(0))
        }
    }

    private fun displayManager(): Any {
        val binder = Class.forName("android.os.ServiceManager")
            .getMethod("getService", String::class.java)
            .invoke(null, "display") as IBinder
        return checkNotNull(
            Class.forName("android.hardware.display.IDisplayManager\$Stub")
                .getMethod("asInterface", IBinder::class.java)
                .invoke(null, binder),
        )
    }
}

internal inline fun failureName(block: () -> Unit): String = try {
    block()
    ""
} catch (e: Throwable) {
    val cause = (e as? InvocationTargetException)?.targetException ?: e
    cause.javaClass.name.substringAfterLast('.')
}
