package com.tideo.autobrightness.app.ui.screens

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

data class OssLibrary(val id: String, val name: String, val version: String, val holders: String)

data class LicenseGroup(val name: String, val text: String, val libraries: List<OssLibrary>)

data class OpenSourceNotices(val groups: List<LicenseGroup>, val withoutText: List<OssLibrary>)

@Serializable
private data class NoticesJson(
    val libraries: List<LibraryJson> = emptyList(),
    val licenses: Map<String, LicenseJson> = emptyMap(),
)

@Serializable
private data class LibraryJson(
    val uniqueId: String,
    val name: String = "",
    val artifactVersion: String = "",
    val developers: List<NameJson> = emptyList(),
    val organization: NameJson? = null,
    val licenses: List<String> = emptyList(),
)

@Serializable
private data class NameJson(val name: String = "")

@Serializable
private data class LicenseJson(val name: String = "", val content: String = "")

private val noticesJson = Json { ignoreUnknownKeys = true }

fun parseOpenSourceNotices(json: String): OpenSourceNotices {
    val parsed = noticesJson.decodeFromString<NoticesJson>(json)
    val withText = parsed.licenses.filterValues { it.content.isNotBlank() }
    val byLicense = linkedMapOf<String, MutableList<OssLibrary>>()
    val withoutText = mutableListOf<OssLibrary>()
    for (entry in parsed.libraries) {
        val library = OssLibrary(
            id = entry.uniqueId,
            name = entry.name.ifBlank { entry.uniqueId },
            version = entry.artifactVersion,
            holders = entry.developers.map { it.name }.filter { it.isNotBlank() }.distinct().joinToString(", ")
                .ifBlank { entry.organization?.name.orEmpty() },
        )
        val keys = entry.licenses.filter { it in withText }
        if (keys.isEmpty()) withoutText += library
        keys.forEach { byLicense.getOrPut(it) { mutableListOf() } += library }
    }
    val libraryOrder = compareBy(String.CASE_INSENSITIVE_ORDER) { library: OssLibrary -> library.name }
        .thenBy { it.id }
    val groups = byLicense.map { (key, libraries) ->
        val license = withText.getValue(key)
        LicenseGroup(license.name.ifBlank { key }, license.content.trimEnd(), libraries.sortedWith(libraryOrder))
    }.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { group: LicenseGroup -> group.name })
    return OpenSourceNotices(groups, withoutText.sortedWith(libraryOrder))
}
