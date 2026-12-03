package com.tideo.autobrightness.app.runtime

import android.content.Context
import android.widget.Toast
import androidx.annotation.VisibleForTesting
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

// Process-wide flash channel (S12.7e): cancel-previous + system-wide presenter (G2R-F50/F51/F52).
object AabFlash {

    /** A global flash surface — implemented by the AccessibilityService overlay. */
    interface Presenter {
        fun show(text: String)
        fun hide()
    }

    // S12.9e: @Volatile for visibility-only handoff; no compound invariant.
    @Volatile private var presenter: Presenter? = null
    // F88: foreground in-app tap-to-dismiss surface (AabFlashHost); lower priority than overlay.
    @Volatile private var foregroundPresenter: Presenter? = null
    private var lastToast: Toast? = null
    private val boundState = MutableStateFlow(false)

    val bound: StateFlow<Boolean> = boundState

    /**
     * Register (or clear, with `null`) the global presenter. Called by [AabToastAccessibilityService]
     * on connect/unbind. Switching surfaces drops anything currently showing on the old one.
     */
    fun register(presenter: Presenter?) {
        cancel()
        this.presenter = presenter
        boundState.value = presenter != null
    }

    /** Foreground in-app presenter ([AabFlashHost], F88): below the overlay, cleared on activity stop. */
    fun registerForeground(presenter: Presenter?) {
        if (presenter == null) foregroundPresenter?.hide()
        this.foregroundPresenter = presenter
    }

    fun unregisterForeground(presenter: Presenter) {
        if (foregroundPresenter !== presenter) return
        presenter.hide()
        foregroundPresenter = null
    }

    /** True when a global presenter (the Accessibility overlay) is active. */
    fun isGlobal(): Boolean = presenter != null

    // DE-062: On until the store's first value arrives.
    @Volatile private var visibility: FlashVisibility = FlashVisibility.EVERYWHERE
    private var visibilityJob: Job? = null

    fun setVisibility(value: FlashVisibility) {
        val stricter = value > visibility
        visibility = value
        if (stricter) cancel()
    }

    fun followVisibility(source: Flow<FlashVisibility>) {
        visibilityJob?.cancel()
        visibilityJob = AppProcessScope.launch(Dispatchers.Main.immediate) { source.collect(::setVisibility) }
    }

    @VisibleForTesting
    fun stopFollowingVisibility() {
        visibilityJob?.cancel()
        visibilityJob = null
    }

    // Show text, cancel previous (G2R-F51). Priority: global → foreground → plain Toast (A11+ blocks custom-view from background).
    fun show(context: Context, text: String) {
        cancel()
        val state = visibility
        if (state == FlashVisibility.OFF) return
        if (state == FlashVisibility.INSIDE_TIDEO && foregroundPresenter == null) return
        val p = presenter ?: foregroundPresenter
        if (p != null) {
            p.show(text)
        } else {
            val toast = Toast.makeText(context.applicationContext, text, Toast.LENGTH_SHORT)
            lastToast = toast
            toast.show()
        }
    }

    fun cancel() {
        lastToast?.cancel()
        lastToast = null
        presenter?.hide()
        foregroundPresenter?.hide()
    }
}
