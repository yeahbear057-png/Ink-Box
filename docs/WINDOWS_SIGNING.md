# Windows 代码签名方案

Android 签名材料已本地生成（`signing/moxiap-release.p12`，正式可用）。Windows 则取决于证书类型，本文列出四条路径。**自签名测试证书能验证签名流程，但不能消除 SmartScreen 的"未知发布者"提示**——要让用户安装时不弹风险警告，必须使用 EV 级证书或等效的云签名服务。

## 方案对比

| 方案 | 硬件令牌 | 即时 SmartScreen 信任 | 适用 |
|------|----------|----------------------|------|
| A. 自签名测试证书（已配好） | 不需要 | 否 | 跑通流程、内测分发 |
| B. EV 证书导出 PFX | 取决于 CA | 是 | 已有可导出私钥的 PFX |
| C. Azure Trusted Signing | 不需要 | 是（EV 等效） | **推荐**，CI 原生云签名 |
| D. 腾讯云代码签名 / 云 HSM | 不需要 | 取决于证书类型 | 倾向腾讯生态 |

---

## 方案 A：自签名测试证书（当前状态）

`signing/moxiap-test-signing.pfx` 及其 base64 已生成，`WINDOWS_CERT_BASE64` / `WINDOWS_CERT_PASSWORD` 可直接配置到 Secrets，推送 `v*` 标签即可产出**技术上已签名**的安装包。

用途：验证打包 → 签名 → 校验和 → 上传整条链路是否通畅。
限制：用户安装时仍会看到"未知发布者"，不适合正式分发。

---

## 方案 B：正式 PFX 证书

1. 向 CA 购买 EV 代码签名证书，取得 `.pfx` 文件与密码。
   - 若私钥被锁在 USB 令牌中无法导出，不能用本方案，请走 C 或 D。
2. 转成 base64：

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("cert.pfx")) |
  Set-Clipboard
```

3. 更新 GitHub Secrets：

| Secret | 值 |
|--------|-----|
| `WINDOWS_CERT_BASE64` | 新的 PFX base64 |
| `WINDOWS_CERT_PASSWORD` | 新 PFX 密码 |
| `WINDOWS_CERT_THUMBPRINT` | 可选，多证书时指定 SHA1 指纹 |

4. 推送 `v*` 标签，默认工作流 `release.yml` 会自动使用新证书签名。

时间戳：默认 `http://timestamp.digicert.com`，可用 Repository Variable `WINDOWS_TIMESTAMP_URL` 覆盖。时间戳是必须的，保证证书过期后旧签名仍然有效。

---

## 方案 C：Azure Trusted Signing（推荐）

微软官方云签名服务，无需硬件令牌，签名证书为 EV 等效，能立即建立 SmartScreen 声誉。CI 中通过 `azure/artifact-signing-action@v2` 直接调用。

### 前置准备（在 Azure Portal 完成，约需 1–2 个工作日审核）

1. 创建 **Trusted Signing Account**，区域选择与 CI 匹配的节点（如 East US → `https://eus.codesigning.azure.net/`）。
2. 在该账户下创建 **Certificate Profile**，完成发布者身份验证（个人需身份证明，企业需企业注册信息）。
3. 在 Microsoft Entra ID 中注册应用，生成 **客户端密码**，并给该应用分配角色 **Trusted Signing Certificate Profile Signer**，作用域指向第 2 步创建的 profile。

> 这些步骤涉及你的真实身份/企业资质，无法由代码或助手代劳。

### 配置 Secrets 与 Variables

Secrets（Settings → Secrets and variables → Actions → Secrets）：

| Secret | 值 |
|--------|-----|
| `AZURE_TENANT_ID` | Entra 租户 ID |
| `AZURE_CLIENT_ID` | 应用（客户端）ID |
| `AZURE_CLIENT_SECRET` | 客户端密码 |

Variables（同页面 → Variables）：

| Variable | 示例 |
|----------|------|
| `AZURE_ENDPOINT` | `https://eus.codesigning.azure.net/` |
| `AZURE_SIGNING_ACCOUNT` | 你的 signing account 名称 |
| `AZURE_CERT_PROFILE` | 你的 certificate profile 名称 |

### 出包

在 Actions 页面手动运行工作流 **「墨匣 · Windows 云签名构建（Azure Trusted Signing）」**（`.github/workflows/release-azure.yml`）。

该工作流会：构建 → 云签名 EXE/DLL → 打包便携版与安装程序 → 云签名安装程序 → 生成校验和 → 上传产物 `moxiap-windows-cloud-signed`。时间戳使用 `http://timestamp.acs.microsoft.com`。

---

## 方案 D：腾讯云代码签名 / 云 HSM

若你计划使用腾讯云资源：

1. 从腾讯云申请代码签名证书，确认产品是否提供 EV 等效证书及 SmartScreen 声誉支持（普通 OV 证书不能消除风险提示）。
2. 取得云端签名 API 凭证（SecretId / SecretKey）与证书标识。
3. 将 `scripts/package_windows.ps1` 中的 `Invoke-Sign` 替换为云签名调用：本地计算文件 SHA256 摘要 → 调用腾讯云签名 API → 将返回的签名值/PKCS#7 嵌入文件。
4. 打包、校验和、上传流程保持不变；不要忘记 RFC3161 时间戳。

> 腾讯云具体产品形态与 API 可能调整，请以你账号下的实际产品文档为准，此处不写死接口名。

---

## 验证签名

```powershell
# 查看签名有效性
signtool verify /pa "Moxiap-1.0.0-Setup-win-x64.exe"

# 查看证书链与时间戳
signtool verify /pa /v "Moxiap-1.0.0-Setup-win-x64.exe"
```

正式证书签名后应显示签名有效、证书链受信任，并带有时间戳。首次发布后，随着下载量上升，SmartScreen 声誉会进一步改善；也可通过 Microsoft Defender 门户提交签名文件加速建立声誉。
