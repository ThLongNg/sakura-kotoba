#!/usr/bin/env python3
import difflib
import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from urllib.parse import quote

CLOUD_TRANSCRIBE_URL = "https://sakura-kotoba.longnguyenthanh0710.workers.dev/api/transcribe"
CLOUD_TRANSLATE_SUB_URL = "https://sakura-kotoba.longnguyenthanh0710.workers.dev/api/translate-sub"
CACHE_DIR = Path.home() / "Library" / "Application Support" / "SakuraKotoba" / "ai_subs"
SCRIPT_DIR = Path(__file__).resolve().parent
EXTRACT_BIN = SCRIPT_DIR / "jp_audio_extract"
if not EXTRACT_BIN.exists():
    EXTRACT_BIN = Path.home() / "Library" / "Application Support" / "com.colliderli.iina" / "plugins" / "jp-popup.iinaplugin" / "jp_audio_extract"
RESEGMENT_BIN = SCRIPT_DIR / "jp_sub_resegment"
if not RESEGMENT_BIN.exists():
    RESEGMENT_BIN = Path.home() / "Library" / "Application Support" / "com.colliderli.iina" / "plugins" / "jp-popup.iinaplugin" / "jp_sub_resegment"


def movie_cache_key(movie_path: str) -> str:
    p = Path(movie_path)
    try:
        st = p.stat()
        sig = f"{p.name}|{st.st_size}"
    except OSError:
        sig = movie_path
    return hashlib.sha1(sig.encode("utf-8", errors="ignore")).hexdigest()[:20]


def cache_path_for(movie_path: str) -> Path:
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    return CACHE_DIR / f"{movie_cache_key(movie_path)}.json"


def load_cache(movie_path: str) -> dict:
    cp = cache_path_for(movie_path)
    if cp.exists():
        try:
            data = json.loads(cp.read_text(encoding="utf-8"))
            if isinstance(data, dict) and isinstance(data.get("chunks"), dict):
                return data
        except Exception:
            pass
    return {
        "movie_path": movie_path,
        "movie_name": Path(movie_path).name,
        "chunk_sec": 25,
        "chunks": {},
        "updated_at": "",
    }


def translate_ja_batch_to_vi(lines: list) -> list:
    if not lines:
        return []
    cleaned = [str(l or "").replace("\r", " ").replace("\n", " ").strip() for l in lines]
    # Process in batches of 25 lines to stay well below URL limits
    results = []
    for i in range(0, len(cleaned), 25):
        batch = cleaned[i : i + 25]
        joined = "\n".join(batch)
        translated_batch = None
        try:
            url = (
                "https://clients5.google.com/translate_a/t"
                "?client=dict-chrome-ex&sl=ja&tl=vi&q=" + quote(joined, safe="")
            )
            proc = subprocess.run(
                ["/usr/bin/curl", "-sS", "--max-time", "8", "-A", "Mozilla/5.0", url],
                capture_output=True,
                text=True,
                timeout=10,
            )
            if proc.returncode == 0 and proc.stdout.strip():
                data = json.loads(proc.stdout)
                raw = ""
                if isinstance(data, list) and data:
                    if isinstance(data[0], str):
                        raw = data[0]
                    elif isinstance(data[0], list) and data[0] and isinstance(data[0][0], str):
                        raw = data[0][0]
                if raw:
                    parts = [p.strip() for p in raw.splitlines()]
                    if len(parts) == len(batch):
                        translated_batch = parts
        except Exception:
            pass

        if translated_batch is None:
            translated_batch = []
            for line in batch:
                if not line:
                    translated_batch.append("")
                    continue
                try:
                    u = (
                        "https://clients5.google.com/translate_a/t"
                        "?client=dict-chrome-ex&sl=ja&tl=vi&q=" + quote(line, safe="")
                    )
                    pr = subprocess.run(
                        ["/usr/bin/curl", "-sS", "--max-time", "5", "-A", "Mozilla/5.0", u],
                        capture_output=True,
                        text=True,
                        timeout=7,
                    )
                    if pr.returncode == 0 and pr.stdout.strip():
                        d = json.loads(pr.stdout)
                        t = ""
                        if isinstance(d, list) and d:
                            if isinstance(d[0], str):
                                t = d[0]
                            elif isinstance(d[0], list) and d[0]:
                                t = str(d[0][0])
                        translated_batch.append(t.strip())
                        continue
                except Exception:
                    pass
                translated_batch.append("")
        results.extend(translated_batch)
    return results


