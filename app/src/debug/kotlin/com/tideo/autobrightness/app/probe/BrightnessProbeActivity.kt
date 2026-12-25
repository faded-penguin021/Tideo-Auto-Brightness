package com.tideo.autobrightness.app.probe

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.hardware.display.DisplayManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.Display
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.lifecycle.lifecycleScope
import com.tideo.autobrightness.BuildConfig
import com.tideo.autobrightness.app.runtime.LiveRuntimeState
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class BrightnessProbeActivity : ComponentActivity() {
    private lateinit var output: TextView
    private lateinit var start: Button
    private lateinit var copy: Button
    private var probe: Job? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val pad = (16 * resources.displayMetrics.density).toInt()
        output = TextView(this).apply { text = INTRO; textSize = 15f; setTextIsSelectable(true) }
        start = Button(this).apply { text = "Start test"; setOnClickListener { startProbe() } }
        copy = Button(this).apply {
            text = "Copy report"
            isEnabled = false
            setOnClickListener {
                getSystemService(ClipboardManager::class.java)
                    .setPrimaryClip(ClipData.newPlainText("Brightness test", output.text))
            }
        }
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(pad, pad, pad, pad)
            listOf(output, start, copy).forEach(::addView)
        }
        setContentView(ScrollView(this).apply { fitsSystemWindows = true; addView(column) })
    }

    override fun onStop() {
        probe?.cancel()
        super.onStop()
    }

    private fun startProbe() {
        val blocker = blocker()
        if (blocker != null) {
            output.text = blocker
            copy.isEnabled = true
            return
        }
        start.isEnabled = false
        copy.isEnabled = false
        output.text = RUNNING
        probe = lifecycleScope.launch {
            val report = try {
                withContext(Dispatchers.IO) { BrightnessProbe(AndroidProbeDisplay(applicationContext), ::delay).run() }
            } catch (stopped: CancellationException) {
                output.text = STOPPED
                start.isEnabled = true
                throw stopped
            } catch (error: Exception) {
                "RESULT: the test stopped: $error"
            }
            output.text = "$report\n${device()}"
            start.isEnabled = true
            copy.isEnabled = true
        }
    }

    private fun blocker(): String? {
        if (!AndroidProbeDisplay.available()) return "RESULT: this Android version lacks the call.\n${device()}"
        if (!Settings.System.canWrite(this)) {
            startActivity(Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:$packageName")))
            return "Allow \"Modify system settings\" for Tideo brightness test, come back, and tap Start test again."
        }
        val mode = Settings.System.getInt(contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE, 0)
        return when {
            LiveRuntimeState.serviceRunning.value -> "Turn off Tideo's service in this test app first."
            mode != Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL -> "Turn off Android's Adaptive brightness first."
            else -> null
        }
    }

    private fun device(): String {
        val full = if (Build.VERSION.SDK_INT >= 36) Build.VERSION.SDK_INT_FULL else Build.VERSION.SDK_INT
        return "${Build.MODEL}, ${Build.DISPLAY}, SDK $full, Tideo ${BuildConfig.VERSION_NAME}"
    }

    private companion object {
        const val INTRO = "This checks whether Tideo can set brightness levels between 1 and 2.\n\n" +
            "First turn off every running Tideo and Android's Adaptive brightness. " +
            "The screen gets very dark for about 15 seconds, then goes back to how it was."
        const val RUNNING = "Running, about 15 seconds. Please stay on this screen."
        const val STOPPED = "Stopped, and the brightness was put back. Stay on this screen while the test runs."
    }
}

class AndroidProbeDisplay(private val context: Context) : ProbeDisplay {
    private val manager = context.getSystemService(DisplayManager::class.java)

    override fun setting() = Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS)

    override fun putSetting(value: Int) {
        check(Settings.System.putInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS, value)) { "refused" }
    }

    override fun percent() = GET!!.invoke(manager, Display.DEFAULT_DISPLAY, UNIT) as Float

    override fun setPercent(value: Float) {
        SET!!.invoke(manager, Display.DEFAULT_DISPLAY, value, UNIT)
    }

    companion object {
        private val INT = Int::class.javaPrimitiveType
        private val FLOAT = Float::class.javaPrimitiveType
        private val UNIT = runCatching {
            DisplayManager::class.java.getField("BRIGHTNESS_UNIT_PERCENTAGE").getInt(null)
        }.getOrNull()
        private val GET = runCatching { DisplayManager::class.java.getMethod("getBrightness", INT, INT) }.getOrNull()
        private val SET = runCatching { DisplayManager::class.java.getMethod("setBrightness", INT, FLOAT, INT) }.getOrNull()

        fun available() = UNIT != null && GET != null && SET != null
    }
}
