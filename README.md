# 🌸 Sakura Kotoba & Sakura Player — Hệ sinh thái Học Tiếng Nhật Qua Phim & Web (v5.1)

**Sakura Kotoba** là bộ công cụ học tiếng Nhật liền mạch đa nền tảng gồm:
- **🎬 Sakura Player (Windows `.exe` & macOS `.app`)**: Trình phát phim độc lập dùng **lõi `libmpv` (cùng lõi với IINA)** tích hợp sẵn **Sakura Subtitle Studio** + **Kho từ vựng & Flashcard** trong cùng 1 ứng dụng duy nhất!
- **Plugin IINA (Sakura Subtitle Studio v4.2)** cho người dùng IINA trên macOS.
- **Chrome Extension**, **Android App**, và **Cloudflare Workers + D1 + Workers AI**.

---

## ✨ Tính năng nổi bật

### 🎬 0. Sakura Player v5.1 — Trình phát phim chuẩn IINA & QuickTime (Windows & macOS)
- **Giao diện chuẩn macOS / IINA & QuickTime Player**:
  - **Thanh điều khiển nổi kính mờ (Floating OSC)** kiểu QuickTime/IINA đặt giữa đáy màn hình, tự ẩn mượt mà khi không rê chuột.
  - **Không còn thanh tiêu đề trắng thừa** (transparent full-size content titlebar trên macOS, hidden titlebar trên Windows) & **tự động đổi Sáng/Tối theo hệ thống (`ThemeMode.system`)**.
  - **Bảng Inspector trượt phải kiểu IINA** gọn gàng với icon đơn sắc chuẩn Apple (không còn giao diện "AI" rườm rà) cùng **biểu tượng ứng dụng mới** thiết kế tối giản theo chuẩn macOS Squircle.
- **Tối ưu hiệu năng 60fps mượt mà (Zero-Lag)**:
  - Bật giải mã phần cứng GPU **`hwdec=auto-safe`** (VideoToolbox trên macOS / D3D11VA trên Windows), bộ đệm `128 MiB`, cô lập `RepaintBoundary` và gỡ hoàn toàn lớp `BackdropFilter` khi HUD ẩn để không gây giật lag khi xem phim 1080p/4K.
- **Phát mọi định dạng phim (lõi `libmpv` nhúng sẵn)**: `.mkv`, `.mp4`, `.avi`, `.mov`, HEVC 10-bit, đa track âm thanh & phụ đề nhúng — kéo thả file vào cửa sổ để xem ngay, không cần cài IINA hay VLC.
- **Phụ đề song ngữ Nhật – Việt tương tác**:
  - Tự động nạp cặp `.ja.sakura.srt` & `.vi.sakura.srt` cạnh phim, đọc phụ đề nhúng trong `.mkv`, hoặc chạy **AI Nghe & Dịch chuẩn cả phim**.
  - Rê chuột hoặc bấm vào bất kỳ chữ Nhật nào để tự tạm dừng phim, tra nghĩa tiếng Việt (tự quy đổi về thể từ điển), nghe phát âm và bấm **`＋ Lưu`** lên Cloud.
  - Bảng Inspector 2 tab (**`Phụ đề`** & **`Giao diện`**): chỉnh độ mờ chữ/nền, 7 font chữ, màu chữ/Furigana, viền chữ (`0–4px`), đổ bóng, 4 kiểu khung (*Không / Nền tối / Kính mờ / Viên thuốc*), viền khung ngoài, 4 mẫu nhanh 1 chạm và kéo thả tự do từng phụ đề (kể cả vào viền đen).
- **Tích hợp sẵn Kho từ vựng & Thẻ ghi nhớ Flashcard** ngay trong cùng ứng dụng, đồng bộ tài khoản Cloud chung với Web, Chrome Extension và Android.

