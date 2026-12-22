#!/usr/bin/env python3
"""
Sakura Kotoba — Local Vocabulary Vault, Auto-Categorizer & Flashcard Studio
Connects IINA Japanese Subtitle Plugin + Web Browser Extension to a unified SQLite database.
Zero external dependencies (Python 3 standard library only).
"""

import csv
import datetime
import io
import json
import os
import re
import socket
import sqlite3
import subprocess
import sys
import threading
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

APP_DIR = os.path.dirname(os.path.abspath(__file__))
WEB_DIR = os.path.join(APP_DIR, "web")
DATA_DIR = os.environ.get("SAKURA_DATA_DIR") or os.path.join(APP_DIR, "data")
DB_PATH = os.path.join(DATA_DIR, "kotoba.db")
HOST = os.environ.get("SAKURA_HOST", "0.0.0.0")
PORT = int(os.environ.get("SAKURA_PORT", "47890"))
CLOUD_API_URL = os.environ.get(
    "SAKURA_CLOUD_URL",
    "https://sakura-kotoba.longnguyenthanh0710.workers.dev",
)


def get_lan_ip():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"

FURIGANA_BIN = os.path.expanduser(
    "~/Library/Application Support/com.colliderli.iina/plugins/jp-popup.iinaplugin/jp_furigana"
)
FULL_MOVIE_WORKER = os.path.expanduser(
    "~/Library/Application Support/com.colliderli.iina/plugins/jp-popup.iinaplugin/full_movie_sub.py"
)
AI_SUBS_DIR = os.path.expanduser("~/Library/Application Support/SakuraKotoba/ai_subs")


def _parse_srt_ts(ts_str):
    m = re.match(r"^\s*(?:(\d+):)?(\d+):(\d+)[,.](\d+)\s*$", ts_str or "")
    if not m:
        return None
    h = int(m.group(1) or 0)
    mi = int(m.group(2))
    s = int(m.group(3))
    ms_raw = m.group(4)
    ms = int(ms_raw.ljust(3, "0")[:3])
    return round(h * 3600 + mi * 60 + s + ms / 1000.0, 2)


def parse_srt_text(raw_text):
    text = (raw_text or "").lstrip("\ufeff").replace("\r\n", "\n").replace("\r", "\n")
    blocks = re.split(r"\n\s*\n", text)
    segments = []
    for block in blocks:
        lines = [ln.strip() for ln in block.split("\n") if ln.strip()]
        if not lines:
            continue
        ts_idx = -1
        for i, ln in enumerate(lines):
            if "-->" in ln:
                ts_idx = i
                break
        if ts_idx < 0:
            continue
        parts = lines[ts_idx].split("-->")
        if len(parts) < 2:
            continue
        start = _parse_srt_ts(parts[0].split()[0])
        end = _parse_srt_ts(parts[1].split()[0])
        if start is None or end is None or end <= start:
            continue
        body_lines = lines[ts_idx + 1 :]
        body = " ".join(body_lines)
        body = re.sub(r"<[^>]+>", "", body)
        body = re.sub(r"\{\\[^}]+\}", "", body)
        body = re.sub(r"\s+", " ", body).strip()
        if not body:
            continue
        segments.append({"start": start, "end": end, "text": body})
    segments.sort(key=lambda x: x["start"])
    return segments


def _format_srt_ts(sec):
    sec = max(0.0, float(sec or 0.0))
    ms_total = int(round(sec * 1000))
    h = ms_total // 3600000
    ms_total %= 3600000
    m = ms_total // 60000
    ms_total %= 60000
    s = ms_total // 1000
    ms = ms_total % 1000
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def _build_srt_from_segs(segs, field="text", offset=0.0):
    lines = []
    idx = 0
    for s in segs or []:
        val = str(s.get(field) or "").strip()
        if not val:
            continue
        st = max(0.0, float(s.get("start") or 0.0) + offset)
        en = max(st + 0.2, float(s.get("end") or 0.0) + offset)
        idx += 1
        lines.append(str(idx))
        lines.append(f"{_format_srt_ts(st)} --> {_format_srt_ts(en)}")
        lines.append(val)
        lines.append("")
    return "\n".join(lines)


def _merge_sub_chunks(cache_data):
    segs = []
    chunks = cache_data.get("chunks") or {}
    for ck in sorted(chunks.keys(), key=lambda x: int(x)):
        for idx, s in enumerate(chunks.get(ck) or []):
            text = str(s.get("text") or "").strip()
            if not text:
                continue
            segs.append({
                "chunk_key": str(ck),
                "seg_idx": idx,
                "start": round(float(s.get("start") or 0.0), 2),
                "end": round(float(s.get("end") or 0.0), 2),
                "text": text,
                "vi": str(s.get("vi") or "").strip(),
            })
    return segs


def _safe_sub_path(sub_id):
    if not re.match(r"^[a-fA-F0-9]{8,40}$", str(sub_id or "")):
        return None
    p = os.path.join(AI_SUBS_DIR, f"{sub_id}.json")
    return p if os.path.isfile(p) else None


def _save_sub_cache(sub_id, cache_data):
    os.makedirs(AI_SUBS_DIR, exist_ok=True)
    cache_data["updated_at"] = iso_now()
    p = os.path.join(AI_SUBS_DIR, f"{sub_id}.json")
    tmp = p + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(cache_data, f, ensure_ascii=False)
    os.replace(tmp, p)

    stem = os.path.splitext(cache_data.get("movie_name") or sub_id)[0]
    ai_segs = _merge_sub_chunks(cache_data)
    offset = float(cache_data.get("vi_offset") or 0.0)
    custom_vi = cache_data.get("custom_vi_segments") or []

    ja_srt = _build_srt_from_segs(ai_segs, "text", 0.0)
    mpath = str(cache_data.get("movie_path") or "")
    mdir = os.path.dirname(mpath) if mpath else ""
    in_movie_dir = bool(mdir and os.path.isdir(mdir) and not mpath.startswith("/tmp/"))

    if ja_srt:
        target_ja = os.path.join(mdir, f"{stem}.ja.sakura.srt") if in_movie_dir else os.path.join(AI_SUBS_DIR, f"{stem}.ja.sakura.srt")
        try:
            with open(target_ja, "w", encoding="utf-8") as f:
                f.write(ja_srt)
        except Exception:
            with open(os.path.join(AI_SUBS_DIR, f"{stem}.ja.sakura.srt"), "w", encoding="utf-8") as f:
                f.write(ja_srt)

    vi_srt = (
        _build_srt_from_segs(custom_vi, "text", offset)
        if custom_vi
        else _build_srt_from_segs(ai_segs, "vi", offset)
    )
    if vi_srt:
        target_vi = os.path.join(mdir, f"{stem}.vi.sakura.srt") if in_movie_dir else os.path.join(AI_SUBS_DIR, f"{stem}.vi.sakura.srt")
        try:
            with open(target_vi, "w", encoding="utf-8") as f:
                f.write(vi_srt)
        except Exception:
            with open(os.path.join(AI_SUBS_DIR, f"{stem}.vi.sakura.srt"), "w", encoding="utf-8") as f:
                f.write(vi_srt)


def list_ai_sub_movies():
    if not os.path.isdir(AI_SUBS_DIR):
        return []
    movies = []
    for fname in os.listdir(AI_SUBS_DIR):
        if not fname.endswith(".json"):
            continue
        sub_id = fname[:-5]
        fpath = os.path.join(AI_SUBS_DIR, fname)
        try:
            with open(fpath, "r", encoding="utf-8") as f:
                data = json.load(f)
            mpath = str(data.get("movie_path") or "")
            mname = str(data.get("movie_name") or os.path.basename(mpath) or sub_id)
            if mpath.startswith("/tmp/"):
                continue
            ai_segs = _merge_sub_chunks(data)
            custom_vi = data.get("custom_vi_segments") or []
            movies.append({
                "id": sub_id,
                "movie_name": mname,
                "movie_path": mpath,
                "segment_count": len(ai_segs),
                "custom_vi_count": len(custom_vi),
                "custom_vi_name": str(data.get("custom_vi_name") or ""),
                "vi_offset": float(data.get("vi_offset") or 0.0),
                "updated_at": str(data.get("updated_at") or ""),
            })
        except Exception:
            continue
    movies.sort(key=lambda x: x["updated_at"], reverse=True)
    return movies

TOPICS = [
    "Cảm xúc & Tâm trạng",
    "Giao tiếp & Đời sống",
    "Học tập & Công việc",
    "Ẩm thực & Ăn uống",
    "Thời gian & Tự nhiên",
    "Di chuyển & Địa điểm",
    "Hành động & Miêu tả",
    "Khác",
]

