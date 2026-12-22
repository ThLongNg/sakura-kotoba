const TOPIC_ICONS = {
  "Cảm xúc & Tâm trạng": "🌸",
  "Giao tiếp & Đời sống": "💬",
  "Học tập & Công việc": "📚",
  "Ẩm thực & Ăn uống": "🍡",
  "Thời gian & Tự nhiên": "🌤️",
  "Di chuyển & Địa điểm": "🚃",
  "Hành động & Miêu tả": "✨",
  "Khác": "🎀",
};

const state = {
  view: "library",
  words: [],
  stats: null,
  search: "",
  source: "all",
  topic: "all",
  movie: "all",
  starredOnly: false,
  fcDeck: [],
  fcIndex: 0,
  fcFlipped: false,
  fcMode: "due",
  fcTopic: "all",
  fcMovie: "all",
  fcDate: "all",
  subMovies: [],
  subMovieId: "",
  subDetail: null,
  subSearch: "",
  subJobRunning: false,
  subJobTimer: null,
};

const $ = (sel) => document.querySelector(sel);
const $$ = (sel) => Array.from(document.querySelectorAll(sel));

function showToast(msg) {
  const el = $("#toast");
  el.textContent = msg;
  el.classList.add("show");
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => el.classList.remove("show"), 2200);
}

