#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PLUGIN_DEST="$HOME/Library/Application Support/com.colliderli.iina/plugins/jp-popup.iinaplugin"

echo "🌸 Đang cài đặt Sakura Subtitle Studio v4.2.0 cho IINA..."
mkdir -p "$PLUGIN_DEST"

# Copy core plugin files
cp "$SCRIPT_DIR/iina-plugin/Info.json" "$PLUGIN_DEST/Info.json"
cp "$SCRIPT_DIR/iina-plugin/index.js" "$PLUGIN_DEST/index.js"
cp "$SCRIPT_DIR/iina-plugin/overlay.html" "$PLUGIN_DEST/overlay.html"
cp "$SCRIPT_DIR/ai_sub_worker.py" "$PLUGIN_DEST/ai_sub_worker.py"
cp "$SCRIPT_DIR/full_movie_sub.py" "$PLUGIN_DEST/full_movie_sub.py"
chmod +x "$PLUGIN_DEST/ai_sub_worker.py" "$PLUGIN_DEST/full_movie_sub.py"

# Build or copy native macOS helper tools
if command -v swiftc >/dev/null 2>&1; then
  echo "⚙️  Biên dịch bộ tách câu tiếng Nhật (jp_sub_resegment) & đọc PGS BluRay (jp_pgs_ocr)..."
  [ -f "$SCRIPT_DIR/jp_sub_resegment.swift" ] && swiftc -O "$SCRIPT_DIR/jp_sub_resegment.swift" -o "$PLUGIN_DEST/jp_sub_resegment"
  [ -f "$SCRIPT_DIR/jp_pgs_ocr.swift" ] && swiftc -O "$SCRIPT_DIR/jp_pgs_ocr.swift" -o "$PLUGIN_DEST/jp_pgs_ocr"
else
  [ -f "$SCRIPT_DIR/jp_sub_resegment" ] && cp "$SCRIPT_DIR/jp_sub_resegment" "$PLUGIN_DEST/jp_sub_resegment"
  [ -f "$SCRIPT_DIR/jp_pgs_ocr" ] && cp "$SCRIPT_DIR/jp_pgs_ocr" "$PLUGIN_DEST/jp_pgs_ocr"
fi

if [ -f "$SCRIPT_DIR/jp_audio_extract.c" ] && [ -d "/Applications/IINA.app/Contents/Frameworks" ] && command -v clang >/dev/null 2>&1; then
  echo "⚙️  Biên dịch bộ tách âm thanh mpv (jp_audio_extract)..."
  clang -O2 "$SCRIPT_DIR/jp_audio_extract.c" \
    -L/Applications/IINA.app/Contents/Frameworks -lmpv.2 \
    -Wl,-rpath,/Applications/IINA.app/Contents/Frameworks \
    -o "$PLUGIN_DEST/jp_audio_extract" 2>/dev/null || \
    ([ -f "$SCRIPT_DIR/jp_audio_extract" ] && cp "$SCRIPT_DIR/jp_audio_extract" "$PLUGIN_DEST/jp_audio_extract")
elif [ -f "$SCRIPT_DIR/jp_audio_extract" ]; then
  cp "$SCRIPT_DIR/jp_audio_extract" "$PLUGIN_DEST/jp_audio_extract"
fi

[ -f "$SCRIPT_DIR/jp_furigana" ] && cp "$SCRIPT_DIR/jp_furigana" "$PLUGIN_DEST/jp_furigana"
chmod +x "$PLUGIN_DEST"/jp_* 2>/dev/null || true

echo ""
echo "✅ Đã cài xong Sakura Subtitle Studio tại:"
echo "   $PLUGIN_DEST"
echo ""
echo "👉 Hãy nhấn Cmd + Q thoát IINA rồi mở lại phim. Bấm nút '🌸 Phụ đề' ở góc trên phải để dùng!"