TOPIC_RULES = [
    (
        "Cảm xúc & Tâm trạng",
        [
            "feeling", "emotion", "heart", "mood", "love", "like", "hate", "happy", "glad",
            "sad", "cry", "tears", "smile", "laugh", "angry", "fear", "scared", "lonely",
            "worry", "anxious", "hope", "dream", "memory", "regret", "shy", "embarrass",
            "surprise", "trust", "miss", "pain", "hurt", "kind", "gentle", "courage",
            "cảm xúc", "tâm trạng", "tình cảm", "trái tim", "yêu", "thích", "buồn", "vui",
            "khóc", "cười", "giận", "sợ", "cô đơn", "lo lắng", "hy vọng", "giấc mơ", "kỷ niệm",
            "気持", "心", "愛", "恋", "嬉", "悲", "寂", "怖", "怒", "笑", "泣", "夢", "想", "好",
        ],
    ),
    (
        "Ẩm thực & Ăn uống",
        [
            "eat", "drink", "food", "meal", "delicious", "tasty", "sweet", "spicy", "bitter",
            "salty", "tea", "coffee", "water", "rice", "bread", "meat", "fish", "fruit",
            "vegetable", "cook", "kitchen", "restaurant", "breakfast", "lunch", "dinner",
            "cake", "noodle", "ramen", "sushi", "hungry", "thirsty",
            "ăn", "uống", "món", "ngon", "ngọt", "cay", "trà", "cà phê", "cơm", "bánh",
            "nấu", "nhà hàng", "đói", "khát",
            "食", "飲", "味", "料理", "茶", "飯", "肉", "魚", "甘", "辛", "腹",
        ],
    ),
    (
        "Học tập & Công việc",
        [
            "study", "learn", "school", "class", "teacher", "student", "book", "read", "write",
            "letter", "character", "word", "language", "exam", "test", "homework", "work",
            "job", "company", "office", "meeting", "project", "money", "salary", "plan",
            "research", "practice", "effort", "skill", "knowledge", "idea", "problem", "answer",
            "học", "trường", "lớp", "giáo viên", "học sinh", "sách", "đọc", "viết", "chữ",
            "ngôn ngữ", "thi", "bài tập", "công việc", "công ty", "văn phòng", "dự án",
            "tiền", "kế hoạch", "cố gắng", "kiến thức",
            "勉強", "学", "校", "本", "読", "書", "文字", "仕事", "会社", "試験", "練習", "頑張",
        ],
    ),
    (
        "Thời gian & Tự nhiên",
        [
            "today", "tomorrow", "yesterday", "morning", "noon", "evening", "night", "day",
            "week", "month", "year", "time", "hour", "minute", "second", "season", "spring",
            "summer", "autumn", "winter", "weather", "rain", "snow", "wind", "cloud", "sun",
            "moon", "star", "sky", "sea", "ocean", "mountain", "river", "flower", "tree",
            "cherry", "sakura", "nature", "world", "earth", "hot", "cold", "warm", "cool",
            "hôm nay", "ngày mai", "hôm qua", "sáng", "trưa", "chiều", "tối", "đêm", "thời gian",
            "mùa", "xuân", "hạ", "thu", "đông", "thời tiết", "mưa", "tuyết", "gió", "mây",
            "trời", "biển", "núi", "sông", "hoa", "cây", "thiên nhiên", "nóng", "lạnh",
            "今日", "明日", "昨日", "朝", "昼", "夜", "時間", "天気", "雨", "雪", "風", "空", "海", "山", "花", "桜", "季節",
        ],
    ),
    (
        "Di chuyển & Địa điểm",
        [
            "go", "come", "return", "walk", "run", "drive", "ride", "fly", "travel", "trip",
            "station", "train", "bus", "car", "road", "street", "bridge", "city", "town",
            "country", "home", "house", "room", "door", "window", "shop", "store", "park",
            "hospital", "airport", "hotel", "place", "location", "near", "far", "right", "left",
            "đi", "đến", "về", "bước", "chạy", "du lịch", "nhà ga", "tàu", "xe", "đường",
            "thành phố", "đất nước", "nhà", "phòng", "cửa", "công viên", "địa điểm", "nơi",
            "行", "来", "帰", "歩", "走", "駅", "電車", "道", "街", "旅", "部屋", "場所", "家",
        ],
    ),
    (
        "Giao tiếp & Đời sống",
        [
            "speak", "talk", "say", "tell", "ask", "reply", "listen", "hear", "call", "name",
            "friend", "family", "mother", "father", "parent", "child", "brother", "sister",
            "person", "people", "human", "everyone", "hello", "goodbye", "thank", "sorry",
            "excuse", "promise", "secret", "story", "news", "phone", "message", "life", "daily",
            "clothes", "sleep", "wake", "rest", "bath", "health", "body",
            "nói", "kể", "hỏi", "trả lời", "nghe", "gọi", "tên", "bạn", "gia đình", "mẹ", "bố",
            "con", "người", "mọi người", "cảm ơn", "xin lỗi", "hứa", "bí mật", "câu chuyện",
            "tin nhắn", "cuộc sống", "ngủ", "nghỉ", "sức khỏe", "lời nói",
            "言葉", "話", "言", "聞", "友", "家族", "人", "約束", "秘密", "生活", "寝", "体",
        ],
    ),
]


def init_db():
    os.makedirs(DATA_DIR, exist_ok=True)
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS words (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            word TEXT NOT NULL,
            reading TEXT DEFAULT '',
            meaning TEXT DEFAULT '',
            meaning_en TEXT DEFAULT '',
            pos TEXT DEFAULT '',
            jlpt TEXT DEFAULT '',
            topic TEXT DEFAULT 'Khác',
            source TEXT DEFAULT 'manual',
            source_title TEXT DEFAULT '',
            source_url TEXT DEFAULT '',
            context_sentence TEXT DEFAULT '',
            notes TEXT DEFAULT '',
            starred INTEGER DEFAULT 0,
            lookup_count INTEGER DEFAULT 1,
            mastery INTEGER DEFAULT 0,
            repetitions INTEGER DEFAULT 0,
            interval_days INTEGER DEFAULT 0,
            ease_factor REAL DEFAULT 2.5,
            next_review_at TEXT DEFAULT '',
            created_date TEXT NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        )
        """
    )
    conn.execute("CREATE UNIQUE INDEX IF NOT EXISTS idx_words_word ON words(word)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_words_date ON words(created_date)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_words_topic ON words(topic)")
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS settings (
            key TEXT PRIMARY KEY,
            value TEXT DEFAULT ''
        )
        """
    )
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS deleted_words (
            word TEXT PRIMARY KEY,
            deleted_at TEXT NOT NULL
        )
        """
    )
    conn.commit()
    conn.close()


def get_setting(key, default=""):
    conn = get_conn()
    row = conn.execute("SELECT value FROM settings WHERE key = ?", (key,)).fetchone()
    conn.close()
    return row["value"] if row else default


def set_setting(key, value):
    conn = get_conn()
    conn.execute(
        "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
        (key, str(value or "")),
    )
    conn.commit()
    conn.close()


def cloud_request(path, method="GET", payload=None, token=None, timeout=10):
    url = f"{CLOUD_API_URL.rstrip('/')}{path}"
    cmd = [
        "/usr/bin/curl",
        "-sS",
        "--max-time",
        str(timeout),
        "-X",
        method,
        "-H",
        "Content-Type: application/json",
    ]
    if token:
        cmd.extend(["-H", f"Authorization: Bearer {token}"])
    if payload is not None:
        cmd.extend(["-d", json.dumps(payload, ensure_ascii=False)])
    cmd.append(url)
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout + 2)
        if res.returncode == 0 and res.stdout.strip():
            return json.loads(res.stdout)
    except Exception as e:
        return {"error": str(e)}
    return {"error": "Không kết nối được máy chủ Cloudflare"}


_sync_lock = threading.Lock()


def write_session_file(token, email):
    try:
        os.makedirs(DATA_DIR, exist_ok=True)
        path = os.path.join(DATA_DIR, "cloud_session.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump({"token": token or "", "email": email or ""}, f)
    except Exception:
        pass


def sync_with_cloud(force_full=False):
    token = get_setting("cloud_token", "")
    if not token:
        return {"ok": False, "error": "Chưa đăng nhập tài khoản Cloud"}

    if not _sync_lock.acquire(blocking=False):
        return {"ok": True, "skipped": True}

    try:
        last_synced = "" if force_full else get_setting("last_synced_at", "")
        conn = get_conn()
        if last_synced:
            local_words = [
                dict(r)
                for r in conn.execute("SELECT * FROM words WHERE updated_at > ?", (last_synced,)).fetchall()
            ]
        else:
            local_words = [dict(r) for r in conn.execute("SELECT * FROM words").fetchall()]
        del_rows = [dict(r) for r in conn.execute("SELECT word, deleted_at FROM deleted_words").fetchall()]
        conn.close()

        resp = cloud_request(
            "/api/sync",
            method="POST",
            payload={"words": local_words, "deleted_words": del_rows, "since": last_synced},
            token=token,
            timeout=12,
        )
        if not resp or not resp.get("ok"):
            return {"ok": False, "error": (resp or {}).get("error", "Đồng bộ thất bại")}

        remote_words = resp.get("words") or []
        remote_deleted = resp.get("deleted") or []

        conn = get_conn()
        for item in remote_words:
            w = (item.get("word") or "").strip()
            if not w:
                continue
            existing = conn.execute("SELECT id, updated_at FROM words WHERE word = ?", (w,)).fetchone()
            rem_upd = item.get("updated_at") or iso_now()
            if existing:
                if existing["updated_at"] and existing["updated_at"] > rem_upd:
                    continue
                conn.execute(
                    """
                    UPDATE words SET
                        reading=?, meaning=?, meaning_en=?, pos=?, jlpt=?, topic=?,
                        source=?, source_title=?, source_url=?, context_sentence=?, notes=?,
                        starred=?, lookup_count=?, mastery=?, repetitions=?, interval_days=?,
                        ease_factor=?, next_review_at=?, created_date=?, updated_at=?
                    WHERE id=?
                    """,
                    (
                        item.get("reading", ""),
                        item.get("meaning", ""),
                        item.get("meaning_en", ""),
                        item.get("pos", ""),
                        item.get("jlpt", ""),
                        item.get("topic", "Khác"),
                        item.get("source", "manual"),
                        item.get("source_title", ""),
                        item.get("source_url", ""),
                        item.get("context_sentence", ""),
                        item.get("notes", ""),
                        1 if item.get("starred") else 0,
                        int(item.get("lookup_count") or 1),
                        int(item.get("mastery") or 0),
                        int(item.get("repetitions") or 0),
                        int(item.get("interval_days") or 0),
                        float(item.get("ease_factor") or 2.5),
                        item.get("next_review_at", today_str()),
                        item.get("created_date", today_str()),
                        rem_upd,
                        existing["id"],
                    ),
                )
            else:
                conn.execute(
                    """
                    INSERT INTO words (
                        word, reading, meaning, meaning_en, pos, jlpt, topic,
                        source, source_title, source_url, context_sentence, notes,
                        starred, lookup_count, mastery, repetitions, interval_days,
                        ease_factor, next_review_at, created_date, created_at, updated_at
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        w,
                        item.get("reading", ""),
                        item.get("meaning", ""),
                        item.get("meaning_en", ""),
                        item.get("pos", ""),
                        item.get("jlpt", ""),
                        item.get("topic", "Khác"),
                        item.get("source", "manual"),
                        item.get("source_title", ""),
                        item.get("source_url", ""),
                        item.get("context_sentence", ""),
                        item.get("notes", ""),
                        1 if item.get("starred") else 0,
                        int(item.get("lookup_count") or 1),
                        int(item.get("mastery") or 0),
                        int(item.get("repetitions") or 0),
                        int(item.get("interval_days") or 0),
                        float(item.get("ease_factor") or 2.5),
                        item.get("next_review_at", today_str()),
                        item.get("created_date", today_str()),
                        item.get("created_at", rem_upd),
                        rem_upd,
                    ),
                )
            conn.execute("DELETE FROM deleted_words WHERE word = ?", (w,))

        for del_item in remote_deleted:
            dw = (del_item.get("word") or "").strip()
            dupd = del_item.get("updated_at") or ""
            if dw:
                conn.execute("DELETE FROM words WHERE word = ? AND updated_at <= ?", (dw, dupd))

        conn.execute("DELETE FROM deleted_words")
        conn.commit()
        total = conn.execute("SELECT COUNT(*) FROM words").fetchone()[0]
        conn.close()

        synced_at = resp.get("synced_at") or iso_now()
        set_setting("last_synced_at", synced_at)
        return {"ok": True, "count": total, "syncedAt": synced_at}
    finally:
        _sync_lock.release()