function escapeHtml(str = "") {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

let currentAudio = null;

async function speakJapanese(text, reading = "") {
  if (!text) return;
  try {
    if (currentAudio) {
      currentAudio.pause();
      currentAudio = null;
    }
    const url = `/api/tts?text=${encodeURIComponent(text)}${reading ? `&kana=${encodeURIComponent(reading)}` : ""}`;
    const res = await fetch(url);
    if (!res.ok) throw new Error("tts failed");
    const src = res.headers.get("X-TTS-Source") || "";
    const blob = await res.blob();
    const objUrl = URL.createObjectURL(blob);
    const audio = new Audio(objUrl);
    // Natural studio JapanesePod101 plays at 1.0x; fallback Google TTS plays crisper at 1.18x
    audio.playbackRate = src === "jpod101" ? 1.0 : 1.18;
    audio.onended = () => URL.revokeObjectURL(objUrl);
    currentAudio = audio;
    await audio.play();
  } catch (_) {
    if ("speechSynthesis" in window) {
      window.speechSynthesis.cancel();
      const utter = new SpeechSynthesisUtterance(text);
      utter.lang = "ja-JP";
      utter.rate = 1.05;
      window.speechSynthesis.speak(utter);
    }
  }
}

function formatDateLabel(isoDate) {
  if (!isoDate) return "";
  const now = new Date();
  const today = now.toISOString().slice(0, 10);
  const yesterday = new Date(now.getTime() - 86400000).toISOString().slice(0, 10);
  const [y, m, d] = isoDate.split("-");
  if (isoDate === today) return "Hôm nay";
  if (isoDate === yesterday) return "Hôm qua";
  return `${d}/${m}/${y}`;
}

function shortDate(isoDate) {
  if (!isoDate) return "";
  const [, m, d] = isoDate.split("-");
  return `${d}/${m}`;
}

function cleanMovieName(title = "") {
  return title.replace(/\.(mkv|mp4|avi|mov|webm|m4v)$/i, "").trim();
}

function cleanMeaning(meaning = "") {
  // Show clean Vietnamese primary meaning, keeping English compact if needed
  const m = meaning.trim();
  const idx = m.indexOf(" (");
  if (idx > 0 && m.endsWith(")")) {
    const vi = m.slice(0, idx).trim();
    if (vi) return vi;
  }
  return m || "Chưa có nghĩa";
}

async function api(path, options = {}) {
  const res = await fetch(path, {
    headers: { "Content-Type": "application/json" },
    ...options,
  });
  return res.json();
}

async function refreshAll() {
  const [stats, wordsRes, cloudStatus] = await Promise.all([
    api("/api/stats"),
    api("/api/words"),
    api("/api/cloud/status"),
  ]);
  state.stats = stats;
  state.words = wordsRes.words || [];
  updateNavCounts();
  updateCloudUI(cloudStatus);
  populateSelects();
  renderCurrentView();
}

function updateCloudUI(status) {
  if (!status) return;
  const loggedOut = $("#cloud-logged-out");
  const loggedIn = $("#cloud-logged-in");
  const navBtn = $("#nav-cloud-btn");
  if (status.loggedIn) {
    if (loggedOut) loggedOut.style.display = "none";
    if (loggedIn) loggedIn.style.display = "block";
    if ($("#cloud-user-email")) $("#cloud-user-email").textContent = status.email;
    if ($("#cloud-last-sync")) {
      $("#cloud-last-sync").textContent = status.lastSyncedAt
        ? `Đồng bộ gần nhất: ${status.lastSyncedAt.replace("T", " ").slice(0, 19)}`
        : "Sẵn sàng đồng bộ tự động";
    }
    if (navBtn) navBtn.textContent = `☁️ ${status.email.split("@")[0]}`;
  } else {
    if (loggedOut) loggedOut.style.display = "block";
    if (loggedIn) loggedIn.style.display = "none";
    if (navBtn) navBtn.textContent = "☁️ Đồng bộ & Kết nối";
  }
}

function updateNavCounts() {
  const s = state.stats;
  if (!s) return;
  $("#nav-count-all").textContent = s.total;
  $("#nav-count-today").textContent = s.today;
  $("#nav-count-topics").textContent = (s.topics || []).length;
  $("#nav-count-due").textContent = s.due;
}

function populateSelects() {
  const s = state.stats;
  if (!s) return;
  const allTopics = s.allTopics || Object.keys(TOPIC_ICONS);

  const topicSelect = $("#topic-select");
  const prevTopic = topicSelect.value || "all";
  topicSelect.innerHTML =
    '<option value="all">Mọi chủ đề</option>' +
    allTopics.map((t) => `<option value="${escapeHtml(t)}">${escapeHtml(t)}</option>`).join("");
  topicSelect.value = prevTopic;

  $("#input-topic").innerHTML = allTopics
    .map((t) => `<option value="${escapeHtml(t)}">${escapeHtml(t)}</option>`)
    .join("");

  const fcTopic = $("#fc-topic-filter");
  const prevFcTopic = fcTopic.value || "all";
  fcTopic.innerHTML =
    '<option value="all">Mọi chủ đề</option>' +
    allTopics.map((t) => `<option value="${escapeHtml(t)}">${escapeHtml(t)}</option>`).join("");
  fcTopic.value = prevFcTopic;

  const fcDate = $("#fc-date-filter");
  const prevFcDate = fcDate.value || "all";
  fcDate.innerHTML =
    '<option value="all">Mọi ngày</option>' +
    (s.dates || [])
      .map((d) => `<option value="${escapeHtml(d.date)}">${formatDateLabel(d.date)} (${d.count})</option>`)
      .join("");
  fcDate.value = prevFcDate;

  const movieOptions =
    '<option value="all">Mọi phim</option>' +
    (s.movies || [])
      .map(
        (m) =>
          `<option value="${escapeHtml(m.title)}">${escapeHtml(cleanMovieName(m.title))} (${m.count})</option>`
      )
      .join("");

  const movieSelect = $("#movie-select");
  const prevMovie = movieSelect.value || "all";
  movieSelect.innerHTML = movieOptions;
  movieSelect.value = prevMovie;

  const fcMovie = $("#fc-movie-filter");
  const prevFcMovie = fcMovie.value || "all";
  fcMovie.innerHTML = movieOptions;
  fcMovie.value = prevFcMovie;

  if (s.lanUrl && $("#lan-url")) {
    $("#lan-url").textContent = s.lanUrl;
  }
}

function getFilteredWords() {
  const q = state.search.trim().toLowerCase();
  return state.words.filter((w) => {
    if (state.source !== "all" && w.source !== state.source) return false;
    if (state.topic !== "all" && w.topic !== state.topic) return false;
    if (state.movie !== "all" && w.source_title !== state.movie) return false;
    if (state.starredOnly && !w.starred) return false;
    if (q) {
      const hay = `${w.word} ${w.reading} ${w.meaning} ${w.context_sentence} ${w.topic} ${w.source_title}`.toLowerCase();
      if (!hay.includes(q)) return false;
    }
    return true;
  });
}

function renderWordCard(w) {
  const srcIcon = w.source === "iina" ? "🎬" : w.source === "web" ? "🌐" : "✍️";
  const movieLabel =
    w.source === "iina" && w.source_title
      ? `${cleanMovieName(w.source_title).slice(0, 22)}${cleanMovieName(w.source_title).length > 22 ? "…" : ""} · `
      : "";
  return `
    <article class="word-card glass-panel" data-id="${w.id}">
      <div class="wc-top">
        <div>
          <span class="wc-reading">${escapeHtml(w.reading || "")}</span>
          <div class="wc-word">${escapeHtml(w.word)}</div>
        </div>
        <div class="wc-actions">
          <button class="icon-btn btn-speak" data-word="${escapeHtml(w.word)}" data-reading="${escapeHtml(w.reading || "")}" title="Phát âm">🔊</button>
          <button class="icon-btn btn-star ${w.starred ? "starred" : ""}" data-id="${w.id}" data-starred="${w.starred ? 1 : 0}" title="Yêu thích">★</button>
          <button class="icon-btn btn-delete" data-id="${w.id}" title="Xóa">✕</button>
        </div>
      </div>

      <div class="wc-meaning" title="${escapeHtml(w.meaning || "")}">${escapeHtml(cleanMeaning(w.meaning))}</div>

      ${w.context_sentence ? `<div class="wc-context">“${escapeHtml(w.context_sentence)}”</div>` : ""}

      <div class="wc-meta">
        <span class="tag-pill">${escapeHtml(w.topic || "Khác")}</span>
        <span title="${escapeHtml(w.source_title || "")}">${srcIcon} ${escapeHtml(movieLabel)}${shortDate(w.created_date)}</span>
      </div>
    </article>
  `;
}

function bindCardActions(container) {
  container.querySelectorAll(".btn-speak").forEach((btn) => {
    btn.addEventListener("click", () => speakJapanese(btn.dataset.word, btn.dataset.reading || ""));
  });

  container.querySelectorAll(".btn-star").forEach((btn) => {
    btn.addEventListener("click", async () => {
      const id = Number(btn.dataset.id);
      const next = btn.dataset.starred === "1" ? 0 : 1;
      await api(`/api/words/${id}`, {
        method: "PATCH",
        body: JSON.stringify({ starred: next }),
      });
      await refreshAll();
    });
  });

  container.querySelectorAll(".btn-delete").forEach((btn) => {
    btn.addEventListener("click", async () => {
      await api(`/api/words/${Number(btn.dataset.id)}`, { method: "DELETE" });
      showToast("Đã xóa từ");
      await refreshAll();
    });
  });
}

function renderLibrary() {
  const grid = $("#word-grid");
  const list = getFilteredWords();
  if (!list.length) {
    grid.innerHTML = `
      <div class="empty-state glass-panel">
        <h3>Chưa có từ vựng nào</h3>
        <p>Tra từ trên IINA hoặc trình duyệt, hoặc thêm từ mới để bắt đầu.</p>
        <button class="liquid-btn primary" id="btn-empty-seed">🌸 Nạp từ mẫu</button>
      </div>
    `;
    const btn = $("#btn-empty-seed");
    if (btn) btn.addEventListener("click", seedDemoData);
    return;
  }
  grid.innerHTML = list.map(renderWordCard).join("");
  bindCardActions(grid);
}

function renderTimeline() {
  const container = $("#timeline-list");
  const list = state.words;
  if (!list.length) {
    container.innerHTML = `<div class="empty-state glass-panel"><h3>Chưa có nhật ký theo ngày</h3></div>`;
    return;
  }

  const grouped = new Map();
  for (const w of list) {
    const key = w.created_date || "Khác";
    if (!grouped.has(key)) grouped.set(key, []);
    grouped.get(key).push(w);
  }

  container.innerHTML = Array.from(grouped.entries())
    .map(
      ([dateKey, items]) => `
      <div class="day-group">
        <div class="day-header">
          <div class="day-title">
            <h3>${formatDateLabel(dateKey)}</h3>
            <span class="tag-pill">${items.length} từ</span>
          </div>
          <button class="liquid-btn soft small btn-study-day" data-date="${escapeHtml(dateKey)}">Ôn ngày này</button>
        </div>
        <div class="word-grid">${items.map(renderWordCard).join("")}</div>
      </div>
    `
    )
    .join("");

  bindCardActions(container);
  container.querySelectorAll(".btn-study-day").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.fcMode = "all";
      state.fcTopic = "all";
      state.fcDate = btn.dataset.date;
      $("#fc-deck-mode").value = "all";
      $("#fc-topic-filter").value = "all";
      $("#fc-date-filter").value = btn.dataset.date;
      switchView("flashcards");
    });
  });
}

