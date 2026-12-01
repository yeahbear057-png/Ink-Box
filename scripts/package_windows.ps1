# Moxiap - sign Windows EXE, build installer, emit checksums.
param(
    [Parameter(Mandatory = $true)][string]$ReleaseDir,
    [string]$CertPath = "",
    [string]$CertPassword = "",
    [string]$Thumbprint = "",
    [string]$TimestampUrl = "http://timestamp.digicert.com",
    [string]$Version = "1.0.0",
    # Azure Trusted Signing 等外部签名模式：EXE/安装程序已由外部签好，此处只打包
    [switch]$SkipSign,
    # 外部签名可能发生在打包之后，此时跳过哈希，最后单独生成
    [switch]$SkipHash
)

$ErrorActionPreference = "Stop"

function Get-SignTool {
    $candidates = Get-ChildItem -Path "C:\Program Files (x86)\Windows Kits\10\bin" -Recurse -Filter signtool.exe -ErrorAction SilentlyContinue
    if (-not $candidates) {
        $candidates = Get-ChildItem -Path "C:\Program Files\Windows Kits\10\bin" -Recurse -Filter signtool.exe -ErrorAction SilentlyContinue
    }
    $tool = $candidates | Where-Object { $_.FullName -like "*\x64\*" } | Select-Object -First 1
    if (-not $tool) { throw "未找到 signtool.exe，请确认已安装 Windows SDK" }
    return $tool.FullName
}

function Invoke-Sign {
    param([string]$File)
    if (-not (Test-Path $File)) { throw "待签名文件不存在: $File" }
    $signtool = Get-SignTool
    $args = @("sign", "/fd", "SHA256", "/f", $CertPath, "/tr", $TimestampUrl, "/td", "SHA256")
    if ($CertPassword) { $args += @("/p", $CertPassword) }
    if ($Thumbprint) { $args += @("/sha1", $Thumbprint) }
    $args += $File
    Write-Host "签名: $File"
    & $signtool @args
    if ($LASTEXITCODE -ne 0) { throw "签名失败: $File" }
}

# ---------------------------------------------------------------- 校验输入
if (-not $SkipSign -and -not (Test-Path $CertPath)) { throw "证书文件不存在: $CertPath" }
if (-not (Test-Path $ReleaseDir)) { throw "Release 目录不存在: $ReleaseDir" }

$exe = Join-Path $ReleaseDir "moxiap.exe"
if (-not (Test-Path $exe)) {
    $exe = Get-ChildItem -Path $ReleaseDir -Filter "*.exe" | Select-Object -First 1
    if (-not $exe) { throw "Release 目录中未找到 exe" }
    $exe = $exe.FullName
}

$dist = Join-Path (Get-Location) "dist"
New-Item -ItemType Directory -Force -Path $dist | Out-Null

# ---------------------------------------------------------------- 签名 EXE
if (-not $SkipSign) { Invoke-Sign -File $exe }

# ---------------------------------------------------------------- 打包便携版 zip
$zip = Join-Path $dist "Moxiap-$Version-portable-win-x64.zip"
Compress-Archive -Path (Join-Path $ReleaseDir "*") -DestinationPath $zip -Force
Write-Host "便携版: $zip"

# ---------------------------------------------------------------- 生成安装程序（若环境有 Inno Setup）
$iss = Join-Path (Get-Location) "scripts\installer.iss"
$setupExe = $null
if (Test-Path $iss) {
    $iscc = "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"
    if (-not (Test-Path $iscc)) { $iscc = "C:\Program Files\Inno Setup 6\ISCC.exe" }
    if (Test-Path $iscc) {
        $absReleaseDir = (Resolve-Path $ReleaseDir).Path
        & $iscc "/DMyAppVersion=$Version" "/DRelativeReleaseDir=$absReleaseDir" $iss
        if ($LASTEXITCODE -ne 0) { throw "Inno Setup 编译失败" }
        $setupExe = Get-ChildItem -Path $dist -Filter "*Setup*.exe" | Select-Object -First 1
        if (-not $setupExe) {
            Write-Warning "Inno Setup 编译完成，但未在 $dist 找到安装包，请检查 installer.iss 的 OutputDir"
        } elseif (-not $SkipSign) {
            Invoke-Sign -File $setupExe.FullName
        }
    } else {
        Write-Host "未找到 Inno Setup，跳过安装包生成（仅产出便携版 zip）"
    }
} else {
    Write-Host "未找到 installer.iss，跳过安装包生成"
}

# ---------------------------------------------------------------- 输出哈希
if (-not $SkipHash) {
    $hashFile = Join-Path $dist "SHA256SUMS.txt"
    "" | Set-Content -Path $hashFile -Encoding UTF8
    Get-ChildItem -Path $dist -File | Where-Object { $_.Name -ne "SHA256SUMS.txt" } | ForEach-Object {
        $hash = (Get-FileHash -Algorithm SHA256 -Path $_.FullName).Hash
        "$hash  $($_.Name)" | Add-Content -Path $hashFile -Encoding UTF8
    }
    Write-Host "校验和: $hashFile"
    Get-Content $hashFile
}
