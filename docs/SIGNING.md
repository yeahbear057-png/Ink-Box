# 墨匣 · 代码签名与安装信任指南

> **阶段范围**：本阶段优先完成 **Windows 与 Android** 两端的受信任签名；**iOS 签名暂缓**，相关章节保留供后续启用时参考。三端代码与构建脚本保持完整，随时可启用。

目标：已启用平台的安装包使用受信任证书签名，避免安装时弹出"未知开发者 / 不信任 / 已阻止"风险提示。

## 一、Windows 客户端

### 1. 证书选择

- 使用 **EV 代码签名证书（Extended Validation Code Signing Certificate）**。EV 证书能立即建立 Microsoft SmartScreen 信誉，避免"Windows 已保护你的电脑"警告。
- 证书可由受信任 CA（DigiCert、Sectigo、GlobalSign 等）签发；国内采购可通过腾讯云「代码签名证书」相关服务或 CA 代理商办理，符合"优先腾讯资源"的倾向。
- 证书以硬件令牌（USB Token / HSM）形式交付，私钥不可导出。腾讯云也有云端签名服务（云 HSM + 签名 API）可选。

### 2. 签名命令

在 CI 或本机安装证书后，使用 SignTool：

```powershell
signtool sign /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 ^
  /sha1 <证书指纹> "build\windows\runner\Release\Moxiap.exe"
```

对安装程序同样签名：

```powershell
signtool sign /fd SHA256 /tr http://timestamp.digicert.com /td SHA256 ^
  /sha1 <证书指纹> "Moxiap-Setup.exe"
```

- `/tr` 指定 RFC3161 时间戳服务器，保证证书过期后签名仍有效。
- 签名后用 `signtool verify /pa` 验证。

## 二、Android APP

### 1. 生成正式签名密钥

```bash
keytool -genkeypair -v -keystore moxiap-release.jks ^
  -alias moxiap -keyalg RSA -keysize 2048 -validity 10000
```

### 2. 配置签名

将 `scripts/key.properties.example` 复制为 `android/key.properties` 并填写密码与路径，
然后在 `android/app/build.gradle`（由 `flutter create` 生成）中加入 signingConfigs：

```groovy
def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))
}

android {
    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile file(keystoreProperties['storeFile'])
            storePassword keystoreProperties['storePassword']
        }
    }
    buildTypes {
        release {
            signingConfig signingConfigs.release
        }
    }
}
```

> `key.properties` 与 `.jks` 必须加入 `.gitignore`，严禁提交到仓库。

### 3. 分发渠道

- 国内优先通过**腾讯应用宝**等可信应用商店分发，系统会对商店来源应用降低风险提示。
- 若直接分发 APK，请保持签名密钥稳定（同一包名必须使用同一密钥更新），并在应用内提供官方下载页与校验信息。
- Google Play 上架使用 Play App Signing，按控制台指引上传 AAB。

## 三、iOS APP（暂缓，暂不执行）

> 本阶段跳过 iOS 签名与上架。以下代码与步骤保留，待后续需要 iOS 发布时按此执行即可。
> 当前若需在 iOS 设备上调试，可直接使用 Xcode 的免费 Apple ID 个人团队签名（Development 签名，7 天有效期），无需走正式发布流程。

### 1. 开发者账号

- 加入 Apple Developer Program（个人 / 组织），获得签名证书与描述文件。
- 组织账号建议同时申请 **Developer ID Application** 证书（用于 Mac 端分发）与 **Apple Distribution** 证书（用于 iOS 上架）。

### 2. Xcode 配置

在 `ios/Runner.xcworkspace` 中：

- Signing & Capabilities → Team 选择你的开发者团队
- Bundle Identifier 与 App Store Connect 中创建的 App ID 一致（`com.moxiap.moxiap`）
- 开启所需 Capabilities（如 Associated Domains、Push Notifications，按后续需求）

### 3. 构建与公证

- App Store 分发：`flutter build ipa --release --export-method app-store-connect`，通过 Xcode Organizer 或 Transporter 上传。
- 企业/内部分发：使用 `--export-method enterprise`，并确保设备 UDID 在描述文件中。
- 若后续提供 macOS 版本并通过官网分发，需执行公证：

```bash
xcrun notarytool submit Moxiap.dmg --apple-id <AppleID> --team-id <TeamID> --password <App专用密码> --wait
xcrun stapler staple Moxiap.dmg
```

公证后的 DMG 在 macOS 上不会提示"无法打开，因为来自身份不明的开发者"。

## 四、腾讯生态资源建议

| 需求 | 建议资源 |
|------|----------|
| Windows 信任签名 | 腾讯云代码签名证书 / 云 HSM 签名服务 |
| Android 分发 | 腾讯应用宝（可信渠道，降低安装风险提示） |
| AI 能力 | 腾讯云混元大模型 OpenAI 兼容接口（用户在设置中自带 Key 填入） |
| 云同步 | 腾讯云函数 SCF + API 网关，实现 `SYNC_API.md` 协议 |
| 崩溃/运营分析 | 腾讯云监控或自建埋点（需隐私政策配合） |

## 五、证书与密钥保管

- 私钥绝不入库、不进聊天记录、不明文放在构建脚本中；CI 使用 Secret 变量注入。
- 建立证书到期提醒（提前 60 天续期）。
- 每次发布记录：版本号、签名证书指纹、构建时间、产物哈希。