function renderTopics() {
  const grid = $("#topic-grid");
  const byTopic = new Map();
  for (const w of state.words) {
    const t = w.topic || "Khác";
    if (!byTopic.has(t)) byTopic.set(t, []);
    byTopic.get(t).push(w);
  }

  const allTopics = (state.stats && state.stats.allTopics) || Object.keys(TOPIC_ICONS);
  const populated = allTopics.filter((t) => (byTopic.get(t) || []).length > 0);
  const listToRender = populated.length ? populated : allTopics;

  grid.innerHTML = listToRender
    .map((topic) => {
      const items = byTopic.get(topic) || [];
      const previews = items
        .slice(0, 5)
        .map((i) => `<span class="preview-chip">${escapeHtml(i.word)}</span>`)
        .join("");

      return `
        <div class="topic-card glass-panel">
          <div class="topic-head">
            <div class="topic-name">
              <span>${TOPIC_ICONS[topic] || "🎀"}</span>
              <span>${escapeHtml(topic)}</span>
            </div>
            <span class="tag-pill">${items.length}</span>
          </div>
          <div class="topic-previews">${previews || '<span class="preview-chip">Trống</span>'}</div>
          <div class="topic-actions">
            <button class="liquid-btn ghost small btn-view-topic" data-topic="${escapeHtml(topic)}">Xem</button>
            <button class="liquid-btn primary small btn-study-topic" data-topic="${escapeHtml(topic)}" ${
              items.length ? "" : "disabled"
            }>Học thẻ</button>
          </div>
        </div>
      `;
    })
    .join("");

  grid.querySelectorAll(".btn-view-topic").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.topic = btn.dataset.topic;
      $("#topic-select").value = state.topic;
      switchView("library");
    });
  });

  grid.querySelectorAll(".btn-study-topic").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.fcMode = "all";
      state.fcTopic = btn.dataset.topic;
      state.fcDate = "all";
      $("#fc-deck-mode").value = "all";
      $("#fc-topic-filter").value = btn.dataset.topic;
      $("#fc-date-filter").value = "all";
      switchView("flashcards");
    });
  });
}

