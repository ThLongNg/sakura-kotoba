const { core, mpv, overlay, event, http, utils, console } = iina;

const PLUGIN_CANDIDATES = [
  utils.resolvePath("~/Library/Application Support/com.colliderli.iina/plugins/jp-popup.iinaplugin"),
  utils.resolvePath("~/Library/Application Support/com.colliderli.iina/plugins/com.local.jp-popup.iinaplugin"),
  utils.resolvePath("~/Library/Application Support/com.colliderli.iina/plugins/com.sakura.subtitle-studio.iinaplugin"),
];
const PLUGIN_DIR = PLUGIN_CANDIDATES.find((d) => utils.fileInPath(`${d}/ai_sub_worker.py`)) || PLUGIN_CANDIDATES[0];
const FURIGANA_BIN = `${PLUGIN_DIR}/jp_furigana`;
const PGS_OCR_BIN = `${PLUGIN_DIR}/jp_pgs_ocr`;
const AI_SUB_WORKER = `${PLUGIN_DIR}/ai_sub_worker.py`;
const FULL_MOVIE_WORKER = `${PLUGIN_DIR}/full_movie_sub.py`;
const PYTHON_CANDIDATES = [
  "/opt/homebrew/bin/python3",
  "/usr/local/bin/python3",
  "/Library/Frameworks/Python.framework/Versions/Current/bin/python3",
  "/Library/Frameworks/Python.framework/Versions/3.9/bin/python3",
  "/usr/bin/python3",
];
const PYTHON_BIN = PYTHON_CANDIDATES.find((p) => utils.fileInPath(p)) || "/usr/bin/python3";

const SAKURA_LOCAL_API = "http://127.0.0.1:47890";
const SAKURA_CLOUD_API = "https://sakura-kotoba.longnguyenthanh0710.workers.dev";
const CLOUD_SESSION_FILE = utils.resolvePath(
  "~/Library/Application Support/SakuraKotoba/cloud_session.json"
);
const LOCAL_DB_FILE = utils.resolvePath(
  "~/Library/Application Support/SakuraKotoba/kotoba.db"
);

const AI_CHUNK_SEC = 25;
const BITMAP_SUB_CODECS = new Set([
  "hdmv_pgs_subtitle",
  "dvd_subtitle",
  "dvb_subtitle",
  "xsub",
  "pgssub",
  "vobsub",
]);
const TEXT_SUB_CODECS = new Set([
  "subrip",
  "srt",
  "ass",
  "ssa",
  "webvtt",
  "vtt",
  "mov_text",
  "text",
  "utf8",
  "smi",
  "sami",
  "microdvd",
  "subviewer",
]);

const lookupCache = new Map();
const tokenizeCache = new Map();

let overlayInitialized = false;
let overlayLoaded = false;
let pausedByPlugin = false;
let pollTimer = null;
let subSeq = 0;

let lastSubKey = "";
let lastJpSentence = "";
let lastMouseX = null;
let lastMouseY = null;
let lastMouseHover = false;

// Unified Sakura Subtitle Studio State (v4.0)
let jpEnabled = true;
let jpSource = "movie"; // "movie" | "ai"
let viEnabled = true;
let viSource = "movie"; // "movie" | "ai"
let furiganaEnabled = true;

let moviePath = "";
let movieDuration = 0;
let movieGenId = 0;

// Cached AI / Custom Subtitle Data (5-min rolling window around playback pos -> ALWAYS <16KB, zero pipe deadlock!)
let aiSegments = [];
let aiCustomViSegments = [];
let aiViOffset = 0;
let aiWindowStart = -1;
let aiWindowEnd = -1;
let aiWindowLoading = false;
let aiWindowPendingRefresh = null;
let aiWindowLastLoadTs = 0;
let aiTotalSegmentsCount = 0;
let aiDoneChunksCount = 0;
let aiDoneChunks = new Set();
let aiFailedChunks = new Map();
let aiInFlight = new Set();
let aiStreamStatus = "";

// Track inspection state
let lastTrackInspectTs = 0;
let cachedTrackState = {
  hasPrimary: false,
  primaryIsBitmap: false,
  primaryCodec: "",
  primaryId: 0,
  primaryTitle: "",
  hasSecondary: false,
  secondaryIsBitmap: false,
  secondaryCodec: "",
  secondaryId: 0,
  secondaryTitle: "",
};

// Full-movie daemon state
let fullJobState = {
  running: false,
  stage: "",
  doneChunks: 0,
  totalChunks: 0,
  translatedBatches: 0,
  totalBatches: 0,
  percent: 0,
  finished: false,
  lastError: "",
};
let fullJobPollTimer = null;
let lastExternalJobCheckTs = 0;
let fullJobLastDone = -1;
let fullJobLastTranslated = -1;

// BluRay PGS OCR state
let pgsOcrRunning = false;
let pgsOcrStatusText = "";
let pgsOcrLoadedInMpv = false;
let pgsOcrPollTimer = null;

function parsePayload(payload) {
  if (typeof payload === "string") {
    try { return JSON.parse(payload); } catch (_) { return {}; }
  }
  return payload || {};
}

function parseJsonResponse(res) {
  if (res && res.data !== undefined && res.data !== null) return res.data;
  if (res && typeof res.text === "string" && res.text.trim()) return JSON.parse(res.text);
  return null;
}

function withTimeout(promise, ms) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error("timeout")), ms);
    promise.then(
      (val) => { clearTimeout(timer); resolve(val); },
      (err) => { clearTimeout(timer); reject(err); }
    );
  });
}

function formatClock(sec) {
  const s = Math.max(0, Math.floor(sec || 0));
  const m = Math.floor(s / 60);
  const r = s % 60;
  return `${String(m).padStart(2, "0")}:${String(r).padStart(2, "0")}`;
}

function hasJapaneseChars(str) {
  return /[\u3040-\u30FF\u4E00-\u9FFF]/.test(str || "");
}

