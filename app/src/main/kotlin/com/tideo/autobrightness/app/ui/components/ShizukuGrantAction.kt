package com.tideo.autobrightness.app.ui.components

import androidx.annotation.StringRes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.state.GrantMessage
import com.tideo.autobrightness.app.state.ShizukuGrantsUiState
import com.tideo.autobrightness.platform.privilege.ShizukuGrant

@Composable
fun GrantMessageText(message: GrantMessage?, modifier: Modifier = Modifier) {
    message ?: return
    Text(
        if (message.reason == null) stringResource(message.res) else stringResource(message.res, message.reason),
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.secondary,
        modifier = modifier,
    )
}

@Composable
fun ShizukuGrantAction(
    grants: ShizukuGrantsUiState,
    grant: ShizukuGrant,
    @StringRes label: Int,
    testTag: String,
    onRequest: (ShizukuGrant) -> Unit,
) {
    val viaRoot = grants.offersRoot(grant)
    if (viaRoot || grants.offers(grant)) {
        OutlinedButton(
            onClick = { onRequest(grant) },
            enabled = grants.message?.isPending != true,
            modifier = Modifier.testTag(testTag),
        ) {
            Text(stringResource(if (viaRoot) R.string.root_allow_action else label))
        }
    }
    GrantMessageText(grants.messageFor(grant), Modifier.testTag("${testTag}_message"))
}