function buildFlashcardDeck() {
  const today = new Date().toISOString().slice(0, 10);
  state.fcDeck = state.words.filter((w) => {
    if (state.fcTopic !== "all" && w.topic !== state.fcTopic) return false;
    if (state.fcMovie !== "all" && w.source_title !== state.fcMovie) return false;
    if (state.fcDate !== "all" && w.created_date !== state.fcDate) return false;
    if (state.fcMode === "due") return !w.next_review_at || w.next_review_at <= today;
    if (state.fcMode === "starred") return !!w.starred;
    if (state.fcMode === "iina") return w.source === "iina";
    if (state.fcMode === "web") return w.source === "web";
    return true;
  });
  state.fcIndex = 0;
  state.fcFlipped = false;
  renderFlashcard();
}

function renderFlashcard() {
  const scene = $("#flashcard-scene");
  const ratingRow = $("#fc-rating-row");
  $("#flashcard").classList.remove("flipped");
  state.fcFlipped = false;

  const total = state.fcDeck.length;
  if (!total) {
    $("#fc-progress-text").textContent = "Xong!";
    $("#fc-progress-fill").style.width = "100%";
    scene.style.display = "none";
    ratingRow.style.display = "none";
    let emptyBox = $("#fc-empty-msg");
    if (!emptyBox) {
      emptyBox = document.createElement("div");
      emptyBox.id = "fc-empty-msg";
      emptyBox.className = "empty-state glass-panel";
      $("#fc-stage").appendChild(emptyBox);
    }
    emptyBox.style.display = "flex";
    emptyBox.innerHTML = `
      <h3>Đã hoàn thành bộ thẻ 🌸</h3>
      <button class="liquid-btn primary" id="btn-fc-all">Ôn tất cả từ</button>
    `;
    $("#btn-fc-all").addEventListener("click", () => {
      state.fcMode = "all";
      $("#fc-deck-mode").value = "all";
      buildFlashcardDeck();
    });
    return;
  }

  const emptyBox = $("#fc-empty-msg");
  if (emptyBox) emptyBox.style.display = "none";
  scene.style.display = "block";
  ratingRow.style.display = "grid";

  const idx = Math.min(state.fcIndex, total - 1);
  const w = state.fcDeck[idx];
  $("#fc-progress-text").textContent = `${idx + 1} / ${total}`;
  $("#fc-progress-fill").style.width = `${Math.round(((idx + 1) / total) * 100)}%`;

  const showFuri = $("#fc-show-furigana").checked;
  $("#fc-front-topic").textContent = w.topic || "";
  $("#fc-front-reading").textContent = showFuri ? w.reading || "" : "";
  $("#fc-front-word").textContent = w.word;

  $("#fc-back-topic").textContent = w.topic || "";
  $("#fc-back-word").textContent = w.word;
  $("#fc-back-reading").textContent = w.reading || "";
  $("#fc-back-meaning").textContent = cleanMeaning(w.meaning);
  $("#fc-back-context").textContent = w.context_sentence ? `“${w.context_sentence}”` : "";
}

async function rateCurrentCard(quality) {
  if (!state.fcDeck.length) return;
  const w = state.fcDeck[state.fcIndex];
  await api(`/api/words/${w.id}/review`, {
    method: "POST",
    body: JSON.stringify({ quality }),
  });

  if (quality === 1) state.fcDeck.push(w);
  state.fcDeck.splice(state.fcIndex, 1);
  if (state.fcIndex >= state.fcDeck.length) state.fcIndex = 0;
  renderFlashcard();

  const [stats, wordsRes] = await Promise.all([api("/api/stats"), api("/api/words")]);
  state.stats = stats;
  state.words = wordsRes.words || [];
  updateNavCounts();
}

function renderCurrentView() {
  if (state.view === "library") renderLibrary();
  else if (state.view === "dates") renderTimeline();
  else if (state.view === "topics") renderTopics();
  else if (state.view === "flashcards") buildFlashcardDeck();
  else if (state.view === "subtitles") loadSubtitlesView();
}

function fmtSubClock(sec) {
  const s = Math.max(0, Math.floor(Number(sec || 0)));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const r = s % 60;
  if (h > 0) return `${h}:${String(m).padStart(2, "0")}:${String(r).padStart(2, "0")}`;
  return `${String(m).padStart(2, "0")}:${String(r).padStart(2, "0")}`;
}

async function fetchSubtitleMovies() {
  try {
    const res = await api("/api/subtitles");
    state.subMovies = res.movies || [];
    const badge = $("#nav-count-subs");
    if (badge) badge.textContent = state.subMovies.length;
  } catch (_) {}
}

