#!/usr/bin/env python3
"""
Sakura Kotoba — Resilient Full-Movie Subtitle & Context-Aware LLM Translation Engine.
Runs cleanly as a resumable detached background job (survives IINA pauses/reloads),
never aborts prematurely on a single chunk EOF/error, uses file locking to prevent
concurrent corruption, and produces studio-quality Japanese + Vietnamese SRT files.
"""

import concurrent.futures
import fcntl
import json
import math
import os
import re
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import ai_sub_worker as worker

CHUNK_SEC = 25
LLM_BATCH_SIZE = 20
POLISH_VERSION = 4
MAX_RETRIES_CHUNK = 4
MAX_RETRIES_TRANSLATE = 3
STOP_FLAG = threading.Event()


def job_path_for(movie_path: str) -> Path:
    worker.CACHE_DIR.mkdir(parents=True, exist_ok=True)
    return worker.CACHE_DIR / f"{worker.movie_cache_key(movie_path)}.job.json"


def log_path_for(movie_path: str) -> Path:
    worker.CACHE_DIR.mkdir(parents=True, exist_ok=True)
    return worker.CACHE_DIR / f"{worker.movie_cache_key(movie_path)}.job.log"


def is_pid_alive(pid: int) -> bool:
    if not pid or pid <= 0:
        return False
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def read_job_state(movie_path: str) -> dict:
    jp = job_path_for(movie_path)
    if jp.exists():
        try:
            d = json.loads(jp.read_text(encoding="utf-8"))
            if isinstance(d, dict):
                return d
        except Exception:
            pass
    return {}


