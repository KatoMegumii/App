$ErrorActionPreference = "Stop"

$env:JAVA_HOME = "C:\Users\Megumi\dev\jdk-17"
$env:ANDROID_HOME = "C:\Users\Megumi\dev\android-sdk"
$env:ANDROID_SDK_ROOT = "C:\Users\Megumi\dev\android-sdk"
$env:PATH = "C:\Users\Megumi\dev\flutter\bin;$env:JAVA_HOME\bin;$env:ANDROID_HOME\platform-tools;$env:ANDROID_HOME\cmdline-tools\latest\bin;$env:PATH"

$srcDir = "C:\Users\Megumi\.gemini\antigravity\scratch\my-ios-app\轻阅读"
$buildDir = "C:\Users\Megumi\dev\qingread_build"
$outApk = "C:\Users\Megumi\.gemini\antigravity\scratch\my-ios-app\qingread-android.apk"

New-Item -ItemType Directory -Force -Path $buildDir | Out-Null

# Sync pubspec.yaml, lib/, assets/ without wiping Gradle build cache
Copy-Item -Path "$srcDir\pubspec.yaml" -Destination "$buildDir\pubspec.yaml" -Force
if (Test-Path "$buildDir\lib") { Remove-Item -Recurse -Force "$buildDir\lib" }
Copy-Item -Path "$srcDir\lib" -Destination "$buildDir\lib" -Recurse -Force
if (Test-Path "$srcDir\assets") {
    if (Test-Path "$buildDir\assets") { Remove-Item -Recurse -Force "$buildDir\assets" }
    Copy-Item -Path "$srcDir\assets" -Destination "$buildDir\assets" -Recurse -Force
}

Set-Location $buildDir

if (!(Test-Path "$buildDir\android")) {
    flutter create --platforms=android,ios --org com.katomegumii --project-name qingread .
    if (Test-Path "$buildDir\test") { Remove-Item -Recurse -Force "$buildDir\test" }

    # Patch AndroidManifest.xml
    $manifestPath = "$buildDir\android\app\src\main\AndroidManifest.xml"
    $manifest = Get-Content -Path $manifestPath -Raw -Encoding UTF8
    if ($manifest -notmatch "android\.permission\.INTERNET") {
        $manifest = $manifest -replace "<application", "    <uses-permission android:name=`"android.permission.INTERNET`"/>`n    <application"
    }
    $manifest = [regex]::Replace($manifest, 'android:label="[^"]*"', 'android:label="轻阅读"', 1)
    if ($manifest -notmatch "usesCleartextTraffic") {
        $manifest = $manifest -replace "<application", "<application`n        android:usesCleartextTraffic=`"true`""
    }
    Set-Content -Path $manifestPath -Value $manifest -Encoding UTF8

    # Patch android/build.gradle.kts for compileSdk 36 plugin compatibility
    $ktsPath = "$buildDir\android\build.gradle.kts"
    if (Test-Path $ktsPath) {
        $orig = Get-Content -Path $ktsPath -Raw -Encoding UTF8
        if ($orig -notmatch "setCompileSdk") {
            $patch = @"
subprojects {
    afterEvaluate {
        if (plugins.hasPlugin("com.android.library")) {
            val ext = extensions.findByName("android")
            if (ext != null) {
                try {
                    ext.javaClass.getMethod("setCompileSdk", Integer::class.java).invoke(ext, 36)
                } catch (_: Exception) {
                    try {
                        ext.javaClass.getMethod("compileSdkVersion", Int::class.javaPrimitiveType).invoke(ext, 36)
                    } catch (_: Exception) {}
                }
            }
        }
    }
}

"@
            $marker = 'subprojects {' + "`r`n" + '    project.evaluationDependsOn(":app")'
            $markerLf = 'subprojects {' + "`n" + '    project.evaluationDependsOn(":app")'
            if ($orig.Contains($marker)) {
                $orig = $orig.Replace($marker, $patch + $marker)
            } elseif ($orig.Contains($markerLf)) {
                $orig = $orig.Replace($markerLf, $patch + $markerLf)
            } else {
                $orig = $orig + "`n" + $patch
            }
            Set-Content -Path $ktsPath -Value $orig -Encoding UTF8
        }
    }

    flutter pub get
    dart run flutter_launcher_icons
} else {
    flutter pub get
}

flutter build apk --release --target-platform android-arm64
Copy-Item -Path "$buildDir\build\app\outputs\flutter-apk\app-release.apk" -Destination $outApk -Force
Write-Host ""
Write-Host "APK built successfully: $outApk" -ForegroundColor Green