def trigger_async_cloud_sync():
    if not get_setting("cloud_token", ""):
        return
    threading.Thread(target=sync_with_cloud, daemon=True).start()


def get_conn():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    return conn


def now_local():
    return datetime.datetime.now()


def today_str():
    return now_local().strftime("%Y-%m-%d")


def iso_now():
    return now_local().isoformat(timespec="seconds")


def categorize_word(word="", meaning="", meaning_en="", pos=""):
    # Only match semantic text (exclude grammatical pos like "Godan verb" from keyword matching)
    haystack = f"{word} {meaning} {meaning_en}".lower()
    for topic, keywords in TOPIC_RULES:
        for kw in keywords:
            kw_low = kw.lower()
            # Use word boundaries for ASCII words so "go" doesn't match "good" or "godan"
            if kw_low.isascii():
                if re.search(rf"\b{re.escape(kw_low)}\b", haystack):
                    return topic
            else:
                if kw_low in haystack:
                    return topic
    pos_low = (pos or "").lower()
    if any(k in pos_low for k in ["verb", "adjective", "adverb", "động từ", "tính từ"]):
        return "Hành động & Miêu tả"
    return "Khác"


def fetch_json(url, timeout=6):
    # Use macOS system curl first (uses native Keychain SSL certificates reliably)
    try:
        res = subprocess.run(
            [
                "/usr/bin/curl",
                "-sSL",
                "--max-time",
                str(timeout),
                "-A",
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)",
                url,
            ],
            capture_output=True,
            text=True,
            timeout=timeout + 2,
        )
        if res.returncode == 0 and res.stdout.strip():
            return json.loads(res.stdout)
    except Exception:
        pass

    req = urllib.request.Request(
        url,
        headers={"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8", errors="replace")
            return json.loads(raw)
    except Exception:
        return None


def local_furigana_reading(word):
    if not word or not os.path.exists(FURIGANA_BIN):
        return ""
    try:
        res = subprocess.run(
            [FURIGANA_BIN, word],
            capture_output=True,
            text=True,
            timeout=2,
        )
        if res.returncode == 0 and res.stdout.strip():
            tokens = json.loads(res.stdout)
            return "".join(t.get("reading") or t.get("surface", "") for t in tokens)
    except Exception:
        pass
    return ""


def post_json(url, payload, timeout=8):
    try:
        res = subprocess.run(
            [
                "/usr/bin/curl",
                "-sSL",
                "--max-time",
                str(timeout),
                "-X",
                "POST",
                "-H",
                "Content-Type: application/json",
                "-A",
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)",
                "-d",
                json.dumps(payload, ensure_ascii=False),
                url,
            ],
            capture_output=True,
            text=True,
            timeout=timeout + 2,
        )
        if res.returncode == 0 and res.stdout.strip().startswith("{"):
            return json.loads(res.stdout)
    except Exception:
        pass
    return None


def mazii_lookup_vi(query):
    """Native Japanese -> Vietnamese dictionary lookup via Mazii."""
    if not query:
        return None
    data = post_json(
        "https://mazii.net/api/search",
        {"dict": "javi", "type": "word", "query": query, "limit": 5, "page": 1},
        timeout=7,
    )
    if not isinstance(data, dict) or not data.get("found"):
        return None
    items = data.get("data") or []
    if not items:
        return None

    # Prefer exact headword or phonetic match
    chosen = None
    for item in items:
        w = (item.get("word") or "").strip()
        ph = (item.get("phonetic") or "").strip()
        if w == query or ph == query:
            chosen = item
            break
    if not chosen:
        q_kanji = extract_kanji(query)
        if q_kanji:
            for item in items:
                w = (item.get("word") or "").strip()
                if w and all(k in w for k in q_kanji):
                    chosen = item
                    break
    if not chosen:
        chosen = items[0]

    # Collect clean deduplicated Vietnamese meanings
    vi_list = []
    for m in (chosen.get("means") or []):
        txt = (m.get("mean") or "").strip()
        if txt and txt not in vi_list:
            vi_list.append(txt)
        if len(vi_list) >= 3:
            break
    if not vi_list and chosen.get("short_mean"):
        vi_list.append(str(chosen["short_mean"]).strip())

    meaning_vi = "; ".join(vi_list)
    # Trim overly long synonym lists cleanly
    if len(meaning_vi) > 130:
        parts = [p.strip() for p in meaning_vi.split(";") if p.strip()]
        meaning_vi = "; ".join(parts[:4])

    han = (chosen.get("han") or "").strip()
    if han and han not in meaning_vi:
        meaning_vi = f"{meaning_vi} [{han}]" if meaning_vi else f"[{han}]"

    return {
        "word": (chosen.get("word") or "").strip(),
        "reading": (chosen.get("phonetic") or "").strip(),
        "meaning_vi": meaning_vi,
        "kind": ", ".join(
            sorted({(m.get("kind") or "").strip() for m in (chosen.get("means") or []) if m.get("kind")})
        ),
    }


def translate_vi(text, source_lang="en"):
    if not text:
        return ""
    q = urllib.parse.quote(text)

    # 1. Google clients5 dict endpoint (rarely rate-limited)
    c5_url = f"https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl={source_lang}&tl=vi&q={q}"
    c5 = fetch_json(c5_url, timeout=5)
    if isinstance(c5, list) and c5:
        if isinstance(c5[0], str) and c5[0].strip():
            return c5[0].strip()
        if isinstance(c5[0], list) and c5[0] and isinstance(c5[0][0], str):
            return c5[0][0].strip()

    # 2. MyMemory free translation API fallback
    mm_url = f"https://api.mymemory.translated.net/get?q={q}&langpair={source_lang}|vi"
    mm = fetch_json(mm_url, timeout=5)
    if isinstance(mm, dict):
        tr = ((mm.get("responseData") or {}).get("translatedText") or "").strip()
        if tr and "MYMEMORY WARNING" not in tr.upper():
            return tr

    # 3. Classic gtx fallback
    url = f"https://translate.googleapis.com/translate_a/single?client=gtx&sl={source_lang}&tl=vi&dt=t&q={q}"
    data = fetch_json(url, timeout=5)
    if isinstance(data, list) and data and isinstance(data[0], list):
        return "".join(seg[0] for seg in data[0] if isinstance(seg, list) and seg and seg[0])
    return ""


def extract_kanji(text):
    return "".join(
        ch for ch in (text or "")
        if ("\u4e00" <= ch <= "\u9fff") or ("\u3400" <= ch <= "\u4dbf") or ch == "\u3005"
    )


LOOKUP_MEM_CACHE = {}
TTS_MEM_CACHE = {}