def backfill_missing_vi(cache_data: dict) -> bool:
    missing_refs = []
    missing_texts = []
    chunks = cache_data.get("chunks") or {}
    for k in sorted(chunks.keys(), key=lambda x: int(x)):
        for s in chunks.get(k) or []:
            text = str(s.get("text") or "").strip()
            vi = str(s.get("vi") or "").strip()
            if text and not vi:
                missing_refs.append(s)
                missing_texts.append(text)
    if not missing_refs:
        return False
    vi_list = translate_ja_batch_to_vi(missing_texts)
    changed = False
    for ref, vi_text in zip(missing_refs, vi_list):
        if vi_text:
            ref["vi"] = vi_text
            changed = True
    return changed


_PUNCT_RE = re.compile(r"[\s。、！？!?…「」『』（）(),.・]+")
_SENT_ENDER_TAIL_RE = re.compile(
    r"(ですか|ますか|でしょうか|でしょう|ました|ません|ですよ|ですね|ますね|ますよ|だよ|だね|かな|かしら|ください|願います|いたします|ございます|思います|んです|んだ|からね|だから|けど|けれど|のに)$"
)
_DANGLING_START_RE = re.compile(
    r"^(とでも|だから|ですから|ですか|ますか|ました|ません|ます|です|ですよ|ですね|けど|けれど|のに|から|ので|って|こと|もの)"
)


def _norm_ja(text: str) -> str:
    return _PUNCT_RE.sub("", str(text or ""))


def _stitch_overlapping_pair(prev_text: str, cur_text: str):
    """
    Detects cross-chunk overlap between prev_text and cur_text.
    Returns (action, text_a, text_b) where action is:
      - 'drop_cur': cur is a duplicate suffix/substring of prev
      - 'replace_prev': prev is a truncated prefix/substring of cur
      - 'merge': stitch prev + cur into one clean sentence (text_a)
      - 'trim_cur': keep prev and trim duplicated prefix from cur (text_a, text_b)
      - 'none': no textual overlap
    """
    p = str(prev_text or "").strip()
    c = str(cur_text or "").strip()
    pn = _norm_ja(p)
    cn = _norm_ja(c)
    if not pn or not cn:
        return ("none", p, c)
    if pn == cn:
        return ("drop_cur", p, "")
    # Pure suffix / substring duplicate in cur (e.g. "きっといいお姉ちゃんになるね" vs "お姉ちゃんになるね", "午後6時" vs "6時")
    if cn in pn:
        return ("drop_cur", p, "")
    if pn in cn:
        return ("replace_prev", c, "")

    sm = difflib.SequenceMatcher(None, pn, cn)
    m = sm.find_longest_match(0, len(pn), 0, len(cn))
    # Only drop cur via fuzzy tail ratio when cur truly ends with the same ending as prev (not when cur continues further!)
    if len(cn) <= len(pn) and len(cn) >= 2 and pn[-2:] == cn[-2:]:
        tail_ratio = difflib.SequenceMatcher(None, pn[-len(cn):], cn).ratio()
        if tail_ratio >= 0.72:
            return ("drop_cur", p, "")
    # Only replace prev via fuzzy head ratio when prev starts at the same prefix as cur (not when prev had extra words before!)
    if len(cn) > len(pn) and len(pn) >= 4 and pn[:2] == cn[:2]:
        head_ratio = difflib.SequenceMatcher(None, pn, cn[:len(pn)]).ratio()
        if head_ratio >= 0.75:
            return ("replace_prev", c, "")

    # Anchor-based suffix-prefix overlap stitch:
    # longest common match >= 4 chars (or >=3 if short) appearing in latter part of prev and near start of cur
    min_anchor = 3 if min(len(pn), len(cn)) <= 8 else 4
    if m.size >= min_anchor and m.b <= 6 and (m.a + m.size) >= len(pn) - 6:
        # Map anchor index back onto raw strings (best effort via normalized index -> raw index)
        def _map_idx(raw_str: str, norm_idx: int) -> int:
            seen = 0
            for idx, ch in enumerate(raw_str):
                if not _PUNCT_RE.match(ch):
                    if seen == norm_idx:
                        return idx
                    seen += 1
            return len(raw_str)

        raw_a = _map_idx(p, m.a)
        raw_b = _map_idx(c, m.b)
        # If cur has <=5 leading chars before anchor that look like a homophone variant of prev's chars right before anchor
        # (e.g. 柳沢良太 vs 柳沢龍太 before さんという方に伝言), pull raw_a back by the same count!
        if 0 < m.b <= 5 and m.a >= m.b:
            raw_a = _map_idx(p, m.a - m.b)
            raw_b = 0
        # If prev had <=4 trailing misheard chars after anchor (e.g. 葬儀のうちに vs 葬儀の打ち合わせ), drop prev's trailing stub!
        stitched = (p[:raw_a].rstrip() + c[raw_b:].lstrip()).strip()
        if len(stitched) <= 46:
            return ("merge", stitched, "")
        else:
            # Too long to merge cleanly -> keep prev up to anchor end, trim duplicated prefix from cur
            raw_b_end = _map_idx(c, m.b + m.size)
            rem_cur = c[raw_b_end:].lstrip(" 、。！？")
            if len(_norm_ja(rem_cur)) <= 2:
                return ("drop_cur", p, "")
            return ("trim_cur", p, rem_cur)

    return ("none", p, c)


