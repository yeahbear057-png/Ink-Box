# 墨匣 · 三端构建指南

## 0. 环境与目录说明

生成此项目的机器没有 Flutter / Java / Android SDK / Xcode，因此**没有预先生成平台目录**。
请先在有完整环境的机器上执行第 1 步，生成 `android/`、`windows/` 脚手架（iOS 暂缓，本阶段不生成）。

## 1. 生成平台脚手架

在项目根目录执行：

```bash
flutter create --platforms=windows,android --project-name moxiap --org com.moxiap .
```

Windows 可直接运行：

```powershell
.\scripts\bootstrap.ps1
```

> `flutter create` 会补全平台运行器，**不会覆盖**已有的 `lib/` 与 `pubspec.yaml`。
> 后续启用 iOS 时，将脚本中的 `--platforms=windows,android` 改为 `windows,android,ios`，并在 macOS 上运行 `scripts/bootstrap.sh`。

## 2. 安装依赖

```bash
flutter pub get
flutter analyze
```

## 3. Windows 客户端

环境：Visual Studio 2022（勾选「使用 C++ 的桌面开发」）、CMake。

```powershell
.\scripts\build_windows.ps1
```

产物：`build\windows\runner\Release\`

打包为安装程序（可选）：使用 Inno Setup 或 WiX Toolset 将 Release 目录封装为 `Moxiap-Setup.exe`，并按 `SIGNING.md` 做 EV 签名。

## 4. Android APP

环境：JDK 17、Android SDK（API 34+）。

```powershell
.\scripts\build_android.ps1
```

产物：

- `build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`
- `build\app\outputs\bundle\release\app-release.aab`

发布到应用宝等渠道时优先提交 AAB/APK 并按 `SIGNING.md` 配置正式签名。

## 5. iOS APP（暂缓，本阶段可跳过）

> 本阶段不产出 iOS 包，可直接跳到第 6 节。以下内容保留供后续启用时参考。
> 必须在 macOS + Xcode 环境下构建，Windows 无法产出 iOS 包。

```bash
bash scripts/build_ios.sh
```

产物：`build/ios/ipa/*.ipa`

如要分发到 App Store，使用 `--export-method app-store-connect`；企业内部分发使用 `--export-method enterprise` 并配合对应描述文件。

## 6. 常见问题

| 问题 | 处理 |
|------|------|
| `flutter analyze` 报 sqflite_common_ffi 相关错误 | 确认平台脚手架已生成，并执行 `flutter pub get` |
| Windows 编译找不到 Windows SDK | 安装 Visual Studio 2022 C++ 桌面开发工作负载 |
| Android 构建报 Java 版本错误 | 使用 JDK 17 |
| iOS 签名失败 | 在 Xcode 中选择正确 Team 与 Provisioning Profile |
| 桌面端数据库报 FFI 错误 | 确认 `DatabaseBootstrap.init()` 在 `runApp` 前调用（已在 `main.dart` 中处理） |

## 7. 云同步服务（可选）

如启用云同步，需要自行部署满足 `SYNC_API.md` 协议的 HTTP 服务，可使用腾讯云函数 / API 网关。未配置时应用完全离线运行。