async function loadSubtitlesView() {
  await fetchSubtitleMovies();
  const sel = $("#sub-movie-select");
  if (!sel) return;
  if (!state.subMovies.length) {
    sel.innerHTML = `<option value="">Chưa có phim nào (bật ✨ AI Phụ đề trên IINA)</option>`;
    state.subMovieId = "";
    state.subDetail = null;
    renderSubtitleRows();
    return;
  }
  if (!state.subMovieId || !state.subMovies.some((m) => m.id === state.subMovieId)) {
    state.subMovieId = state.subMovies[0].id;
  }
  sel.innerHTML = state.subMovies
    .map((m) => `<option value="${escapeHtml(m.id)}">${escapeHtml(cleanMovieName(m.movie_name))}</option>`)
    .join("");
  sel.value = state.subMovieId;
  await loadSubtitleDetail(state.subMovieId);
}

async function pollSubtitleJob() {
  const btn = $("#btn-full-movie-job");
  const hint = $("#sub-meta-hint");
  if (!state.subMovieId || !btn) return;
  try {
    const res = await api(`/api/subtitles/${encodeURIComponent(state.subMovieId)}/job`);
    const running = Boolean(res.running);
    const job = res.job || {};
    state.subJobRunning = running;
    if (running) {
      const pct = Number(job.percent || 0);
      if (job.stage === "translate" && job.total_batches) {
        btn.textContent = `⏹ Dịch LLM ${job.translated_batches}/${job.total_batches} (${pct}%)`;
      } else if (job.total_chunks) {
        btn.textContent = `⏹ Nghe ${job.done_chunks}/${job.total_chunks} (${pct}%)`;
      } else {
        btn.textContent = `⏹ Đang chạy (${pct}%)`;
      }
      if (hint) hint.textContent = `Đang tự động nghe & dịch chuẩn cả phim ở nền (${pct}%)...`;
    } else {
      btn.textContent = job.finished ? "✓ Dịch lại cả phim" : "✨ Dịch cả phim";
      if (state.subJobTimer) {
        clearInterval(state.subJobTimer);
        state.subJobTimer = null;
      }
    }
  } catch (_) {}
}

async function loadSubtitleDetail(movieId) {
  if (!movieId) return;
  try {
    const detail = await api(`/api/subtitles/${encodeURIComponent(movieId)}`);
    state.subDetail = detail;
    renderSubtitleRows();
    await pollSubtitleJob();
    if (state.subJobRunning && !state.subJobTimer) {
      state.subJobTimer = setInterval(pollSubtitleJob, 3000);
    }
  } catch (_) {
    showToast("Không tải được phụ đề phim");
  }
}

