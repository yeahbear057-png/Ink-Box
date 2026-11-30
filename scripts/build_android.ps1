# Moxiap - Android release build
$ErrorActionPreference = "Stop"
flutter clean
flutter pub get
flutter analyze
flutter build apk --release --split-per-abi
flutter build appbundle --release
Write-Host "== APK: build\app\outputs\flutter-apk =="
Write-Host "== AAB: build\app\outputs\bundle\release =="
