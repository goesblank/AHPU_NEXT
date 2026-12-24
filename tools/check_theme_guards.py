#!/usr/bin/env python3
"""AHPU Next 统一主题规范与防覆盖 CI 静态护栏。

检查项：
1. docs/skin-manifest.schema.json 为合法 JSON，且与 lib/core/design/prism_skin.dart 中的
   PrismSkinPage / PrismDockEarStyle / PrismCardStickerSlot / PrismEmptyScene 枚举保持同步；
2. 禁止在 lib/features/ 与 lib/app/ 业务页面中直接写死不透明白色/黑色/十六进制背景色
   的裸 Scaffold(backgroundColor: ...) 或 Material(color: Colors.white/black)，防止新功能
   覆盖全屏皮肤壁纸或破坏深色/纯黑 OLED 主题；
3. 禁止在 lib/features/ 与 lib/app/ 中新增裸 Scaffold(...)（显式白名单除外），统一走
   PrismPageScaffold 以保证全应用皮肤壁纸透出与 AppBar 透明化。
"""

from __future__ import annotations

import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCHEMA_PATH = ROOT / "docs" / "skin-manifest.schema.json"
SKIN_DART_PATH = ROOT / "lib" / "core" / "design" / "prism_skin.dart"
BARE_SCAFFOLD_ALLOWLIST = frozenset(
    {
        "lib/app/shell/app_shell.dart",
        "lib/features/services/campus_webview_page.dart",
    }
)


def extract_dart_enum_values(source: str, enum_name: str) -> list[str]:
    pattern = re.compile(rf"enum\s+{re.escape(enum_name)}\s*\{{(.*?)\}}", re.DOTALL)
    m = pattern.search(source)
    if not m:
        return []
    body = m.group(1)
    # 若枚举含分号（带构造参数/方法），仅取分号前的枚举项声明
    if ";" in body:
        body = body.split(";", 1)[0]
    values: list[str] = []
    for raw_line in body.splitlines():
        line = re.sub(r"//.*", "", raw_line).strip()
        if not line:
            continue
        em = re.match(r"^([a-zA-Z_][a-zA-Z0-9_]*)\b", line)
        if em:
            values.append(em.group(1))
    return values


def check_schema_sync() -> list[str]:
    errors: list[str] = []
    if not SCHEMA_PATH.is_file():
        return [f"缺少主题清单 Schema 文件：{SCHEMA_PATH.relative_to(ROOT)}"]
    if not SKIN_DART_PATH.is_file():
        return [f"缺少皮肤定义源码：{SKIN_DART_PATH.relative_to(ROOT)}"]

    try:
        schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        return [f"{SCHEMA_PATH.relative_to(ROOT)} JSON 语法错误：{exc}"]

    dart_src = SKIN_DART_PATH.read_text(encoding="utf-8")

    # 1. PrismSkinPage <-> $defs.skinPages.enum
    dart_pages = set(extract_dart_enum_values(dart_src, "PrismSkinPage"))
    schema_pages = set(schema.get("$defs", {}).get("skinPages", {}).get("enum", []))
    if dart_pages != schema_pages:
        errors.append(
            f"PrismSkinPage 与 skin-manifest.schema.json 不同步："
            f"Dart={sorted(dart_pages)} vs Schema={sorted(schema_pages)}"
        )

    # 2. PrismDockEarStyle <-> properties.dockEarStyle.enum
    dart_ears = set(extract_dart_enum_values(dart_src, "PrismDockEarStyle"))
    schema_ears = set(
        schema.get("properties", {}).get("dockEarStyle", {}).get("enum", [])
    )
    if dart_ears != schema_ears:
        errors.append(
            f"PrismDockEarStyle 与 skin-manifest.schema.json 不同步："
            f"Dart={sorted(dart_ears)} vs Schema={sorted(schema_ears)}"
        )

    # 3. PrismCardStickerSlot <-> properties.assets.properties.cardStickers.properties
    dart_stickers = set(extract_dart_enum_values(dart_src, "PrismCardStickerSlot"))
    schema_stickers = set(
        schema.get("properties", {})
        .get("assets", {})
        .get("properties", {})
        .get("cardStickers", {})
        .get("properties", {})
        .keys()
    )
    if dart_stickers != schema_stickers:
        errors.append(
            f"PrismCardStickerSlot 与 skin-manifest.schema.json 不同步："
            f"Dart={sorted(dart_stickers)} vs Schema={sorted(schema_stickers)}"
        )

    # 4. PrismEmptyScene <-> properties.assets.properties.emptyStateArts.properties
    dart_empty = set(extract_dart_enum_values(dart_src, "PrismEmptyScene"))
    schema_empty = set(
        schema.get("properties", {})
        .get("assets", {})
        .get("properties", {})
        .get("emptyStateArts", {})
        .get("properties", {})
        .keys()
    )
    if dart_empty != schema_empty:
        errors.append(
            f"PrismEmptyScene 与 skin-manifest.schema.json 不同步："
            f"Dart={sorted(dart_empty)} vs Schema={sorted(schema_empty)}"
        )

    return errors


