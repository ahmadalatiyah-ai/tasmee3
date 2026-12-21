import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

// The texts and the Amiri font are the iOS app's own files, so there is one copy to edit.
val sharedAssets = tasks.register<Copy>("sharedAssets") {
    from("../../ios/Tasmee3/texts.json", "../../ios/Tasmee3/renames.json", "../../ios/Tasmee3/hadith.json", "../../ios/Tasmee3/hadithGroups.json", "../../ios/Tasmee3/zones.json", "../../ios/Tasmee3/quran.json", "../../ios/Tasmee3/mushaf.json", "../../ios/Tasmee3/mushafGlyphs.json", "../../ios/Tasmee3/sahifa.json", "../../ios/Tasmee3/haqiba.json", "../../ios/Tasmee3/sections.json", "../../ios/Tasmee3/amal.json", "../../ios/Tasmee3/occasions.json")
    from("../../ios/Tasmee3/Fonts") { include("*.ttf"); into("fonts") }
    into(layout.buildDirectory.dir("shared-assets"))
}

android {
    namespace = "com.ahmad.tasmee3"
    compileSdk = 35
    buildToolsVersion = "35.0.0"
    defaultConfig {
        applicationId = "com.ahmad.tasmee3"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "1.0"
    }
    // The release key is kept outside the repository (see HANDBOOK.md): ~/.gradle/gradle.properties
    // names its keystore.properties with tasmee3.signing=/path/to/keystore.properties.
    val signing = (findProperty("tasmee3.signing") as String?)?.let { file(it) }?.takeIf { it.exists() }
        ?.let { f -> Properties().apply { f.inputStream().use { load(it) } } }
    signingConfigs {
        if (signing != null) create("release") {
            storeFile = file(signing.getProperty("storeFile"))
            storePassword = signing.getProperty("storePassword")
            keyAlias = signing.getProperty("keyAlias")
            keyPassword = signing.getProperty("keyPassword")
        }
    }
    buildTypes {
        release { signingConfig = signingConfigs.findByName("release") }
    }
    buildFeatures { compose = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    sourceSets["main"].assets.srcDir(layout.buildDirectory.dir("shared-assets"))
    testOptions.unitTests.all {
        it.systemProperty("parity", System.getenv("PARITY") ?: ""); it.maxHeapSize = "3g"
        // The tests read the texts from the iOS folder and the panel's archive: run them again when those change.
        it.inputs.dir("../../ios/Tasmee3").withPropertyName("texts")
        it.inputs.file("../../admin/archive.json").withPropertyName("archive")
    }
}
tasks.named("preBuild") { dependsOn(sharedAssets) }

dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.12.01"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    // Google's sign-in sheet.
    implementation("androidx.credentials:credentials:1.3.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.3.0")
    implementation("com.google.android.libraries.identity.googleid:googleid:1.1.1")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