def write_job_state(movie_path: str, state: dict):
    jp = job_path_for(movie_path)
    state["updated_at"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    tmp = jp.with_suffix(f".{os.getpid()}.tmp")
    tmp.write_text(json.dumps(state, ensure_ascii=False), encoding="utf-8")
    tmp.replace(jp)


def clean_movie_title(movie_path: str) -> str:
    stem = Path(movie_path).stem
    stem = re.sub(r"\[[^\]]*\]", " ", stem)
    stem = re.sub(r"\b(1080p|2160p|720p|4K|UHD|BluRay|BDRip|WEB-DL|x264|x265|AV1|HDR10|AAC[\d.]*|EAC3|Atmos|10bit|DTS|YTS|JAPANESE)\b", " ", stem, flags=re.I)
    stem = re.sub(r"[._]+", " ", stem)
    stem = re.sub(r"\s+", " ", stem).strip(" -")
    return stem or Path(movie_path).name


def probe_duration(movie_path: str) -> float:
    try:
        proc = subprocess.run(
            [str(worker.EXTRACT_BIN), "--duration", movie_path],
            capture_output=True,
            text=True,
            timeout=20,
        )
        if proc.returncode == 0 and proc.stdout.strip():
            val = float(proc.stdout.strip().splitlines()[-1])
            if val > 0:
                return val
    except Exception:
        pass
    return 0.0


def transcribe_chunk_with_retry(movie_path: str, chunk_idx: int, duration: float, aid: str) -> tuple:
    """Returns (ok, segments_list, error_msg)."""
    start_sec = chunk_idx * float(CHUNK_SEC)
    extract_len = float(CHUNK_SEC) + 5.0
    chunk_end_limit = start_sec + float(CHUNK_SEC) + 4.8
    last_err = ""

    for attempt in range(MAX_RETRIES_CHUNK):
        if STOP_FLAG.is_set():
            return False, [], "stopped"
        audio_path, ct_or_err = worker.extract_and_compress(movie_path, start_sec, extract_len, aid)
        if audio_path == "EOF":
            # Only treat as genuine end-of-file if close to probed movie duration; otherwise retry!
            if duration <= 0 or start_sec >= max(0.0, duration - 3.0):
                return True, [], ""
            last_err = f"unexpected_eof_at_{int(start_sec)}s"
        elif not audio_path:
            last_err = str(ct_or_err)
        else:
            try:
                res = worker.transcribe_file(audio_path, ct_or_err, "")
            finally:
                try:
                    if os.path.exists(audio_path):
                        os.remove(audio_path)
                except OSError:
                    pass
            if res.get("ok"):
                out_segs = []
                for s in res.get("segments") or []:
                    text = str(s.get("text") or "").strip()
                    vi = str(s.get("vi") or "").strip()
                    if not text:
                        continue
                    abs_start = round(start_sec + float(s.get("start") or 0.0), 2)
                    abs_end = round(min(chunk_end_limit, start_sec + float(s.get("end") or 0.0)), 2)
                    if abs_start >= start_sec + float(CHUNK_SEC):
                        continue
                    if abs_end <= abs_start:
                        abs_end = round(abs_start + 1.1, 2)
                    out_segs.append({"start": abs_start, "end": abs_end, "text": text, "vi": vi})
                return True, out_segs, ""
            last_err = str(res.get("error") or "transcribe_failed")

        wait_s = [2.5, 6.0, 12.0, 20.0][min(attempt, 3)]
        for _ in range(int(wait_s * 2)):
            if STOP_FLAG.is_set():
                return False, [], "stopped"
            time.sleep(0.5)

    return False, [], last_err


def slice_into_smart_batches(stitched_segs: list, min_size: int = 14, target_size: int = 20, max_size: int = 24) -> list:
    """
    Splits stitched segments into batches of 14-24 cues, always choosing the cleanest
    silence/sentence boundary so a split word or boundary-bleed pair is NEVER separated
    across two Stage-2 LLM batches.
    """
    n = len(stitched_segs)
    if n == 0:
        return []
    batches = []
    i = 0
    while i < n:
        rem = n - i
        if rem <= max_size:
            batches.append(stitched_segs[i:n])
            break
        lo = min(n - 1, i + min_size)
        hi = min(n - 1, i + max_size)
        best_cut = min(n, i + target_size)
        best_score = -1e9
        for cut in range(lo, hi + 1):
            cur = stitched_segs[cut - 1]
            nxt = stitched_segs[cut]
            gap = float(nxt["start"]) - float(cur["end"])
            ct = cur["text"].strip()
            nt = nxt["text"].strip()
            score = min(max(gap, 0.0), 4.0) * 3.0
            score -= abs((cut - i) - target_size) * 0.25
            if re.search(r"[。！？!?…」』]$", ct) or worker._SENT_ENDER_TAIL_RE.search(ct):
                score += 2.2
            if len(ct) <= 2 or re.search(r"[おごのをがはにでとへもや、,]$", ct):
                score -= 7.0
            if re.match(r"^[っッゃゅょャュョー]", nt) or worker._DANGLING_START_RE.match(nt):
                score -= 10.0
            if score > best_score:
                best_score = score
                best_cut = cut
        batches.append(stitched_segs[i:best_cut])
        i = best_cut
    return batches


def call_llm_resegment_batch(movie_title: str, prev_context: list, batch_items: list) -> tuple:
    """Calls Cloudflare Worker v4.0 /api/translate-sub in resegment mode with retries + fallback."""
    payload = {
        "mode": "resegment",
        "movie_title": movie_title,
        "prev_context": prev_context[-6:],
        "lines": [
            {
                "id": idx,
                "start": round(float(it["start"]), 2),
                "end": round(float(it["end"]), 2),
                "ja": it["text"],
            }
            for idx, it in enumerate(batch_items)
        ],
        "fix_ja": True,
    }
    payload_str = json.dumps(payload, ensure_ascii=False)
    last_err = ""
    for attempt in range(MAX_RETRIES_TRANSLATE):
        if STOP_FLAG.is_set():
            return False, [], "stopped"
        try:
            proc = subprocess.run(
                [
                    "/usr/bin/curl",
                    "-sS",
                    "--max-time",
                    "75",
                    "-X",
                    "POST",
                    "-H",
                    "Content-Type: application/json",
                    "-d",
                    payload_str,
                    worker.CLOUD_TRANSLATE_SUB_URL,
                ],
                capture_output=True,
                text=True,
                timeout=82,
            )
            if proc.returncode == 0 and proc.stdout.strip().startswith("{"):
                data = json.loads(proc.stdout)
                if data.get("ok") and isinstance(data.get("cues"), list) and data["cues"]:
                    clean_cues = []
                    for c in data["cues"]:
                        ja = str(c.get("ja") or c.get("text") or "").strip()
                        vi = str(c.get("vi") or "").strip()
                        st = round(float(c.get("start") or 0.0), 2)
                        en = round(float(c.get("end") or 0.0), 2)
                        if ja and en > st:
                            clean_cues.append({"start": st, "end": en, "text": ja, "vi": vi})
                    if clean_cues:
                        return True, clean_cues, str(data.get("model") or "llm")
                last_err = str(data.get("error") or "bad_resp")
            else:
                last_err = proc.stderr.strip() or proc.stdout[:120]
        except Exception as exc:
            last_err = str(exc)
        time.sleep(2.5 * (attempt + 1))

    # Guaranteed fallback via local Google Translate batch so ZERO lines stay empty
    vi_list = worker.translate_ja_batch_to_vi([it["text"] for it in batch_items])
    fallback_cues = [
        {
            "start": round(float(batch_items[i]["start"]), 2),
            "end": round(float(batch_items[i]["end"]), 2),
            "text": batch_items[i]["text"],
            "vi": vi_list[i] if i < len(vi_list) else "",
        }
        for i in range(len(batch_items))
    ]
    return True, fallback_cues, f"google-fallback({last_err[:40]})"


def run_daemon(movie_path: str, focus_sec: float, aid: str):
    def _handle_sig(signum, frame):
        STOP_FLAG.set()

    signal.signal(signal.SIGTERM, _handle_sig)
    signal.signal(signal.SIGINT, _handle_sig)

    movie_title = clean_movie_title(movie_path)
    state = {
        "pid": os.getpid(),
        "movie_path": movie_path,
        "movie_name": Path(movie_path).name,
        "status": "running",
        "stage": "probe",
        "done_chunks": 0,
        "total_chunks": 0,
        "translated_batches": 0,
        "total_batches": 0,
        "percent": 0,
        "segments_count": 0,
        "failed_chunks": [],
        "last_error": "",
        "srt_path": "",
        "vi_srt_path": "",
        "finished": False,
        "started_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }
    write_job_state(movie_path, state)

    duration = probe_duration(movie_path)
    if duration <= 0:
        state["status"] = "error"
        state["last_error"] = "Không đo được thời lượng phim"
        write_job_state(movie_path, state)
        return

    total_chunks = max(1, int(math.ceil(duration / float(CHUNK_SEC))))
    lk = worker.lock_file_for(movie_path)
    try:
        cache_data = worker.load_cache(movie_path)
        cache_data["chunk_sec"] = CHUNK_SEC
        cache_data["duration"] = duration
        done_set = {int(k) for k in (cache_data.get("chunks") or {}).keys() if 0 <= int(k) < total_chunks}
        seg_count = len(worker.merge_all_segments(cache_data))
    finally:
        fcntl.flock(lk.fileno(), fcntl.LOCK_UN)
        lk.close()

    state["stage"] = "transcribe"
    state["total_chunks"] = total_chunks
    state["done_chunks"] = len(done_set)
    state["segments_count"] = seg_count
    state["percent"] = min(80, int((len(done_set) / total_chunks) * 80))
    write_job_state(movie_path, state)

    # Order missing chunks starting from current playback timestamp forward, then wrapping to 0
    start_chunk = max(0, min(total_chunks - 1, int(focus_sec // CHUNK_SEC)))
    ordered = [(start_chunk + i) % total_chunks for i in range(total_chunks)]
    missing = [idx for idx in ordered if idx not in done_set]

    state_lock = threading.Lock()
    failed_list = []

    def process_one(cidx: int):
        if STOP_FLAG.is_set():
            return
        ok, segs, err = transcribe_chunk_with_retry(movie_path, cidx, duration, aid)
        if STOP_FLAG.is_set():
            return
        if ok:
            # Fill quick preview vi if empty so user watching live sees Vietnamese immediately
            missing_vi_idx = [i for i, item in enumerate(segs) if not item.get("vi")]
            if missing_vi_idx:
                vi_quick = worker.translate_ja_batch_to_vi([segs[i]["text"] for i in missing_vi_idx])
                for i, vt in zip(missing_vi_idx, vi_quick):
                    if vt:
                        segs[i]["vi"] = vt
            flk = worker.lock_file_for(movie_path)
            try:
                latest = worker.load_cache(movie_path)
                latest["chunk_sec"] = CHUNK_SEC
                latest["duration"] = duration
                latest["chunks"][str(cidx)] = segs
                ja_srt, vi_srt = worker.save_cache(movie_path, latest)
                all_count = len(worker.merge_all_segments(latest))
                cur_done = len({int(k) for k in latest["chunks"].keys() if 0 <= int(k) < total_chunks})
            finally:
                fcntl.flock(flk.fileno(), fcntl.LOCK_UN)
                flk.close()
            with state_lock:
                state["done_chunks"] = cur_done
                state["segments_count"] = all_count
                state["srt_path"] = ja_srt
                state["vi_srt_path"] = vi_srt
                state["percent"] = min(80, int((cur_done / total_chunks) * 80))
                write_job_state(movie_path, state)
        else:
            with state_lock:
                failed_list.append(cidx)
                state["failed_chunks"] = sorted(set(failed_list))
                state["last_error"] = f"chunk {cidx}: {err}"
                write_job_state(movie_path, state)

    # Pass 1 + cleanup Pass 2 on any transient failures
    if missing and not STOP_FLAG.is_set():
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            futs = [pool.submit(process_one, idx) for idx in missing]
            for f in concurrent.futures.as_completed(futs):
                if STOP_FLAG.is_set():
                    break
                try:
                    f.result()
                except Exception as exc:
                    with state_lock:
                        state["last_error"] = str(exc)
                        write_job_state(movie_path, state)

    if failed_list and not STOP_FLAG.is_set():
        retry_targets = list(dict.fromkeys(failed_list))
        failed_list.clear()
        state["failed_chunks"] = []
        write_job_state(movie_path, state)
        for idx in retry_targets:
            if STOP_FLAG.is_set():
                break
            process_one(idx)

    if STOP_FLAG.is_set():
        state["status"] = "paused"
        write_job_state(movie_path, state)
        return

    # Stage 2: Full-Movie Joint Sentence-Boundary Repair (Native Swift + Worker v4.0 LLM) & Translation!
    flk = worker.lock_file_for(movie_path)
    try:
        cache_data = worker.load_cache(movie_path)
        # Always run Cross-Chunk Overlap Stitcher + Native Swift Apple Morphological Re-Segmenter first!
        stitched_raw = worker.get_stitched_raw_segments(cache_data, apply_swift=True)
        existing_ver = int(cache_data.get("polished_version") or 0)
        if existing_ver != POLISH_VERSION:
            cache_data["polished_version"] = POLISH_VERSION
            cache_data["polished_segments"] = []
            cache_data["polished_batch_done"] = 0
            cache_data["polished_until_sec"] = 0.0
            cache_data["polished_complete"] = False
            worker.save_cache(movie_path, cache_data)
        done_batches = int(cache_data.get("polished_batch_done") or 0)
        accumulated_polished = list(cache_data.get("polished_segments") or [])
    finally:
        fcntl.flock(flk.fileno(), fcntl.LOCK_UN)
        flk.close()

    batches = slice_into_smart_batches(stitched_raw, min_size=14, target_size=LLM_BATCH_SIZE, max_size=24)
    total_batches = len(batches)
    if done_batches > total_batches:
        done_batches = 0
        accumulated_polished = []

    state["stage"] = "translate"
    state["total_batches"] = total_batches
    state["translated_batches"] = done_batches
    state["percent"] = 80 + (int((done_batches / max(1, total_batches)) * 19) if total_batches else 19)
    write_job_state(movie_path, state)

    prev_ctx = [f"{it['text']} -> {it.get('vi', '')}" for it in accumulated_polished[-5:]]
    consecutive_fallbacks = 0
    llm_quota_exhausted = False
    for b_idx in range(done_batches, total_batches):
        if STOP_FLAG.is_set():
            state["status"] = "paused"
            write_job_state(movie_path, state)
            return

        batch = batches[b_idx]
        if llm_quota_exhausted:
            # Cloudflare daily free Neurons hit -> preserve Swift-resegmented JA & fill missing VI cleanly via local Mac translator!
            polished_cues = [
                {
                    "start": round(float(it["start"]), 2),
                    "end": round(float(it["end"]), 2),
                    "text": it["text"],
                    "vi": str(it.get("vi") or "").strip(),
                }
                for it in batch
            ]
            missing_idx = [i for i, c in enumerate(polished_cues) if not c["vi"]]
            if missing_idx:
                vi_filled = worker.translate_ja_batch_to_vi([polished_cues[i]["text"] for i in missing_idx])
                for i, vt in zip(missing_idx, vi_filled):
                    if vt:
                        polished_cues[i]["vi"] = vt
            ok, model_used = True, "swift-local+vi"
        else:
            ok, polished_cues, model_used = call_llm_resegment_batch(movie_title, prev_ctx, batch)
            if model_used.startswith("google-fallback"):
                consecutive_fallbacks += 1
                # Preserve existing good VI from unchanged Swift-resegmented cues, and fill empty VI locally on Mac!
                polished_cues = [
                    {
                        "start": round(float(it["start"]), 2),
                        "end": round(float(it["end"]), 2),
                        "text": it["text"],
                        "vi": str(it.get("vi") or "").strip(),
                    }
                    for it in batch
                ]
                missing_idx = [i for i, c in enumerate(polished_cues) if not c["vi"]]
                if missing_idx:
                    vi_filled = worker.translate_ja_batch_to_vi([polished_cues[i]["text"] for i in missing_idx])
                    for i, vt in zip(missing_idx, vi_filled):
                        if vt:
                            polished_cues[i]["vi"] = vt
                if consecutive_fallbacks >= 2:
                    llm_quota_exhausted = True
            else:
                consecutive_fallbacks = 0
                # Ensure ZERO empty Vietnamese lines even on LLM output
                missing_idx = [i for i, c in enumerate(polished_cues) if not c.get("vi")]
                if missing_idx:
                    vi_filled = worker.translate_ja_batch_to_vi([polished_cues[i]["text"] for i in missing_idx])
                    for i, vt in zip(missing_idx, vi_filled):
                        if vt:
                            polished_cues[i]["vi"] = vt

        if ok and polished_cues:
            if accumulated_polished:
                prev_end = float(accumulated_polished[-1]["end"])
                if polished_cues[0]["start"] < prev_end:
                    accumulated_polished[-1]["end"] = round(
                        max(float(accumulated_polished[-1]["start"]) + 0.25, polished_cues[0]["start"] - 0.04), 2
                    )
            accumulated_polished.extend(polished_cues)
            until_sec = float(batch[-1]["end"])
            prev_ctx = [f"{c['text']} -> {c.get('vi', '')}" for c in polished_cues[-5:]]

            flk = worker.lock_file_for(movie_path)
            try:
                latest = worker.load_cache(movie_path)
                latest["polished_version"] = POLISH_VERSION
                latest["polished_segments"] = accumulated_polished
                latest["polished_batch_done"] = b_idx + 1
                latest["polished_until_sec"] = until_sec
                latest["polished_complete"] = (b_idx + 1 == total_batches)
                ja_srt, vi_srt = worker.save_cache(movie_path, latest)
                state["srt_path"] = ja_srt
                state["vi_srt_path"] = vi_srt
                state["segments_count"] = len(worker.merge_all_segments(latest))
                state["last_model"] = model_used
            finally:
                fcntl.flock(flk.fileno(), fcntl.LOCK_UN)
                flk.close()

        state["translated_batches"] = b_idx + 1
        state["percent"] = 80 + int(((b_idx + 1) / max(1, total_batches)) * 19)
        write_job_state(movie_path, state)

    flk = worker.lock_file_for(movie_path)
    try:
        latest = worker.load_cache(movie_path)
        latest["polished_version"] = POLISH_VERSION
        latest["polished_complete"] = True
        ja_srt, vi_srt = worker.save_cache(movie_path, latest)
        state["srt_path"] = ja_srt
        state["vi_srt_path"] = vi_srt
        state["segments_count"] = len(worker.merge_all_segments(latest))
    finally:
        fcntl.flock(flk.fileno(), fcntl.LOCK_UN)
        flk.close()

    state["stage"] = "done"
    state["status"] = "done"
    state["percent"] = 100
    state["finished"] = True
    state["last_error"] = ""
    write_job_state(movie_path, state)


def cmd_start(movie_path: str, focus_sec: float, aid: str):
    existing = read_job_state(movie_path)
    if existing.get("status") == "running" and is_pid_alive(int(existing.get("pid") or 0)):
        print(json.dumps({"ok": True, "already_running": True, "job": existing}, ensure_ascii=False))
        return

    lp = log_path_for(movie_path)
    with open(lp, "a", encoding="utf-8") as logf:
        proc = subprocess.Popen(
            [
                sys.executable,
                str(Path(__file__).resolve()),
                "_daemon",
                movie_path,
                str(focus_sec),
                str(aid),
            ],
            stdin=subprocess.DEVNULL,
            stdout=logf,
            stderr=logf,
            start_new_session=True,
        )
    # Give daemon 0.15s to initialize job state
    time.sleep(0.15)
    st = read_job_state(movie_path)
    if not st or st.get("pid") != proc.pid:
        st = {"pid": proc.pid, "status": "running", "stage": "starting", "percent": 0}
    print(json.dumps({"ok": True, "started": True, "job": st}, ensure_ascii=False))


def cmd_stop(movie_path: str):
    st = read_job_state(movie_path)
    pid = int(st.get("pid") or 0)
    stopped = False
    if pid > 0 and is_pid_alive(pid):
        try:
            os.kill(pid, signal.SIGTERM)
            stopped = True
        except OSError:
            pass
    if st:
        st["status"] = "paused"
        write_job_state(movie_path, st)
    print(json.dumps({"ok": True, "stopped": stopped, "job": st}, ensure_ascii=False))


def cmd_status(movie_path: str):
    st = read_job_state(movie_path)
    pid = int(st.get("pid") or 0)
    running = st.get("status") == "running" and is_pid_alive(pid)
    if st.get("status") == "running" and not running:
        st["status"] = "stopped"
        write_job_state(movie_path, st)
    print(json.dumps({"ok": True, "running": running, "job": st}, ensure_ascii=False))


def cmd_repolish(movie_path: str, sync: bool = False):
    """Force re-running Stage 2 v4.0 joint re-segmentation + translation without re-running Whisper!"""
    flk = worker.lock_file_for(movie_path)
    try:
        cache_data = worker.load_cache(movie_path)
        cache_data["polished_version"] = 0
        cache_data["polished_segments"] = []
        cache_data["polished_batch_done"] = 0
        cache_data["polished_until_sec"] = 0.0
        cache_data["polished_complete"] = False
        worker.save_cache(movie_path, cache_data)
    finally:
        fcntl.flock(flk.fileno(), fcntl.LOCK_UN)
        flk.close()
    if sync:
        run_daemon(movie_path, 0.0, "auto")
        print(json.dumps({"ok": True, "job": read_job_state(movie_path)}, ensure_ascii=False))
    else:
        cmd_start(movie_path, 0.0, "auto")


def main():
    if len(sys.argv) < 3:
        print(json.dumps({"ok": False, "error": "usage: full_movie_sub.py <start|stop|status|repolish|_daemon> <movie_path> [focus_sec] [aid]"}))
        sys.exit(1)
    mode = sys.argv[1]
    movie_path = sys.argv[2]
    if mode == "start":
        focus = float(sys.argv[3]) if len(sys.argv) > 3 else 0.0
        aid = sys.argv[4] if len(sys.argv) > 4 else "auto"
        cmd_start(movie_path, focus, aid)
    elif mode == "stop":
        cmd_stop(movie_path)
    elif mode == "status":
        cmd_status(movie_path)
    elif mode == "repolish":
        sync = "--sync" in sys.argv[3:]
        cmd_repolish(movie_path, sync=sync)
    elif mode == "_daemon":
        focus = float(sys.argv[3]) if len(sys.argv) > 3 else 0.0
        aid = sys.argv[4] if len(sys.argv) > 4 else "auto"
        run_daemon(movie_path, focus, aid)
    else:
        print(json.dumps({"ok": False, "error": f"unknown mode: {mode}"}))
        sys.exit(1)


if __name__ == "__main__":
    main()
