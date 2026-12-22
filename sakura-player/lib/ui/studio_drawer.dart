import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../models/subtitle_models.dart';
import '../services/ai_subtitle_engine.dart';
import 'subtitle_overlay.dart';

/// Authentic IINA-style right-docked Inspector sidebar (clean macOS dark vibrancy,
/// monochrome Cupertino icons, zero emoji clutter, subtle sakura accent).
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
  int _tab = 0; // 0 = Phụ đề, 1 = Giao diện
  String _scope = 'jp'; // 'jp' | 'vi' | 'both'

  static const _accent = Color(0xFFE86A98);
  static const _textSwatches = [0xFFFFFFFF, 0xFFFDE047, 0xFFFFE4F1, 0xFFFEF3C7, 0xFFBAE6FD, 0xFFBBF7D0];
  static const _furiSwatches = [0xFFCBD5E1, 0xFFF699B8, 0xFFFEF08A, 0xFF93C5FD, 0xFFFFFFFF];
  static const _strokeSwatches = [0xFF000000, 0xFF1E293B, 0xFF3B0764, 0xFF451A03, 0xFFFFFFFF];
  static const _bgSwatches = [0xFF0F1115, 0xFF18181B, 0xFF0C192C, 0xFF27272A, 0xFFFFFFFF];
  static const _borderSwatches = [0xFFFFFFFF, 0xFFF699B8, 0xFFFDE047, 0xFF93C5FD, 0xFF000000];

  static const _presetCleanLabels = {
    'cinema': 'Rạp chiếu',
    'glass': 'Kính mờ',
    'minimal': 'Tối giản',
    'jpfilm': 'Điện ảnh Nhật',
  };

  SubStyle get _curStyle => _scope == 'vi' ? widget.prefs.viStyle : widget.prefs.jpStyle;

  void _patchStyle(SubStyle Function(SubStyle s) fn) {
    var next = widget.prefs;
    if (_scope == 'jp' || _scope == 'both') next = next.copyWith(jpStyle: fn(next.jpStyle));
    if (_scope == 'vi' || _scope == 'both') next = next.copyWith(viStyle: fn(next.viStyle));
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
    return Container(
      width: 318,
      height: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xF518181B),
        border: Border(left: BorderSide(color: Colors.white.withValues(alpha: 0.12), width: 0.8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 24,
            offset: const Offset(-6, 0),
          ),
        ],
      ),
      child: Column(
            children: [
              // Inspector Header (respects macOS/Windows top bar)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 44, 12, 10),
                child: Row(
                  children: [
                    const Text(
                      'Cài đặt phụ đề',
                      style: TextStyle(color: Color(0xFFF5F5F7), fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: widget.onClose,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(CupertinoIcons.xmark, size: 14, color: Colors.white.withValues(alpha: 0.65)),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: _segBar<int>(
                  items: const [('Phụ đề', 0), ('Giao diện', 1)],
                  selected: _tab,
                  onSelect: (v) => setState(() => _tab = v),
                ),
              ),
              const SizedBox(height: 10),
              Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                  child: _tab == 0 ? _buildControlTab() : _buildStyleTab(),
                ),
              ),
          ],
        ),
    );
  }

  Widget _buildControlTab() {
    final p = widget.prefs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // JAPANESE
        _sectionHeader('TIẾNG NHẬT', trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _pillToggle('Furigana', p.furiganaEnabled, () => widget.onPrefsChanged(p.copyWith(furiganaEnabled: !p.furiganaEnabled))),
            const SizedBox(width: 8),
            _macSwitch(p.jpEnabled, (v) => widget.onPrefsChanged(p.copyWith(jpEnabled: v))),
          ],
        )),
        const SizedBox(height: 8),
        _segBar<String>(
          items: const [('Trong phim', 'movie'), ('Tệp .srt', 'srt'), ('AI Nghe', 'ai')],
          selected: widget.jpSource,
          onSelect: widget.onJpSourceChanged,
        ),
        const SizedBox(height: 8),
        _filePickRow(widget.jpSrtName ?? 'Chưa chọn tệp phụ đề Nhật', widget.onPickJpSrt),
        const SizedBox(height: 4),
        _sliderRow(
          label: 'Cỡ chữ',
          value: p.jpSize,
          min: 16,
          max: 64,
          valText: '${p.jpSize.round()} pt',
          onChanged: (v) => widget.onPrefsChanged(p.copyWith(jpSize: v)),
        ),

        _divider(),

        // VIETNAMESE
        _sectionHeader('TIẾNG VIỆT', trailing: _macSwitch(p.viEnabled, (v) => widget.onPrefsChanged(p.copyWith(viEnabled: v)))),
        const SizedBox(height: 8),
        _segBar<String>(
          items: const [('Trong phim', 'movie'), ('Tệp .srt', 'srt'), ('AI Dịch', 'ai')],
          selected: widget.viSource,
          onSelect: widget.onViSourceChanged,
        ),
        const SizedBox(height: 8),
        _filePickRow(widget.viSrtName ?? 'Chưa chọn tệp phụ đề Việt', widget.onPickViSrt),
        const SizedBox(height: 4),
        _sliderRow(
          label: 'Cỡ chữ',
          value: p.viSize,
          min: 14,
          max: 52,
          valText: '${p.viSize.round()} pt',
          onChanged: (v) => widget.onPrefsChanged(p.copyWith(viSize: v)),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text('Độ trễ', style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11.5)),
            const SizedBox(width: 12),
            _subtleBtn('−0.5s', () => widget.onViOffsetChanged(widget.viOffsetSec - 0.5)),
            const SizedBox(width: 4),
            _subtleBtn('0s', () => widget.onViOffsetChanged(0)),
            const SizedBox(width: 4),
            _subtleBtn('+0.5s', () => widget.onViOffsetChanged(widget.viOffsetSec + 0.5)),
            const Spacer(),
            Text(
              '${widget.viOffsetSec >= 0 ? "+" : ""}${widget.viOffsetSec.toStringAsFixed(1)}s',
              style: const TextStyle(color: Color(0xFFF5F5F7), fontSize: 11.5, fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ],
        ),

        _divider(),

        // AI FULL MOVIE
        ListenableBuilder(
          listenable: widget.aiEngine,
          builder: (_, __) {
            final ai = widget.aiEngine;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionHeader('TẠO PHỤ ĐỀ AI CẢ PHIM'),
                const SizedBox(height: 6),
                Text(
                  ai.statusLabel.isNotEmpty ? ai.statusLabel : 'Tự động lưu .ja.sakura.srt & .vi.sakura.srt cạnh phim',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 11),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: ai.percent / 100.0,
                    minHeight: 4,
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                    valueColor: const AlwaysStoppedAnimation(_accent),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 30,
                  child: OutlinedButton.icon(
                    onPressed: widget.onToggleFullMovieAi,
                    icon: Icon(ai.running ? CupertinoIcons.stop_fill : CupertinoIcons.waveform, size: 14),
                    label: Text(
                      ai.running ? 'Tạm dừng dịch cả phim' : 'Nghe & dịch chuẩn cả phim',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ai.running ? const Color(0xFFFDA4AF) : Colors.white,
                      backgroundColor: ai.running ? const Color(0x22EF4444) : _accent.withValues(alpha: 0.24),
                      side: BorderSide(color: ai.running ? const Color(0x66EF4444) : _accent.withValues(alpha: 0.65)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
              ],
            );
          },
        ),

        _divider(),

        // LAYOUT
        _sectionHeader('VỊ TRÍ PHỤ ĐỀ'),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _subtleBtn('Việt trên · Nhật dưới', () {
                widget.onPrefsChanged(p.copyWith(viPosX: 0.5, viPosY: 0.74, jpPosX: 0.5, jpPosY: 0.87));
              }),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: _subtleBtn('Nhật trên · Việt dưới', () {
                widget.onPrefsChanged(p.copyWith(jpPosX: 0.5, jpPosY: 0.74, viPosX: 0.5, viPosY: 0.88));
              }),
            ),
            const SizedBox(width: 6),
            _subtleBtn('Đặt lại', () {
              widget.onPrefsChanged(p.copyWith(jpSize: 32, viSize: 22, jpPosX: 0.5, jpPosY: 0.87, viPosX: 0.5, viPosY: 0.74));
            }),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Kéo trực tiếp phụ đề trên video để đặt mọi vị trí (kể cả viền đen). Rê chuột vào từ tiếng Nhật để tra từ điển.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.45), fontSize: 10.8, height: 1.4),
        ),
      ],
    );
  }

  Widget _buildStyleTab() {
    final st = _curStyle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _segBar<String>(
          items: const [('Tiếng Nhật', 'jp'), ('Tiếng Việt', 'vi'), ('Cả hai', 'both')],
          selected: _scope,
          onSelect: (v) => setState(() => _scope = v),
        ),
        const SizedBox(height: 10),
        // Mini Cinema Preview
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF23252C), Color(0xFF14151A)],
            ),
          ),
          child: Column(
            children: [
              StyledSubFrame(
                style: widget.prefs.viStyle,
                isPreview: true,
                child: Text(
                  'Chẳng mấy chốc sẽ phải chia tay',
                  style: buildSubTextStyle(widget.prefs.viStyle, 11.8, isPreview: true),
                ),
              ),
              const SizedBox(height: 5),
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
                        Text('ほど', style: buildFuriganaTextStyle(widget.prefs.jpStyle, 15, isPreview: true)),
                        Text('程', style: buildSubTextStyle(widget.prefs.jpStyle, 15, isPreview: true)),
                      ],
                    ),
                    Text('なく、お', style: buildSubTextStyle(widget.prefs.jpStyle, 15, isPreview: true)),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('わか', style: buildFuriganaTextStyle(widget.prefs.jpStyle, 15, isPreview: true)),
                        Text('別', style: buildSubTextStyle(widget.prefs.jpStyle, 15, isPreview: true)),
                      ],
                    ),
                    Text('れです', style: buildSubTextStyle(widget.prefs.jpStyle, 15, isPreview: true)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Presets
        _sectionHeader('MẪU NHANH', trailing: _subtleBtn('Mặc định', () {
          var next = widget.prefs;
          if (_scope == 'jp' || _scope == 'both') next = next.copyWith(jpStyle: SubStyle.defaultJp);
          if (_scope == 'vi' || _scope == 'both') next = next.copyWith(viStyle: SubStyle.defaultVi);
          widget.onPrefsChanged(next);
        })),
        const SizedBox(height: 7),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 6,
          mainAxisSpacing: 6,
          childAspectRatio: 4.8,
          children: kStylePresets
              .map((pr) => _subtleBtn(_presetCleanLabels[pr.id] ?? pr.label, () => _applyPreset(pr)))
              .toList(),
        ),

        _divider(),

        // Font & Opacity
        _sectionHeader('FONT CHỮ & ĐỘ MỜ'),
        const SizedBox(height: 8),
        Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: kFontOptions.any((f) => f.id == st.fontFamily) ? st.fontFamily : 'system',
              isExpanded: true,
              dropdownColor: const Color(0xFF232328),
              style: const TextStyle(color: Color(0xFFF5F5F7), fontSize: 12),
              items: kFontOptions
                  .map((f) => DropdownMenuItem(value: f.id, child: Text(f.label, overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) {
                if (v != null) _patchStyle((s) => s.copyWith(fontFamily: v));
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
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

        _divider(),

        // Colors
        _sectionHeader('MÀU SẮC'),
        const SizedBox(height: 8),
        _swatchRow('Màu chữ', _textSwatches, st.textColor, (c) => _patchStyle((s) => s.copyWith(textColor: c))),
        if (_scope != 'vi') ...[
          const SizedBox(height: 8),
          _swatchRow('Furigana', _furiSwatches, st.furiColor, (c) => _patchStyle((s) => s.copyWith(furiColor: c))),
        ],

        _divider(),

        // Stroke & Shadow
        _sectionHeader('VIỀN CHỮ & ĐỔ BÓNG'),
        const SizedBox(height: 6),
        _sliderRow(
          label: 'Độ dày',
          value: st.strokeWidth,
          min: 0,
          max: 4.0,
          valText: '${st.strokeWidth.toStringAsFixed(1)}px',
          onChanged: (v) => _patchStyle((s) => s.copyWith(strokeWidth: double.parse(v.toStringAsFixed(1)))),
        ),
        const SizedBox(height: 4),
        _swatchRow('Màu viền', _strokeSwatches, st.strokeColor, (c) => _patchStyle((s) => s.copyWith(strokeColor: c))),
        const SizedBox(height: 8),
        Row(
          children: [
            SizedBox(width: 62, child: Text('Đổ bóng', style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11.5))),
            Expanded(
              child: _segBar<int>(
                items: const [('Tắt', 0), ('Nhẹ', 1), ('Đậm', 2)],
                selected: st.shadowLevel,
                onSelect: (lv) => _patchStyle((s) => s.copyWith(shadowLevel: lv)),
              ),
            ),
          ],
        ),

        _divider(),

        // Box Frame
        _sectionHeader('KHUNG NỀN & VIỀN KHUNG'),
        const SizedBox(height: 8),
        _segBar<String>(
          items: const [('Không', 'none'), ('Tối', 'dark'), ('Kính mờ', 'glass'), ('Viên thuốc', 'pill')],
          selected: st.boxStyle,
          onSelect: (bs) => _patchStyle((s) => s.copyWith(boxStyle: bs)),
        ),
        if (st.boxStyle != 'none') ...[
          const SizedBox(height: 8),
          _sliderRow(
            label: 'Độ mờ nền',
            value: st.bgOpacity.toDouble(),
            min: 0,
            max: 100,
            valText: '${st.bgOpacity}%',
            onChanged: (v) => _patchStyle((s) => s.copyWith(bgOpacity: v.round())),
          ),
          const SizedBox(height: 4),
          _swatchRow('Màu nền', _bgSwatches, st.bgColor, (c) => _patchStyle((s) => s.copyWith(bgColor: c))),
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
            label: 'Đệm khung',
            value: st.boxPad,
            min: 2,
            max: 22,
            valText: '${st.boxPad.round()}px',
            onChanged: (v) => _patchStyle((s) => s.copyWith(boxPad: v)),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('Viền khung ngoài', style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11.5)),
              const Spacer(),
              _macSwitch(st.boxBorder, (v) => _patchStyle((s) => s.copyWith(boxBorder: v))),
            ],
          ),
          if (st.boxBorder) ...[
            const SizedBox(height: 6),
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
            _swatchRow('Màu khung', _borderSwatches, st.boxBorderColor, (c) => _patchStyle((s) => s.copyWith(boxBorderColor: c))),
          ],
        ],
      ],
    );
  }

  Widget _sectionHeader(String title, {Widget? trailing}) => Row(
        children: [
          Text(
            title,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.52),
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
          const Spacer(),
          if (trailing != null) trailing,
        ],
      );

  Widget _divider() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
      );

  Widget _filePickRow(String label, VoidCallback onPick) => Row(
        children: [
          Icon(CupertinoIcons.doc_text, size: 13, color: Colors.white.withValues(alpha: 0.48)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.58), fontSize: 11),
            ),
          ),
          const SizedBox(width: 6),
          _subtleBtn('Chọn tệp…', onPick),
        ],
      );

  Widget _segBar<T>({
    required List<(String, T)> items,
    required T selected,
    required ValueChanged<T> onSelect,
  }) {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.34),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: items.map((it) {
          final active = it.$2 == selected;
          return Expanded(
            child: GestureDetector(
              onTap: () => onSelect(it.$2),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active ? Colors.white.withValues(alpha: 0.16) : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  it.$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? Colors.white : Colors.white.withValues(alpha: 0.62),
                    fontSize: 11.2,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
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
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          SizedBox(width: 62, child: Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11.3))),
          Expanded(
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 2.8,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                activeTrackColor: _accent,
                inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                thumbColor: Colors.white,
              ),
              child: Slider(value: value.clamp(min, max), min: min, max: max, onChanged: onChanged),
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(
              valText,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.82),
                fontSize: 11,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _macSwitch(bool on, ValueChanged<bool> onChanged) {
    return GestureDetector(
      onTap: () => onChanged(!on),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 34,
        height: 19,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: on ? _accent : Colors.white.withValues(alpha: 0.2),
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

  Widget _pillToggle(String label, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 21,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? _accent.withValues(alpha: 0.24) : Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: on ? _accent.withValues(alpha: 0.65) : Colors.white.withValues(alpha: 0.14)),
        ),
        child: Text(
          label,
          style: TextStyle(color: on ? Colors.white : Colors.white.withValues(alpha: 0.65), fontSize: 10.5, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _subtleBtn(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        height: 25,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Colors.white.withValues(alpha: 0.11)),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Colors.white.withValues(alpha: 0.88), fontSize: 11, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }

  Widget _swatchRow(String label, List<int> colors, int selected, ValueChanged<int> onPick) {
    return Row(
      children: [
        SizedBox(width: 62, child: Text(label, style: TextStyle(color: Colors.white.withValues(alpha: 0.65), fontSize: 11.3))),
        ...colors.map((c) {
          final active = (c & 0xFFFFFF) == (selected & 0xFFFFFF);
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: GestureDetector(
              onTap: () => onPick(c),
              child: Container(
                width: 19,
                height: 19,
                decoration: BoxDecoration(
                  color: Color(c),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: active ? _accent : Colors.white.withValues(alpha: 0.28),
                    width: active ? 2.2 : 1.2,
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}