def fetch_tts_mp3(text, kana=""):
    cleaned = (text or "").strip()[:120]
    cleaned_kana = (kana or "").strip()[:120]
    if not cleaned:
        return None, ""
    cache_key = f"{cleaned}|{cleaned_kana}"
    if cache_key in TTS_MEM_CACHE:
        return TTS_MEM_CACHE[cache_key]

    # 1. Try real studio native Japanese female recording (JapanesePod101 — Yomitan standard)
    if len(cleaned) <= 24:
        q_kanji = urllib.parse.quote(cleaned)
        q_kana = urllib.parse.quote(cleaned_kana or cleaned)
        jpod_url = f"https://assets.languagepod101.com/dictionary/japanese/audiomp3.php?kanji={q_kanji}&kana={q_kana}"
        try:
            res = subprocess.run(
                [
                    "/usr/bin/curl",
                    "-sSL",
                    "--max-time",
                    "5",
                    "-A",
                    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)",
                    jpod_url,
                ],
                capture_output=True,
                timeout=7,
            )
            # 52288 bytes is JapanesePod101's "audio unavailable" placeholder clip
            if res.returncode == 0 and res.stdout and len(res.stdout) > 800 and len(res.stdout) != 52288:
                if len(TTS_MEM_CACHE) > 250:
                    TTS_MEM_CACHE.clear()
                TTS_MEM_CACHE[cache_key] = (res.stdout, "jpod101")
                return res.stdout, "jpod101"
        except Exception:
            pass

    # 2. Fallback to Google TTS MP3
    q = urllib.parse.quote(cleaned)
    urls = [
        f"https://translate.google.com/translate_tts?ie=UTF-8&tl=ja&client=tw-ob&q={q}",
        f"{CLOUD_API_URL.rstrip('/')}/api/tts?text={q}",
    ]
    for url in urls:
        try:
            res = subprocess.run(
                [
                    "/usr/bin/curl",
                    "-sSL",
                    "--max-time",
                    "6",
                    "-A",
                    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)",
                    url,
                ],
                capture_output=True,
                timeout=8,
            )
            if res.returncode == 0 and res.stdout and len(res.stdout) > 256:
                if len(TTS_MEM_CACHE) > 250:
                    TTS_MEM_CACHE.clear()
                TTS_MEM_CACHE[cache_key] = (res.stdout, "gtts")
                return res.stdout, "gtts"
        except Exception:
            pass
    return None, ""


def jisho_search(keyword):
    url = f"https://jisho.org/api/v1/search/words?keyword={urllib.parse.quote(keyword)}"
    data = fetch_json(url, timeout=9)
    if isinstance(data, dict) and isinstance(data.get("data"), list):
        return data["data"]
    return []


def is_wiki_or_proper(entry):
    senses = entry.get("senses") or []
    if not senses:
        return False
    pos_list = [p.lower() for p in (senses[0].get("parts_of_speech") or [])]
    return any("wikipedia" in p or "place" in p or "person" in p or "organization" in p for p in pos_list)


def pick_best_jisho_entry(raw_word, entries, prefer_verb_adj=False):
    if not entries:
        return None
    clean = [e for e in entries[:8] if not is_wiki_or_proper(e)]
    pool = clean if clean else entries[:6]

    raw_kanji = extract_kanji(raw_word)
    if prefer_verb_adj:
        for entry in pool:
            pos_str = " ".join((entry.get("senses") or [{}])[0].get("parts_of_speech") or []).lower()
            if "verb" in pos_str or "adjective" in pos_str:
                if not raw_kanji or any(
                    (jp.get("word") or "") and all(k in (jp.get("word") or "") for k in raw_kanji)
                    for jp in (entry.get("japanese") or [])
                ):
                    return entry

    if not raw_kanji:
        return pool[0]

    for entry in pool:
        for jp in entry.get("japanese") or []:
            cand = jp.get("word") or ""
            if cand and all(k in cand for k in raw_kanji):
                return entry
    return pool[0]


GRAMMAR_CANONICAL_MAP = {
    "かもしれません": ("かもしれない", "かもしれない"),
    "かもしれない": ("かもしれない", "かもしれない"),
    "なければなりません": ("なければならない", "なければならない"),
    "なければならない": ("なければならない", "なければならない"),
    "てはいけません": ("てはいけない", "てはいけない"),
    "てはいけない": ("てはいけない", "てはいけない"),
    "てもいい": ("てもいい", "てもいい"),
    "でもいい": ("でもいい", "でもいい"),
    "ことができません": ("ことができる", "ことができる"),
    "ことができない": ("ことができる", "ことができる"),
    "ことができた": ("ことができる", "ことができる"),
    "ことができる": ("ことができる", "ことができる"),
    "ようになった": ("ようになる", "ようになる"),
    "ようになる": ("ようになる", "ようになる"),
    "ようにする": ("ようにする", "ようにする"),
    "ではありません": ("ではない", "ではない"),
    "じゃありません": ("じゃない", "じゃない"),
    "ではない": ("ではない", "ではない"),
    "じゃない": ("じゃない", "じゃない"),
    "に違いない": ("に違いない", "にちがいない"),
    "わけがない": ("わけがない", "わけがない"),
    "はずがない": ("はずがない", "はずがない"),
    "できません": ("できる", "できる"),
    "できない": ("できる", "できる"),
    "できなかった": ("できる", "できる"),
    "できた": ("できる", "できる"),
    "んです": ("のです", "のです"),
    "のです": ("のです", "のです"),
}


def candidate_stems(raw_word):
    stems = []
    if raw_word.endswith("っ") and len(raw_word) > 1:
        base = raw_word[:-1]
        stems.extend([base + "う", base + "る", base + "つ"])
    # Longest conjugation/auxiliary chains first so phrases like 頑張っています / 食べられなかった / 忘れない cleanly reduce
    suffixes = [
        "ていませんでした", "ていらっしゃいます",
        "ていました", "ていません", "ています", "ていない", "ていなかった",
        "でいました", "でいません", "でいます", "でいない", "でいなかった",
        "てしまった", "てしまう", "てしまいます", "でしまった", "でしまう",
        "てみた", "てみる", "ておいた", "ておく", "てきた", "てくる", "ていった", "ていく",
        "てくれた", "てくれる", "てあげた", "てあげる", "てもらった", "てもらう",
        "られなかった", "られませんでした", "られました", "られません", "られない", "られます", "られる", "られた",
        "させなかった", "させませんでした", "させました", "させません", "させない", "させます", "させる", "させた",
        "れなかった", "れませんでした", "れました", "れません", "れない", "れます", "れる",
        "ませんでした", "なかった", "ました", "ません", "ている", "ていた", "ていて", "でいる", "でいた",
        "てる", "てた", "でる", "でた", "ちゃった", "ちゃう", "じゃった", "じゃう",
        "くなかった", "たかった", "かった", "くない", "くて", "たい", "ない", "ます",
        "すぎた", "すぎる", "ながら",
        "った", "って", "んだ", "んで", "いた", "いて", "した", "して",
        "たら", "だら", "たり", "だり", "た", "て", "だ", "で",
    ]
    for suf in suffixes:
        if raw_word.endswith(suf) and len(raw_word) > len(suf):
            base = raw_word[: -len(suf)]
            if suf.startswith(("て", "た")) and base.endswith("っ"):
                # Try true dictionary forms (頑張る/支え合う/待つ) BEFORE raw stem 頑張っ
                stems.extend([base[:-1] + "る", base[:-1] + "う", base[:-1] + "つ", base])
            elif suf in ("った", "って", "た", "て") and not base.endswith("っ"):
                stems.extend([base + "る", base + "う", base + "っ"])
            elif suf in ("くなかった", "かった", "くない", "くて"):
                stems.append(base + "い")
            elif suf.startswith(("られ", "ない", "なかっ", "ます", "まし", "ませ", "たい", "たかっ")):
                stems.append(base + "る")
            stems.append(base)

    # Deduplicate preserving order
    seen = set()
    unique = []
    for s in stems:
        if s and s not in seen:
            seen.add(s)
            unique.append(s)
    return unique


def resolve_canonical_headword(raw_word, entry):
    if not entry:
        return raw_word, ""
    jp_list = entry.get("japanese") or []
    if not jp_list:
        return raw_word, ""

    raw_kanji = extract_kanji(raw_word)
    chosen = jp_list[0]
    if raw_kanji:
        for jp in jp_list:
            cand = jp.get("word") or ""
            if cand and all(k in cand for k in raw_kanji):
                chosen = jp
                break

    dict_word = (chosen.get("word") or "").strip()
    reading = (chosen.get("reading") or "").strip()

    senses = entry.get("senses") or []
    misc_tags = []
    if senses:
        misc_tags = [t.lower() for t in (senses[0].get("tags") or [])]
    usually_kana = any("kana alone" in t for t in misc_tags)

    # If original word had no kanji and Jisho says usually kana, keep natural kana dictionary form (e.g. できる)
    if not raw_kanji and usually_kana and reading:
        return reading, reading

    if dict_word:
        if raw_kanji:
            # Only adopt dict_word if it shares at least one kanji with raw_word (avoids unrelated swaps)
            if any(k in dict_word for k in raw_kanji):
                return dict_word, reading
        else:
            # Kana input: adopt reading/dict_word if valid
            return (reading if usually_kana and reading else dict_word), reading

    return (reading or raw_word), reading