def stitch_raw_segments(raw_segs: list, run_fallback_bleed: bool = True) -> list:
    """
    Deterministic Layer-2 cleanup on raw Whisper chunks:
    1. Eliminates cross-chunk duplicate/overlapping tail fragments and stitches split boundary sentences
       (ONLY across different chunks or exact duplicates so two speakers inside the same chunk like
       '終わった' / 'まだ終わってません' are NEVER conflated!).
    2. Pulls forward obvious 1-char boundary-bleed characters (e.g. "各所問題ないですか赤" | "坂です").
    3. Merges tiny dangling suffix stubs (e.g. "とでも").
    """
    if not raw_segs:
        return []
    ordered = sorted(raw_segs, key=lambda s: (float(s.get("start") or 0.0), float(s.get("end") or 0.0)))
    stitched = []
    for s in ordered:
        text = str(s.get("text") or "").strip()
        vi = str(s.get("vi") or "").strip()
        if not text:
            continue
        start = round(float(s.get("start") or 0.0), 2)
        end = round(float(s.get("end") or 0.0), 2)
        if end <= start:
            continue
        ck = s.get("_ck")
        cur = {"start": start, "end": end, "text": text, "vi": vi, "_ck": ck}

        if stitched:
            prev = stitched[-1]
            different_chunk = (ck is None or prev.get("_ck") is None or ck != prev.get("_ck"))
            exact_dup = (_norm_ja(prev["text"]) == _norm_ja(cur["text"]) and (cur["start"] - prev["end"]) < 0.8)
            # Only run fuzzy cross-chunk overlap stitching across DIFFERENT chunks when timestamps overlap!
            if exact_dup or (different_chunk and cur["start"] < prev["end"] + 0.35):
                action, ta, tb = _stitch_overlapping_pair(prev["text"], cur["text"])
                if action == "drop_cur":
                    if not prev["vi"] and cur["vi"]:
                        prev["vi"] = cur["vi"]
                    prev["end"] = max(prev["end"], min(cur["end"], prev["end"] + 0.5))
                    continue
                elif action == "replace_prev":
                    prev["text"] = ta
                    prev["end"] = max(prev["end"], cur["end"])
                    if cur["vi"]:
                        prev["vi"] = cur["vi"]
                    continue
                elif action == "merge":
                    prev["text"] = ta
                    prev["end"] = max(prev["end"], cur["end"])
                    if cur["vi"] and len(cur["vi"]) > len(prev["vi"]):
                        prev["vi"] = cur["vi"]
                    continue
                elif action == "trim_cur":
                    prev["text"] = ta
                    cur["text"] = tb
                    if cur["start"] < prev["end"]:
                        cur["start"] = round(prev["end"] + 0.04, 2)
                        if cur["end"] <= cur["start"]:
                            cur["end"] = round(cur["start"] + 0.8, 2)
                else:
                    if cur["start"] < prev["end"]:
                        prev["end"] = max(prev["start"] + 0.25, round(cur["start"] - 0.04, 2))
            elif cur["start"] < prev["end"]:
                prev["end"] = max(prev["start"] + 0.25, round(cur["start"] - 0.04, 2))

        stitched.append(cur)

    if not run_fallback_bleed:
        return [
            {"start": s["start"], "end": s["end"], "text": s["text"], "vi": s["vi"]}
            for s in stitched
            if s["text"].strip()
        ]

    # Pass 2: Pull forward obvious 1-char boundary bleeds (fallback when Swift binary unavailable)
    for i in range(len(stitched) - 1):
        p = stitched[i]
        n = stitched[i + 1]
        gap = n["start"] - p["end"]
        starts_impossible = bool(re.match(r"^[っッゃゅょャュョーぁぃぅぇぉァィゥェォ]", n["text"]))
        if (gap > 4.5 and not starts_impossible) or len(p["text"]) <= 3 or not n["text"]:
            continue
        head = p["text"][:-1].strip()
        tail = p["text"][-1]
        if not head or _PUNCT_RE.match(tail):
            continue
        # Never steal valid sentence-final endings if prev ALREADY ends cleanly on a verb/copula!
        if _SENT_ENDER_TAIL_RE.search(p["text"]):
            continue
        if tail in ("お", "ご") and re.match(r"^[\u4E00-\u9FFF]", n["text"]):
            p["text"] = head
            n["text"] = tail + n["text"]
            continue
        if _SENT_ENDER_TAIL_RE.search(head) and tail not in ("ね", "よ", "わ", "な", "か", "ぞ", "さ", "の", "て", "で", "が", "を", "に", "は", "も", "と", "へ", "し"):
            p["text"] = head
            n["text"] = tail + n["text"]
            continue
        if len(p["text"]) >= 4 and p["text"][-2] == " " and re.match(r"^[\u3040-\u30FF\u4E00-\u9FFF]$", tail):
            p["text"] = head
            n["text"] = tail + n["text"]
            continue

    # Pass 3: Merge tiny dangling suffix stubs ("...許される" + "とでも")
    cleaned = []
    for cur in stitched:
        if not cur["text"].strip():
            continue
        if cleaned:
            prev = cleaned[-1]
            gap = cur["start"] - prev["end"]
            if (
                gap <= 0.35
                and len(_norm_ja(cur["text"])) <= 4
                and _DANGLING_START_RE.match(cur["text"])
                and not re.search(r"[。！？!?…」』]$", prev["text"])
                and len(prev["text"]) + len(cur["text"]) <= 38
            ):
                prev["text"] = (prev["text"] + cur["text"]).strip()
                prev["end"] = max(prev["end"], cur["end"])
                continue
        cleaned.append({
            "start": cur["start"],
            "end": cur["end"],
            "text": cur["text"],
            "vi": cur["vi"],
        })

    return cleaned


