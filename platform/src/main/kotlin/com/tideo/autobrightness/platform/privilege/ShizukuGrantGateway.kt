package com.tideo.autobrightness.platform.privilege

import android.content.ComponentName
import android.content.Context
import android.content.ServiceConnection
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import rikka.shizuku.Shizuku
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

/**
 * Three-state Shizuku readiness, so the onboarding UI can tell *not installed* (offer ADB only) from
 * *installed but not running* (prompt the user to start the Shizuku app) from *running* (offer the
 * one-tap grant). `pingBinder()` alone collapses the first two into a single "unavailable".
 */
enum class ShizukuAvailability { RUNNING, INSTALLED_NOT_RUNNING, NOT_INSTALLED }

/** One-tap changes for Tideo's own package only; the privileged side picks the command (DA-031). */
enum class ShizukuGrant { WRITE_SECURE_SETTINGS, DUMP, USAGE_ACCESS, BATTERY_EXEMPTION, BATTERY_EXEMPTION_OFF }

/** D-024/D-032: one-time grants via a short-lived Shizuku user service (IShizukuUserService).
 * G3-F9: no-Location Wi-Fi SSID strategy separate (never used by brightness pipeline). */
object ShizukuGrantGateway {
    private const val REQUEST_CODE = 1001

    /** DB-005: a dismissed prompt gives no callback, so it needs a bound a reading user will not hit. */
    internal const val PROMPT_TIMEOUT_MS = 120_000L
    internal const val BIND_TIMEOUT_MS = 15_000L

    /** The Shizuku manager app package (Shizuku + the legacy Sui-less builds both use this id). */
    const val SHIZUKU_PACKAGE = "moe.shizuku.privileged.api"

    sealed interface Result {
        data object Success : Result
        data object Unavailable : Result
        data object PermissionDenied : Result
        data class Failed(val reason: String) : Result
    }

    internal interface Access {
        fun isRunning(): Boolean
        fun hasPermission(): Boolean

        /** Shows Shizuku's prompt; returns what stops listening for its answer. */
        fun askPermission(onAnswer: (Boolean) -> Unit): () -> Unit
        fun helper(context: Context): Helper
    }

    internal interface Helper {
        fun bind(connection: ServiceConnection)
        fun unbind(connection: ServiceConnection)
    }

    internal var access: Access = ShizukuAccess

    /** DB-005: one request at a time — all of them share [REQUEST_CODE]. */
    private val inFlight = AtomicBoolean(false)
    private val main = Handler(Looper.getMainLooper())

    fun isAvailable(): Boolean = access.isRunning()

    fun isInstalled(context: Context): Boolean = managerPackage(context) != null

    fun installedVersion(context: Context): String? = managerPackage(context)?.versionName

    private fun managerPackage(context: Context): PackageInfo? =
        runCatching { context.packageManager.getPackageInfo(SHIZUKU_PACKAGE, 0) }.getOrNull()

    /** Collapse the binder ping + install check into the three-state [ShizukuAvailability]. */
    fun availability(context: Context): ShizukuAvailability = when {
        isAvailable() -> ShizukuAvailability.RUNNING
        isInstalled(context) -> ShizukuAvailability.INSTALLED_NOT_RUNNING
        else -> ShizukuAvailability.NOT_INSTALLED
    }

    fun isUsable(): Boolean = isAvailable() && access.hasPermission()

    /** Asks the user to authorise Tideo in Shizuku and changes nothing else. [onResult] runs once, on the main thread. */
    fun requestAuthorization(onResult: (Result) -> Unit) = exclusive(onResult) { authorize(it) }

    /** Authorises Tideo first if needed, then applies [grant]. [onResult] runs once, on the main thread. */
    fun requestGrant(context: Context, grant: ShizukuGrant, onResult: (Result) -> Unit) = exclusive(onResult) { complete ->
        authorize { result ->
            if (result is Result.Success) bindAndGrant(context.applicationContext, grant, complete) else complete(result)
        }
    }

    private fun exclusive(onResult: (Result) -> Unit, flow: ((Result) -> Unit) -> Unit) {
        if (!inFlight.compareAndSet(false, true)) {
            onMain { onResult(Result.Failed("A Shizuku request is already in progress")) }
            return
        }
        flow { result ->
            inFlight.set(false)
            onMain { onResult(result) }
        }
    }