def check_opaque_scaffold_overrides() -> list[str]:
    """拦截在业务页中硬编码不透明黑白/十六进制底色覆盖皮肤层的写法。"""
    errors: list[str] = []
    bad_scaffold_re = re.compile(
        r"Scaffold\s*\([^)]{0,220}backgroundColor\s*:\s*(?:Colors\.(?:white|black)|const\s+Color\s*\(\s*0xFF|Color\s*\(\s*0xFF)",
        re.DOTALL,
    )
    scan_roots = [ROOT / "lib" / "features", ROOT / "lib" / "app"]
    for base in scan_roots:
        if not base.is_dir():
            continue
        for dart_file in sorted(base.rglob("*.dart")):
            rel = dart_file.relative_to(ROOT).as_posix()
            text = dart_file.read_text(encoding="utf-8")
            for m in bad_scaffold_re.finditer(text):
                line_no = text.count("\n", 0, m.start()) + 1
                errors.append(
                    f"{rel}:{line_no}: 禁止在业务页对 Scaffold 硬编码不透明纯色背景，"
                    f"请改用 PrismPageScaffold 或 PrismPalette 语义 Token"
                )
    return errors


def check_bare_scaffold_usage() -> list[str]:
    """禁止在 lib/features/ 与 lib/app/ 中使用裸 Scaffold(...)（显式白名单文件除外）。"""
    errors: list[str] = []
    # \bScaffold\s*\( 天然不匹配 PrismPageScaffold( 或 _AcademicEmptyScaffold(
    bare_scaffold_re = re.compile(r"\bScaffold\s*\(")
    scan_roots = [ROOT / "lib" / "features", ROOT / "lib" / "app"]
    for base in scan_roots:
        if not base.is_dir():
            continue
        for dart_file in sorted(base.rglob("*.dart")):
            rel = dart_file.relative_to(ROOT).as_posix()
            if rel in BARE_SCAFFOLD_ALLOWLIST:
                continue
            text = dart_file.read_text(encoding="utf-8")
            for idx, raw_line in enumerate(text.splitlines(), start=1):
                code_line = re.sub(r"//.*", "", raw_line)
                if bare_scaffold_re.search(code_line):
                    errors.append(
                        f"{rel}:{idx}: 禁止在业务页使用裸 Scaffold(...)，"
                        f"请改用 PrismPageScaffold(skinPage: PrismSkinPage.<module>, ...)"
                    )
    return errors


def main() -> int:
    errors = (
        check_schema_sync()
        + check_opaque_scaffold_overrides()
        + check_bare_scaffold_usage()
    )
    if errors:
        print("[check_theme_guards] FAILED:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1
    print("[check_theme_guards] OK: schema synced & theme guards clean.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
