plugins {
  id("com.android.application")
}

android {
  namespace = "br.etec.robocam"
  compileSdk = 37

  defaultConfig {
    applicationId = "br.etec.robocam"
    minSdk = 21
    // 35: Android 17 asks a runtime permission to reach the local network when targeting 37
    targetSdk = 35
    versionCode = 7
    versionName = "1.6"
  }
  buildTypes {
    release {
      isMinifyEnabled = false
      signingConfig = signingConfigs.getByName("debug")
    }
  }
  compileOptions {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
  }
}

kotlin {
  compilerOptions {
    jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
  }
}

dependencies {
  implementation("com.github.pedroSG94.RootEncoder:library:2.8.2")
  testImplementation("junit:junit:4.13.2")
}
