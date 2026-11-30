# 墨匣 · CI 自动签名出包配置指南

推送 `v*` 标签即可在 GitHub Actions 上自动编译、签名并产出 **Windows 安装包 + Android 签名 APK/AAB**。iOS 签名暂缓，不在工作流内。

## 一、已为你准备好的材料

运行 `python scripts/generate_signing_materials.py` 后，`signing/` 目录下已生成：

| 文件 | 说明 |
|------|------|
| `moxiap-release.p12` | **Android 正式签名 keystore**（PKCS12，可直接上架，务必备份） |
| `ANDROID_KEYSTORE_BASE64.txt` | keystore 的 base64，用于 GitHub Secret |
| `moxiap-test-signing.pfx` | Windows 自签名测试证书（仅验证流程，不消除 SmartScreen 提示） |
| `WINDOWS_CERT_BASE64.txt` | 测试证书 base64 |
| `github-secrets.env` | 密码、别名等 Secrets 明文清单 |

`signing/` 已被 `.gitignore` 排除，不会被提交到仓库。**换电脑时请自行备份该目录**——Android keystore 丢失后无法为已有用户升级。

## 二、工作流文件

| 文件 | 作用 |
|------|------|
| `.github/workflows/release.yml` | 默认工作流：`v*` 标签触发，Android + Windows（PFX 签名）并行构建 |
| `.github/workflows/release-azure.yml` | 手动触发：Windows 使用 Azure Trusted Signing 云签名 |
| `scripts/setup_android_signing.py` | 注入 Android 正式签名配置（PKCS12） |
| `scripts/package_windows.ps1` | Windows EXE/安装包签名、打包、校验和 |
| `scripts/generate_checksums.ps1` | 云签名流程中最后生成校验和 |
| `scripts/installer.iss` | Inno Setup 安装包脚本 |
| `scripts/generate_signing_materials.py` | 生成本地签名材料 |
| `scripts/setup_github_secrets.ps1` | 一键把材料写入 GitHub Secrets |

Flutter 版本固定为 **3.50.1**（Dart 3.14.0，代码使用 CardThemeData / DropdownButtonFormField.initialValue 等较新 API），如需调整修改工作流中的 `FLUTTER_VERSION`。

## 三、配置 GitHub Secrets

### 方式 A：一键写入（推荐，需 GitHub CLI）

1. 安装 [GitHub CLI](https://cli.github.com/)，执行 `gh auth login`。
2. 在 GitHub 创建仓库并把项目推送上去。
3. 在项目根目录执行：

```powershell
.\scripts\setup_github_secrets.ps1
# 或指定仓库：.\scripts\setup_github_secrets.ps1 -Repo "你的账号/moxiap"
```

脚本会读取 `signing/` 下的材料，自动写入全部 Secrets。

### 方式 B：手动复制

进入仓库 **Settings → Secrets and variables → Actions → New repository secret**，按 `signing/github-secrets.env` 与两个 base64 文件填写：

| Secret | 来源 |
|--------|------|
| `ANDROID_KEYSTORE_BASE64` | `signing/ANDROID_KEYSTORE_BASE64.txt`（单行长文本） |
| `ANDROID_STORE_PASSWORD` | `github-secrets.env` |
| `ANDROID_KEY_ALIAS` | `github-secrets.env`（值为 `moxiap`） |
| `ANDROID_KEY_PASSWORD` | `github-secrets.env` |
| `WINDOWS_CERT_BASE64` | `signing/WINDOWS_CERT_BASE64.txt`（当前是测试证书） |
| `WINDOWS_CERT_PASSWORD` | `github-secrets.env` |
| `WINDOWS_CERT_THUMBPRINT` | 正式证书可选，测试证书留空 |

可选 Variable：`WINDOWS_TIMESTAMP_URL`，默认 `http://timestamp.digicert.com`。

## 四、触发构建

**推送标签：**

```bash
git tag v1.0.0
git push origin v1.0.0
```

**手动触发：** Actions 页面选择「墨匣 · 签名安装包构建」→ Run workflow。

## 五、获取产物

构建完成后在 Run 页面底部 **Artifacts** 下载：

- `moxiap-android`：按 ABI 分包 APK + AAB（使用正式 Android keystore 签名）
- `moxiap-windows`：签名 EXE、便携版 ZIP、`SHA256SUMS.txt`
- `moxiap-windows-cloud-signed`：Azure 云签名版本（手动运行 `release-azure.yml` 后产生）

## 六、验证签名

**Windows：**

```powershell
signtool verify /pa "Moxiap-1.0.0-Setup-win-x64.exe"
```

**Android：**

```bash
apksigner verify --print-certs app-arm64-v8a-release.apk
```

## 七、正式 Windows 签名

当前配置的自签名证书只能验证流程。要让用户安装时不弹"未知发布者"，必须换成 EV 级证书或云签名服务。三条路径（PFX / Azure Trusted Signing / 腾讯云）的完整操作步骤见 **[docs/WINDOWS_SIGNING.md](WINDOWS_SIGNING.md)**。

## 八、常见问题

- **`flutter analyze` 失败**：先在本机跑通 `flutter pub get && flutter analyze` 再推送。
- **Android 签名注入失败**：检查 4 个 Android Secrets 拼写、base64 是否为单行纯文本。
- **Windows 签名失败**：确认 PFX 密码正确、证书未过期；硬件令牌证书需改走云签名。
- **Inno Setup 缺失**：CI 镜像未预装时脚本自动跳过，仍产出便携版 ZIP。
- **Secret 写入失败**：确认 `gh auth login` 已登录且账号对目标仓库有 Admin 权限。

## 九、合规与安全

- 私钥/PFX **绝不入库**，只放 Secrets 与本地 `signing/`（已 gitignore）。
- 每次发布记录：版本号、证书指纹、构建时间、`SHA256SUMS.txt`。
- Android 包优先提交腾讯应用宝等可信渠道，进一步降低安装风险提示。
