package com.tideo.autobrightness.app.ui.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.navigation.NavHostController
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.ui.components.AabCard
import com.tideo.autobrightness.app.ui.components.EmptyState
import com.tideo.autobrightness.app.ui.components.HelperText
import com.tideo.autobrightness.app.ui.components.SectionHeader
import com.tideo.autobrightness.app.ui.components.SettingsScaffold
import com.tideo.autobrightness.app.ui.components.readableWidth
import com.tideo.autobrightness.app.ui.theme.Dimens
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable
fun OpenSourceLicensesScreen(navController: NavHostController) {
    val context = LocalContext.current
    val groups by produceState<List<LicenseGroup>?>(null, context) {
        value = withContext(Dispatchers.IO) {
            runCatching {
                val json = context.resources.openRawResource(R.raw.aboutlibraries).use { it.readBytes().decodeToString() }
                parseOpenSourceNotices(json).groups
            }.getOrDefault(emptyList())
        }
    }
    OpenSourceLicensesContent(groups = groups, onBack = { navController.popBackStack() })
}

@Composable
fun OpenSourceLicensesContent(groups: List<LicenseGroup>?, onBack: () -> Unit) {
    SettingsScaffold(stringResource(R.string.title_open_source_licenses), onBack) { padding ->
        LazyColumn(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(horizontal = Dimens.screenPaddingHorizontal)
                .testTag("oss_list"),
            contentPadding = PaddingValues(top = Dimens.screenPaddingVertical),
            verticalArrangement = Arrangement.spacedBy(Dimens.fieldSpacing),
        ) {
            item {
                AabCard(Modifier.readableWidth()) { Text(stringResource(R.string.oss_intro), style = MaterialTheme.typography.bodyMedium) }
            }
            if (groups != null && groups.isEmpty()) {
                item { EmptyState(stringResource(R.string.oss_unreadable), Modifier.readableWidth(), testTag = "oss_unreadable") }
            }
            itemsIndexed(groups.orEmpty()) { index, group ->
                Column(Modifier.readableWidth(), verticalArrangement = Arrangement.spacedBy(Dimens.fieldSpacing)) {
                    AabCard(Modifier.testTag("oss_group_$index")) {
                        SectionHeader(group.name, divider = true)
                        group.libraries.forEach { library ->
                            Column {
                                Text(
                                    listOf(library.name, library.version).filter { it.isNotBlank() }.joinToString(" "),
                                    style = MaterialTheme.typography.bodyMedium,
                                )
                                HelperText(listOf(library.id, library.holders).filter { it.isNotBlank() }.joinToString(" · "))
                            }
                        }
                    }
                    AabCard {
                        Text(
                            group.text,
                            style = MaterialTheme.typography.bodySmall,
                            fontFamily = FontFamily.Monospace,
                            modifier = Modifier.testTag("oss_text_$index"),
                        )
                    }
                }
            }
        }
    }
}
