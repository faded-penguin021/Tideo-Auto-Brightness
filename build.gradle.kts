plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.android.library) apply false
    alias(libs.plugins.kotlin.android) apply false
    alias(libs.plugins.kotlin.jvm) apply false
    alias(libs.plugins.kotlin.compose) apply false
    alias(libs.plugins.kotlin.serialization) apply false
    alias(libs.plugins.aboutlibraries.android) apply false
}

// DE-096: -PwarningsAsErrors=true (the ladder's verification set) fails every Kotlin compile,
// tests included, on a warning. Off by default, so F-Droid's rebuild never fails on one.
val warningsAsErrors = providers.gradleProperty("warningsAsErrors").map {
    it.toBooleanStrictOrNull() ?: error("-PwarningsAsErrors must be true or false, not '$it'")
}.orElse(false)
subprojects {
    tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompilationTask<*>>().configureEach {
        compilerOptions.allWarningsAsErrors.set(warningsAsErrors)
    }
}
