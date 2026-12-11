import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    alias(libs.plugins.kotlin.jvm)
}

// DE-092: pinned to the bytecode it already shipped; every builder, F-Droid's included, runs JDK 21.
java {
    sourceCompatibility = JavaVersion.VERSION_21
    targetCompatibility = JavaVersion.VERSION_21
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_21)
    }
}

dependencies {
    implementation(libs.kotlinx.coroutines.core)
    testImplementation(libs.kotlin.test)
    testImplementation(libs.kotlinx.coroutines.test)
}

tasks.withType<Test> {
    // Forward the golden-vector regeneration flag to the test JVM (see GoldenVectorGenerator).
    System.getProperty("regenGolden")?.let { systemProperty("regenGolden", it) }
}
