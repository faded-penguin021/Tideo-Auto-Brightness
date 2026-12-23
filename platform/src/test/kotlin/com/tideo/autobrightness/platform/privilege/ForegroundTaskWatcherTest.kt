package com.tideo.autobrightness.platform.privilege

import android.os.Binder
import android.os.IBinder
import android.os.Looper
import android.os.Parcel
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import java.lang.reflect.InvocationTargetException
import java.time.Duration
import kotlin.test.assertEquals
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
class ForegroundTaskWatcherTest {
    private val looper = Looper.getMainLooper()
    private var front: () -> String? = { "com.example.reader" }
    private var looks = 0
    private val registered = mutableListOf<IBinder>()
    private var registerFailure: Exception? = null
    private val watcher = ForegroundTaskWatcher(
        looper = looper,
        frontPackage = { looks++; front() },
        register = { binder -> registerFailure?.let { throw it }; registered += binder },
        unregister = { registered -= it },
    )

    private class Callback : IForegroundAppCallback.Stub() {
        val seen = mutableListOf<String>()
        override fun onForegroundPackage(packageName: String) {
            seen += packageName
        }
    }

    private fun taskEvent(code: Int = Binder.FIRST_CALL_TRANSACTION + 7) {
        val data = Parcel.obtain()
        assertTrue(registered.single().transact(code, data, null, Binder.FLAG_ONEWAY))
        data.recycle()
    }

    private fun settle() = shadowOf(looper).idleFor(Duration.ofMillis(ForegroundTaskWatcher.COALESCE_MS))

    @Test
    fun watch_reportsTheAppAlreadyInFront_thenEachChange() {
        val callback = Callback()
        assertEquals("", watcher.watch(callback))
        settle()
        front = { "com.example.video" }
        taskEvent()
        settle()
        assertEquals(listOf("com.example.reader", "com.example.video"), callback.seen)
    }

    @Test
    fun aBurstOfEvents_ofAnyKind_isOneLook_andAnUnchangedAppIsNotRepeated() {
        val callback = Callback()
        watcher.watch(callback)
        settle()
        val before = looks
        for (code in 1..20) taskEvent(code)
        settle()
        assertEquals(1, looks - before)
        assertEquals(listOf("com.example.reader"), callback.seen)
    }

    @Test
    fun systemUi_orNoTask_keepsTheLastApp() {
        val callback = Callback()
        watcher.watch(callback)
        settle()
        for (blank in listOf(SYSTEM_UI_PACKAGE, null)) {
            front = { blank }
            taskEvent()
            settle()
        }
        front = { "com.example.reader" }
        taskEvent()
        settle()
        assertEquals(listOf("com.example.reader"), callback.seen)
    }

    @Test
    fun unwatch_unregisters_butALateOneForAReplacedCallbackDoesNot() {
        val old = Callback()
        val new = Callback()
        watcher.watch(old)
        watcher.watch(new)
        watcher.unwatch(old)
        settle()
        assertEquals(listOf("com.example.reader"), new.seen)
        assertEquals(1, registered.size)
        assertTrue(old.seen.isEmpty())
        watcher.unwatch(new)
        assertTrue(registered.isEmpty())
    }

    @Test
    fun aCallbackThatCannotBeReached_stopsTheListening() {
        watcher.watch(object : IForegroundAppCallback.Stub() {
            override fun onForegroundPackage(packageName: String) = throw IllegalStateException("gone")
        })
        settle()
        assertTrue(registered.isEmpty())
    }

    @Test
    fun aFailure_isNamedByItsCause_andLeavesNothingWatching() {
        registerFailure = InvocationTargetException(SecurityException("private detail"))
        assertEquals("SecurityException", watcher.watch(Callback()))
        registerFailure = null
        front = { throw IllegalStateException("private detail") }
        assertEquals("IllegalStateException", watcher.watch(Callback()))
        assertTrue(registered.isEmpty())
        front = { "com.example.reader" }
        assertEquals("", watcher.watch(Callback()))
        assertEquals(1, registered.size)
    }
}
