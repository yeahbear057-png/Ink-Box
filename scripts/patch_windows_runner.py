#!/usr/bin/env python3
"""把 Flutter 生成的 Windows runner 窗口标题从 `moxiap` 改成「墨匣」。

`flutter create` 会把 pubspec 里的 name 写进 `windows/runner/main.cpp` 的
`window.Create(L"moxiap", ...)`，于是任务栏、Alt-Tab 和标题栏全是英文项目名。

这里改写成宽字符转义 `L"\\u58A8\\u5323"`（墨匣），保持源码纯 ASCII：
中文直接写进 C++ 源码要靠 `/utf-8` 编译选项，不同 Flutter 版本不一定带，
而 `\\uXXXX` 是 C++ 标准转义，任何编码下都不会乱码。

在 `flutter create --platforms=windows` 之后运行，可重复执行（幂等）。
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

MAIN_CPP = Path("windows/runner/main.cpp")
TITLE_ESCAPED = r"\u58A8\u5323"  # 墨匣
PATTERN = re.compile(r'window\.Create\(\s*L"[^"]*"')


def main() -> None:
    if not MAIN_CPP.exists():
        print(f"::warning::未找到 {MAIN_CPP}，跳过窗口标题修正")
        return

    source = MAIN_CPP.read_text(encoding="utf-8")
    replacement = f'window.Create(L"{TITLE_ESCAPED}"'
    # 用函数式替换：replacement 里的 \u 会被当成模板转义而报错。
    updated, count = PATTERN.subn(lambda _match: replacement, source)

    if count == 0:
        print("::warning::main.cpp 中没找到 window.Create(L\"...\")，窗口标题保持原样")
        return

    if updated == source:
        print(f"窗口标题已是「墨匣」，无需修改（{count} 处匹配）")
        return

    MAIN_CPP.write_text(updated, encoding="utf-8", newline="")
    print(f"已修正窗口标题：{count} 处 -> L\"{TITLE_ESCAPED}\"")


if __name__ == "__main__":
    sys.exit(main())