function cleanSubText(raw) {
  return String(raw || "")
    .replace(/\{\\[^}]*\}/g, "")
    .replace(/<[^>]+>/g, "")
    .replace(/\\N/g, "\n")
    .replace(/\\n/g, "\n")
    .replace(/\\h/g, " ")
    .trim();
}

function enableBlackBarSubMargins() {
  try { mpv.set("sub-use-margins", true); } catch (_) {}
  try { mpv.set("sub-ass-force-margins", true); } catch (_) {}
  try { mpv.set("image-subs-video-resolution", false); } catch (_) {}
  try { mpv.set("stretch-image-subs-to-screen", true); } catch (_) {}
}

function resolveCurrentMoviePath() {
  const rawPath = mpv.getString("path") || "";
  if (!rawPath) return "";
  if (rawPath.startsWith("http://") || rawPath.startsWith("https://") || rawPath.startsWith("/")) {
    return rawPath;
  }
  const cwd = mpv.getString("working-directory") || "";
  return cwd ? `${cwd.replace(/\/$/, "")}/${rawPath}` : rawPath;
}

function getCleanMovieName(p) {
  if (!p) return "Chưa mở phim";
  const base = p.split("/").pop() || p;
  return base.replace(/\.[^.]+$/, "");
}

function inspectSubTracks(force = false) {
  const now = Date.now();
  if (!force && now - lastTrackInspectTs < 450) return cachedTrackState;
  lastTrackInspectTs = now;
  const st = {
    hasPrimary: false,
    primaryIsBitmap: false,
    primaryCodec: "",
    primaryId: 0,
    primaryTitle: "",
    hasSecondary: false,
    secondaryIsBitmap: false,
    secondaryCodec: "",
    secondaryId: 0,
    secondaryTitle: "",
  };
  try {
    const pId = mpv.getNumber("current-tracks/sub/id") || 0;
    const pCodec = (mpv.getString("current-tracks/sub/codec") || "").toLowerCase();
    const pImg = Boolean(mpv.getFlag("current-tracks/sub/image"));
    const pTitle = mpv.getString("current-tracks/sub/title") || mpv.getString("current-tracks/sub/lang") || "";
    if (pId > 0 || pCodec) {
      st.hasPrimary = true;
      st.primaryId = pId || (mpv.getNumber("sid") || 0);
      st.primaryCodec = pCodec;
      st.primaryIsBitmap = pImg || BITMAP_SUB_CODECS.has(pCodec);
      st.primaryTitle = pTitle;
    }

    const sId = mpv.getNumber("current-tracks/sub2/id") || 0;
    const sCodec = (mpv.getString("current-tracks/sub2/codec") || "").toLowerCase();
    const sImg = Boolean(mpv.getFlag("current-tracks/sub2/image"));
    const sTitle = mpv.getString("current-tracks/sub2/title") || mpv.getString("current-tracks/sub2/lang") || "";
    if (sId > 0 || sCodec) {
      st.hasSecondary = true;
      st.secondaryId = sId || (mpv.getNumber("secondary-sid") || 0);
      st.secondaryCodec = sCodec;
      st.secondaryIsBitmap = sImg || BITMAP_SUB_CODECS.has(sCodec);
      st.secondaryTitle = sTitle;
    }
  } catch (_) {}
  cachedTrackState = st;
  return st;
}

function sendStudioState() {
  if (!overlayLoaded) return;
  const hasBitmap = Boolean(cachedTrackState.primaryIsBitmap || cachedTrackState.secondaryIsBitmap);
  const pillStatus = pgsOcrRunning
    ? (pgsOcrStatusText || "Đang đọc PGS...")
    : fullJobState.running
    ? (fullJobState.stage === "translate" && fullJobState.totalBatches > 0
        ? `Dịch ${fullJobState.translatedBatches}/${fullJobState.totalBatches} (${fullJobState.percent}%)`
        : fullJobState.totalChunks > 0
        ? `Nghe ${fullJobState.doneChunks}/${fullJobState.totalChunks} (${fullJobState.percent}%)`
        : "Đang chạy...")
    : aiStreamStatus;

  overlay.postMessage("studio-state", {
    movieName: getCleanMovieName(moviePath),
    jpEnabled,
    jpSource,
    viEnabled,
    viSource,
    furiganaEnabled,
    segmentsCount: aiTotalSegmentsCount || aiSegments.length,
    doneChunks: Math.max(aiDoneChunksCount, aiDoneChunks.size),
    totalChunks: movieDuration > 0 ? Math.ceil(movieDuration / AI_CHUNK_SEC) : (fullJobState.totalChunks || 0),
    busy: aiInFlight.size > 0 || fullJobState.running || pgsOcrRunning,
    pillStatus,
    fullJob: fullJobState,
    hasBitmapSub: hasBitmap,
    pgsOcrRunning,
    pgsOcrStatus: pgsOcrStatusText,
    pgsPos: Math.round(Number(mpv.getNumber("sub-pos") || 100)),
    primaryTrackLabel: cachedTrackState.hasPrimary
      ? `${cachedTrackState.primaryTitle || "Track 1"}${cachedTrackState.primaryIsBitmap ? " (Ảnh PGS)" : ""}`
      : "Chưa chọn",
    secondaryTrackLabel: cachedTrackState.hasSecondary
      ? `${cachedTrackState.secondaryTitle || "Track 2"}${cachedTrackState.secondaryIsBitmap ? " (Ảnh PGS)" : ""}`
      : "Không có",
  });
}

