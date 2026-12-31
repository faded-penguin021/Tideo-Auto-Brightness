package com.tideo.autobrightness.app.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.settings.AabSettings
import com.tideo.autobrightness.app.settings.changedCount
import com.tideo.autobrightness.app.settings.displayRows

// Settings list with changed values highlighted in gold (S12.7h / G2R-F38).
@Composable
fun SettingsDiffList(
    settings: AabSettings,
    modifier: Modifier = Modifier,
    reference: AabSettings = AabSettings(),
    maxHeight: Int = 320,
) {
    val rows = settings.displayRows(reference)
    val changed = settings.changedCount(reference)
    Column(modifier.fillMaxWidth().testTag("settings_diff_list")) {
        Text(
            if (changed == 0) stringResource(R.string.settings_diff_defaults)
            else pluralStringResource(R.plurals.settings_diff_changed, changed, changed),
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(bottom = 4.dp).testTag("settings_diff_summary"),
        )
        LazyColumn(
            Modifier.fillMaxWidth().heightIn(max = maxHeight.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            items(rows, key = { it.taskerVariable }) { row ->
                Row(
                    Modifier.fillMaxWidth().testTag("diffrow_${row.taskerVariable}"),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        stringResource(row.labelRes),
                        style = MaterialTheme.typography.bodyMedium,
                        color = if (row.changed) MaterialTheme.colorScheme.secondary else MaterialTheme.colorScheme.onSurfaceVariant,
                        fontWeight = if (row.changed) FontWeight.SemiBold else FontWeight.Normal,
                    )
                    Text(
                        row.valueRes?.let { stringResource(it) } ?: row.value,
                        style = MaterialTheme.typography.bodyMedium,
                        color = if (row.changed) MaterialTheme.colorScheme.secondary else MaterialTheme.colorScheme.onSurface,
                        fontWeight = if (row.changed) FontWeight.SemiBold else FontWeight.Normal,
                        modifier = Modifier.testTag("diffval_${row.taskerVariable}"),
                    )
                }
            }
        }
    }
}
