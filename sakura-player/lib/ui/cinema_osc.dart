import 'dart:io';
import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

/// Authentic QuickTime Player / IINA floating smoked-glass bottom controller.
/// Uses isolated ValueListenableBuilders so timeline ticks NEVER rebuild the video canvas.
class QuickTimeFloatingOsc extends StatefulWidget {
  final ValueListenable<Duration> positionListenable;
  final ValueListenable<Duration> durationListenable;
  final ValueListenable<bool> playingListenable;
  final ValueListenable<double> volumeListenable;
  final ValueListenable<double> rateListenable;
  final Tracks tracks;
  final Track activeTrack;
  final bool inspectorOpen;
  final bool isFullscreen;
  final bool aiRunning;
  final int aiPercent;
  final VoidCallback onPlayPause;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onSkipBack;
  final VoidCallback onSkipForward;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback onToggleMute;
  final ValueChanged<double> onRateChanged;
  final ValueChanged<AudioTrack> onAudioTrackSelected;
  final ValueChanged<SubtitleTrack> onSubTrackSelected;
  final VoidCallback onToggleInspector;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onHoverPing;

  const QuickTimeFloatingOsc({
    super.key,
    required this.positionListenable,
    required this.durationListenable,
    required this.playingListenable,
    required this.volumeListenable,
    required this.rateListenable,
    required this.tracks,
    required this.activeTrack,
    required this.inspectorOpen,
    required this.isFullscreen,
    required this.aiRunning,
    required this.aiPercent,
    required this.onPlayPause,
    required this.onSeek,
    required this.onSkipBack,
    required this.onSkipForward,
    required this.onVolumeChanged,
    required this.onToggleMute,
    required this.onRateChanged,
    required this.onAudioTrackSelected,
    required this.onSubTrackSelected,
    required this.onToggleInspector,
    required this.onToggleFullscreen,
    required this.onHoverPing,
  });

  @override
  State<QuickTimeFloatingOsc> createState() => _QuickTimeFloatingOscState();
}

class _QuickTimeFloatingOscState extends State<QuickTimeFloatingOsc> {
  bool _showRemaining = false;
  bool _hoveringScrub = false;
  double? _draggingMs;

