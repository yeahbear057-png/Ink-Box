#!/usr/bin/env bash
# Moxiap - iOS release build (macOS only)
set -e
flutter clean
flutter pub get
flutter analyze
flutter build ipa --release --export-method app-store-connect
echo "== Output: build/ios/ipa =="
