plugins {
    id("com.android.application")
    // KSP (Room) + kotlinx-serialization (DTOs del motor): versiones
    // fijadas a Kotlin 2.4.0 en settings.gradle.kts (apply false).
    id("com.google.devtools.ksp")
    id("org.jetbrains.kotlin.plugin.serialization")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    // applicationId NUEVO (decisión del usuario 2026-12-08 19:30 CST):
    // djfaraon.pocoyitube.music — app DISTINTA en Android, NO instala
    // encima de la versión Kotlin (com.aistudio.liquiddrop.vrmxkp).
    // Misma firma (keystore SHA-256 72:6B:…:90:42), así que Play Protect
    // la trata igual que a la Kotlin (diálogo "Instalar de todos modos").
    namespace = "djfaraon.pocoyitube.music"
    // Fase 2: compileSdk 37 FIJO (InnerTubeX 0.14.0 lo exige; el
    // workflow instala platforms;android-37.0). flutter.compileSdkVersion
    // es 36 y ya no basta.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "djfaraon.pocoyitube.music"
        // minSdk 24: lo exige el motor nativo (InnerTubeX / yt-dlp) en fase 2.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // versionCode/versionName vienen de pubspec.yaml (2.0.0+1).
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // SIN ndk.abiFilters propios (1.0, CI #168): con
        // --split-per-abi, AGP rechaza que convivan abiFilters y
        // splits ("Conflicting configuration"). No hacen falta:
        // el plugin de Flutter 3.47.9 ya configura las ABIs solo
        // (FlutterPlugin.configureAbis): sin split pone abiFilters
        // [armeabi-v7a, arm64-v8a, x86_64] para el universal, y
        // con split genera un APK por cada una de esas tres.
        // x86 (32 bits) ya no existe en Flutter, así que las .so
        // x86 de yt-dlp/ffmpeg quedan fuera del universal, como
        // debe ser: sin motor Flutter x86 la app no abriría ahí.
    }

    packaging {
        // Igual que la versión Kotlin: las .so de yt-dlp/ffmpeg usan el
        // empaquetado clásico.
        jniLibs {
            useLegacyPackaging = true
        }
    }

    signingConfigs {
        // FIRMA FIJA (mismo patrón que la versión Kotlin v1.5.1+):
        // el workflow decodifica el secreto KEYSTORE_BASE64 en
        // ~/.android/debug.keystore antes de compilar. Sin ese archivo,
        // el build local usa el debug keystore por defecto de Flutter.
        create("fixedDebug") {
            storeFile = file("${System.getProperty("user.home")}/.android/debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
        // OJO (2026-12-08 23:22 CST): el release del run #101 salió
        // firmado con OTRO certificado (8E:BB:…:01C), no con el fijo
        // (72:6B:…:90:42). La causa: el release usaba
        // signingConfigs.getByName("debug") (config "debug" por defecto
        // de AGP), que en CI resolvió a un debug keystore autogenerado
        // por el runner, NO a ~/.android/debug.keystore. Por eso el
        // release lleva config EXPLÍCITA con la misma ruta que
        // fixedDebug: sin esto, cada run firmaría el release con un
        // certificado distinto y las actualizaciones fallarían.
        create("fixedRelease") {
            storeFile = file("${System.getProperty("user.home")}/.android/debug.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }

    buildTypes {
        debug {
            val fixedKeystore = File(System.getProperty("user.home"), ".android/debug.keystore")
            if (fixedKeystore.exists()) {
                signingConfig = signingConfigs.getByName("fixedDebug")
            }
        }
        release {
            // Firma fija explícita (ver fixedRelease arriba). Antes
            // usaba la config "debug" de AGP y el run #101 firmó el
            // release con un certificado autogenerado distinto.
            // Fase 3.8: R8 APAGADO a propósito (igual que la app
            // Kotlin: isMinifyEnabled = false). El plugin de Flutter
            // prende R8 en release por defecto (FlutterPlugin.kt) y
            // sin reglas de keep rompe el init de Chaquopy/yt-dlp:
            // `ExceptionInInitializerError: class ta is not a
            // concrete class` en CADA arranque (el registro del
            // teléfono lo trae 3 veces, idéntico) — el motor era el
            // plan B muerto del resolve. El APK ya pesa 227 MB
            // (Python + ffmpeg): lo que R8 recorta del código Kotlin
            // no pesa. Si algún día se vuelve a prender R8, hay que
            // verificar que `motor yt-dlp: listo` siga saliendo en
            // el registro del teléfono.
            isMinifyEnabled = false
            isShrinkResources = false
            val fixedKeystore = File(System.getProperty("user.home"), ".android/debug.keystore")
            if (fixedKeystore.exists()) {
                signingConfig = signingConfigs.getByName("fixedRelease")
            } else {
                signingConfig = signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Dependencias del MOTOR nativo (fase 2), mismas versiones que la
// versión Kotlin (gradle/libs.versions.toml del proyecto Kotlin):
// SIN Compose, SIN Coil, SIN Firebase, SIN Cast (fase 5), SIN media3
// (fase 3, reproductor). Solo lo que necesita el motor para home,
// búsqueda y resolve: Room + DataStore + yt-dlp + InnerTubeX + Ktor.
dependencies {
    implementation("androidx.core:core-ktx:1.18.0")
    implementation("androidx.datastore:datastore-preferences:1.1.7")
    implementation("androidx.room:room-runtime:2.7.0")
    implementation("androidx.room:room-ktx:2.7.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.10.2")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.8.0")
    implementation("io.ktor:ktor-client-okhttp:3.6.0")
    implementation("io.ktor:ktor-client-content-negotiation:3.6.0")
    implementation("io.ktor:ktor-serialization-kotlinx-json:3.6.0")
    // InnerTubeX v0.14.0 (2026-12-17, igual que BitChord: artefacto
    // -android con prefijo v). Trae páginas parseadas, letras
    // sincronizadas de YTM y arreglos SABR/player; la API que usa
    // YoutubeDlRepository no cambió de firma.
    implementation("com.github.MetrolistGroup.innertubex:innertubex-android:v0.14.0")
    implementation("io.github.junkfood02.youtubedl-android:library:0.18.1")
    implementation("io.github.junkfood02.youtubedl-android:ffmpeg:0.18.1")
    // Reproductor (fase 3): ExoPlayer + MediaSession, mismas versiones
    // que la app Kotlin (media3 1.5.1). SIN media3-cast (fase 5).
    // MediaRouter SOLO para el selector de salida del sistema (fase
    // 3.5): teléfono/Bluetooth, sin Cast.
    implementation("androidx.mediarouter:mediarouter:1.7.0")
    // Salida de audio (fase 4): Google Cast con el Cast SDK de Google
    // (23.0.0, misma que Mornye y que la app Kotlin v1.12.0) +
    // media3-cast (CastPlayer, misma versión media3 1.5.1 que el
    // reproductor). DLNA/FCast NO van en esta versión.
    implementation("androidx.media3:media3-cast:1.5.1")
    implementation("com.google.android.gms:play-services-cast-framework:23.0.0")
    // AppCompat explícito (fase 3.6): el diálogo del selector de
    // salida (`ThemedChooserFragment`) usa
    // `Theme_AppCompat_Dialog` y `NormalTheme` desciende de
    // `Theme.AppCompat.Light.NoActionBar` (styles.xml): el tema
    // AppCompat COMPLETO con fondo opaco es lo que evita el crash
    // 3.5 (`IllegalArgumentException: background can not be
    // translucent: #0`). Misma versión que la que trae mediarouter
    // 1.7.0.
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("androidx.media3:media3-exoplayer:1.5.1")
    // +134: video con audio de verdad. Sin dash/hls, el manifiesto
    // que devuelve el resolve de video no se podía reproducir y
    // el video quedaba mudo; sin ui no hay PlayerView (superficie).
    implementation("androidx.media3:media3-exoplayer-dash:1.5.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.5.1")
    implementation("androidx.media3:media3-ui:1.5.1")
    implementation("androidx.media3:media3-session:1.5.1")
    // Fase 3.11 (pre-buffer): CacheDataSource/SimpleCache para el
    // primer pedazo de la siguiente rola (ver PlayerManager) y
    // StandaloneDatabaseProvider para el índice del caché.
    implementation("androidx.media3:media3-datasource:1.5.1")
    implementation("androidx.media3:media3-database:1.5.1")
    ksp("androidx.room:room-compiler:2.7.0")
}
