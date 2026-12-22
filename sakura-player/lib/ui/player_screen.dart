import 'dart:async';
import 'dart:io';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../models/subtitle_models.dart';
import '../services/ai_subtitle_engine.dart';
import '../services/jp_tokenizer.dart';
import '../services/sakura_api.dart';
import '../services/srt_parser.dart';
import '../services/word_store.dart';
import 'cinema_osc.dart';
import 'kotoba_view.dart';
import 'studio_drawer.dart';
import 'subtitle_overlay.dart';

class PlayerScreen extends StatefulWidget {
  final WordStore wordStore;
  final String? initialFilePath;

  const PlayerScreen({
    super.key,
    required this.wordStore,
    this.initialFilePath,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> with WindowListener {
  static const _kPrefsKey = 'sakura_player_prefs_v5';
  static const _kRecentKey = 'sakura_player_recent_v5';

  late final Player _player;
  late final VideoController _videoController;
  final AiSubtitleEngine _aiEngine = AiSubtitleEngine();
  final FocusNode _focusNode = FocusNode();

  // Isolated high-frequency ValueNotifiers -> ZERO full-screen setState during 60fps playback!
  final ValueNotifier<Duration> _posVN = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> _durVN = ValueNotifier(Duration.zero);
  final ValueNotifier<bool> _playingVN = ValueNotifier(false);
  final ValueNotifier<double> _volVN = ValueNotifier(100.0);
  final ValueNotifier<double> _rateVN = ValueNotifier(1.0);
  final ValueNotifier<bool> _hudVisibleVN = ValueNotifier(true);
  final ValueNotifier<List<JpToken>> _jpTokensVN = ValueNotifier(const []);
  final ValueNotifier<String> _viTextVN = ValueNotifier('');

  PlayerPrefs _prefs = const PlayerPrefs();
  List<String> _recentMovies = [];

  bool _showKotoba = false;
  bool _inspectorOpen = false;
  bool _isFullscreen = false;
  bool _draggingFile = false;
  bool _closing = false;
  double _volBeforeMute = 100.0;
  Timer? _hideHudTimer;
  DateTime _lastPosUiPush = DateTime.fromMillisecondsSinceEpoch(0);

  // Movie & tracks state (low-frequency changes only)
  String? _moviePath;
  Tracks _tracks = const Tracks();
  Track _activeTrack = const Track();

  // Subtitle sources & active lines
  String _jpSource = 'movie';
  String _viSource = 'movie';
  List<SubCue> _srtJpCues = [];
  List<SubCue> _srtViCues = [];
  String? _srtJpName;
  String? _srtViName;
  double _viOffsetSec = 0.0;

  String _embeddedPrimaryText = '';
  String _embeddedSecondaryText = '';
  String _currentJpText = '';
  String _currentViText = '';
  int _tokSeq = 0;

  // Hover / Tap Dictionary Popup state
  String? _activeSurface;
  Offset _popupAnchor = Offset.zero;
  LookupResult? _lookupResult;
  bool _lookupLoading = false;
  bool _popupPinned = false;
  bool _hoveringPopup = false;
  bool _pausedByHover = false;
  Timer? _popupCloseTimer;

  final List<StreamSubscription<dynamic>> _subs = [];

  @override
  void initState() {
    super.initState();
    _player = Player(
      configuration: const PlayerConfiguration(
        osc: false,
        title: 'Sakura Player',
        bufferSize: 64 * 1024 * 1024,
      ),
    );
    _videoController = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: true,
        // macOS libmpv OpenGL FBO requires 'auto-copy' (VideoToolbox GPU decode + safe copy
        // to CVPixelBuffer) to avoid black frames on Apple Silicon / HEVC 10-bit!
        hwdec: Platform.isMacOS ? 'auto-copy' : 'auto-safe',
      ),
    );
    _configureMpvPerformance();
    _bindPlayerStreams();
    _loadSavedPrefs();
    windowManager.addListener(this);
    windowManager.setPreventClose(true);

    if (widget.initialFilePath != null && widget.initialFilePath!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openMovie(widget.initialFilePath!));
    }
  }

