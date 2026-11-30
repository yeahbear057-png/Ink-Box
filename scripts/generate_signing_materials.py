"""本地生成签名材料（Android 正式 keystore + Windows 流程测试证书）。

生成物：
  signing/moxiap-release.p12          Android release keystore（PKCS12，可直接用于上架）
  signing/moxiap-test-signing.pfx     Windows 自签名测试证书（仅用于跑通签名流程）
  signing/ANDROID_KEYSTORE_BASE64.txt  keystore 的 base64（配 GitHub Secret 用）
  signing/WINDOWS_CERT_BASE64.txt      测试证书的 base64（配 GitHub Secret 用）
  signing/github-secrets.env           需要写入 GitHub Secrets 的键值清单

重要：
  1. 本脚本生成的 Android keystore 是真实可用的正式签名密钥，请务必备份 signing/ 目录。
  2. Windows 证书为自签名测试证书，只能验证签名流程，不能消除 SmartScreen 警告；
     正式发布必须替换为 CA 颁发的 EV 代码签名证书（或改用 Azure Trusted Signing）。
  3. signing/ 已被 .gitignore 排除，切勿把私钥/证书提交到 Git 仓库。
"""

from __future__ import annotations

import base64
import secrets
import shutil
import string
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SIGN = ROOT / "signing"


def run(cmd: list[str]) -> None:
    proc = subprocess.run(cmd, capture_output=True, text=True)
    if proc.returncode != 0:
        sys.exit("命令失败: " + " ".join(cmd) + "\n" + proc.stderr.strip())


def rand_password(length: int = 24) -> str:
    alphabet = string.ascii_letters + string.digits
    return "".join(secrets.choice(alphabet) for _ in range(length))


def main() -> None:
    if not shutil.which("openssl"):
        sys.exit("未找到 openssl，请先安装 Git for Windows 或 OpenSSL。")

    SIGN.mkdir(parents=True, exist_ok=True)

    android_password = rand_password()
    windows_password = rand_password()

    # ---------- Android: PKCS12 keystore（AGP 原生支持，免 keytool/JDK） ----------
    a_key = SIGN / "_android.key"
    a_crt = SIGN / "_android.crt"
    store = SIGN / "moxiap-release.p12"

    run(["openssl", "genrsa", "-out", str(a_key), "2048"])
    run([
        "openssl", "req", "-new", "-x509",
        "-key", str(a_key), "-out", str(a_crt), "-days", "10000",
        "-subj", "/CN=Moxiap Android Release/O=Moxiap/OU=Moxiap/C=CN",
    ])
    run([
        "openssl", "pkcs12", "-export",
        "-inkey", str(a_key), "-in", str(a_crt),
        "-name", "moxiap", "-out", str(store),
        "-passout", f"pass:{android_password}",
    ])
    a_key.unlink(missing_ok=True)
    a_crt.unlink(missing_ok=True)

    # ---------- Windows: 自签名测试证书（仅用于验证 CI 流程） ----------
    w_key = SIGN / "_windows.key"
    w_csr = SIGN / "_windows.csr"
    w_crt = SIGN / "_windows.crt"
    w_pfx = SIGN / "moxiap-test-signing.pfx"

    run([
        "openssl", "req", "-newkey", "rsa:2048", "-nodes",
        "-keyout", str(w_key), "-out", str(w_csr),
        "-subj", "/CN=Moxiap Test Signing/O=Moxiap/OU=Testing/C=CN",
    ])
    run([
        "openssl", "x509", "-req", "-days", "365",
        "-in", str(w_csr), "-signkey", str(w_key), "-out", str(w_crt),
    ])
    run([
        "openssl", "pkcs12", "-export",
        "-inkey", str(w_key), "-in", str(w_crt),
        "-name", "Moxiap Test", "-out", str(w_pfx),
        "-passout", f"pass:{windows_password}",
    ])
    for path in (w_key, w_csr, w_crt):
        path.unlink(missing_ok=True)

    # ---------- 导出 base64 与 Secrets 清单 ----------
    android_b64 = base64.b64encode(store.read_bytes()).decode("ascii")
    windows_b64 = base64.b64encode(w_pfx.read_bytes()).decode("ascii")

    (SIGN / "ANDROID_KEYSTORE_BASE64.txt").write_text(android_b64, encoding="ascii")
    (SIGN / "WINDOWS_CERT_BASE64.txt").write_text(windows_b64, encoding="ascii")

    secrets_env = "\n".join([
        "# 复制以下值到 GitHub 仓库 Settings > Secrets and variables > Actions",
        f"ANDROID_STORE_PASSWORD={android_password}",
        "ANDROID_KEY_ALIAS=moxiap",
        f"ANDROID_KEY_PASSWORD={android_password}",
        f"WINDOWS_CERT_PASSWORD={windows_password}",
        "# ANDROID_KEYSTORE_BASE64 见 ANDROID_KEYSTORE_BASE64.txt（单行长文本）",
        "# WINDOWS_CERT_BASE64 见 WINDOWS_CERT_BASE64.txt（单行长文本）",
        "# WINDOWS_CERT_THUMBPRINT 正式证书可选，自签名测试证书留空即可",
    ])
    (SIGN / "github-secrets.env").write_text(secrets_env + "\n", encoding="utf-8")

    print("签名材料已生成，位于 signing/")
    print("  Android keystore: signing/moxiap-release.p12（正式可用，请备份）")
    print("  Windows 测试证书: signing/moxiap-test-signing.pfx（仅测试流程）")
    print("  Secrets 清单:     signing/github-secrets.env")
    print("注意：私钥与证书不要提交到仓库。")


if __name__ == "__main__":
    main()
