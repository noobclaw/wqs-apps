plugins {
    alias(libs.plugins.app)
    alias(libs.plugins.android)
    alias(libs.plugins.compose)
    alias(libs.plugins.serialization)
    alias(libs.plugins.ksp)
}

// Resolve separately so Gradle keeps both the runtime and compile-time SDK versions.
val robolectricSdks = listOf(
    "14-robolectric-10818077-i7", // API 34 tests
    "15-robolectric-12650502-i7", // Robolectric 4.14.1 compile-time resources
).map { version ->
    configurations.detachedConfiguration(
        dependencies.create("org.robolectric:android-all-instrumented:$version")
    ).apply { isTransitive = false }
}
val roboDepsDir = layout.buildDirectory.dir("robolectric-deps")
val prepareRobolectricSdks = tasks.register<Sync>("prepareRobolectricSdks") {
    from(robolectricSdks)
    into(roboDepsDir)
}

android {
    namespace = "com.qunsheng.billstead"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.qunsheng.billstead"
        minSdk = 26
        targetSdk = 35
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        versionCode = 1
        versionName = "1.0"
    }
    buildFeatures { compose = true }
    bundle { language { enableSplit = false } }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    testOptions {
        unitTests.isIncludeAndroidResources = true
        unitTests.all { test ->
            test.dependsOn(prepareRobolectricSdks)
            test.inputs.dir(roboDepsDir)
            test.systemProperty("robolectric.dependency.dir", roboDepsDir.get().asFile.absolutePath)
            test.systemProperty("robolectric.offline", "true")
            test.systemProperty("robolectric.dependency.repo.url", "https://maven-central.storage-download.googleapis.com/maven2")
            test.systemProperty("robolectric.dependency.repo.id", "google-mirror")
        }
    }
    buildTypes {
        release {
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}
kotlin { jvmToolchain(17) }
tasks.withType<org.gradle.api.tasks.testing.Test>().configureEach { maxHeapSize = "2g" }

dependencies {
    implementation(platform(libs.bom))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.activity:activity-compose:1.10.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.browser:browser:1.8.0")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation(libs.room)
    ksp(libs.compiler)
    implementation("org.apache.commons:commons-csv:1.10.0")
    implementation(libs.billing)
    implementation(libs.review)
    testImplementation("junit:junit:4.13.2")
    testImplementation(libs.robolectric)
    testImplementation(libs.coroutines)
    testImplementation("androidx.test:core-ktx:1.6.1")
    testImplementation("androidx.compose.ui:ui-test-junit4")
    androidTestImplementation(platform(libs.bom))
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation("androidx.test:runner:1.6.2")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}