### 🎬 1. Sakura Subtitle Studio cho IINA (macOS)
- **Tự tạo phụ đề Nhật & dịch Việt chuẩn cả bộ phim**:
  - Nghe thoại tiếng Nhật bằng Whisper Large v3 Turbo (`30s` cửa sổ chuẩn) chạy ngầm ổn định, tự phục hồi khi tạm dừng.
  - **Tách câu hoàn chỉnh 3 lớp**: căn biên từ tiếng Nhật + bộ phân tích hình thái **Swift native (`CFStringTokenizer`)** khử triệt để lỗi dính chữ đầu câu sau vào câu trước, lặp mép chunk, cắt ngang giữa từ.
  - Dịch ngữ cảnh tiếng Việt bằng LLM và xuất tự động `.ja.sakura.srt` & `.vi.sakura.srt` ngay cạnh file phim.
- **Đọc phụ đề ảnh BluRay PGS (`jp_pgs_ocr`)**: Chuyển trực tiếp phụ đề ảnh PGS trong file `.mkv` sang chữ Nhật sắc nét bằng Apple Vision (ưu tiên đoạn đang xem).
- **Tra từ điển tức thì & Furigana (`あ`)**:
  - Rê chuột vào bất kỳ từ/cụm ngữ pháp nào để tạm dừng phim, xem phiên âm Furigana, tự quy đổi động từ/tính từ về **thể từ điển (辞書形)**, dịch nghĩa tiếng Việt chuẩn (Mazii + Jisho + D1 cache).
  - Nút **`＋`** lưu thủ công từ vựng kèm câu ngữ cảnh và tên phim lên kho **Sakura Kotoba**.
- **Tùy biến giao diện phụ đề chuyên sâu (`🎨 Giao diện`)**:
  - Chỉnh độc lập hoặc đồng bộ cho **🇯🇵 Phụ đề Nhật** & **🇻🇳 Phụ đề Việt**.
  - **Font chữ** (7 font chuẩn macOS Nhật/Việt: *Hiragino Sans, Maru, Mincho, YuGothic, Klee, Tsukushi*), **độ đậm**, **giãn chữ**, **độ mờ chữ (`20–100%`)**.
  - **Màu chữ**, **màu Furigana**, **viền chữ (`0–4px`)**, **màu viền chữ**, **đổ bóng**.
  - **Khung nền** (*Không / Nền tối / Kính mờ Liquid Glass / Viên thuốc*), **độ mờ nền**, **bo góc**, **độ rộng đệm**, **viền khung ngoài**.
  - 4 mẫu nhanh 1 chạm (*Rạp chiếu*, *Kính mờ Sakura*, *Tối giản*, *Phim Nhật Mincho*) + kéo thả tự do từng phụ đề (kể cả vào viền đen) và chỉnh cỡ chữ riêng từng ngôn ngữ.

### 💻 2. Ứng dụng macOS, Web & Android
- Giao diện **Liquid Glass hồng anh đào** tối giản.
- Tự phân loại từ vựng theo **chủ đề**, **ngày học**, và **tên phim**.
- **Thẻ ghi nhớ Flashcard (SRS)** hỗ trợ vuốt trái (*chưa thuộc*) / vuốt phải (*đã thuộc*) trên Android, phát âm giọng Nhật chuẩn.
- Đồng bộ đa thiết bị qua **Cloudflare Workers + D1**.

---

## 📦 Tải & Cài đặt nhanh (1 chạm)

Tải bản đóng gói sẵn tại mục **[Releases](../../releases/latest)**:

