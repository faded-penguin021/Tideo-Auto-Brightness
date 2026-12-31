package com.tideo.autobrightness.app.state

import android.app.Application
import androidx.annotation.StringRes
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.AppModule
import com.tideo.autobrightness.platform.privilege.PrivilegeManager
import com.tideo.autobrightness.platform.privilege.ShizukuAvailability
import com.tideo.autobrightness.platform.privilege.ShizukuGrant
import com.tideo.autobrightness.platform.privilege.ShizukuGrantGateway
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

data class GrantMessage(@StringRes val res: Int, val reason: String? = null) {
    val isPending: Boolean get() = res == R.string.pd_grant_requesting || res == R.string.pd_grant_root_requesting
}

fun ShizukuGrantGateway.Result.toGrantMessage(): GrantMessage = when (this) {
    ShizukuGrantGateway.Result.Success -> GrantMessage(R.string.pd_grant_shizuku_ok)
    ShizukuGrantGateway.Result.Unavailable -> GrantMessage(R.string.pd_grant_shizuku_unavailable)
    ShizukuGrantGateway.Result.PermissionDenied -> GrantMessage(R.string.pd_grant_shizuku_denied)
    is ShizukuGrantGateway.Result.Failed -> GrantMessage(R.string.pd_grant_shizuku_failed, reason)
}

fun ShizukuGrantGateway.Result.toFailureMessage(): GrantMessage? =
    takeIf { it !is ShizukuGrantGateway.Result.Success }?.toGrantMessage()

data class ShizukuGrantsUiState(
    val shizukuRunning: Boolean = false,
    val inEffect: Set<ShizukuGrant> = emptySet(),
    val requested: ShizukuGrant? = null,
    val message: GrantMessage? = null,
    val rootGranted: Boolean = false,
) {
    fun offers(grant: ShizukuGrant): Boolean = shizukuRunning && grant !in inEffect
    fun offersRoot(grant: ShizukuGrant): Boolean =
        !shizukuRunning && rootGranted && grant != ShizukuGrant.DUMP && grant !in inEffect
    fun messageFor(grant: ShizukuGrant): GrantMessage? = message.takeIf { requested == grant && grant !in inEffect }
}

/** One-tap grants outside elevation (DF-017): Setup's usage access, Contexts' DUMP, Tools' battery; root for all but DUMP (DF-042). */
class ShizukuGrantsViewModel @JvmOverloads constructor(
    application: Application,
    private val privilegeManager: PrivilegeManager = AppModule(application).privilegeManager,
    private val io: CoroutineDispatcher = Dispatchers.IO,
) : AndroidViewModel(application) {
    private val _state = MutableStateFlow(ShizukuGrantsUiState())
    val state: StateFlow<ShizukuGrantsUiState> = _state.asStateFlow()
    private var rootSearch: Job? = null

    init {
        refresh()
        viewModelScope.launch {
            privilegeManager.rootGranted().collect { root -> _state.update { it.copy(rootGranted = root == true) } }
        }
    }

    fun findRootForUsageAccess() {
        val elevated = ShizukuGrant.WRITE_SECURE_SETTINGS in _state.value.inEffect
        val pointless = _state.value.shizukuRunning || ShizukuGrant.USAGE_ACCESS in _state.value.inEffect
        if (!elevated || pointless || privilegeManager.rootGranted().value != null || rootSearch?.isActive == true) return
        rootSearch = viewModelScope.launch(io) { privilegeManager.rootAvailable() }
    }

    fun refresh() {
        val running = privilegeManager.shizukuAvailability() == ShizukuAvailability.RUNNING
        val inEffect = ShizukuGrant.entries.filterTo(mutableSetOf(), privilegeManager::isInEffect)
        _state.update { it.copy(shizukuRunning = running, inEffect = inEffect) }
    }

    fun request(grant: ShizukuGrant) {
        if (_state.value.offersRoot(grant)) return requestViaRoot(grant)
        _state.update { it.copy(requested = grant, message = GrantMessage(R.string.pd_grant_requesting)) }
        privilegeManager.requestShizukuGrant(grant) { result ->
            _state.update { it.copy(requested = grant, message = result.toFailureMessage()) }
            refresh()
        }
    }

    fun tryRootGrant(onResult: (Boolean) -> Unit) {
        viewModelScope.launch { onResult(withContext(io) { privilegeManager.tryGrantViaRoot() }) }
    }

    private fun requestViaRoot(grant: ShizukuGrant) {
        _state.update { it.copy(requested = grant, message = GrantMessage(R.string.pd_grant_root_requesting)) }
        viewModelScope.launch {
            val granted = withContext(io) { privilegeManager.grantViaRoot(grant) }
            val failure = GrantMessage(R.string.pd_grant_root_failed).takeUnless { granted }
            _state.update { it.copy(requested = grant, message = failure) }
            refresh()
        }
    }
}
