# 墨匣（Moxiap）

跨平台 AI 小说创作工具，一套 Flutter 代码覆盖 Windows 客户端、Android APP 与 iOS APP。

> **当前阶段**：优先交付 Windows 与 Android 两端（含签名与发布方案）；**iOS 签名暂缓**，代码结构保留，后续可随时启用。

## 功能概览

| 模块 | 说明 |
|------|------|
| 作品 | 作者自己的书：新建（类型下拉 + 起点式标签多选）、删除；点击进入章节编辑器 |
| 写作编辑器 | 章节管理、正文编辑、自动/手动保存、**AI 流式续写**（预览后插入正文）；码字设置支持字号、行距、宣纸/护眼绿/暖米/夜间四种背景、宋体/黑体与首行缩进 |
| 设定生成 | 书名、角色名、角色背景、性格、关系、地名、势力、功法、丹药、武器等命名与生成，结果可入库 |
| 大纲系统 | 大纲 → 细纲 → 章节纲三级结构；列表 / 导图视图；导出 Xmind、Markdown、OPML |
| 拆书 | 导入 TXT / Markdown / DOCX / EPUB 或粘贴正文，**自动识别目录（卷 → 章）**，可勾选章节或整卷只分析指定范围；AI 逆向拆解人物、主线与暗线、时间线、世界观、分卷大纲、伏笔与结构风险；支持自动 / 自定义段数 / 按卷拆分，超长文本连续切块逐段分析；导出 Xmind、Markdown、OPML、JSON |
| 市场 | 9 家平台：起点、七猫、17K、塔读榜单直读，番茄、晋江、纵横、飞卢、刺猬猫提供官方入口；**跨平台搜索**书名 / 作者 / 题材；榜单附题材分布、平均字数、短书占比 |
| 书架 | 读者视角的收藏：市场书籍一键加入（需先授权平台账号，只在本机记录授权状态、不保存密码）、导入本机书（txt 自动识别 UTF-8 / GBK / GB18030，无需手动转码）；阅读器按目录分章渲染，支持书签、阅读进度、打开原书页与直接送进拆书 |
| 系统设置 | AI 模型配置、用量额度、云同步、版本记录（含安卓下载二维码）、应用内更新（github.com 不通时自动走 GitHub API 下载）、用户管理（超管）、个人资料与安全、界面自定义（仅桌面）、墨匣内核 |
| 墨匣内核 | 内置 10 种小说类型，统一驱动命名风格、设定范畴、大纲模板与 AI 指令生成 |
| 权限 | 超级管理员 / 管理员 / 普通用户三级；用户管理入口仅超管可见 |
| 存储 | 本地 SQLite 优先，可选 REST 云同步（带变更队列与时间戳冲突处理）；**所有内容按账号隔离**：作品、大纲、设定、拆书档案、书架、书签、AI 配置互不可见 |

## 技术栈

- Flutter 3.50+ / Dart 3.14+（CI 固定 3.50.1）
- flutter_riverpod（状态管理）
- sqflite + sqflite_common_ffi（本地数据库，桌面端走 FFI）
- http（OpenAI 兼容协议 AI 客户端 / 云同步）
- archive + file_picker（Xmind 导出）
- shared_preferences（偏好设置与会话）

## 快速开始

> 本机（生成此项目的机器）未安装 Flutter SDK / Java / Android SDK，无法直接编译。请在具备环境的机器上执行以下步骤。

### 1. 环境要求

- Flutter 3.50+（Dart 3.14+）
- Windows 桌面构建：Visual Studio 2022（C++ 桌面开发工作负载）、CMake
- Android 构建：JDK 17、Android SDK（API 34+）
- iOS 构建（暂缓，本阶段可忽略）：macOS + Xcode 15+ + CocoaPods

### 2. 生成平台脚手架

本项目只包含跨平台 Dart 代码。首次构建前，在项目根目录执行：

```bash
flutter create --platforms=windows,android --project-name moxiap --org com.moxiap .
```

> 后续需要启用 iOS 时，把命令中的平台参数改回 `windows,android,ios`，并按 `docs/SIGNING.md` 第三节完成签名。

Windows 用户可直接运行：

```powershell
.\scripts\bootstrap.ps1
```

该命令会生成 `android/`、`windows/` 目录，不会覆盖已有的 `lib/` 代码。

### 3. 安装依赖并运行

```bash
flutter pub get
flutter run -d windows      # 或 android / ios
```

### 4. 首次启动

不再内置默认账号：首次启动会引导你创建自己的管理员用户名与密码（至少 6 位），
账号只保存在本机数据库；忘记密码需用数据库工具重置或联系维护者。

### 5. AI 配置

进入「系统设置 → AI 模型配置」，添加模型：

- 腾讯混元：`https://api.hunyuan.cloud.tencent.com/v1`，模型 `hunyuan-turbo`
- DeepSeek：`https://api.deepseek.com/v1`，模型 `deepseek-chat`
- OpenAI：`https://api.openai.com/v1`，模型 `gpt-4o-mini`

填入你自己的 API Key 并设为默认，即可使用续写与设定生成。

## 签名与出包

1. 本地生成签名材料：`python scripts/generate_signing_materials.py`
2. 一键写入 GitHub Secrets：`.\scripts\setup_github_secrets.ps1`（需先 `gh auth login`）
3. 推送 `v*` 标签，CI 自动产出已签名安装包

详见：

- `docs/CI_SIGNING.md` — **CI 自动签名出包**（Secrets 配置、触发方式、产物获取）
- `docs/WINDOWS_SIGNING.md` — **Windows 正式签名路径**（PFX / Azure Trusted Signing / 腾讯云）
- `docs/BUILD.md` — 构建命令与常见问题
- `docs/SIGNING.md` — 代码签名与腾讯生态资源建议
- `docs/SYNC_API.md` — 云同步服务协议
- `docs/PRD.md` — 产品需求文档

## 目录结构

```
moxiap/
├── lib/
│   ├── main.dart / app.dart
│   ├── core/            常量、主题、加密、数据库引导
│   ├── data/            数据模型、数据库、统一仓储
│   ├── domain/kernel/   墨匣内核（小说类型、Prompt 模板、创作规则）
│   ├── services/        AI、认证、同步、更新服务
│   ├── providers/       Riverpod 状态
│   └── features/        auth / shell / library / editor / generator / outline / settings
├── scripts/             脚手架、构建、签名材料生成与 Secrets 配置脚本
├── signing/             本地签名材料（已 gitignore，绝不入库）
├── .github/workflows/   CI 签名出包工作流
└── docs/                PRD、构建、签名、同步协议
```
