package com.tideo.autobrightness.platform.privilege

import android.app.ActivityManager
import android.content.Context
import android.os.Binder
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.Parcel
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Proxy

internal class ForegroundTaskWatcher(
    looper: Looper,
    private val frontPackage: () -> String?,
    private val register: (IBinder) -> Unit,
    private val unregister: (IBinder) -> Unit,
) {
    private val handler = Handler(looper)
    private val report = Runnable { report() }
    private var callback: IForegroundAppCallback? = null
    private var reported: String? = null

    // DF-027: transaction codes differ by build, so any task event only prompts a fresh look.
    private val events = object : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            if (code !in FIRST_CALL_TRANSACTION..LAST_CALL_TRANSACTION) return super.onTransact(code, data, reply, flags)
            if (!handler.hasCallbacks(report)) handler.postDelayed(report, COALESCE_MS)
            return true
        }
    }

    @Synchronized
    fun watch(newCallback: IForegroundAppCallback): String = try {
        frontPackage()
        if (callback == null) register(events)
        callback = newCallback
        reported = null
        handler.post(report)
        ""
    } catch (e: Throwable) {
        val cause = (e as? InvocationTargetException)?.targetException ?: e
        cause.javaClass.name.substringAfterLast('.')
    }

    @Synchronized
    fun unwatch(oldCallback: IForegroundAppCallback) {
        if (callback?.asBinder() != oldCallback.asBinder()) return
        callback = null
        handler.removeCallbacks(report)
        runCatching { unregister(events) }
    }

    @Synchronized
    private fun report() {
        val target = callback ?: return
        val front = runCatching(frontPackage).getOrNull() ?: return
        if (front == reported || front == SYSTEM_UI_PACKAGE) return
        reported = front
        runCatching { target.onForegroundPackage(front) }.onFailure { unwatch(target) }
    }

    companion object {
        const val COALESCE_MS = 100L

        fun forSystem(context: Context): ForegroundTaskWatcher {
            val activityManager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            return ForegroundTaskWatcher(
                looper = HandlerThread("aab-front-app").apply { start() }.looper,
                frontPackage = { frontPackage(activityManager) },
                register = { callTaskManager("registerTaskStackListener", it) },
                unregister = { callTaskManager("unregisterTaskStackListener", it) },
            )
        }

        @Suppress("DEPRECATION")
        private fun frontPackage(activityManager: ActivityManager): String? =
            activityManager.getRunningTasks(1).firstOrNull()?.topActivity?.packageName

        private fun callTaskManager(method: String, events: IBinder) {
            val listenerType = Class.forName("android.app.ITaskStackListener")
            val listener = Proxy.newProxyInstance(ForegroundTaskWatcher::class.java.classLoader, arrayOf(listenerType)) { _, called, _ ->
                if (called.name == "asBinder") events else null
            }
            val service = Class.forName("android.app.ActivityTaskManager").getMethod("getService").invoke(null)
            Class.forName("android.app.IActivityTaskManager").getMethod(method, listenerType).invoke(service, listener)
        }
    }
}

const val SYSTEM_UI_PACKAGE = "com.android.systemui"
