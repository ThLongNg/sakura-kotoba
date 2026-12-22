# 🌸 Sakura Kotoba — Hệ sinh thái Học Tiếng Nhật Qua Phim & Web (v4.2)

**Sakura Kotoba** là bộ công cụ học tiếng Nhật liền mạch gồm: **Plugin IINA (Sakura Subtitle Studio v4.2)**, **Ứng dụng macOS Liquid Glass**, **Chrome Extension**, **Android App**, và **Cloudflare Workers + D1 + Workers AI**.

---

## ✨ Tính năng nổi bật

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