// MARK: - AI Cache & Segment Lookup
function mergeAiSegments(newSegs) {
  if (!Array.isArray(newSegs) || !newSegs.length) return;
  const combined = aiSegments.concat(newSegs);
  combined.sort((a, b) => a.start - b.start);
  const deduped = [];
  for (const s of combined) {
    const text = String(s.text || "").trim();
    const vi = String(s.vi || "").trim();
    if (!text) continue;
    const prev = deduped[deduped.length - 1];
    if (prev && prev.text === text && Math.abs(prev.start - s.start) < 2.2) {
      if (!prev.vi && vi) prev.vi = vi;
      continue;
    }
    if (prev && s.start < prev.end) {
      prev.end = Math.max(prev.start + 0.2, Math.round((s.start - 0.05) * 100) / 100);
    }
    deduped.push({ start: Number(s.start), end: Number(s.end), text, vi });
  }
  aiSegments = deduped;
}

function findSegmentAt(list, timePos) {
  if (!list || !list.length || timePos < 0) return null;
  let lo = 0;
  let hi = list.length - 1;
  let candidate = -1;
  while (lo <= hi) {
    const mid = (lo + hi) >> 1;
    if (list[mid].start <= timePos + 0.08) {
      candidate = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  if (candidate >= 0) {
    const seg = list[candidate];
    if (timePos >= seg.start - 0.08 && timePos <= seg.end + 0.22) {
      return seg;
    }
  }
  return null;
}

function findAiJpAt(timePos) {
  const seg = findSegmentAt(aiSegments, timePos);
  return seg ? (seg.text || "") : "";
}

function findAiViAt(timePos) {
  const adj = timePos - (aiViOffset || 0);
  if (aiCustomViSegments.length > 0) {
    const cSeg = findSegmentAt(aiCustomViSegments, adj);
    return cSeg ? (cSeg.text || "") : "";
  }
  const seg = findSegmentAt(aiSegments, adj);
  return seg ? (seg.vi || "") : "";
}

async function loadAiWindowForMovie(targetPath, centerSec, genId, silent = false) {
  if (!targetPath || !utils.fileInPath(AI_SUB_WORKER)) return;
  if (aiWindowLoading) {
    aiWindowPendingRefresh = { targetPath, centerSec, genId, silent };
    return;
  }
  aiWindowLoading = true;
  aiWindowLastLoadTs = Date.now();
  const center = Math.max(0, Math.floor(centerSec || 0));
  try {
    const { status, stdout } = await withTimeout(
      utils.exec(PYTHON_BIN, [AI_SUB_WORKER, "window", targetPath, String(center), "60", "240"]),
      4500
    );
    if (genId !== movieGenId) return;
    if (status === 0 && stdout && stdout.trim().startsWith("{")) {
      const data = JSON.parse(stdout);
      if (data.ok) {
        aiSegments = [];
        mergeAiSegments(data.segments || []);
        aiCustomViSegments = Array.isArray(data.custom_vi_segments) ? data.custom_vi_segments : [];
        aiViOffset = Number(data.vi_offset || 0);
        aiWindowStart = Number(data.win_start ?? 0);
        aiWindowEnd = Number(data.win_end ?? (center + 240));
        aiTotalSegmentsCount = Number(data.total_segments || aiSegments.length);
        aiDoneChunksCount = Number(data.done_chunks_count || 0);
        if (data.duration && data.duration > 0) movieDuration = data.duration;
        aiDoneChunks = new Set((data.nearby_done_chunks || []).map((n) => Number(n)));
        sendStudioState();
        pushSubText(true);
      }
    }
  } catch (err) {
    if (!silent) console.error("loadAiWindowForMovie error:", String(err));
  } finally {
    aiWindowLoading = false;
    const pending = aiWindowPendingRefresh;
    aiWindowPendingRefresh = null;
    if (pending && pending.genId === movieGenId && pending.targetPath === moviePath) {
      loadAiWindowForMovie(pending.targetPath, pending.centerSec, pending.genId, pending.silent);
    }
  }
}

function loadAiCacheForMovie(targetPath, genId, silent = false) {
  const curPos = Math.max(0, mpv.getNumber("time-pos") || 0);
  return loadAiWindowForMovie(targetPath, curPos, genId, silent);
}

// MARK: - Streaming Single-Chunk AI Fallback (when full-movie daemon is NOT running)
async function processAiChunk(chunkIdx, targetPath, genId) {
  if (genId !== movieGenId || !(jpSource === "ai" || viSource === "ai")) return;
  if (fullJobState.running) return;
  aiInFlight.add(chunkIdx);
  aiStreamStatus = `Đang nghe ${formatClock(chunkIdx * AI_CHUNK_SEC)}...`;
  sendStudioState();

  const aid = mpv.getString("aid") || "auto";
  try {
    const { status, stdout } = await withTimeout(
      utils.exec(PYTHON_BIN, [
        AI_SUB_WORKER,
        "chunk",
        targetPath,
        String(chunkIdx),
        String(AI_CHUNK_SEC),
        String(aid),
      ]),
      55000
    );
    if (genId !== movieGenId) return;
    if (status === 0 && stdout && stdout.trim().startsWith("{")) {
      const res = JSON.parse(stdout);
      if (res.ok) {
        aiDoneChunks.add(chunkIdx);
        aiFailedChunks.delete(chunkIdx);
        if (Array.isArray(res.segments) && res.segments.length > 0) {
          mergeAiSegments(res.segments);
          pushSubText(true);
        }
      } else {
        aiFailedChunks.set(chunkIdx, Date.now() + 12000);
      }
    } else {
      aiFailedChunks.set(chunkIdx, Date.now() + 12000);
    }
  } catch (err) {
    aiFailedChunks.set(chunkIdx, Date.now() + 12000);
    console.error("AI chunk exec error:", String(err));
  } finally {
    aiInFlight.delete(chunkIdx);
    if (genId === movieGenId) {
      aiStreamStatus = "";
      sendStudioState();
      if (!fullJobState.running && ((jpEnabled && jpSource === "ai") || (viEnabled && viSource === "ai"))) {
        scheduleAiStreaming();
      }
    }
  }
}

function scheduleAiStreaming() {
  if (!moviePath || fullJobState.running) return;
  if (!((jpEnabled && jpSource === "ai") || (viEnabled && viSource === "ai"))) return;
  if (aiInFlight.size >= 1) return;

  const timePos = Math.max(0, mpv.getNumber("time-pos") || 0);
  const duration = mpv.getNumber("duration") || movieDuration || 0;
  if (duration > 0) movieDuration = duration;
  const totalChunks = duration > 0 ? Math.ceil(duration / AI_CHUNK_SEC) : 9999;
  const curChunk = Math.floor(timePos / AI_CHUNK_SEC);
  const now = Date.now();

  for (const idx of [curChunk, curChunk + 1, curChunk + 2]) {
    if (idx < 0 || idx >= totalChunks) continue;
    if (aiDoneChunks.has(idx) || aiInFlight.has(idx)) continue;
    const retryAfter = aiFailedChunks.get(idx);
    if (retryAfter && now < retryAfter) continue;
    processAiChunk(idx, moviePath, movieGenId);
    return;
  }
}

// MARK: - Resilient Full-Movie Background Daemon Integration
function stopFullJobPolling() {
  if (fullJobPollTimer !== null) {
    clearInterval(fullJobPollTimer);
    fullJobPollTimer = null;
  }
}

async function pollFullMovieJobOnce(targetPath, genId, autoSwitchSource = false) {
  if (!targetPath || genId !== movieGenId || !utils.fileInPath(FULL_MOVIE_WORKER)) return;
  try {
    const { status, stdout } = await withTimeout(
      utils.exec(PYTHON_BIN, [FULL_MOVIE_WORKER, "status", targetPath]),
      4000
    );
    if (genId !== movieGenId) return;
    if (status !== 0 || !stdout || !stdout.trim().startsWith("{")) return;
    const data = JSON.parse(stdout);
    const job = data.job || {};
    const running = Boolean(data.running);
    const wasRunning = fullJobState.running;

    fullJobState = {
      running,
      stage: String(job.stage || ""),
      doneChunks: Number(job.done_chunks || 0),
      totalChunks: Number(job.total_chunks || 0),
      translatedBatches: Number(job.translated_batches || 0),
      totalBatches: Number(job.total_batches || 0),
      percent: Number(job.percent || 0),
      finished: Boolean(job.finished),
      lastError: String(job.last_error || ""),
    };

    if (running) {
      if (autoSwitchSource && !wasRunning) {
        // Auto-attach to running full-movie job (even if started from Sakura Kotoba.app!)
        jpEnabled = true;
        jpSource = "ai";
        startFullJobPolling(targetPath, genId);
      }
      if (fullJobState.doneChunks !== fullJobLastDone || fullJobState.translatedBatches !== fullJobLastTranslated) {
        fullJobLastDone = fullJobState.doneChunks;
        fullJobLastTranslated = fullJobState.translatedBatches;
        loadAiCacheForMovie(targetPath, genId, true);
      }
      sendStudioState();
    } else {
      stopFullJobPolling();
      if (wasRunning && fullJobState.finished) {
        await loadAiCacheForMovie(targetPath, genId, true);
        core.osd("🌸 Đã nghe & dịch chuẩn 100% toàn bộ phim (.ja/.vi.sakura.srt)!", 5);
      } else if (wasRunning && job.status === "error") {
        core.osd(`⚠️ Dịch cả phim bị lỗi: ${job.lastError || "kiểm tra mạng"}`, 5);
      }
      sendStudioState();
    }
  } catch (err) {
    console.error("pollFullMovieJobOnce error:", String(err));
  }
}

function startFullJobPolling(targetPath, genId) {
  stopFullJobPolling();
  fullJobPollTimer = setInterval(() => {
    pollFullMovieJobOnce(targetPath, genId, false);
  }, 2500);
}

async function startFullMovieJob() {
  if (!moviePath) moviePath = resolveCurrentMoviePath();
  if (!moviePath) {
    core.osd("Chưa mở phim nào");
    return;
  }
  if (!utils.fileInPath(FULL_MOVIE_WORKER)) {
    core.osd("Thiếu file full_movie_sub.py");
    return;
  }

  // Switch Japanese to AI immediately so live chunks appear right away;
  // also switch Vietnamese to AI if no native movie text subtitle is currently active.
  jpEnabled = true;
  jpSource = "ai";
  const ts = inspectSubTracks(true);
  const hasNativeText = (!ts.primaryIsBitmap && ts.hasPrimary) || (!ts.secondaryIsBitmap && ts.hasSecondary);
  if (!hasNativeText) {
    viEnabled = true;
    viSource = "ai";
  }

  fullJobLastDone = -1;
  fullJobLastTranslated = -1;
  const curSec = Math.max(0, Math.floor(mpv.getNumber("time-pos") || 0));
  const aid = mpv.getString("aid") || "auto";
  const genId = movieGenId;

  fullJobState = { ...fullJobState, running: true, stage: "starting", lastError: "" };
  sendStudioState();
  core.osd("✨ Đang chạy nghe & dịch chuẩn cả phim ở nền (tự lưu & phục hồi)...", 4);

  try {
    const { status, stdout } = await withTimeout(
      utils.exec(PYTHON_BIN, [FULL_MOVIE_WORKER, "start", moviePath, String(curSec), String(aid)]),
      8000
    );
    if (status === 0 && stdout && stdout.includes('"ok":true')) {
      startFullJobPolling(moviePath, genId);
      pollFullMovieJobOnce(moviePath, genId, false);
      pushSubText(true);
    } else {
      fullJobState.running = false;
      sendStudioState();
      core.osd("⚠️ Không khởi động được tiến trình dịch cả phim");
    }
  } catch (err) {
    fullJobState.running = false;
    sendStudioState();
    console.error("startFullMovieJob error:", String(err));
  }
}

async function stopFullMovieJob() {
  stopFullJobPolling();
  fullJobState.running = false;
  if (moviePath && utils.fileInPath(FULL_MOVIE_WORKER)) {
    try {
      await withTimeout(utils.exec(PYTHON_BIN, [FULL_MOVIE_WORKER, "stop", moviePath]), 5000);
    } catch (_) {}
  }
  core.osd("Đã tạm dừng dịch cả phim (bấm lại để tiếp tục đúng đoạn dở)", 3);
  sendStudioState();
}

// MARK: - BluRay PGS OCR (Apple Vision)
function stopPgsOcrPolling() {
  if (pgsOcrPollTimer !== null) {
    clearInterval(pgsOcrPollTimer);
    pgsOcrPollTimer = null;
  }
}

function loadOrReloadOcrSrtInMpv(srtPath) {
  if (!srtPath || !utils.fileInPath(srtPath)) return;
  try {
    if (!pgsOcrLoadedInMpv) {
      pgsOcrLoadedInMpv = true;
      mpv.command("sub-add", [srtPath, "select", "Sakura JP (OCR PGS)"]);
      jpEnabled = true;
      jpSource = "movie";
      lastTrackInspectTs = 0;
      inspectSubTracks(true);
    } else {
      mpv.command("sub-reload", []);
    }
    pushSubText(true);
  } catch (err) {
    console.error("loadOrReloadOcrSrtInMpv error:", String(err));
  }
}

async function startPgsOcr() {
  if (pgsOcrRunning) {
    core.osd("🔍 Đang đọc chữ từ phụ đề PGS...");
    return;
  }
  if (!moviePath) moviePath = resolveCurrentMoviePath();
  if (!moviePath || !moviePath.toLowerCase().endsWith(".mkv")) {
    core.osd("Chỉ hỗ trợ đọc PGS trực tiếp từ file .mkv");
    return;
  }
  if (!utils.fileInPath(PGS_OCR_BIN)) {
    core.osd("Thiếu công cụ jp_pgs_ocr");
    return;
  }

  const outSrt = moviePath.replace(/\.[^./\\]+$/, "") + ".pgs.ja.srt";
  const progPath = outSrt + ".progress.json";

  if (utils.fileInPath(outSrt)) {
    let alreadyDone = true;
    if (utils.fileInPath(progPath)) {
      try {
        const pr = await withTimeout(utils.exec("/bin/cat", [progPath]), 1000);
        if (pr.status === 0 && pr.stdout) {
          const pj = JSON.parse(pr.stdout);
          if (pj && pj.finished === false) alreadyDone = false;
        }
      } catch (_) {}
    }
    if (alreadyDone) {
      pgsOcrLoadedInMpv = false;
      loadOrReloadOcrSrtInMpv(outSrt);
      core.osd("✓ Đã nạp chữ Nhật chuẩn từ PGS BluRay!", 3);
      sendStudioState();
      return;
    }
  }

  const ts = inspectSubTracks(true);
  const sidArg = String(ts.primaryIsBitmap ? (ts.primaryId || 1) : (ts.secondaryId || 1));
  const curPos = Math.max(0, Math.floor(mpv.getNumber("time-pos") || 0));

  pgsOcrRunning = true;
  pgsOcrLoadedInMpv = false;
  pgsOcrStatusText = "Tách ảnh PGS...";
  core.osd("🔍 Đang chuyển phụ đề ảnh PGS sang chữ Nhật (ưu tiên đoạn đang xem)...", 4);
  sendStudioState();

  stopPgsOcrPolling();
  let lastLoadedDone = 0;
  pgsOcrPollTimer = setInterval(() => {
    if (!pgsOcrRunning) {
      stopPgsOcrPolling();
      return;
    }
    if (utils.fileInPath(progPath)) {
      withTimeout(utils.exec("/bin/cat", [progPath]), 1000)
        .then(({ status, stdout }) => {
          if (status !== 0 || !stdout || !stdout.trim().startsWith("{")) return;
          const pj = JSON.parse(stdout);
          const done = Number(pj.done || 0);
          const total = Number(pj.total || 0);
          if (total > 0) {
            const pct = Math.min(99, Math.round((done / total) * 100));
            pgsOcrStatusText = `Đọc PGS ${done}/${total} (${pct}%)`;
            sendStudioState();
          }
          if (done > lastLoadedDone && utils.fileInPath(outSrt)) {
            lastLoadedDone = done;
            loadOrReloadOcrSrtInMpv(outSrt);
          }
        })
        .catch(() => {});
    }
  }, 1500);

  try {
    const { status, stdout } = await withTimeout(
      utils.exec(PGS_OCR_BIN, [moviePath, outSrt, sidArg, String(curPos)]),
      600000
    );
    pgsOcrRunning = false;
    stopPgsOcrPolling();
    pgsOcrStatusText = "";
    if (status === 0 && stdout && stdout.includes('"ok":true')) {
      loadOrReloadOcrSrtInMpv(outSrt);
      core.osd("🌸 Đã chuyển xong 100% phụ đề PGS sang chữ Nhật!", 4);
    } else {
      core.osd("Không đọc được PGS — bạn có thể dùng nguồn AI Nghe", 4);
    }
  } catch (err) {
    pgsOcrRunning = false;
    stopPgsOcrPolling();
    pgsOcrStatusText = "";
    console.error("startPgsOcr error:", String(err));
  }
  lastTrackInspectTs = 0;
  inspectSubTracks(true);
  sendStudioState();
}

// MARK: - Furigana Tokenizer & Core Subtitle Loop
async function tokenizeWithFurigana(text) {
  if (!text || !text.trim()) return [];
  if (tokenizeCache.has(text)) return tokenizeCache.get(text);
  try {
    if (utils.fileInPath(FURIGANA_BIN)) {
      const { status, stdout } = await withTimeout(utils.exec(FURIGANA_BIN, [text]), 2000);
      if (status === 0 && stdout && stdout.trim()) {
        const tokens = JSON.parse(stdout);
        if (Array.isArray(tokens)) {
          if (tokenizeCache.size > 400) tokenizeCache.clear();
          tokenizeCache.set(text, tokens);
          return tokens;
        }
      }
    }
  } catch (err) {
    console.error("Furigana tokenizer error:", String(err));
  }
  return null;
}

async function pushSubText(force = false) {
  if (!overlayLoaded) return;

  const ts = inspectSubTracks(force);
  const rawPrimary = cleanSubText(mpv.getString("sub-text") || "");
  const rawSecondary = cleanSubText(mpv.getString("secondary-sub-text") || "");
  const timePos = mpv.getNumber("time-pos") || 0;

  // Deterministic native visibility rules:
  // - Text tracks: hidden in mpv because Sakura overlay renders them cleanly (free drag, per-sub size, hover lookup).
  // - Bitmap PGS tracks: stay visible ONLY when Japanese is enabled in "movie" mode (NEVER hidden by Vietsub!).
  try {
    const primaryIsText = !ts.primaryIsBitmap && (Boolean(rawPrimary) || TEXT_SUB_CODECS.has(ts.primaryCodec));
    const secondaryIsText = !ts.secondaryIsBitmap && (Boolean(rawSecondary) || TEXT_SUB_CODECS.has(ts.secondaryCodec));

    if (ts.primaryIsBitmap) {
      enableBlackBarSubMargins();
      mpv.set("sub-visibility", jpEnabled && jpSource === "movie");
    } else if (primaryIsText) {
      mpv.set("sub-visibility", false);
    } else if (ts.hasPrimary) {
      mpv.set("sub-visibility", jpEnabled && jpSource === "movie");
    }

    if (ts.secondaryIsBitmap) {
      mpv.set("secondary-sub-visibility", true);
    } else if (secondaryIsText) {
      mpv.set("secondary-sub-visibility", false);
    } else if (ts.hasSecondary) {
      mpv.set("secondary-sub-visibility", true);
    }
  } catch (_) {}

  // Classify native movie text tracks cleanly into Movie-JP vs Movie-VI/Other
  const pText = ts.primaryIsBitmap ? "" : rawPrimary;
  const sText = ts.secondaryIsBitmap ? "" : rawSecondary;
  const pIsJp = hasJapaneseChars(pText);
  const sIsJp = hasJapaneseChars(sText);

  let movieJpText = "";
  let movieViText = "";
  if (pIsJp && !sIsJp) {
    movieJpText = pText;
    movieViText = sText;
  } else if (!pIsJp && sIsJp) {
    movieJpText = sText;
    movieViText = pText;
  } else if (pIsJp && sIsJp) {
    movieJpText = pText;
    movieViText = sText;
  } else {
    // Neither track contains Japanese (e.g. Vietsub only in IINA)
    movieJpText = "";
    movieViText = pText || sText;
  }

  let jpText = "";
  if (jpEnabled) {
    jpText = jpSource === "ai" ? findAiJpAt(timePos) : movieJpText;
  }

  let viText = "";
  if (viEnabled) {
    viText = viSource === "ai" ? findAiViAt(timePos) : movieViText;
  }

  if ((jpEnabled && jpSource === "ai") || (viEnabled && viSource === "ai")) {
    // Automatically slide 5-minute window whenever user seeks or approaches window edge!
    const needLeftSlide = aiWindowStart > 0 && timePos < aiWindowStart + 10;
    const needRightSlide = (movieDuration <= 0 || aiWindowEnd < movieDuration - 2) && timePos > aiWindowEnd - 35;
    if (moviePath && (aiWindowEnd < 0 || needLeftSlide || needRightSlide) && (Date.now() - aiWindowLastLoadTs > 1200)) {
      loadAiWindowForMovie(moviePath, timePos, movieGenId, true);
    }
    scheduleAiStreaming();
  }

  // Periodically check (every 4s) if a full-movie job was started externally (e.g. from Sakura Kotoba.app)
  const now = Date.now();
  if (!fullJobState.running && moviePath && now - lastExternalJobCheckTs > 4500) {
    lastExternalJobCheckTs = now;
    pollFullMovieJobOnce(moviePath, movieGenId, true);
  }

  const combinedKey = `${jpText}\u0000${viText}\u0000${furiganaEnabled ? 1 : 0}`;
  if (!force && combinedKey === lastSubKey) return;
  lastSubKey = combinedKey;
  const currentSeq = ++subSeq;

  if (jpText && hasJapaneseChars(jpText)) {
    lastJpSentence = jpText;
  }

  if (!jpText && !viText) {
    overlay.postMessage("sub-update", {
      jp: { text: "", tokens: [], showFurigana: furiganaEnabled },
      vi: { text: "" },
    });
    return;
  }

  const jpTokens = jpText && hasJapaneseChars(jpText) ? await tokenizeWithFurigana(jpText) : null;
  if (currentSeq !== subSeq) return;

  overlay.postMessage("sub-update", {
    jp: { text: jpText, tokens: jpTokens, isJp: hasJapaneseChars(jpText), showFurigana: furiganaEnabled },
    vi: { text: viText, isJp: hasJapaneseChars(viText) },
  });
}

function startPolling() {
  if (pollTimer !== null) return;
  pollTimer = setInterval(() => {
    pushSubText(false);
    if (overlayLoaded) {
      try {
        const rawPos = mpv.getNative ? mpv.getNative("mouse-pos") : null;
        if (rawPos && typeof rawPos === "object" && typeof rawPos.x === "number" && typeof rawPos.y === "number") {
          const mx = Math.round(rawPos.x);
          const my = Math.round(rawPos.y);
          const hover = Boolean(rawPos.hover);
          if (lastMouseX === null) {
            lastMouseX = mx;
            lastMouseY = my;
            lastMouseHover = hover;
          } else if (hover && (Math.abs(mx - lastMouseX) >= 4 || Math.abs(my - lastMouseY) >= 4)) {
            lastMouseX = mx;
            lastMouseY = my;
            lastMouseHover = true;
            overlay.postMessage("mouse-active", {});
          } else if (!hover && lastMouseHover) {
            lastMouseHover = false;
            overlay.postMessage("mouse-leave", {});
          }
        }
      } catch (_) {}
    }
  }, 120);
}

// MARK: - Dictionary Lookup & Save to Sakura Kotoba
async function fetchJson(url, timeoutMs = 4500) {
  try {
    const res = await withTimeout(http.get(url, { headers: { "User-Agent": "Mozilla/5.0" } }), timeoutMs);
    const parsed = parseJsonResponse(res);
    if (parsed !== null) return parsed;
  } catch (_) {}
  try {
    const { status, stdout } = await withTimeout(
      utils.exec("/usr/bin/curl", ["-sSL", "--max-time", "5", "-A", "Mozilla/5.0", url]),
      6000
    );
    if (status === 0 && stdout && stdout.trim()) return JSON.parse(stdout);
  } catch (_) {}
  return null;
}

function extractKanji(str) {
  return (str || "").replace(/[^\u4E00-\u9FFF\u3400-\u4DBF\u3005]/g, "");
}

async function readCloudToken() {
  try {
    if (utils.fileInPath(CLOUD_SESSION_FILE)) {
      const { status, stdout } = await withTimeout(utils.exec("/bin/cat", [CLOUD_SESSION_FILE]), 1000);
      if (status === 0 && stdout) {
        const parsed = JSON.parse(stdout);
        if (parsed && parsed.token) return parsed.token;
      }
    }
  } catch (_) {}
  try {
    if (utils.fileInPath(LOCAL_DB_FILE)) {
      const { status, stdout } = await withTimeout(
        utils.exec("/usr/bin/sqlite3", [LOCAL_DB_FILE, "SELECT value FROM settings WHERE key='cloud_token' LIMIT 1;"]),
        1200
      );
      if (status === 0 && stdout && stdout.trim()) return stdout.trim();
    }
  } catch (_) {}
  return "";
}

async function saveToSakuraKotoba(data) {
  const sourceTitle = mpv.getString("media-title") || mpv.getString("filename") || "Phim IINA";
  const payload = {
    word: data.word,
    reading: data.reading || "",
    meaning: data.meaning || "",
    meaning_en: data.meaning_en || "",
    pos: data.pos || "",
    jlpt: data.jlpt || "",
    topic: data.topic || "",
    already_normalized: true,
    source: "iina",
    source_title: sourceTitle,
    context_sentence: (lastJpSentence || "").trim(),
  };

  try {
    const res = await withTimeout(
      http.post(`${SAKURA_LOCAL_API}/api/words`, {
        headers: { "Content-Type": "application/json" },
        data: payload,
      }),
      1200
    );
    if (res && res.statusCode >= 200 && res.statusCode < 300) return { ok: true };
  } catch (_) {}

  const token = await readCloudToken();
  if (token) {
    try {
      const { status, stdout } = await withTimeout(
        utils.exec("/usr/bin/curl", [
          "-sS", "--max-time", "5", "-X", "POST",
          "-H", "Content-Type: application/json",
          "-H", `Authorization: Bearer ${token}`,
          "-d", JSON.stringify(payload),
          `${SAKURA_CLOUD_API}/api/words`,
        ]),
        6000
      );
      if (status === 0 && stdout && stdout.includes('"ok":true')) return { ok: true };
    } catch (_) {}
  }
  return { ok: false, error: "Hãy mở Sakura Kotoba hoặc đăng nhập Cloud 1 lần" };
}

async function lookupWord(rawWord, fallbackReading = "") {
  if (lookupCache.has(rawWord)) return lookupCache.get(rawWord);

  for (const baseUrl of [SAKURA_CLOUD_API, SAKURA_LOCAL_API]) {
    try {
      const data = await fetchJson(`${baseUrl}/api/lookup?word=${encodeURIComponent(rawWord)}`, 4500);
      if (data && data.meaning && data.meaning !== "Không tìm thấy nghĩa") {
        const res = {
          surface: rawWord,
          word: data.word || rawWord,
          reading: data.reading || fallbackReading || "",
          meaning: data.meaning,
          meaning_en: data.meaning_en || "",
          pos: data.pos || "",
          jlpt: data.jlpt || "",
          topic: data.topic || "",
        };
        lookupCache.set(rawWord, res);
        return res;
      }
    } catch (_) {}
  }

  return {
    surface: rawWord,
    word: rawWord,
    reading: fallbackReading || "",
    meaning: "Không tìm thấy nghĩa",
    meaning_en: "",
    pos: "",
    jlpt: "",
    topic: "",
  };
}

// MARK: - Movie Reset & Auto-Sync
function resetForCurrentMovie() {
  movieGenId += 1;
  moviePath = resolveCurrentMoviePath();
  movieDuration = mpv.getNumber("duration") || 0;
  lastSubKey = "";
  lastJpSentence = "";
  aiSegments = [];
  aiCustomViSegments = [];
  aiViOffset = 0;
  aiWindowStart = -1;
  aiWindowEnd = -1;
  aiWindowLoading = false;
  aiWindowPendingRefresh = null;
  aiWindowLastLoadTs = 0;
  aiTotalSegmentsCount = 0;
  aiDoneChunksCount = 0;
  aiDoneChunks = new Set();
  aiFailedChunks = new Map();
  aiInFlight = new Set();
  aiStreamStatus = "";
  fullJobState = {
    running: false, stage: "", doneChunks: 0, totalChunks: 0,
    translatedBatches: 0, totalBatches: 0, percent: 0, finished: false, lastError: "",
  };
  fullJobLastDone = -1;
  fullJobLastTranslated = -1;
  pgsOcrRunning = false;
  pgsOcrLoadedInMpv = false;
  pgsOcrStatusText = "";
  stopPgsOcrPolling();
  stopFullJobPolling();
  lastTrackInspectTs = 0;
  inspectSubTracks(true);

  const genId = movieGenId;
  if (moviePath) {
    loadAiCacheForMovie(moviePath, genId, true).then(() => {
      if (genId !== movieGenId) return;
      // If cache already has segments and movie has no native Japanese text track, auto-activate AI Japanese!
      const ts = inspectSubTracks(true);
      const rawP = cleanSubText(mpv.getString("sub-text") || "");
      const rawS = cleanSubText(mpv.getString("secondary-sub-text") || "");
      const hasMovieJpText = (!ts.primaryIsBitmap && hasJapaneseChars(rawP)) || (!ts.secondaryIsBitmap && hasJapaneseChars(rawS));
      if (aiTotalSegmentsCount > 0 && !hasMovieJpText && !ts.primaryIsBitmap) {
        jpSource = "ai";
      }
      sendStudioState();
      pushSubText(true);
    });
    pollFullMovieJobOnce(moviePath, genId, true);
  }
  sendStudioState();
}

// MARK: - Overlay Message Handlers (Unified v4.0)
function registerOverlayMessages() {
  overlay.onMessage("overlay-ready", () => {
    overlayLoaded = true;
    enableBlackBarSubMargins();
    overlay.setClickable(true);
    overlay.show();
    if (!moviePath) resetForCurrentMovie();
    else {
      inspectSubTracks(true);
      sendStudioState();
      pushSubText(true);
    }
    startPolling();
  });

  overlay.onMessage("set-studio-config", (rawPayload) => {
    const p = parsePayload(rawPayload);
    if (typeof p.jpEnabled === "boolean") jpEnabled = p.jpEnabled;
    if (p.jpSource === "movie" || p.jpSource === "ai") jpSource = p.jpSource;
    if (typeof p.viEnabled === "boolean") viEnabled = p.viEnabled;
    if (p.viSource === "movie" || p.viSource === "ai") viSource = p.viSource;
    if (typeof p.furiganaEnabled === "boolean") furiganaEnabled = p.furiganaEnabled;

    // Immediately load cache if user switched Japanese or Vietnamese to AI
    if ((jpSource === "ai" || viSource === "ai") && moviePath && aiSegments.length === 0) {
      loadAiCacheForMovie(moviePath, movieGenId, false).then(() => {
        scheduleAiStreaming();
      });
    } else if (jpSource === "ai" || viSource === "ai") {
      scheduleAiStreaming();
    }
    sendStudioState();
    pushSubText(true);
  });

  overlay.onMessage("toggle-full-job", (rawPayload) => {
    const p = parsePayload(rawPayload);
    if (p.start) startFullMovieJob();
    else stopFullMovieJob();
  });

  overlay.onMessage("start-pgs-ocr", () => {
    startPgsOcr();
  });

  overlay.onMessage("set-pgs-pos", (rawPayload) => {
    const p = parsePayload(rawPayload);
    const val = Math.min(150, Math.max(0, Math.round(Number(p.pos ?? 100))));
    enableBlackBarSubMargins();
    try { mpv.set("sub-pos", val); } catch (_) {}
  });

  overlay.onMessage("pause-video", () => {
    if (!mpv.getFlag("pause")) {
      pausedByPlugin = true;
      core.pause();
    }
  });

  overlay.onMessage("resume-video", () => {
    if (pausedByPlugin) {
      pausedByPlugin = false;
      core.resume();
    }
  });

  overlay.onMessage("lookup-word", (rawPayload) => {
    const p = parsePayload(rawPayload);
    if (!p.word) return;
    lookupWord(p.word, p.reading || "")
      .then((res) => overlay.postMessage("lookup-result", res))
      .catch(() => overlay.postMessage("lookup-result", {
        surface: p.word, word: p.word, reading: p.reading || "", meaning: "Lỗi tra cứu từ điển",
      }));
  });

  overlay.onMessage("save-word", (rawPayload) => {
    const p = parsePayload(rawPayload);
    if (!p.word) return;
    saveToSakuraKotoba(p).then((res) => {
      overlay.postMessage("save-result", {
        surface: p.surface || p.word,
        word: p.word,
        ok: res.ok,
        error: res.error || "",
      });
      if (res.ok) core.osd(`🌸 Đã lưu "${p.word}" vào Sakura Kotoba`);
    });
  });
}

function initOverlay() {
  if (overlayInitialized) return;
  overlayInitialized = true;
  overlay.loadFile("overlay.html");
  overlay.setClickable(true);
  overlay.show();
}

event.on("iina.plugin-overlay-loaded", () => {
  overlayLoaded = true;
  registerOverlayMessages();
  enableBlackBarSubMargins();
  overlay.setClickable(true);
  overlay.show();
  core.osd("🌸 Sakura Subtitle Studio v4.0: Sẵn sàng");
  if (!moviePath) resetForCurrentMovie();
  else {
    inspectSubTracks(true);
    sendStudioState();
    pushSubText(true);
  }
  startPolling();
});

event.on("iina.window-loaded", () => initOverlay());

event.on("iina.file-loaded", () => {
  initOverlay();
  enableBlackBarSubMargins();
  resetForCurrentMovie();
  pushSubText(true);
  startPolling();
});

event.on("mpv.sub-text.changed", () => pushSubText(false));
event.on("mpv.secondary-sub-text.changed", () => pushSubText(false));
event.on("mpv.sid.changed", () => {
  lastTrackInspectTs = 0;
  inspectSubTracks(true);
  sendStudioState();
  pushSubText(true);
});
event.on("mpv.secondary-sid.changed", () => {
  lastTrackInspectTs = 0;
  inspectSubTracks(true);
  sendStudioState();
  pushSubText(true);
});

event.on("iina.window-will-close", () => {
  pgsOcrRunning = false;
  stopPgsOcrPolling();
  stopFullJobPolling();
  movieGenId += 1;
  if (pollTimer !== null) {
    clearInterval(pollTimer);
    pollTimer = null;
  }
});

if (core.window && core.window.loaded) {
  initOverlay();
}