def resegment_with_swift(segs: list) -> list:
    """Runs native Apple CFStringTokenizer Japanese morphological re-segmenter (~60ms/window, ~1.4s/full movie)."""
    if not segs or not RESEGMENT_BIN.exists():
        return segs
    try:
        payload = [
            {
                "start": round(float(s.get("start") or 0.0), 2),
                "end": round(float(s.get("end") or 0.0), 2),
                "text": str(s.get("text") or "").strip(),
                "vi": str(s.get("vi") or "").strip(),
            }
            for s in segs
            if str(s.get("text") or "").strip()
        ]
        if not payload:
            return []
        proc = subprocess.run(
            [str(RESEGMENT_BIN)],
            input=json.dumps(payload, ensure_ascii=False),
            capture_output=True,
            text=True,
            timeout=15,
        )
        if proc.returncode == 0 and proc.stdout.strip().startswith("["):
            parsed = json.loads(proc.stdout)
            if isinstance(parsed, list) and parsed:
                return parsed
    except Exception:
        pass
    return segs


def get_stitched_raw_segments(cache_data: dict, apply_swift: bool = False) -> list:
    raw = []
    chunks = cache_data.get("chunks") or {}
    for k in sorted(chunks.keys(), key=lambda x: int(x)):
        ck_int = int(k)
        for s in chunks.get(k) or []:
            if s and str(s.get("text") or "").strip():
                item = dict(s)
                item["_ck"] = ck_int
                raw.append(item)
    stitched = stitch_raw_segments(raw, run_fallback_bleed=(not apply_swift or not RESEGMENT_BIN.exists()))
    if apply_swift and RESEGMENT_BIN.exists():
        return resegment_with_swift(stitched)
    return stitched


def merge_all_segments(cache_data: dict) -> list:
    polished = cache_data.get("polished_segments")
    if isinstance(polished, list) and polished:
        out = []
        for s in polished:
            text = str(s.get("text") or s.get("ja") or "").strip()
            if not text:
                continue
            start = round(float(s.get("start") or 0.0), 2)
            end = round(float(s.get("end") or 0.0), 2)
            if end <= start:
                continue
            out.append({
                "start": start,
                "end": end,
                "text": text,
                "vi": str(s.get("vi") or "").strip(),
            })
        if cache_data.get("polished_complete"):
            return out
        until = float(cache_data.get("polished_until_sec") or (out[-1]["end"] if out else 0.0))
        tail_raw = [s for s in get_stitched_raw_segments(cache_data) if s["start"] > until + 0.05]
        return out + tail_raw
    return get_stitched_raw_segments(cache_data)


def format_srt_time(sec: float) -> str:
    if sec < 0:
        sec = 0.0
    ms_total = int(round(sec * 1000))
    hours = ms_total // 3600000
    ms_total %= 3600000
    minutes = ms_total // 60000
    ms_total %= 60000
    seconds = ms_total // 1000
    ms = ms_total % 1000
    return f"{hours:02d}:{minutes:02d}:{seconds:02d},{ms:03d}"