  Future<void> _configureMpvPerformance() async {
    try {
      final mpv = _player.platform as dynamic;
      // Do NOT override hwdec or vo here — VideoControllerConfiguration sets them safely
      // before mpv_render_context_create! Only tune demuxer cache & disable built-in mpv subs.
      await mpv.setProperty('cache', 'yes');
      await mpv.setProperty('demuxer-max-bytes', '128MiB');
      await mpv.setProperty('demuxer-readahead-secs', '20');
      await mpv.setProperty('hr-seek', 'yes');
      await mpv.setProperty('sub-visibility', 'no');
    } catch (_) {}
  }

  void _bindPlayerStreams() {
    _subs.add(_player.stream.playing.listen((v) {
      _playingVN.value = v;
      if (!v) {
        _hudVisibleVN.value = true;
        _hideHudTimer?.cancel();
      } else {
        _scheduleHideHud();
      }
    }));

    _subs.add(_player.stream.position.listen((pos) {
      _refreshActiveSubtitles(pos);
      final now = DateTime.now();
      final minGapMs = _hudVisibleVN.value ? 65 : 250;
      if (now.difference(_lastPosUiPush).inMilliseconds >= minGapMs) {
        _lastPosUiPush = now;
        _posVN.value = pos;
      }
    }));

    _subs.add(_player.stream.duration.listen((dur) {
      _durVN.value = dur;
    }));
    _subs.add(_player.stream.volume.listen((vol) {
      _volVN.value = vol;
    }));
    _subs.add(_player.stream.rate.listen((r) {
      _rateVN.value = r;
    }));
    _subs.add(_player.stream.tracks.listen((t) {
      if (mounted) setState(() => _tracks = t);
    }));
    _subs.add(_player.stream.track.listen((t) {
      if (mounted) setState(() => _activeTrack = t);
    }));
    _subs.add(_player.stream.subtitle.listen((lines) {
      _embeddedPrimaryText = lines.isNotEmpty ? SrtParser.cleanText(lines[0]) : '';
      _embeddedSecondaryText = lines.length > 1 ? SrtParser.cleanText(lines[1]) : '';
      _refreshActiveSubtitles(_posVN.value);
    }));
  }

  Future<void> _loadSavedPrefs() async {
    final sp = await SharedPreferences.getInstance();
    final loaded = PlayerPrefs.decode(sp.getString(_kPrefsKey));
    final recents = sp.getStringList(_kRecentKey) ?? [];
    if (mounted) {
      setState(() {
        _prefs = loaded;
        _recentMovies = recents.where((path) => File(path).existsSync()).toList();
      });
    }
  }

