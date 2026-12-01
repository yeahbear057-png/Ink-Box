"""在 CI 中配置 Android 正式签名。

从环境变量读取 keystore（base64）与密码，写入 android/key.properties，
并把签名配置注入 flutter create 生成的 android/app/build.gradle(.kts)。

兼容两种格式：
  - Flutter 3.50+ 默认生成 build.gradle.kts（Kotlin DSL）
  - 旧版本生成 build.gradle（Groovy DSL）

可重复执行，不会重复插入配置。
"""

import base64
import os
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ANDROID = ROOT / "android"
APP = ANDROID / "app"
KEYSTORE = APP / "moxiap-release.p12"
KEYPROPS = ANDROID / "key.properties"

# 应用内更新所需的 Android 原生补丁（Manifest / MainActivity / FileProvider 路径）。
# android/ 目录被 gitignore，CI 每次 flutter create 重新生成，因此必须在此处覆盖。
PATCHES = ROOT / "platform_patches" / "android"

# Flutter 3.50+ 优先使用 Kotlin DSL
GRADLE = APP / "build.gradle.kts" if (APP / "build.gradle.kts").exists() else APP / "build.gradle"


def required(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        sys.exit(f"缺少环境变量或 Secret: {name}")
    return value


def inject_groovy(text: str) -> str:
    """注入 Groovy DSL (build.gradle) 签名配置。"""
    if "signingConfigs" in text and "keystoreProperties" in text:
        print("Groovy 签名配置已存在，跳过注入")
        return text

    props_snippet = """
def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))
}
"""
    if "plugins {" in text:
        idx = text.find("plugins {")
        depth = 0
        insert_at = None
        for pos in range(idx, len(text)):
            if text[pos] == "{":
                depth += 1
            elif text[pos] == "}":
                depth -= 1
                if depth == 0:
                    insert_at = pos + 1
                    break
        if insert_at is None:
            sys.exit("无法定位 plugins 块结束位置")
        text = text[:insert_at] + "\n" + props_snippet + text[insert_at:]
    else:
        text = props_snippet + "\n" + text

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
    android_idx = text.find("android {")
    if android_idx == -1:
        sys.exit("build.gradle 中未找到 android { 块")
    brace_at = text.find("{", android_idx)
    text = text[: brace_at + 1] + "\n" + signing_snippet + text[brace_at + 1 :]

    text = re.sub(
        r'compileSdkVersion\s+flutter\.compileSdkVersion',
        'compileSdkVersion 36',
        text,
    )

    pattern = re.compile(r"(buildTypes\s*\{.*?release\s*\{)(.*?)(\})", re.S)
    match = pattern.search(text)
    if match:
        body = match.group(2)
        body = re.sub(r"signingConfig\s+signingConfigs\.debug\s*\n?", "", body)
        body = "\n            signingConfig signingConfigs.release\n" + body
        text = text[: match.start(2)] + body + text[match.end(2) :]
    else:
        print("警告: 未找到 buildTypes.release 块，请手动确认签名配置")

    # 注入 FileProvider 所需的 androidx.core 依赖（应用内安装 APK）
    if "androidx.core:core-ktx" not in text:
        dependency = "    implementation 'androidx.core:core-ktx:1.13.1'"
        if re.search(r"dependencies\s*\{", text):
            text = re.sub(
                r"(dependencies\s*\{)",
                lambda m: m.group(1) + "\n" + dependency,
                text,
                count=1,
            )
        else:
            text = text.rstrip() + "\n\ndependencies {\n" + dependency + "\n}\n"
    return text


def apply_android_patches() -> None:
    """把应用内更新所需的原生文件覆盖到 flutter create 生成的 android/ 目录。"""
    if not PATCHES.exists():
        print(f"未找到 Android 补丁目录 {PATCHES}，跳过")
        return

    applied = 0
    for src in PATCHES.rglob("*"):
        if not src.is_file():
            continue
        relative = src.relative_to(PATCHES)
        target = ANDROID / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, target)
        applied += 1
        print(f"已应用 Android 补丁: {relative}")
    print(f"Android 补丁应用完成，共 {applied} 个文件")


