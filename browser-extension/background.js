const CLOUD_API = "https://sakura-kotoba.longnguyenthanh0710.workers.dev";

async function getSession() {
  return new Promise((resolve) => {
    chrome.storage.local.get({ cloudToken: "", cloudEmail: "", autoSave: false }, resolve);
  });
}

chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg.type === "AUTH_STATUS") {
    getSession().then((s) => sendResponse({ ok: true, ...s }));
    return true;
  }

  if (msg.type === "AUTH_LOGIN" || msg.type === "AUTH_REGISTER") {
    const ep = msg.type === "AUTH_REGISTER" ? "/api/auth/register" : "/api/auth/login";
    fetch(`${CLOUD_API}${ep}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email: msg.email, password: msg.password }),
    })
      .then((r) => r.json())
      .then((data) => {
        if (!data.ok) {
          sendResponse({ ok: false, error: data.error || "Đăng nhập thất bại" });
          return;
        }
        chrome.storage.local.set(
          { cloudToken: data.token, cloudEmail: data.user?.email || msg.email },
          () => sendResponse({ ok: true, email: data.user?.email || msg.email })
        );
      })
      .catch(() => sendResponse({ ok: false, error: "Không kết nối được Cloudflare" }));
    return true;
  }

  if (msg.type === "AUTH_LOGOUT") {
    chrome.storage.local.set({ cloudToken: "", cloudEmail: "" }, () => sendResponse({ ok: true }));
    return true;
  }

  if (msg.type === "SET_AUTO_SAVE") {
    chrome.storage.local.set({ autoSave: !!msg.autoSave }, () => sendResponse({ ok: true }));
    return true;
  }

  if (msg.type === "LOOKUP_AND_OPTIONAL_SAVE") {
    (async () => {
      try {
        const session = await getSession();
        const lookupRes = await fetch(
          `${CLOUD_API}/api/lookup?word=${encodeURIComponent(msg.word)}`
        );
        const info = await lookupRes.json();

        let saved = false;
        if (session.autoSave && session.cloudToken && info && info.word) {
          const saveRes = await fetch(`${CLOUD_API}/api/words`, {
            method: "POST",
            headers: {
              "Content-Type": "application/json",
              Authorization: `Bearer ${session.cloudToken}`,
            },
            body: JSON.stringify({
              word: info.word,
              reading: info.reading || "",
              meaning: info.meaning || "",
              meaning_en: info.meaning_en || "",
              pos: info.pos || "",
              jlpt: info.jlpt || "",
              topic: info.topic || "",
              source: "web",
              source_title: msg.sourceTitle || "",
              source_url: msg.sourceUrl || "",
              context_sentence: msg.contextSentence || "",
            }),
          });
          saved = saveRes.ok;
        }

        sendResponse({ ok: true, info, saved, loggedIn: Boolean(session.cloudToken) });
      } catch (_) {
        sendResponse({ ok: false, error: "Không kết nối được Cloudflare" });
      }
    })();
    return true;
  }

  if (msg.type === "SAVE_WORD") {
    (async () => {
      const session = await getSession();
      if (!session.cloudToken) {
        sendResponse({ ok: false, error: "Bấm icon 🌸 trên Chrome để đăng nhập" });
        return;
      }
      try {
        const r = await fetch(`${CLOUD_API}/api/words`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${session.cloudToken}`,
          },
          body: JSON.stringify(msg.payload),
        });
        const data = await r.json();
        sendResponse({ ok: r.ok && data.ok, error: data.error });
      } catch (_) {
        sendResponse({ ok: false, error: "Lỗi mạng" });
      }
    })();
    return true;
  }
});
