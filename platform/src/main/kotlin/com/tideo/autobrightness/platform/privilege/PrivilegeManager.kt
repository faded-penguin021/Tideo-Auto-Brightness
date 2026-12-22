package com.tideo.autobrightness.platform.privilege

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import com.tideo.autobrightness.platform.context.hasUsageStatsAccess
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.TimeUnit

// Tasker: task378 _DetectPrivilege — first-hit probe: WRITE_SECURE → WRITE_SETTINGS → NONE.
enum class Tier { NONE, BASIC, ELEVATED }

interface PrivilegeManager {
    fun currentTier(): Tier
    fun tierFlow(): StateFlow<Tier>
    fun refresh()
    /** The ADB `pm grant` command — ALWAYS offered (the no-companion-app grant channel). */
    fun adbGrantInstruction(): String
    /** ADB `pm grant` for DUMP permission (D-130): no-Location SSID path. */
    fun dumpGrantInstruction(): String
    fun tryGrantViaRoot(): Boolean
    fun rootAvailable(): Boolean = false
    fun shizukuUsable(): Boolean = false
    /** Three-state Shizuku readiness: RUNNING (one-tap grant), INSTALLED_NOT_RUNNING (start app), NOT_INSTALLED (hide). */
    fun shizukuAvailability(): ShizukuAvailability
    /** Have the user authorise Tideo in Shizuku, granting nothing else (DE-017). */
    fun requestShizukuAuthorization(onResult: (ShizukuGrantGateway.Result) -> Unit)
    /** Authorise if needed, apply [grant], refresh the tier; Success only once [isInEffect] agrees. */
    fun requestShizukuGrant(grant: ShizukuGrant, onResult: (ShizukuGrantGateway.Result) -> Unit)
    /** Whether Android reports [grant] as in effect now, whoever made the change. */
    fun isInEffect(grant: ShizukuGrant): Boolean
    /** Intent for the BASIC grant: system "Modify system settings" screen for this app. */
    fun writeSettingsIntent(): Intent
}

class AndroidPrivilegeManager(private val context: Context) : PrivilegeManager {
    private val _tierFlow = MutableStateFlow(detectTier())

    private fun detectTier(): Tier {
        if (holds(Manifest.permission.WRITE_SECURE_SETTINGS)) return Tier.ELEVATED
        if (Settings.System.canWrite(context)) return Tier.BASIC
        return Tier.NONE
    }

    override fun currentTier(): Tier = _tierFlow.value

    override fun tierFlow(): StateFlow<Tier> = _tierFlow.asStateFlow()

    override fun refresh() {
        _tierFlow.value = detectTier()
    }

    override fun writeSettingsIntent(): Intent =
        Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:${context.packageName}"))

    override fun adbGrantInstruction(): String =
        "adb shell pm grant ${context.packageName} android.permission.WRITE_SECURE_SETTINGS"

    override fun dumpGrantInstruction(): String =
        "adb shell pm grant ${context.packageName} android.permission.DUMP"

    override fun tryGrantViaRoot(): Boolean = try {
        val process = Runtime.getRuntime().exec(
            arrayOf("su", "-c", "pm grant ${context.packageName} android.permission.WRITE_SECURE_SETTINGS")
        )
        process.outputStream.close()
        if (!process.waitFor(ROOT_TIMEOUT_SECONDS, TimeUnit.SECONDS)) {
            process.destroyForcibly()
            false
        } else if (process.exitValue() == 0) {
            refresh()
            currentTier() >= Tier.ELEVATED
        } else false
    } catch (_: Exception) {
        false
    }

    override fun rootAvailable(): Boolean = try {
        val process = Runtime.getRuntime().exec(arrayOf("su", "-c", "id"))
        process.outputStream.close()
        if (!process.waitFor(ROOT_TIMEOUT_SECONDS, TimeUnit.SECONDS)) {
            process.destroyForcibly()
            false
        } else {
            process.exitValue() == 0
        }
    } catch (_: Exception) {
        false
    }

    override fun shizukuAvailability(): ShizukuAvailability = ShizukuGrantGateway.availability(context)

    override fun shizukuUsable(): Boolean = ShizukuGrantGateway.isUsable()

    override fun requestShizukuAuthorization(onResult: (ShizukuGrantGateway.Result) -> Unit) =
        ShizukuGrantGateway.requestAuthorization(onResult)

    // S11 (D-032): Shizuku grant via bound user service. DF-017: a command's exit 0 is not proof.
    override fun requestShizukuGrant(grant: ShizukuGrant, onResult: (ShizukuGrantGateway.Result) -> Unit) {
        ShizukuGrantGateway.requestGrant(context, grant) { result ->
            refresh()
            val ineffective = result is ShizukuGrantGateway.Result.Success && !isInEffect(grant)
            onResult(if (ineffective) ShizukuGrantGateway.Result.Failed("Android did not apply the change") else result)
        }
    }

    override fun isInEffect(grant: ShizukuGrant): Boolean = when (grant) {
        ShizukuGrant.WRITE_SECURE_SETTINGS -> holds(Manifest.permission.WRITE_SECURE_SETTINGS)
        ShizukuGrant.DUMP -> holds(Manifest.permission.DUMP)
        ShizukuGrant.USAGE_ACCESS -> hasUsageStatsAccess(context)
        ShizukuGrant.BATTERY_EXEMPTION -> isBatteryExempt()
        ShizukuGrant.BATTERY_EXEMPTION_OFF -> !isBatteryExempt()
    }

    private fun holds(permission: String): Boolean =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun isBatteryExempt(): Boolean =
        context.getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(context.packageName)

    private companion object {
        const val ROOT_TIMEOUT_SECONDS = 15L
    }
}
