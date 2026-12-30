package com.tideo.autobrightness.app.ui.components

import android.content.res.Resources
import androidx.annotation.StringRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.settings.ContextTriggers
import com.tideo.autobrightness.app.state.AppEntry
import com.tideo.autobrightness.app.ui.theme.Dimens
import com.tideo.autobrightness.domain.context.SolarTimeTokens
import java.time.DayOfWeek
import java.time.format.TextStyle
import java.util.Locale

/** Shared trigger-editor building blocks (D-150/D-151 extraction; ContextsScreen sole user). */

/** Collapsible trigger card (G3 owner finding; enable to reveal). */
@Composable
fun TriggerSection(
    title: String,
    enabled: Boolean,
    onEnabledChange: (Boolean) -> Unit,
    key: String,
    content: @Composable () -> Unit,
) {
    AabCard(
        contentPadding = PaddingValues(horizontal = Dimens.cardPadding, vertical = Dimens.space3),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(title, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
            Switch(
                checked = enabled,
                onCheckedChange = onEnabledChange,
                // D-156: label for TalkBack (title is sibling Text)
                modifier = Modifier.testTag("trigger_toggle_$key")
                    .semantics { contentDescription = title },
            )
        }
        if (enabled) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { content() }
        }
    }
}

/** Tappable time field opening Material3 [TimePicker] modal (G2R-F28). Accepts HH:MM or SUNRISE/SUNSET tokens. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TimeField(label: String, value: String, tag: String, onSet: (String) -> Unit) {
    var showPicker by remember { mutableStateOf(false) }
    val (initialH, initialM) = remember(value) { parseHhMm(value) ?: (8 to 0) }
    val shown = timeText(value, currentResources()).ifBlank { "—" }

    OutlinedButton(
        onClick = { showPicker = true },
        modifier = Modifier.fillMaxWidth().testTag("rule_$tag"),
    ) { Text(stringResource(R.string.contexts_picker_value, label, shown)) }

    if (showPicker) {
        val state = rememberTimePickerState(initialHour = initialH, initialMinute = initialM, is24Hour = true)
        AlertDialog(
            onDismissRequest = { showPicker = false },
            confirmButton = {
                TextButton(
                    onClick = { onSet("%02d:%02d".format(state.hour, state.minute)); showPicker = false },
                    modifier = Modifier.testTag("${tag}_time_ok"),
                ) { Text(stringResource(R.string.action_ok)) }
            },
            dismissButton = { TextButton(onClick = { showPicker = false }) { Text(stringResource(R.string.confirm_cancel)) } },
            text = { TimePicker(state = state) },
        )
    }
}

private fun parseHhMm(value: String): Pair<Int, Int>? {
    val parts = value.trim().split(":")
    if (parts.size != 2) return null
    val h = parts[0].toIntOrNull() ?: return null
    val m = parts[1].toIntOrNull() ?: return null
    return if (h in 0..23 && m in 0..59) h to m else null
}

/** SUNRISE/SUNSET tokens for time fields (G2-F14). G2R-F68: show resolved time in gold. */
@Composable
fun TimeTokenRow(which: String, solarTimes: Pair<Long, Long>?, onPick: (String) -> Unit) {
    val resources = currentResources()
    Column {
        TextButton(
            onClick = { onPick(SolarTimeTokens.SUNRISE) },
            modifier = Modifier.fillMaxWidth().testTag("${which}_sunrise"),
        ) {
            Text(
                sunEventName(SolarTimeTokens.SUNRISE, resources) + solarTimes?.first?.let { " (${formatSecondsOfDay(it)})" }.orEmpty(),
                color = MaterialTheme.colorScheme.secondary, modifier = Modifier.fillMaxWidth(),
            )
        }
        TextButton(
            onClick = { onPick(SolarTimeTokens.SUNSET) },
            modifier = Modifier.fillMaxWidth().testTag("${which}_sunset"),
        ) {
            Text(
                sunEventName(SolarTimeTokens.SUNSET, resources) + solarTimes?.second?.let { " (${formatSecondsOfDay(it)})" }.orEmpty(),
                color = MaterialTheme.colorScheme.secondary, modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

@Composable
fun SolarOffsetField(
    which: String,
    event: String,
    offset: String,
    solarTimes: Pair<Long, Long>?,
    isError: Boolean,
    onChange: (String) -> Unit,
) {
    OutlinedTextField(
        value = offset,
        onValueChange = { text -> onChange(text.filter { it in '0'..'9' || it == '+' || it == '-' }) },
        label = { Text(stringResource(R.string.contexts_offset_label)) },
        placeholder = { Text(stringResource(R.string.contexts_offset_placeholder)) },
        singleLine = true,
        isError = isError,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
        modifier = Modifier.fillMaxWidth().testTag("${which}_offset"),
    )
    solarTimes?.let { (rise, set) ->
        val base = if (event == SolarTimeTokens.SUNRISE) rise else set
        val minutes = SolarTimeTokens.commit(event, offset)?.let(SolarTimeTokens::offsetMinutes) ?: 0L
        Text(
            formatSecondsOfDay(SolarTimeTokens.resolve(base, minutes)),
            color = MaterialTheme.colorScheme.secondary,
            modifier = Modifier.testTag("${which}_offset_preview"),
        )
    }
}

internal fun formatSecondsOfDay(s: Long): String = "%02d:%02d".format(s / 3600, (s % 3600) / 60)

/** Day-of-week multi-select (G2R-F67), numbered from 1 = Sunday. None selected = every day. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun DayPicker(selected: Set<Int>, onToggle: (Int) -> Unit) {
    val resources = currentResources()
    FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        (1..7).forEach { day ->
            SelectableChip(
                selected = day in selected,
                onClick = { onToggle(day) },
                label = dayName(day, resources).take(2),
                modifier = Modifier.testTag("day_$day"),
            )
        }
    }
}

/** "App rules need usage access" error card (G2-F14). Parameterized for distinct Contexts placements. */
@Composable
fun UsageAccessPromptCard(
    @StringRes messageRes: Int,
    cardTag: String,
    buttonTag: String,
    onRequest: () -> Unit,
) {
    Card(
        Modifier.fillMaxWidth().testTag(cardTag),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.errorContainer),
    ) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                stringResource(messageRes),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onErrorContainer,
            )
            OutlinedButton(
                onClick = onRequest,
                modifier = Modifier.testTag(buttonTag),
            ) { Text(stringResource(R.string.contexts_grant_usage)) }
        }
    }
}

