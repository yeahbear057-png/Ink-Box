# Moxiap - generate platform runners on Windows
$ErrorActionPreference = "Stop"
Write-Host "== Moxiap platform bootstrap =="
flutter --version
flutter create --platforms=windows,android --project-name moxiap --org com.moxiap .
Write-Host "== Done. See docs/BUILD.md for next steps. =="
