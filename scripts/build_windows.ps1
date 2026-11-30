# Moxiap - Windows release build
$ErrorActionPreference = "Stop"
flutter clean
flutter pub get
flutter analyze
flutter build windows --release
Write-Host "== Output: build\windows\runner\Release =="
