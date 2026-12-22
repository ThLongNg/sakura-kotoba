import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/subtitle_models.dart';

/// Builds crisp multi-directional outline + drop shadow list for Flutter TextStyle.
List<Shadow> buildSubtitleShadows(SubStyle st, {double scale = 1.0, bool isFurigana = false}) {
  final shadows = <Shadow>[];
  final alpha = (st.textOpacity / 100.0).clamp(0.0, 1.0);
  final strokeW = st.strokeWidth * scale * (isFurigana ? 0.55 : 1.0);
  if (strokeW > 0.05) {
    final c = Color(st.strokeColor).withValues(alpha: (alpha * 0.96).clamp(0.0, 1.0));
    final steps = strokeW >= 1.6 ? 12 : 8;
    for (var i = 0; i < steps; i++) {
      final ang = (i * 2 * pi) / steps;
      shadows.add(Shadow(offset: Offset(cos(ang) * strokeW, sin(ang) * strokeW), color: c));
    }
    if (strokeW >= 2.2) {
      final mid = strokeW * 0.55;
      for (var i = 0; i < 8; i++) {
        final ang = (i * 2 * pi) / 8;
        shadows.add(Shadow(offset: Offset(cos(ang) * mid, sin(ang) * mid), color: c));
      }
    }
  }
  final shLevel = isFurigana ? (st.shadowLevel > 0 ? 1 : 0) : st.shadowLevel;
  if (shLevel == 1) {
    shadows.add(Shadow(
      offset: const Offset(0, 2),
      blurRadius: 6,
      color: Colors.black.withValues(alpha: (alpha * 0.72).clamp(0.0, 1.0)),
    ));
  } else if (shLevel == 2) {
    shadows.add(Shadow(
      offset: const Offset(0, 2),
      blurRadius: 5,
      color: Colors.black.withValues(alpha: (alpha * 0.95).clamp(0.0, 1.0)),
    ));
    shadows.add(Shadow(
      offset: const Offset(0, 4),
      blurRadius: 14,
      color: Colors.black.withValues(alpha: (alpha * 0.88).clamp(0.0, 1.0)),
    ));
  }
  return shadows;
}

TextStyle buildSubTextStyle(SubStyle st, double fontSize, {bool isPreview = false}) {
  final fontOpt = getFontOption(st.fontFamily);
  return TextStyle(
    fontFamily: fontOpt.resolvedFamily,
    fontFamilyFallback: fontOpt.fallbacks,
    fontWeight: st.resolvedWeight,
    fontSize: fontSize,
    letterSpacing: st.letterSpacing,
    height: 1.32,
    color: Color(st.textColor).withValues(alpha: (st.textOpacity / 100.0).clamp(0.0, 1.0)),
    shadows: buildSubtitleShadows(st, scale: isPreview ? 0.65 : 1.0),
  );
}

TextStyle buildFuriganaTextStyle(SubStyle st, double baseFontSize, {bool isPreview = false}) {
  final fontOpt = getFontOption(st.fontFamily);
  return TextStyle(
    fontFamily: fontOpt.resolvedFamily,
    fontFamilyFallback: fontOpt.fallbacks,
    fontWeight: FontWeight.w400,
    fontSize: max(9.0, baseFontSize * 0.43),
    letterSpacing: 0.2,
    height: 1.08,
    color: Color(st.furiColor).withValues(alpha: (st.textOpacity / 100.0).clamp(0.0, 1.0)),
    shadows: buildSubtitleShadows(st, scale: isPreview ? 0.65 : 1.0, isFurigana: true),
  );
}

/// Shared styled frame container used by BOTH live cinema subtitles and the Mini Preview in `🎨 Giao diện`.
class StyledSubFrame extends StatelessWidget {
  final SubStyle style;
  final Widget child;
  final bool isPreview;
  final bool hovered;
  final bool dragging;

  const StyledSubFrame({
    super.key,
    required this.style,
    required this.child,
    this.isPreview = false,
    this.hovered = false,
    this.dragging = false,
  });

