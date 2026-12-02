# 墨匣 · 应用内更新服务说明

墨匣 1.0.1 起内置更新检查与下载：启动后自动检查一次，运行期间每 6 小时检查一次，应用回到前台时如距上次检查超过 1 小时也会补查。发现新版本弹出提示，可直接在应用内下载安装包并调起安装。

客户端只做两件事：

1. 请求 `{更新端点}/version` 获取版本信息；
2. 按当前平台从返回的 JSON 中取下载地址，流式下载到本地后调起安装。

所以服务端只需要一个静态 JSON 文件，不需要写任何接口。

## 一、version.json 格式

```json
{
  "version": "1.0.2",
  "notes": "1.0.2 — 修复大纲导出偶发乱码；优化 AI 续写稳定性。",
  "downloads": {
    "android": "https://your-host.com/releases/Moxiap-1.0.2-arm64.apk",
    "windows": "https://your-host.com/releases/Moxiap-Setup-1.0.2.exe"
  },
  "downloadUrl": "https://your-host.com/releases/"
}
```

字段说明：

| 字段 | 必填 | 说明 |
| --- | --- | --- |
| `version` | 是 | 最新版本号，必须大于客户端内置版本才会提示 |
| `notes` | 否 | 更新日志，直接显示在弹窗与设置页 |
| `downloads.android` | 否 | Android 安装包地址（`.apk`） |
| `downloads.windows` | 否 | Windows 安装包地址（`.exe` / `.msi`；`.zip` 会定位到文件由用户手动解压） |
| `downloadUrl` | 否 | 未配置平台专属地址时的兜底下载地址 |

版本号按 `主.次.修订` 比较，`1.0.10` 大于 `1.0.9`；`+build` 与 `-beta` 后缀会被忽略。

## 二、部署方式

### 方式 A：GitHub Pages（推荐，免费）

1. 在仓库新建 `gh-pages` 分支，或使用 `docs/` 目录开启 Pages；
2. 放入 `version.json`，安装包放到同目录的 `releases/` 下；
3. 设置页填写：`https://<用户名>.github.io/<仓库名>`

### 方式 B：任意静态托管 / 对象存储

腾讯云 COS、阿里云 OSS、Nginx 静态目录均可。把 `version.json` 与安装包上传后，在设置页填写目录地址即可，例如：

```
https://cdn.example.com/moxiap
```

应用会请求 `https://cdn.example.com/moxiap/version`。

> 也可以直接填写完整地址 `https://cdn.example.com/moxiap/version.json`，客户端会原样请求；但推荐填目录，便于统一管理。

## 三、发版流程

1. 修改 `pubspec.yaml` 的 `version` 与 `lib/core/constants.dart` 的 `appVersion`、`versionLog`；
2. 推送代码，等待 GitHub Actions 产出新安装包；
3. 把产物放进一个目录（例如 `build_output_v3/deliver`），确保 `SHA256SUMS.txt` 与安装包同名；
4. 用脚本生成 `version.json`（还能顺带传 GitHub Release）；
5. 上传 `version.json`（与 `releases/` 目录）到静态托管；
6. 已安装的客户端最迟 6 小时内会收到提示，或用户手动进「设置 → 版本更新记录」检查。

### 3.1 用脚本发布（推荐）

`scripts/publish_release.py` 只依赖标准库，做三件事：校验安装包哈希、生成 `version.json`、（可选）创建 GitHub Release 并上传安装包。

**模式 A：安装包自己传到静态托管**

```bash
python scripts/publish_release.py --version 1.1.0 \
  --dir build_output_v3/deliver \
  --endpoint https://cdn.example.com/moxiap \
  --notes "1.1.0 — 新增拆书与书籍标签。"
```

生成的 `downloads` 指向 `{endpoint}/releases/<文件名>`，把这些文件放到该目录即可。

**模式 B：安装包传 GitHub Release，静态托管只放 version.json**

```powershell
$env:GH_TOKEN = "ghp_xxx"      # 需要 repo 权限
python scripts/publish_release.py --version 1.1.0 `
  --dir build_output_v3/deliver `
  --endpoint https://cdn.example.com/moxiap `
  --notes "1.1.0 — 新增拆书与书籍标签。" `
  --upload-github
```

脚本会自动创建 `v1.1.0` 的 Release、逐个上传尚未存在的资源，并把 `downloads` 写成 Release 直链。
这样静态托管压力最小，也方便用户手动下载。

脚本对缺文件的处理是显式报错（例如 Android 包没下全），不会悄悄产出指向空地址的 `version.json`。

## 四、平台注意事项

### Android

- 首次安装需在系统设置中允许「墨匣」安装未知应用，应用会自动跳转授权页；
- 下载目录为应用外部私有目录 `Android/data/com.moxiap.moxiap/files/MoxiapUpdates/`，通过 FileProvider 交给系统安装器，无需存储权限；
- 安装包必须与已安装版本使用同一签名，否则系统会拒绝覆盖安装。

### Windows

- `.exe` / `.msi` 会直接调起安装程序；
- `.zip` 便携包会下载并在资源管理器中定位文件，需用户退出墨匣后解压覆盖；
- 自签名证书首次运行仍会提示「未知发布者」，正式分发建议使用 EV 证书或 Azure Trusted Signing。

## 五、未配置端点时

设置页的「更新检查端点」留空时，应用不会发起任何网络请求，仅展示内置的版本记录，行为与旧版本一致。
