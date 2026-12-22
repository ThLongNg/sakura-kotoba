import { WEB_HTML } from "./web_ui.js";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PATCH, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization, X-Prompt",
};

function jsonResponse(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", ...CORS_HEADERS, ...extraHeaders },
  });
}

function toHex(bytes) { return Array.from(new Uint8Array(bytes)).map((b) => b.toString(16).padStart(2, "0")).join(""); }
function fromHex(hex) { const bytes = new Uint8Array(hex.length / 2); for (let i = 0; i < bytes.length; i++) bytes[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16); return bytes; }
function timingSafeEqual(a, b) { if (a.length !== b.length) return false; let d = 0; for (let i = 0; i < a.length; i++) d |= a[i] ^ b[i]; return d === 0; }
async function sha256Hex(str) { return toHex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(str))); }
async function hashPassword(password, saltHex) {
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(password), "PBKDF2", false, ["deriveBits"]);
  return toHex(await crypto.subtle.deriveBits({ name: "PBKDF2", salt: fromHex(saltHex), iterations: 100000, hash: "SHA-256" }, key, 256));
}
async function createSession(env, userId) {
  const raw = new Uint8Array(32); crypto.getRandomValues(raw); const token = toHex(raw);
  const now = new Date(); const exp = new Date(now.getTime() + 180 * 86400000);
  await env.DB.prepare("INSERT INTO sessions (token_hash, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)").bind(await sha256Hex(token), userId, now.toISOString(), exp.toISOString()).run();
  return token;
}
async function authenticate(request, env) {
  const auth = request.headers.get("Authorization") || "";
  if (!auth.startsWith("Bearer ")) return null;
  const token = auth.slice(7).trim(); if (!token) return null;
  const row = await env.DB.prepare("SELECT u.id, u.email, s.expires_at FROM sessions s JOIN users u ON u.id = s.user_id WHERE s.token_hash = ?").bind(await sha256Hex(token)).first();
  if (!row || (row.expires_at && row.expires_at < new Date().toISOString())) return null;
  return { id: row.id, email: row.email };
}
async function readJson(request, maxBytes = 2 * 1024 * 1024) {
  if (Number(request.headers.get("Content-Length") || "0") > maxBytes) throw new Error("Payload too large");
  try { return await request.json(); } catch { return {}; }
}

