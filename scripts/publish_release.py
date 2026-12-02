#!/usr/bin/env python3
"""发布墨匣新版本：生成 version.json，可选上传到 GitHub Release。

用法（只生成 version.json，不联网）：
    python scripts/publish_release.py --version 1.1.0 --dir build_output_v3/deliver \
        --endpoint https://cdn.example.com/moxiap

用法（同时创建 GitHub Release 并把安装包传上去）：
    set GH_TOKEN=ghp_xxx            # PowerShell: $env:GH_TOKEN="ghp_xxx"
    python scripts/publish_release.py --version 1.1.0 --dir build_output_v3/deliver \
        --upload-github --notes "1.1.0 — 新增拆书与标签体系。"

两种模式产出的 version.json 都可以直接丢到静态托管：
  - 传 GitHub Release：downloads 指向 Release 资源直链，静态托管只需要放 version.json；
  - 不传：downloads 指向 {endpoint}/releases/<文件名>，需要自己把安装包传到同目录。
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

API = "https://api.github.com"
UPLOAD_API = "https://uploads.github.com"

# 平台 -> 候选文件名（按优先级），与 CI 产物命名保持一致
ANDROID_CANDIDATES = [
    "Moxiap-{v}-Android-arm64.apk",
    "Moxiap-{v}-arm64.apk",
]
WINDOWS_CANDIDATES = [
    "Moxiap-{v}-Setup-win-x64.exe",
    "Moxiap-{v}-Setup-x64.exe",
]


def die(msg: str) -> None:
    print(f"[失败] {msg}", file=sys.stderr)
    sys.exit(1)


def pick(folder: Path, version: str, candidates: list[str]) -> Path | None:
    for pattern in candidates:
        path = folder / pattern.format(v=version)
        if path.exists():
            return path
    return None


def detect_repo() -> str | None:
    try:
        url = subprocess.check_output(
            ["git", "remote", "get-url", "origin"], text=True, stderr=subprocess.DEVNULL
        ).strip()
    except (subprocess.CalledProcessError, FileNotFoundError):
        return None
    match = re.search(r"github\.com[:/](?P<repo>[^/]+/[^/.]+?)(?:\.git)?$", url)
    return match.group("repo") if match else None


def api_request(method: str, url: str, token: str, payload: dict | None = None,
                body: bytes | None = None, content_type: str = "application/json") -> dict:
    data = body if body is not None else (json.dumps(payload).encode() if payload else None)
    request = urllib.request.Request(url, data=data, method=method)
    request.add_header("Authorization", f"Bearer {token}")
    request.add_header("Accept", "application/vnd.github+json")
    request.add_header("X-GitHub-Api-Version", "2022-11-28")
    request.add_header("User-Agent", "moxiap-release")
    if data is not None:
        request.add_header("Content-Type", content_type)
    try:
        with urllib.request.urlopen(request, timeout=180) as response:
            raw = response.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", "replace")[:400]
        raise RuntimeError(f"{method} {url} -> HTTP {exc.code}: {detail}") from exc


def verify_checksums(folder: Path) -> None:
    sums = folder / "SHA256SUMS.txt"
    if not sums.exists():
        print("[提示] 未找到 SHA256SUMS.txt，跳过校验")
        return
    import hashlib

    expected = {}
    for line in sums.read_text(encoding="utf-8").splitlines():
        parts = line.split()
        if len(parts) >= 2 and re.fullmatch(r"[0-9a-fA-F]{64}", parts[0]):
            expected[parts[1].lstrip("*")] = parts[0].lower()
    for name, digest in expected.items():
        path = folder / name
        if not path.exists():
            print(f"[提示] 清单中的 {name} 不在目录内，跳过")
            continue
        actual = hashlib.sha256(path.read_bytes()).hexdigest()
        if actual != digest:
            die(f"{name} 校验失败：期望 {digest}，实际 {actual}")
        print(f"[校验] {name} OK")


def publish_github(repo: str, token: str, version: str, notes: str,
                   files: list[Path]) -> dict[str, str]:
    tag = f"v{version}"
    try:
        release = api_request("POST", f"{API}/repos/{repo}/releases", token, {
            "tag_name": tag,
            "name": f"墨匣 {version}",
            "body": notes,
            "draft": False,
            "prerelease": False,
        })
        print(f"[发布] 已创建 Release {tag}")
    except RuntimeError as exc:
        if "HTTP 422" not in str(exc):
            raise
        release = api_request("GET", f"{API}/repos/{repo}/releases/tags/{tag}", token)
        print(f"[发布] Release {tag} 已存在，复用")

    existing = {asset["name"]: asset["browser_download_url"] for asset in release.get("assets", [])}
    urls: dict[str, str] = dict(existing)
    release_id = release["id"]

    for path in files:
        if path.name in existing:
            print(f"[跳过] {path.name} 已在 Release 中")
            continue
        print(f"[上传] {path.name} ({path.stat().st_size / 1048576:.1f} MB)")
        asset = api_request(
            "POST",
            f"{UPLOAD_API}/repos/{repo}/releases/{release_id}/assets?name={path.name}",
            token,
            body=path.read_bytes(),
            content_type="application/octet-stream",
        )
        urls[path.name] = asset["browser_download_url"]
    return urls


def main() -> None:
    parser = argparse.ArgumentParser(description="生成墨匣 version.json 并可选发布 GitHub Release")
    parser.add_argument("--version", required=True, help="版本号，例如 1.1.0")
    parser.add_argument("--dir", required=True, help="安装包所在目录")
    parser.add_argument("--notes", default="", help="更新说明，写入 version.json 与 Release")
    parser.add_argument("--endpoint", default="", help="静态托管目录，例如 https://cdn.example.com/moxiap")
    parser.add_argument("--repo", default="", help="owner/name，默认从 git remote 推断")
    parser.add_argument("--upload-github", action="store_true", help="创建 GitHub Release 并上传安装包")
    parser.add_argument("--out", default="", help="version.json 输出路径，默认写到 --dir 下")
    args = parser.parse_args()

    folder = Path(args.dir).resolve()
    if not folder.is_dir():
        die(f"目录不存在: {folder}")

    verify_checksums(folder)

    android = pick(folder, args.version, ANDROID_CANDIDATES)
    windows = pick(folder, args.version, WINDOWS_CANDIDATES)
    if not android and not windows:
        die(f"在 {folder} 中没找到 {args.version} 的 apk / exe，请确认版本号与文件名")

    upload_files = [p for p in (android, windows) if p]
    aab = folder / f"Moxiap-{args.version}-Android.aab"
    if aab.exists():
        upload_files.append(aab)

    asset_urls: dict[str, str] = {}
    if args.upload_github:
        token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
        if not token:
            die("--upload-github 需要环境变量 GH_TOKEN 或 GITHUB_TOKEN")
        repo = args.repo or detect_repo()
        if not repo:
            die("无法推断仓库，请用 --repo owner/name 指定")
        asset_urls = publish_github(repo, token, args.version, args.notes, upload_files)

    def download_url(path: Path | None) -> str | None:
        if not path:
            return None
        if path.name in asset_urls:
            return asset_urls[path.name]
        if not args.endpoint:
            return None
        return f"{args.endpoint.rstrip('/')}/releases/{path.name}"

    downloads = {
        "android": download_url(android),
        "windows": download_url(windows),
    }
    manifest = {
        "version": args.version,
        "notes": args.notes,
        "downloads": {k: v for k, v in downloads.items() if v},
    }
    if args.endpoint:
        manifest["downloadUrl"] = f"{args.endpoint.rstrip('/')}/releases/"
    if not manifest["downloads"]:
        die("既没有 Release 直链也没有 --endpoint，无法生成下载地址")

    out = Path(args.out) if args.out else folder / "version.json"
    out.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"\n[完成] 已写入 {out}")
    print(json.dumps(manifest, ensure_ascii=False, indent=2))
    print("\n下一步：把 version.json 上传到更新端点目录（客户端请求 {端点}/version）。")
    if not args.upload_github:
        endpoint_files = [p.name for p in (android, windows) if p]
        print(f"      并把这些文件放到 {{端点}}/releases/ 下：{', '.join(endpoint_files)}")


if __name__ == "__main__":
    main()
