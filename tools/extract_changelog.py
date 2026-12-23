#!/usr/bin/env python3
"""从 CHANGELOG.md 提取指定版本标签对应的中文更新说明。

供 .github/workflows/release.yml 在发版时复用，确保 GitHub Release 页面与
国内热更新清单 latest.json 均自动展示一致的中文发布日志，避免回退英文 commit 列表。
"""

from __future__ import annotations

import argparse
import pathlib
import re
import sys


def extract_version_notes(changelog_text: str, tag: str) -> str | None:
    """提取形如 `## v0.1.12（2026-12-23）` 或 `## v0.1.12` 的章节正文。"""
    clean_tag = tag.strip()
    if not clean_tag:
        return None
    bare = clean_tag.lstrip("vV")
    heading_re = re.compile(
        rf"^##\s+[vV]?{re.escape(bare)}(?:\s*[（(][^\n]*[）)])?\s*$",
        re.MULTILINE,
    )
    match = heading_re.search(changelog_text)
    if not match:
        return None

    start = match.end()
    rest = changelog_text[start:]
    next_sep = re.search(r"^\s*(?:---+\s*$|##\s+)", rest, re.MULTILINE)
    section = rest[: next_sep.start()] if next_sep else rest
    body = section.strip()
    return body if body else None


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Extract release notes for a tag from CHANGELOG.md",
    )
    parser.add_argument("--tag", required=True, help="Release tag, e.g. v0.1.12")
    parser.add_argument(
        "--changelog",
        default="CHANGELOG.md",
        help="Path to CHANGELOG.md (default: CHANGELOG.md)",
    )
    parser.add_argument(
        "--out",
        default="",
        help="Optional output markdown file path (prints to stdout if omitted)",
    )
    parser.add_argument(
        "--sha256",
        default="",
        help="Optional APK SHA-256 to append as footer",
    )
    parser.add_argument(
        "--size-bytes",
        type=int,
        default=0,
        help="Optional APK size in bytes for human-readable footer",
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Exit non-zero if tag section is missing from CHANGELOG.md",
    )
    args = parser.parse_args()

    changelog_path = pathlib.Path(args.changelog)
    if not changelog_path.is_file():
        print(
            f"[extract_changelog] CHANGELOG file not found: {changelog_path}",
            file=sys.stderr,
        )
        return 1 if args.strict else 0

    text = changelog_path.read_text(encoding="utf-8")
    notes = extract_version_notes(text, args.tag)
    if not notes:
        print(
            f"[extract_changelog] Warning: section for {args.tag} not found in {changelog_path}",
            file=sys.stderr,
        )
        if args.strict:
            return 1
        return 0

    footer_lines: list[str] = []
    sha = args.sha256.strip().lower()
    if sha:
        footer_lines.append(f"- **SHA-256 (`app-release.apk`)**：`{sha}`")
    if args.size_bytes > 0:
        mb = args.size_bytes / (1024 * 1024)
        footer_lines.append(
            f"- **安装包大小**：{mb:.1f} MB（`{args.size_bytes:,}` bytes，arm64 正式签名包）"
        )

    final_text = notes
    if footer_lines:
        final_text = f"{notes}\n\n---\n\n" + "\n".join(footer_lines)
    final_text = final_text.rstrip() + "\n"

    if args.out:
        out_path = pathlib.Path(args.out)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(final_text, encoding="utf-8")
    else:
        sys.stdout.write(final_text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
