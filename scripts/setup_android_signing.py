"""在 CI 中配置 Android 正式签名。

从环境变量读取 keystore（base64）与密码，写入 android/key.properties，
并把 signingConfigs 注入 flutter create 生成的 android/app/build.gradle。
可重复执行，不会重复插入配置。
"""

import base64
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"
APP = ANDROID / "app"
GRADLE = APP / "build.gradle"
KEYSTORE = APP / "moxiap-release.p12"
KEYPROPS = ANDROID / "key.properties"


def required(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        sys.exit(f"缺少环境变量或 Secret: {name}")
    return value


def main() -> None:
    keystore_b64 = required("ANDROID_KEYSTORE_BASE64")
    store_password = required("ANDROID_STORE_PASSWORD")
    key_alias = required("ANDROID_KEY_ALIAS")
    key_password = required("ANDROID_KEY_PASSWORD")

    if not GRADLE.exists():
        sys.exit(f"未找到 {GRADLE}，请先执行 flutter create --platforms=android")

    # 写入 keystore
    try:
        KEYSTORE.write_bytes(base64.b64decode(keystore_b64, validate=True))
    except Exception as exc:  # noqa: BLE001
        sys.exit(f"keystore base64 解码失败: {exc}")

    # 写入 key.properties（storeFile 相对 android/app 目录）
    KEYPROPS.write_text(
        f"storePassword={store_password}\n"
        f"keyPassword={key_password}\n"
        f"keyAlias={key_alias}\n"
        f"storeFile={KEYSTORE.name}\n",
        encoding="utf-8",
    )

    gradle_text = GRADLE.read_text(encoding="utf-8")
    if "signingConfigs" in gradle_text and "keystoreProperties" in gradle_text:
        print("signingConfigs 已存在，跳过注入")
        return

    # 1) 在 plugins 块之后插入读取 key.properties 的代码
    props_snippet = """
def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))
}
"""
    if "plugins {" in gradle_text:
        insert_at = gradle_text.find("\n", gradle_text.find("plugins {"))
        # 找到 plugins 块结束的 '}'
        depth = 0
        idx = gradle_text.find("plugins {")
        for pos in range(idx, len(gradle_text)):
            if gradle_text[pos] == "{":
                depth += 1
            elif gradle_text[pos] == "}":
                depth -= 1
                if depth == 0:
                    insert_at = pos + 1
                    break
        gradle_text = (
            gradle_text[:insert_at] + "\n" + props_snippet + gradle_text[insert_at:]
        )
    else:
        gradle_text = props_snippet + "\n" + gradle_text

    # 2) 在 android { 块内插入 signingConfigs
    signing_snippet = """
    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile file(keystoreProperties['storeFile'])
            storePassword keystoreProperties['storePassword']
            storeType 'PKCS12'
        }
    }
"""
    android_idx = gradle_text.find("android {")
    if android_idx == -1:
        sys.exit("build.gradle 中未找到 android { 块")
    brace_at = gradle_text.find("{", android_idx)
    gradle_text = (
        gradle_text[: brace_at + 1] + "\n" + signing_snippet + gradle_text[brace_at + 1 :]
    )

    # 3) 把 release buildType 的 signingConfig 指向正式签名
    pattern = re.compile(r"(buildTypes\s*\{.*?release\s*\{)(.*?)(\})", re.S)
    match = pattern.search(gradle_text)
    if match:
        body = match.group(2)
        # 去掉 debug 签名配置行
        body = re.sub(r"signingConfig\s+signingConfigs\.debug\s*\n?", "", body)
        body = re.sub(r"//.*\n", "", body)
        body = "\n            signingConfig signingConfigs.release\n" + body
        gradle_text = (
            gradle_text[: match.start(2)] + body + gradle_text[match.end(2) :]
        )
    else:
        print("警告: 未找到 buildTypes.release 块，请手动确认签名配置")

    GRADLE.write_text(gradle_text, encoding="utf-8")
    print(f"已配置签名: keystore -> {KEYSTORE}, 属性 -> {KEYPROPS}")


if __name__ == "__main__":
    main()
