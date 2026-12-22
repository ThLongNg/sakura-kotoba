(() => {
  const JP_REGEX = /[\u3040-\u309F\u30A0-\u30FF\u4E00-\u9FFF]/;
  let hostEl = null;
  let shadow = null;
  let cardEl = null;
  let currentData = null;

  function ensurePopup() {
    if (hostEl) return;
    hostEl = document.createElement("div");
    hostEl.id = "sakura-kotoba-ext-root";
    hostEl.style.all = "initial";
    hostEl.style.position = "fixed";
    hostEl.style.zIndex = "2147483647";
    hostEl.style.pointerEvents = "none";
    hostEl.style.top = "0";
    hostEl.style.left = "0";
    document.documentElement.appendChild(hostEl);

    shadow = hostEl.attachShadow({ mode: "open" });
    shadow.innerHTML = `
      <style>
        .sk-card {
          position: fixed;
          display: none;
          pointer-events: auto;
          min-width: 240px;
          max-width: 340px;
          padding: 14px 16px;
          border-radius: 20px;
          font-family: -apple-system, BlinkMacSystemFont, "Hiragino Sans", sans-serif;
          color: #381d2b;
          background: linear-gradient(145deg, rgba(255, 245, 250, 0.88), rgba(255, 226, 239, 0.78));
          backdrop-filter: blur(22px) saturate(180%);
          -webkit-backdrop-filter: blur(22px) saturate(180%);
          border: 1px solid rgba(255, 255, 255, 0.9);
          box-shadow:
            0 18px 36px -14px rgba(196, 86, 138, 0.38),
            inset 0 1.5px 1px rgba(255, 255, 255, 0.95);
        }
        .sk-top { display: flex; justify-content: space-between; align-items: baseline; gap: 8px; }
        .sk-word { font-size: 20px; font-weight: 800; color: #381d2b; }
        .sk-read { font-size: 13px; font-weight: 600; color: #cf3d7a; }
        .sk-mean { margin-top: 6px; font-size: 13.5px; line-height: 1.45; color: #472536; }
        .sk-foot { margin-top: 10px; display: flex; align-items: center; justify-content: space-between; gap: 8px; }
        .sk-topic {
          font-size: 11px; font-weight: 700; padding: 3px 9px; border-radius: 999px;
          background: rgba(232, 92, 148, 0.14); color: #cf3d7a;
        }
        .sk-btn {
          border: 1px solid rgba(255, 255, 255, 0.7);
          background: linear-gradient(135deg, #f47ab0, #e45290);
          color: #fff; font-size: 11.5px; font-weight: 700;
          padding: 5px 11px; border-radius: 999px; cursor: pointer;
        }
        .sk-btn.saved {
          background: rgba(255, 255, 255, 0.75);
          color: #cf3d7a;
        }
      </style>
      <div class="sk-card" id="sk-card">
        <div class="sk-top">
          <span class="sk-word" id="sk-word"></span>
          <span class="sk-read" id="sk-read"></span>
        </div>
        <div class="sk-mean" id="sk-mean"></div>
        <div class="sk-foot">
          <span class="sk-topic" id="sk-topic">🌸 Sakura Kotoba</span>
          <button class="sk-btn" id="sk-save">Lưu thẻ</button>
        </div>
      </div>
    `;
    cardEl = shadow.getElementById("sk-card");
    shadow.getElementById("sk-save").addEventListener("click", () => {
      if (!currentData) return;
      const btn = shadow.getElementById("sk-save");
      btn.textContent = "Đang lưu...";
      chrome.runtime.sendMessage(
        { type: "SAVE_WORD", payload: currentData },
        (res) => {
          if (res && res.ok) {
            btn.textContent = "✓ Đã lưu";
            btn.classList.add("saved");
          } else {
            btn.textContent = (res && res.error) ? "Cần đăng nhập" : "Lỗi kết nối";
          }
        }
      );
    });
  }

  function hidePopup() {
    if (cardEl) cardEl.style.display = "none";
  }

  function extractSentence(selection) {
    try {
      const text = selection.anchorNode && selection.anchorNode.textContent;
      if (!text) return "";
      const cleaned = text.replace(/\s+/g, " ").trim();
      return cleaned.slice(0, 140);
    } catch (_) {
      return "";
    }
  }

  document.addEventListener("mouseup", (e) => {
    if (hostEl && e.composedPath().includes(hostEl)) return;
    const sel = window.getSelection();
    const raw = (sel ? sel.toString() : "").trim();
    if (!raw || raw.length > 22 || !JP_REGEX.test(raw)) {
      hidePopup();
      return;
    }

    ensurePopup();
    const x = Math.min(Math.max(e.clientX + 10, 12), window.innerWidth - 360);
    const y = Math.min(Math.max(e.clientY + 14, 12), window.innerHeight - 170);
    cardEl.style.left = `${x}px`;
    cardEl.style.top = `${y}px`;
    cardEl.style.display = "block";

    const wordEl = shadow.getElementById("sk-word");
    const readEl = shadow.getElementById("sk-read");
    const meanEl = shadow.getElementById("sk-mean");
    const topicEl = shadow.getElementById("sk-topic");
    const saveBtn = shadow.getElementById("sk-save");

    wordEl.textContent = raw;
    readEl.textContent = "";
    meanEl.textContent = "Đang tra cứu...";
    topicEl.textContent = "🌸 Sakura Kotoba";
    saveBtn.textContent = "Lưu thẻ";
    saveBtn.classList.remove("saved");

    const contextSentence = extractSentence(sel);

    chrome.runtime.sendMessage(
      {
        type: "LOOKUP_AND_OPTIONAL_SAVE",
        word: raw,
        sourceTitle: document.title || location.hostname,
        sourceUrl: location.href,
        contextSentence,
      },
      (res) => {
        if (!res || !res.ok) {
          meanEl.textContent = (res && res.error) || "Không kết nối được Cloudflare";
          return;
        }
        const info = res.info || {};
        const dictWord = info.word || raw;
        wordEl.textContent = dictWord !== raw ? `${dictWord} (${raw})` : dictWord;
        readEl.textContent = info.reading || "";
        meanEl.textContent = info.meaning || "Không tìm thấy nghĩa";
        topicEl.textContent = `🌸 ${info.topic || "Khác"}`;
        currentData = {
          word: dictWord,
          reading: info.reading || "",
          meaning: info.meaning || "",
          meaning_en: info.meaning_en || "",
          pos: info.pos || "",
          jlpt: info.jlpt || "",
          topic: info.topic || "",
          already_normalized: true,
          source: "web",
          source_title: document.title || location.hostname,
          source_url: location.href,
          context_sentence: contextSentence,
        };
        if (res.saved) {
          saveBtn.textContent = "✓ Đã tự lưu";
          saveBtn.classList.add("saved");
        }
      }
    );
  });

  document.addEventListener("mousedown", (e) => {
    if (hostEl && !e.composedPath().includes(hostEl)) {
      hidePopup();
    }
  });
})();
