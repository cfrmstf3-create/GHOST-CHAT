# GHOST CHAT — Obfuscated Release Build (APK + Play Store AAB with Dart + R8 Obfuscation)
$ErrorActionPreference = 'Stop'
$env:JAVA_HOME = 'C:\src\jdk17\jdk-17.0.21.1+2'
$env:ANDROID_HOME = 'C:\src\android-sdk'
$env:ANDROID_SDK_ROOT = 'C:\src\android-sdk'
$env:Path = "$env:JAVA_HOME\bin;C:\src\flutter\bin;C:\src\android-sdk\platform-tools;$env:Path"

Set-Location 'c:\Users\PC\Desktop\GHOST-CHAT-main\ghost_chat'
New-Item -ItemType Directory -Force 'build\app\outputs\symbols' | Out-Null

Write-Host 'Building obfuscated Release APK...' -ForegroundColor Cyan
flutter build apk --release --obfuscate --split-debug-info=build/app/outputs/symbols

Write-Host 'Building obfuscated Play Store AAB...' -ForegroundColor Cyan
flutter build appbundle --release --obfuscate --split-debug-info=build/app/outputs/symbols

Copy-Item 'build\app\outputs\flutter-apk\app-release.apk' 'C:\Users\PC\Desktop\GHOST_CHAT_v4.3.0.apk' -Force
Copy-Item 'build\app\outputs\bundle\release\app-release.aab' 'C:\Users\PC\Desktop\GHOST_CHAT_v4.3.0_PlayStore.aab' -Force
Write-Host 'DONE: Obfuscated APK & AAB copied to Desktop (symbols saved in build/app/outputs/symbols).' -ForegroundColor Green