  Future<void> _savePrefs(PlayerPrefs next) async {
    setState(() => _prefs = next);
    _refreshActiveSubtitles(_posVN.value, force: true);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kPrefsKey, next.encode());
  }

  Future<void> _addRecent(String filePath) async {
    _recentMovies.remove(filePath);
    _recentMovies.insert(0, filePath);
    if (_recentMovies.length > 10) _recentMovies = _recentMovies.sublist(0, 10);
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList(_kRecentKey, _recentMovies);
  }

  Future<void> _removeRecent(String filePath) async {
    setState(() => _recentMovies.remove(filePath));
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList(_kRecentKey, _recentMovies);
  }

  Future<void> _openMovie(String filePath) async {
    final ext = p.extension(filePath).toLowerCase();
    if (ext == '.srt' || ext == '.ass' || ext == '.ssa' || ext == '.vtt') {
      await _loadExternalSrt(filePath);
      return;
    }

    _aiEngine.reset();
    _closePopup();
    _currentJpText = '';
    _currentViText = '';
    _jpTokensVN.value = const [];
    _viTextVN.value = '';
    _posVN.value = Duration.zero;

    setState(() {
      _moviePath = filePath;
      _showKotoba = false;
      _srtJpCues = [];
      _srtViCues = [];
      _srtJpName = null;
      _srtViName = null;
      _jpSource = 'movie';
      _viSource = 'movie';
      _viOffsetSec = 0.0;
    });

    await _addRecent(filePath);
    try {
      await windowManager.setTitle(p.basenameWithoutExtension(filePath));
    } catch (_) {}

    // Ensure NativeVideoController & TextureHW are fully initialized before opening media!
    try {
      await _videoController.platform.future.timeout(const Duration(seconds: 5));
    } catch (_) {}
    await _player.open(Media(filePath), play: true);

    // Auto-discover companion .ja.sakura.srt / .vi.sakura.srt / .srt files next to movie
    final found = await SrtParser.discoverCompanionSubs(filePath);
    if (found.jaPath != null) {
      final cues = await SrtParser.parseFile(found.jaPath!);
      if (cues.isNotEmpty && mounted) {
        setState(() {
          _srtJpCues = cues;
          _srtJpName = p.basename(found.jaPath!);
          _jpSource = 'srt';
        });
      }
    }
    if (found.viPath != null) {
      final cues = await SrtParser.parseFile(found.viPath!);
      if (cues.isNotEmpty && mounted) {
        setState(() {
          _srtViCues = cues;
          _srtViName = p.basename(found.viPath!);
          _viSource = 'srt';
        });
      }
    }

    _refreshActiveSubtitles(_posVN.value, force: true);
    _revealHud();
  }

  Future<void> _loadExternalSrt(String srtPath, {bool? forceJp}) async {
    final cues = await SrtParser.parseFile(srtPath);
    if (cues.isEmpty) return;
    final sample = cues.take(12).map((c) => c.text).join(' ');
    final isJp = forceJp ?? SrtParser.hasJapanese(sample);
    if (mounted) {
      setState(() {
        if (isJp) {
          _srtJpCues = cues;
          _srtJpName = p.basename(srtPath);
          _jpSource = 'srt';
          _prefs = _prefs.copyWith(jpEnabled: true);
        } else {
          _srtViCues = cues;
          _srtViName = p.basename(srtPath);
          _viSource = 'srt';
          _prefs = _prefs.copyWith(viEnabled: true);
        }
      });
      _refreshActiveSubtitles(_posVN.value, force: true);
    }
  }

  Future<void> _pickMovieDialog() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Chọn tệp video',
      type: FileType.custom,
      allowedExtensions: ['mkv', 'mp4', 'mov', 'avi', 'webm', 'm4v', 'ts', 'flv', 'wmv'],
    );
    final path = res?.files.single.path;
    if (path != null && path.isNotEmpty) {
      await _openMovie(path);
    }
  }

  Future<void> _pickSrtDialog({required bool forJp}) async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: forJp ? 'Chọn phụ đề Tiếng Nhật (.srt/.ass/.vtt)' : 'Chọn phụ đề Tiếng Việt (.srt/.ass/.vtt)',
      type: FileType.custom,
      allowedExtensions: ['srt', 'ass', 'ssa', 'vtt'],
    );
    final path = res?.files.single.path;
    if (path != null && path.isNotEmpty) {
      await _loadExternalSrt(path, forceJp: forJp);
    }
  }

  void _refreshActiveSubtitles(Duration pos, {bool force = false}) {
    final sec = pos.inMilliseconds / 1000.0;

    final pIsJp = SrtParser.hasJapanese(_embeddedPrimaryText);
    final sIsJp = SrtParser.hasJapanese(_embeddedSecondaryText);
    String embJp = '';
    String embVi = '';
    if (pIsJp && !sIsJp) {
      embJp = _embeddedPrimaryText;
      embVi = _embeddedSecondaryText;
    } else if (!pIsJp && sIsJp) {
      embJp = _embeddedSecondaryText;
      embVi = _embeddedPrimaryText;
    } else if (pIsJp && sIsJp) {
      embJp = _embeddedPrimaryText;
      embVi = _embeddedSecondaryText;
    } else {
      embVi = _embeddedPrimaryText.isNotEmpty ? _embeddedPrimaryText : _embeddedSecondaryText;
    }

    String jp = '';
    if (_prefs.jpEnabled) {
      if (_jpSource == 'srt') {
        jp = SrtParser.findCueAt(_srtJpCues, sec)?.text ?? '';
      } else if (_jpSource == 'ai') {
        jp = SrtParser.findCueAt(_aiEngine.cues, sec)?.text ?? '';
      } else {
        jp = embJp;
      }
    }

    String vi = '';
    if (_prefs.viEnabled) {
      final viSec = sec - _viOffsetSec;
      if (_viSource == 'srt') {
        vi = SrtParser.findCueAt(_srtViCues, viSec)?.text ?? '';
      } else if (_viSource == 'ai') {
        vi = SrtParser.findCueAt(_aiEngine.cues, viSec)?.vi ?? '';
      } else {
        vi = embVi;
      }
    }

    if (!force && jp == _currentJpText && vi == _currentViText) return;
    final jpChanged = force || jp != _currentJpText;
    _currentJpText = jp;
    _currentViText = vi;
    _viTextVN.value = vi;

    if (!jpChanged) return;
    if (jp.isEmpty) {
      _jpTokensVN.value = const [];
      if (_activeSurface != null && !_popupPinned) _closePopup();
      return;
    }

    final seq = ++_tokSeq;
    JpTokenizer.tokenize(jp).then((tokens) {
      if (!mounted || seq != _tokSeq) return;
      _jpTokensVN.value = tokens;
    });
  }

  void _revealHud() {
    if (!_hudVisibleVN.value) _hudVisibleVN.value = true;
    _scheduleHideHud();
  }

  void _scheduleHideHud() {
    _hideHudTimer?.cancel();
    _hideHudTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted && _playingVN.value && !_inspectorOpen && _activeSurface == null) {
        _hudVisibleVN.value = false;
      }
    });
  }

  Future<void> _toggleFullscreen() async {
    try {
      final next = !_isFullscreen;
      await windowManager.setFullScreen(next);
      if (mounted) setState(() => _isFullscreen = next);
    } catch (_) {}
  }

  void _toggleMute() {
    if (_volVN.value > 0.5) {
      _volBeforeMute = _volVN.value;
      _player.setVolume(0);
    } else {
      _player.setVolume(_volBeforeMute > 5 ? _volBeforeMute : 80);
    }
  }

  void _onTokenHoverOrTap(JpToken token, Offset globalPos, bool pin) {
    _popupCloseTimer?.cancel();
    if (pin && _popupPinned && _activeSurface == token.surface) {
      _closePopup();
      return;
    }
    if (!pin && _popupPinned) return;

    if (_playingVN.value && !_pausedByHover) {
      _pausedByHover = true;
      _player.pause();
    }

    final surf = token.surface;
    setState(() {
      _activeSurface = surf;
      _popupAnchor = globalPos;
      _popupPinned = pin;
      _lookupLoading = true;
      _lookupResult = LookupResult(surface: surf, word: surf, reading: token.reading, meaning: '');
    });

    SakuraApi.lookupWord(surf).then((res) {
      if (!mounted || _activeSurface != surf) return;
      setState(() {
        _lookupLoading = false;
        _lookupResult = res.reading.isEmpty && token.reading.isNotEmpty
            ? LookupResult(
                surface: res.surface,
                word: res.word,
                reading: token.reading,
                meaning: res.meaning,
                meaningEn: res.meaningEn,
                pos: res.pos,
                jlpt: res.jlpt,
                topic: res.topic,
              )
            : res;
      });
    });
  }

  void _scheduleClosePopup() {
    if (_popupPinned) return;
    _popupCloseTimer?.cancel();
    _popupCloseTimer = Timer(const Duration(milliseconds: 340), () {
      if (!_popupPinned && !_hoveringPopup) _closePopup();
    });
  }

  void _closePopup() {
    _popupCloseTimer?.cancel();
    final resume = _pausedByHover;
    _pausedByHover = false;
    if (mounted) {
      setState(() {
        _activeSurface = null;
        _lookupResult = null;
        _lookupLoading = false;
        _popupPinned = false;
        _hoveringPopup = false;
      });
    }
    if (resume) _player.play();
  }

  void _toggleFullMovieAi() {
    if (_moviePath == null) return;
    if (_aiEngine.running) {
      _aiEngine.stop();
      return;
    }
    setState(() {
      _jpSource = 'ai';
      _prefs = _prefs.copyWith(jpEnabled: true);
      if (_srtViCues.isEmpty) {
        _viSource = 'ai';
        _prefs = _prefs.copyWith(viEnabled: true);
      }
    });
    _aiEngine.startFullMovie(
      moviePath: _moviePath!,
      durationSec: _durVN.value.inMilliseconds / 1000.0,
      focusSec: _posVN.value.inMilliseconds / 1000.0,
      onCuesUpdated: (_) => _refreshActiveSubtitles(_posVN.value, force: true),
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent evt) {
    if (evt is! KeyDownEvent || _showKotoba) return KeyEventResult.ignored;
    final key = evt.logicalKey;
    final meta = HardwareKeyboard.instance.isMetaPressed || HardwareKeyboard.instance.isControlPressed;
    if (meta && key == LogicalKeyboardKey.keyO) {
      _pickMovieDialog();
      return KeyEventResult.handled;
    }
    if (_moviePath == null) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.space) {
      _player.playOrPause();
      _revealHud();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      final target = _posVN.value + const Duration(seconds: 5);
      _player.seek(target > _durVN.value ? _durVN.value : target);
      _revealHud();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      final target = _posVN.value - const Duration(seconds: 5);
      _player.seek(target < Duration.zero ? Duration.zero : target);
      _revealHud();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _player.setVolume((_volVN.value + 5).clamp(0, 100));
      _revealHud();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _player.setVolume((_volVN.value - 5).clamp(0, 100));
      _revealHud();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
      _revealHud();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF) {
      _toggleFullscreen();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_activeSurface != null) {
        _closePopup();
      } else if (_inspectorOpen) {
        setState(() => _inspectorOpen = false);
      } else if (_isFullscreen) {
        _toggleFullscreen();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Future<void> onWindowClose() async {
    if (_closing) return;
    _closing = true;
    try {
      _hideHudTimer?.cancel();
      _popupCloseTimer?.cancel();
      _aiEngine.stop();
      for (final s in _subs) {
        await s.cancel();
      }
      _subs.clear();
      await _player.stop();
      await _player.dispose();
    } catch (_) {}
    try {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {}
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _hideHudTimer?.cancel();
    _popupCloseTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _posVN.dispose();
    _durVN.dispose();
    _playingVN.dispose();
    _volVN.dispose();
    _rateVN.dispose();
    _hudVisibleVN.dispose();
    _jpTokensVN.dispose();
    _viTextVN.dispose();
    _aiEngine.dispose();
    _focusNode.dispose();
    if (!_closing) {
      _player.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasMovie = _moviePath != null;

    return Scaffold(
      backgroundColor: (_showKotoba || !hasMovie) ? Theme.of(context).scaffoldBackgroundColor : Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Keep cinema stage & Video texture alive even when browsing Kotoba!
          Offstage(
            offstage: _showKotoba,
            child: DropTarget(
              onDragEntered: (_) => setState(() => _draggingFile = true),
              onDragExited: (_) => setState(() => _draggingFile = false),
              onDragDone: (detail) {
                setState(() => _draggingFile = false);
                if (detail.files.isNotEmpty) _openMovie(detail.files.first.path);
              },
              child: Focus(
                focusNode: _focusNode,
                autofocus: !_showKotoba,
                onKeyEvent: _handleKeyEvent,
                child: hasMovie ? _buildCinemaStage() : _buildWelcomeWindow(context),
              ),
            ),
          ),
          if (_showKotoba)
            KotobaView(
              store: widget.wordStore,
              onBackToPlayer: () => setState(() => _showKotoba = false),
            ),
        ],
      ),
    );
  }

  /// Cinema Stage: isolated RepaintBoundary GPU video + zero-setState HUD + right-docked IINA Inspector.
  Widget _buildCinemaStage() {
    final movieName = p.basenameWithoutExtension(_moviePath!);
    return MouseRegion(
      onHover: (_) => _revealHud(),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final vp = Size(constraints.maxWidth, constraints.maxHeight);
          return Stack(
            children: [
              // 1. Hardware-Accelerated libmpv GPU Video Layer (unwrapped from RepaintBoundary so TextureLayer always composites!)
              Positioned.fill(
                child: GestureDetector(
                  onTap: () {
                    if (_activeSurface != null) {
                      _closePopup();
                    } else if (_inspectorOpen) {
                      setState(() => _inspectorOpen = false);
                    } else {
                      _player.playOrPause();
                      _revealHud();
                    }
                  },
                  onDoubleTap: _toggleFullscreen,
                  child: Video(
                    controller: _videoController,
                    controls: NoVideoControls,
                    fill: Colors.black,
                  ),
                ),
              ),

              // 2. Independent Draggable Vietnamese Subtitle (isolated ValueListenable)
              if (_prefs.viEnabled)
                ValueListenableBuilder<String>(
                  valueListenable: _viTextVN,
                  builder: (_, viText, __) {
                    if (viText.isEmpty) return const SizedBox.shrink();
                    return DraggableViSubtitle(
                      text: viText,
                      fontSize: _prefs.viSize,
                      style: _prefs.viStyle,
                      xFrac: _prefs.viPosX,
                      yFrac: _prefs.viPosY,
                      viewportSize: vp,
                      onMoved: (x, y, done) {
                        final next = _prefs.copyWith(viPosX: x, viPosY: y);
                        if (done) {
                          _savePrefs(next);
                        } else {
                          setState(() => _prefs = next);
                        }
                      },
                    );
                  },
                ),

              // 3. Independent Draggable Interactive Japanese Subtitle + Furigana
              if (_prefs.jpEnabled)
                ValueListenableBuilder<List<JpToken>>(
                  valueListenable: _jpTokensVN,
                  builder: (_, tokens, __) {
                    if (tokens.isEmpty) return const SizedBox.shrink();
                    return DraggableJpSubtitle(
                      tokens: tokens,
                      fontSize: _prefs.jpSize,
                      style: _prefs.jpStyle,
                      showFurigana: _prefs.furiganaEnabled,
                      activeSurface: _activeSurface,
                      xFrac: _prefs.jpPosX,
                      yFrac: _prefs.jpPosY,
                      viewportSize: vp,
                      onMoved: (x, y, done) {
                        final next = _prefs.copyWith(jpPosX: x, jpPosY: y);
                        if (done) {
                          _savePrefs(next);
                        } else {
                          setState(() => _prefs = next);
                        }
                      },
                      onTokenHoverOrTap: _onTokenHoverOrTap,
                      onTokenLeave: _scheduleClosePopup,
                    );
                  },
                ),

              // 4. Dictionary Hover Popup
              if (_activeSurface != null)
                ListenableBuilder(
                  listenable: widget.wordStore,
                  builder: (context, _) {
                    final dictWord = _lookupResult?.word.isNotEmpty == true ? _lookupResult!.word : _activeSurface!;
                    return DictionaryPopupCard(
                      anchor: _popupAnchor,
                      viewport: vp,
                      surface: _activeSurface!,
                      result: _lookupResult,
                      loading: _lookupLoading,
                      saved: widget.wordStore.hasWord(dictWord),
                      onSave: () {
                        if (_lookupResult == null) return;
                        widget.wordStore.saveFromLookup(
                          _lookupResult!,
                          movieTitle: movieName,
                          contextSentence: _currentJpText,
                        );
                      },
                      onSpeak: () => widget.wordStore.speakJapanese(dictWord),
                      onClose: _closePopup,
                      onMouseEnter: () {
                        _hoveringPopup = true;
                        _popupCloseTimer?.cancel();
                      },
                      onMouseExit: () {
                        _hoveringPopup = false;
                        _scheduleClosePopup();
                      },
                    );
                  },
                ),

              // 5. Auto-Hiding Floating QuickTime/IINA Bottom OSC (UNMOUNTED when hidden -> 0 GPU blur cost!)
              ValueListenableBuilder<bool>(
                valueListenable: _hudVisibleVN,
                builder: (_, visible, __) {
                  if (!visible) return const SizedBox.shrink();
                  return Positioned(
                    left: 20,
                    right: _inspectorOpen ? 338 : 20,
                    bottom: 24,
                    child: Center(
                      child: ListenableBuilder(
                        listenable: _aiEngine,
                        builder: (_, __) => QuickTimeFloatingOsc(
                          positionListenable: _posVN,
                          durationListenable: _durVN,
                          playingListenable: _playingVN,
                          volumeListenable: _volVN,
                          rateListenable: _rateVN,
                          tracks: _tracks,
                          activeTrack: _activeTrack,
                          inspectorOpen: _inspectorOpen,
                          isFullscreen: _isFullscreen,
                          aiRunning: _aiEngine.running,
                          aiPercent: _aiEngine.percent,
                          onPlayPause: _player.playOrPause,
                          onSeek: (d) {
                            _posVN.value = d;
                            _player.seek(d);
                          },
                          onSkipBack: () {
                            final t = _posVN.value - const Duration(seconds: 5);
                            final clamped = t < Duration.zero ? Duration.zero : t;
                            _posVN.value = clamped;
                            _player.seek(clamped);
                          },
                          onSkipForward: () {
                            final t = _posVN.value + const Duration(seconds: 5);
                            final clamped = t > _durVN.value ? _durVN.value : t;
                            _posVN.value = clamped;
                            _player.seek(clamped);
                          },
                          onVolumeChanged: (v) => _player.setVolume(v),
                          onToggleMute: _toggleMute,
                          onRateChanged: (r) => _player.setRate(r),
                          onAudioTrackSelected: (t) => _player.setAudioTrack(t),
                          onSubTrackSelected: (t) {
                            _player.setSubtitleTrack(t);
                            setState(() => _jpSource = 'movie');
                          },
                          onToggleInspector: () => setState(() => _inspectorOpen = !_inspectorOpen),
                          onToggleFullscreen: _toggleFullscreen,
                          onHoverPing: _revealHud,
                        ),
                      ),
                    ),
                  );
                },
              ),

              // 6. Right-Docked Native IINA Inspector Sidebar
              if (_inspectorOpen)
                Positioned(
                  top: 0,
                  right: 0,
                  bottom: 0,
                  child: StudioDrawer(
                    movieName: movieName,
                    prefs: _prefs,
                    jpSource: _jpSource,
                    viSource: _viSource,
                    jpSrtName: _srtJpName,
                    viSrtName: _srtViName,
                    viOffsetSec: _viOffsetSec,
                    aiEngine: _aiEngine,
                    onClose: () => setState(() => _inspectorOpen = false),
                    onPrefsChanged: _savePrefs,
                    onJpSourceChanged: (s) {
                      setState(() => _jpSource = s);
                      _refreshActiveSubtitles(_posVN.value, force: true);
                    },
                    onViSourceChanged: (s) {
                      setState(() => _viSource = s);
                      _refreshActiveSubtitles(_posVN.value, force: true);
                    },
                    onPickJpSrt: () => _pickSrtDialog(forJp: true),
                    onPickViSrt: () => _pickSrtDialog(forJp: false),
                    onViOffsetChanged: (v) {
                      setState(() => _viOffsetSec = v);
                      _refreshActiveSubtitles(_posVN.value, force: true);
                    },
                    onToggleFullMovieAi: _toggleFullMovieAi,
                  ),
                ),

              // 7. Auto-Hiding Frameless Top Cinema Titlebar
              ValueListenableBuilder<bool>(
                valueListenable: _hudVisibleVN,
                builder: (_, visible, __) {
                  if (!visible && !_inspectorOpen) return const SizedBox.shrink();
                  return Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: UnifiedTitleBar(
                      title: movieName,
                      cinemaOverlay: true,
                      trailing: [
                        _TopBarChip(
                          icon: CupertinoIcons.folder,
                          label: 'Mở tệp',
                          onTap: _pickMovieDialog,
                        ),
                        const SizedBox(width: 6),
                        _TopBarChip(
                          icon: CupertinoIcons.book,
                          label: 'Từ vựng',
                          onTap: () {
                            if (_playingVN.value) _player.pause();
                            setState(() => _showKotoba = true);
                          },
                        ),
                        const SizedBox(width: 6),
                        _TopBarChip(
                          icon: CupertinoIcons.sidebar_right,
                          label: 'Phụ đề',
                          active: _inspectorOpen,
                          onTap: () => setState(() => _inspectorOpen = !_inspectorOpen),
                        ),
                      ],
                    ),
                  );
                },
              ),

              // 8. Drag-and-drop highlight
              if (_draggingFile) _buildDropOverlay(),
            ],
          );
        },
      ),
    );
  }

  /// Authentic IINA-style 2-column Welcome Window that adapts cleanly to macOS/Windows Light & Dark Mode!
  Widget _buildWelcomeWindow(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF141416) : const Color(0xFFF5F5F7);
    final panelBg = isDark ? const Color(0xFF1C1C20) : Colors.white;
    final borderCol = isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.08);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F);
    final muted = isDark ? const Color(0xFF8E8E93) : const Color(0xFF6E6E73);
    final accent = isDark ? const Color(0xFFF27CA4) : const Color(0xFFD94A7A);

    return Stack(
      children: [
        Container(
          color: bg,
          child: Column(
            children: [
              UnifiedTitleBar(
                title: '',
                cinemaOverlay: false,
                trailing: [
                  TextButton.icon(
                    onPressed: () => setState(() => _showKotoba = true),
                    icon: Icon(CupertinoIcons.book, size: 15, color: muted),
                    label: Text('Kho từ vựng (${widget.wordStore.words.length})', style: TextStyle(color: muted, fontSize: 12)),
                  ),
                ],
              ),
              Expanded(
                child: Center(
                  child: Container(
                    width: 680,
                    height: 380,
                    decoration: BoxDecoration(
                      color: panelBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderCol, width: 1),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.06),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        // Left Column: Brand + Primary Actions (Classic IINA Welcome Window)
                        SizedBox(
                          width: 280,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 30),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Image.asset('assets/app_icon.png', width: 92, height: 92, filterQuality: FilterQuality.high),
                                const SizedBox(height: 14),
                                Text(
                                  'Sakura Player',
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 21,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.4,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text('Phiên bản 5.1 · libmpv', style: TextStyle(color: muted, fontSize: 11.5)),
                                const SizedBox(height: 24),
                                SizedBox(
                                  width: double.infinity,
                                  height: 34,
                                  child: FilledButton.icon(
                                    onPressed: _pickMovieDialog,
                                    icon: const Icon(CupertinoIcons.folder_open, size: 15),
                                    label: const Text('Mở tệp video…', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: accent,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  width: double.infinity,
                                  height: 34,
                                  child: OutlinedButton.icon(
                                    onPressed: () => setState(() => _showKotoba = true),
                                    icon: Icon(CupertinoIcons.book, size: 15, color: ink),
                                    label: Text('Kho từ vựng & Thẻ nhớ', style: TextStyle(color: ink, fontSize: 12.5, fontWeight: FontWeight.w500)),
                                    style: OutlinedButton.styleFrom(
                                      side: BorderSide(color: borderCol),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  'Kéo thả phim hoặc phụ đề .srt vào đây',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: muted, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ),
                        VerticalDivider(width: 1, color: borderCol),
                        // Right Column: Recent Files List
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'GẦN ĐÂY',
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Expanded(
                                  child: _recentMovies.isEmpty
                                      ? Center(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(CupertinoIcons.film, size: 32, color: muted.withValues(alpha: 0.45)),
                                              const SizedBox(height: 8),
                                              Text(
                                                'Chưa có tệp xem gần đây',
                                                style: TextStyle(color: muted, fontSize: 12.5),
                                              ),
                                            ],
                                          ),
                                        )
                                      : ListView.separated(
                                          itemCount: _recentMovies.length,
                                          separatorBuilder: (_, __) => Divider(height: 1, color: borderCol),
                                          itemBuilder: (ctx, i) {
                                            final path = _recentMovies[i];
                                            return InkWell(
                                              onTap: () => _openMovie(path),
                                              borderRadius: BorderRadius.circular(7),
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                                                child: Row(
                                                  children: [
                                                    Icon(CupertinoIcons.play_rectangle, size: 17, color: accent),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Text(
                                                            p.basenameWithoutExtension(path),
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: TextStyle(color: ink, fontSize: 12.5, fontWeight: FontWeight.w500),
                                                          ),
                                                          Text(
                                                            p.basename(p.dirname(path)),
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: TextStyle(color: muted, fontSize: 10.8),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    IconButton(
                                                      onPressed: () => _removeRecent(path),
                                                      icon: Icon(CupertinoIcons.xmark, size: 12, color: muted),
                                                      padding: EdgeInsets.zero,
                                                      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
        if (_draggingFile) _buildDropOverlay(),
      ],
    );
  }

  Widget _buildDropOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.65),
        alignment: Alignment.center,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
          decoration: BoxDecoration(
            color: const Color(0xEE1C1C20),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFF27CA4), width: 1.5),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.tray_arrow_down, color: Color(0xFFF27CA4), size: 22),
              SizedBox(width: 10),
              Text(
                'Thả tệp video hoặc phụ đề (.srt) để mở',
                style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBarChip extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _TopBarChip({required this.icon, required this.label, required this.onTap, this.active = false});

  @override
  State<_TopBarChip> createState() => _TopBarChipState();
}

class _TopBarChipState extends State<_TopBarChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: widget.active
                ? const Color(0x45E86A98)
                : (_hover ? Colors.white.withValues(alpha: 0.16) : Colors.black.withValues(alpha: 0.34)),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: widget.active ? const Color(0x99F699B8) : Colors.white.withValues(alpha: 0.14),
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 13.5, color: Colors.white.withValues(alpha: 0.9)),
              const SizedBox(width: 5),
              Text(widget.label, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}
