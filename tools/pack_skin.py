#!/usr/bin/env python3
"""将包含 manifest.json 与 assets/ 的目录校验并打包为标准 .ahputheme 皮肤包。

用法：
  python tools/pack_skin.py <skin_source_dir> [output.ahputheme]
"""

from __future__ import annotations

import json
import os
import sys
import zipfile
from pathlib import Path

ALLOWED_EXTS = {".json", ".png", ".jpg", ".jpeg", ".webp"}
MAX_ARCHIVE_BYTES = 25 * 1024 * 1024
MAX_ENTRY_BYTES = 6 * 1024 * 1024
MAX_ENTRIES = 40


def collect_referenced_paths(manifest: dict) -> list[str]:
    assets = manifest.get("assets") or {}
    refs: list[str] = []
    for key in (
        "coverImage",
        "globalBackground",
        "homeHeaderArt",
        "studyHeaderArt",
        "profileHeaderArt",
        "heroCardMascot",
        "timetableBackground",
        "dockBackground",
        "progressThumbArt",
        "cardCornerSticker",
    ):
        val = assets.get(key)
        if isinstance(val, str) and val.strip():
            refs.append(val.strip())
    for slot in (assets.get("navIcons") or {}).values():
        if isinstance(slot, dict):
            for k in ("idleAsset", "activeAsset"):
                v = slot.get(k)
                if isinstance(v, str) and v.strip():
                    refs.append(v.strip())
    for mapping_key in ("emptyStateArts", "cardStickers"):
        for v in (assets.get(mapping_key) or {}).values():
            if isinstance(v, str) and v.strip():
                refs.append(v.strip())
    return refs


def pack_skin(src_dir: Path, out_file: Path | None = None) -> Path:
    manifest_path = src_dir / "manifest.json"
    if not manifest_path.is_file():
        raise SystemExit(f"错误：目录 {src_dir} 缺少 manifest.json")

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    skin_id = str(manifest.get("id") or src_dir.name).strip()
    if not skin_id:
        raise SystemExit("错误：manifest.json 缺少有效 id")

    for rel in collect_referenced_paths(manifest):
        norm = rel.replace("\\", "/")
        if norm.startswith("/") or ".." in norm.split("/"):
            raise SystemExit(f"错误：manifest.json 中存在非法路径 {rel}")
        target = src_dir / norm
        if not target.is_file():
            raise SystemExit(f"错误：manifest.json 引用的素材不存在：{norm}")

    files_to_pack: list[tuple[str, Path]] = []
    total_bytes = 0
    for root, _, filenames in os.walk(src_dir):
        for fname in sorted(filenames):
            if fname.startswith("."):
                continue
            full = Path(root) / fname
            rel = full.relative_to(src_dir).as_posix()
            ext = full.suffix.lower()
            if ext not in ALLOWED_EXTS:
                raise SystemExit(f"错误：不支持的文件类型 {rel}（仅允许 {sorted(ALLOWED_EXTS)}）")
            size = full.stat().st_size
            if size > MAX_ENTRY_BYTES:
                raise SystemExit(f"错误：单文件超过 6 MB 上限：{rel} ({size} bytes)")
            total_bytes += size
            files_to_pack.append((rel, full))

    if len(files_to_pack) > MAX_ENTRIES:
        raise SystemExit(f"错误：文件总数 {len(files_to_pack)} 超过上限 {MAX_ENTRIES}")
    if total_bytes > MAX_ARCHIVE_BYTES:
        raise SystemExit(f"错误：素材总大小超过 25 MB 上限 ({total_bytes} bytes)")

    dest = out_file or (src_dir.parent / f"{skin_id}.ahputheme")
    dest.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(dest, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for rel, full in files_to_pack:
            zf.write(full, arcname=rel)

    print(f"已打包：{dest}（{len(files_to_pack)} 个文件，{dest.stat().st_size / 1024:.1f} KB）")
    return dest


def main(argv: list[str]) -> int:
    if len(argv) < 2 or len(argv) > 3:
        print("用法：python tools/pack_skin.py <skin_source_dir> [output.ahputheme]")
        return 1
    src = Path(argv[1]).resolve()
    out = Path(argv[2]).resolve() if len(argv) == 3 else None
    pack_skin(src, out)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