function renderSubtitleRows() {
  const listEl = $("#sub-list");
  const hintEl = $("#sub-meta-hint");
  const badgeEl = $("#sub-custom-badge");
  const nameEl = $("#sub-custom-name");
  const offEl = $("#sub-offset-val");
  const dlVi = $("#btn-dl-vi-srt");
  const dlJa = $("#btn-dl-ja-srt");
  if (!listEl) return;

  const d = state.subDetail;
  if (!d) {
    if (badgeEl) badgeEl.style.display = "none";
    if (offEl) offEl.textContent = "0.0s";
    if (hintEl) hintEl.textContent = "Mở phim trên IINA và bật ✨ AI Phụ đề Nhật trước";
    listEl.innerHTML = `<div class="empty-state glass-panel"><h3>Chưa có phụ đề phim nào</h3><p>Bật nút <strong>✨ AI Phụ đề Nhật</strong> trên IINA, phim sẽ tự hiện ở đây để bạn nạp file <code>.srt</code> Vietsub hoặc chỉnh sửa trực tiếp.</p></div>`;
    return;
  }

  const offset = Number(d.vi_offset || 0);
  if (offEl) offEl.textContent = `${offset > 0 ? "+" : ""}${offset.toFixed(1)}s`;
  if (dlVi) dlVi.href = `/api/subtitles/${encodeURIComponent(d.id)}/download?lang=vi`;
  if (dlJa) dlJa.href = `/api/subtitles/${encodeURIComponent(d.id)}/download?lang=ja`;

  const customSegs = Array.isArray(d.custom_vi_segments) ? d.custom_vi_segments : [];
  const hasCustom = customSegs.length > 0;
  if (badgeEl && nameEl) {
    badgeEl.style.display = hasCustom ? "inline-flex" : "none";
    nameEl.textContent = `✓ ${d.custom_vi_name || "Vietsub.srt"} (${customSegs.length})`;
  }

  const q = (state.subSearch || "").trim().toLowerCase();
  if (hasCustom) {
    const filtered = customSegs
      .map((s, idx) => ({ ...s, idx }))
      .filter((s) => !q || (s.text || "").toLowerCase().includes(q));
    if (hintEl) hintEl.textContent = `Đang dùng file .srt Vietsub (${filtered.length}/${customSegs.length} dòng) • tự đồng bộ IINA`;
    const slice = filtered.slice(0, 220);
    listEl.innerHTML = slice
      .map((s) => {
        const adj = Math.max(0, Number(s.start || 0) + offset);
        return `
          <div class="sub-row glass-panel" data-mode="custom" data-idx="${s.idx}">
            <div class="sub-time">${fmtSubClock(adj)}</div>
            <div class="sub-texts">
              <input type="text" class="sub-vi-input" value="${escapeHtml(s.text || "")}" />
            </div>
            <button class="sub-save-btn">Lưu</button>
          </div>
        `;
      })
      .join("");
    if (filtered.length > 220) {
      listEl.innerHTML += `<div class="sub-meta-hint" style="text-align:center;padding:8px">Đang hiện 220/${filtered.length} dòng — dùng ô tìm kiếm ở trên để lọc nhanh dòng cần sửa.</div>`;
    }
  } else {
    const aiSegs = Array.isArray(d.segments) ? d.segments : [];
    const filtered = aiSegs.filter(
      (s) => !q || (s.text || "").toLowerCase().includes(q) || (s.vi || "").toLowerCase().includes(q)
    );
    if (hintEl) hintEl.textContent = `Vietsub AI tự dịch (${filtered.length} câu) — hoặc bấm Nạp file .srt Vietsub ở trên`;
    const slice = filtered.slice(0, 220);
    listEl.innerHTML = slice.length
      ? slice
          .map((s) => {
            const adj = Math.max(0, Number(s.start || 0) + offset);
            return `
              <div class="sub-row glass-panel" data-mode="ai" data-ck="${escapeHtml(s.chunk_key)}" data-si="${s.seg_idx}">
                <div class="sub-time">${fmtSubClock(adj)}</div>
                <div class="sub-texts">
                  <div class="sub-ja-line">${escapeHtml(s.text || "")}</div>
                  <input type="text" class="sub-vi-input" value="${escapeHtml(s.vi || "")}" placeholder="Nhập nghĩa tiếng Việt..." />
                </div>
                <button class="sub-save-btn">Lưu</button>
              </div>
            `;
          })
          .join("")
      : `<div class="empty-state glass-panel"><h3>Không có câu thoại khớp</h3><p>Thử xóa từ khóa tìm kiếm hoặc nạp file <code>.srt</code> Vietsub của bạn.</p></div>`;
  }

  listEl.querySelectorAll(".sub-row").forEach((row) => {
    const input = row.querySelector(".sub-vi-input");
    const saveBtn = row.querySelector(".sub-save-btn");
    const doSave = async () => {
      if (!state.subDetail) return;
      const val = input.value.trim();
      const payload =
        row.dataset.mode === "custom"
          ? { custom_index: Number(row.dataset.idx), text: val }
          : { chunk_key: row.dataset.ck, seg_idx: Number(row.dataset.si), vi: val };
      const res = await api(`/api/subtitles/${encodeURIComponent(state.subDetail.id)}/update`, {
        method: "POST",
        body: JSON.stringify(payload),
      });
      if (res.ok) {
        if (row.dataset.mode === "custom") {
          state.subDetail.custom_vi_segments[Number(row.dataset.idx)].text = val;
        } else {
          const hit = (state.subDetail.segments || []).find(
            (x) => String(x.chunk_key) === row.dataset.ck && Number(x.seg_idx) === Number(row.dataset.si)
          );
          if (hit) hit.vi = val;
        }
        saveBtn.classList.remove("dirty");
        showToast("✓ Đã lưu & đồng bộ sang IINA");
      }
    };
    input.addEventListener("input", () => saveBtn.classList.add("dirty"));
    input.addEventListener("keydown", (e) => {
      if (e.key === "Enter") {
        e.preventDefault();
        doSave();
      }
    });
    saveBtn.addEventListener("click", doSave);
  });
}

function switchView(viewName) {
  state.view = viewName;
  $$(".nav-btn, .nav-sub-btn").forEach((b) => b.classList.toggle("active", b.dataset.view === viewName));
  $$(".view").forEach((v) => v.classList.toggle("active", v.id === `view-${viewName}`));
  renderCurrentView();
}

async function seedDemoData() {
  await api("/api/seed", { method: "POST" });
  showToast("Đã nạp từ mẫu 🌸");
  await refreshAll();
}

function openAddModal() {
  $("#input-word").value = "";
  $("#input-reading").value = "";
  $("#input-meaning").value = "";
  $("#input-context").value = "";
  $("#add-modal").classList.add("open");
  setTimeout(() => $("#input-word").focus(), 50);
}

function closeAddModal() {
  $("#add-modal").classList.remove("open");
}