def lookup_japanese_word(word):
    raw_word = (word or "").strip()
    if not raw_word:
        return {
            "word": "",
            "surface": "",
            "reading": "",
            "meaning": "",
            "meaning_en": "",
            "pos": "",
            "jlpt": "",
            "topic": "Khác",
        }

    if raw_word in LOOKUP_MEM_CACHE:
        return LOOKUP_MEM_CACHE[raw_word]

    # Fast path: Cloudflare Worker D1 lookup_cache + parallel Mazii/Jisho (<50-200ms)
    cloud_hit = fetch_json(
        f"{CLOUD_API_URL.rstrip('/')}/api/lookup?word={urllib.parse.quote(raw_word)}",
        timeout=5,
    )
    if isinstance(cloud_hit, dict) and cloud_hit.get("meaning") and cloud_hit["meaning"] != "Không tìm thấy nghĩa":
        LOOKUP_MEM_CACHE[raw_word] = cloud_hit
        return cloud_hit

    # 1. Check known grammar phrase canonical forms first (e.g., かもしれません -> かもしれない)
    grammar_hit = GRAMMAR_CANONICAL_MAP.get(raw_word)
    lookup_target = grammar_hit[0] if grammar_hit else raw_word

    entries = jisho_search(lookup_target)
    entry = pick_best_jisho_entry(lookup_target, entries)

    # 2. If lookup_target is inflected (e.g., 支え合った, 頑張っています, 食べられなかった, 忘れない, 嬉しかった),
    # try de-inflected stems to get exact dictionary form (辞書形) preserving all Kanji.
    raw_kanji = extract_kanji(lookup_target)
    if not grammar_hit:
        best_word = ((entry.get("japanese") or [{}])[0].get("word") or "") if entry else ""
        is_inflected = lookup_target.endswith((
            "ています", "ていた", "ている", "ていました", "ていません", "ていない",
            "られなかった", "られない", "られる", "ませんでした", "なかった",
            "ました", "ません", "ます", "かった", "ない", "たい", "った", "って",
        ))
        needs_stem_retry = (
            not entry
            or is_wiki_or_proper(entry)
            or (raw_kanji and not all(k in best_word for k in raw_kanji))
            or is_inflected
        )
        if needs_stem_retry:
            for stem in candidate_stems(lookup_target):
                if raw_kanji and len(extract_kanji(stem)) < len(raw_kanji):
                    continue
                alt_entries = jisho_search(stem)
                alt_entry = pick_best_jisho_entry(lookup_target, alt_entries, prefer_verb_adj=is_inflected)
                if alt_entry and not is_wiki_or_proper(alt_entry):
                    alt_word = (alt_entry.get("japanese") or [{}])[0].get("word") or ""
                    if not raw_kanji or all(k in alt_word for k in raw_kanji):
                        entry = alt_entry
                        break

    if grammar_hit:
        canonical_word, reading = grammar_hit
    else:
        canonical_word, reading = resolve_canonical_headword(lookup_target, entry)

    meaning_en = ""
    pos = ""
    jlpt = ""

    if entry:
        senses = entry.get("senses") or []
        if senses:
            eng_defs = senses[0].get("english_definitions") or []
            meaning_en = "; ".join(eng_defs[:3])
            pos_list = senses[0].get("parts_of_speech") or []
            pos = ", ".join(pos_list[:2])
        jlpt_list = entry.get("jlpt") or []
        if jlpt_list:
            jlpt = jlpt_list[0].replace("jlpt-", "").upper()

    # 3. Native Vietnamese dictionary lookup via Mazii (primary!)
    mazii = mazii_lookup_vi(canonical_word)
    meaning_vi = ""
    if mazii and mazii.get("meaning_vi"):
        meaning_vi = mazii["meaning_vi"]
        if not reading and mazii.get("reading"):
            reading = mazii["reading"]
        if not pos and mazii.get("kind"):
            pos = mazii["kind"]

    if not reading:
        reading = local_furigana_reading(canonical_word)

    # 4. Fallback translation to Vietnamese if Mazii missed
    if not meaning_vi:
        if meaning_en:
            meaning_vi = translate_vi(meaning_en, "en")
        if not meaning_vi:
            meaning_vi = translate_vi(canonical_word, "ja")

    if meaning_vi:
        meaning = meaning_vi
    elif meaning_en:
        meaning = meaning_en
    else:
        meaning = "Không tìm thấy nghĩa"

    topic = categorize_word(canonical_word, meaning, meaning_en, pos)
    res = {
        "word": canonical_word,
        "surface": raw_word,
        "reading": reading,
        "meaning": meaning,
        "meaning_en": meaning_en,
        "pos": pos,
        "jlpt": jlpt,
        "topic": topic,
    }
    if meaning_vi or meaning_en:
        LOOKUP_MEM_CACHE[raw_word] = res
    return res


def upsert_word(payload):
    word = (payload.get("word") or "").strip()
    if not word:
        return None

    reading = (payload.get("reading") or "").strip()
    meaning = (payload.get("meaning") or "").strip()
    meaning_en = (payload.get("meaning_en") or "").strip()
    pos = (payload.get("pos") or "").strip()
    jlpt = (payload.get("jlpt") or "").strip()
    source = (payload.get("source") or "manual").strip()
    source_title = (payload.get("source_title") or "").strip()
    source_url = (payload.get("source_url") or "").strip()
    context_sentence = (payload.get("context_sentence") or "").strip()
    notes = (payload.get("notes") or "").strip()
    explicit_topic = (payload.get("topic") or "").strip()

    # Normalize broken stems / inflected forms or fill missing meaning via lookup
    needs_normalize = (
        word.endswith("っ")
        or word.endswith("かっ")
        or (not payload.get("already_normalized") and (not meaning or meaning == "Không tìm thấy nghĩa"))
    )
    if needs_normalize:
        looked = lookup_japanese_word(word)
        if looked.get("word"):
            word = looked["word"]
        if looked.get("reading"):
            reading = looked["reading"]
        if not meaning or meaning == "Không tìm thấy nghĩa":
            meaning = looked["meaning"]
        if not meaning_en:
            meaning_en = looked["meaning_en"]
        if not pos:
            pos = looked["pos"]
        if not jlpt:
            jlpt = looked["jlpt"]

    if not reading:
        reading = local_furigana_reading(word)

    topic = explicit_topic if explicit_topic else categorize_word(word, meaning, meaning_en, pos)
    now_iso = iso_now()
    today = (payload.get("created_date") or today_str()).strip()

    conn = get_conn()
    conn.execute("DELETE FROM deleted_words WHERE word = ?", (word,))
    existing = conn.execute("SELECT * FROM words WHERE word = ?", (word,)).fetchone()
    if existing:
        new_count = (existing["lookup_count"] or 1) + 1
        conn.execute(
            """
            UPDATE words SET
                reading = CASE WHEN ? != '' THEN ? ELSE reading END,
                meaning = CASE WHEN ? != '' AND ? != 'Không tìm thấy nghĩa' THEN ? ELSE meaning END,
                meaning_en = CASE WHEN ? != '' THEN ? ELSE meaning_en END,
                pos = CASE WHEN ? != '' THEN ? ELSE pos END,
                jlpt = CASE WHEN ? != '' THEN ? ELSE jlpt END,
                topic = CASE WHEN ? != '' THEN ? ELSE topic END,
                source_title = CASE WHEN ? != '' THEN ? ELSE source_title END,
                source_url = CASE WHEN ? != '' THEN ? ELSE source_url END,
                context_sentence = CASE WHEN ? != '' THEN ? ELSE context_sentence END,
                notes = CASE WHEN ? != '' THEN ? ELSE notes END,
                lookup_count = ?,
                updated_at = ?
            WHERE id = ?
            """,
            (
                reading, reading,
                meaning, meaning, meaning,
                meaning_en, meaning_en,
                pos, pos,
                jlpt, jlpt,
                explicit_topic, explicit_topic,
                source_title, source_title,
                source_url, source_url,
                context_sentence, context_sentence,
                notes, notes,
                new_count,
                now_iso,
                existing["id"],
            ),
        )
        conn.commit()
        row = conn.execute("SELECT * FROM words WHERE id = ?", (existing["id"],)).fetchone()
        conn.close()
        trigger_async_cloud_sync()
        return dict(row)

    cur = conn.execute(
        """
        INSERT INTO words (
            word, reading, meaning, meaning_en, pos, jlpt, topic,
            source, source_title, source_url, context_sentence, notes,
            starred, lookup_count, mastery, repetitions, interval_days,
            ease_factor, next_review_at, created_date, created_at, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 1, 0, 0, 0, 2.5, ?, ?, ?, ?)
        """,
        (
            word, reading, meaning, meaning_en, pos, jlpt, topic,
            source, source_title, source_url, context_sentence, notes,
            today, today, now_iso, now_iso,
        ),
    )
    conn.commit()
    row = conn.execute("SELECT * FROM words WHERE id = ?", (cur.lastrowid,)).fetchone()
    conn.close()
    trigger_async_cloud_sync()
    return dict(row)


