# 更新清单（应用内自动更新用）

这个目录只放一个文件：`version.json`。客户端把下面两个地址内置在安装包里，按顺序尝试，第一个成功即用：

1. `https://raw.githubusercontent.com/yeahbear057-png/Ink-Box/main/update/version.json`（直连，不缓存）
2. `https://cdn.jsdelivr.net/gh/yeahbear057-png/Ink-Box@main/update/version.json`（CDN 兜底）

客户端只做两件事：读这个 JSON 判断版本、按 `downloads` 里的地址下载对应平台安装包。所以**发版不需要改客户端**，改这个文件即可。

## 字段

| 字段 | 说明 |
| --- | --- |
| `version` | 最新版本号，必须大于客户端内置版本才会提示（按 `主.次.修订` 比较，忽略 `+build`） |
| `notes` | 更新说明，直接显示在弹窗和「版本更新记录」里 |
| `downloads.android` | Android 安装包地址（`.apk`） |
| `downloads.windows` | Windows 安装包地址（`.exe` / `.msi`；`.zip` 会定位到文件请用户手动解压） |
| `downloadUrl` | 兜底地址，平台专属地址缺失时使用（可省略） |

安装包本体放在 GitHub Release 里，`downloads` 填 Release 资源直链，仓库不会被二进制撑大。

## 发版流程

```bash
# 1) 改版本号并推送，等 CI 出包
#    pubspec.yaml: version: 1.1.3+9
#    lib/core/constants.dart: appVersion / buildNumber / versionLog

# 2) 产物下载后，建 Release + 上传安装包 + 直接写回本文件
python scripts/publish_release.py --version 1.1.3 \
  --dir build_output_v6/deliver \
  --repo yeahbear057-png/Ink-Box \
  --upload-github \
  --out update/version.json \
  --notes "1.1.3 — ……"

# 3) 提交这个 JSON，客户端最迟 6 小时内自动发现（或用户点「检查更新」立刻发现）
git add update/version.json && git commit -m "release: 1.1.3" && git push
```

## 注意

- 清单里写了 `1.1.2`，客户端 1.1.2 会显示「已是最新版本」；只有更高版本才会提示。
- jsDelivr 对 `@main` 有缓存（约 12 小时），所以 raw 放在第一位，CDN 只作兜底。
- 若某次发版发现 raw 或 jsDelivr 都不可达，把 `AppConstants.updateManifestUrls` 换成自己的对象存储地址（COS / OSS / Nginx 均可），改一版客户端即可。