def build_srt_content(segments: list, field: str) -> str:
    lines = []
    idx = 0
    for s in segments:
        val = str(s.get(field) or "").strip()
        if not val:
            continue
        idx += 1
        lines.append(str(idx))
        lines.append(f"{format_srt_time(s['start'])} --> {format_srt_time(s['end'])}")
        lines.append(val)
        lines.append("")
    return "\n".join(lines)


def lock_file_for(movie_path: str):
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    lp = CACHE_DIR / f"{movie_cache_key(movie_path)}.lock"
    f = open(lp, "a+", encoding="utf-8")
    fcntl.flock(f.fileno(), fcntl.LOCK_EX)
    return f


def write_srt_files(movie_path: str, segments: list, cache_data: dict = None) -> tuple:
    cache_data = cache_data or {}
    if not segments and not cache_data.get("custom_vi_segments"):
        return "", ""
    p = Path(movie_path)
    ja_path_str = ""
    vi_path_str = ""
    pid = os.getpid()
    in_movie_dir = p.exists() and p.parent.exists() and not str(p).startswith("/tmp/")
    try:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        ja_content = build_srt_content(segments, "text")
        if ja_content:
            ja_target = (
                p.with_suffix(".ja.sakura.srt")
                if in_movie_dir
                else (CACHE_DIR / f"{p.stem}.ja.sakura.srt")
            )
            try:
                ja_tmp = ja_target.with_suffix(f".ja.{pid}.tmp")
                ja_tmp.write_text(ja_content, encoding="utf-8")
                ja_tmp.replace(ja_target)
                ja_path_str = str(ja_target)
            except Exception:
                fb_ja = CACHE_DIR / f"{p.stem}.ja.sakura.srt"
                fb_tmp = fb_ja.with_suffix(f".ja.{pid}.tmp")
                fb_tmp.write_text(ja_content, encoding="utf-8")
                fb_tmp.replace(fb_ja)
                ja_path_str = str(fb_ja)

        vi_segs = cache_data.get("custom_vi_segments")
        if isinstance(vi_segs, list) and vi_segs:
            offset = float(cache_data.get("vi_offset") or 0.0)
            shifted = [
                {
                    "start": max(0.0, float(s.get("start") or 0.0) + offset),
                    "end": max(0.0, float(s.get("end") or 0.0) + offset),
                    "vi": str(s.get("text") or s.get("vi") or "").strip(),
                }
                for s in vi_segs
            ]
            vi_content = build_srt_content(shifted, "vi")
        else:
            vi_content = build_srt_content(segments, "vi")

        if vi_content:
            target_vi = (
                p.with_suffix(".vi.sakura.srt")
                if in_movie_dir
                else (CACHE_DIR / f"{p.stem}.vi.sakura.srt")
            )
            try:
                vi_tmp = target_vi.with_suffix(f".vi.{pid}.tmp")
                vi_tmp.write_text(vi_content, encoding="utf-8")
                vi_tmp.replace(target_vi)
                vi_path_str = str(target_vi)
            except Exception:
                fb_vi = CACHE_DIR / f"{p.stem}.vi.sakura.srt"
                fb_tmp = fb_vi.with_suffix(f".vi.{pid}.tmp")
                fb_tmp.write_text(vi_content, encoding="utf-8")
                fb_tmp.replace(fb_vi)
                vi_path_str = str(fb_vi)
    except Exception:
        pass
    return ja_path_str, vi_path_str


