import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'auth_screen.dart';
import 'models.dart';
import 'store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SakuraKotobaApp());
}

class SakuraKotobaApp extends StatelessWidget {
  const SakuraKotobaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sakura Kotoba',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFE65B93),
          surface: const Color(0xFFFFF5F9),
        ),
        scaffoldBackgroundColor: const Color(0xFFFFF4F8),
        fontFamily: 'sans-serif',
      ),
      home: const HomeShell(),
    );
  }
}

class LiquidGlass extends StatelessWidget {
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double opacity;
  final Color? borderColor;

  const LiquidGlass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding,
    this.opacity = 0.62,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white.withValues(alpha: opacity + 0.14),
                const Color(0xFFFFEEF5).withValues(alpha: opacity),
              ],
            ),
            border: Border.all(
              color: borderColor ?? Colors.white.withValues(alpha: 0.85),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFC45E8A).withValues(alpha: 0.14),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final KotobaStore _store = KotobaStore();
  int _tabIndex = 0;
  int _prevTabIndex = 0;
  bool _loading = true;
  bool _syncing = false;

  // Library filters
  String _search = '';
  String _sourceFilter = 'all';
  String _topicFilter = 'all';
  String _movieFilter = 'all';
  bool _starredOnly = false;

  // Flashcards state + swipe gesture state
  String _fcMode = 'due';
  String _fcTopic = 'all';
  String _fcMovie = 'all';
  String _fcDate = 'all';
  bool _fcShowFurigana = true;
  List<KotobaWord> _fcDeck = [];
  int _fcIndex = 0;
  bool _fcFlipped = false;
  Offset _dragOffset = Offset.zero;
  bool _isDragging = false;
  bool _isFlyingOut = false;

  static const _ink = Color(0xFF381E2C);
  static const _inkSoft = Color(0xFF755365);
  static const _pink = Color(0xFFE65B93);
  static const _pinkDeep = Color(0xFFCC3C78);

  @override
  void initState() {
    super.initState();
    _boot();
  }

  Future<void> _boot() async {
    await _store.init();
    if (_store.isLoggedIn) {
      await _store.syncWithCloud();
    }
    _rebuildDeck();
    if (mounted) setState(() => _loading = false);

    final shared = await _store.consumeSharedText();
    if (shared != null && shared.isNotEmpty && mounted) {
      _openAddSheet(prefillWord: shared);
    }
    _store.listenSharedText((text) {
      if (mounted) _openAddSheet(prefillWord: text);
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        backgroundColor: _pinkDeep.withValues(alpha: 0.92),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _enterFlashcards() {
    setState(() {
      if (_tabIndex != 3) _prevTabIndex = _tabIndex;
      _tabIndex = 3;
      _rebuildDeck();
    });
  }

  void _exitFlashcards() {
    setState(() {
      _tabIndex = _prevTabIndex == 3 ? 0 : _prevTabIndex;
      _dragOffset = Offset.zero;
      _isDragging = false;
      _isFlyingOut = false;
    });
  }

  List<String> get _movieList {
    final set = <String>{};
    for (final w in _store.words) {
      if (w.source == 'iina' && w.sourceTitle.isNotEmpty) {
        set.add(w.sourceTitle);
      }
    }
    final list = set.toList()..sort();
    return list;
  }

  List<String> get _dateList {
    final set = <String>{};
    for (final w in _store.words) {
      if (w.createdDate.isNotEmpty) set.add(w.createdDate);
    }
    final list = set.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  List<KotobaWord> get _filteredWords {
    final q = _search.trim().toLowerCase();
    return _store.words.where((w) {
      if (_sourceFilter != 'all' && w.source != _sourceFilter) return false;
      if (_topicFilter != 'all' && w.topic != _topicFilter) return false;
      if (_movieFilter != 'all' && w.sourceTitle != _movieFilter) return false;
      if (_starredOnly && !w.starred) return false;
      if (q.isNotEmpty) {
        final hay = '${w.word} ${w.reading} ${w.meaning} ${w.contextSentence} ${w.topic} ${w.sourceTitle}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  void _rebuildDeck() {
    final today = _store.todayStr();
    _fcDeck = _store.words.where((w) {
      if (_fcTopic != 'all' && w.topic != _fcTopic) return false;
      if (_fcMovie != 'all' && w.sourceTitle != _fcMovie) return false;
      if (_fcDate != 'all' && w.createdDate != _fcDate) return false;
      if (_fcMode == 'due') return w.nextReviewAt.isEmpty || w.nextReviewAt.compareTo(today) <= 0;
      if (_fcMode == 'starred') return w.starred;
      if (_fcMode == 'iina') return w.source == 'iina';
      if (_fcMode == 'web') return w.source == 'web';
      return true;
    }).toList();
    _fcIndex = 0;
    _fcFlipped = false;
    _dragOffset = Offset.zero;
    _isDragging = false;
    _isFlyingOut = false;
  }

  String _formatDate(String iso) {
    if (iso.isEmpty) return '';
    final today = _store.todayStr();
    final yest = DateTime.now().subtract(const Duration(days: 1));
    final yestStr = '${yest.year}-${yest.month.toString().padLeft(2, '0')}-${yest.day.toString().padLeft(2, '0')}';
    if (iso == today) return 'Hôm nay';
    if (iso == yestStr) return 'Hôm qua';
    final parts = iso.split('-');
    if (parts.length == 3) return '${parts[2]}/${parts[1]}/${parts[0]}';
    return iso;
  }

  String _shortDate(String iso) {
    final parts = iso.split('-');
    if (parts.length == 3) return '${parts[2]}/${parts[1]}';
    return iso;
  }

  Future<void> _doSync() async {
    if (!_store.isLoggedIn) {
      _openAccountScreen();
      return;
    }
    setState(() => _syncing = true);
    final ok = await _store.syncWithCloud();
    _rebuildDeck();
    if (mounted) {
      setState(() => _syncing = false);
      _toast(ok ? '☁️ Đã đồng bộ ${_store.words.length} từ với Cloudflare' : 'Lỗi đồng bộ (kiểm tra kết nối mạng)');
    }
  }

  Future<void> _openAccountScreen() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AuthAccountScreen(
          store: _store,
          onChanged: () {
            _rebuildDeck();
            if (mounted) setState(() {});
          },
        ),
      ),
    );
    if (mounted) {
      _rebuildDeck();
      setState(() {});
    }
  }

  void _openAddSheet({String prefillWord = ''}) {
    final wordCtrl = TextEditingController(text: prefillWord);
    final readCtrl = TextEditingController();
    final meanCtrl = TextEditingController();
    final ctxCtrl = TextEditingController();
    String selectedTopic = kAllTopics.first;
    bool lookingUp = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          Future<void> runLookup() async {
            if (wordCtrl.text.trim().isEmpty) return;
            setModalState(() => lookingUp = true);
            final res = await _store.lookupWord(wordCtrl.text.trim());
            setModalState(() {
              lookingUp = false;
              if ((res['word'] ?? '').isNotEmpty) wordCtrl.text = res['word']!;
              readCtrl.text = res['reading'] ?? '';
              meanCtrl.text = res['meaning'] ?? '';
              if (kAllTopics.contains(res['topic'])) {
                selectedTopic = res['topic']!;
              }
            });
          }

          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: LiquidGlass(
              radius: 26,
              padding: const EdgeInsets.all(20),
              opacity: 0.88,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Thêm từ mới', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: wordCtrl,
                            decoration: InputDecoration(
                              hintText: 'Nhập từ tiếng Nhật...',
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.8),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: _pink, shape: const StadiumBorder()),
                          onPressed: lookingUp ? null : runLookup,
                          child: Text(lookingUp ? '...' : 'Tra'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: readCtrl,
                      decoration: InputDecoration(
                        hintText: 'Cách đọc (Furigana)',
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.75),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: meanCtrl,
                      decoration: InputDecoration(
                        hintText: 'Nghĩa tiếng Việt',
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.75),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: selectedTopic,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.75),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                      ),
                      items: kAllTopics.map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
                      onChanged: (v) {
                        if (v != null) setModalState(() => selectedTopic = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: ctxCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'Câu ví dụ (tuỳ chọn)',
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.75),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _pink,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      onPressed: () async {
                        if (wordCtrl.text.trim().isEmpty) return;
                        await _store.addOrUpdateWord(
                          word: wordCtrl.text.trim(),
                          reading: readCtrl.text.trim(),
                          meaning: meanCtrl.text.trim(),
                          topic: selectedTopic,
                          contextSentence: ctxCtrl.text.trim(),
                          source: 'web',
                          sourceTitle: 'Android',
                        );
                        _rebuildDeck();
                        if (ctx.mounted) Navigator.pop(ctx);
                        setState(() {});
                        _toast('🌸 Đã lưu "${wordCtrl.text.trim()}"');
                      },
                      child: const Text('Lưu thẻ', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildWordCard(KotobaWord w) {
    final srcIcon = w.source == 'iina' ? '🎬' : (w.source == 'web' ? '🌐' : '✍️');
    final movieBit = (w.source == 'iina' && w.cleanMovieTitle.isNotEmpty)
        ? '${w.cleanMovieTitle.length > 18 ? '${w.cleanMovieTitle.substring(0, 18)}…' : w.cleanMovieTitle} · '
        : '';

    return LiquidGlass(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (w.reading.isNotEmpty)
                      Text(w.reading, style: const TextStyle(fontSize: 12, color: _pinkDeep, fontWeight: FontWeight.w600)),
                    Text(w.word, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800, color: _ink)),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.volume_up_rounded, size: 19, color: _inkSoft),
                onPressed: () => _store.speak(w.word, reading: w.reading),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  w.starred ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 20,
                  color: w.starred ? const Color(0xFFE69D00) : _inkSoft,
                ),
                onPressed: () async {
                  await _store.toggleStar(w);
                  setState(() {});
                },
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 18, color: _inkSoft),
                onPressed: () async {
                  await _store.deleteWord(w);
                  _rebuildDeck();
                  setState(() {});
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(w.cleanMeaning, style: const TextStyle(fontSize: 14.5, color: _ink, height: 1.4)),
          if (w.contextSentence.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '“${w.contextSentence}”',
              style: const TextStyle(fontSize: 12.5, color: _inkSoft, fontStyle: FontStyle.italic),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: _pink.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(w.topic, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _pinkDeep)),
              ),
              Text(
                '$srcIcon $movieBit${_shortDate(w.createdDate)}',
                style: const TextStyle(fontSize: 11.5, color: _inkSoft),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLibraryTab() {
    final list = _filteredWords;
    final movies = _movieList;
    if (_movieFilter != 'all' && !movies.contains(_movieFilter)) {
      _movieFilter = 'all';
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: LiquidGlass(
            radius: 24,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(
              children: [
                const Icon(Icons.search_rounded, color: _inkSoft, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => _search = v),
                    decoration: const InputDecoration(
                      hintText: 'Tìm từ, cách đọc, nghĩa...',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    _starredOnly ? Icons.star_rounded : Icons.star_border_rounded,
                    color: _starredOnly ? _pinkDeep : _inkSoft,
                  ),
                  onPressed: () => setState(() => _starredOnly = !_starredOnly),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _chip('Tất cả', _sourceFilter == 'all', () => setState(() => _sourceFilter = 'all')),
              _chip('Phim', _sourceFilter == 'iina', () => setState(() => _sourceFilter = 'iina')),
              _chip('Web', _sourceFilter == 'web', () => setState(() => _sourceFilter = 'web')),
              const SizedBox(width: 6),
              _dropdownPill(
                value: _topicFilter,
                items: {'all': 'Mọi chủ đề', for (final t in kAllTopics) t: t},
                onChanged: (v) => setState(() => _topicFilter = v),
              ),
              if (movies.isNotEmpty) ...[
                const SizedBox(width: 6),
                _dropdownPill(
                  value: _movieFilter,
                  items: {
                    'all': 'Mọi phim',
                    for (final m in movies)
                      m: m.replaceAll(RegExp(r'\.(mkv|mp4|avi|mov|webm|m4v)$', caseSensitive: false), ''),
                  },
                  onChanged: (v) => setState(() => _movieFilter = v),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: LiquidGlass(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('🌸', style: TextStyle(fontSize: 36)),
                          const SizedBox(height: 8),
                          const Text('Chưa có từ vựng nào', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _ink)),
                          const SizedBox(height: 6),
                          const Text(
                            'Đăng nhập tài khoản Cloud để tự đồng bộ từ vựng từ Mac/IINA qua 4G/Wi-Fi, hoặc nhấn ＋ để thêm từ mới.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, color: _inkSoft),
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: _pink, shape: const StadiumBorder()),
                            onPressed: _openAccountScreen,
                            child: const Text('☁️ Đăng nhập đồng bộ Cloud'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : RefreshIndicator(
                  color: _pink,
                  onRefresh: _doSync,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, i) => _buildWordCard(list[i]),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildDatesTab() {
    final grouped = <String, List<KotobaWord>>{};
    for (final w in _store.words) {
      grouped.putIfAbsent(w.createdDate, () => []).add(w);
    }
    final keys = grouped.keys.toList()..sort((a, b) => b.compareTo(a));
    if (keys.isEmpty) {
      return const Center(child: Text('Chưa có nhật ký theo ngày', style: TextStyle(color: _inkSoft)));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 108),
      itemCount: keys.length,
      itemBuilder: (_, idx) {
        final d = keys[idx];
        final items = grouped[d]!;
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${_formatDate(d)} (${items.length})',
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _ink),
                  ),
                  TextButton(
                    onPressed: () {
                      _fcMode = 'all';
                      _fcTopic = 'all';
                      _fcMovie = 'all';
                      _fcDate = d;
                      _enterFlashcards();
                    },
                    child: const Text('Ôn ngày này', style: TextStyle(color: _pinkDeep, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              ...items.map((w) => Padding(padding: const EdgeInsets.only(bottom: 10), child: _buildWordCard(w))),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopicsTab() {
    final byTopic = <String, List<KotobaWord>>{};
    for (final w in _store.words) {
      byTopic.putIfAbsent(w.topic, () => []).add(w);
    }
    final topics = kAllTopics.where((t) => (byTopic[t] ?? []).isNotEmpty).toList();
    final renderList = topics.isEmpty ? kAllTopics : topics;

    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 108),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 1.08,
      ),
      itemCount: renderList.length,
      itemBuilder: (_, i) {
        final t = renderList[i];
        final items = byTopic[t] ?? [];
        return LiquidGlass(
          radius: 20,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(kTopicIcons[t] ?? '🎀', style: const TextStyle(fontSize: 22)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: _pink.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(999)),
                    child: Text('${items.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _pinkDeep)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(t, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _ink)),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        side: BorderSide(color: _pink.withValues(alpha: 0.35)),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: () {
                        setState(() {
                          _topicFilter = t;
                          _tabIndex = 0;
                        });
                      },
                      child: const Text('Xem', style: TextStyle(fontSize: 12, color: _pinkDeep)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        backgroundColor: _pink,
                        shape: const StadiumBorder(),
                      ),
                      onPressed: items.isEmpty
                          ? null
                          : () {
                              _fcMode = 'all';
                              _fcTopic = t;
                              _fcMovie = 'all';
                              _fcDate = 'all';
                              _enterFlashcards();
                            },
                      child: const Text('Học', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  // MARK: - Full-Screen Swipeable Flashcard Studio (Taskbar hidden!)
  Future<void> _triggerSwipeOut({required bool remembered}) async {
    if (_isFlyingOut || _fcDeck.isEmpty) return;
    setState(() {
      _isFlyingOut = true;
      _isDragging = false;
      _dragOffset = Offset(remembered ? 460 : -460, 24);
    });

    await Future.delayed(const Duration(milliseconds: 210));
    if (!mounted || _fcDeck.isEmpty) return;

    final current = _fcDeck[_fcIndex];
    final quality = remembered ? 4 : 1;
    await _store.reviewCard(current, quality);

    setState(() {
      if (!remembered) {
        _fcDeck.add(current);
      }
      _fcDeck.removeAt(_fcIndex);
      if (_fcIndex >= _fcDeck.length) _fcIndex = 0;
      _fcFlipped = false;
      _dragOffset = Offset.zero;
      _isFlyingOut = false;
    });
  }

  void _openFlashcardFilterSheet() {
    final movies = _movieList;
    if (_fcMovie != 'all' && !movies.contains(_fcMovie)) _fcMovie = 'all';

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: LiquidGlass(
            radius: 26,
            padding: const EdgeInsets.all(20),
            opacity: 0.9,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Lọc bộ thẻ ghi nhớ', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _ink)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _dropdownPill(
                      value: _fcMode,
                      items: const {
                        'due': 'Cần ôn',
                        'all': 'Tất cả từ',
                        'starred': 'Yêu thích',
                        'iina': 'Từ phim',
                        'web': 'Từ web',
                      },
                      onChanged: (v) {
                        setModalState(() => _fcMode = v);
                        setState(() => _rebuildDeck());
                      },
                    ),
                    _dropdownPill(
                      value: _fcTopic,
                      items: {'all': 'Mọi chủ đề', for (final t in kAllTopics) t: t},
                      onChanged: (v) {
                        setModalState(() => _fcTopic = v);
                        setState(() => _rebuildDeck());
                      },
                    ),
                    if (movies.isNotEmpty)
                      _dropdownPill(
                        value: _fcMovie,
                        items: {
                          'all': 'Mọi phim',
                          for (final m in movies)
                            m: m.replaceAll(RegExp(r'\.(mkv|mp4|avi|mov|webm|m4v)$', caseSensitive: false), ''),
                        },
                        onChanged: (v) {
                          setModalState(() => _fcMovie = v);
                          setState(() => _rebuildDeck());
                        },
                      ),
                    if (_dateList.isNotEmpty)
                      _dropdownPill(
                        value: _fcDate,
                        items: {'all': 'Mọi ngày', for (final d in _dateList) d: _formatDate(d)},
                        onChanged: (v) {
                          setModalState(() => _fcDate = v);
                          setState(() => _rebuildDeck());
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: _pink,
                  title: const Text('Hiện Furigana ở mặt trước', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _ink)),
                  value: _fcShowFurigana,
                  onChanged: (v) {
                    setModalState(() => _fcShowFurigana = v);
                    setState(() {});
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFlashcardsTab() {
    final dx = _dragOffset.dx;
    final swipeProgress = (dx.abs() / 130).clamp(0.0, 1.0);
    final rightAlpha = dx > 16 ? ((dx - 16) / 95).clamp(0.0, 1.0) : 0.0;
    final leftAlpha = dx < -16 ? ((-dx - 16) / 95).clamp(0.0, 1.0) : 0.0;

    return Column(
      children: [
        // Dedicated minimal full-screen Flashcard Top Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
          child: Row(
            children: [
              LiquidGlass(
                radius: 999,
                padding: const EdgeInsets.all(2),
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Quay lại',
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: _ink),
                  onPressed: _exitFlashcards,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _fcDeck.isEmpty ? 'Hoàn thành 🌸' : 'Thẻ ${_fcIndex + 1} / ${_fcDeck.length}',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _ink),
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _fcDeck.isEmpty ? 1.0 : ((_fcIndex + 1) / _fcDeck.length),
                        minHeight: 5,
                        backgroundColor: Colors.white.withValues(alpha: 0.6),
                        valueColor: const AlwaysStoppedAnimation<Color>(_pink),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              LiquidGlass(
                radius: 999,
                padding: const EdgeInsets.all(2),
                child: IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Lọc bộ thẻ',
                  icon: const Icon(Icons.tune_rounded, size: 19, color: _pinkDeep),
                  onPressed: _openFlashcardFilterSheet,
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: _fcDeck.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: LiquidGlass(
                      radius: 28,
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('🌸', style: TextStyle(fontSize: 42)),
                          const SizedBox(height: 10),
                          const Text('Đã ôn hết bộ thẻ này!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _ink)),
                          const SizedBox(height: 16),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: _pink,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                            ),
                            onPressed: () => setState(() {
                              _fcMode = 'all';
                              _rebuildDeck();
                            }),
                            child: const Text('Ôn lại tất cả từ', style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                  child: Column(
                    children: [
                      // Swipe Direction Legend
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '← Vuốt trái: Chưa thuộc',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color.lerp(_inkSoft.withValues(alpha: 0.75), const Color(0xFFC02658), leftAlpha),
                            ),
                          ),
                          Text(
                            'Đã thuộc: Vuốt phải →',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color.lerp(_inkSoft.withValues(alpha: 0.75), const Color(0xFF167A52), rightAlpha),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // Card Stack with Swipe + 3D Flip
                      Expanded(
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // Peeking next card behind
                            if (_fcDeck.length > 1)
                              Transform.scale(
                                scale: 0.93 + 0.07 * swipeProgress,
                                child: Opacity(
                                  opacity: 0.55 + 0.45 * swipeProgress,
                                  child: IgnorePointer(
                                    child: _flashcardFront(_fcDeck[(_fcIndex + 1) % _fcDeck.length]),
                                  ),
                                ),
                              ),

                            // Active Top Swipeable & Flippable Card
                            GestureDetector(
                              onTap: () {
                                if (_isFlyingOut) return;
                                setState(() => _fcFlipped = !_fcFlipped);
                              },
                              onPanStart: (_) {
                                if (_isFlyingOut) return;
                                setState(() => _isDragging = true);
                              },
                              onPanUpdate: (details) {
                                if (_isFlyingOut) return;
                                setState(() {
                                  _dragOffset += details.delta;
                                });
                              },
                              onPanEnd: (details) {
                                if (_isFlyingOut) return;
                                final vx = details.velocity.pixelsPerSecond.dx;
                                if (_dragOffset.dx < -95 || vx < -650) {
                                  _triggerSwipeOut(remembered: false);
                                } else if (_dragOffset.dx > 95 || vx > 650) {
                                  _triggerSwipeOut(remembered: true);
                                } else {
                                  setState(() {
                                    _isDragging = false;
                                    _dragOffset = Offset.zero;
                                  });
                                }
                              },
                              child: AnimatedContainer(
                                duration: _isDragging ? Duration.zero : const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                transform: Matrix4.identity()
                                  ..translateByDouble(_dragOffset.dx, _dragOffset.dy * 0.25, 0.0, 1.0)
                                  ..rotateZ(_dragOffset.dx / 1500),
                                transformAlignment: Alignment.center,
                                child: Stack(
                                  children: [
                                    TweenAnimationBuilder<double>(
                                      tween: Tween(begin: 0, end: _fcFlipped ? math.pi : 0),
                                      duration: const Duration(milliseconds: 420),
                                      curve: Curves.easeOutCubic,
                                      builder: (context, angle, _) {
                                        final isBack = angle > math.pi / 2;
                                        final card = _fcDeck[_fcIndex];
                                        final dynamicBorder = rightAlpha > 0.1
                                            ? Color.lerp(Colors.white, const Color(0xFF1E9B68), rightAlpha)
                                            : (leftAlpha > 0.1
                                                ? Color.lerp(Colors.white, const Color(0xFFD6336C), leftAlpha)
                                                : null);
                                        return Transform(
                                          alignment: Alignment.center,
                                          transform: Matrix4.identity()
                                            ..setEntry(3, 2, 0.001)
                                            ..rotateY(angle),
                                          child: isBack
                                              ? Transform(
                                                  alignment: Alignment.center,
                                                  transform: Matrix4.identity()..rotateY(math.pi),
                                                  child: _flashcardBack(card, borderColor: dynamicBorder),
                                                )
                                              : _flashcardFront(card, borderColor: dynamicBorder),
                                        );
                                      },
                                    ),
                                    // Swipe Left Stamp (CHƯA THUỘC)
                                    if (leftAlpha > 0.05)
                                      Positioned(
                                        top: 26,
                                        right: 22,
                                        child: Opacity(
                                          opacity: leftAlpha,
                                          child: Transform.rotate(
                                            angle: 0.14,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFFFD6E2).withValues(alpha: 0.94),
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(color: const Color(0xFFD6336C), width: 2),
                                              ),
                                              child: const Text(
                                                'CHƯA THUỘC',
                                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFFC02658)),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    // Swipe Right Stamp (ĐÃ THUỘC)
                                    if (rightAlpha > 0.05)
                                      Positioned(
                                        top: 26,
                                        left: 22,
                                        child: Opacity(
                                          opacity: rightAlpha,
                                          child: Transform.rotate(
                                            angle: -0.14,
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFD3F9E8).withValues(alpha: 0.94),
                                                borderRadius: BorderRadius.circular(12),
                                                border: Border.all(color: const Color(0xFF167A52), width: 2),
                                              ),
                                              child: const Text(
                                                'ĐÃ THUỘC',
                                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFF167A52)),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      // Clean 2-button Swipe Action Bar (no bottom taskbar!)
                      Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () => _triggerSwipeOut(remembered: false),
                              child: LiquidGlass(
                                radius: 999,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.close_rounded, color: Color(0xFFC02658), size: 20),
                                    SizedBox(width: 6),
                                    Text('Chưa thuộc', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Color(0xFFC02658))),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: GestureDetector(
                              onTap: () => _triggerSwipeOut(remembered: true),
                              child: LiquidGlass(
                                radius: 999,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.check_rounded, color: Color(0xFF167A52), size: 20),
                                    SizedBox(width: 6),
                                    Text('Đã thuộc', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Color(0xFF167A52))),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _flashcardFront(KotobaWord w, {Color? borderColor}) {
    return LiquidGlass(
      radius: 30,
      padding: const EdgeInsets.all(24),
      borderColor: borderColor,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(w.topic, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _pinkDeep)),
              IconButton(
                icon: const Icon(Icons.volume_up_rounded, color: _inkSoft),
                onPressed: () => _store.speak(w.word, reading: w.reading),
              ),
            ],
          ),
          Column(
            children: [
              if (_fcShowFurigana && w.reading.isNotEmpty)
                Text(w.reading, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: _pinkDeep)),
              const SizedBox(height: 8),
              Text(w.word, textAlign: TextAlign.center, style: const TextStyle(fontSize: 48, fontWeight: FontWeight.w800, color: _ink)),
            ],
          ),
          const Text('Chạm để lật xem nghĩa', style: TextStyle(fontSize: 12, color: _inkSoft)),
        ],
      ),
    );
  }

  Widget _flashcardBack(KotobaWord w, {Color? borderColor}) {
    return LiquidGlass(
      radius: 30,
      padding: const EdgeInsets.all(24),
      borderColor: borderColor,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(w.topic, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _pinkDeep)),
              IconButton(
                icon: const Icon(Icons.volume_up_rounded, color: _inkSoft),
                onPressed: () => _store.speak(w.word, reading: w.reading),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(w.word, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: _ink)),
              if (w.reading.isNotEmpty)
                Text(w.reading, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _pinkDeep)),
              const SizedBox(height: 14),
              Text(w.cleanMeaning, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: _ink, height: 1.45)),
              if (w.contextSentence.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('“${w.contextSentence}”', style: const TextStyle(fontSize: 14.5, color: _inkSoft, fontStyle: FontStyle.italic)),
              ],
            ],
          ),
          const Center(child: Text('Vuốt trái (Chưa thuộc) · Vuốt phải (Đã thuộc)', style: TextStyle(fontSize: 12, color: _inkSoft))),
        ],
      ),
    );
  }

  Widget _chip(String label, bool active, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: active ? const LinearGradient(colors: [Color(0xFFF47AB0), Color(0xFFE45290)]) : null,
            color: active ? null : Colors.white.withValues(alpha: 0.58),
            border: Border.all(color: Colors.white.withValues(alpha: 0.85)),
          ),
          child: Text(
            label,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: active ? Colors.white : _inkSoft),
          ),
        ),
      ),
    );
  }

  Widget _dropdownPill({
    required String value,
    required Map<String, String> items,
    required ValueChanged<String> onChanged,
  }) {
    final safeVal = items.containsKey(value) ? value : items.keys.first;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.85)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: safeVal,
          isDense: true,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _ink),
          items: items.entries
              .map((e) => DropdownMenuItem(
                    value: e.key,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: Text(e.value, overflow: TextOverflow.ellipsis),
                    ),
                  ))
              .toList(),
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isFlashcardMode = _tabIndex == 3;

    return PopScope(
      canPop: !isFlashcardMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isFlashcardMode) {
          _exitFlashcards();
        }
      },
      child: Scaffold(
        extendBody: true,
        body: Stack(
          children: [
            // Soft pastel sakura liquid backdrop
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFFFF6FA), Color(0xFFFCE2ED), Color(0xFFF9D9E8)],
                ),
              ),
            ),
            Positioned(
              top: -80,
              left: -60,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFFFA8CD).withValues(alpha: 0.35),
                ),
              ),
            ),
            Positioned(
              bottom: -70,
              right: -50,
              child: Container(
                width: 280,
                height: 280,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFF8BCE4).withValues(alpha: 0.35),
                ),
              ),
            ),
            SafeArea(
              bottom: isFlashcardMode,
              child: Column(
                children: [
                  // Main App Header (hidden in full-screen Flashcard mode!)
                  if (!isFlashcardMode)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 8, 12, 8),
                      child: Row(
                        children: [
                          const Text('🌸', style: TextStyle(fontSize: 20)),
                          const SizedBox(width: 8),
                          const Text('Sakura Kotoba', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _ink)),
                          const Spacer(),
                          IconButton(
                            tooltip: 'Đồng bộ Cloudflare',
                            icon: _syncing
                                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _pink))
                                : const Icon(Icons.cloud_sync_rounded, color: _pinkDeep),
                            onPressed: _syncing ? null : _doSync,
                          ),
                          IconButton(
                            tooltip: 'Tài khoản Cloud',
                            icon: Icon(
                              _store.isLoggedIn ? Icons.account_circle_rounded : Icons.account_circle_outlined,
                              color: _store.isLoggedIn ? _pinkDeep : _inkSoft,
                            ),
                            onPressed: _openAccountScreen,
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: _loading
                        ? const Center(child: CircularProgressIndicator(color: _pink))
                        : IndexedStack(
                            index: _tabIndex,
                            children: [
                              _buildLibraryTab(),
                              _buildDatesTab(),
                              _buildTopicsTab(),
                              _buildFlashcardsTab(),
                            ],
                          ),
                  ),
                ],
              ),
            ),

            // Floating Liquid Glass Bottom Taskbar + Add FAB (HIDDEN in Flashcard mode!)
            if (!isFlashcardMode)
              Positioned(
                left: 16,
                right: 16,
                bottom: 18,
                child: SafeArea(
                  top: false,
                  child: Row(
                    children: [
                      Expanded(
                        child: LiquidGlass(
                          radius: 999,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                          opacity: 0.72,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _navItem(0, Icons.menu_book_rounded, 'Từ'),
                              _navItem(1, Icons.calendar_today_rounded, 'Ngày'),
                              _navItem(2, Icons.category_rounded, 'Chủ đề'),
                              _navItem(3, Icons.style_rounded, 'Thẻ'),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: () => _openAddSheet(),
                        child: Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(colors: [Color(0xFFF47AB0), Color(0xFFE45290)]),
                            boxShadow: [
                              BoxShadow(
                                color: _pink.withValues(alpha: 0.45),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _navItem(int idx, IconData icon, String label) {
    final active = _tabIndex == idx;
    return GestureDetector(
      onTap: () {
        if (idx == 3) {
          _enterFlashcards();
        } else {
          setState(() => _tabIndex = idx);
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: active ? Colors.white.withValues(alpha: 0.9) : Colors.transparent,
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: active ? _pinkDeep : _inkSoft),
            if (active) ...[
              const SizedBox(width: 5),
              Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _pinkDeep)),
            ],
          ],
        ),
      ),
    );
  }
}
