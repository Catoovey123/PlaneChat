# Build PlaneChat debug APK (Windows). Needs JDK 17 + Android SDK.
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
if (Test-Path ".\gradlew.bat") {
    .\gradlew.bat :app:assembleDebug :app:testDebugUnitTest
} else {
    Write-Host "No gradle wrapper (not vendored); using system gradle."
    gradle :app:assembleDebug :app:testDebugUnitTest
}
if ($LASTEXITCODE -ne 0) { throw "gradle build failed" }
Write-Host "APK: app\build\outputs\apk\debug\app-debug.apk"
