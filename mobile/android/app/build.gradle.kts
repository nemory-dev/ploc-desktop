import java.util.zip.ZipFile

plugins { id("com.android.application"); kotlin("android"); id("org.jetbrains.kotlin.plugin.compose") }
abstract class SyntheticAssetsTask : DefaultTask() {
    @get:InputFile @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val fixtureFile: RegularFileProperty
    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty
    @TaskAction fun copyFixture() {
        val target = outputDirectory.file("client-state.json").get().asFile
        target.parentFile.mkdirs()
        fixtureFile.get().asFile.copyTo(target, overwrite = true)
    }
}
val sharedFixture = rootProject.file("../../tests/fixtures/runtime-wire/client-state.json")
val fixtureAssets = tasks.register<SyntheticAssetsTask>("copySyntheticFixture") {
    fixtureFile.set(sharedFixture)
    outputDirectory.set(layout.buildDirectory.dir("generated/syntheticAssets"))
}
android {
    namespace = "dev.nemory.ploc.android"
    compileSdk = 36
    buildToolsVersion = "35.0.0"
    defaultConfig { applicationId = "dev.nemory.ploc.android"; minSdk = 26; targetSdk = 36; versionCode = 1; versionName = "0.2.0-pairing"; testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner" }
    buildTypes { debug { applicationIdSuffix = ".synthetic" } }
    buildFeatures { compose = true }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
}
kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }
dependencies {
    implementation(project(":client"))
    implementation("com.journeyapps:zxing-android-embedded:4.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("junit:junit:4.13.2")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.2")
    implementation(platform("androidx.compose:compose-bom:2025.09.01"))
    implementation("androidx.activity:activity-compose:1.11.0")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.9.4")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.9.4")
}

androidComponents.onVariants { variant ->
    variant.sources.assets?.addGeneratedSourceDirectory(fixtureAssets, SyntheticAssetsTask::outputDirectory)
}
// Verify the packaged artifact, not just a generated directory that may never reach the APK.
tasks.register("verifySyntheticApk") {
    dependsOn("assembleDebug")
    val apk = layout.buildDirectory.file("outputs/apk/debug/app-debug.apk")
    inputs.file(apk)
    inputs.file(sharedFixture)
    doLast {
        ZipFile(apk.get().asFile).use { zip ->
            val entry = checkNotNull(zip.getEntry("assets/client-state.json")) { "Synthetic fixture missing from APK" }
            check(entry.size in 1..1_048_576) { "Synthetic fixture exceeds its budget" }
            check(zip.getInputStream(entry).use { it.readBytes() }.contentEquals(sharedFixture.readBytes())) {
                "Packaged synthetic fixture differs from the shared contract"
            }
        }
        println("Packaged synthetic fixture matches the shared Mac contract")
    }
}

tasks.withType<org.gradle.api.tasks.testing.Test>().configureEach {
    systemProperty("ploc.test.fixture", sharedFixture.absolutePath)
}