  String _fmt(Duration d, {bool negative = false}) {
    final sTotal = d.inSeconds.abs();
    final h = sTotal ~/ 3600;
    final m = (sTotal % 3600) ~/ 60;
    final s = sTotal % 60;
    final prefix = negative ? '-' : '';
    if (h > 0) {
      return '$prefix$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$prefix${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final audioList = widget.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final subList = widget.tracks.subtitle;

    return MouseRegion(
      onHover: (_) => widget.onHoverPing(),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 590),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 9),
              decoration: BoxDecoration(
                color: const Color(0xBA1C1C1E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.14), width: 0.8),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.48),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // TOP ROW: Volume (Left) | Transport (Center) | Inspector & Screen (Right)
                  Row(
                    children: [
                      // Volume cluster
                      Expanded(
                        child: ValueListenableBuilder<double>(
                          valueListenable: widget.volumeListenable,
                          builder: (_, vol, __) {
                            final icon = vol <= 0.5
                                ? CupertinoIcons.volume_off
                                : (vol < 50 ? CupertinoIcons.volume_down : CupertinoIcons.volume_up);
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _OscIconBtn(
                                  icon: icon,
                                  size: 16,
                                  tooltip: 'Tắt / bật tiếng',
                                  onTap: widget.onToggleMute,
                                ),
                                const SizedBox(width: 2),
                                SizedBox(
                                  width: 74,
                                  child: SliderTheme(
                                    data: SliderThemeData(
                                      trackHeight: 2.5,
                                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4.5),
                                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
                                      activeTrackColor: Colors.white.withValues(alpha: 0.88),
                                      inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
                                      thumbColor: Colors.white,
                                    ),
                                    child: Slider(
                                      value: vol.clamp(0, 100),
                                      min: 0,
                                      max: 100,
                                      onChanged: widget.onVolumeChanged,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),

                      // Center Transport cluster (QuickTime / IINA iconic layout)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _OscIconBtn(
                            icon: CupertinoIcons.backward_fill,
                            size: 18,
                            tooltip: 'Lùi 5 giây (←)',
                            onTap: widget.onSkipBack,
                          ),
                          const SizedBox(width: 14),
                          ValueListenableBuilder<bool>(
                            valueListenable: widget.playingListenable,
                            builder: (_, playing, __) => _OscIconBtn(
                              icon: playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
                              size: 25,
                              tooltip: playing ? 'Tạm dừng (Space)' : 'Phát (Space)',
                              onTap: widget.onPlayPause,
                            ),
                          ),
                          const SizedBox(width: 14),
                          _OscIconBtn(
                            icon: CupertinoIcons.forward_fill,
                            size: 18,
                            tooltip: 'Tua 5 giây (→)',
                            onTap: widget.onSkipForward,
                          ),
                        ],
                      ),

                      // Right Utility cluster
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            // Speed
                            ValueListenableBuilder<double>(
                              valueListenable: widget.rateListenable,
                              builder: (_, rate, __) => PopupMenuButton<double>(
                                tooltip: 'Tốc độ phát',
                                color: const Color(0xF0222226),
                                elevation: 8,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
                                ),
                                onSelected: widget.onRateChanged,
                                itemBuilder: (_) => [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                                    .map((r) => PopupMenuItem(
                                          value: r,
                                          height: 32,
                                          child: Text(
                                            '${r == rate ? "✓ " : "   "}$r×',
                                            style: const TextStyle(color: Colors.white, fontSize: 12.5),
                                          ),
                                        ))
                                    .toList(),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                  child: Text(
                                    rate == 1.0 ? '1×' : '$rate×',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: rate == 1.0 ? 0.72 : 0.98),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (audioList.length > 1)
                              PopupMenuButton<AudioTrack>(
                                tooltip: 'Âm thanh',
                                color: const Color(0xF0222226),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
                                ),
                                onSelected: widget.onAudioTrackSelected,
                                itemBuilder: (_) => audioList
                                    .map((t) => PopupMenuItem(
                                          value: t,
                                          height: 32,
                                          child: Text(
                                            '${t.id == widget.activeTrack.audio.id ? "✓ " : "   "}${t.title ?? t.language ?? "Track ${t.id}"}',
                                            style: const TextStyle(color: Colors.white, fontSize: 12.5),
                                          ),
                                        ))
                                    .toList(),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                                  child: Icon(CupertinoIcons.speaker_2, color: Colors.white.withValues(alpha: 0.82), size: 16),
                                ),
                              ),
                            if (subList.length > 2)
                              PopupMenuButton<SubtitleTrack>(
                                tooltip: 'Track phụ đề trong phim',
                                color: const Color(0xF0222226),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
                                ),
                                onSelected: widget.onSubTrackSelected,
                                itemBuilder: (_) => subList
                                    .map((t) => PopupMenuItem(
                                          value: t,
                                          height: 32,
                                          child: Text(
                                            '${t.id == widget.activeTrack.subtitle.id ? "✓ " : "   "}${t.title ?? t.language ?? t.id}',
                                            style: const TextStyle(color: Colors.white, fontSize: 12.5),
                                          ),
                                        ))
                                    .toList(),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                                  child: Icon(CupertinoIcons.captions_bubble, color: Colors.white.withValues(alpha: 0.82), size: 16),
                                ),
                              ),
                            const SizedBox(width: 2),
                            _OscIconBtn(
                              icon: CupertinoIcons.slider_horizontal_3,
                              size: 16.5,
                              active: widget.inspectorOpen || widget.aiRunning,
                              tooltip: widget.aiRunning ? 'Đang dịch AI (${widget.aiPercent}%)' : 'Bảng phụ đề & Giao diện',
                              onTap: widget.onToggleInspector,
                            ),
                            const SizedBox(width: 4),
                            _OscIconBtn(
                              icon: widget.isFullscreen ? CupertinoIcons.fullscreen_exit : CupertinoIcons.fullscreen,
                              size: 16,
                              tooltip: 'Toàn màn hình (F)',
                              onTap: widget.onToggleFullscreen,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  // BOTTOM ROW: Crisp QuickTime/IINA Timeline
                  ValueListenableBuilder<Duration>(
                    valueListenable: widget.durationListenable,
                    builder: (_, dur, __) {
                      final durMs = dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;
                      return ValueListenableBuilder<Duration>(
                        valueListenable: widget.positionListenable,
                        builder: (_, pos, __) {
                          final curMs = (_draggingMs ?? pos.inMilliseconds.toDouble()).clamp(0.0, durMs);
                          final curDur = Duration(milliseconds: curMs.round());
                          final remDur = dur - curDur;
                          return Row(
                            children: [
                              SizedBox(
                                width: 52,
                                child: Text(
                                  _fmt(curDur),
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.78),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                              Expanded(
                                child: MouseRegion(
                                  onEnter: (_) => setState(() => _hoveringScrub = true),
                                  onExit: (_) => setState(() => _hoveringScrub = false),
                                  child: SliderTheme(
                                    data: SliderThemeData(
                                      trackHeight: _hoveringScrub ? 4.5 : 3.0,
                                      thumbShape: RoundSliderThumbShape(
                                        enabledThumbRadius: _hoveringScrub ? 5.5 : 0.0,
                                      ),
                                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                                      activeTrackColor: Colors.white.withValues(alpha: 0.92),
                                      inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
                                      thumbColor: Colors.white,
                                    ),
                                    child: Slider(
                                      value: curMs,
                                      min: 0,
                                      max: durMs,
                                      onChangeStart: (v) => setState(() => _draggingMs = v),
                                      onChanged: (v) => setState(() => _draggingMs = v),
                                      onChangeEnd: (v) {
                                        widget.onSeek(Duration(milliseconds: v.round()));
                                        setState(() => _draggingMs = null);
                                      },
                                    ),
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: () => setState(() => _showRemaining = !_showRemaining),
                                child: SizedBox(
                                  width: 56,
                                  child: Text(
                                    _showRemaining ? _fmt(remDur, negative: true) : _fmt(dur),
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.62),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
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

class _OscIconBtn extends StatefulWidget {
  final IconData icon;
  final double size;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  const _OscIconBtn({
    required this.icon,
    required this.size,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  @override
  State<_OscIconBtn> createState() => _OscIconBtnState();
}

class _OscIconBtnState extends State<_OscIconBtn> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: widget.active
                  ? const Color(0x38F27CA4)
                  : (_hover ? Colors.white.withValues(alpha: 0.12) : Colors.transparent),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Icon(
              widget.icon,
              size: widget.size,
              color: widget.active
                  ? const Color(0xFFF699B8)
                  : Colors.white.withValues(alpha: _hover ? 1.0 : 0.86),
            ),
          ),
        ),
      ),
    );
  }
}

/// Unified frameless top bar (transparent over cinema video, system-adaptive on Welcome/Library).
class UnifiedTitleBar extends StatelessWidget {
  final String title;
  final bool cinemaOverlay;
  final List<Widget> trailing;

  const UnifiedTitleBar({
    super.key,
    required this.title,
    this.cinemaOverlay = false,
    this.trailing = const [],
  });

  @override
  Widget build(BuildContext context) {
    final isDark = cinemaOverlay || Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white.withValues(alpha: 0.86) : const Color(0xFF1D1D1F);

    return Container(
      height: 40,
      decoration: cinemaOverlay
          ? BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black.withValues(alpha: 0.56), Colors.transparent],
              ),
            )
          : null,
      child: Row(
        children: [
          // Reserve space for native macOS traffic lights (● ● ●)
          if (Platform.isMacOS) const SizedBox(width: 78),
          if (!Platform.isMacOS) const SizedBox(width: 14),
          Expanded(
            child: DragToMoveArea(
              child: Align(
                alignment: Platform.isMacOS ? Alignment.center : Alignment.centerLeft,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
            ),
          ),
          ...trailing,
          if (Platform.isWindows) ...[
            const SizedBox(width: 4),
            _WinCaptionBtn(icon: Icons.remove, fg: fg, onTap: windowManager.minimize),
            _WinCaptionBtn(
              icon: Icons.crop_square_rounded,
              fg: fg,
              onTap: () async {
                if (await windowManager.isMaximized()) {
                  await windowManager.unmaximize();
                } else {
                  await windowManager.maximize();
                }
              },
            ),
            _WinCaptionBtn(icon: Icons.close, fg: fg, isClose: true, onTap: windowManager.close),
          ] else
            const SizedBox(width: 12),
        ],
      ),
    );
  }
}

class _WinCaptionBtn extends StatefulWidget {
  final IconData icon;
  final Color fg;
  final bool isClose;
  final VoidCallback onTap;

  const _WinCaptionBtn({required this.icon, required this.fg, required this.onTap, this.isClose = false});

  @override
  State<_WinCaptionBtn> createState() => _WinCaptionBtnState();
}

class _WinCaptionBtnState extends State<_WinCaptionBtn> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          width: 42,
          height: 40,
          color: _hover
              ? (widget.isClose ? const Color(0xFFE81123) : Colors.white.withValues(alpha: 0.12))
              : Colors.transparent,
          alignment: Alignment.center,
          child: Icon(
            widget.icon,
            size: 15,
            color: (_hover && widget.isClose) ? Colors.white : widget.fg,
          ),
        ),
      ),
    );
  }
}
