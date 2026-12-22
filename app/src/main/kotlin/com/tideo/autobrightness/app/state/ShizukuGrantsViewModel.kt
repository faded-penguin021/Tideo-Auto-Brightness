package com.tideo.autobrightness.app.state

import android.app.Application
import androidx.annotation.StringRes
import androidx.lifecycle.AndroidViewModel
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.AppModule
import com.tideo.autobrightness.platform.privilege.PrivilegeManager
import com.tideo.autobrightness.platform.privilege.ShizukuAvailability
import com.tideo.autobrightness.platform.privilege.ShizukuGrant
import com.tideo.autobrightness.platform.privilege.ShizukuGrantGateway
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

data class GrantMessage(@StringRes val res: Int, val reason: String? = null) {
    val isPending: Boolean get() = res == R.string.pd_grant_requesting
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
) {
    fun offers(grant: ShizukuGrant): Boolean = shizukuRunning && grant !in inEffect
    fun messageFor(grant: ShizukuGrant): GrantMessage? = message.takeIf { requested == grant && grant !in inEffect }
}

/** The one-tap Shizuku grants outside elevation (DF-017): Setup's usage access, Contexts' DUMP, Tools' battery exemption. */
class ShizukuGrantsViewModel @JvmOverloads constructor(
    application: Application,
    private val privilegeManager: PrivilegeManager = AppModule(application).privilegeManager,
) : AndroidViewModel(application) {
    private val _state = MutableStateFlow(ShizukuGrantsUiState())
    val state: StateFlow<ShizukuGrantsUiState> = _state.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        val running = privilegeManager.shizukuAvailability() == ShizukuAvailability.RUNNING
        val inEffect = ShizukuGrant.entries.filterTo(mutableSetOf(), privilegeManager::isInEffect)
        _state.update { it.copy(shizukuRunning = running, inEffect = inEffect) }
    }

    fun request(grant: ShizukuGrant) {
        _state.update { it.copy(requested = grant, message = GrantMessage(R.string.pd_grant_requesting)) }
        privilegeManager.requestShizukuGrant(grant) { result ->
            _state.update { it.copy(requested = grant, message = result.toFailureMessage()) }
            refresh()
        }
    }
}