  @override
  Widget build(BuildContext context) {
    final padY = isPreview ? max(2.0, style.boxPad * 0.55) : style.boxPad;
    final padX = isPreview ? max(6.0, style.boxPad * 1.1 + 4) : (style.boxPad * 1.35 + 8);

    if (style.boxStyle == 'none') {
      return Container(
        padding: EdgeInsets.symmetric(horizontal: isPreview ? 6 : 10, vertical: isPreview ? 2 : 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: (hovered || dragging) ? const Color(0x88F9A8D4) : Colors.transparent,
            width: 1,
          ),
        ),
        child: child,
      );
    }

    final radius = style.boxStyle == 'pill' ? 999.0 : style.boxRadius;
    final rawAlpha = (style.bgOpacity / 100.0).clamp(0.0, 1.0);
    final effAlpha = style.boxStyle == 'glass' ? min(0.86, rawAlpha) : rawAlpha;
    final bgColor = Color(style.bgColor).withValues(alpha: effAlpha);

    Border? border;
    if (hovered || dragging) {
      border = Border.all(color: const Color(0x99F9A8D4), width: max(1.0, style.boxBorderWidth));
    } else if (style.boxBorder && style.boxBorderOpacity > 0) {
      border = Border.all(
        color: Color(style.boxBorderColor).withValues(alpha: (style.boxBorderOpacity / 100.0).clamp(0.0, 1.0)),
        width: style.boxBorderWidth,
      );
    }

    final box = Container(
      padding: EdgeInsets.symmetric(horizontal: padX, vertical: padY),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(radius),
        border: border,
        boxShadow: (style.boxStyle == 'glass' || style.boxStyle == 'pill' || dragging)
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dragging ? 0.58 : 0.34),
                  blurRadius: dragging ? 26 : 18,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: child,
    );

    if (style.boxStyle == 'glass' || style.boxStyle == 'pill') {
      final sigma = style.boxStyle == 'glass' ? 16.0 : 9.0;
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: box,
        ),
      );
    }
    return box;
  }
}

class DraggableJpSubtitle extends StatefulWidget {
  final List<JpToken> tokens;
  final double fontSize;
  final SubStyle style;
  final bool showFurigana;
  final String? activeSurface;
  final double xFrac;
  final double yFrac;
  final Size viewportSize;
  final void Function(double xFrac, double yFrac, bool done) onMoved;
  final void Function(JpToken token, Offset globalPos, bool pin) onTokenHoverOrTap;
  final VoidCallback onTokenLeave;

  const DraggableJpSubtitle({
    super.key,
    required this.tokens,
    required this.fontSize,
    required this.style,
    required this.showFurigana,
    required this.activeSurface,
    required this.xFrac,
    required this.yFrac,
    required this.viewportSize,
    required this.onMoved,
    required this.onTokenHoverOrTap,
    required this.onTokenLeave,
  });

  @override
  State<DraggableJpSubtitle> createState() => _DraggableJpSubtitleState();
}

