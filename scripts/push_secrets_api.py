"""通过 GitHub REST API 把 signing/ 下的签名材料写入仓库 Secrets。

前置条件：
  1. 本机 git credential helper 已缓存 github.com 的有效 token（可推送代码即具备）
  2. 已 pip install pynacl
  3. 已运行 generate_signing_materials.py 生成 signing/ 材料

用法：
  python scripts/push_secrets_api.py --repo yeahbear057-png/Ink-Box
"""

from __future__ import annotations

import argparse
import base64
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

from nacl import encoding, public

ROOT = Path(__file__).resolve().parent.parent
SIGN = ROOT / "signing"
API = "https://api.github.com"


def get_token() -> str:
    """从 git credential helper 读取 github.com 的 token。"""
    proc = subprocess.run(
        ["git", "credential", "fill"],
        input="protocol=https\nhost=github.com\n\n",
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        sys.exit("无法读取 Git 凭据：" + proc.stderr.strip())
    for line in proc.stdout.splitlines():
        if line.startswith("password="):
            token = line.split("=", 1)[1].strip()
            if token:
                return token
    sys.exit("Git 凭据中没有 password（token）")


def api_request(path: str, token: str, method: str = "GET", payload: dict | None = None):
    data = None
    headers = {
        "Accept": "application/vnd.github+json",
        "Authorization": f"Bearer {token}",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "moxiap-secret-setup",
    }
    if payload is not None:
        import json

        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(API + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=30) as resp:
            body = resp.read().decode("utf-8")
            return resp.status, body
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read().decode("utf-8")


def encrypt_value(public_key_b64: str, value: str) -> str:
    key = public.PublicKey(public_key_b64.encode("utf-8"), encoding.Base64Encoder)
    sealed = public.SealedBox(key)
    return base64.b64encode(sealed.encrypt(value.encode("utf-8"))).decode("ascii")


def read_secrets() -> dict[str, str]:
    env_file = SIGN / "github-secrets.env"
    if not env_file.exists():
        sys.exit(f"缺少 {env_file}，请先运行 generate_signing_materials.py")
    values: dict[str, str] = {}
    for line in env_file.read_text(encoding="utf-8").splitlines():
        if line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        values[key.strip()] = val.strip()
    android_b64 = (SIGN / "ANDROID_KEYSTORE_BASE64.txt").read_text(encoding="ascii").strip()
    windows_b64 = (SIGN / "WINDOWS_CERT_BASE64.txt").read_text(encoding="ascii").strip()
    return {
        "ANDROID_KEYSTORE_BASE64": android_b64,
        "ANDROID_STORE_PASSWORD": values.get("ANDROID_STORE_PASSWORD", ""),
        "ANDROID_KEY_ALIAS": values.get("ANDROID_KEY_ALIAS", "moxiap"),
        "ANDROID_KEY_PASSWORD": values.get("ANDROID_KEY_PASSWORD", ""),
        "WINDOWS_CERT_BASE64": windows_b64,
        "WINDOWS_CERT_PASSWORD": values.get("WINDOWS_CERT_PASSWORD", ""),
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", required=True, help="owner/repo，如 yeahbear057-png/Ink-Box")
    args = parser.parse_args()

    token = get_token()
    status, body = api_request(f"/repos/{args.repo}/actions/secrets/public-key", token)
    if status != 200:
        sys.exit(f"获取公钥失败 HTTP {status}: {body[:300]}")
    import json

    key_data = json.loads(body)
    key_id = key_data["key_id"]
    public_key = key_data["key"]

    secrets = read_secrets()
    missing = [k for k, v in secrets.items() if not v]
    if missing:
        sys.exit(f"以下 Secret 值为空: {missing}")

    for name, value in secrets.items():
        encrypted = encrypt_value(public_key, value)
        status, body = api_request(
            f"/repos/{args.repo}/actions/secrets/{name}",
            token,
            method="PUT",
            payload={"encrypted_value": encrypted, "key_id": key_id},
        )
        if status not in (201, 204):
            sys.exit(f"写入 {name} 失败 HTTP {status}: {body[:300]}")
        print(f"已写入 Secret: {name}")

    print("完成。推送 v* 标签即可触发自动签名构建。")


if __name__ == "__main__":
    main()