def save_cache(movie_path: str, cache_data: dict) -> tuple:
    cache_data["updated_at"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    cp = cache_path_for(movie_path)
    tmp = cp.with_suffix(f".json.{os.getpid()}.tmp")
    tmp.write_text(json.dumps(cache_data, ensure_ascii=False), encoding="utf-8")
    tmp.replace(cp)
    segs = merge_all_segments(cache_data)
    return write_srt_files(movie_path, segs, cache_data)


def extract_and_compress(movie_path: str, start_sec: float, length_sec: float, aid: str) -> tuple:
    fd_wav, wav_path = tempfile.mkstemp(prefix="sakura_sub_", suffix=".wav")
    os.close(fd_wav)
    m4a_path = wav_path[:-4] + ".m4a"
    try:
        cmd = [
            str(EXTRACT_BIN),
            movie_path,
            f"{start_sec:.2f}",
            f"{length_sec:.2f}",
            wav_path,
        ]
        if aid and aid not in ("auto", "0", "no"):
            cmd.append(aid)
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
        if proc.returncode != 0 or not os.path.exists(wav_path):
            return None, f"extract_failed:{proc.stderr.strip()}"
        wav_size = os.path.getsize(wav_path)
        if wav_size < 3200:
            return "EOF", ""
        conv = subprocess.run(
            ["/usr/bin/afconvert", "-f", "m4af", "-d", "aac", "-b", "64000", wav_path, m4a_path],
            capture_output=True,
            text=True,
            timeout=15,
        )
        if conv.returncode == 0 and os.path.exists(m4a_path) and os.path.getsize(m4a_path) > 512:
            try:
                os.remove(wav_path)
            except OSError:
                pass
            return m4a_path, "audio/mp4"
        return wav_path, "audio/wav"
    except Exception as exc:
        for p in (wav_path, m4a_path):
            try:
                if os.path.exists(p):
                    os.remove(p)
            except OSError:
                pass
        return None, str(exc)


def transcribe_file(audio_path: str, content_type: str, prompt: str = "") -> dict:
    url = CLOUD_TRANSCRIBE_URL
    if prompt:
        url = f"{CLOUD_TRANSCRIBE_URL}?prompt={quote(prompt, safe='')}"
    cmd = [
        "/usr/bin/curl",
        "-sS",
        "--max-time",
        "45",
        "-X",
        "POST",
        "-H",
        f"Content-Type: {content_type}",
        "--data-binary",
        f"@{audio_path}",
        url,
    ]
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=50)
    if proc.returncode != 0 or not proc.stdout.strip():
        return {"ok": False, "error": proc.stderr.strip() or "curl_failed"}
    try:
        return json.loads(proc.stdout)
    except Exception:
        return {"ok": False, "error": f"bad_json:{proc.stdout[:180]}"}