class _DraggableJpSubtitleState extends State<DraggableJpSubtitle> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    if (widget.tokens.isEmpty) return const SizedBox.shrink();
    final mainStyle = buildSubTextStyle(widget.style, widget.fontSize);
    final furiStyle = buildFuriganaTextStyle(widget.style, widget.fontSize);

    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      bottom: 0,
      child: Align(
        alignment: FractionalOffset(widget.xFrac.clamp(0.04, 0.96), widget.yFrac.clamp(0.05, 0.96)),
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            onPanStart: (_) => setState(() => _dragging = true),
            onPanUpdate: (d) {
              final w = max(1.0, widget.viewportSize.width);
              final h = max(1.0, widget.viewportSize.height);
              final nx = (widget.xFrac + d.delta.dx / w).clamp(0.05, 0.95);
              final ny = (widget.yFrac + d.delta.dy / h).clamp(0.06, 0.96);
              widget.onMoved(nx, ny, false);
            },
            onPanEnd: (_) {
              setState(() => _dragging = false);
              widget.onMoved(widget.xFrac, widget.yFrac, true);
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: widget.viewportSize.width * 0.90),
              child: StyledSubFrame(
                style: widget.style,
                hovered: _hovered,
                dragging: _dragging,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    AnimatedOpacity(
                      opacity: (_hovered || _dragging) ? 0.9 : 0.0,
                      duration: const Duration(milliseconds: 140),
                      child: const Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: Text(
                          '⋮⋮',
                          style: TextStyle(color: Color(0xFFF9A8D4), fontSize: 13, letterSpacing: -2),
                        ),
                      ),
                    ),
                    Flexible(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        runSpacing: 4,
                        children: widget.tokens.map((tok) {
                          if (tok.surface == '\n') return const SizedBox(width: double.infinity, height: 2);
                          final isActive = widget.activeSurface != null && widget.activeSurface == tok.surface;
                          return _JpTokenChip(
                            token: tok,
                            mainStyle: mainStyle,
                            furiStyle: furiStyle,
                            showFurigana: widget.showFurigana,
                            isActive: isActive,
                            onHover: (pos) => widget.onTokenHoverOrTap(tok, pos, false),
                            onTap: (pos) => widget.onTokenHoverOrTap(tok, pos, true),
                            onExit: widget.onTokenLeave,
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _JpTokenChip extends StatefulWidget {
  final JpToken token;
  final TextStyle mainStyle;
  final TextStyle furiStyle;
  final bool showFurigana;
  final bool isActive;
  final void Function(Offset globalPos) onHover;
  final void Function(Offset globalPos) onTap;
  final VoidCallback onExit;

  const _JpTokenChip({
    required this.token,
    required this.mainStyle,
    required this.furiStyle,
    required this.showFurigana,
    required this.isActive,
    required this.onHover,
    required this.onTap,
    required this.onExit,
  });

  @override
  State<_JpTokenChip> createState() => _JpTokenChipState();
}

class _JpTokenChipState extends State<_JpTokenChip> {
  bool _localHover = false;

  Offset _globalCenter() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return Offset.zero;
    return box.localToGlobal(Offset(box.size.width / 2, 0));
  }

  @override
  Widget build(BuildContext context) {
    final highlighted = widget.isActive || _localHover;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: widget.token.parts.map((part) {
        if (widget.showFurigana && part.reading.isNotEmpty) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(part.reading, style: widget.furiStyle),
              Text(part.text, style: widget.mainStyle),
            ],
          );
        }
        return Text(part.text, style: widget.mainStyle);
      }).toList(),
    );

    if (!widget.token.isWord) {
      return Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: content);
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        setState(() => _localHover = true);
        widget.onHover(_globalCenter());
      },
      onExit: (_) {
        setState(() => _localHover = false);
        widget.onExit();
      },
      child: GestureDetector(
        onTap: () => widget.onTap(_globalCenter()),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
          decoration: BoxDecoration(
            color: highlighted ? const Color(0x8CE85C94) : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: content,
        ),
      ),
    );
  }
}

class DraggableViSubtitle extends StatefulWidget {
  final String text;
  final double fontSize;
  final SubStyle style;
  final double xFrac;
  final double yFrac;
  final Size viewportSize;
  final void Function(double xFrac, double yFrac, bool done) onMoved;

  const DraggableViSubtitle({
    super.key,
    required this.text,
    required this.fontSize,
    required this.style,
    required this.xFrac,
    required this.yFrac,
    required this.viewportSize,
    required this.onMoved,
  });

  @override
  State<DraggableViSubtitle> createState() => _DraggableViSubtitleState();
}