def inject_kotlin(text: str) -> str:
    """注入 Kotlin DSL (build.gradle.kts) 签名配置。"""
    if "signingConfigs" in text and "keystoreProperties" in text:
        print("Kotlin DSL 签名配置已存在，跳过注入")
        return text

    # 1) 在 plugins 块之后插入读取 key.properties 的代码
    props_snippet = """
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(keystorePropertiesFile.inputStream())
}
"""
    if "plugins {" in text:
        idx = text.find("plugins {")
        depth = 0
        insert_at = None
        for pos in range(idx, len(text)):
            if text[pos] == "{":
                depth += 1
            elif text[pos] == "}":
                depth -= 1
                if depth == 0:
                    insert_at = pos + 1
                    break
        if insert_at is None:
            sys.exit("无法定位 plugins 块结束位置")
        text = text[:insert_at] + "\n" + props_snippet + text[insert_at:]
    else:
        text = props_snippet + "\n" + text

    # 确保导入 Properties
    if "import java.util.Properties" not in text:
        text = "import java.util.Properties\n" + text

    # 2) 在 android { 块内插入 signingConfigs
    signing_snippet = """
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
        }
    }
"""
    android_idx = text.find("android {")
    if android_idx == -1:
        sys.exit("build.gradle.kts 中未找到 android { 块")
    brace_at = text.find("{", android_idx)
    text = text[: brace_at + 1] + "\n" + signing_snippet + text[brace_at + 1 :]

    # 部分插件（如新版 file_picker）要求 compileSdk >= 36
    text = re.sub(
        r'compileSdk\s*=\s*flutter\.compileSdkVersion',
        'compileSdk = 36',
        text,
    )

    # 3) 把 release buildType 的 signingConfig 指向正式签名
    # Flutter 3.50 生成的是 `release { ... signingConfig = signingConfigs.getByName("debug") ... }`
    # 直接替换 debug 签名行即可（若有多处，只改 release 块内的）
    text = text.replace(
        'signingConfig = signingConfigs.getByName("debug")',
        'signingConfig = signingConfigs.getByName("release")',
    )
    if 'signingConfigs.getByName("release")' not in text:
        print("警告: 未找到 signingConfig 行，请手动确认签名配置")

    # 4) 注入 FileProvider 所需的 androidx.core 依赖（应用内安装 APK）
    if "androidx.core:core-ktx" not in text:
        dependency = '    implementation("androidx.core:core-ktx:1.13.1")'
        if re.search(r"dependencies\s*\{", text):
            text = re.sub(
                r"(dependencies\s*\{)",
                lambda m: m.group(1) + "\n" + dependency,
                text,
                count=1,
            )
        else:
            text = text.rstrip() + "\n\ndependencies {\n" + dependency + "\n}\n"
    return text


def main() -> None:
    keystore_b64 = required("ANDROID_KEYSTORE_BASE64")
    store_password = required("ANDROID_STORE_PASSWORD")
    key_alias = required("ANDROID_KEY_ALIAS")
    key_password = required("ANDROID_KEY_PASSWORD")

    if not GRADLE.exists():
        sys.exit(f"未找到 {GRADLE}，请先执行 flutter create --platforms=android")

    # 覆盖应用内更新所需的原生文件
    apply_android_patches()

    # 写入 keystore
    try:
        KEYSTORE.write_bytes(base64.b64decode(keystore_b64, validate=True))
    except Exception as exc:  # noqa: BLE001
        sys.exit(f"keystore base64 解码失败: {exc}")

    # 写入 key.properties
    KEYPROPS.write_text(
        f"storePassword={store_password}\n"
        f"keyPassword={key_password}\n"
        f"keyAlias={key_alias}\n"
        f"storeFile={KEYSTORE.name}\n",
        encoding="utf-8",
    )

    gradle_text = GRADLE.read_text(encoding="utf-8")
    if GRADLE.suffix == ".kts":
        new_text = inject_kotlin(gradle_text)
    else:
        new_text = inject_groovy(gradle_text)

    GRADLE.write_text(new_text, encoding="utf-8")
    print(f"已配置签名: keystore -> {KEYSTORE}, 属性 -> {KEYPROPS}, 构建文件 -> {GRADLE.name}")


if __name__ == "__main__":
    main()
