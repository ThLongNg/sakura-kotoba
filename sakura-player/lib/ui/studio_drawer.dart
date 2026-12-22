import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/subtitle_models.dart';
import '../services/ai_subtitle_engine.dart';
import 'subtitle_overlay.dart';

class StudioDrawer extends StatefulWidget {
  final String movieName;
  final PlayerPrefs prefs;
  final String jpSource; // 'movie' | 'srt' | 'ai'
  final String viSource; // 'movie' | 'srt' | 'ai'
  final String? jpSrtName;
  final String? viSrtName;
  final double viOffsetSec;
  final AiSubtitleEngine aiEngine;
  final VoidCallback onClose;
  final ValueChanged<PlayerPrefs> onPrefsChanged;
  final ValueChanged<String> onJpSourceChanged;
  final ValueChanged<String> onViSourceChanged;
  final VoidCallback onPickJpSrt;
  final VoidCallback onPickViSrt;
  final ValueChanged<double> onViOffsetChanged;
  final VoidCallback onToggleFullMovieAi;

  const StudioDrawer({
    super.key,
    required this.movieName,
    required this.prefs,
    required this.jpSource,
    required this.viSource,
    required this.jpSrtName,
    required this.viSrtName,
    required this.viOffsetSec,
    required this.aiEngine,
    required this.onClose,
    required this.onPrefsChanged,
    required this.onJpSourceChanged,
    required this.onViSourceChanged,
    required this.onPickJpSrt,
    required this.onPickViSrt,
    required this.onViOffsetChanged,
    required this.onToggleFullMovieAi,
  });

  @override
  State<StudioDrawer> createState() => _StudioDrawerState();
}

class _StudioDrawerState extends State<StudioDrawer> {
  int _tab = 0; // 0 = Điều khiển, 1 = Giao diện
  String _scope = 'jp'; // 'jp' | 'vi' | 'both'

  static const _textSwatches = [0xFFFFFFFF, 0xFFFDE047, 0xFFFFE4F1, 0xFFFEF3C7, 0xFFBAE6FD, 0xFFBBF7D0];
  static const _furiSwatches = [0xFFCBD5E1, 0xFFF9A8D4, 0xFFFEF08A, 0xFF93C5FD, 0xFFFFFFFF];
  static const _strokeSwatches = [0xFF000000, 0xFF1E293B, 0xFF3B0764, 0xFF451A03, 0xFFFFFFFF];
  static const _bgSwatches = [0xFF0F1115, 0xFF141016, 0xFF0C192C, 0xFF27272A, 0xFFFFFFFF];
  static const _borderSwatches = [0xFFFFFFFF, 0xFFF9A8D4, 0xFFFDE047, 0xFF93C5FD, 0xFF000000];

  SubStyle get _curStyle => _scope == 'vi' ? widget.prefs.viStyle : widget.prefs.jpStyle;

  void _patchStyle(SubStyle Function(SubStyle s) fn) {
    var next = widget.prefs;
    if (_scope == 'jp' || _scope == 'both') {
      next = next.copyWith(jpStyle: fn(next.jpStyle));
    }
    if (_scope == 'vi' || _scope == 'both') {
      next = next.copyWith(viStyle: fn(next.viStyle));
    }
    widget.onPrefsChanged(next);
  }

