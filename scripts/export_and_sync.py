"""Export and mirror Antigravity paper chats and research workspace for Git sync."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import sqlite3
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")

REPO_ROOT = Path(__file__).resolve().parent.parent
ANTIGRAVITY_HOME = Path.home() / ".gemini" / "antigravity"
CONFIG_PATH = REPO_ROOT / "sync_config.json"

IGNORE_DIRS = {
    ".venv",
    "venv",
    "__pycache__",
    ".git",
    ".pytest_cache",
    "node_modules",
    "undelivered",
}
IGNORE_SUFFIXES = {".tmp", ".lock", ".pyc", ".pyo", ".db-wal", ".db-shm"}
IGNORE_NAMES = {".DS_Store", "Thumbs.db", "desktop.ini"}
MAX_WARN_BYTES = 95 * 1024 * 1024
TZ_CN = timezone(timedelta(hours=8))


def should_skip_file(path: Path) -> bool:
    if path.name in IGNORE_NAMES:
        return True
    if path.suffix.lower() in IGNORE_SUFFIXES:
        return True
    return False


def mirror_tree(src: Path, dst: Path, extra_preserve: set[str] | None = None) -> dict[str, int]:
    """Incrementally mirror src directory to dst, skipping ignored files/dirs."""
    stats = {"copied": 0, "removed": 0, "skipped": 0}
    extra_preserve = extra_preserve or set()

    if not src.exists():
        print(f"[WARN] Source not found, skipping: {src}")
        return stats

    dst.mkdir(parents=True, exist_ok=True)
    expected_rel: set[Path] = set()

    for root, dirs, files in os.walk(src):
        dirs[:] = [d for d in dirs if d not in IGNORE_DIRS]
        root_path = Path(root)
        rel_dir = root_path.relative_to(src)

        for fname in files:
            src_file = root_path / fname
            if should_skip_file(src_file):
                stats["skipped"] += 1
                continue

            rel_file = rel_dir / fname
            expected_rel.add(rel_file)
            dst_file = dst / rel_file
            dst_file.parent.mkdir(parents=True, exist_ok=True)

            try:
                src_stat = src_file.stat()
            except OSError:
                stats["skipped"] += 1
                continue

            if src_stat.st_size > MAX_WARN_BYTES:
                print(
                    f"[WARN] Large file ({src_stat.st_size / (1024 * 1024):.1f} MB) "
                    f"near GitHub 100MB limit: {src_file}"
                )

            need_copy = True
            if dst_file.exists():
                try:
                    dst_stat = dst_file.stat()
                    if (
                        dst_stat.st_size == src_stat.st_size
                        and int(dst_stat.st_mtime) == int(src_stat.st_mtime)
                    ):
                        need_copy = False
                except OSError:
                    need_copy = True

            if need_copy:
                try:
                    shutil.copy2(src_file, dst_file)
                    stats["copied"] += 1
                except OSError as exc:
                    print(f"[WARN] Failed copying {src_file}: {exc}")
                    stats["skipped"] += 1

    # Remove stale mirrored files no longer in src
    for root, dirs, files in os.walk(dst, topdown=False):
        root_path = Path(root)
        rel_dir = root_path.relative_to(dst)
        for fname in files:
            rel_file = rel_dir / fname
            if str(rel_file).replace("\\", "/") in extra_preserve:
                continue
            if rel_file not in expected_rel:
                try:
                    (root_path / fname).unlink()
                    stats["removed"] += 1
                except OSError:
                    pass
        for dname in dirs:
            dpath = root_path / dname
            try:
                if not any(dpath.iterdir()):
                    dpath.rmdir()
            except OSError:
                pass

    return stats


def backup_sqlite_db(src_db: Path, dst_db: Path) -> bool:
    """Safely snapshot a potentially live WAL-mode SQLite DB via sqlite3.backup."""
    if not src_db.exists():
        print(f"[WARN] SQLite DB not found: {src_db}")
        return False

    wal_path = src_db.with_name(src_db.name + "-wal")
    latest_src_ns = src_db.stat().st_mtime_ns
    if wal_path.exists():
        latest_src_ns = max(latest_src_ns, wal_path.stat().st_mtime_ns)

    if dst_db.exists() and dst_db.stat().st_mtime_ns >= latest_src_ns:
        return False

    dst_db.parent.mkdir(parents=True, exist_ok=True)
    tmp_db = dst_db.with_suffix(".db.tmp")
    if tmp_db.exists():
        tmp_db.unlink()

    src_conn = None
    dst_conn = None
    try:
        src_conn = sqlite3.connect(str(src_db), timeout=10.0)
        dst_conn = sqlite3.connect(str(tmp_db))
        src_conn.backup(dst_conn)
        dst_conn.commit()
    finally:
        if dst_conn is not None:
            dst_conn.close()
        if src_conn is not None:
            src_conn.close()

    tmp_db.replace(dst_db)
    return True


def fmt_ts(iso_str: str | None) -> str:
    if not iso_str:
        return ""
    try:
        dt = datetime.fromisoformat(iso_str.replace("Z", "+00:00"))
        return dt.astimezone(TZ_CN).strftime("%Y-%m-%d %H:%M:%S (UTC+8)")
    except ValueError:
        return iso_str


def extract_user_text(raw: str) -> str:
    m = re.search(r"<USER_REQUEST>\s*(.*?)\s*</USER_REQUEST>", raw, re.DOTALL)
    if m:
        return m.group(1).strip()
    return raw.strip()


def export_conversation_markdown(
    brain_dir: Path, conv_id: str, title: str, out_md: Path
) -> bool:
    """Render transcript_full.jsonl (or transcript.jsonl) into readable Markdown."""
    logs_dir = brain_dir / ".system_generated" / "logs"
    src_jsonl = logs_dir / "transcript_full.jsonl"
    if not src_jsonl.exists():
        src_jsonl = logs_dir / "transcript.jsonl"
    if not src_jsonl.exists():
        print(f"[WARN] Transcript not found for {conv_id}")
        return False

    lines: list[str] = [
        f"# {title}",
        "",
        f"- **Conversation ID**: `{conv_id}`",
        f"- **Source Transcript**: `{src_jsonl.name}`",
        "",
        "---",
        "",
    ]

    pending_tools: list[str] = []

    def flush_tools() -> None:
        nonlocal pending_tools
        if not pending_tools:
            return
        lines.append("<details>")
        lines.append(f"<summary>工具调用过程（{len(pending_tools)} 项）</summary>")
        lines.append("")
        for item in pending_tools:
            lines.append(f"- {item}")
        lines.append("")
        lines.append("</details>")
        lines.append("")
        pending_tools = []

    turn_num = 0
    for raw_line in src_jsonl.read_text(encoding="utf-8", errors="replace").splitlines():
        if not raw_line.strip():
            continue
        try:
            rec = json.loads(raw_line)
        except json.JSONDecodeError:
            continue

        rtype = rec.get("type")
        source = rec.get("source")
        ts = fmt_ts(rec.get("created_at"))

        if source == "USER_EXPLICIT" and rtype == "USER_INPUT":
            flush_tools()
            turn_num += 1
            user_text = extract_user_text(rec.get("content", ""))
            lines.append(f"## 第 {turn_num} 轮 · 用户提问 ({ts})")
            lines.append("")
            lines.append(user_text or "*（空消息）*")
            media = rec.get("media") or []
            if media:
                lines.append("")
                for m in media:
                    uri = Path(m.get("uri", "")).name
                    lines.append(f"> 📎 附件: `{uri}` (`{m.get('mime_type', '')}`)")
            lines.append("")
        elif source == "MODEL" and rtype == "PLANNER_RESPONSE":
            tool_calls = rec.get("tool_calls") or []
            for tc in tool_calls:
                tname = tc.get("name", "unknown")
                pending_tools.append(f"`{tname}`")

            content = (rec.get("content") or "").strip()
            if content:
                flush_tools()
                lines.append(f"### 助手回复 ({ts})")
                lines.append("")
                lines.append(content)
                lines.append("")
                lines.append("---")
                lines.append("")

    flush_tools()
    rendered = "\n".join(lines).rstrip() + "\n"
    out_md.parent.mkdir(parents=True, exist_ok=True)
    if out_md.exists() and out_md.read_text(encoding="utf-8") == rendered:
        return False
    out_md.write_text(rendered, encoding="utf-8")
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync paper workspace and Antigravity chats.")
    parser.add_argument("--dry-run", action="store_true", help="Report planned actions without copying.")
    args = parser.parse_args()

    cfg = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))

    if args.dry_run:
        print("Dry-run mode: configuration loaded successfully.")
        print(json.dumps(cfg, ensure_ascii=False, indent=2))
        return 0

    for item in cfg.get("research_dirs", []):
        src = Path(os.path.expanduser(item["source"]))
        dst = REPO_ROOT / item["target"]
        stats = mirror_tree(src, dst)
        print(
            f"[research] {item['name']}: copied={stats['copied']}, "
            f"removed={stats['removed']}, skipped={stats['skipped']}"
        )

    for conv in cfg.get("conversations", []):
        cid = conv["id"]
        title = conv.get("title", cid)
        brain_src = ANTIGRAVITY_HOME / "brain" / cid
        chat_dst = REPO_ROOT / "chats" / cid

        stats = mirror_tree(brain_src, chat_dst, extra_preserve={"CONVERSATION.md"})
        md_updated = export_conversation_markdown(
            brain_src, cid, title, chat_dst / "CONVERSATION.md"
        )

        db_src = ANTIGRAVITY_HOME / "conversations" / f"{cid}.db"
        db_dst = REPO_ROOT / "antigravity-state" / "conversations" / f"{cid}.db"
        db_updated = backup_sqlite_db(db_src, db_dst)

        ann_src = ANTIGRAVITY_HOME / "annotations" / f"{cid}.pbtxt"
        ann_dst = REPO_ROOT / "antigravity-state" / "annotations" / f"{cid}.pbtxt"
        ann_updated = False
        if ann_src.exists():
            ann_dst.parent.mkdir(parents=True, exist_ok=True)
            if not ann_dst.exists() or ann_src.read_bytes() != ann_dst.read_bytes():
                shutil.copy2(ann_src, ann_dst)
                ann_updated = True

        print(
            f"[chat] {cid} ({title}): copied={stats['copied']}, "
            f"removed={stats['removed']}, md_updated={md_updated}, "
            f"db_updated={db_updated}, ann_updated={ann_updated}"
        )

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
