import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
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

class _PlayerScreenState extends State<PlayerScreen> {
  static const _kPrefsKey = 'sakura_player_prefs_v5';
  static const _kRecentKey = 'sakura_player_recent_v5';

  late final Player _player;
  late final VideoController _videoController;
  final AiSubtitleEngine _aiEngine = AiSubtitleEngine();
  final FocusNode _focusNode = FocusNode();

  PlayerPrefs _prefs = const PlayerPrefs();
  List<String> _recentMovies = [];

  bool _showKotoba = false;
  bool _drawerOpen = false;
  bool _controlsVisible = true;
  bool _isFullscreen = false;
  bool _draggingFile = false;
  Timer? _hideControlsTimer;

  // Movie & playback state
  String? _moviePath;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _volume = 100.0;
  double _rate = 1.0;
  Tracks _tracks = const Tracks();
  Track _activeTrack = const Track();

  // Subtitle sources & active lines
  String _jpSource = 'movie'; // 'movie' | 'srt' | 'ai'
  String _viSource = 'movie'; // 'movie' | 'srt' | 'ai'
  List<SubCue> _srtJpCues = [];
  List<SubCue> _srtViCues = [];
  String? _srtJpName;
  String? _srtViName;
  double _viOffsetSec = 0.0;

  String _embeddedPrimaryText = '';
  String _embeddedSecondaryText = '';
  String _currentJpText = '';
  String _currentViText = '';
  List<JpToken> _currentJpTokens = [];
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
      ),
    );
    _videoController = VideoController(_player);
    _bindPlayerStreams();
    _loadSavedPrefs();

    if (widget.initialFilePath != null && widget.initialFilePath!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openMovie(widget.initialFilePath!));
    }
  }

  void _bindPlayerStreams() {
    _subs.add(_player.stream.playing.listen((v) {
      if (mounted) setState(() => _playing = v);
    }));
    _subs.add(_player.stream.position.listen((pos) {
      _position = pos;
      _refreshActiveSubtitles();
      if (mounted && _controlsVisible) setState(() {});
    }));
    _subs.add(_player.stream.duration.listen((dur) {
      if (mounted) setState(() => _duration = dur);
    }));
    _subs.add(_player.stream.volume.listen((vol) {
      if (mounted) setState(() => _volume = vol);
    }));
    _subs.add(_player.stream.rate.listen((r) {
      if (mounted) setState(() => _rate = r);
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
      _refreshActiveSubtitles();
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
    _refreshActiveSubtitles(force: true);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kPrefsKey, next.encode());
  }

  Future<void> _addRecent(String filePath) async {
    _recentMovies.remove(filePath);
    _recentMovies.insert(0, filePath);
    if (_recentMovies.length > 8) _recentMovies = _recentMovies.sublist(0, 8);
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
      _currentJpText = '';
      _currentViText = '';
      _currentJpTokens = [];
    });

    await _addRecent(filePath);
    try {
      await windowManager.setTitle('Sakura Player — ${p.basenameWithoutExtension(filePath)}');
    } catch (_) {}

    await _player.open(Media(filePath), play: true);
    // Keep mpv native subtitle text hidden so Sakura Overlay renders cleanly with Furigana & custom styles
    try {
      final native = _player.platform as dynamic;
      await native.setProperty('sub-visibility', 'no');
    } catch (_) {}

    // Auto-discover companion .ja.sakura.srt / .vi.sakura.srt / .srt files next to movie!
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

    _refreshActiveSubtitles(force: true);
    _revealControls();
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
      _refreshActiveSubtitles(force: true);
    }
  }

  Future<void> _pickMovieDialog() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Chọn file phim (.mkv, .mp4, .avi, .mov...)',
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
      dialogTitle: forJp ? 'Chọn file phụ đề Tiếng Nhật (.srt/.ass/.vtt)' : 'Chọn file phụ đề Tiếng Việt (.srt/.ass/.vtt)',
      type: FileType.custom,
      allowedExtensions: ['srt', 'ass', 'ssa', 'vtt'],
    );
    final path = res?.files.single.path;
    if (path != null && path.isNotEmpty) {
      await _loadExternalSrt(path, forceJp: forJp);
    }
  }

  void _refreshActiveSubtitles({bool force = false}) {
    final sec = _position.inMilliseconds / 1000.0;

    // Classify embedded mpv text tracks cleanly into JP vs VI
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
    _currentJpText = jp;
    _currentViText = vi;

    if (jp.isEmpty) {
      _currentJpTokens = [];
      if (_activeSurface != null && !_popupPinned) _closePopup();
      if (mounted) setState(() {});
      return;
    }

    final seq = ++_tokSeq;
    JpTokenizer.tokenize(jp).then((tokens) {
      if (!mounted || seq != _tokSeq) return;
      setState(() => _currentJpTokens = tokens);
    });
    if (mounted) setState(() {});
  }

  void _revealControls() {
    if (!_controlsVisible && mounted) setState(() => _controlsVisible = true);
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted && _playing && !_drawerOpen && _activeSurface == null) {
        setState(() => _controlsVisible = false);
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

  void _onTokenHoverOrTap(JpToken token, Offset globalPos, bool pin) {
    _popupCloseTimer?.cancel();
    if (pin && _popupPinned && _activeSurface == token.surface) {
      _closePopup();
      return;
    }
    if (!pin && _popupPinned) return;

    if (_playing && !_pausedByHover) {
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
    _popupCloseTimer = Timer(const Duration(milliseconds: 360), () {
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
      durationSec: _duration.inMilliseconds / 1000.0,
      focusSec: _position.inMilliseconds / 1000.0,
      onCuesUpdated: (_) => _refreshActiveSubtitles(force: true),
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent evt) {
    if (evt is! KeyDownEvent || _showKotoba || _moviePath == null) return KeyEventResult.ignored;
    final key = evt.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      _player.playOrPause();
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      final target = _position + const Duration(seconds: 5);
      _player.seek(target > _duration ? _duration : target);
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      final target = _position - const Duration(seconds: 5);
      _player.seek(target < Duration.zero ? Duration.zero : target);
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _player.setVolume((_volume + 5).clamp(0, 100));
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _player.setVolume((_volume - 5).clamp(0, 100));
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF) {
      _toggleFullscreen();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_activeSurface != null) {
        _closePopup();
      } else if (_drawerOpen) {
        setState(() => _drawerOpen = false);
      } else if (_isFullscreen) {
        _toggleFullscreen();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _fmtDur(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 86400 * 10);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    _popupCloseTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _aiEngine.dispose();
    _focusNode.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_showKotoba) {
      return Scaffold(
        body: KotobaView(
          store: widget.wordStore,
          onBackToPlayer: () => setState(() => _showKotoba = false),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: DropTarget(
        onDragEntered: (_) => setState(() => _draggingFile = true),
        onDragExited: (_) => setState(() => _draggingFile = false),
        onDragDone: (detail) {
          setState(() => _draggingFile = false);
          if (detail.files.isNotEmpty) {
            _openMovie(detail.files.first.path);
          }
        },
        child: Focus(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: MouseRegion(
            onHover: (_) => _revealControls(),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final vp = Size(constraints.maxWidth, constraints.maxHeight);
                final movieName = _moviePath != null ? p.basenameWithoutExtension(_moviePath!) : 'Chưa mở phim';

                return Stack(
                  children: [
                    // 1. Video Canvas (libmpv GPU Texture) OR Welcome Cinema Lobby
                    if (_moviePath != null)
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: () {
                            if (_activeSurface != null) {
                              _closePopup();
                            } else if (_drawerOpen) {
                              setState(() => _drawerOpen = false);
                            } else {
                              _player.playOrPause();
                              _revealControls();
                            }
                          },
                          onDoubleTap: _toggleFullscreen,
                          child: Video(
                            controller: _videoController,
                            controls: NoVideoControls,
                            fill: Colors.black,
                          ),
                        ),
                      )
                    else
                      _buildWelcomeLobby(),

                    // 2. Freely Draggable Vietnamese Subtitle
                    if (_moviePath != null && _prefs.viEnabled && _currentViText.isNotEmpty)
                      DraggableViSubtitle(
                        text: _currentViText,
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
                      ),

                    // 3. Freely Draggable Interactive Japanese Subtitle + Furigana
                    if (_moviePath != null && _prefs.jpEnabled && _currentJpTokens.isNotEmpty)
                      DraggableJpSubtitle(
                        tokens: _currentJpTokens,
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
                      ),

                    // 4. Dictionary Hover Popup Card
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

                    // 5. Top-Right Auto-Hiding Trigger Pills (`🌸 Từ vựng` + `🌸 Phụ đề`) & Unified Drawer
                    if (_moviePath != null)
                      Positioned(
                        top: 18,
                        right: 18,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            AnimatedOpacity(
                              opacity: (_controlsVisible || _drawerOpen) ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 220),
                              child: IgnorePointer(
                                ignoring: !(_controlsVisible || _drawerOpen),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _topPill(
                                      label: '📚 Từ vựng (${widget.wordStore.words.length})',
                                      active: false,
                                      onTap: () {
                                        if (_playing) _player.pause();
                                        setState(() => _showKotoba = true);
                                      },
                                    ),
                                    const SizedBox(width: 8),
                                    ListenableBuilder(
                                      listenable: _aiEngine,
                                      builder: (context, _) {
                                        final badge = _aiEngine.running ? ' • ${_aiEngine.percent}%' : '';
                                        return _topPill(
                                          label: '🌸 Phụ đề$badge',
                                          active: _drawerOpen,
                                          onTap: () => setState(() => _drawerOpen = !_drawerOpen),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_drawerOpen) ...[
                              const SizedBox(height: 8),
                              StudioDrawer(
                                movieName: movieName,
                                prefs: _prefs,
                                jpSource: _jpSource,
                                viSource: _viSource,
                                jpSrtName: _srtJpName,
                                viSrtName: _srtViName,
                                viOffsetSec: _viOffsetSec,
                                aiEngine: _aiEngine,
                                onClose: () => setState(() => _drawerOpen = false),
                                onPrefsChanged: _savePrefs,
                                onJpSourceChanged: (s) {
                                  setState(() => _jpSource = s);
                                  _refreshActiveSubtitles(force: true);
                                },
                                onViSourceChanged: (s) {
                                  setState(() => _viSource = s);
                                  _refreshActiveSubtitles(force: true);
                                },
                                onPickJpSrt: () => _pickSrtDialog(forJp: true),
                                onPickViSrt: () => _pickSrtDialog(forJp: false),
                                onViOffsetChanged: (v) {
                                  setState(() => _viOffsetSec = v);
                                  _refreshActiveSubtitles(force: true);
                                },
                                onToggleFullMovieAi: _toggleFullMovieAi,
                              ),
                            ],
                          ],
                        ),
                      ),

                    // 6. Auto-Hiding Bottom IINA-Style Liquid Glass OSC
                    if (_moviePath != null)
                      Positioned(
                        left: 24,
                        right: 24,
                        bottom: 16,
                        child: AnimatedOpacity(
                          opacity: _controlsVisible ? 1.0 : 0.0,
                          duration: const Duration(milliseconds: 220),
                          child: IgnorePointer(
                            ignoring: !_controlsVisible,
                            child: _buildCinemaOsc(movieName),
                          ),
                        ),
                      ),

                    // 7. Drag-and-Drop Visual Overlay
                    if (_draggingFile)
                      Positioned.fill(
                        child: Container(
                          color: const Color(0xAA18101C),
                          alignment: Alignment.center,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 24),
                            decoration: BoxDecoration(
                              color: const Color(0xE025172A),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: const Color(0xFFF472B6), width: 2),
                            ),
                            child: const Text(
                              '🌸 Thả file phim (.mkv, .mp4) hoặc phụ đề (.srt) vào đây',
                              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeLobby() {
    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-0.2, -0.3),
          radius: 1.35,
          colors: [Color(0xFF2B1C2D), Color(0xFF17131E), Color(0xFF0C0B10)],
        ),
      ),
      child: Center(
        child: Container(
          width: 560,
          padding: const EdgeInsets.all(32),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0x55F9A8D4)),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 36, offset: const Offset(0, 16)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('🌸', style: TextStyle(fontSize: 44)),
              const SizedBox(height: 8),
              const Text(
                'Sakura Player',
                style: TextStyle(color: Color(0xFFFDF2F8), fontSize: 28, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Trình phát phim đa nền tảng (libmpv) tích hợp Sakura Subtitle Studio & Kho từ vựng tiếng Nhật',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13.5, height: 1.45),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: _pickMovieDialog,
                    icon: const Icon(Icons.folder_open_rounded),
                    label: const Text('Mở phim (.mkv, .mp4…)'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFE45290),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: () => setState(() => _showKotoba = true),
                    icon: const Icon(Icons.auto_stories_rounded, size: 18),
                    label: Text('Kho từ vựng (${widget.wordStore.words.length})'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFBCFE8),
                      side: const BorderSide(color: Color(0x88F9A8D4)),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Hoặc kéo thả trực tiếp file phim từ Finder / Windows Explorer vào cửa sổ này',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
              if (_recentMovies.isNotEmpty) ...[
                const SizedBox(height: 22),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Phim xem gần đây', style: TextStyle(color: Color(0xFFF9A8D4), fontSize: 12, fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 8),
                ..._recentMovies.take(4).map((path) => Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: InkWell(
                        onTap: () => _openMovie(path),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.play_circle_outline_rounded, color: Color(0xFFF472B6), size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  p.basename(path),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 12.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _topPill({required String label, required bool active, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: active
                  ? const LinearGradient(colors: [Color(0xEBF47AB0), Color(0xEBE45290)])
                  : null,
              color: active ? null : const Color(0xC718121A),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active ? const Color(0xCCFFE4F0) : const Color(0x66F9A8D4),
              ),
            ),
            child: Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCinemaOsc(String movieName) {
    final durMs = _duration.inMilliseconds > 0 ? _duration.inMilliseconds.toDouble() : 1.0;
    final posMs = _position.inMilliseconds.toDouble().clamp(0.0, durMs);

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          decoration: BoxDecoration(
            color: const Color(0xCC161119),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Timeline
              Row(
                children: [
                  Text(_fmtDur(_position), style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 11.5, fontFeatures: [FontFeature.tabularFigures()])),
                  Expanded(
                    child: SliderTheme(
                      data: SliderThemeData(
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                        activeTrackColor: const Color(0xFFF472B6),
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.2),
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        value: posMs,
                        min: 0,
                        max: durMs,
                        onChanged: (v) => _player.seek(Duration(milliseconds: v.round())),
                      ),
                    ),
                  ),
                  Text(_fmtDur(_duration), style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5, fontFeatures: [FontFeature.tabularFigures()])),
                ],
              ),
              // Buttons
              Row(
                children: [
                  IconButton(
                    tooltip: 'Mở phim khác',
                    onPressed: _pickMovieDialog,
                    icon: const Icon(Icons.folder_open_rounded, color: Color(0xFFFBCFE8), size: 20),
                  ),
                  IconButton(
                    tooltip: 'Lùi 5 giây (←)',
                    onPressed: () {
                      final t = _position - const Duration(seconds: 5);
                      _player.seek(t < Duration.zero ? Duration.zero : t);
                    },
                    icon: const Icon(Icons.replay_5_rounded, color: Colors.white, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Phát / Tạm dừng (Space)',
                    onPressed: _player.playOrPause,
                    icon: Icon(_playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_filled_rounded, color: const Color(0xFFF47AB0), size: 32),
                  ),
                  IconButton(
                    tooltip: 'Tua 5 giây (→)',
                    onPressed: () {
                      final t = _position + const Duration(seconds: 5);
                      _player.seek(t > _duration ? _duration : t);
                    },
                    icon: const Icon(Icons.forward_5_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Icon(_volume <= 0.5 ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: const Color(0xFFCBD5E1), size: 18),
                  SizedBox(
                    width: 88,
                    child: SliderTheme(
                      data: SliderThemeData(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                        activeTrackColor: const Color(0xFFF9A8D4),
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.2),
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        value: _volume.clamp(0, 100),
                        min: 0,
                        max: 100,
                        onChanged: (v) => _player.setVolume(v),
                      ),
                    ),
                  ),
                  const Spacer(),
                  // Playback speed menu
                  PopupMenuButton<double>(
                    tooltip: 'Tốc độ phát',
                    color: const Color(0xFF1F1824),
                    onSelected: (r) => _player.setRate(r),
                    itemBuilder: (_) => [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
                        .map((r) => PopupMenuItem(value: r, child: Text('${r}x', style: const TextStyle(color: Colors.white))))
                        .toList(),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Text('${_rate}x', style: const TextStyle(color: Color(0xFFFBCFE8), fontSize: 12, fontWeight: FontWeight.w700)),
                    ),
                  ),
                  // Audio tracks selector
                  if (_tracks.audio.length > 2)
                    PopupMenuButton<AudioTrack>(
                      tooltip: 'Chọn âm thanh',
                      color: const Color(0xFF1F1824),
                      onSelected: (t) => _player.setAudioTrack(t),
                      itemBuilder: (_) => _tracks.audio
                          .where((t) => t.id != 'auto' && t.id != 'no')
                          .map((t) => PopupMenuItem(
                                value: t,
                                child: Text(
                                  '${t.id == _activeTrack.audio.id ? "✓ " : ""}${t.title ?? t.language ?? "Track ${t.id}"}',
                                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                                ),
                              ))
                          .toList(),
                      icon: const Icon(Icons.audiotrack_rounded, color: Color(0xFFCBD5E1), size: 19),
                    ),
                  // Embedded subtitle track selector
                  if (_tracks.subtitle.length > 2)
                    PopupMenuButton<SubtitleTrack>(
                      tooltip: 'Track phụ đề nhúng trong phim',
                      color: const Color(0xFF1F1824),
                      onSelected: (t) {
                        _player.setSubtitleTrack(t);
                        setState(() => _jpSource = 'movie');
                      },
                      itemBuilder: (_) => _tracks.subtitle
                          .map((t) => PopupMenuItem(
                                value: t,
                                child: Text(
                                  '${t.id == _activeTrack.subtitle.id ? "✓ " : ""}${t.title ?? t.language ?? t.id}',
                                  style: const TextStyle(color: Colors.white, fontSize: 12.5),
                                ),
                              ))
                          .toList(),
                      icon: const Icon(Icons.subtitles_rounded, color: Color(0xFFCBD5E1), size: 19),
                    ),
                  IconButton(
                    tooltip: 'Toàn màn hình (F)',
                    onPressed: _toggleFullscreen,
                    icon: Icon(_isFullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white, size: 22),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
