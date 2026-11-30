#!/usr/bin/env bash
# Moxiap - generate platform runners on macOS/Linux
set -e
echo "== Moxiap platform bootstrap =="
flutter --version
flutter create --platforms=windows,android --project-name moxiap --org com.moxiap .
echo "== Done. See docs/BUILD.md for next steps. =="