/** Launchable-apps multi-select for app-scoped rules. G2R-F87: taller column for more visibility. */
@Composable
fun AppPickerList(
    apps: List<AppEntry>,
    selected: Set<String>,
    onToggle: (String, Boolean) -> Unit,
) {
    LazyColumn(Modifier.fillMaxWidth().heightIn(max = 400.dp)) {
        items(apps, key = { it.packageName }) { entry ->
            Row(
                Modifier.fillMaxWidth().padding(vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Checkbox(
                    checked = entry.packageName in selected,
                    onCheckedChange = { checked -> onToggle(entry.packageName, checked) },
                    // D-156: name checkbox for TalkBack (label is sibling Text)
                    modifier = Modifier.testTag("app_check_${entry.packageName}")
                        .semantics { contentDescription = entry.label },
                )
                Box(Modifier.size(28.dp), contentAlignment = Alignment.Center) {
                    entry.icon?.let { Image(it, contentDescription = null, modifier = Modifier.size(28.dp)) }
                }
                Text(
                    entry.label,
                    style = MaterialTheme.typography.bodyMedium,
                    modifier = Modifier.padding(start = 8.dp),
                )
            }
        }
    }
}

@Composable
@ReadOnlyComposable
internal fun currentResources(): Resources {
    LocalConfiguration.current // DF-049: recompose when the language changes in place.
    return LocalContext.current.resources
}

internal fun ContextTriggers.summary(resources: Resources): String {
    val parts = buildList {
        apps?.takeIf { it.isNotEmpty() }
            ?.let { add(resources.getQuantityString(R.plurals.contexts_summary_apps, it.size, it.size)) }
        wifi?.takeIf { it.isNotEmpty() }
            ?.let { add("${resources.getString(R.string.contexts_trigger_wifi)} ${it.joinToString()}") }
        timeRange?.takeIf { it.size == 2 }?.let { add("${timeText(it[0], resources)}–${timeText(it[1], resources)}") }
        days?.takeIf { it.isNotEmpty() }?.let { add(it.sorted().joinToString { day -> dayName(day, resources) }) }
        battery?.let {
            when (it.onPower) {
                true -> add(resources.getString(R.string.contexts_summary_plugged_in))
                false -> add(resources.getString(R.string.contexts_summary_on_battery))
                null -> Unit
            }
            if (it.onPower == null || it.min > 0 || it.max < 100) {
                add("${resources.getString(R.string.contexts_trigger_battery)} ${it.min}-${it.max}%")
            }
        }
        // DB-061: name the circle; "near location" read identically for every rule.
        location?.let {
            add(resources.getString(R.string.contexts_summary_near, formatCoord(it.lat), formatCoord(it.lon), it.radius.toInt()))
        }
    }
    return if (parts.isEmpty()) resources.getString(R.string.contexts_summary_always) else parts.joinToString(" · ")
}

private fun timeText(token: String, resources: Resources): String {
    val event = SolarTimeTokens.eventOf(token) ?: return token
    val minutes = SolarTimeTokens.offsetMinutes(token)
    return sunEventName(event, resources) + if (minutes > 0) "+$minutes" else if (minutes < 0) "$minutes" else ""
}

private fun sunEventName(event: String, resources: Resources): String =
    resources.getStringArray(R.array.circadian_event_labels)[if (event == SolarTimeTokens.SUNRISE) 1 else 3]

private fun dayName(calendarDay: Int, resources: Resources): String {
    if (calendarDay !in 1..7) return "?"
    val locale = Locale.forLanguageTag(resources.getString(R.string.app_language_tag))
    return DayOfWeek.SUNDAY.plus(calendarDay - 1L).getDisplayName(TextStyle.SHORT, locale)
}