| Gói tải về | Nền tảng | Cách cài đặt |
|---|---|---|
| `Sakura-Player-Windows-x64.zip` | **Windows 10/11 (x64)** | Giải nén và chạy trực tiếp **`sakura_player.exe`** (đã tích hợp sẵn `libmpv-2.dll`, không cần cài IINA) |
| `Sakura-Player-macOS.zip` | **macOS (Apple Silicon & Intel)** | Giải nén và kéo **`Sakura Player.app`** vào `/Applications` |
| `Sakura-IINA-Plugin-v4.2.0.iinaplgz` | **IINA (macOS)** | Mở IINA → `Settings` → `Plugins` → `Install from local package…` chọn file này *(hoặc dùng bản `.zip` bấm đúp `Install-Sakura-IINA.command`)* |
| `Sakura-IINA-Plugin-v4.2.0.zip` | **IINA (macOS)** | Giải nén rồi bấm đúp **`Install-Sakura-IINA.command`**, sau đó `Cmd + Q` mở lại IINA |
| `Sakura-Kotoba-macOS-v4.2.0.zip` | **macOS App** | Giải nén và kéo `Sakura Kotoba.app` vào thư mục `/Applications` |
| `Sakura-Kotoba-Chrome-Extension-v2.0.zip` | **Chrome / Edge / Brave / Arc** | Giải nén → vào `chrome://extensions` → bật **Developer mode** → **Load unpacked** chọn thư mục vừa giải nén |
| `Sakura-Kotoba-Android-v2.0.apk` | **Android (arm64)** | Tải về điện thoại và bấm cài đặt trực tiếp |

### Hoặc cài IINA Plugin trực tiếp từ mã nguồn
```bash
git clone https://github.com/ThLongNg/sakura-kotoba.git
cd sakura-kotoba
chmod +x install-iina-plugin.sh && ./install-iina-plugin.sh
```

---

## 🌐 Có dùng được cho các ứng dụng khác ngoài IINA không?

- **Trình duyệt web (Chrome, Edge, Brave, Arc — xem YouTube, Netflix, Anime, đọc báo Nhật)**: Dùng **Chrome Extension** đi kèm để tra từ, tự đưa về thể thường và lưu 1 chạm lên cùng tài khoản Sakura Kotoba.
- **Trình phát phim khác (VLC, Infuse, mpv, PotPlayer, Plex, TV…)**: Dùng **Sakura Kotoba macOS App (tab Phụ đề)** hoặc chạy `python3 full_movie_sub.py start "/đường/dẫn/phim.mp4"` để tạo cặp file phụ đề chuẩn **`.ja.sakura.srt`** và **`.vi.sakura.srt`** đặt ngay cạnh phim — mọi trình phát phim đều mở được trực tiếp.
- **Điện thoại & Web**: Học flashcard và đồng bộ từ vựng mọi lúc qua **Android APK** hoặc Web App.
- *(Lưu ý: lớp **overlay tương tác trực tiếp trên video** — rê chuột tra từng chữ, Furigana, kéo thả & tùy biến khung/viền/font — hiện hỗ trợ trực tiếp trình phát **IINA** nhờ hệ thống WebView plugin của IINA.)*

---

## 🗂 Cấu trúc dự án

```text
sakura-kotoba/
├── sakura-player/        # Sakura Player v5.1 (Flutter + libmpv cho Windows x64 & macOS)
├── iina-plugin/          # Sakura Subtitle Studio v4.2 (Info.json, index.js, overlay.html)
├── ai_sub_worker.py      # Tách âm thanh, nối mép chunk & cửa sổ phụ đề trượt <20KB
├── full_movie_sub.py     # Tiến trình chạy ngầm nghe & dịch toàn bộ phim
├── jp_sub_resegment.swift# Bộ phân tích hình thái & sửa ngắt câu tiếng Nhật native (Swift)
├── jp_pgs_ocr.swift      # Bộ đọc phụ đề ảnh BluRay PGS bằng Apple Vision (Swift)
├── jp_audio_extract.c    # Bộ trích xuất âm thanh 16kHz trực tiếp từ libmpv
├── cloudflare-worker/    # Cloudflare Worker v4.0 (D1 sync, lookup, Whisper, LLM resegment)
├── server.py & web/      # Backend cục bộ & giao diện Liquid Glass
├── macos-app/            # Ứng dụng macOS WKWebView wrapper
├── browser-extension/    # Chrome Extension v2.0
└── android-app/          # Ứng dụng Android (Kotlin + WebView)
```
