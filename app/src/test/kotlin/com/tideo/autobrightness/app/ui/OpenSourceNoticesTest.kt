package com.tideo.autobrightness.app.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ApplicationProvider
import com.tideo.autobrightness.R
import com.tideo.autobrightness.app.ui.screens.AboutContent
import com.tideo.autobrightness.app.ui.screens.LicenseGroup
import com.tideo.autobrightness.app.ui.screens.OpenSourceLicensesContent
import com.tideo.autobrightness.app.ui.screens.OssLibrary
import com.tideo.autobrightness.app.ui.screens.parseOpenSourceNotices
import java.io.File
import java.security.MessageDigest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class OpenSourceNoticesTest {

    @get:Rule
    val compose = createComposeRule()

    private fun shippedJson() = ApplicationProvider.getApplicationContext<android.content.Context>().resources
        .openRawResource(R.raw.aboutlibraries).use { it.readBytes().decodeToString() }

    private fun shippedNotices() = parseOpenSourceNotices(shippedJson())

    private fun sha256(text: String) = MessageDigest.getInstance("SHA-256").digest(text.toByteArray())
        .joinToString("") { "%02x".format(it) }

    @Test
    fun parse_groupsByLicenseWithText_andReportsLibrariesWithoutText() {
        val json = """
            {"libraries":[
              {"uniqueId":"b:two","name":"Two","artifactVersion":"2","developers":[{"name":"Dev"}],"licenses":["X","Y"]},
              {"uniqueId":"a:one","name":"one","artifactVersion":"1","organization":{"name":"Org"},"licenses":["X"]},
              {"uniqueId":"c:three","licenses":["Y"]}
            ],
            "licenses":{"X":{"name":"X License","content":"x text\n"},"Y":{"name":"Y License","content":""}}}
        """.trimIndent()

        val notices = parseOpenSourceNotices(json)

        assertEquals(
            listOf(
                LicenseGroup(
                    "X License",
                    "x text",
                    listOf(OssLibrary("a:one", "one", "1", "Org"), OssLibrary("b:two", "Two", "2", "Dev")),
                ),
            ),
            notices.groups,
        )
        assertEquals(listOf(OssLibrary("c:three", "c:three", "", "")), notices.withoutText)
    }

    @Test
    fun shippedNotices_everyLibraryHasALicenseText() {
        val notices = shippedNotices()
        assertEquals("libraries shipped without a license text", emptyList<OssLibrary>(), notices.withoutText)
        val ids = notices.groups.flatMap { group -> group.libraries.map { it.id } }
        listOf(
            "androidx.compose.material3:material3",
            "org.jetbrains.kotlin:kotlin-stdlib",
            "org.jetbrains.kotlinx:kotlinx-coroutines-core",
            "dev.rikka.shizuku:api",
            "dev.rikka.shizuku:provider",
            "com.ibm:plex",
            "com.google:material-design-icons",
        ).forEach { assertTrue("$it missing from the notices", it in ids) }
    }

    @Test
    fun shippedNotices_aTextlessLicenseIsCoveredBySameLicenseText_andOnlyApacheTextIsShared() {
        val root = Json.parseToJsonElement(shippedJson()).jsonObject
        val licenses = root.getValue("licenses").jsonObject.mapValues { (_, value) ->
            val license = value.jsonObject
            license["spdxId"]?.jsonPrimitive?.content.orEmpty() to
                !license["content"]?.jsonPrimitive?.content.isNullOrBlank()
        }
        assertEquals(
            "a license text keyed by its bare SPDX id covers every library under that id",
            emptySet<String>(),
            licenses.filter { (key, value) -> value.second && key == value.first && key != "Apache-2.0" }.keys,
        )
        root.getValue("libraries").jsonArray.map { it.jsonObject }.forEach { library ->
            val keys = library.getValue("licenses").jsonArray.map { it.jsonPrimitive.content }
            val textIds = keys.filter { licenses.getValue(it).second }.map { licenses.getValue(it).first }.toSet()
            keys.filterNot { licenses.getValue(it).second }.forEach { key ->
                assertTrue(
                    "${library["uniqueId"]}: $key has no text and no text of the same license beside it",
                    licenses.getValue(key).first in textIds,
                )
            }
        }
    }

    @Test
    fun shippedNotices_carryTheExactNotices() {
        val groups = shippedNotices().groups
        val shizuku = groups.single { group -> group.libraries.any { it.id == "dev.rikka.shizuku:api" } }
        assertTrue(shizuku.text.startsWith("MIT License\n\nCopyright (c) 2021 RikkaW\n"))
        assertEquals("64870037f294b6f2b75c8ebe77cc0702acb3b64f86b4b0e58bf8558525303686", sha256(shizuku.text))
        val apache = groups.single { group -> group.libraries.any { it.id == "androidx.compose.ui:ui" } }
        assertEquals("58d1e17ffe5109a7ae296caafcadfdbe6a7d176f0bc4ab01e12a689b0499d8bd", sha256(apache.text))
        val plex = groups.single { group -> group.libraries.any { it.id == "com.ibm:plex" } }
        assertEquals(File("../docs/licenses/IBM-Plex-OFL.txt").readText().trimEnd(), plex.text)
    }

    @Test
    fun about_opensTheLicenses() {
        var opened = 0
        compose.setContent { MaterialTheme { AboutContent(version = "1.17.0", onBack = {}, onOpenLicenses = { opened++ }) } }
        compose.onNodeWithTag("about_open_source_licenses").performScrollTo().performClick()
        assertEquals(1, opened)
    }

    @Test
    fun licenses_showEachGroupWithItsText_andAreAccessible() {
        val groups = listOf(
            LicenseGroup("Apache License 2.0", "apache text", listOf(OssLibrary("g:a", "Lib A", "1.0", "Dev"))),
            LicenseGroup("MIT License", "mit text", listOf(OssLibrary("g:b", "Lib B", "2.0", ""))),
        )
        compose.setContent { MaterialTheme { OpenSourceLicensesContent(groups = groups, onBack = {}) } }
        compose.assertAllInteractiveNodesAreLabeled()
        compose.assertHeadingExists("Apache License 2.0")
        compose.onNodeWithText("Lib A 1.0").assertIsDisplayed()
        compose.onNodeWithText("g:a · Dev").assertIsDisplayed()
        compose.onNodeWithTag("oss_list").performScrollToNode(hasTestTag("oss_text_1"))
        compose.onNodeWithTag("oss_text_1").assertTextEquals("mit text")
        compose.onNodeWithText("Lib B 2.0").assertExists()
    }

    @Test
    fun licenses_unreadableListSaysSo() {
        compose.setContent { MaterialTheme { OpenSourceLicensesContent(groups = emptyList(), onBack = {}) } }
        compose.onNodeWithTag("oss_unreadable").assertIsDisplayed()
    }
}