function initEvents() {
  $$(".nav-btn, .nav-sub-btn").forEach((btn) => {
    btn.addEventListener("click", () => switchView(btn.dataset.view));
  });

  const searchInput = $("#search-input");
  const clearBtn = $("#btn-clear-search");
  searchInput.addEventListener("input", () => {
    state.search = searchInput.value;
    clearBtn.classList.toggle("visible", !!state.search);
    renderLibrary();
  });
  clearBtn.addEventListener("click", () => {
    searchInput.value = "";
    state.search = "";
    clearBtn.classList.remove("visible");
    renderLibrary();
  });

  $$("#source-filter .seg").forEach((btn) => {
    btn.addEventListener("click", () => {
      $$("#source-filter .seg").forEach((b) => b.classList.remove("active"));
      btn.classList.add("active");
      state.source = btn.dataset.source;
      renderLibrary();
    });
  });

  $("#topic-select").addEventListener("change", (e) => {
    state.topic = e.target.value;
    renderLibrary();
  });

  $("#movie-select").addEventListener("change", (e) => {
    state.movie = e.target.value;
    renderLibrary();
  });

  $("#btn-filter-starred").addEventListener("click", (e) => {
    state.starredOnly = !state.starredOnly;
    e.currentTarget.classList.toggle("active", state.starredOnly);
    renderLibrary();
  });

  $("#btn-open-add").addEventListener("click", openAddModal);
  $("#btn-close-modal").addEventListener("click", closeAddModal);
  $("#btn-cancel-modal").addEventListener("click", closeAddModal);

  $("#btn-auto-lookup").addEventListener("click", async () => {
    const word = $("#input-word").value.trim();
    if (!word) return;
    $("#btn-auto-lookup").textContent = "...";
    try {
      const res = await api(`/api/lookup?word=${encodeURIComponent(word)}`);
      if (res.word) $("#input-word").value = res.word;
      $("#input-reading").value = res.reading || "";
      $("#input-meaning").value = res.meaning || "";
      if (res.topic) $("#input-topic").value = res.topic;
    } finally {
      $("#btn-auto-lookup").textContent = "Tra";
    }
  });

  $("#btn-save-word").addEventListener("click", async () => {
    const word = $("#input-word").value.trim();
    if (!word) return;
    await api("/api/words", {
      method: "POST",
      body: JSON.stringify({
        word,
        reading: $("#input-reading").value.trim(),
        meaning: $("#input-meaning").value.trim(),
        topic: $("#input-topic").value,
        context_sentence: $("#input-context").value.trim(),
        source: "manual",
      }),
    });
    closeAddModal();
    showToast(`Đã lưu "${word}" 🌸`);
    await refreshAll();
  });

  $("#fc-deck-mode").addEventListener("change", (e) => {
    state.fcMode = e.target.value;
    buildFlashcardDeck();
  });
  $("#fc-topic-filter").addEventListener("change", (e) => {
    state.fcTopic = e.target.value;
    buildFlashcardDeck();
  });
  $("#fc-movie-filter").addEventListener("change", (e) => {
    state.fcMovie = e.target.value;
    buildFlashcardDeck();
  });
  $("#fc-date-filter").addEventListener("change", (e) => {
    state.fcDate = e.target.value;
    buildFlashcardDeck();
  });
  $("#fc-show-furigana").addEventListener("change", () => renderFlashcard());
  $("#fc-shuffle").addEventListener("click", () => {
    for (let i = state.fcDeck.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [state.fcDeck[i], state.fcDeck[j]] = [state.fcDeck[j], state.fcDeck[i]];
    }
    state.fcIndex = 0;
    renderFlashcard();
    showToast("Đã xáo trộn thẻ");
  });

  $("#flashcard-scene").addEventListener("click", (e) => {
    if (e.target.closest(".icon-btn")) return;
    state.fcFlipped = !state.fcFlipped;
    $("#flashcard").classList.toggle("flipped", state.fcFlipped);
  });

  $("#fc-speak-front").addEventListener("click", (e) => {
    e.stopPropagation();
    const cur = state.fcDeck[state.fcIndex];
    if (cur) speakJapanese(cur.word, cur.reading || "");
  });
  $("#fc-speak-back").addEventListener("click", (e) => {
    e.stopPropagation();
    const cur = state.fcDeck[state.fcIndex];
    if (cur) speakJapanese(cur.word, cur.reading || "");
  });

  $$(".rate-btn").forEach((btn) => {
    btn.addEventListener("click", () => rateCurrentCard(Number(btn.dataset.q)));
  });

  document.addEventListener("keydown", (e) => {
    if (state.view !== "flashcards" || $("#add-modal").classList.contains("open")) return;
    if (["INPUT", "TEXTAREA", "SELECT"].includes(document.activeElement.tagName)) return;
    if (e.code === "Space") {
      e.preventDefault();
      state.fcFlipped = !state.fcFlipped;
      $("#flashcard").classList.toggle("flipped", state.fcFlipped);
    } else if (["1", "2", "3", "4"].includes(e.key)) {
      rateCurrentCard(Number(e.key));
    }
  });

  $("#btn-copy-ext-path").addEventListener("click", async () => {
    await navigator.clipboard.writeText($("#ext-path").textContent.trim());
    showToast("Đã chép đường dẫn");
  });

  async function submitCloudAuth(endpoint) {
    const email = ($("#cloud-email")?.value || "").trim();
    const password = $("#cloud-password")?.value || "";
    if (!email || !password) {
      showToast("Nhập email và mật khẩu trước nhé");
      return;
    }
    showToast("Đang kết nối Cloudflare...");
    const res = await api(endpoint, {
      method: "POST",
      body: JSON.stringify({ email, password }),
    });
    if (!res.ok) {
      showToast(res.error || "Đăng nhập thất bại");
      return;
    }
    $("#cloud-password").value = "";
    showToast(`☁️ Đã đăng nhập & đồng bộ ${res.email}`);
    await refreshAll();
  }

  $("#btn-cloud-login")?.addEventListener("click", () => submitCloudAuth("/api/cloud/login"));
  $("#btn-cloud-register")?.addEventListener("click", () => submitCloudAuth("/api/cloud/register"));
  $("#btn-cloud-sync")?.addEventListener("click", async () => {
    showToast("Đang đồng bộ Cloudflare...");
    const res = await api("/api/cloud/sync", { method: "POST" });
    if (res.ok) {
      showToast(`☁️ Đã đồng bộ (${res.count} từ)`);
      await refreshAll();
    } else {
      showToast(res.error || "Lỗi đồng bộ");
    }
  });
  $("#btn-cloud-logout")?.addEventListener("click", async () => {
    await api("/api/cloud/logout", { method: "POST" });
    showToast("Đã đăng xuất tài khoản Cloud");
    await refreshAll();
  });

  // Subtitles & Vietsub SRT events
  $("#sub-movie-select")?.addEventListener("change", (e) => {
    state.subMovieId = e.target.value;
    loadSubtitleDetail(state.subMovieId);
  });

  $("#sub-search-input")?.addEventListener("input", (e) => {
    state.subSearch = e.target.value;
    renderSubtitleRows();
  });

  $("#btn-full-movie-job")?.addEventListener("click", async () => {
    if (!state.subMovieId) {
      showToast("Hãy chọn phim trước nhé");
      return;
    }
    const action = state.subJobRunning ? "stop" : "start";
    const res = await api(`/api/subtitles/${encodeURIComponent(state.subMovieId)}/job`, {
      method: "POST",
      body: JSON.stringify({ action }),
    });
    if (res.ok) {
      showToast(action === "start" ? "✨ Đã chạy dịch chuẩn cả phim ở nền!" : "Đã tạm dừng dịch cả phim");
      await pollSubtitleJob();
      if (action === "start" && !state.subJobTimer) {
        state.subJobTimer = setInterval(pollSubtitleJob, 3000);
      }
    } else {
      showToast(res.error || "Không khởi động được tiến trình");
    }
  });

  $("#btn-upload-vi-srt")?.addEventListener("click", () => {
    if (!state.subMovieId) {
      showToast("Hãy bật ✨ AI Phụ đề trên phim trong IINA trước nhé");
      return;
    }
    $("#sub-srt-file")?.click();
  });

  $("#sub-srt-file")?.addEventListener("change", async (e) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file || !state.subMovieId) return;
    const text = await file.text();
    const res = await api(`/api/subtitles/${encodeURIComponent(state.subMovieId)}/upload-vi-srt`, {
      method: "POST",
      body: JSON.stringify({ filename: file.name, content: text }),
    });
    if (res.ok) {
      showToast(`🌸 Đã nạp ${res.count} dòng Vietsub — tự đồng bộ sang IINA!`);
      await loadSubtitleDetail(state.subMovieId);
    } else {
      showToast(res.error || "Không đọc được file .srt");
    }
  });

  $("#btn-clear-vi-srt")?.addEventListener("click", async () => {
    if (!state.subMovieId) return;
    const res = await api(`/api/subtitles/${encodeURIComponent(state.subMovieId)}/clear-vi-srt`, {
      method: "POST",
      body: JSON.stringify({}),
    });
    if (res.ok) {
      showToast("Đã gỡ file .srt — quay lại dùng Vietsub AI");
      await loadSubtitleDetail(state.subMovieId);
    }
  });

  async function applyViOffset(nextOffset) {
    if (!state.subDetail) return;
    const rounded = Math.round(nextOffset * 10) / 10;
    state.subDetail.vi_offset = rounded;
    renderSubtitleRows();
    const res = await api(`/api/subtitles/${encodeURIComponent(state.subDetail.id)}/update`, {
      method: "POST",
      body: JSON.stringify({ vi_offset: rounded }),
    });
    if (res.ok) {
      showToast(`⏱ Lệch giờ Vietsub: ${rounded > 0 ? "+" : ""}${rounded.toFixed(1)}s (đã sync IINA)`);
    }
  }

  $$(".offset-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      if (!state.subDetail) return;
      const delta = Number(btn.dataset.delta || 0);
      applyViOffset(Number(state.subDetail.vi_offset || 0) + delta);
    });
  });

  $("#sub-offset-val")?.addEventListener("click", () => {
    if (!state.subDetail) return;
    applyViOffset(0);
  });

  fetchSubtitleMovies();

  setInterval(async () => {
    if ($("#add-modal").classList.contains("open")) return;
    try {
      const stats = await api("/api/stats");
      if (state.stats && (stats.total !== state.stats.total || stats.today !== state.stats.today)) {
        await refreshAll();
        showToast("🌸 Vừa thêm từ mới");
      }
    } catch (_) {}
  }, 4000);
}

initEvents();
refreshAll();