function uint8ToBase64(bytes) {
  let binary = "";
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

const HALLUCINATION_PATTERNS = [
  /ご視聴ありがとう/,
  /チャンネル登録/,
  /高評価/,
  /字幕制作/,
  /字幕作成/,
  /翻訳[:：]/,
  /おつかれさまでした$/,
  /お疲れ様でした$/,
  /^ありがとうございました[。！!]?$/,
  /^ご覧いただきありがとう/,
  /^MBC|^KBS|^SBS|^NHK/,
  /Amara\.org/i,
  /^[\s♪♫・。、…!！?？]+$/,
];

function sanitizeJapaneseText(raw) {
  let text = String(raw || "").trim().replace(/\s+/g, " ");
  // Remove music/SFX tags
  text = text.replace(/[♪♫♬]+/g, "").replace(/[（(［\[]\s*(音楽|BGM|拍手|笑い|効果音)\s*[）)］\]]/g, "");
  // Remove Whisper-v3-turbo fullwidth "１" artifact between Japanese characters (e.g. "するの１いいね１")
  text = text.replace(/([\u3040-\u30FF\u4E00-\u9FFF。、！？])１(?=[\u3040-\u30FF\u4E00-\u9FFF\s]|$)/g, "$1 ");
  text = text.replace(/^１(?=[\u3040-\u30FF\u4E00-\u9FFF])/g, "");
  text = text.replace(/\s+/g, " ").trim();
  return text;
}

function cleanWhisperSegment(seg) {
  const text = sanitizeJapaneseText(seg?.text || "");
  if (!text) return null;
  const start = Number(seg?.start || 0);
  const end = Number(seg?.end || 0);
  if (end <= start || end - start < 0.12) return null;
  const noSpeech = Number(seg?.no_speech_prob ?? 0);
  const compRatio = Number(seg?.compression_ratio ?? 1);
  if (noSpeech > 0.72) return null;
  if (compRatio > 2.6) return null;
  if (HALLUCINATION_PATTERNS.some((re) => re.test(text))) {
    if (noSpeech > 0.35 || text.includes("視聴") || text.includes("チャンネル") || text.includes("字幕")) {
      return null;
    }
  }
  return {
    start: Math.round(start * 100) / 100,
    end: Math.round(end * 100) / 100,
    text,
  };
}

const JP_SEGMENTER =
  typeof Intl !== "undefined" && typeof Intl.Segmenter === "function"
    ? new Intl.Segmenter("ja-JP", { granularity: "word" })
    : null;

function segmentJaWords(text) {
  if (!text) return [];
  if (!JP_SEGMENTER) {
    return Array.from(text).map((ch, idx) => ({ segment: ch, index: idx, isWordLike: !/[\s。、！？!?]/.test(ch) }));
  }
  return Array.from(JP_SEGMENTER.segment(text));
}

function isSentenceEnderTail(str) {
  const s = String(str || "").trim();
  if (!s) return false;
  if (/[。！？!?…」』]$/.test(s)) return true;
  return /(ですか|ますか|でしょうか|でしょう|ました|ません|ですよ|ですね|ますね|ますよ|だよ|だね|かな|かしら|ください|願います|いたします|ございます|思います|んです|んだ|からね|だから|けど|けれど|のに)$/.test(s);
}

function isBadLineEnd(str) {
  const s = String(str || "").trim();
  if (!s) return false;
  return /[おごのをがはにでとへもや、,（(「『]$/.test(s);
}

function isBadLineStart(str) {
  const s = String(str || "").trim();
  if (!s) return false;
  if (/^[。、！？!?…」』）)]/.test(s)) return true;
  return /^(とでも|ですか|ますか|ました|ません|ます|です|ですよ|ですね|けど|けれど|のに|から|ので|って|て|で|を|が|は|に|へ|と|も|や|ね|よ|わ|な|の|こと|もの|とか|など)/.test(s);
}

function fuseFusesIntoSingleWord(tail, head) {
  if (!tail || !head) return false;
  const combined = tail + head;
  if (/^(お|ご)[\u4E00-\u9FFF]/.test(combined)) return true;
  if (/^す(いません|みません)/.test(combined)) return true;
  if (!JP_SEGMENTER) return false;
  const segs = Array.from(JP_SEGMENTER.segment(combined));
  if (!segs.length) return false;
  // True if the first linguistic word spans across the tail|head boundary!
  return segs[0].segment.length > tail.length;
}

function fixBoundaryBleedAcrossCues(cues) {
  if (!Array.isArray(cues) || cues.length < 2) return cues || [];
  const list = cues.map((c) => ({ ...c, text: String(c.text || "").trim() })).filter((c) => c.text);

  // Pass 1: Detect & pull forward 1-2 char boundary bleeds ("各所問題ないですか赤" | "坂です", "私は思いますや" | "っぱり...", "それはどなたからのお" | "腹...")
  for (let i = 0; i < list.length - 1; i++) {
    const prev = list[i];
    const next = list[i + 1];
    if (!prev.text || !next.text) continue;
    const gap = next.start - prev.end;
    const startsImpossible = /^[っッゃゅょャュョーぁぃぅぇぉァィゥェォ]/.test(next.text);
    if (gap > 4.5 && !startsImpossible) continue;

    let moved = false;
    for (const takeLen of [2, 1]) {
      if (prev.text.length <= takeLen + 1) continue;
      const headPart = prev.text.slice(0, prev.text.length - takeLen).trim();
      const tailPart = prev.text.slice(prev.text.length - takeLen).trim();
      if (!headPart || !tailPart || /[。！？!?、\s]/.test(tailPart)) continue;

      const tailHeadFuse = fuseFusesIntoSingleWord(tailPart, next.text);
      const prevCleanEnd = isSentenceEnderTail(headPart);
      const prevRawEndsSpaceTail = /\s[^\s]{1,2}$/.test(prev.text);

      // Strong signal 1: tail+next fuse into a single Japanese word (赤+坂=赤坂, や+っぱり=やっぱり, お+腹=お腹, す+いません=すみません, こ+れ=これ)
      // AND either headPart ends a sentence/phrase OR prev had a space right before tail OR tail is honorific お/ご
      if (tailHeadFuse && (prevCleanEnd || prevRawEndsSpaceTail || /^[おご]$/.test(tailPart) || /^す$/.test(tailPart))) {
        prev.text = headPart;
        next.text = tailPart + next.text;
        moved = true;
        break;
      }
      // Strong signal 2: headPart clearly ends a sentence ("...ました" + "造" | "葬儀者の?"), and tail is 1 stray char with no punctuation
      if (takeLen === 1 && prevCleanEnd && /[\u3040-\u30FF\u4E00-\u9FFF]/.test(tailPart) && !/[ねよわなかぞさ]$/.test(tailPart)) {
        // Only pull if tail does NOT attach to headPart as a single word
        const prevWordSegs = segmentJaWords(prev.text);
        const lastWord = prevWordSegs.length ? prevWordSegs[prevWordSegs.length - 1].segment : "";
        if (lastWord === tailPart) {
          prev.text = headPart;
          next.text = tailPart + next.text;
          moved = true;
          break;
        }
      }
    }
    if (moved) continue;
  }

  // Pass 2: Merge broken 1-2 char word prefixes ("山" | "田家の...", "お" | "腹...") or tiny suffix fragments ("...許される" | "とでも")
  const merged = [];
  for (let i = 0; i < list.length; i++) {
    const cue = list[i];
    if (!cue.text) continue;
    if (merged.length) {
      const prev = merged[merged.length - 1];
      const gap = cue.start - prev.end;
      const prevLen = prev.text.replace(/\s+/g, "").length;
      const curLen = cue.text.replace(/\s+/g, "").length;
      const prevEndsSentence = /[。！？!?…」』]$/.test(prev.text);

      // Case A: prev is a 1-2 char stub whose chars fuse with cur into a real word ("山" + "田家" -> "山田家", "あのす" + "いません")
      if (prevLen <= 2 && gap <= 2.6 && fuseFusesIntoSingleWord(prev.text, cue.text) && (prevLen + curLen) <= 34) {
        prev.text = prev.text + cue.text;
        if (gap > 1.0) prev.start = Math.max(prev.start, Math.round((cue.start - 0.45) * 100) / 100);
        prev.end = Math.max(prev.end, cue.end);
        continue;
      }
      // Case B: cur starts with a dangling suffix/particle ("とでも", "ですか", "こと") spoken right after prev
      if (!prevEndsSentence && gap <= 0.35 && curLen <= 4 && isBadLineStart(cue.text) && (prevLen + curLen) <= 36 && (cue.end - prev.start) <= 6.2) {
        prev.text = (prev.text + cue.text).replace(/\s+/g, " ").trim();
        prev.end = Math.max(prev.end, cue.end);
        continue;
      }
      // Case C: general 1-2 char broken fragment closely spoken
      if (!prevEndsSentence && gap <= 0.35 && (prevLen <= 2 || curLen <= 2) && (prevLen + curLen) <= 28 && (cue.end - prev.start) <= 5.5) {
        prev.text = (prev.text + cue.text).replace(/\s+/g, " ").trim();
        prev.end = Math.max(prev.end, cue.end);
        continue;
      }
    }
    merged.push({ ...cue });
  }
  return merged;
}

function mergeTinyFragments(cues) {
  return fixBoundaryBleedAcrossCues(cues);
}

async function translateJaBatchToVi(lines) {
  if (!Array.isArray(lines) || !lines.length) return [];
  const joined = lines.map((l) => String(l || "").replace(/\r?\n/g, " ").trim()).join("\n");
  if (!joined.trim()) return lines.map(() => "");
  try {
    const url = "https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=ja&tl=vi&q=" + encodeURIComponent(joined);
    const resp = await fetch(url, { headers: { "User-Agent": "Mozilla/5.0" } });
    if (resp.ok) {
      const data = await resp.json();
      let translated = "";
      if (Array.isArray(data) && typeof data[0] === "string") translated = data[0];
      else if (Array.isArray(data) && Array.isArray(data[0]) && typeof data[0][0] === "string") translated = data[0][0];
      if (translated) {
        const parts = translated.split(/\r?\n/).map((s) => s.trim());
        if (parts.length === lines.length) return parts;
      }
    }
  } catch (_) {}

  try {
    const url = "https://translate.googleapis.com/translate_a/single?client=gtx&sl=ja&tl=vi&dt=t&q=" + encodeURIComponent(joined);
    const resp = await fetch(url, { headers: { "User-Agent": "Mozilla/5.0" } });
    if (resp.ok) {
      const data = await resp.json();
      if (Array.isArray(data) && Array.isArray(data[0])) {
        const translated = data[0].map((item) => (Array.isArray(item) ? item[0] : "")).join("");
        const parts = translated.split(/\r?\n/).map((s) => s.trim());
        if (parts.length === lines.length) return parts;
      }
    }
  } catch (_) {}

  // Individual fallback if line counts mismatched
  const out = [];
  for (const line of lines) {
    try {
      const u = "https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=ja&tl=vi&q=" + encodeURIComponent(line);
      const r = await fetch(u, { headers: { "User-Agent": "Mozilla/5.0" } });
      if (r.ok) {
        const d = await r.json();
        const t = Array.isArray(d) ? (typeof d[0] === "string" ? d[0] : (Array.isArray(d[0]) ? d[0][0] : "")) : "";
        out.push(String(t || "").trim());
        continue;
      }
    } catch (_) {}
    out.push("");
  }
  return out;
}

function buildAlignedWordTokens(words, fullStart, fullEnd) {
  // Align Whisper BPE sub-word pieces onto real Japanese word boundaries (Intl.Segmenter)
  // so we NEVER split inside a word like 赤|坂, お|腹, や|っぱり, 山|田, す|いません!
  const charTimes = [];
  let rawText = "";
  let prevEnd = fullStart;
  for (const w of words) {
    const piece = String(w.word || "");
    if (!piece) continue;
    const wStart = Number(w.start ?? prevEnd);
    const wEnd = Math.max(wStart + 0.02, Number(w.end ?? wStart + 0.12));
    const chars = Array.from(piece);
    const step = (wEnd - wStart) / Math.max(1, chars.length);
    for (let c = 0; c < chars.length; c++) {
      charTimes.push({
        ch: chars[c],
        start: wStart + c * step,
        end: wStart + (c + 1) * step,
      });
    }
    rawText += piece;
    prevEnd = wEnd;
  }
  const cleanText = sanitizeJapaneseText(rawText);
  if (!cleanText) return [];
  // If sanitize changed length slightly, map proportionally; otherwise exact per-char times!
  const cleanChars = Array.from(cleanText);
  const useExact = cleanChars.length === charTimes.length;
  const segs = segmentJaWords(cleanText);
  const aligned = [];
  let charCursor = 0;
  for (const s of segs) {
    const segStr = s.segment;
    const segLen = Array.from(segStr).length;
    if (!segLen) continue;
    let st = fullStart;
    let en = fullEnd;
    if (useExact) {
      st = charTimes[charCursor].start;
      en = charTimes[Math.min(charTimes.length - 1, charCursor + segLen - 1)].end;
    } else if (charTimes.length > 0) {
      const i0 = Math.min(charTimes.length - 1, Math.floor((charCursor / Math.max(1, cleanChars.length)) * charTimes.length));
      const i1 = Math.min(charTimes.length - 1, Math.floor(((charCursor + segLen - 1) / Math.max(1, cleanChars.length)) * charTimes.length));
      st = charTimes[i0].start;
      en = charTimes[i1].end;
    }
    charCursor += segLen;
    aligned.push({ word: segStr, start: st, end: Math.max(st + 0.02, en) });
  }
  return aligned;
}

function splitJapaneseSegmentIntoCues(seg) {
  const cleaned = cleanWhisperSegment(seg);
  if (!cleaned) return [];

  const text = cleaned.text;
  const duration = cleaned.end - cleaned.start;
  const rawWords = Array.isArray(seg?.words)
    ? seg.words.filter((w) => w && String(w.word || "").trim().length > 0)
    : [];

  // 1. Best case: word-level timestamps available -> align to TRUE Japanese word boundaries first!
  if (rawWords.length >= 2) {
    const words = buildAlignedWordTokens(rawWords, cleaned.start, cleaned.end);
    if (words.length >= 2) {
      const cues = [];
      let curText = "";
      let curStart = Number(words[0].start ?? cleaned.start);
      let curEnd = Number(words[0].end ?? cleaned.start);
      let prevEnd = curStart;

      const flush = () => {
        const t = curText.replace(/\s+/g, " ").trim();
        if (t) {
          cues.push({
            start: Math.round(Math.max(cleaned.start, curStart) * 100) / 100,
            end: Math.round(Math.max(curStart + 0.35, Math.min(cleaned.end, curEnd)) * 100) / 100,
            text: t,
          });
        }
        curText = "";
      };

      for (let i = 0; i < words.length; i++) {
        const w = words[i];
        const wText = String(w.word || "");
        const wStart = Number(w.start ?? prevEnd);
        const wEnd = Number(w.end ?? wStart + 0.15);
        const pause = i > 0 ? (wStart - prevEnd) : 0;

        // Calculate remaining chars in segment to avoid orphaning tiny 1-4 char endings (e.g. "とでも")
        let remChars = 0;
        for (let j = i; j < words.length; j++) remChars += String(words[j].word || "").replace(/\s+/g, "").length;

        const curTrim = curText.trim();
        const curCompactLen = curTrim.replace(/\s+/g, "").length;
        const badBreakHere = isBadLineEnd(curTrim) || isBadLineStart(wText);
        const goodBreakHere = isSentenceEnderTail(curTrim) || /[、,\s]$/.test(curText);

        const shouldBreakBefore =
          curCompactLen >= 4 &&
          remChars >= 4 &&
          (
            (pause >= 0.48 && !badBreakHere) ||
            (pause >= 0.25 && isSentenceEnderTail(curTrim)) ||
            (curCompactLen >= 24 && goodBreakHere) ||
            (curCompactLen >= 30 && !badBreakHere) ||
            (curCompactLen >= 34) ||
            ((wEnd - curStart) >= 5.8 && !badBreakHere)
          );

        if (shouldBreakBefore) {
          flush();
          curStart = wStart;
        }

        if (!curText) curStart = wStart;
        curText += wText;
        curEnd = Math.max(wEnd, curStart + 0.25);
        prevEnd = wEnd;

        const afterTrim = curText.trim();
        const afterLen = afterTrim.replace(/\s+/g, "").length;
        let remAfter = 0;
        for (let j = i + 1; j < words.length; j++) remAfter += String(words[j].word || "").replace(/\s+/g, "").length;
        // Break right after sentence-ending punctuation
        if (/[。！？!?…」』]$/.test(afterTrim) && afterLen >= 4 && (remAfter === 0 || remAfter >= 3)) {
          flush();
          if (i + 1 < words.length) {
            curStart = Number(words[i + 1].start ?? wEnd);
          }
        }
      }
      flush();
      if (cues.length) return fixBoundaryBleedAcrossCues(cues);
    }
  }

  // 2. Fallback (no word timestamps): split by Japanese sentence punctuation & true Japanese word boundaries
  if (text.length <= 30 && duration <= 6.0) {
    return [cleaned];
  }

  const rawParts = text
    .replace(/([。！？!?…]+)/g, "$1\n")
    .split("\n")
    .map((s) => s.trim())
    .filter(Boolean);

  const pieces = [];
  for (const part of rawParts) {
    if (part.length <= 30) {
      pieces.push(part);
      continue;
    }
    const wordSegs = segmentJaWords(part).map((x) => x.segment);
    let buf = "";
    for (let i = 0; i < wordSegs.length; i++) {
      const tk = wordSegs[i];
      const rem = wordSegs.slice(i).join("").replace(/\s+/g, "").length;
      if (buf && buf.trim().length >= 16 && rem >= 5 && (buf + tk).trim().length > 28 && !isBadLineEnd(buf) && !isBadLineStart(tk)) {
        pieces.push(buf.trim());
        buf = tk.trimStart();
      } else {
        buf += tk;
      }
    }
    if (buf.trim()) pieces.push(buf.trim());
  }

  if (pieces.length <= 1) return [cleaned];

  const totalChars = pieces.reduce((acc, s) => acc + Math.max(1, s.length), 0);
  let cursor = cleaned.start;
  const out = [];
  for (let i = 0; i < pieces.length; i++) {
    const share = (Math.max(1, pieces[i].length) / totalChars) * duration;
    const nextCursor = i === pieces.length - 1 ? cleaned.end : Math.min(cleaned.end, cursor + Math.max(0.55, share));
    out.push({
      start: Math.round(cursor * 100) / 100,
      end: Math.round(Math.max(cursor + 0.35, nextCursor) * 100) / 100,
      text: pieces[i],
    });
    cursor = nextCursor;
  }
  return fixBoundaryBleedAcrossCues(out);
}

async function handleTranscribe(request, env) {
  if (!env.AI) {
    return jsonResponse({ error: "Workers AI binding is not configured" }, 503);
  }
  const ct = (request.headers.get("Content-Type") || "").toLowerCase();
  let audioB64 = "";
  let prompt = "";

  if (ct.includes("application/json")) {
    const body = await readJson(request, 6 * 1024 * 1024);
    audioB64 = String(body.audio || "").trim();
    prompt = String(body.prompt || "").trim().slice(0, 220);
  } else {
    const buf = new Uint8Array(await request.arrayBuffer());
    if (buf.byteLength > 4 * 1024 * 1024) {
      return jsonResponse({ error: "Audio chunk too large (max 4MB)" }, 413);
    }
    if (buf.byteLength < 256) {
      return jsonResponse({ ok: true, segments: [], text: "" });
    }
    audioB64 = uint8ToBase64(buf);
    const url = new URL(request.url);
    prompt = String(url.searchParams.get("prompt") || request.headers.get("X-Prompt") || "").trim().slice(0, 220);
  }

  if (!audioB64) {
    return jsonResponse({ error: "Missing audio data" }, 400);
  }

  const aiInput = {
    audio: audioB64,
    task: "transcribe",
    language: "ja",
    vad_filter: true,
    beam_size: 5,
    condition_on_previous_text: false,
    no_speech_threshold: 0.6,
    hallucination_silence_threshold: 1.2,
  };
  if (prompt) aiInput.initial_prompt = prompt;

  const result = await env.AI.run("@cf/openai/whisper-large-v3-turbo", aiInput);
  const rawSegments = Array.isArray(result?.segments) ? result.segments : [];
  let segments = [];
  for (const s of rawSegments) {
    const splitCues = splitJapaneseSegmentIntoCues(s);
    for (const cue of splitCues) {
      if (segments.length && segments[segments.length - 1].text === cue.text && cue.start - segments[segments.length - 1].end < 0.8) {
        continue;
      }
      segments.push(cue);
    }
  }
  segments = mergeTinyFragments(segments);

  // Fallback if model returned text without segments
  if (!segments.length && result?.text) {
    const fallback = cleanWhisperSegment({ start: 0, end: 4.5, text: result.text, no_speech_prob: 0.2 });
    if (fallback) segments.push(fallback);
  }

  // Batch translate Japanese dialogue lines to Vietnamese in one fast request (~200ms)
  if (segments.length) {
    const viLines = await translateJaBatchToVi(segments.map((s) => s.text));
    for (let i = 0; i < segments.length; i++) {
      segments[i].vi = viLines[i] || "";
    }
  }

  return jsonResponse({
    ok: true,
    model: "whisper-large-v3-turbo",
    segments,
    text: segments.map((s) => s.text).join("\n"),
    vi_text: segments.map((s) => s.vi || "").filter(Boolean).join("\n"),
    duration: result?.transcription_info?.duration || 0,
  });
}

function extractJsonObject(raw) {
  if (raw && typeof raw === "object") return raw;
  const text = String(raw || "").trim();
  if (!text) return null;
  const cleaned = text.replace(/^```(?:json)?\s*/i, "").replace(/\s*```$/i, "").trim();
  try { return JSON.parse(cleaned); } catch (_) {}
  const first = cleaned.indexOf("{");
  const last = cleaned.lastIndexOf("}");
  if (first >= 0 && last > first) {
    try { return JSON.parse(cleaned.slice(first, last + 1)); } catch (_) {}
  }
  return null;
}

function reconstructResegmentedCues(inputLines, rawCues) {
  if (!Array.isArray(rawCues) || !rawCues.length) return null;
  const byId = new Map();
  for (let i = 0; i < inputLines.length; i++) {
    byId.set(Number(inputLines[i].id), { ...inputLines[i], ord: i });
  }

  const parsed = [];
  let lastMinOrd = -1;
  for (const row of rawCues) {
    if (!row || typeof row !== "object") continue;
    const ja = String(row.ja || row.text || "").trim();
    const vi = String(row.vi || "").trim();
    if (!ja) continue;

    let rawIds = Array.isArray(row.ids) ? row.ids : (row.id !== undefined ? [row.id] : []);
    const validIds = Array.from(new Set(
      rawIds.map((x) => Number(x)).filter((n) => Number.isFinite(n) && byId.has(n))
    )).sort((a, b) => byId.get(a).ord - byId.get(b).ord);
    if (!validIds.length) continue;

    const firstOrd = byId.get(validIds[0]).ord;
    const lastOrd = byId.get(validIds[validIds.length - 1]).ord;
    // Reject badly out-of-order LLM hallucination
    if (firstOrd < lastMinOrd) continue;
    lastMinOrd = firstOrd;

    parsed.push({ ids: validIds, firstOrd, lastOrd, ja, vi });
  }
  if (!parsed.length) return null;

  // Quality gate: prevent truncated LLM outputs from dropping genuine dialogue
  const inputChars = inputLines.reduce((acc, l) => acc + l.ja.replace(/[\s。、！？!?…]/g, "").length, 0);
  const outChars = parsed.reduce((acc, c) => acc + c.ja.replace(/[\s。、！？!?…]/g, "").length, 0);
  const viFilled = parsed.filter((c) => c.vi.length > 0).length;
  if (inputChars >= 20 && (outChars < inputChars * 0.58 || outChars > inputChars * 1.55)) return null;
  if (viFilled < Math.ceil(parsed.length * 0.75)) return null;

  // Group consecutive cues that share any input ID so shared spans split proportionally by char count
  const groups = [];
  for (const cue of parsed) {
    const prevGrp = groups.length ? groups[groups.length - 1] : null;
    if (prevGrp && cue.firstOrd <= prevGrp.maxOrd) {
      prevGrp.cues.push(cue);
      prevGrp.maxOrd = Math.max(prevGrp.maxOrd, cue.lastOrd);
      for (const id of cue.ids) prevGrp.idSet.add(id);
    } else {
      groups.push({ cues: [cue], minOrd: cue.firstOrd, maxOrd: cue.lastOrd, idSet: new Set(cue.ids) });
    }
  }

  const finalCues = [];
  for (const grp of groups) {
    const orderedIds = Array.from(grp.idSet).sort((a, b) => byId.get(a).ord - byId.get(b).ord);
    const firstSrc = byId.get(orderedIds[0]);
    const lastSrc = byId.get(orderedIds[orderedIds.length - 1]);
    let spanStart = Number(firstSrc.start);
    let spanEnd = Number(lastSrc.end);

    // Fix Whisper timestamp misfire when a 1-2 char stub ("山") sat >1.2s before the rest ("田家の...")
    if (orderedIds.length >= 2) {
      const secondSrc = byId.get(orderedIds[1]);
      if (firstSrc.ja.replace(/\s+/g, "").length <= 2 && (secondSrc.start - firstSrc.end) > 1.2) {
        spanStart = Math.max(firstSrc.start, secondSrc.start - 0.45);
      }
      const penultSrc = byId.get(orderedIds[orderedIds.length - 2]);
      if (lastSrc.ja.replace(/\s+/g, "").length <= 2 && (lastSrc.start - penultSrc.end) > 1.2) {
        spanEnd = Math.min(lastSrc.end, penultSrc.end + 0.45);
      }
    }
    if (spanEnd <= spanStart) spanEnd = spanStart + 0.8;

    if (grp.cues.length === 1) {
      finalCues.push({
        ids: orderedIds,
        start: Math.round(spanStart * 100) / 100,
        end: Math.round(spanEnd * 100) / 100,
        ja: grp.cues[0].ja,
        vi: grp.cues[0].vi,
      });
    } else {
      const totalC = grp.cues.reduce((acc, c) => acc + Math.max(1, c.ja.length), 0);
      const totalDur = Math.max(0.5 * grp.cues.length, spanEnd - spanStart);
      let cursor = spanStart;
      for (let i = 0; i < grp.cues.length; i++) {
        const c = grp.cues[i];
        const share = (Math.max(1, c.ja.length) / totalC) * totalDur;
        const nextCur = i === grp.cues.length - 1 ? spanEnd : Math.min(spanEnd - 0.35 * (grp.cues.length - 1 - i), cursor + Math.max(0.45, share));
        finalCues.push({
          ids: c.ids,
          start: Math.round(cursor * 100) / 100,
          end: Math.round(Math.max(cursor + 0.35, nextCur) * 100) / 100,
          ja: c.ja,
          vi: c.vi,
        });
        cursor = nextCur + 0.04;
      }
    }
  }

  // Smooth short boundary-shifted cues & enforce strict monotonicity
  for (let i = 0; i < finalCues.length; i++) {
    const cur = finalCues[i];
    const prevEnd = i > 0 ? finalCues[i - 1].end : 0;
    const nextStart = i + 1 < finalCues.length ? finalCues[i + 1].start : cur.end + 2.0;
    if (cur.end - cur.start < 0.75 && cur.ja.length >= 4) {
      const need = 0.75 - (cur.end - cur.start);
      const canBack = Math.min(need * 0.4, Math.max(0, cur.start - prevEnd - 0.05));
      const canFwd = Math.min(need - canBack, Math.max(0, nextStart - cur.end - 0.05));
      cur.start = Math.round((cur.start - canBack) * 100) / 100;
      cur.end = Math.round((cur.end + canFwd) * 100) / 100;
    }
    if (i > 0 && cur.start < finalCues[i - 1].end) {
      finalCues[i - 1].end = Math.round(Math.max(finalCues[i - 1].start + 0.25, cur.start - 0.04) * 100) / 100;
    }
  }
  return finalCues;
}

async function handleTranslateSub(request, env) {
  const body = await readJson(request, 1024 * 1024);
  const lines = Array.isArray(body.lines) ? body.lines.slice(0, 35) : [];
  if (!lines.length) return jsonResponse({ ok: true, items: [], cues: [], model: "none" });
  const movieTitle = String(body.movie_title || "").trim().slice(0, 120);
  const prevContext = Array.isArray(body.prev_context) ? body.prev_context.slice(-6).map((s) => String(s || "").trim()).filter(Boolean) : [];
  const fixJa = body.fix_ja !== false;
  const hasTimestamps = lines.every((it) => typeof it.start === "number" && typeof it.end === "number");
  const isResegment = body.mode === "resegment" || (body.mode !== "simple" && hasTimestamps);

  const normalized = lines.map((it, idx) => ({
    id: it.id !== undefined ? Number(it.id) : idx,
    start: typeof it.start === "number" ? Math.round(it.start * 100) / 100 : 0,
    end: typeof it.end === "number" ? Math.round(it.end * 100) / 100 : 0,
    ja: String(it.ja || it.text || "").trim(),
  }));

  if (isResegment && env.AI) {
    const compactInput = normalized.map((it, i) => ({
      id: it.id,
      gap: i > 0 ? Math.round((it.start - normalized[i - 1].end) * 100) / 100 : 0,
      dur: Math.round((it.end - it.start) * 100) / 100,
      ja: it.ja,
    }));
    const ctxBlock = prevContext.length ? `Ngữ cảnh vài câu thoại ngay trước đó:\n${prevContext.map((c) => `- ${c}`).join("\n")}\n\n` : "";
    const userPrompt = `Bạn là biên tập viên phụ đề phim Nhật - Việt chuyên nghiệp (chuẩn Netflix/BluRay).
${movieTitle ? `Phim: ${movieTitle}\n` : ""}${ctxBlock}Dữ liệu đầu vào là phụ đề nhận diện giọng nói thô (Whisper ASR), thường bị 3 lỗi:
(A) DÍNH CHỮ ĐẦU CÂU SAU VÀO CUỐI CÂU TRƯỚC (VD: id 0 "各所問題ないですか赤" + id 1 "坂です" -> phải tách lại thành id 0 "各所、問題ないですか？" và id 1 "赤坂です。"; hoặc "それはどなたからのお" + "腹の大きな綺麗な方でした" -> "それはどなたからの？" và "お腹の大きな綺麗な方でした。"; hoặc "私は思いますや" + "っぱり名前は日向がいいと" -> "私は思います。" và "やっぱり名前は日向がいいと。"; hoặc "あのす" + "いません..." -> "あの、すみません。" và "...").
(B) CẮT VỤN GIỮA TỪ / GIỮA CÂU (VD: id 3 "山" + id 4 "田家の出館が午前10時で" -> gộp {"ids":[3,4], "ja":"山田家の出棺が午前10時で、"}; hoặc "...許される" + "とでも" -> gộp thành 1 câu hoàn chỉnh).
(C) NGHE NHẦM ĐỒNG ÂM THEO NGỮ CẢNH PHIM (VD phim tang lễ: もしさま/お主様→喪主様, 色紙材→式次第, 出館→出棺, 国別式→告別式, 仮葬場→火葬場, 目標/金→木魚/鐘, 航路→香炉, 各周波→各宗派, 視界→司会, 納刊→納棺, ツヤ→通夜).

QUY TẮC BẮT BUỘC:
1. Tái cấu trúc thành các CÂU THOẠI TIẾNG NHẬT HOÀN CHỈNH, tự nhiên, có dấu câu chuẩn (、。？！), KHÔNG BAO GIỜ để dính chữ đầu câu sau vào cuối câu trước, KHÔNG cắt ngang giữa từ hay để thừa trợ từ lẻ loi.
2. Mỗi câu ra ghi rõ "ids": mảng id đầu vào tương ứng (theo thứ tự tăng dần):
   - Sửa dính chữ giữa 2 câu tách biệt (nhất là khi gap >= 0.5s): GIỮ 2 mục riêng ({"ids":[0]...}, {"ids":[1]...}), chỉ chuyển chữ bị dính sang đúng câu!
   - Ghép 2-3 mảnh vụn của cùng 1 câu nói (hoặc chữ bị cắt đôi như 山+田家): gộp thành 1 mục {"ids":[i, i+1], ...}, tối đa ~34 ký tự Nhật/câu.
   - Nếu 1 dòng đầu vào chứa 2 người nói hoặc 2 câu rõ rệt (VD "...知らないです了解です"): tách thành 2 mục cùng {"ids":[k]}.
   - Chỉ loại bỏ dòng nếu đó là mảnh lặp thừa của câu trước hoặc 1 ký tự nhiễu vô nghĩa. KHÔNG ĐƯỢC bỏ sót câu thoại thật!
3. Dịch "vi" sang tiếng Việt thật tự nhiên, súc tích chuẩn phụ đề phim, xưng hô đúng vai vế (anh/em, tôi/cô, chú/cháu, quý khách... TUYỆT ĐỐI tránh dịch máy móc "Bạn/Tôi").
4. Chỉ trả về đúng 1 JSON object hợp lệ (không markdown, không giải thích):
{"cues":[{"ids":[0],"ja":"...","vi":"..."}]}

Danh sách thoại thô (${compactInput.length} dòng):
${JSON.stringify(compactInput)}`;

    const models = [
      "@cf/mistralai/mistral-small-3.1-24b-instruct",
      "@cf/meta/llama-3.3-70b-instruct-fp8-fast",
    ];
    for (const model of models) {
      try {
        const aiRes = await env.AI.run(model, {
          messages: [
            { role: "system", content: "You are a senior Japanese-to-Vietnamese film subtitle editor and translator. Repair Whisper boundary-bleed and mid-word splits into complete natural Japanese dialogue cues with natural Vietnamese subtitles. Output strict valid JSON only." },
            { role: "user", content: userPrompt },
          ],
          max_tokens: 3200,
          temperature: 0.15,
        });
        const rawOut = aiRes?.response ?? aiRes?.choices?.[0]?.message?.content ?? aiRes;
        const parsed = extractJsonObject(rawOut);
        const arr = Array.isArray(parsed?.cues) ? parsed.cues : (Array.isArray(parsed?.items) ? parsed.items : (Array.isArray(parsed) ? parsed : null));
        const rebuilt = reconstructResegmentedCues(normalized, arr);
        if (rebuilt && rebuilt.length > 0) {
          return jsonResponse({ ok: true, mode: "resegment", model, cues: rebuilt });
        }
      } catch (err) {
        console.error(JSON.stringify({ event: "resegment_sub_llm_error", model, error: String(err) }));
      }
    }

    // Deterministic safety fallback if LLM failed / rate-limited
    const repaired = fixBoundaryBleedAcrossCues(
      normalized.map((x) => ({ start: x.start, end: x.end, text: x.ja }))
    );
    const viFallback = await translateJaBatchToVi(repaired.map((x) => x.text));
    return jsonResponse({
      ok: true,
      mode: "resegment",
      model: "google-fallback",
      cues: repaired.map((c, i) => ({ ids: [i], start: c.start, end: c.end, ja: c.text, vi: viFallback[i] || "" })),
    });
  }

  // Legacy 1-to-1 mode (backward compatible)
  if (env.AI) {
    const ctxBlock = prevContext.length ? `Ngữ cảnh vài câu thoại ngay trước đó:\n${prevContext.map((c) => `- ${c}`).join("\n")}\n\n` : "";
    const jaRule = fixJa
      ? `1. Nếu câu Nhật có lỗi nghe nhầm đồng âm RÕ RÀNG theo ngữ cảnh, sửa nhẹ vào "ja". Nếu đã ổn thì giữ nguyên "ja".\n`
      : `1. Giữ nguyên hoàn toàn trường "ja".\n`;

    const userPrompt = `Bạn là biên dịch viên phụ đề phim Nhật - Việt chuyên nghiệp.
${movieTitle ? `Phim: ${movieTitle}\n` : ""}${ctxBlock}Yêu cầu:
${jaRule}2. Dịch sang tiếng Việt thật tự nhiên, ngắn gọn, đúng sắc thái phim.
3. Chỉ trả về đúng 1 JSON object hợp lệ (không giải thích, không markdown): {"items":[{"id":0,"ja":"...","vi":"..."}]} giữ nguyên đúng đủ ${normalized.length} id.

Các câu thoại cần dịch:
${JSON.stringify(normalized.map((x) => ({ id: x.id, ja: x.ja })))}`;

    const models = [
      "@cf/mistralai/mistral-small-3.1-24b-instruct",
      "@cf/meta/llama-3.3-70b-instruct-fp8-fast",
    ];
    for (const model of models) {
      try {
        const aiRes = await env.AI.run(model, {
          messages: [
            { role: "system", content: "You are a professional Japanese-to-Vietnamese film subtitle translator. Output strict valid JSON only." },
            { role: "user", content: userPrompt },
          ],
          max_tokens: 2400,
          temperature: 0.2,
        });
        const rawOut = aiRes?.response ?? aiRes?.choices?.[0]?.message?.content ?? aiRes;
        const parsed = extractJsonObject(rawOut);
        const arr = Array.isArray(parsed?.items) ? parsed.items : (Array.isArray(parsed) ? parsed : null);
        if (arr && arr.length > 0) {
          const byId = new Map();
          for (const row of arr) {
            if (row && row.id !== undefined) byId.set(String(row.id), row);
          }
          let matched = 0;
          const out = normalized.map((src, i) => {
            const hit = byId.get(String(src.id)) || arr[i];
            const vi = String(hit?.vi || "").trim();
            if (vi) matched += 1;
            const jaOut = fixJa && String(hit?.ja || "").trim() ? String(hit.ja).trim() : src.ja;
            return { id: src.id, ja: jaOut, vi };
          });
          if (matched >= Math.ceil(normalized.length * 0.7)) {
            return jsonResponse({ ok: true, mode: "simple", model, items: out });
          }
        }
      } catch (err) {
        console.error(JSON.stringify({ event: "translate_sub_llm_error", model, error: String(err) }));
      }
    }
  }

  const viFallback = await translateJaBatchToVi(normalized.map((x) => x.ja));
  return jsonResponse({
    ok: true,
    mode: "simple",
    model: "google-fallback",
    items: normalized.map((src, i) => ({ id: src.id, ja: src.ja, vi: viFallback[i] || "" })),
  });
}

async function handleTts(text) {
  const cleaned = String(text || "").trim().slice(0, 120);
  if (!cleaned) return new Response("Missing text", { status: 400, headers: CORS_HEADERS });
  const resp = await fetch("https://translate.google.com/translate_tts?ie=UTF-8&tl=ja&client=tw-ob&q=" + encodeURIComponent(cleaned), {
    headers: { "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", Referer: "https://translate.google.com/" },
  });
  if (!resp.ok || !resp.body) return new Response("TTS unavailable", { status: 502, headers: CORS_HEADERS });
  return new Response(resp.body, {
    status: 200,
    headers: {
      "Content-Type": "audio/mpeg",
      "X-TTS-Source": "gtts",
      "Access-Control-Expose-Headers": "X-TTS-Source",
      "Cache-Control": "public, max-age=604800",
      ...CORS_HEADERS,
    },
  });
}

function extractKanji(str) {
  let out = "";
  for (const ch of String(str || "")) {
    const c = ch.codePointAt(0);
    if ((c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF) || c === 0x3005) out += ch;
  }
  return out;
}

const GRAMMAR_MAP = {
  "かもしれません": ["かもしれない", "かもしれない"],
  "かもしれない": ["かもしれない", "かもしれない"],
  "なければなりません": ["なければならない", "なければならない"],
  "なければならない": ["なければならない", "なければならない"],
  "てはいけません": ["てはいけない", "てはいけない"],
  "てはいけない": ["てはいけない", "てはいけない"],
  "てもいい": ["てもいい", "てもいい"],
  "でもいい": ["でもいい", "でもいい"],
  "ことができません": ["ことができる", "ことができる"],
  "ことができない": ["ことができる", "ことができる"],
  "ことができた": ["ことができる", "ことができる"],
  "ことができる": ["ことができる", "ことができる"],
  "ようになった": ["ようになる", "ようになる"],
  "ようになる": ["ようになる", "ようになる"],
  "ようにする": ["ようにする", "ようにする"],
  "ではありません": ["ではない", "ではない"],
  "じゃありません": ["じゃない", "じゃない"],
  "ではない": ["ではない", "ではない"],
  "じゃない": ["じゃない", "じゃない"],
  "に違いない": ["に違いない", "にちがいない"],
  "わけがない": ["わけがない", "わけがない"],
  "はずがない": ["はずがない", "はずがない"],
  "できません": ["できる", "できる"],
  "できない": ["できる", "できる"],
  "できなかった": ["できる", "できる"],
  "できた": ["できる", "できる"],
  "んです": ["のです", "のです"],
  "のです": ["のです", "のです"],
};

function candidateStems(rawWord) {
  const stems = [];
  if (rawWord.endsWith("っ") && rawWord.length > 1) {
    const b = rawWord.slice(0, -1);
    stems.push(b + "う", b + "る", b + "つ");
  }
  const suffixes = [
    "ていませんでした","ていました","ていません","ています","ていない","ていなかった",
    "でいました","でいません","でいます","でいない","てしまった","てしまう","でしまった","でしまう",
    "られなかった","られませんでした","られました","られない","られる","られた",
    "ませんでした","なかった","ました","ません","ている","ていた","でいる","でいた",
    "くなかった","たかった","かった","くない","くて","たい","ない","ます",
    "った","って","んだ","んで","いた","いて","した","して","た","て"
  ];
  for (const suf of suffixes) {
    if (rawWord.endsWith(suf) && rawWord.length > suf.length) {
      const b = rawWord.slice(0, -suf.length);
      if (suf === "った" || suf === "って") {
        stems.push(b + "う", b + "る", b + "つ", b);
      } else if (suf === "んだ" || suf === "んで") {
        stems.push(b + "む", b + "ぶ", b + "ぬ", b);
      } else if (suf === "いた" || suf === "いて") {
        stems.push(b + "く", b + "ぐ", b);
      } else if (suf === "した" || suf === "して") {
        stems.push(b + "す", b + "する", b);
      } else if ((suf.startsWith("て") || suf.startsWith("た")) && b.endsWith("っ")) {
        stems.push(b.slice(0, -1) + "う", b.slice(0, -1) + "る", b.slice(0, -1) + "つ", b);
      } else if (suf.endsWith("かった") || suf === "くない" || suf === "くて") {
        stems.push(b + "い");
      } else if (suf.startsWith("られ") || suf === "ない" || suf === "なかった" || suf.startsWith("ま") || suf === "たい") {
        stems.push(b + "る", b);
      } else {
        stems.push(b + "る", b + "う", b + "つ", b);
      }
      break;
    }
  }
  return Array.from(new Set(stems.filter(Boolean)));
}

function categorizeWord(word, meaning, pos) {
  const hay = (word + " " + meaning).toLowerCase();
  const rules = [
    ["Cảm xúc & Tâm trạng", ["cảm xúc","tâm trạng","tình cảm","trái tim","vui","buồn","yêu","khóc","cười","giận","sợ","cô đơn","hy vọng","気持","心","愛","嬉","悲"]],
    ["Ẩm thực & Ăn uống", ["ăn","uống","món","ngon","ngọt","cay","trà","cà phê","cơm","bánh","nấu","食","飲","味","料理"]],
    ["Học tập & Công việc", ["học","trường","sách","đọc","viết","chữ","thi","công việc","công ty","cố gắng","nỗ lực","勉強","学","本","文字","仕事","頑張"]],
    ["Thời gian & Tự nhiên", ["hôm nay","ngày mai","sáng","tối","thời gian","mùa","mưa","tuyết","gió","trời","biển","núi","hoa","anh đào","今日","明日","時間","天気","花","桜"]],
    ["Di chuyển & Địa điểm", ["nhà ga","tàu","du lịch","thành phố","địa điểm","công viên","駅","電車","道","街","旅","場所"]],
    ["Giao tiếp & Đời sống", ["lời nói","nói","kể","hỏi","trả lời","nghe","bạn","gia đình","cảm ơn","xin lỗi","hứa","cuộc sống","言葉","話","友","家族","約束"]],
  ];
  for (const [topic, kws] of rules) if (kws.some((k) => hay.includes(k))) return topic;
  if (/verb|adj|v5|v1|adj-/.test((pos || "").toLowerCase())) return "Hành động & Miêu tả";
  return "Khác";
}

async function fetchMazii(query) {
  try {
    const r = await fetch("https://mazii.net/api/search", {
      method: "POST",
      headers: { "Content-Type": "application/json", "User-Agent": "Mozilla/5.0" },
      body: JSON.stringify({ dict: "javi", type: "word", query, limit: 5, page: 1 }),
    });
    if (!r.ok) return null;
    const d = await r.json();
    if (!d.found || !Array.isArray(d.data) || !d.data.length) return null;
    return d.data;
  } catch { return null; }
}

async function fetchJisho(query) {
  try {
    const r = await fetch("https://jisho.org/api/v1/search/words?keyword=" + encodeURIComponent(query), {
      headers: { "User-Agent": "Mozilla/5.0" },
    });
    if (!r.ok) return [];
    const j = await r.json();
    return (j.data || []).filter((e) => !((e.senses?.[0]?.parts_of_speech) || []).join(" ").toLowerCase().includes("wikipedia"));
  } catch { return []; }
}

function formatMaziiItem(item) {
  const means = [];
  for (const m of item.means || []) {
    const t = String(m.mean || "").trim();
    if (t && !means.includes(t)) means.push(t);
    if (means.length >= 3) break;
  }
  let vi = means.join("; ") || String(item.short_mean || "").trim();
  if (vi.length > 130) vi = vi.split(";").slice(0, 4).map((x) => x.trim()).join("; ");
  if (item.han && vi && !vi.includes(item.han)) vi = vi + " [" + item.han + "]";
  return {
    word: String(item.word || "").trim(),
    reading: String(item.phonetic || "").trim(),
    meaningVi: vi,
    kind: (item.means || []).map((m) => m.kind).filter(Boolean).slice(0, 2).join(", "),
  };
}

async function handleLookup(rawWord, env, ctx) {
  const q = String(rawWord || "").trim();
  if (!q) return { word: "", surface: "", reading: "", meaning: "", topic: "Khác" };

  // 1. Fast D1 lookup_cache hit (<30ms!)
  try {
    const cached = await env.DB.prepare("SELECT * FROM lookup_cache WHERE query = ?").bind(q).first();
    if (cached && cached.meaning && cached.meaning !== "Không tìm thấy nghĩa") {
      return {
        word: cached.word, surface: q, reading: cached.reading || "",
        meaning: cached.meaning, meaning_en: cached.meaning_en || "",
        pos: cached.pos || "", jlpt: cached.jlpt || "", topic: cached.topic || "Khác",
        cached: true,
      };
    }
  } catch (_) {}

  const grammarHit = GRAMMAR_MAP[q];
  const target = grammarHit ? grammarHit[0] : q;
  const rk = extractKanji(target);

  // 2. Parallel Mazii + Jisho lookup
  const [maziiList, jishoList] = await Promise.all([fetchMazii(target), fetchJisho(target)]);

  let dictWord = grammarHit ? grammarHit[0] : target;
  let reading = grammarHit ? grammarHit[1] : "";
  let eng = "";
  let pos = "";
  let jlpt = "";
  let vi = "";
  let mList = maziiList;

  let jEntry = jishoList[0];
  if (rk) {
    const m = jishoList.slice(0, 6).find((e) => (e.japanese || []).some((jp) => jp.word && Array.from(rk).every((k) => jp.word.includes(k))));
    if (m) jEntry = m;
  }

  // If inflected and neither Jisho nor Mazii returned a clean dictionary form, resolve via Mazii stems in parallel (fast & reliable!)
  const isInflected = !grammarHit && /(ています|ていた|ている|られなかった|られない|ませんでした|なかった|ました|ません|ます|かった|ない|たい|った|って|んだ|んで|いた|いて|した|して)$/.test(target);
  if (isInflected) {
    const jTop = (jEntry?.japanese?.[0]?.word) || "";
    const jPos = ((jEntry?.senses?.[0]?.parts_of_speech) || []).join(" ").toLowerCase();
    const needsRetry = !jEntry || (rk && !Array.from(rk).every((k) => jTop.includes(k))) || (!jPos.includes("verb") && !jPos.includes("adjective"));
    if (needsRetry) {
      const stems = candidateStems(target).slice(0, 4);
      if (stems.length) {
        const stemMaziiLists = await Promise.all(stems.map((st) => fetchMazii(st)));
        for (let i = 0; i < stems.length; i++) {
          const lst = stemMaziiLists[i];
          if (!lst || !lst.length) continue;
          const exact = lst.find((it) => it.word === stems[i] || it.phonetic === stems[i]);
          if (exact) {
            dictWord = exact.word || stems[i];
            mList = [exact];
            break;
          }
        }
        // If Mazii didn't find exact stem, try Jisho on top 2 stems
        if (dictWord === target) {
          const altJ = await Promise.all(stems.slice(0, 2).map((st) => fetchJisho(st)));
          for (const alt of altJ) {
            const hit = alt.slice(0, 5).find((e) => {
              const p = ((e.senses?.[0]?.parts_of_speech) || []).join(" ").toLowerCase();
              const w = e.japanese?.[0]?.word || "";
              return (p.includes("verb") || p.includes("adjective")) && (!rk || Array.from(rk).every((k) => w.includes(k)));
            });
            if (hit) { jEntry = hit; break; }
          }
        }
      }
    }
  }

  if (!grammarHit && jEntry && dictWord === target) {
    const jp0 = (jEntry.japanese || [])[0] || {};
    if (jp0.word && (!rk || Array.from(rk).some((k) => jp0.word.includes(k)))) dictWord = jp0.word;
    reading = jp0.reading || "";
    eng = (jEntry.senses?.[0]?.english_definitions || []).slice(0, 3).join("; ");
    pos = (jEntry.senses?.[0]?.parts_of_speech || []).slice(0, 2).join(", ");
    jlpt = ((jEntry.jlpt || [])[0] || "").replace("jlpt-", "").toUpperCase();
  }

  // Match Mazii directly or fetch Mazii for normalized dictWord if it changed
  if (dictWord !== target && (!mList || !mList.some((it) => it.word === dictWord))) {
    const exactM = await fetchMazii(dictWord);
    if (exactM && exactM.length) mList = exactM;
  }
  if (mList && mList.length) {
    const chosen = mList.find((it) => it.word === dictWord || it.phonetic === dictWord) || mList[0];
    const fmt = formatMaziiItem(chosen);
    if (fmt.meaningVi) vi = fmt.meaningVi;
    if (!reading && fmt.reading) reading = fmt.reading;
    if (!pos && fmt.kind) pos = fmt.kind;
  }

  const meaning = vi || eng || "Không tìm thấy nghĩa";
  const topic = categorizeWord(dictWord, meaning, pos);
  const result = { word: dictWord, surface: q, reading, meaning, meaning_en: eng, pos, jlpt, topic };

  // Persist to D1 lookup_cache asynchronously only when valid meaning found
  if (vi || eng) {
    ctx.waitUntil(
      env.DB.prepare(
        "INSERT OR REPLACE INTO lookup_cache (query, word, reading, meaning, meaning_en, pos, jlpt, topic, cached_at) VALUES (?,?,?,?,?,?,?,?,?)"
      )
        .bind(q, dictWord, reading, meaning, eng, pos, jlpt, topic, new Date().toISOString())
        .run()
        .catch(() => {})
    );
  }
  return result;
}

function buildUpsertStmt(env, userId, item) {
  const word = String(item.word || "").trim();
  if (!word) return null;
  const nowIso = new Date().toISOString();
  const today = nowIso.slice(0, 10);
  const updatedAt = String(item.updated_at || nowIso);
  const createdAt = String(item.created_at || updatedAt);
  const createdDate = String(item.created_date || today);
  const deleted = item.deleted ? 1 : 0;

  return env.DB.prepare(
    `INSERT INTO words (
      user_id, word, reading, meaning, meaning_en, pos, jlpt, topic,
      source, source_title, source_url, context_sentence, notes,
      starred, lookup_count, mastery, repetitions, interval_days,
      ease_factor, next_review_at, created_date, created_at, updated_at, deleted
    ) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
    ON CONFLICT(user_id, word) DO UPDATE SET
      reading=excluded.reading, meaning=excluded.meaning, meaning_en=excluded.meaning_en,
      pos=excluded.pos, jlpt=excluded.jlpt, topic=excluded.topic,
      source=excluded.source, source_title=excluded.source_title, source_url=excluded.source_url,
      context_sentence=excluded.context_sentence, notes=excluded.notes,
      starred=excluded.starred, lookup_count=excluded.lookup_count,
      mastery=excluded.mastery, repetitions=excluded.repetitions,
      interval_days=excluded.interval_days, ease_factor=excluded.ease_factor,
      next_review_at=excluded.next_review_at, created_date=excluded.created_date,
      updated_at=excluded.updated_at, deleted=excluded.deleted
    WHERE excluded.updated_at >= words.updated_at`
  ).bind(
    userId, word, String(item.reading||""), String(item.meaning||""), String(item.meaning_en||""),
    String(item.pos||""), String(item.jlpt||""), String(item.topic||"Khác"),
    String(item.source||"manual"), String(item.source_title||""), String(item.source_url||""),
    String(item.context_sentence||""), String(item.notes||""),
    item.starred?1:0, Number(item.lookup_count||1), Number(item.mastery||0),
    Number(item.repetitions||0), Number(item.interval_days||0), Number(item.ease_factor||2.5),
    String(item.next_review_at||today), createdDate, createdAt, updatedAt, deleted
  );
}

export default {
  async fetch(request, env, ctx) {
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS_HEADERS });
    const url = new URL(request.url); const path = url.pathname;
    try {
      if ((path === "/" || path === "/index.html") && (request.method === "GET" || request.method === "HEAD")) {
        return new Response(request.method === "HEAD" ? null : WEB_HTML, { status: 200, headers: { "Content-Type": "text/html; charset=utf-8" } });
      }
      if (path === "/api/health" && request.method === "GET") return jsonResponse({ ok: true, service: "sakura-kotoba", version: "4.0", ai: Boolean(env.AI) });
      if (path === "/api/tts" && request.method === "GET") return await handleTts(url.searchParams.get("text") || url.searchParams.get("word") || "");
      if (path === "/api/transcribe" && request.method === "POST") return await handleTranscribe(request, env);
      if (path === "/api/translate-sub" && request.method === "POST") return await handleTranslateSub(request, env);
      if (path === "/api/lookup" && request.method === "GET") {
        const res = await handleLookup(url.searchParams.get("word") || "", env, ctx);
        const cacheHeader = res.meaning && res.meaning !== "Không tìm thấy nghĩa"
          ? { "Cache-Control": "public, max-age=86400" }
          : { "Cache-Control": "no-store" };
        return jsonResponse(res, 200, cacheHeader);
      }
      if (path === "/api/auth/register" && request.method === "POST") {
        const body = await readJson(request); const email = String(body.email || "").trim().toLowerCase(); const password = String(body.password || "");
        if (!email || !email.includes("@")) return jsonResponse({ error: "Email không hợp lệ" }, 400);
        if (password.length < 6) return jsonResponse({ error: "Mật khẩu cần ít nhất 6 ký tự" }, 400);
        if (await env.DB.prepare("SELECT id FROM users WHERE email = ?").bind(email).first()) return jsonResponse({ error: "Email này đã được đăng ký, hãy đăng nhập" }, 409);
        const userId = crypto.randomUUID(); const sb = new Uint8Array(16); crypto.getRandomValues(sb); const saltHex = toHex(sb);
        await env.DB.prepare("INSERT INTO users (id, email, password_hash, salt, created_at) VALUES (?, ?, ?, ?, ?)").bind(userId, email, await hashPassword(password, saltHex), saltHex, new Date().toISOString()).run();
        const token = await createSession(env, userId);
        return jsonResponse({ ok: true, token, user: { id: userId, email } }, 201);
      }
      if (path === "/api/auth/login" && request.method === "POST") {
        const body = await readJson(request); const email = String(body.email || "").trim().toLowerCase(); const password = String(body.password || "");
        if (!email || !password) return jsonResponse({ error: "Nhập đầy đủ email và mật khẩu" }, 400);
        const user = await env.DB.prepare("SELECT id, email, password_hash, salt FROM users WHERE email = ?").bind(email).first();
        if (!user || !timingSafeEqual(fromHex(await hashPassword(password, user.salt)), fromHex(user.password_hash))) return jsonResponse({ error: "Sai email hoặc mật khẩu" }, 401);
        const token = await createSession(env, user.id);
        return jsonResponse({ ok: true, token, user: { id: user.id, email: user.email } });
      }
      const user = await authenticate(request, env);
      if (!user) return jsonResponse({ error: "Chưa đăng nhập hoặc phiên đã hết hạn" }, 401);
      if (path === "/api/auth/me" && request.method === "GET") return jsonResponse({ ok: true, user });
      if (path === "/api/words" && request.method === "GET") {
        const since = url.searchParams.get("since") || "";
        const rows = since
          ? await env.DB.prepare("SELECT * FROM words WHERE user_id = ? AND deleted = 0 AND updated_at > ? ORDER BY created_date DESC, updated_at DESC").bind(user.id, since).all()
          : await env.DB.prepare("SELECT * FROM words WHERE user_id = ? AND deleted = 0 ORDER BY created_date DESC, updated_at DESC").bind(user.id).all();
        return jsonResponse({ ok: true, words: rows.results || [] });
      }
      if (path === "/api/words" && request.method === "POST") {
        const body = await readJson(request);
        const stmt = buildUpsertStmt(env, user.id, body);
        if (stmt) await stmt.run();
        const row = await env.DB.prepare("SELECT * FROM words WHERE user_id = ? AND word = ?").bind(user.id, String(body.word || "").trim()).first();
        return jsonResponse({ ok: true, word: row }, 201);
      }
      if (path.startsWith("/api/words/") && path.endsWith("/review") && request.method === "POST") {
        const targetWord = decodeURIComponent(path.slice("/api/words/".length, -"/review".length));
        const body = await readJson(request); const quality = Number(body.quality || 3);
        const row = await env.DB.prepare("SELECT * FROM words WHERE user_id = ? AND word = ?").bind(user.id, targetWord).first();
        if (!row) return jsonResponse({ error: "Not found" }, 404);
        let reps = row.repetitions || 0, interval = row.interval_days || 0, ef = row.ease_factor || 2.5, mastery = row.mastery || 0;
        if (quality <= 1) { reps = 0; interval = 0; mastery = 0; ef = Math.max(1.3, ef - 0.2); }
        else if (quality === 2) { reps = Math.max(1, reps); interval = interval <= 1 ? 1 : Math.round(interval * 1.2); mastery = 1; ef = Math.max(1.3, ef - 0.1); }
        else if (quality === 3) { reps += 1; interval = reps === 1 ? 1 : reps === 2 ? 4 : Math.round(interval * ef); mastery = reps >= 3 ? 2 : 1; }
        else { reps += 1; interval = reps === 1 ? 3 : reps === 2 ? 7 : Math.round(interval * ef * 1.3); ef = Math.min(3.0, ef + 0.15); mastery = 2; }
        const nextDate = new Date(Date.now() + interval * 86400000).toISOString().slice(0, 10);
        await env.DB.prepare("UPDATE words SET mastery=?, repetitions=?, interval_days=?, ease_factor=?, next_review_at=?, updated_at=? WHERE id=?").bind(mastery, reps, interval, Math.round(ef * 100) / 100, nextDate, new Date().toISOString(), row.id).run();
        return jsonResponse({ ok: true });
      }
      if (path.startsWith("/api/words/") && request.method === "PATCH") {
        const targetWord = decodeURIComponent(path.slice("/api/words/".length));
        const body = await readJson(request);
        if ("starred" in body) await env.DB.prepare("UPDATE words SET starred=?, updated_at=? WHERE user_id=? AND word=?").bind(body.starred ? 1 : 0, new Date().toISOString(), user.id, targetWord).run();
        return jsonResponse({ ok: true });
      }
      if (path.startsWith("/api/words/") && request.method === "DELETE") {
        const targetWord = decodeURIComponent(path.slice("/api/words/".length));
        await env.DB.prepare("UPDATE words SET deleted=1, updated_at=? WHERE user_id=? AND word=?").bind(new Date().toISOString(), user.id, targetWord).run();
        return jsonResponse({ ok: true });
      }
      if (path === "/api/sync" && request.method === "POST") {
        const body = await readJson(request);
        const since = String(body.since || "").trim();
        const incoming = Array.isArray(body.words) ? body.words : [];
        const deletedWords = Array.isArray(body.deleted_words) ? body.deleted_words : [];
        const nowIso = new Date().toISOString();

        const stmts = [];
        for (const item of incoming) {
          const st = buildUpsertStmt(env, user.id, item);
          if (st) stmts.push(st);
        }
        for (const del of deletedWords) {
          const w = typeof del === "string" ? del : del?.word;
          const delAt = (typeof del === "object" && del?.deleted_at) || nowIso;
          if (w) {
            stmts.push(
              env.DB.prepare("UPDATE words SET deleted=1, updated_at=? WHERE user_id=? AND word=? AND updated_at<=?")
                .bind(delAt, user.id, w, delAt)
            );
          }
        }
        if (stmts.length > 0) {
          for (let i = 0; i < stmts.length; i += 50) {
            await env.DB.batch(stmts.slice(i, i + 50));
          }
        }

        const rows = since
          ? await env.DB.prepare("SELECT * FROM words WHERE user_id=? AND deleted=0 AND updated_at>? ORDER BY created_date DESC, updated_at DESC").bind(user.id, since).all()
          : await env.DB.prepare("SELECT * FROM words WHERE user_id=? AND deleted=0 ORDER BY created_date DESC, updated_at DESC").bind(user.id).all();
        const tombstones = since
          ? await env.DB.prepare("SELECT word, updated_at FROM words WHERE user_id=? AND deleted=1 AND updated_at>?").bind(user.id, since).all()
          : await env.DB.prepare("SELECT word, updated_at FROM words WHERE user_id=? AND deleted=1").bind(user.id).all();

        return jsonResponse({
          ok: true,
          delta: Boolean(since),
          words: rows.results || [],
          deleted: tombstones.results || [],
          synced_at: nowIso,
        });
      }
      return jsonResponse({ error: "Not found" }, 404);
    } catch (err) {
      console.error(JSON.stringify({ event: "worker_error", path, error: String(err) }));
      return jsonResponse({ error: "Internal server error" }, 500);
    }
  },
};
