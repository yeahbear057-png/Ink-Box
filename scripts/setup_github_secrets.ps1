<#
.SYNOPSIS
  把 signing/ 目录中的签名材料一键写入 GitHub 仓库 Secrets。

.DESCRIPTION
  需要本机已安装 GitHub CLI（gh）并完成登录。
  先运行 scripts/generate_signing_materials.py 生成材料，再运行本脚本。

.EXAMPLE
  .\scripts\setup_github_secrets.ps1
  .\scripts\setup_github_secrets.ps1 -Repo "yourname/moxiap"
#>

param(
  [string]$Repo = ""
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
  throw "未找到 GitHub CLI（gh）。请先安装：https://cli.github.com/ 然后执行 gh auth login"
}

$login = & gh api user --jq .login 2>$null
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($login)) {
  throw "GitHub CLI 尚未登录，请先执行：gh auth login"
}
Write-Host "GitHub 账号：$login"

$signingDir = Join-Path (Split-Path -Parent $PSScriptRoot) "signing"
$envFile = Join-Path $signingDir "github-secrets.env"
if (-not (Test-Path $envFile)) {
  throw "缺少 $envFile，请先运行：python scripts/generate_signing_materials.py"
}

$values = @{}
foreach ($line in (Get-Content $envFile -Encoding UTF8)) {
  if ($line.StartsWith("#") -or -not $line.Contains("=")) { continue }
  $parts = $line.Split("=", 2)
  $values[$parts[0]] = $parts[1]
}

$androidB64 = (Get-Content (Join-Path $signingDir "ANDROID_KEYSTORE_BASE64.txt") -Raw -Encoding ASCII).Trim()
$windowsB64 = (Get-Content (Join-Path $signingDir "WINDOWS_CERT_BASE64.txt") -Raw -Encoding ASCII).Trim()

$secrets = [ordered]@{
  "ANDROID_KEYSTORE_BASE64" = $androidB64
  "ANDROID_STORE_PASSWORD"  = $values["ANDROID_STORE_PASSWORD"]
  "ANDROID_KEY_ALIAS"       = $values["ANDROID_KEY_ALIAS"]
  "ANDROID_KEY_PASSWORD"    = $values["ANDROID_KEY_PASSWORD"]
  "WINDOWS_CERT_BASE64"     = $windowsB64
  "WINDOWS_CERT_PASSWORD"   = $values["WINDOWS_CERT_PASSWORD"]
}

$ghArgs = @()
if ($Repo) { $ghArgs = @("--repo", $Repo) }

foreach ($name in $secrets.Keys) {
  $value = $secrets[$name]
  if ([string]::IsNullOrWhiteSpace($value)) { throw "缺少密钥值：$name" }
  & gh secret set $name --body $value @ghArgs
  if ($LASTEXITCODE -ne 0) { throw "写入 Secret 失败：$name" }
  Write-Host "已写入 Secret：$name"
}

Write-Host ""
Write-Host "配置完成。推送 v* 标签或在 Actions 页面手动触发即可出包。"
Write-Host "提醒：当前 Windows 证书为自签名测试证书，仅用于验证流程，不能消除 SmartScreen 提示。"