    private fun authorize(onResult: (Result) -> Unit) {
        if (!isAvailable()) return onResult(Result.Unavailable)
        if (access.hasPermission()) return onResult(Result.Success)
        var stopListening = {}
        val settle = once(PROMPT_TIMEOUT_MS, "Shizuku permission prompt timed out") {
            stopListening()
            onResult(it)
        }
        try {
            stopListening = access.askPermission { granted ->
                settle(if (granted) Result.Success else Result.PermissionDenied)
            }
        } catch (t: Throwable) {
            settle(failure(t))
        }
    }

    private fun bindAndGrant(appContext: Context, grant: ShizukuGrant, onResult: (Result) -> Unit) {
        val helper = access.helper(appContext)
        lateinit var connection: ServiceConnection
        var open = true
        val settle = once(BIND_TIMEOUT_MS, "user service timed out") {
            open = false
            runCatching { helper.unbind(connection) }
            onResult(it)
        }
        connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
                if (!open) return
                open = false
                thread(name = "shizuku-grant") {
                    settle(
                        try {
                            when {
                                binder == null || !binder.pingBinder() -> Result.Failed("user service binder unavailable")
                                IShizukuUserService.Stub.asInterface(binder).apply(grant) -> Result.Success
                                else -> Result.Failed("the command failed")
                            }
                        } catch (t: Throwable) {
                            failure(t)
                        },
                    )
                }
            }

            override fun onServiceDisconnected(name: ComponentName?) = settle(Result.Failed("user service disconnected"))
        }
        try {
            helper.bind(connection)
        } catch (_: Throwable) {
            settle(Result.Failed("user service bind failed"))
        }
    }

    private fun IShizukuUserService.apply(grant: ShizukuGrant): Boolean = when (grant) {
        ShizukuGrant.WRITE_SECURE_SETTINGS -> grantWriteSecureSettings()
        ShizukuGrant.DUMP -> grantDump()
        ShizukuGrant.USAGE_ACCESS -> allowUsageAccess()
        ShizukuGrant.BATTERY_EXEMPTION -> setBatteryExemption(true)
        ShizukuGrant.BATTERY_EXEMPTION_OFF -> setBatteryExemption(false)
    }

    private fun failure(t: Throwable) = Result.Failed(t.message ?: t.javaClass.simpleName)

    private fun once(timeoutMs: Long, timeoutReason: String, onEnd: (Result) -> Unit): (Result) -> Unit {
        val settled = AtomicBoolean(false)
        val expiry = Runnable { if (settled.compareAndSet(false, true)) onEnd(Result.Failed(timeoutReason)) }
        main.postDelayed(expiry, timeoutMs)
        return { result ->
            if (settled.compareAndSet(false, true)) {
                main.removeCallbacks(expiry)
                onMain { onEnd(result) }
            }
        }
    }

    private fun onMain(block: () -> Unit) {
        if (Looper.myLooper() == main.looper) block() else main.post(block)
    }

    // DF-017: untagged, Shizuku would share one connection between this helper and `:aab_shell`.
    private val requests = AtomicInteger()

    internal fun helperArgs(context: Context): Shizuku.UserServiceArgs = Shizuku.UserServiceArgs(
        ComponentName(context.packageName, ShizukuUserService::class.java.name),
    )
        .tag("aab_grant_${requests.incrementAndGet()}")
        .processNameSuffix("aab_grant")
        .debuggable(false)
        .daemon(false)
        .version(2)

    private object ShizukuAccess : Access {
        override fun isRunning(): Boolean = try {
            Shizuku.pingBinder()
        } catch (_: Throwable) {
            false
        }

        override fun hasPermission(): Boolean = try {
            Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
        } catch (_: Throwable) {
            false
        }

        override fun askPermission(onAnswer: (Boolean) -> Unit): () -> Unit {
            val listener = object : Shizuku.OnRequestPermissionResultListener {
                override fun onRequestPermissionResult(requestCode: Int, grantResult: Int) {
                    if (requestCode != REQUEST_CODE) return
                    Shizuku.removeRequestPermissionResultListener(this)
                    onAnswer(grantResult == PackageManager.PERMISSION_GRANTED)
                }
            }
            Shizuku.addRequestPermissionResultListener(listener)
            val stop: () -> Unit = { runCatching { Shizuku.removeRequestPermissionResultListener(listener) } }
            try {
                Shizuku.requestPermission(REQUEST_CODE)
            } catch (t: Throwable) {
                stop()
                throw t
            }
            return stop
        }

        override fun helper(context: Context) = object : Helper {
            private val args = helperArgs(context)
            override fun bind(connection: ServiceConnection) = Shizuku.bindUserService(args, connection)
            override fun unbind(connection: ServiceConnection) = Shizuku.unbindUserService(args, connection, true)
        }
    }
}