class _DraggableViSubtitleState extends State<DraggableViSubtitle> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    if (widget.text.trim().isEmpty) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      bottom: 0,
      child: Align(
        alignment: FractionalOffset(widget.xFrac.clamp(0.04, 0.96), widget.yFrac.clamp(0.05, 0.96)),
        child: MouseRegion(
          cursor: _dragging ? SystemMouseCursors.grabbing : SystemMouseCursors.grab,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            onPanStart: (_) => setState(() => _dragging = true),
            onPanUpdate: (d) {
              final w = max(1.0, widget.viewportSize.width);
              final h = max(1.0, widget.viewportSize.height);
              final nx = (widget.xFrac + d.delta.dx / w).clamp(0.05, 0.95);
              final ny = (widget.yFrac + d.delta.dy / h).clamp(0.06, 0.96);
              widget.onMoved(nx, ny, false);
            },
            onPanEnd: (_) {
              setState(() => _dragging = false);
              widget.onMoved(widget.xFrac, widget.yFrac, true);
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: widget.viewportSize.width * 0.88),
              child: StyledSubFrame(
                style: widget.style,
                hovered: _hovered,
                dragging: _dragging,
                child: Text(
                  widget.text,
                  textAlign: TextAlign.center,
                  style: buildSubTextStyle(widget.style, widget.fontSize),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DictionaryPopupCard extends StatelessWidget {
  final Offset anchor;
  final Size viewport;
  final String surface;
  final LookupResult? result;
  final bool loading;
  final bool saved;
  final VoidCallback onSave;
  final VoidCallback onSpeak;
  final VoidCallback onClose;
  final VoidCallback onMouseEnter;
  final VoidCallback onMouseExit;

  const DictionaryPopupCard({
    super.key,
    required this.anchor,
    required this.viewport,
    required this.surface,
    required this.result,
    required this.loading,
    required this.saved,
    required this.onSave,
    required this.onSpeak,
    required this.onClose,
    required this.onMouseEnter,
    required this.onMouseExit,
  });

  @override
  Widget build(BuildContext context) {
    const double cardW = 350;
    const double approxH = 148;
    final left = (anchor.dx - cardW / 2).clamp(14.0, max(14.0, viewport.width - cardW - 14.0)).toDouble();
    var top = anchor.dy - approxH - 14;
    if (top < 16) top = (anchor.dy + 44).clamp(16.0, max(16.0, viewport.height - approxH - 16.0)).toDouble();

    final dictWord = result?.word.isNotEmpty == true ? result!.word : surface;
    final showSurfaceBadge = result != null && dictWord != surface;

    return Positioned(
      left: left,
      top: top,
      width: cardW,
      child: MouseRegion(
        onEnter: (_) => onMouseEnter(),
        onExit: (_) => onMouseExit(),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              padding: const EdgeInsets.fromLTRB(15, 12, 13, 13),
              decoration: BoxDecoration(
                color: const Color(0xF01C161E),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0x80F49EC2), width: 1.1),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.65),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Text(
                              dictWord,
                              style: const TextStyle(
                                color: Color(0xFFFBCFE8),
                                fontSize: 21,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (showSurfaceBadge)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '← $surface',
                                  style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11.5),
                                ),
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Phát âm',
                        onPressed: onSpeak,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        icon: const Icon(Icons.volume_up_rounded, color: Color(0xFFF9A8D4), size: 18),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: loading ? null : onSave,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          height: 28,
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            gradient: saved
                                ? null
                                : const LinearGradient(colors: [Color(0xFFF47AB0), Color(0xFFE45290)]),
                            color: saved ? const Color(0x3834D399) : null,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: saved ? const Color(0x886EE7B7) : const Color(0x99FFD6E7),
                            ),
                          ),
                          child: Text(
                            saved ? '✓ Đã lưu' : '＋ Lưu',
                            style: TextStyle(
                              color: saved ? const Color(0xFFA7F3D0) : Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if ((result?.reading ?? '').isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      result!.reading,
                      style: const TextStyle(color: Color(0xFFF9A8D4), fontSize: 13.5),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    loading ? 'Đang tra cứu từ điển Nhật – Việt...' : (result?.meaning ?? 'Không tìm thấy nghĩa'),
                    style: const TextStyle(color: Color(0xFFF1F5F9), fontSize: 13.8, height: 1.42),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