def apply_sm2_review(word_id, quality):
    """
    quality: 1 (Quên), 2 (Khó), 3 (Nhớ), 4 (Dễ)
    """
    conn = get_conn()
    row = conn.execute("SELECT * FROM words WHERE id = ?", (word_id,)).fetchone()
    if not row:
        conn.close()
        return None

    reps = row["repetitions"] or 0
    interval = row["interval_days"] or 0
    ef = row["ease_factor"] or 2.5

    if quality <= 1:
        reps = 0
        interval = 0
        mastery = 0
        ef = max(1.3, ef - 0.2)
    elif quality == 2:
        reps = max(1, reps)
        interval = 1 if interval <= 1 else max(2, int(round(interval * 1.2)))
        mastery = 1
        ef = max(1.3, ef - 0.1)
    elif quality == 3:
        reps += 1
        if reps == 1:
            interval = 1
        elif reps == 2:
            interval = 4
        else:
            interval = int(round(interval * ef))
        mastery = 2 if reps >= 3 else 1
    else:  # quality >= 4 (Dễ)
        reps += 1
        if reps == 1:
            interval = 3
        elif reps == 2:
            interval = 7
        else:
            interval = int(round(interval * ef * 1.3))
        ef = min(3.0, ef + 0.15)
        mastery = 2

    next_date = (now_local() + datetime.timedelta(days=interval)).strftime("%Y-%m-%d")
    conn.execute(
        """
        UPDATE words SET
            mastery = ?,
            repetitions = ?,
            interval_days = ?,
            ease_factor = ?,
            next_review_at = ?,
            updated_at = ?
        WHERE id = ?
        """,
        (mastery, reps, interval, round(ef, 2), next_date, iso_now(), word_id),
    )
    conn.commit()
    updated = conn.execute("SELECT * FROM words WHERE id = ?", (word_id,)).fetchone()
    conn.close()
    trigger_async_cloud_sync()
    return dict(updated)


def seed_sample_words():
    today = now_local()
    d0 = today.strftime("%Y-%m-%d")
    d1 = (today - datetime.timedelta(days=1)).strftime("%Y-%m-%d")
    d2 = (today - datetime.timedelta(days=2)).strftime("%Y-%m-%d")
    samples = [
        {
            "word": "気持ち",
            "reading": "きもち",
            "meaning": "cảm xúc, tâm trạng (feeling; sensation; mood)",
            "meaning_en": "feeling; sensation; mood",
            "pos": "Noun",
            "jlpt": "N4",
            "topic": "Cảm xúc & Tâm trạng",
            "source": "iina",
            "source_title": "First Love — Ep 01.mkv",
            "context_sentence": "言葉にできない気持ちを文字にしてみた。",
            "created_date": d0,
        },
        {
            "word": "言葉",
            "reading": "ことば",
            "meaning": "lời nói, từ ngữ (language; word; expression)",
            "meaning_en": "language; word; expression",
            "pos": "Noun",
            "jlpt": "N5",
            "topic": "Giao tiếp & Đời sống",
            "source": "iina",
            "source_title": "First Love — Ep 01.mkv",
            "context_sentence": "言葉にできない気持ちを文字にしてみた。",
            "created_date": d0,
        },
        {
            "word": "文字",
            "reading": "もじ",
            "meaning": "chữ viết, ký tự (letter; character)",
            "meaning_en": "letter; character",
            "pos": "Noun",
            "jlpt": "N4",
            "topic": "Học tập & Công việc",
            "source": "iina",
            "source_title": "First Love — Ep 01.mkv",
            "context_sentence": "言葉にできない気持ちを文字にしてみた。",
            "created_date": d0,
        },
        {
            "word": "桜餅",
            "reading": "さくらもち",
            "meaning": "bánh mochi lá hoa anh đào (sakuramochi; rice cake wrapped in cherry leaf)",
            "meaning_en": "sakuramochi; rice cake wrapped in cherry leaf",
            "pos": "Noun",
            "jlpt": "",
            "topic": "Ẩm thực & Ăn uống",
            "source": "web",
            "source_title": "NHK News Web Easy",
            "source_url": "https://www3.nhk.or.jp/news/easy/",
            "context_sentence": "春になると甘い桜餅が食べたくなります。",
            "created_date": d1,
        },
        {
            "word": "懐かしい",
            "reading": "なつかしい",
            "meaning": "hoài niệm, nhớ nhung (dear; desired; missed; nostalgic)",
            "meaning_en": "dear; desired; missed; nostalgic",
            "pos": "I-adjective",
            "jlpt": "N3",
            "topic": "Cảm xúc & Tâm trạng",
            "source": "web",
            "source_title": "Note.com — エッセイ",
            "source_url": "https://note.com/",
            "context_sentence": "この曲を聴くと、学生時代が懐かしい。",
            "created_date": d1,
        },
        {
            "word": "木漏れ日",
            "reading": "こもれび",
            "meaning": "ánh nắng xuyên qua kẽ lá (sunlight filtering through trees)",
            "meaning_en": "sunlight filtering through trees",
            "pos": "Noun",
            "jlpt": "",
            "topic": "Thời gian & Tự nhiên",
            "source": "web",
            "source_title": "Wikipedia 日本語",
            "source_url": "https://ja.wikipedia.org/",
            "context_sentence": "静かな森の中で木漏れ日を浴びながら歩いた。",
            "created_date": d2,
        },
        {
            "word": "頑張る",
            "reading": "がんばる",
            "meaning": "cố gắng, nỗ lực hết sức (to persevere; to try one's best)",
            "meaning_en": "to persevere; to try one's best",
            "pos": "Verb",
            "jlpt": "N4",
            "topic": "Học tập & Công việc",
            "source": "iina",
            "source_title": "Anime — Ep 03.mkv",
            "context_sentence": "明日の試験のために、もう少し頑張ろう！",
            "created_date": d2,
        },
    ]
    inserted = []
    for item in samples:
        inserted.append(upsert_word(item))
    return inserted


class KotobaHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        sys.stderr.write(f"[SakuraKotoba] {format % args}\n")

    def send_cors_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PATCH, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")

    def send_json(self, obj, status=200):
        body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_cors_headers()
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def send_file(self, filepath):
        if not os.path.isfile(filepath):
            self.send_json({"error": "Not found"}, status=404)
            return
        ext = os.path.splitext(filepath)[1].lower()
        mime_map = {
            ".html": "text/html; charset=utf-8",
            ".css": "text/css; charset=utf-8",
            ".js": "application/javascript; charset=utf-8",
            ".svg": "image/svg+xml",
            ".png": "image/png",
            ".json": "application/json; charset=utf-8",
        }
        ctype = mime_map.get(ext, "application/octet-stream")
        with open(filepath, "rb") as f:
            data = f.read()
        self.send_response(200)
        self.send_cors_headers()
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def read_json_body(self):
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0:
            return {}
        raw = self.rfile.read(length).decode("utf-8", errors="replace")
        try:
            return json.loads(raw)
        except Exception:
            return {}

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_cors_headers()
        self.end_headers()

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path
        qs = urllib.parse.parse_qs(parsed.query)

        if path == "/api/health":
            lan_ip = get_lan_ip()
            self.send_json({
                "ok": True,
                "app": "Sakura Kotoba",
                "port": PORT,
                "lanIp": lan_ip,
                "lanUrl": f"http://{lan_ip}:{PORT}",
                "cloudUrl": CLOUD_API_URL,
            })
            return

        if path == "/api/cloud/status":
            token = get_setting("cloud_token", "")
            email = get_setting("cloud_email", "")
            last_sync = get_setting("last_synced_at", "")
            self.send_json({
                "loggedIn": bool(token and email),
                "email": email,
                "cloudUrl": CLOUD_API_URL,
                "lastSyncedAt": last_sync,
            })
            return

        if path == "/api/lookup":
            word = (qs.get("word") or [""])[0]
            result = lookup_japanese_word(word)
            self.send_json(result)
            return

        if path == "/api/tts":
            text = (qs.get("text") or qs.get("word") or [""])[0].strip()
            kana = (qs.get("kana") or qs.get("reading") or [""])[0].strip()
            mp3, src = fetch_tts_mp3(text, kana)
            if mp3:
                self.send_response(200)
                self.send_cors_headers()
                self.send_header("Content-Type", "audio/mpeg")
                self.send_header("X-TTS-Source", src)
                self.send_header("Access-Control-Expose-Headers", "X-TTS-Source")
                self.send_header("Cache-Control", "public, max-age=86400")
                self.send_header("Content-Length", str(len(mp3)))
                self.end_headers()
                self.wfile.write(mp3)
                return
            # Offline macOS fallback using system 'say'
            if text:
                try:
                    subprocess.Popen(["/usr/bin/say", "-v", "Kyoko", text])
                    self.send_json({"ok": True, "fallback": "macos-say"})
                    return
                except Exception:
                    pass
            self.send_json({"error": "TTS unavailable"}, status=502)
            return

        if path == "/api/stats":
            conn = get_conn()
            today = today_str()
            total = conn.execute("SELECT COUNT(*) FROM words").fetchone()[0]
            today_count = conn.execute(
                "SELECT COUNT(*) FROM words WHERE created_date = ?", (today,)
            ).fetchone()[0]
            due_count = conn.execute(
                "SELECT COUNT(*) FROM words WHERE next_review_at <= ? OR next_review_at = ''",
                (today,),
            ).fetchone()[0]
            mastered = conn.execute("SELECT COUNT(*) FROM words WHERE mastery = 2").fetchone()[0]
            iina_count = conn.execute("SELECT COUNT(*) FROM words WHERE source = 'iina'").fetchone()[0]
            web_count = conn.execute("SELECT COUNT(*) FROM words WHERE source = 'web'").fetchone()[0]
            topics = [
                dict(r)
                for r in conn.execute(
                    "SELECT topic, COUNT(*) as count FROM words GROUP BY topic ORDER BY count DESC"
                ).fetchall()
            ]
            dates = [
                dict(r)
                for r in conn.execute(
                    "SELECT created_date as date, COUNT(*) as count FROM words GROUP BY created_date ORDER BY created_date DESC"
                ).fetchall()
            ]
            movies = [
                dict(r)
                for r in conn.execute(
                    "SELECT source_title as title, COUNT(*) as count FROM words WHERE source = 'iina' AND source_title != '' GROUP BY source_title ORDER BY count DESC, title ASC"
                ).fetchall()
            ]
            lan_ip = get_lan_ip()
            conn.close()
            self.send_json(
                {
                    "total": total,
                    "today": today_count,
                    "due": due_count,
                    "mastered": mastered,
                    "iina": iina_count,
                    "web": web_count,
                    "topics": topics,
                    "dates": dates,
                    "movies": movies,
                    "allTopics": TOPICS,
                    "lanUrl": f"http://{lan_ip}:{PORT}",
                }
            )
            return

        if path == "/api/cloud/register":
            resp = cloud_request("/api/auth/register", method="POST", payload=body)
            if not resp.get("ok"):
                self.send_json({"ok": False, "error": resp.get("error", "Đăng ký thất bại")}, status=400)
                return
            tok = resp.get("token", "")
            em = (resp.get("user") or {}).get("email", "")
            set_setting("cloud_token", tok)
            set_setting("cloud_email", em)
            set_setting("last_synced_at", "")
            write_session_file(tok, em)
            sync_res = sync_with_cloud(force_full=True)
            self.send_json({"ok": True, "email": em, "sync": sync_res})
            return

        if path == "/api/cloud/login":
            resp = cloud_request("/api/auth/login", method="POST", payload=body)
            if not resp.get("ok"):
                self.send_json({"ok": False, "error": resp.get("error", "Đăng nhập thất bại")}, status=401)
                return
            tok = resp.get("token", "")
            em = (resp.get("user") or {}).get("email", "")
            set_setting("cloud_token", tok)
            set_setting("cloud_email", em)
            set_setting("last_synced_at", "")
            write_session_file(tok, em)
            sync_res = sync_with_cloud(force_full=True)
            self.send_json({"ok": True, "email": em, "sync": sync_res})
            return

        if path == "/api/cloud/logout":
            set_setting("cloud_token", "")
            set_setting("cloud_email", "")
            set_setting("last_synced_at", "")
            write_session_file("", "")
            self.send_json({"ok": True})
            return

        if path == "/api/cloud/sync":
            res = sync_with_cloud(force_full=bool(body.get("full")))
            self.send_json(res, status=200 if res.get("ok") else 400)
            return

        if path == "/api/subtitles":
            self.send_json({"movies": list_ai_sub_movies(), "dir": AI_SUBS_DIR})
            return

        m_sub_dl = re.match(r"^/api/subtitles/([a-fA-F0-9]+)/download$", path)
        if m_sub_dl:
            sub_id = m_sub_dl.group(1)
            p = _safe_sub_path(sub_id)
            if not p:
                self.send_json({"error": "Not found"}, status=404)
                return
            with open(p, "r", encoding="utf-8") as f:
                data = json.load(f)
            lang = (qs.get("lang") or ["vi"])[0]
            stem = os.path.splitext(data.get("movie_name") or sub_id)[0]
            ai_segs = _merge_sub_chunks(data)
            if lang == "ja":
                content = _build_srt_from_segs(ai_segs, "text", 0.0)
                fname = f"{stem}.ja.sakura.srt"
            else:
                offset = float(data.get("vi_offset") or 0.0)
                custom_vi = data.get("custom_vi_segments") or []
                content = (
                    _build_srt_from_segs(custom_vi, "text", offset)
                    if custom_vi
                    else _build_srt_from_segs(ai_segs, "vi", offset)
                )
                fname = f"{stem}.vi.sakura.srt"
            raw_bytes = content.encode("utf-8")
            self.send_response(200)
            self.send_cors_headers()
            self.send_header("Content-Type", "application/x-subrip; charset=utf-8")
            self.send_header("Content-Disposition", f'attachment; filename="{urllib.parse.quote(fname)}"')
            self.send_header("Content-Length", str(len(raw_bytes)))
            self.end_headers()
            self.wfile.write(raw_bytes)
            return

        m_sub_job = re.match(r"^/api/subtitles/([a-fA-F0-9]+)/job$", path)
        if m_sub_job:
            sub_id = m_sub_job.group(1)
            p = _safe_sub_path(sub_id)
            if not p:
                self.send_json({"error": "Not found"}, status=404)
                return
            with open(p, "r", encoding="utf-8") as f:
                data = json.load(f)
            mpath = str(data.get("movie_path") or "")
            if not mpath or not os.path.isfile(FULL_MOVIE_WORKER):
                self.send_json({"ok": False, "running": False, "job": {}})
                return
            try:
                proc = subprocess.run(
                    [sys.executable, FULL_MOVIE_WORKER, "status", mpath],
                    capture_output=True, text=True, timeout=6,
                )
                if proc.returncode == 0 and proc.stdout.strip().startswith("{"):
                    self.send_json(json.loads(proc.stdout))
                    return
            except Exception as exc:
                self.send_json({"ok": False, "error": str(exc)}, status=500)
                return
            self.send_json({"ok": True, "running": False, "job": {}})
            return

        m_sub = re.match(r"^/api/subtitles/([a-fA-F0-9]+)$", path)
        if m_sub:
            sub_id = m_sub.group(1)
            p = _safe_sub_path(sub_id)
            if not p:
                self.send_json({"error": "Not found"}, status=404)
                return
            with open(p, "r", encoding="utf-8") as f:
                data = json.load(f)
            self.send_json({
                "id": sub_id,
                "movie_name": data.get("movie_name") or sub_id,
                "movie_path": data.get("movie_path") or "",
                "vi_offset": float(data.get("vi_offset") or 0.0),
                "custom_vi_name": str(data.get("custom_vi_name") or ""),
                "custom_vi_segments": data.get("custom_vi_segments") or [],
                "segments": _merge_sub_chunks(data),
            })
            return

        if path == "/api/words":
            conn = get_conn()
            clauses = []
            params = []

            q = (qs.get("q") or [""])[0].strip()
            if q:
                clauses.append(
                    "(word LIKE ? OR reading LIKE ? OR meaning LIKE ? OR context_sentence LIKE ? OR source_title LIKE ?)"
                )
                like = f"%{q}%"
                params.extend([like, like, like, like, like])

            topic = (qs.get("topic") or [""])[0].strip()
            if topic and topic != "all":
                clauses.append("topic = ?")
                params.append(topic)

            source = (qs.get("source") or [""])[0].strip()
            if source and source != "all":
                clauses.append("source = ?")
                params.append(source)

            date_val = (qs.get("date") or [""])[0].strip()
            if date_val and date_val != "all":
                clauses.append("created_date = ?")
                params.append(date_val)

            movie_val = (qs.get("movie") or [""])[0].strip()
            if movie_val and movie_val != "all":
                clauses.append("source_title = ?")
                params.append(movie_val)

            starred = (qs.get("starred") or [""])[0].strip()
            if starred == "1":
                clauses.append("starred = 1")

            due_only = (qs.get("due") or [""])[0].strip()
            if due_only == "1":
                clauses.append("(next_review_at <= ? OR next_review_at = '')")
                params.append(today_str())

            where = f"WHERE {' AND '.join(clauses)}" if clauses else ""
            rows = conn.execute(
                f"SELECT * FROM words {where} ORDER BY created_date DESC, updated_at DESC",
                params,
            ).fetchall()
            conn.close()
            self.send_json({"words": [dict(r) for r in rows]})
            return

        if path == "/api/export/anki":
            conn = get_conn()
            rows = conn.execute(
                "SELECT word, reading, meaning, context_sentence, topic, jlpt, source_title FROM words ORDER BY created_date DESC"
            ).fetchall()
            conn.close()
            buf = io.StringIO()
            writer = csv.writer(buf, delimiter="\t")
            for r in rows:
                front = f"{r['word']} [{r['reading']}]" if r["reading"] else r["word"]
                back_parts = [r["meaning"]]
                if r["context_sentence"]:
                    back_parts.append(f"Ví dụ: {r['context_sentence']}")
                if r["source_title"]:
                    back_parts.append(f"Nguồn: {r['source_title']}")
                tags = re.sub(r"\s+", "_", r["topic"] or "Khac")
                if r["jlpt"]:
                    tags += f" {r['jlpt']}"
                writer.writerow([front, "<br>".join(back_parts), tags])
            data = buf.getvalue().encode("utf-8")
            self.send_response(200)
            self.send_cors_headers()
            self.send_header("Content-Type", "text/tab-separated-values; charset=utf-8")
            self.send_header("Content-Disposition", 'attachment; filename="sakura-kotoba-anki.tsv"')
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return

        # Static web UI files
        if path == "/" or path == "":
            self.send_file(os.path.join(WEB_DIR, "index.html"))
            return

        rel = path.lstrip("/")
        safe = os.path.normpath(os.path.join(WEB_DIR, rel))
        if safe.startswith(WEB_DIR) and os.path.isfile(safe):
            self.send_file(safe)
            return

        self.send_json({"error": "Not found"}, status=404)

    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path
        body = self.read_json_body()

        if path == "/api/cloud/register":
            resp = cloud_request("/api/auth/register", method="POST", payload=body)
            if not resp.get("ok"):
                self.send_json({"ok": False, "error": resp.get("error", "Đăng ký thất bại")}, status=400)
                return
            tok = resp.get("token", "")
            em = (resp.get("user") or {}).get("email", "")
            set_setting("cloud_token", tok)
            set_setting("cloud_email", em)
            set_setting("last_synced_at", "")
            write_session_file(tok, em)
            sync_res = sync_with_cloud(force_full=True)
            self.send_json({"ok": True, "email": em, "sync": sync_res})
            return

        if path == "/api/cloud/login":
            resp = cloud_request("/api/auth/login", method="POST", payload=body)
            if not resp.get("ok"):
                self.send_json({"ok": False, "error": resp.get("error", "Đăng nhập thất bại")}, status=401)
                return
            tok = resp.get("token", "")
            em = (resp.get("user") or {}).get("email", "")
            set_setting("cloud_token", tok)
            set_setting("cloud_email", em)
            set_setting("last_synced_at", "")
            write_session_file(tok, em)
            sync_res = sync_with_cloud(force_full=True)
            self.send_json({"ok": True, "email": em, "sync": sync_res})
            return

        if path == "/api/cloud/logout":
            set_setting("cloud_token", "")
            set_setting("cloud_email", "")
            set_setting("last_synced_at", "")
            write_session_file("", "")
            self.send_json({"ok": True})
            return

        if path == "/api/cloud/sync":
            res = sync_with_cloud(force_full=bool(body.get("full")))
            self.send_json(res, status=200 if res.get("ok") else 400)
            return

        m_sub_up = re.match(r"^/api/subtitles/([a-fA-F0-9]+)/upload-vi-srt$", path)
        if m_sub_up:
            sub_id = m_sub_up.group(1)
            p = _safe_sub_path(sub_id)
            if not p:
                self.send_json({"error": "Không tìm thấy phim"}, status=404)
                return
            content = str(body.get("content") or "")
            filename = str(body.get("filename") or "vietsub.srt").strip()
            parsed_segs = parse_srt_text(content)
            if not parsed_segs:
                self.send_json({"ok": False, "error": "File .srt không hợp lệ hoặc không có dòng phụ đề"}, status=400)
                return
            with open(p, "r", encoding="utf-8") as f:
                data = json.load(f)
            data["custom_vi_segments"] = parsed_segs
            data["custom_vi_name"] = filename
            _save_sub_cache(sub_id, data)
            self.send_json({
                "ok": True,
                "count": len(parsed_segs),
                "custom_vi_name": filename,
                "custom_vi_segments": parsed_segs,
            })
            return

        m_sub_clr = re.match(r"^/api/subtitles/([a-fA-F0-9]+)/clear-vi-srt$", path)
        if m_sub_clr:
            sub_id = m_sub_clr.group(1)
            p = _safe_sub_path(sub_id)
            if not p:
                self.send_json({"error": "Not found"}, status=404)
                return
            with open(p, "r", encoding="utf-8") as f:
                data = json.load(f)
            data["custom_vi_segments"] = []
            data["custom_vi_name"] = ""
            _save_sub_cache(sub_id, data)
            self.send_json({"ok": True})
            return

        m_sub_job_post = re.match(r"^/api/subtitles/([a-fA-F0-9]+)/job$", path)
        if m_sub_job_post:
            sub_id = m_sub_job_post.group(1)
            p = _safe_sub_path(sub_id)
            if not p:
                self.send_json({"error": "Not found"}, status=404)
                return
            with open(p, "r", encoding="utf-8") as f:
                data = json.load(f)
            mpath = str(data.get("movie_path") or "")
            if not mpath or not os.path.isfile(mpath):
                self.send_json({"ok": False, "error": "Không tìm thấy file phim trên máy"}, status=400)
                return
            action = "stop" if body.get("action") == "stop" else "start"
            try:
                cmd = [sys.executable, FULL_MOVIE_WORKER, action, mpath]
                if action == "start":
                    cmd.extend(["0", "auto"])
                proc = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
                if proc.returncode == 0 and proc.stdout.strip().startswith("{"):
                    self.send_json(json.loads(proc.stdout))
                    return
            except Exception as exc:
                self.send_json({"ok": False, "error": str(exc)}, status=500)
                return
            self.send_json({"ok": False, "error": "Không thể điều khiển tiến trình dịch cả phim"}, status=500)
            return

        m_sub_upd = re.match(r"^/api/subtitles/([a-fA-F0-9]+)/update$", path)
        if m_sub_upd:
            sub_id = m_sub_upd.group(1)
            p = _safe_sub_path(sub_id)
            if not p:
                self.send_json({"error": "Not found"}, status=404)
                return
            with open(p, "r", encoding="utf-8") as f:
                data = json.load(f)
            if "vi_offset" in body:
                try:
                    data["vi_offset"] = round(float(body["vi_offset"]), 2)
                except Exception:
                    pass
            if "custom_index" in body:
                idx = int(body["custom_index"])
                c_segs = data.get("custom_vi_segments") or []
                if 0 <= idx < len(c_segs):
                    if "text" in body:
                        c_segs[idx]["text"] = str(body["text"]).strip()
                    if "start" in body:
                        c_segs[idx]["start"] = round(float(body["start"]), 2)
                    if "end" in body:
                        c_segs[idx]["end"] = round(float(body["end"]), 2)
                    data["custom_vi_segments"] = c_segs
            if "chunk_key" in body and "seg_idx" in body:
                ck = str(body["chunk_key"])
                si = int(body["seg_idx"])
                chunks = data.get("chunks") or {}
                if ck in chunks and 0 <= si < len(chunks[ck]):
                    if "vi" in body:
                        chunks[ck][si]["vi"] = str(body["vi"]).strip()
                    if "text" in body:
                        chunks[ck][si]["text"] = str(body["text"]).strip()
            _save_sub_cache(sub_id, data)
            self.send_json({"ok": True, "vi_offset": float(data.get("vi_offset") or 0.0)})
            return

        if path == "/api/words":
            saved = upsert_word(body)
            if not saved:
                self.send_json({"error": "Missing word"}, status=400)
                return
            self.send_json({"ok": True, "word": saved}, status=201)
            return

        if path == "/api/seed":
            seeded = seed_sample_words()
            self.send_json({"ok": True, "count": len(seeded)})
            return

        m = re.match(r"^/api/words/(\d+)/review$", path)
        if m:
            word_id = int(m.group(1))
            quality = int(body.get("quality", 3))
            updated = apply_sm2_review(word_id, quality)
            if not updated:
                self.send_json({"error": "Word not found"}, status=404)
                return
            self.send_json({"ok": True, "word": updated})
            return

        self.send_json({"error": "Not found"}, status=404)

    def do_PATCH(self):
        parsed = urllib.parse.urlparse(self.path)
        m = re.match(r"^/api/words/(\d+)$", parsed.path)
        if not m:
            self.send_json({"error": "Not found"}, status=404)
            return

        word_id = int(m.group(1))
        body = self.read_json_body()
        allowed = ["word", "reading", "meaning", "topic", "notes", "context_sentence", "starred", "jlpt"]
        sets = []
        params = []
        for field in allowed:
            if field in body:
                sets.append(f"{field} = ?")
                params.append(body[field])
        if not sets:
            self.send_json({"error": "No valid fields"}, status=400)
            return
        sets.append("updated_at = ?")
        params.append(iso_now())
        params.append(word_id)

        conn = get_conn()
        conn.execute(f"UPDATE words SET {', '.join(sets)} WHERE id = ?", params)
        conn.commit()
        row = conn.execute("SELECT * FROM words WHERE id = ?", (word_id,)).fetchone()
        conn.close()
        if not row:
            self.send_json({"error": "Word not found"}, status=404)
            return
        trigger_async_cloud_sync()
        self.send_json({"ok": True, "word": dict(row)})

    def do_DELETE(self):
        parsed = urllib.parse.urlparse(self.path)
        m = re.match(r"^/api/words/(\d+)$", parsed.path)
        if not m:
            self.send_json({"error": "Not found"}, status=404)
            return

        word_id = int(m.group(1))
        conn = get_conn()
        row = conn.execute("SELECT word FROM words WHERE id = ?", (word_id,)).fetchone()
        if row:
            conn.execute(
                "INSERT INTO deleted_words (word, deleted_at) VALUES (?, ?) ON CONFLICT(word) DO UPDATE SET deleted_at = excluded.deleted_at",
                (row["word"], iso_now()),
            )
        conn.execute("DELETE FROM words WHERE id = ?", (word_id,))
        conn.commit()
        conn.close()
        trigger_async_cloud_sync()
        self.send_json({"ok": True})


def _periodic_cloud_sync():
    while True:
        try:
            if get_setting("cloud_token", ""):
                sync_with_cloud()
        except Exception:
            pass
        threading.Event().wait(60)


def main():
    init_db()
    tok = get_setting("cloud_token", "")
    em = get_setting("cloud_email", "")
    if tok:
        write_session_file(tok, em)
    threading.Thread(target=_periodic_cloud_sync, daemon=True).start()
    server = ThreadingHTTPServer((HOST, PORT), KotobaHandler)
    print(f"🌸 Sakura Kotoba đang chạy tại http://{HOST}:{PORT}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nĐã dừng Sakura Kotoba.")


if __name__ == "__main__":
    main()
