package com.tideo.autobrightness.app.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.ui.theme.Dimens

/**
 * Shared M3 scaffold for every S12 parameter/tool screen: a top app bar with a back arrow (this is
 * the Compose-native replacement for the dropped `props·key` back-key handlers and `_ExitButton`
 * scene-nav rows, anonymous_handlers triage bucket (a)) over a scrolling content column.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScaffold(
    title: String,
    onBack: () -> Unit,
    // Right of the title, for a screen-wide affordance such as an ⓘ "about these settings".
    actions: @Composable RowScope.() -> Unit = {},
    content: @Composable (PaddingValues) -> Unit,
) {
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(title) },
                navigationIcon = {
                    IconButton(onClick = onBack, modifier = Modifier.testTag("back_button")) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = stringResource(R.string.a11y_back))
                    }
                },
                actions = actions,
            )
        },
        content = content,
    )
}

/** Wide windows: caps the content at [Dimens.readableWidth] and centres it. Goes after the scroll modifier. */
fun Modifier.readableWidth(): Modifier = this
    .fillMaxWidth()
    .wrapContentWidth(Alignment.CenterHorizontally)
    .widthIn(max = Dimens.readableWidth)
    .fillMaxWidth()

/** Convenience: a scrolling column inside [SettingsScaffold] with consistent padding/spacing. */
@Composable
fun SettingsColumn(
    padding: PaddingValues,
    content: @Composable () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(padding)
            .padding(horizontal = Dimens.screenPaddingHorizontal)
            .verticalScroll(rememberScrollState())
            .padding(top = Dimens.screenPaddingVertical)
            .readableWidth(),
        verticalArrangement = Arrangement.spacedBy(Dimens.fieldSpacing),
    ) {
        content()
    }
}