  void _applyPreset(StylePreset preset) {
    var next = widget.prefs;
    if (_scope == 'jp' || _scope == 'both') next = next.copyWith(jpStyle: preset.jp);
    if (_scope == 'vi' || _scope == 'both') next = next.copyWith(viStyle: preset.vi);
    widget.onPrefsChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final maxH = (MediaQuery.of(context).size.height - 116).clamp(320.0, 620.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: Container(
          width: 350,
          constraints: BoxConstraints(maxHeight: maxH),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: const Color(0xED161119),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0x6BF9A8D4), width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.62),
                blurRadius: 36,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '🌸 Sakura Phụ đề',
                          style: TextStyle(color: Color(0xFFFBCFE8), fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                        Text(
                          widget.movieName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: widget.onClose,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        shape: BoxShape.circle,
                      ),
                      child: const Text('✕', style: TextStyle(color: Color(0xFFFBCFE8), fontSize: 11)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Main Tabs
              _segBar(
                items: const [('🎛 Điều khiển', 0), ('🎨 Giao diện', 1)],
                selected: _tab,
                onSelect: (v) => setState(() => _tab = v),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: _tab == 0 ? _buildControlTab() : _buildStyleTab(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControlTab() {
    final p = widget.prefs;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Japanese card
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('🇯🇵 Tiếng Nhật', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  _chipBtn('あ Furigana', p.furiganaEnabled, () => widget.onPrefsChanged(p.copyWith(furiganaEnabled: !p.furiganaEnabled))),
                  const SizedBox(width: 6),
                  _switch(p.jpEnabled, (v) => widget.onPrefsChanged(p.copyWith(jpEnabled: v))),
                ],
              ),
              const SizedBox(height: 8),
              _segBar<String>(
                items: const [('Từ phim', 'movie'), ('File .srt', 'srt'), ('AI Nghe', 'ai')],
                selected: widget.jpSource,
                onSelect: widget.onJpSourceChanged,
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.jpSrtName != null ? '📄 ${widget.jpSrtName}' : 'Chưa chọn file Nhật riêng',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.8),
                    ),
                  ),
                  _chipBtn('Mở .srt', false, widget.onPickJpSrt),
                ],
              ),
              const SizedBox(height: 6),
              _sliderRow(
                label: 'Cỡ chữ',
                value: p.jpSize,
                min: 16,
                max: 64,
                valText: '${p.jpSize.round()}px',
                onChanged: (v) => widget.onPrefsChanged(p.copyWith(jpSize: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        // Vietnamese card
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('🇻🇳 Tiếng Việt', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  _switch(p.viEnabled, (v) => widget.onPrefsChanged(p.copyWith(viEnabled: v))),
                ],
              ),
              const SizedBox(height: 8),
              _segBar<String>(
                items: const [('Từ phim', 'movie'), ('File .srt', 'srt'), ('AI Dịch', 'ai')],
                selected: widget.viSource,
                onSelect: widget.onViSourceChanged,
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.viSrtName != null ? '📄 ${widget.viSrtName}' : 'Chưa chọn file Việt riêng',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10.8),
                    ),
                  ),
                  _chipBtn('Mở .srt', false, widget.onPickViSrt),
                ],
              ),
              const SizedBox(height: 6),
              _sliderRow(
                label: 'Cỡ chữ',
                value: p.viSize,
                min: 14,
                max: 52,
                valText: '${p.viSize.round()}px',
                onChanged: (v) => widget.onPrefsChanged(p.copyWith(viSize: v)),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const SizedBox(width: 58, child: Text('Lệch giờ', style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 11))),
                  _chipBtn('-0.5s', false, () => widget.onViOffsetChanged(widget.viOffsetSec - 0.5)),
                  const SizedBox(width: 5),
                  _chipBtn('0s', false, () => widget.onViOffsetChanged(0)),
                  const SizedBox(width: 5),
                  _chipBtn('+0.5s', false, () => widget.onViOffsetChanged(widget.viOffsetSec + 0.5)),
                  const Spacer(),
                  Text(
                    '${widget.viOffsetSec >= 0 ? "+" : ""}${widget.viOffsetSec.toStringAsFixed(1)}s',
                    style: const TextStyle(color: Color(0xFFF9A8D4), fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        // AI Full Movie card
        ListenableBuilder(
          listenable: widget.aiEngine,
          builder: (context, _) {
            final ai = widget.aiEngine;
            return _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('✨ Dịch cả bộ phim', style: TextStyle(color: Colors.white, fontSize: 12.2, fontWeight: FontWeight.w700)),
                      const Spacer(),
                      Flexible(
                        child: Text(
                          ai.statusLabel.isNotEmpty ? ai.statusLabel : 'Tự xuất .ja & .vi.sakura.srt',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10.5),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: ai.percent / 100.0,
                      minHeight: 6,
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                      valueColor: const AlwaysStoppedAnimation(Color(0xFFF47AB0)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 32,
                    child: ElevatedButton(
                      onPressed: widget.onToggleFullMovieAi,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ai.running ? const Color(0x38F472B6) : const Color(0xFFE45290),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: EdgeInsets.zero,
                      ),
                      child: Text(
                        ai.running ? '⏹ Tạm dừng dịch cả phim' : '✨ Nghe & Dịch chuẩn cả phim',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 9),
        // Layout Presets
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _presetBtn('Việt trên • Nhật dưới', () {
                      widget.onPrefsChanged(p.copyWith(viPosX: 0.5, viPosY: 0.74, jpPosX: 0.5, jpPosY: 0.87));
                    }),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: _presetBtn('Nhật trên • Việt dưới', () {
                      widget.onPrefsChanged(p.copyWith(jpPosX: 0.5, jpPosY: 0.74, viPosX: 0.5, viPosY: 0.88));
                    }),
                  ),
                  const SizedBox(width: 5),
                  _presetBtn('↺', () {
                    widget.onPrefsChanged(p.copyWith(jpSize: 32, viSize: 22, jpPosX: 0.5, jpPosY: 0.87, viPosX: 0.5, viPosY: 0.74));
                  }),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Kéo trực tiếp từng phụ đề để đặt bất kỳ đâu (kể cả viền đen). Rê chuột vào chữ Nhật để tra từ & bấm ＋ lưu.',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5, height: 1.35),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStyleTab() {
    final st = _curStyle;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _segBar<String>(
          items: const [('🇯🇵 Phụ đề Nhật', 'jp'), ('🇻🇳 Phụ đề Việt', 'vi'), ('✨ Cả hai', 'both')],
          selected: _scope,
          onSelect: (v) => setState(() => _scope = v),
        ),
        const SizedBox(height: 9),
        // Live Mini Preview Stage
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1B2234), Color(0xFF2B2031), Color(0xFF131926)],
            ),
          ),
          child: Column(
            children: [
              StyledSubFrame(
                style: widget.prefs.viStyle,
                isPreview: true,
                child: Text(
                  'Chẳng mấy chốc sẽ phải chia tay',
                  style: buildSubTextStyle(widget.prefs.viStyle, 12.2, isPreview: true),
                ),
              ),
              const SizedBox(height: 6),
              StyledSubFrame(
                style: widget.prefs.jpStyle,
                isPreview: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('ほど', style: buildFuriganaTextStyle(widget.prefs.jpStyle, 15.5, isPreview: true)),
                        Text('程', style: buildSubTextStyle(widget.prefs.jpStyle, 15.5, isPreview: true)),
                      ],
                    ),
                    Text('なく、お', style: buildSubTextStyle(widget.prefs.jpStyle, 15.5, isPreview: true)),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('わか', style: buildFuriganaTextStyle(widget.prefs.jpStyle, 15.5, isPreview: true)),
                        Text('別', style: buildSubTextStyle(widget.prefs.jpStyle, 15.5, isPreview: true)),
                      ],
                    ),
                    Text('れです', style: buildSubTextStyle(widget.prefs.jpStyle, 15.5, isPreview: true)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        // Presets
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('✨ Mẫu giao diện nhanh', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  _chipBtn('↺ Mặc định', false, () {
                    var next = widget.prefs;
                    if (_scope == 'jp' || _scope == 'both') next = next.copyWith(jpStyle: SubStyle.defaultJp);
                    if (_scope == 'vi' || _scope == 'both') next = next.copyWith(viStyle: SubStyle.defaultVi);
                    widget.onPrefsChanged(next);
                  }),
                ],
              ),
              const SizedBox(height: 7),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 5,
                mainAxisSpacing: 5,
                childAspectRatio: 5.2,
                children: kStylePresets.map((pr) => _presetBtn(pr.label, () => _applyPreset(pr))).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        // Font, Weight, Opacity, Spacing
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('🔤 Font chữ & Độ mờ chữ', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(height: 7),
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: const Color(0xCC0F0D14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: kFontOptions.any((f) => f.id == st.fontFamily) ? st.fontFamily : 'system',
                    isExpanded: true,
                    dropdownColor: const Color(0xFF1F1824),
                    style: const TextStyle(color: Color(0xFFFDF2F8), fontSize: 11.5, fontWeight: FontWeight.w600),
                    items: kFontOptions
                        .map((f) => DropdownMenuItem(value: f.id, child: Text(f.label, overflow: TextOverflow.ellipsis)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) _patchStyle((s) => s.copyWith(fontFamily: v));
                    },
                  ),
                ),
              ),
              const SizedBox(height: 7),
              _segBar<int>(
                items: const [('Mảnh', 400), ('Vừa', 500), ('Đậm', 600), ('Rất đậm', 700)],
                selected: st.fontWeight,
                onSelect: (w) => _patchStyle((s) => s.copyWith(fontWeight: w)),
              ),
              const SizedBox(height: 6),
              _sliderRow(
                label: 'Độ mờ chữ',
                value: st.textOpacity.toDouble(),
                min: 20,
                max: 100,
                valText: '${st.textOpacity}%',
                onChanged: (v) => _patchStyle((s) => s.copyWith(textOpacity: v.round())),
              ),
              _sliderRow(
                label: 'Giãn chữ',
                value: st.letterSpacing,
                min: -0.5,
                max: 3.0,
                valText: '${st.letterSpacing.toStringAsFixed(1)}px',
                onChanged: (v) => _patchStyle((s) => s.copyWith(letterSpacing: double.parse(v.toStringAsFixed(1)))),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        // Colors
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('🎨 Màu sắc chữ', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(height: 7),
              _swatchRow(_textSwatches, st.textColor, (c) => _patchStyle((s) => s.copyWith(textColor: c))),
              if (_scope != 'vi') ...[
                const SizedBox(height: 8),
                const Text('Màu phiên âm Furigana (あ)', style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 11)),
                const SizedBox(height: 5),
                _swatchRow(_furiSwatches, st.furiColor, (c) => _patchStyle((s) => s.copyWith(furiColor: c))),
              ],
            ],
          ),
        ),
        const SizedBox(height: 9),
        // Stroke & Shadow
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('✏️ Viền chữ & Đổ bóng', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              _sliderRow(
                label: 'Viền chữ',
                value: st.strokeWidth,
                min: 0,
                max: 4.0,
                valText: '${st.strokeWidth.toStringAsFixed(1)}px',
                onChanged: (v) => _patchStyle((s) => s.copyWith(strokeWidth: double.parse(v.toStringAsFixed(1)))),
              ),
              const SizedBox(height: 4),
              _swatchRow(_strokeSwatches, st.strokeColor, (c) => _patchStyle((s) => s.copyWith(strokeColor: c))),
              const SizedBox(height: 8),
              Row(
                children: [
                  const SizedBox(width: 58, child: Text('Đổ bóng', style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 11))),
                  Expanded(
                    child: _segBar<int>(
                      items: const [('Tắt', 0), ('Nhẹ', 1), ('Đậm', 2)],
                      selected: st.shadowLevel,
                      onSelect: (lv) => _patchStyle((s) => s.copyWith(shadowLevel: lv)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        // Frame & Border
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('🖼 Khung nền & Viền khung', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(height: 7),
              _segBar<String>(
                items: const [('Không', 'none'), ('Nền tối', 'dark'), ('Kính mờ', 'glass'), ('Viên thuốc', 'pill')],
                selected: st.boxStyle,
                onSelect: (bs) => _patchStyle((s) => s.copyWith(boxStyle: bs)),
              ),
              if (st.boxStyle != 'none') ...[
                const SizedBox(height: 7),
                _sliderRow(
                  label: 'Độ mờ nền',
                  value: st.bgOpacity.toDouble(),
                  min: 0,
                  max: 100,
                  valText: '${st.bgOpacity}%',
                  onChanged: (v) => _patchStyle((s) => s.copyWith(bgOpacity: v.round())),
                ),
                const SizedBox(height: 4),
                _swatchRow(_bgSwatches, st.bgColor, (c) => _patchStyle((s) => s.copyWith(bgColor: c))),
                const SizedBox(height: 6),
                if (st.boxStyle != 'pill')
                  _sliderRow(
                    label: 'Bo góc',
                    value: st.boxRadius,
                    min: 0,
                    max: 28,
                    valText: '${st.boxRadius.round()}px',
                    onChanged: (v) => _patchStyle((s) => s.copyWith(boxRadius: v)),
                  ),
                _sliderRow(
                  label: 'Độ rộng',
                  value: st.boxPad,
                  min: 2,
                  max: 22,
                  valText: '${st.boxPad.round()}px',
                  onChanged: (v) => _patchStyle((s) => s.copyWith(boxPad: v)),
                ),
                const Divider(color: Color(0x18FFFFFF), height: 14),
                Row(
                  children: [
                    const Text('Viền khung ngoài', style: TextStyle(color: Color(0xFFE2E8F0), fontSize: 11.2, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    _switch(st.boxBorder, (v) => _patchStyle((s) => s.copyWith(boxBorder: v))),
                  ],
                ),
                if (st.boxBorder) ...[
                  const SizedBox(height: 5),
                  _sliderRow(
                    label: 'Dày viền',
                    value: st.boxBorderWidth,
                    min: 1,
                    max: 3,
                    valText: '${st.boxBorderWidth.toStringAsFixed(1)}px',
                    onChanged: (v) => _patchStyle((s) => s.copyWith(boxBorderWidth: double.parse(v.toStringAsFixed(1)))),
                  ),
                  _sliderRow(
                    label: 'Mờ viền',
                    value: st.boxBorderOpacity.toDouble(),
                    min: 0,
                    max: 100,
                    valText: '${st.boxBorderOpacity}%',
                    onChanged: (v) => _patchStyle((s) => s.copyWith(boxBorderOpacity: v.round())),
                  ),
                  const SizedBox(height: 4),
                  _swatchRow(_borderSwatches, st.boxBorderColor, (c) => _patchStyle((s) => s.copyWith(boxBorderColor: c))),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _card({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.055),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: child,
      );

  Widget _segBar<T>({
    required List<(String, T)> items,
    required T selected,
    required ValueChanged<T> onSelect,
  }) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.30),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: items.map((it) {
          final active = it.$2 == selected;
          return Expanded(
            child: GestureDetector(
              onTap: () => onSelect(it.$2),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: active
                      ? const LinearGradient(colors: [Color(0xE0F47AB0), Color(0xE0E45290)])
                      : null,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  it.$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? Colors.white : const Color(0xFFCBD5E1),
                    fontSize: 11.2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required String valText,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(width: 60, child: Text(label, style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11))),
        Expanded(
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
              activeTrackColor: const Color(0xFFF472B6),
              inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
              thumbColor: const Color(0xFFFBCFE8),
            ),
            child: Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged),
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(
            valText,
            textAlign: TextAlign.right,
            style: const TextStyle(color: Color(0xFFF9A8D4), fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _switch(bool on, ValueChanged<bool> onChanged) {
    return GestureDetector(
      onTap: () => onChanged(!on),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 36,
        height: 20,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: on ? const LinearGradient(colors: [Color(0xFFF47AB0), Color(0xFFE45290)]) : null,
          color: on ? null : Colors.white.withValues(alpha: 0.18),
        ),
        child: Align(
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 15,
            height: 15,
            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          ),
        ),
      ),
    );
  }

  Widget _chipBtn(String text, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 23,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? const Color(0x40F472B6) : Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? const Color(0x99F9A8D4) : Colors.white.withValues(alpha: 0.16)),
        ),
        child: Text(
          text,
          style: TextStyle(color: active ? const Color(0xFFFCE7F3) : const Color(0xFFCBD5E1), fontSize: 10.8, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _presetBtn(String text, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: 27,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.065),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 10.8, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _swatchRow(List<int> colors, int selected, ValueChanged<int> onPick) {
    final hexStr = '#${(selected & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    return Row(
      children: [
        ...colors.map((c) {
          final active = (c & 0xFFFFFF) == (selected & 0xFFFFFF);
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: GestureDetector(
              onTap: () => onPick(c),
              child: Container(
                width: 21,
                height: 21,
                decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: active ? const Color(0xFFF472B6) : Colors.white.withValues(alpha: 0.28),
                    width: active ? 2.4 : 1.5,
                  ),
                ),
              ),
            ),
          );
        }),
        const Spacer(),
        Text(
          hexStr,
          style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10.5, fontFamily: 'monospace'),
        ),
      ],
    );
  }
}