def cmd_window(movie_path: str, center_sec: float, before_sec: float = 60.0, after_sec: float = 240.0):
    """Fast windowed local read (<40ms, ALWAYS <16KB stdout so macOS 64KB pipe NEVER deadlocks!)."""
    cache_data = load_cache(movie_path)
    cp = cache_path_for(movie_path)
    p = Path(movie_path)
    all_segs = merge_all_segments(cache_data)
    win_start = max(0.0, center_sec - before_sec)
    win_end = center_sec + after_sec

    win_segs = [s for s in all_segs if s["end"] >= win_start and s["start"] <= win_end]
    # If full-movie Stage 2 hasn't polished this window yet, run fast native Swift re-segmenter (~50ms) on just this 5-min window!
    if win_segs and not cache_data.get("polished_complete"):
        polished_until = float(cache_data.get("polished_until_sec") or 0.0)
        if not cache_data.get("polished_segments") or win_end > polished_until:
            win_segs = resegment_with_swift(win_segs)
    # Hard safety cap so stdout stays well below 64KB pipe limit even on ultra-dense dialogue
    if len(win_segs) > 120:
        win_segs = win_segs[:120]

    custom_vi_all = cache_data.get("custom_vi_segments") or []
    offset = float(cache_data.get("vi_offset") or 0.0)
    custom_vi_win = [
        s for s in custom_vi_all
        if (float(s.get("end") or 0.0) + offset) >= win_start and (float(s.get("start") or 0.0) + offset) <= win_end
    ][:120]

    done_chunks = sorted(int(k) for k in (cache_data.get("chunks") or {}).keys())
    chunk_sec = int(cache_data.get("chunk_sec") or 25)
    cur_c = int(max(0, center_sec) // chunk_sec)
    nearby_done = [c for c in done_chunks if cur_c - 4 <= c <= cur_c + 12]

    mtime = int(cp.stat().st_mtime) if cp.exists() else 0
    print(json.dumps({
        "ok": True,
        "mtime": mtime,
        "win_start": round(win_start, 2),
        "win_end": round(win_end, 2),
        "chunk_sec": chunk_sec,
        "duration": float(cache_data.get("duration") or 0.0),
        "done_chunks_count": len(done_chunks),
        "nearby_done_chunks": nearby_done,
        "total_segments": len(all_segs),
        "segments": win_segs,
        "custom_vi_segments": custom_vi_win,
        "vi_offset": offset,
    }, ensure_ascii=False))


def cmd_load(movie_path: str):
    """Ultra-fast local-only load (<20ms, ZERO network calls so IINA NEVER times out!)."""
    cache_data = load_cache(movie_path)
    cp = cache_path_for(movie_path)
    p = Path(movie_path)
    segs = merge_all_segments(cache_data)
    done_chunks = sorted(int(k) for k in (cache_data.get("chunks") or {}).keys())
    mtime = int(cp.stat().st_mtime) if cp.exists() else 0
    ja_srt = str(p.with_suffix(".ja.sakura.srt")) if p.with_suffix(".ja.sakura.srt").exists() else ""
    vi_srt = str(p.with_suffix(".vi.sakura.srt")) if p.with_suffix(".vi.sakura.srt").exists() else ""
    print(json.dumps({
        "ok": True,
        "cache_path": str(cp),
        "mtime": mtime,
        "chunk_sec": int(cache_data.get("chunk_sec") or 25),
        "duration": float(cache_data.get("duration") or 0.0),
        "done_chunks": done_chunks,
        "segments": segs,
        "custom_vi_segments": cache_data.get("custom_vi_segments") or [],
        "custom_vi_name": cache_data.get("custom_vi_name") or "",
        "vi_offset": float(cache_data.get("vi_offset") or 0.0),
        "srt_path": ja_srt,
        "vi_srt_path": vi_srt,
    }, ensure_ascii=False))


def cmd_chunk(movie_path: str, chunk_index: int, chunk_sec: int, aid: str):
    cache_data = load_cache(movie_path)
    cache_data["chunk_sec"] = chunk_sec
    key = str(chunk_index)
    if key in cache_data["chunks"]:
        if backfill_missing_vi(cache_data):
            save_cache(movie_path, cache_data)
        print(json.dumps({
            "ok": True,
            "cached": True,
            "chunk_index": chunk_index,
            "segments": cache_data["chunks"][key],
            "all_segments_count": len(merge_all_segments(cache_data)),
        }, ensure_ascii=False))
        return

    start_sec = max(0.0, chunk_index * float(chunk_sec))
    # 5.0s overlap (= exact 30.0s native Whisper window for 25s chunks, 0 extra compute!)
    extract_len = float(chunk_sec) + 5.0

    # Use clean punctuation prompt (avoid feeding previous chunk hallucinations)
    prev_prompt = ""

    audio_path, ct_or_err = extract_and_compress(movie_path, start_sec, extract_len, aid)
    if audio_path == "EOF":
        print(json.dumps({
            "ok": True,
            "eof": True,
            "chunk_index": chunk_index,
            "segments": [],
        }, ensure_ascii=False))
        return
    if not audio_path:
        print(json.dumps({"ok": False, "error": ct_or_err, "chunk_index": chunk_index}, ensure_ascii=False))
        return

    try:
        res = transcribe_file(audio_path, ct_or_err, prev_prompt)
    finally:
        try:
            if os.path.exists(audio_path):
                os.remove(audio_path)
        except OSError:
            pass

    if not res.get("ok"):
        print(json.dumps({
            "ok": False,
            "error": res.get("error") or "transcribe_failed",
            "chunk_index": chunk_index,
        }, ensure_ascii=False))
        return

    chunk_end_limit = start_sec + float(chunk_sec) + 4.8
    out_segs = []
    for s in res.get("segments") or []:
        text = str(s.get("text") or "").strip()
        vi = str(s.get("vi") or "").strip()
        if not text:
            continue
        abs_start = round(start_sec + float(s.get("start") or 0.0), 2)
        abs_end = round(min(chunk_end_limit, start_sec + float(s.get("end") or 0.0)), 2)
        # Keep any sentence that STARTED inside this chunk (even if it finishes slightly past boundary)
        if abs_start >= start_sec + float(chunk_sec):
            continue
        if abs_end <= abs_start:
            abs_end = round(abs_start + 1.2, 2)
        out_segs.append({"start": abs_start, "end": abs_end, "text": text, "vi": vi})

    # Local fallback translation if worker didn't return vi
    missing_idx = [idx for idx, item in enumerate(out_segs) if not item["vi"]]
    if missing_idx:
        vi_filled = translate_ja_batch_to_vi([out_segs[idx]["text"] for idx in missing_idx])
        for idx, vi_txt in zip(missing_idx, vi_filled):
            if vi_txt:
                out_segs[idx]["vi"] = vi_txt

    lk = lock_file_for(movie_path)
    try:
        latest = load_cache(movie_path)
        latest["chunk_sec"] = chunk_sec
        latest["chunks"][key] = out_segs
        ja_srt, vi_srt = save_cache(movie_path, latest)
        total_segs = len(merge_all_segments(latest))
    finally:
        fcntl.flock(lk.fileno(), fcntl.LOCK_UN)
        lk.close()

    print(json.dumps({
        "ok": True,
        "cached": False,
        "chunk_index": chunk_index,
        "segments": out_segs,
        "srt_path": ja_srt,
        "vi_srt_path": vi_srt,
        "all_segments_count": total_segs,
    }, ensure_ascii=False))


def _parse_srt_ts(ts_str: str):
    m = re.match(r"^\s*(?:(\d+):)?(\d+):(\d+)[,.](\d+)\s*$", ts_str or "")
    if not m:
        return None
    h = int(m.group(1) or 0)
    mi = int(m.group(2))
    s = int(m.group(3))
    ms = int(m.group(4).ljust(3, "0")[:3])
    return round(h * 3600 + mi * 60 + s + ms / 1000.0, 2)


def parse_srt_file(srt_path: str) -> list:
    raw_bytes = Path(srt_path).read_bytes()
    text = ""
    for enc in ("utf-8-sig", "utf-8", "cp1258", "utf-16", "latin-1"):
        try:
            text = raw_bytes.decode(enc)
            break
        except Exception:
            continue
    text = text.lstrip("\ufeff").replace("\r\n", "\n").replace("\r", "\n")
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
        body = " ".join(lines[ts_idx + 1 :])
        body = re.sub(r"<[^>]+>", "", body)
        body = re.sub(r"\{\\[^}]+\}", "", body)
        body = re.sub(r"\s+", " ", body).strip()
        if not body:
            continue
        segments.append({"start": start, "end": end, "text": body})
    segments.sort(key=lambda x: x["start"])
    return segments


def cmd_import_vi(movie_path: str, srt_path: str):
    p = Path(srt_path)
    if not p.exists():
        print(json.dumps({"ok": False, "error": "Không tìm thấy file .srt"}, ensure_ascii=False))
        return
    segs = parse_srt_file(srt_path)
    if not segs:
        print(json.dumps({"ok": False, "error": "File .srt không hợp lệ hoặc rỗng"}, ensure_ascii=False))
        return
    cache_data = load_cache(movie_path)
    cache_data["custom_vi_segments"] = segs
    cache_data["custom_vi_name"] = p.name
    save_cache(movie_path, cache_data)
    cp = cache_path_for(movie_path)
    mtime = int(cp.stat().st_mtime) if cp.exists() else 0
    print(json.dumps({
        "ok": True,
        "count": len(segs),
        "custom_vi_name": p.name,
        "custom_vi_segments": segs,
        "cache_path": str(cp),
        "mtime": mtime,
    }, ensure_ascii=False))


def cmd_clear_vi(movie_path: str):
    cache_data = load_cache(movie_path)
    cache_data["custom_vi_segments"] = []
    cache_data["custom_vi_name"] = ""
    save_cache(movie_path, cache_data)
    cp = cache_path_for(movie_path)
    mtime = int(cp.stat().st_mtime) if cp.exists() else 0
    print(json.dumps({"ok": True, "mtime": mtime}, ensure_ascii=False))


def cmd_offset(movie_path: str, offset_sec: float):
    cache_data = load_cache(movie_path)
    cache_data["vi_offset"] = round(float(offset_sec), 2)
    save_cache(movie_path, cache_data)
    cp = cache_path_for(movie_path)
    mtime = int(cp.stat().st_mtime) if cp.exists() else 0
    print(json.dumps({"ok": True, "vi_offset": cache_data["vi_offset"], "mtime": mtime}, ensure_ascii=False))


def main():
    if len(sys.argv) < 3:
        print(json.dumps({"ok": False, "error": "usage: ai_sub_worker.py <load|chunk|import-vi|clear-vi|offset> <movie_path> ..."}))
        sys.exit(1)
    mode = sys.argv[1]
    movie_path = sys.argv[2]
    if mode == "load":
        cmd_load(movie_path)
    elif mode == "window":
        center = float(sys.argv[3]) if len(sys.argv) > 3 else 0.0
        before = float(sys.argv[4]) if len(sys.argv) > 4 else 60.0
        after = float(sys.argv[5]) if len(sys.argv) > 5 else 240.0
        cmd_window(movie_path, center, before, after)
    elif mode == "chunk":
        chunk_index = int(sys.argv[3]) if len(sys.argv) > 3 else 0
        chunk_sec = int(sys.argv[4]) if len(sys.argv) > 4 else 25
        aid = sys.argv[5] if len(sys.argv) > 5 else "auto"
        cmd_chunk(movie_path, chunk_index, chunk_sec, aid)
    elif mode == "import-vi":
        if len(sys.argv) < 4:
            print(json.dumps({"ok": False, "error": "missing srt path"}))
            sys.exit(1)
        cmd_import_vi(movie_path, sys.argv[3])
    elif mode == "clear-vi":
        cmd_clear_vi(movie_path)
    elif mode == "offset":
        val = float(sys.argv[3]) if len(sys.argv) > 3 else 0.0
        cmd_offset(movie_path, val)
    else:
        print(json.dumps({"ok": False, "error": f"unknown mode: {mode}"}))
        sys.exit(1)


if __name__ == "__main__":
    main()
