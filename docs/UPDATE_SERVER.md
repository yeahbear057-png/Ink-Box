# 墨匣 · 应用内更新说明

墨匣 1.1.3 起，更新地址**内置在安装包里**，用户不需要填任何配置：进「版本更新记录」页自动查一次，点「检查更新」再查一次。启动时静默检查一次，运行期间每 6 小时一次，回到前台若距上次超过 1 小时也会补查。

客户端只做两件事：读版本清单判断有没有新版，按清单里的地址下载对应平台安装包。服务端不需要写任何接口，一个静态 JSON 文件就够。

## 一、清单地址（内置，按顺序尝试）

| 顺序 | 地址 | 说明 |
| --- | --- | --- |
| 1 | `https://raw.githubusercontent.com/yeahbear057-png/Ink-Box/main/update/version.json` | 直连、不缓存，最快看到新版本 |
| 2 | `https://cdn.jsdelivr.net/gh/yeahbear057-png/Ink-Box@main/update/version.json` | CDN 兜底；`@main` 约有 12 小时缓存 |
| 3 | `https://api.github.com/repos/yeahbear057-png/Ink-Box/contents/update/version.json` | GitHub Contents API，内容多包一层 base64，客户端会自动解包 |

定义在 `lib/core/constants.dart` 的 `AppConstants.updateManifestUrls`。前一个失败（解析不到、超时、404、内容不对）就换下一个，三个都失败时提示「已依次尝试 3 个镜像地址」并给出具体原因。

## 二、version.json 格式

```json
{
  "version": "1.1.3",
  "notes": "1.1.3 — 检查更新已内置地址……",
  "downloads": {
    "android": "https://github.com/.../releases/download/v1.1.3/Moxiap-1.1.3-Android-arm64.apk",
    "windows": "https://github.com/.../releases/download/v1.1.3/Moxiap-1.1.3-Setup-win-x64.exe"
  },
  "downloadUrl": "https://.../fallback"
}
```

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `version` | 是 | 最新版本号，必须大于客户端内置版本才会提示 |
| `notes` | 否 | 更新说明，显示在弹窗与「版本更新记录」里 |
| `downloads.android` | 否 | Android 安装包（`.apk`） |
| `downloads.windows` | 否 | Windows 安装包（`.exe` / `.msi`；`.zip` 会定位到文件由用户手动解压） |
| `downloadUrl` | 否 | 平台专属地址缺失时的兜底 |

版本号按 `主.次.修订` 比较，`1.0.10` 大于 `1.0.9`；`+build` 与 `-beta` 后缀会被忽略。

## 三、发版流程

1. 改 `pubspec.yaml` 的 `version`，以及 `lib/core/constants.dart` 的 `appVersion`、`buildNumber`、`versionLog`；
2. 提交并打 tag（如 `v1.1.4`）。CI 构建两端产物后，`publish` job 会自动建 Release（`v1.1.4`），把安装包统一命名为 `Moxiap-<版本>-*` 并附上 `SHA256SUMS.txt`，不需要把产物下载回本机；
3. 等 Release 出现后，更新 `update/version.json`：版本号、`notes`、`downloads` 两个地址指向刚发布的资产（`scripts/publish_release.py --out update/version.json` 可一步完成；本地没有产物文件时，手写这两个 URL 亦可）；
4. 提交 `update/version.json` 并推送；
5. 已安装的客户端最迟 6 小时内收到提示，或用户手动点「检查更新」立刻收到。

> 顺序很重要：**先确认 Release 资产可下载，再推清单**。反过来会让用户看到一个「有新版本」但下载 404 的提示。

脚本会先校验 `SHA256SUMS.txt`，哈希不符直接退出，不会写出指向坏包或空地址的清单。不加 `--upload-github` 时，`downloads` 会写成 `{endpoint}/releases/<文件名>`，需要自己把安装包放到该目录。

## 四、平台注意事项

### Android

- 首次安装需在系统设置中允许「墨匣」安装未知应用，应用会自动跳转授权页；
- 下载目录为应用外部私有目录 `Android/data/com.moxiap.moxiap/files/MoxiapUpdates/`，通过 FileProvider 交给系统安装器，无需存储权限；
- 安装包必须与已安装版本使用同一签名，否则系统会拒绝覆盖安装。

### Windows

- `.exe` / `.msi` 会直接调起安装程序；
- `.zip` 便携包会下载并在资源管理器中定位文件，需用户退出墨匣后解压覆盖；
- 自签名证书首次运行仍会提示「未知发布者」，正式分发建议使用 EV 证书或 Azure Trusted Signing。

## 五、想换托管怎么办

把 `AppConstants.updateManifestUrls` 换成一个自己的地址（COS / OSS / Nginx 静态目录均可）再发一版即可，其它逻辑不用动。建议保留至少一条 GitHub 地址做兜底。

## 六、排查

「检查更新」失败时页面会显示具体原因，按提示判断：

- **域名无法解析** → 该地址在当前网络不通，属正常回退场景，客户端会自动试下一个；
- **请求超时** → 网络慢或被墙，同上；
- **服务器没有这个文件（404）** → 清单路径写错，或还没提交到 `main`；
- **返回内容不是合法 JSON** → 命中了错误页或网页，检查地址是否被重定向；
- **JSON 缺少 version 字段** → 清单内容不完整。
