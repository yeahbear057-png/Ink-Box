# 为 dist 目录生成 SHA256SUMS.txt（用于外部签名发生在打包之后的流程）
param([string]$DistDir = "dist")

$ErrorActionPreference = "Stop"
if (-not (Test-Path $DistDir)) { throw "目录不存在: $DistDir" }

$hashFile = Join-Path $DistDir "SHA256SUMS.txt"
"" | Set-Content -Path $hashFile -Encoding UTF8
Get-ChildItem -Path $DistDir -File | Where-Object { $_.Name -ne "SHA256SUMS.txt" } | ForEach-Object {
    $hash = (Get-FileHash -Algorithm SHA256 -Path $_.FullName).Hash
    "$hash  $($_.Name)" | Add-Content -Path $hashFile -Encoding UTF8
}

Write-Host "校验和已生成: $hashFile"
Get-Content $hashFile
