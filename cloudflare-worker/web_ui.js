export const WEB_HTML = `<!DOCTYPE html>
<html lang="vi">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Sakura Kotoba — Kho Từ Vựng & Thẻ Ghi Nhớ</title>
  <style>
    :root {
      --ink: #381e2c;
      --ink-soft: #755365;
      --ink-muted: #a07d90;
      --pink: #e65b93;
      --pink-deep: #cc3c78;
      --glass-border: rgba(255, 255, 255, 0.82);
      --glass-shadow:
        0 18px 38px -18px rgba(196, 94, 138, 0.22),
        inset 0 1.5px 1px rgba(255, 255, 255, 0.94),
        inset 0 -1px 1px rgba(232, 136, 176, 0.2);
      --radius-xl: 24px;
      --radius-lg: 18px;
      --radius-md: 12px;
      --radius-pill: 999px;
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    html, body {
      min-height: 100vh;
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "Hiragino Sans", "Yu Gothic", sans-serif;
      color: var(--ink);
      background: linear-gradient(140deg, #fff6fa 0%, #fce3ee 52%, #fae0ec 100%);
      overflow-x: hidden;
      -webkit-font-smoothing: antialiased;
    }
    .liquid-bg { position: fixed; inset: 0; z-index: 0; overflow: hidden; pointer-events: none; }
    .orb { position: absolute; border-radius: 50%; filter: blur(80px); opacity: 0.65; animation: drift 22s ease-in-out infinite alternate; }
    .orb-1 { width: 480px; height: 480px; background: radial-gradient(circle, #ffa8cd 0%, transparent 70%); top: -140px; left: -100px; }
    .orb-2 { width: 520px; height: 520px; background: radial-gradient(circle, #ffc8df 0%, transparent 72%); bottom: -180px; right: -120px; animation-delay: -7s; }
    .orb-3 { width: 340px; height: 340px; background: radial-gradient(circle, #f8c4e8 0%, transparent 72%); top: 40%; left: 48%; animation-delay: -13s; }
    @keyframes drift { 0% { transform: translate(0,0) scale(1); } 100% { transform: translate(22px,-18px) scale(1.05); } }

    .glass-panel {
      background: linear-gradient(145deg, rgba(255,255,255,0.68) 0%, rgba(255,246,250,0.46) 60%, rgba(255,237,246,0.56) 100%);
      backdrop-filter: blur(28px) saturate(185%);
      -webkit-backdrop-filter: blur(28px) saturate(185%);
      border: 1px solid var(--glass-border);
      box-shadow: var(--glass-shadow);
      border-radius: var(--radius-xl);
    }

    /* Auth Gate */
    .auth-screen {
      position: relative; z-index: 2; min-height: 100vh;
      display: flex; align-items: center; justify-content: center; padding: 20px;
    }
    .auth-wrap { width: 100%; max-width: 420px; display: flex; flex-direction: column; align-items: center; gap: 18px; }
    .auth-logo {
      width: 68px; height: 68px; border-radius: 22px; display: grid; place-items: center; font-size: 32px;
      background: linear-gradient(145deg, #fff0f6, #f588b6); border: 1.5px solid #fff;
      box-shadow: 0 14px 30px -10px rgba(230, 91, 147, 0.45);
    }
    .auth-head { text-align: center; }
    .auth-head h1 { font-size: 26px; font-weight: 800; letter-spacing: -0.02em; }
    .auth-head p { font-size: 13.5px; color: var(--ink-soft); margin-top: 4px; }
    .auth-card { width: 100%; padding: 24px; display: flex; flex-direction: column; gap: 14px; }
    .auth-tabs {
      display: grid; grid-template-columns: 1fr 1fr; padding: 4px; border-radius: var(--radius-pill);
      background: rgba(255,255,255,0.52); border: 1px solid rgba(255,255,255,0.85);
    }
    .auth-tab {
      border: none; background: transparent; padding: 9px; border-radius: var(--radius-pill);
      font-size: 13.5px; font-weight: 700; color: var(--ink-soft); cursor: pointer; transition: all 0.2s;
    }
    .auth-tab.active { background: linear-gradient(135deg, #f47ab0, #e45290); color: #fff; }
    .auth-error {
      display: none; padding: 10px 12px; border-radius: 12px; font-size: 12.5px; font-weight: 600;
      background: rgba(255, 214, 226, 0.85); color: #b31b4d; border: 1px solid rgba(224, 82, 130, 0.35);
    }

    /* App Shell */
    .app-shell {
      position: relative; z-index: 1; display: none;
      grid-template-columns: 224px 1fr; gap: 18px;
      max-width: 1320px; margin: 0 auto; padding: 20px; min-height: 100vh;
    }
    .app-shell.visible { display: grid; }
    .sidebar {
      display: flex; flex-direction: column; gap: 18px; padding: 18px 14px;
      height: calc(100vh - 40px); position: sticky; top: 20px;
    }
    .brand { display: flex; align-items: center; gap: 9px; padding: 4px 8px; }
    .brand-mark { font-size: 19px; }
    .brand h1 { font-size: 16px; font-weight: 700; letter-spacing: -0.02em; }
    .dot-live { width: 7px; height: 7px; border-radius: 50%; background: var(--pink); margin-left: auto; box-shadow: 0 0 0 3px rgba(230,91,147,0.2); }
    .nav-list { display: flex; flex-direction: column; gap: 4px; }
    .nav-btn {
      display: flex; align-items: center; justify-content: space-between; width: 100%;
      padding: 10px 12px; border: 1px solid transparent; border-radius: var(--radius-md);
      background: transparent; color: var(--ink-soft); font-size: 14px; font-weight: 600;
      cursor: pointer; transition: all 0.18s ease;
    }
    .nav-btn:hover { background: rgba(255,255,255,0.45); color: var(--ink); }
    .nav-btn.active {
      background: linear-gradient(135deg, rgba(255,255,255,0.88), rgba(255,228,240,0.74));
      border-color: rgba(255,255,255,0.94); color: var(--pink-deep);
      box-shadow: 0 8px 18px -12px rgba(214,82,138,0.42);
    }
    .nav-count { font-size: 11.5px; font-weight: 700; color: var(--ink-muted); }
    .nav-btn.active .nav-count { color: var(--pink-deep); }
    .nav-count.accent { padding: 2px 7px; border-radius: var(--radius-pill); background: linear-gradient(135deg, #f379ae, #e3508e); color: #fff; }
    .sidebar-footer { margin-top: auto; display: flex; flex-direction: column; gap: 8px; }
    .user-chip {
      padding: 9px 12px; border-radius: var(--radius-md); background: rgba(255,255,255,0.48);
      border: 1px solid rgba(255,255,255,0.75); display: flex; align-items: center; justify-content: space-between; gap: 6px;
      font-size: 12px; color: var(--ink-soft);
    }
    .user-chip span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-weight: 600; }
    .logout-link { border: none; background: transparent; color: var(--pink-deep); font-size: 11.5px; font-weight: 700; cursor: pointer; flex-shrink: 0; }

    .liquid-btn {
      display: inline-flex; align-items: center; justify-content: center; gap: 6px;
      padding: 10px 16px; border-radius: var(--radius-pill); font-size: 13.5px; font-weight: 600;
      cursor: pointer; border: 1px solid rgba(255,255,255,0.82); transition: all 0.2s ease; text-decoration: none;
    }
    .liquid-btn.full { width: 100%; }
    .liquid-btn.small { padding: 6px 12px; font-size: 12.5px; }
    .liquid-btn.primary {
      background: linear-gradient(135deg, #f47ab0 0%, #e45290 100%); color: #fff;
      border-color: rgba(255,255,255,0.48);
      box-shadow: 0 10px 22px -10px rgba(228,82,144,0.65), inset 0 1px 1px rgba(255,255,255,0.6);
    }
    .liquid-btn.primary:hover { transform: translateY(-1px); }
    .liquid-btn.soft { background: rgba(255,255,255,0.72); color: var(--pink-deep); }
    .liquid-btn.ghost { background: rgba(255,255,255,0.35); color: var(--ink-soft); }

    .main-area { min-width: 0; display: flex; flex-direction: column; }
    .view { display: none; flex-direction: column; gap: 16px; animation: fadeIn 0.22s ease; }
    .view.active { display: flex; }
    @keyframes fadeIn { from { opacity: 0; transform: translateY(5px); } to { opacity: 1; transform: translateY(0); } }

    .toolbar {
      display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap;
      gap: 10px; padding: 10px 14px; border-radius: var(--radius-pill);
    }
    .search-wrap { display: flex; align-items: center; gap: 8px; flex: 1; min-width: 190px; padding: 4px 10px; }
    .search-ico { font-size: 18px; color: var(--ink-muted); line-height: 1; }
    .search-wrap input { border: none; outline: none; background: transparent; width: 100%; font-size: 14px; color: var(--ink); }
    .clear-btn { border: none; background: transparent; color: var(--ink-muted); cursor: pointer; display: none; }
    .clear-btn.visible { display: inline; }
    .toolbar-filters { display: flex; align-items: center; flex-wrap: wrap; gap: 8px; }
    .seg-group {
      display: inline-flex; background: rgba(255,255,255,0.42); padding: 3px;
      border-radius: var(--radius-pill); border: 1px solid rgba(255,255,255,0.72);
    }
    .seg {
      border: none; background: transparent; color: var(--ink-soft); font-size: 12.5px; font-weight: 600;
      padding: 5px 12px; border-radius: var(--radius-pill); cursor: pointer;
    }
    .seg.active { background: #fff; color: var(--pink-deep); box-shadow: 0 3px 10px -4px rgba(196,86,138,0.35); }
    .glass-select, .glass-input {
      padding: 7px 12px; border-radius: var(--radius-pill); border: 1px solid rgba(255,255,255,0.82);
      background: rgba(255,255,255,0.62); color: var(--ink); font-size: 13px; outline: none; font-family: inherit;
    }
    .toolbar .glass-select { max-width: 155px; }
    .auth-card .glass-input, .modal .glass-input, .modal .glass-select {
      border-radius: var(--radius-md); padding: 11px 14px; font-size: 14px; width: 100%;
    }
    .icon-pill {
      width: 32px; height: 32px; border-radius: 50%; border: 1px solid rgba(255,255,255,0.82);
      background: rgba(255,255,255,0.55); color: var(--ink-soft); font-size: 14px;
      display: grid; place-items: center; cursor: pointer; text-decoration: none;
    }
    .icon-pill.active { background: linear-gradient(135deg, #f37ab0, #e3508e); color: #fff; border-color: transparent; }
    .toggle-clean { display: inline-flex; align-items: center; gap: 6px; font-size: 12.5px; font-weight: 600; color: var(--ink-soft); cursor: pointer; }
    .toggle-clean input { accent-color: var(--pink); }

    .word-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(280px, 1fr)); gap: 14px; }
    .word-card { padding: 18px 20px; border-radius: var(--radius-lg); display: flex; flex-direction: column; gap: 8px; transition: transform 0.2s ease; }
    .word-card:hover { transform: translateY(-2px); }
    .wc-top { display: flex; align-items: flex-start; justify-content: space-between; gap: 8px; }
    .wc-reading { display: block; font-size: 12px; color: var(--pink-deep); font-weight: 600; min-height: 16px; }
    .wc-word { font-size: 25px; font-weight: 700; line-height: 1.2; }
    .wc-actions { display: flex; gap: 4px; opacity: 0.45; transition: opacity 0.18s; }
    .word-card:hover .wc-actions { opacity: 1; }
    .icon-btn {
      width: 28px; height: 28px; border-radius: 50%; border: none; background: rgba(255,255,255,0.68);
      color: var(--ink-soft); cursor: pointer; display: grid; place-items: center; font-size: 13px;
    }
    .icon-btn:hover { background: #fff; color: var(--pink-deep); }
    .icon-btn.starred { color: #e69d00; opacity: 1; }
    .wc-meaning { font-size: 14.5px; line-height: 1.48; }
    .wc-context { font-size: 12.5px; line-height: 1.45; color: var(--ink-soft); font-style: italic; }
    .wc-meta { margin-top: auto; padding-top: 8px; display: flex; align-items: center; justify-content: space-between; gap: 8px; font-size: 11.5px; color: var(--ink-muted); }
    .tag-pill { padding: 3px 9px; border-radius: var(--radius-pill); font-size: 11px; font-weight: 600; background: rgba(230,91,147,0.11); color: var(--pink-deep); }

    .timeline-list { display: flex; flex-direction: column; gap: 18px; }
    .day-group { display: flex; flex-direction: column; gap: 12px; }
    .day-header { display: flex; align-items: center; justify-content: space-between; padding: 0 4px; }
    .day-title { display: flex; align-items: center; gap: 8px; }
    .day-title h3 { font-size: 15.5px; font-weight: 700; }

    .topic-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 14px; }
    .topic-card { padding: 18px 20px; border-radius: var(--radius-lg); display: flex; flex-direction: column; gap: 12px; }
    .topic-head { display: flex; align-items: center; justify-content: space-between; gap: 8px; }
    .topic-name { font-size: 15px; font-weight: 700; display: flex; align-items: center; gap: 8px; }
    .topic-previews { display: flex; flex-wrap: wrap; gap: 6px; }
    .preview-chip { font-size: 12.5px; color: var(--ink-soft); background: rgba(255,255,255,0.56); padding: 3px 9px; border-radius: var(--radius-pill); }
    .topic-actions { display: flex; gap: 8px; margin-top: auto; }

    .fc-stage { display: flex; flex-direction: column; align-items: center; gap: 18px; padding: 14px 0; }
    .fc-progress-wrap { width: 100%; max-width: 560px; display: flex; align-items: center; gap: 12px; }
    .fc-progress-text { font-size: 12.5px; font-weight: 700; color: var(--ink-soft); white-space: nowrap; }
    .fc-progress-bar { flex: 1; height: 6px; border-radius: var(--radius-pill); background: rgba(255,255,255,0.55); overflow: hidden; }
    .fc-progress-fill { height: 100%; width: 0%; background: linear-gradient(90deg, #f792c2, #e45290); transition: width 0.3s ease; }
    .flashcard-scene { width: 100%; max-width: 560px; height: 340px; perspective: 1200px; cursor: pointer; }
    .flashcard { width: 100%; height: 100%; position: relative; transform-style: preserve-3d; transition: transform 0.56s cubic-bezier(0.22,1,0.36,1); }
    .flashcard.flipped { transform: rotateY(180deg); }
    .fc-face {
      position: absolute; inset: 0; backface-visibility: hidden; -webkit-backface-visibility: hidden;
      padding: 22px 26px; display: flex; flex-direction: column; justify-content: space-between; border-radius: 28px;
    }
    .fc-back { transform: rotateY(180deg); }
    .fc-top { display: flex; align-items: center; justify-content: space-between; }
    .fc-pill { font-size: 12px; font-weight: 600; color: var(--pink-deep); }
    .fc-center { text-align: center; display: flex; flex-direction: column; align-items: center; gap: 6px; }
    .fc-reading { font-size: 18px; color: var(--pink-deep); font-weight: 600; min-height: 24px; }
    .fc-word { font-size: 52px; font-weight: 800; }
    .fc-back-body { display: flex; flex-direction: column; gap: 10px; }
    .fc-back-head { display: flex; align-items: baseline; gap: 10px; flex-wrap: wrap; }
    .fc-back-word { font-size: 30px; font-weight: 800; }
    .fc-back-reading { font-size: 16px; color: var(--pink-deep); font-weight: 600; }
    .fc-meaning { font-size: 18px; font-weight: 600; line-height: 1.45; }
    .fc-context { font-size: 14px; color: var(--ink-soft); font-style: italic; line-height: 1.5; }
    .fc-hint { text-align: center; font-size: 11.5px; color: var(--ink-muted); }
    .fc-rating-row { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; width: 100%; max-width: 560px; }
    .rate-btn {
      padding: 13px; border-radius: var(--radius-pill); border: 1px solid rgba(255,255,255,0.85);
      background: rgba(255,255,255,0.66); font-weight: 700; font-size: 14px; cursor: pointer; transition: all 0.18s;
    }
    .rate-btn:hover { transform: translateY(-2px); background: #fff; }
    .rate-btn.r1 { color: #c02658; }
    .rate-btn.r4 { color: #167a52; }

    .empty-state { grid-column: 1 / -1; padding: 48px 20px; text-align: center; display: flex; flex-direction: column; align-items: center; gap: 10px; }
    .modal-backdrop {
      position: fixed; inset: 0; background: rgba(74,30,52,0.22); backdrop-filter: blur(8px);
      display: none; align-items: center; justify-content: center; padding: 20px; z-index: 100;
    }
    .modal-backdrop.open { display: flex; }
    .modal { width: 100%; max-width: 460px; padding: 20px 22px; display: flex; flex-direction: column; gap: 14px; }
    .modal-head, .modal-foot { display: flex; align-items: center; justify-content: space-between; gap: 10px; }
    .modal-foot { justify-content: flex-end; }
    .modal-body { display: flex; flex-direction: column; gap: 10px; }
    .lookup-row { display: flex; gap: 8px; }
    .lookup-row input { flex: 1; }
    .form-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }

    .toast {
      position: fixed; bottom: 22px; right: 22px; padding: 10px 16px; border-radius: var(--radius-pill);
      font-size: 13px; font-weight: 600; color: var(--pink-deep); opacity: 0; transform: translateY(10px);
      pointer-events: none; transition: all 0.22s ease; z-index: 200;
    }
    .toast.show { opacity: 1; transform: translateY(0); }

    @media (max-width: 860px) {
      .app-shell { grid-template-columns: 1fr; padding: 14px; }
      .sidebar { position: static; height: auto; }
      .nav-list { flex-direction: row; overflow-x: auto; }
      .nav-btn { justify-content: center; gap: 6px; white-space: nowrap; }
    }
  </style>
</head>
<body>
  <div class="liquid-bg" aria-hidden="true">
    <div class="orb orb-1"></div>
    <div class="orb orb-2"></div>
    <div class="orb orb-3"></div>
  </div>

  <!-- AUTH SCREEN -->
  <section class="auth-screen" id="auth-screen">
    <div class="auth-wrap">
      <div class="auth-logo">🌸</div>
      <div class="auth-head">
        <h1>Sakura Kotoba</h1>
        <p>Đồng bộ kho từ vựng &amp; thẻ ghi nhớ từ phim IINA, Web và Android</p>
      </div>
      <div class="auth-card glass-panel">
        <div class="auth-tabs">
          <button class="auth-tab active" id="tab-login">Đăng nhập</button>
          <button class="auth-tab" id="tab-register">Đăng ký</button>
        </div>
        <input type="email" id="auth-email" class="glass-input" placeholder="Email của bạn" autocomplete="email" />
        <input type="password" id="auth-pass" class="glass-input" placeholder="Mật khẩu (tối thiểu 6 ký tự)" autocomplete="current-password" />
        <input type="password" id="auth-confirm" class="glass-input" placeholder="Nhập lại mật khẩu" style="display:none" />
        <div class="auth-error" id="auth-error"></div>
        <button class="liquid-btn primary full" id="btn-auth-submit">Đăng nhập</button>
      </div>
    </div>
  </section>

  <!-- MAIN APP -->
  <div class="app-shell" id="app-shell">
    <aside class="sidebar glass-panel">
      <div class="brand">
        <span class="brand-mark">🌸</span>
        <h1>Sakura Kotoba</h1>
        <span class="dot-live" title="Cloudflare D1"></span>
      </div>

      <nav class="nav-list">
        <button class="nav-btn active" data-view="library">
          <span>Từ vựng</span>
          <span class="nav-count" id="nav-count-all">0</span>
        </button>
        <button class="nav-btn" data-view="dates">
          <span>Theo ngày</span>
          <span class="nav-count" id="nav-count-today">0</span>
        </button>
        <button class="nav-btn" data-view="topics">
          <span>Chủ đề</span>
          <span class="nav-count" id="nav-count-topics">0</span>
        </button>
        <button class="nav-btn" data-view="flashcards">
          <span>Thẻ nhớ</span>
          <span class="nav-count accent" id="nav-count-due">0</span>
        </button>
      </nav>

      <div class="sidebar-footer">
        <button class="liquid-btn primary full" id="btn-open-add">＋ Thêm từ</button>
        <div class="user-chip">
          <span id="sidebar-email"></span>
          <button class="logout-link" id="btn-logout">Thoát</button>
        </div>
      </div>
    </aside>

    <main class="main-area">
      <section class="view active" id="view-library">
        <div class="toolbar glass-panel">
          <div class="search-wrap">
            <span class="search-ico">⌕</span>
            <input type="text" id="search-input" placeholder="Tìm từ, cách đọc, nghĩa..." autocomplete="off" />
            <button class="clear-btn" id="btn-clear-search">✕</button>
          </div>
          <div class="toolbar-filters">
            <div class="seg-group" id="source-filter">
              <button class="seg active" data-source="all">Tất cả</button>
              <button class="seg" data-source="iina">Phim</button>
              <button class="seg" data-source="web">Web</button>
            </div>
            <select id="topic-select" class="glass-select"><option value="all">Mọi chủ đề</option></select>
            <select id="movie-select" class="glass-select"><option value="all">Mọi phim</option></select>
            <button class="icon-pill" id="btn-filter-starred" title="Yêu thích">★</button>
          </div>
        </div>
        <div class="word-grid" id="word-grid"></div>
      </section>

      <section class="view" id="view-dates">
        <div class="timeline-list" id="timeline-list"></div>
      </section>

      <section class="view" id="view-topics">
        <div class="topic-grid" id="topic-grid"></div>
      </section>

      <section class="view" id="view-flashcards">
        <div class="toolbar glass-panel">
          <div class="toolbar-filters">
            <select id="fc-deck-mode" class="glass-select">
              <option value="due">Cần ôn hôm nay</option>
              <option value="all">Tất cả từ</option>
              <option value="starred">Yêu thích</option>
              <option value="iina">Từ phim</option>
              <option value="web">Từ web</option>
            </select>
            <select id="fc-topic-filter" class="glass-select"><option value="all">Mọi chủ đề</option></select>
            <select id="fc-movie-filter" class="glass-select"><option value="all">Mọi phim</option></select>
            <select id="fc-date-filter" class="glass-select"><option value="all">Mọi ngày</option></select>
          </div>
          <div class="toolbar-filters">
            <label class="toggle-clean"><input type="checkbox" id="fc-show-furigana" checked /><span>Furigana</span></label>
            <button class="icon-pill" id="fc-shuffle" title="Xáo thẻ">⇄</button>
            <button class="icon-pill" id="btn-export-anki" title="Xuất Anki (.tsv)">⬇</button>
          </div>
        </div>

        <div class="fc-stage" id="fc-stage">
          <div class="fc-progress-wrap">
            <div class="fc-progress-text" id="fc-progress-text">0 / 0</div>
            <div class="fc-progress-bar"><div class="fc-progress-fill" id="fc-progress-fill"></div></div>
          </div>

          <div class="flashcard-scene" id="flashcard-scene">
            <div class="flashcard" id="flashcard">
              <div class="fc-face fc-front glass-panel">
                <div class="fc-top">
                  <span class="fc-pill" id="fc-front-topic"></span>
                  <button class="icon-btn" id="fc-speak-front" title="Phát âm">🔊</button>
                </div>
                <div class="fc-center">
                  <div class="fc-reading" id="fc-front-reading"></div>
                  <div class="fc-word" id="fc-front-word"></div>
                </div>
                <div class="fc-hint">Chạm hoặc phím Space để lật</div>
              </div>

              <div class="fc-face fc-back glass-panel">
                <div class="fc-top">
                  <span class="fc-pill" id="fc-back-topic"></span>
                  <button class="icon-btn" id="fc-speak-back" title="Phát âm">🔊</button>
                </div>
                <div class="fc-back-body">
                  <div class="fc-back-head">
                    <span class="fc-back-word" id="fc-back-word"></span>
                    <span class="fc-back-reading" id="fc-back-reading"></span>
                  </div>
                  <div class="fc-meaning" id="fc-back-meaning"></div>
                  <div class="fc-context" id="fc-back-context"></div>
                </div>
                <div class="fc-hint">Phím ← (Chưa thuộc) · → (Đã thuộc)</div>
              </div>
            </div>
          </div>

          <div class="fc-rating-row" id="fc-rating-row">
            <button class="rate-btn r1" data-q="1">✕ Chưa thuộc</button>
            <button class="rate-btn r4" data-q="4">✓ Đã thuộc</button>
          </div>
        </div>
      </section>
    </main>
  </div>

  <!-- Add Modal -->
  <div class="modal-backdrop" id="add-modal">
    <div class="modal glass-panel">
      <div class="modal-head">
        <h3>Thêm từ mới</h3>
        <button class="icon-btn" id="btn-close-modal">✕</button>
      </div>
      <div class="modal-body">
        <div class="lookup-row">
          <input type="text" id="input-word" class="glass-input" placeholder="Nhập từ tiếng Nhật (VD: 支え合う)..." />
          <button class="liquid-btn primary" id="btn-auto-lookup">Tra</button>
        </div>
        <div class="form-grid">
          <input type="text" id="input-reading" class="glass-input" placeholder="Cách đọc (Furigana)" />
          <select id="input-topic" class="glass-select"></select>
        </div>
        <input type="text" id="input-meaning" class="glass-input" placeholder="Nghĩa tiếng Việt" />
        <textarea id="input-context" class="glass-input" rows="2" placeholder="Câu ví dụ (không bắt buộc)"></textarea>
      </div>
      <div class="modal-foot">
        <button class="liquid-btn ghost" id="btn-cancel-modal">Hủy</button>
        <button class="liquid-btn primary" id="btn-save-word">Lưu thẻ</button>
      </div>
    </div>
  </div>

  <div class="toast glass-panel" id="toast"></div>

  <script>
    const ALL_TOPICS = [
      "Cảm xúc & Tâm trạng", "Giao tiếp & Đời sống", "Học tập & Công việc",
      "Ẩm thực & Ăn uống", "Thời gian & Tự nhiên", "Di chuyển & Địa điểm",
      "Hành động & Miêu tả", "Khác"
    ];
    const TOPIC_ICONS = {
      "Cảm xúc & Tâm trạng": "🌸", "Giao tiếp & Đời sống": "💬", "Học tập & Công việc": "📚",
      "Ẩm thực & Ăn uống": "🍡", "Thời gian & Tự nhiên": "🌤️", "Di chuyển & Địa điểm": "🚃",
      "Hành động & Miêu tả": "✨", "Khác": "🎀"
    };

    const state = {
      token: localStorage.getItem("sakura_token") || "",
      email: localStorage.getItem("sakura_email") || "",
      isRegister: false,
      view: "library",
      words: [],
      search: "", source: "all", topic: "all", movie: "all", starredOnly: false,
      fcDeck: [], fcIndex: 0, fcFlipped: false,
      fcMode: "due", fcTopic: "all", fcMovie: "all", fcDate: "all",
    };

    const $ = (s) => document.querySelector(s);
    const $$ = (s) => Array.from(document.querySelectorAll(s));
    let currentAudio = null;

    function showToast(msg) {
      const el = $("#toast");
      el.textContent = msg;
      el.classList.add("show");
      clearTimeout(showToast._t);
      showToast._t = setTimeout(() => el.classList.remove("show"), 2200);
    }

    function esc(str = "") {
      return String(str).replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;");
    }

    function pickFemaleJapaneseVoice() {
      if (!("speechSynthesis" in window)) return null;
      const voices = window.speechSynthesis.getVoices() || [];
      const jaVoices = voices.filter((v) => (v.lang || "").toLowerCase().startsWith("ja"));
      if (!jaVoices.length) return null;
      const femaleHints = ["kyoko", "o-ren", "nanami", "haruka", "sayaka", "ayumi", "female", "google 日本語"];
      for (const hint of femaleHints) {
        const match = jaVoices.find((v) => (v.name || "").toLowerCase().includes(hint));
        if (match) return match;
      }
      return jaVoices[0];
    }

    function speakJapanese(text) {
      if (!text || !("speechSynthesis" in window)) return;
      window.speechSynthesis.cancel();
      const u = new SpeechSynthesisUtterance(text);
      u.lang = "ja-JP";
      u.rate = 0.92;
      const voice = pickFemaleJapaneseVoice();
      if (voice) u.voice = voice;
      window.speechSynthesis.speak(u);
    }

    function cleanMovieName(t = "") { return t.replace(/\\.(mkv|mp4|avi|mov|webm|m4v)$/i, "").trim(); }
    function cleanMeaning(m = "") {
      const s = m.trim();
      const idx = s.indexOf(" (");
      if (idx > 0 && s.endsWith(")")) { const vi = s.slice(0, idx).trim(); if (vi) return vi; }
      return s || "Chưa có nghĩa";
    }
    function formatDate(iso) {
      if (!iso) return "";
      const today = new Date().toISOString().slice(0, 10);
      const yest = new Date(Date.now() - 86400000).toISOString().slice(0, 10);
      if (iso === today) return "Hôm nay";
      if (iso === yest) return "Hôm qua";
      const [y, m, d] = iso.split("-");
      return d && m && y ? d + "/" + m + "/" + y : iso;
    }
    function shortDate(iso) {
      if (!iso) return "";
      const [, m, d] = iso.split("-");
      return d && m ? d + "/" + m : iso;
    }

    async function api(path, opts = {}) {
      const headers = { "Content-Type": "application/json", ...(opts.headers || {}) };
      if (state.token) headers["Authorization"] = "Bearer " + state.token;
      const res = await fetch(path, { ...opts, headers });
      const data = await res.json().catch(() => ({}));
      if (res.status === 401 && state.token) {
        logout();
      }
      return data;
    }

    function showAuthScreen() {
      $("#auth-screen").style.display = "flex";
      $("#app-shell").classList.remove("visible");
    }

    function showAppShell() {
      $("#auth-screen").style.display = "none";
      $("#app-shell").classList.add("visible");
      $("#sidebar-email").textContent = state.email;
    }

    function logout() {
      state.token = "";
      state.email = "";
      state.words = [];
      localStorage.removeItem("sakura_token");
      localStorage.removeItem("sakura_email");
      showAuthScreen();
    }

    async function refreshWords() {
      const res = await api("/api/words");
      if (!res.ok) return;
      state.words = res.words || [];
      updateCountsAndSelects();
      renderCurrentView();
    }

    function updateCountsAndSelects() {
      const today = new Date().toISOString().slice(0, 10);
      const total = state.words.length;
      const todayCnt = state.words.filter((w) => w.created_date === today).length;
      const dueCnt = state.words.filter((w) => !w.next_review_at || w.next_review_at <= today).length;
      const topicsSet = new Set(state.words.map((w) => w.topic || "Khác"));

      $("#nav-count-all").textContent = total;
      $("#nav-count-today").textContent = todayCnt;
      $("#nav-count-topics").textContent = topicsSet.size;
      $("#nav-count-due").textContent = dueCnt;

      const topicOpts = '<option value="all">Mọi chủ đề</option>' + ALL_TOPICS.map((t) => '<option value="' + esc(t) + '">' + esc(t) + '</option>').join("");
      const prevT = $("#topic-select").value || "all";
      $("#topic-select").innerHTML = topicOpts; $("#topic-select").value = prevT;
      const prevFcT = $("#fc-topic-filter").value || "all";
      $("#fc-topic-filter").innerHTML = topicOpts; $("#fc-topic-filter").value = prevFcT;
      $("#input-topic").innerHTML = ALL_TOPICS.map((t) => '<option value="' + esc(t) + '">' + esc(t) + '</option>').join("");

      const movieMap = new Map();
      for (const w of state.words) {
        if (w.source === "iina" && w.source_title) movieMap.set(w.source_title, (movieMap.get(w.source_title) || 0) + 1);
      }
      const movieOpts = '<option value="all">Mọi phim</option>' + Array.from(movieMap.entries()).map(([m, c]) => '<option value="' + esc(m) + '">' + esc(cleanMovieName(m)) + ' (' + c + ')</option>').join("");
      const prevM = $("#movie-select").value || "all";
      $("#movie-select").innerHTML = movieOpts; $("#movie-select").value = movieMap.has(prevM) ? prevM : "all";
      const prevFcM = $("#fc-movie-filter").value || "all";
      $("#fc-movie-filter").innerHTML = movieOpts; $("#fc-movie-filter").value = movieMap.has(prevFcM) ? prevFcM : "all";

      const dateMap = new Map();
      for (const w of state.words) { if (w.created_date) dateMap.set(w.created_date, (dateMap.get(w.created_date) || 0) + 1); }
      const dates = Array.from(dateMap.entries()).sort((a, b) => b[0].localeCompare(a[0]));
      const prevD = $("#fc-date-filter").value || "all";
      $("#fc-date-filter").innerHTML = '<option value="all">Mọi ngày</option>' + dates.map(([d, c]) => '<option value="' + esc(d) + '">' + formatDate(d) + ' (' + c + ')</option>').join("");
      $("#fc-date-filter").value = dateMap.has(prevD) ? prevD : "all";
    }

    function getFilteredWords() {
      const q = state.search.trim().toLowerCase();
      return state.words.filter((w) => {
        if (state.source !== "all" && w.source !== state.source) return false;
        if (state.topic !== "all" && w.topic !== state.topic) return false;
        if (state.movie !== "all" && w.source_title !== state.movie) return false;
        if (state.starredOnly && !w.starred) return false;
        if (q) {
          const hay = (w.word + " " + w.reading + " " + w.meaning + " " + w.context_sentence + " " + w.topic + " " + w.source_title).toLowerCase();
          if (!hay.includes(q)) return false;
        }
        return true;
      });
    }

    function renderWordCard(w) {
      const srcIcon = w.source === "iina" ? "🎬" : w.source === "web" ? "🌐" : "✍️";
      const mv = w.source === "iina" && w.source_title ? cleanMovieName(w.source_title).slice(0, 22) + (cleanMovieName(w.source_title).length > 22 ? "… · " : " · ") : "";
      return '<article class="word-card glass-panel">' +
        '<div class="wc-top"><div><span class="wc-reading">' + esc(w.reading) + '</span><div class="wc-word">' + esc(w.word) + '</div></div>' +
        '<div class="wc-actions">' +
          '<button class="icon-btn btn-speak" data-word="' + esc(w.word) + '" title="Phát âm">🔊</button>' +
          '<button class="icon-btn btn-star ' + (w.starred ? "starred" : "") + '" data-word="' + esc(w.word) + '" data-starred="' + (w.starred ? 1 : 0) + '">★</button>' +
          '<button class="icon-btn btn-del" data-word="' + esc(w.word) + '">✕</button>' +
        '</div></div>' +
        '<div class="wc-meaning">' + esc(cleanMeaning(w.meaning)) + '</div>' +
        (w.context_sentence ? '<div class="wc-context">“' + esc(w.context_sentence) + '”</div>' : '') +
        '<div class="wc-meta"><span class="tag-pill">' + esc(w.topic || "Khác") + '</span><span>' + srcIcon + ' ' + esc(mv) + shortDate(w.created_date) + '</span></div>' +
      '</article>';
    }

    function bindCardActions(root) {
      root.querySelectorAll(".btn-speak").forEach((b) => b.addEventListener("click", () => speakJapanese(b.dataset.word)));
      root.querySelectorAll(".btn-star").forEach((b) => b.addEventListener("click", async () => {
        const next = b.dataset.starred === "1" ? 0 : 1;
        await api("/api/words/" + encodeURIComponent(b.dataset.word), { method: "PATCH", body: JSON.stringify({ starred: next }) });
        await refreshWords();
      }));
      root.querySelectorAll(".btn-del").forEach((b) => b.addEventListener("click", async () => {
        await api("/api/words/" + encodeURIComponent(b.dataset.word), { method: "DELETE" });
        showToast("Đã xóa từ");
        await refreshWords();
      }));
    }

    function renderLibrary() {
      const grid = $("#word-grid");
      const list = getFilteredWords();
      if (!list.length) {
        grid.innerHTML = '<div class="empty-state glass-panel"><h3>Chưa có từ vựng nào</h3><p>Tra từ trên IINA, Chrome Extension hoặc bấm ＋ Thêm từ để bắt đầu.</p></div>';
        return;
      }
      grid.innerHTML = list.map(renderWordCard).join("");
      bindCardActions(grid);
    }

    function renderTimeline() {
      const c = $("#timeline-list");
      if (!state.words.length) { c.innerHTML = '<div class="empty-state glass-panel"><h3>Chưa có nhật ký theo ngày</h3></div>'; return; }
      const grouped = new Map();
      for (const w of state.words) { const k = w.created_date || "Khác"; if (!grouped.has(k)) grouped.set(k, []); grouped.get(k).push(w); }
      c.innerHTML = Array.from(grouped.entries()).map(([d, items]) =>
        '<div class="day-group"><div class="day-header"><div class="day-title"><h3>' + formatDate(d) + '</h3><span class="tag-pill">' + items.length + ' từ</span></div>' +
        '<button class="liquid-btn soft small btn-study-day" data-date="' + esc(d) + '">Ôn ngày này</button></div>' +
        '<div class="word-grid">' + items.map(renderWordCard).join("") + '</div></div>'
      ).join("");
      bindCardActions(c);
      c.querySelectorAll(".btn-study-day").forEach((b) => b.addEventListener("click", () => {
        state.fcMode = "all"; state.fcTopic = "all"; state.fcMovie = "all"; state.fcDate = b.dataset.date;
        $("#fc-deck-mode").value = "all"; $("#fc-topic-filter").value = "all"; $("#fc-movie-filter").value = "all"; $("#fc-date-filter").value = b.dataset.date;
        switchView("flashcards");
      }));
    }

    function renderTopics() {
      const g = $("#topic-grid");
      const byTopic = new Map();
      for (const w of state.words) { const t = w.topic || "Khác"; if (!byTopic.has(t)) byTopic.set(t, []); byTopic.get(t).push(w); }
      const pop = ALL_TOPICS.filter((t) => (byTopic.get(t) || []).length > 0);
      const list = pop.length ? pop : ALL_TOPICS;
      g.innerHTML = list.map((t) => {
        const items = byTopic.get(t) || [];
        const pre = items.slice(0, 5).map((i) => '<span class="preview-chip">' + esc(i.word) + '</span>').join("");
        return '<div class="topic-card glass-panel"><div class="topic-head"><div class="topic-name"><span>' + (TOPIC_ICONS[t] || "🎀") + '</span><span>' + esc(t) + '</span></div><span class="tag-pill">' + items.length + '</span></div>' +
          '<div class="topic-previews">' + (pre || '<span class="preview-chip">Trống</span>') + '</div>' +
          '<div class="topic-actions"><button class="liquid-btn ghost small btn-vt" data-topic="' + esc(t) + '">Xem</button><button class="liquid-btn primary small btn-st" data-topic="' + esc(t) + '" ' + (items.length ? "" : "disabled") + '>Học thẻ</button></div></div>';
      }).join("");
      g.querySelectorAll(".btn-vt").forEach((b) => b.addEventListener("click", () => { state.topic = b.dataset.topic; $("#topic-select").value = state.topic; switchView("library"); }));
      g.querySelectorAll(".btn-st").forEach((b) => b.addEventListener("click", () => {
        state.fcMode = "all"; state.fcTopic = b.dataset.topic; state.fcMovie = "all"; state.fcDate = "all";
        $("#fc-deck-mode").value = "all"; $("#fc-topic-filter").value = b.dataset.topic; $("#fc-movie-filter").value = "all"; $("#fc-date-filter").value = "all";
        switchView("flashcards");
      }));
    }

    function buildDeck() {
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
      state.fcIndex = 0; state.fcFlipped = false;
      renderFlashcard();
    }

    function renderFlashcard() {
      const scene = $("#flashcard-scene"), row = $("#fc-rating-row");
      $("#flashcard").classList.remove("flipped"); state.fcFlipped = false;
      const total = state.fcDeck.length;
      if (!total) {
        $("#fc-progress-text").textContent = "Xong!";
        $("#fc-progress-fill").style.width = "100%";
        scene.style.display = "none"; row.style.display = "none";
        let box = $("#fc-empty");
        if (!box) { box = document.createElement("div"); box.id = "fc-empty"; box.className = "empty-state glass-panel"; $("#fc-stage").appendChild(box); }
        box.style.display = "flex";
        box.innerHTML = '<h3>Đã hoàn thành bộ thẻ 🌸</h3><button class="liquid-btn primary" id="btn-fc-all">Ôn tất cả từ</button>';
        $("#btn-fc-all").addEventListener("click", () => { state.fcMode = "all"; $("#fc-deck-mode").value = "all"; buildDeck(); });
        return;
      }
      if ($("#fc-empty")) $("#fc-empty").style.display = "none";
      scene.style.display = "block"; row.style.display = "grid";
      const w = state.fcDeck[Math.min(state.fcIndex, total - 1)];
      $("#fc-progress-text").textContent = (state.fcIndex + 1) + " / " + total;
      $("#fc-progress-fill").style.width = Math.round(((state.fcIndex + 1) / total) * 100) + "%";
      const showF = $("#fc-show-furigana").checked;
      $("#fc-front-topic").textContent = w.topic || "";
      $("#fc-front-reading").textContent = showF ? (w.reading || "") : "";
      $("#fc-front-word").textContent = w.word;
      $("#fc-back-topic").textContent = w.topic || "";
      $("#fc-back-word").textContent = w.word;
      $("#fc-back-reading").textContent = w.reading || "";
      $("#fc-back-meaning").textContent = cleanMeaning(w.meaning);
      $("#fc-back-context").textContent = w.context_sentence ? "“" + w.context_sentence + "”" : "";
    }

    async function rateCard(quality) {
      if (!state.fcDeck.length) return;
      const w = state.fcDeck[state.fcIndex];
      await api("/api/words/" + encodeURIComponent(w.word) + "/review", { method: "POST", body: JSON.stringify({ quality }) });
      if (quality === 1) state.fcDeck.push(w);
      state.fcDeck.splice(state.fcIndex, 1);
      if (state.fcIndex >= state.fcDeck.length) state.fcIndex = 0;
      renderFlashcard();
      const res = await api("/api/words");
      if (res.ok) { state.words = res.words || []; updateCountsAndSelects(); }
    }

    function renderCurrentView() {
      if (state.view === "library") renderLibrary();
      else if (state.view === "dates") renderTimeline();
      else if (state.view === "topics") renderTopics();
      else if (state.view === "flashcards") buildDeck();
    }

    function switchView(v) {
      state.view = v;
      $$(".nav-btn").forEach((b) => b.classList.toggle("active", b.dataset.view === v));
      $$(".view").forEach((s) => s.classList.toggle("active", s.id === "view-" + v));
      renderCurrentView();
    }

    function exportAnki() {
      const lines = state.words.map((r) => {
        const front = r.reading ? r.word + " [" + r.reading + "]" : r.word;
        const back = [r.meaning, r.context_sentence ? "Ví dụ: " + r.context_sentence : ""].filter(Boolean).join("<br>");
        return front + "\\t" + back + "\\t" + (r.topic || "Khac").replace(/\\s+/g, "_");
      }).join("\\n");
      const blob = new Blob([lines], { type: "text/tab-separated-values;charset=utf-8" });
      const a = document.createElement("a");
      a.href = URL.createObjectURL(blob);
      a.download = "sakura-kotoba-anki.tsv";
      a.click();
    }

    // Auth Events
    function setAuthMode(reg) {
      state.isRegister = reg;
      $("#tab-login").classList.toggle("active", !reg);
      $("#tab-register").classList.toggle("active", reg);
      $("#auth-confirm").style.display = reg ? "block" : "none";
      $("#btn-auth-submit").textContent = reg ? "Tạo tài khoản" : "Đăng nhập";
      $("#auth-error").style.display = "none";
    }
    $("#tab-login").addEventListener("click", () => setAuthMode(false));
    $("#tab-register").addEventListener("click", () => setAuthMode(true));

    async function submitAuth() {
      const email = $("#auth-email").value.trim().toLowerCase();
      const pass = $("#auth-pass").value;
      const confirm = $("#auth-confirm").value;
      const errEl = $("#auth-error");
      errEl.style.display = "none";
      if (!email || !email.includes("@")) { errEl.textContent = "Email không hợp lệ."; errEl.style.display = "block"; return; }
      if (pass.length < 6) { errEl.textContent = "Mật khẩu cần ít nhất 6 ký tự."; errEl.style.display = "block"; return; }
      if (state.isRegister && pass !== confirm) { errEl.textContent = "Mật khẩu xác nhận không khớp."; errEl.style.display = "block"; return; }

      $("#btn-auth-submit").textContent = "Đang xử lý...";
      const ep = state.isRegister ? "/api/auth/register" : "/api/auth/login";
      const res = await api(ep, { method: "POST", body: JSON.stringify({ email, password: pass }) });
      $("#btn-auth-submit").textContent = state.isRegister ? "Tạo tài khoản" : "Đăng nhập";
      if (!res.ok) { errEl.textContent = res.error || "Đăng nhập thất bại"; errEl.style.display = "block"; return; }

      state.token = res.token;
      state.email = res.user.email;
      localStorage.setItem("sakura_token", state.token);
      localStorage.setItem("sakura_email", state.email);
      showAppShell();
      await refreshWords();
      showToast("🌸 Chào mừng trở lại!");
    }
    $("#btn-auth-submit").addEventListener("click", submitAuth);
    $("#auth-pass").addEventListener("keydown", (e) => { if (e.key === "Enter" && !state.isRegister) submitAuth(); });
    $("#auth-confirm").addEventListener("keydown", (e) => { if (e.key === "Enter" && state.isRegister) submitAuth(); });
    $("#btn-logout").addEventListener("click", logout);

    // App Events
    $$(".nav-btn").forEach((b) => b.addEventListener("click", () => switchView(b.dataset.view)));
    $("#search-input").addEventListener("input", (e) => { state.search = e.target.value; $("#btn-clear-search").classList.toggle("visible", !!state.search); renderLibrary(); });
    $("#btn-clear-search").addEventListener("click", () => { $("#search-input").value = ""; state.search = ""; $("#btn-clear-search").classList.remove("visible"); renderLibrary(); });
    $$("#source-filter .seg").forEach((b) => b.addEventListener("click", () => { $$("#source-filter .seg").forEach((x) => x.classList.remove("active")); b.classList.add("active"); state.source = b.dataset.source; renderLibrary(); }));
    $("#topic-select").addEventListener("change", (e) => { state.topic = e.target.value; renderLibrary(); });
    $("#movie-select").addEventListener("change", (e) => { state.movie = e.target.value; renderLibrary(); });
    $("#btn-filter-starred").addEventListener("click", (e) => { state.starredOnly = !state.starredOnly; e.currentTarget.classList.toggle("active", state.starredOnly); renderLibrary(); });

    $("#fc-deck-mode").addEventListener("change", (e) => { state.fcMode = e.target.value; buildDeck(); });
    $("#fc-topic-filter").addEventListener("change", (e) => { state.fcTopic = e.target.value; buildDeck(); });
    $("#fc-movie-filter").addEventListener("change", (e) => { state.fcMovie = e.target.value; buildDeck(); });
    $("#fc-date-filter").addEventListener("change", (e) => { state.fcDate = e.target.value; buildDeck(); });
    $("#fc-show-furigana").addEventListener("change", renderFlashcard);
    $("#fc-shuffle").addEventListener("click", () => { state.fcDeck.sort(() => Math.random() - 0.5); state.fcIndex = 0; renderFlashcard(); showToast("Đã xáo thẻ"); });
    $("#btn-export-anki").addEventListener("click", exportAnki);
    $("#flashcard-scene").addEventListener("click", (e) => { if (e.target.closest(".icon-btn")) return; state.fcFlipped = !state.fcFlipped; $("#flashcard").classList.toggle("flipped", state.fcFlipped); });
    $("#fc-speak-front").addEventListener("click", (e) => { e.stopPropagation(); if (state.fcDeck[state.fcIndex]) speakJapanese(state.fcDeck[state.fcIndex].word); });
    $("#fc-speak-back").addEventListener("click", (e) => { e.stopPropagation(); if (state.fcDeck[state.fcIndex]) speakJapanese(state.fcDeck[state.fcIndex].word); });
    $$(".rate-btn").forEach((b) => b.addEventListener("click", () => rateCard(Number(b.dataset.q))));

    document.addEventListener("keydown", (e) => {
      if (state.view !== "flashcards" || $("#add-modal").classList.contains("open")) return;
      if (["INPUT","TEXTAREA","SELECT"].includes(document.activeElement.tagName)) return;
      if (e.code === "Space") { e.preventDefault(); state.fcFlipped = !state.fcFlipped; $("#flashcard").classList.toggle("flipped", state.fcFlipped); }
      else if (e.key === "ArrowLeft") rateCard(1);
      else if (e.key === "ArrowRight") rateCard(4);
    });

    $("#btn-open-add").addEventListener("click", () => {
      $("#input-word").value = ""; $("#input-reading").value = ""; $("#input-meaning").value = ""; $("#input-context").value = "";
      $("#add-modal").classList.add("open"); setTimeout(() => $("#input-word").focus(), 40);
    });
    $("#btn-close-modal").addEventListener("click", () => $("#add-modal").classList.remove("open"));
    $("#btn-cancel-modal").addEventListener("click", () => $("#add-modal").classList.remove("open"));
    $("#btn-auto-lookup").addEventListener("click", async () => {
      const w = $("#input-word").value.trim(); if (!w) return;
      $("#btn-auto-lookup").textContent = "...";
      try {
        const res = await api("/api/lookup?word=" + encodeURIComponent(w));
        if (res.word) $("#input-word").value = res.word;
        $("#input-reading").value = res.reading || "";
        $("#input-meaning").value = res.meaning || "";
        if (res.topic) $("#input-topic").value = res.topic;
      } finally { $("#btn-auto-lookup").textContent = "Tra"; }
    });
    $("#btn-save-word").addEventListener("click", async () => {
      const word = $("#input-word").value.trim(); if (!word) return;
      await api("/api/words", {
        method: "POST",
        body: JSON.stringify({
          word, reading: $("#input-reading").value.trim(), meaning: $("#input-meaning").value.trim(),
          topic: $("#input-topic").value, context_sentence: $("#input-context").value.trim(),
          source: "web", source_title: "Web App",
        }),
      });
      $("#add-modal").classList.remove("open");
      showToast('Đã lưu "' + word + '" 🌸');
      await refreshWords();
    });

    // Boot
    (async () => {
      if (state.token) {
        const me = await api("/api/auth/me");
        if (me.ok) { showAppShell(); await refreshWords(); return; }
      }
      showAuthScreen();
    })();
  </script>
</body>
</html>`;
