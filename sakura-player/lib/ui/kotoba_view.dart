import 'package:flutter/material.dart';
import '../models/subtitle_models.dart';
import '../services/word_store.dart';

class KotobaView extends StatefulWidget {
  final WordStore store;
  final VoidCallback onBackToPlayer;

  const KotobaView({
    super.key,
    required this.store,
    required this.onBackToPlayer,
  });

  @override
  State<KotobaView> createState() => _KotobaViewState();
}

class _KotobaViewState extends State<KotobaView> {
  int _mode = 0; // 0 = Kho từ vựng, 1 = Thẻ ghi nhớ
  String _query = '';
  String _movieFilter = 'Tất cả';
  String _topicFilter = 'Tất cả';
  bool _onlyStarred = false;

  int _cardIdx = 0;
  bool _flipped = false;

  List<SavedWord> get _filtered {
    return widget.store.words.where((w) {
      if (_onlyStarred && !w.starred) return false;
      if (_movieFilter != 'Tất cả' && w.sourceTitle != _movieFilter) return false;
      if (_topicFilter != 'Tất cả' && w.topic != _topicFilter) return false;
      if (_query.isNotEmpty) {
        final q = _query.toLowerCase();
        return w.word.toLowerCase().contains(q) ||
            w.reading.toLowerCase().contains(q) ||
            w.meaning.toLowerCase().contains(q) ||
            w.sourceTitle.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  Future<void> _showAuthDialog() async {
    final emailCtrl = TextEditingController(text: widget.store.cloudEmail);
    final passCtrl = TextEditingController();
    var isRegister = false;
    String? errMsg;
    var busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: const Color(0xFF221A26),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0x66F9A8D4)),
          ),
          title: Text(
            isRegister ? '🌸 Đăng ký Sakura Cloud' : '🌸 Đăng nhập Sakura Cloud',
            style: const TextStyle(color: Color(0xFFFBCFE8), fontSize: 16, fontWeight: FontWeight.w700),
          ),
          content: SizedBox(
            width: 340,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: emailCtrl,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    labelStyle: TextStyle(color: Color(0xFFCBD5E1)),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Mật khẩu (tối thiểu 6 ký tự)',
                    labelStyle: TextStyle(color: Color(0xFFCBD5E1)),
                  ),
                ),
                if (errMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(errMsg!, style: const TextStyle(color: Color(0xFFFDA4AF), fontSize: 12)),
                ],
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => setD(() {
                    isRegister = !isRegister;
                    errMsg = null;
                  }),
                  child: Text(
                    isRegister ? 'Đã có tài khoản? Đăng nhập' : 'Chưa có tài khoản? Đăng ký mới',
                    style: const TextStyle(color: Color(0xFFF9A8D4), fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
            ElevatedButton(
              onPressed: busy
                  ? null
                  : () async {
                      setD(() {
                        busy = true;
                        errMsg = null;
                      });
                      final err = await widget.store.loginOrRegister(
                        isRegister: isRegister,
                        email: emailCtrl.text,
                        password: passCtrl.text,
                      );
                      if (!ctx.mounted) return;
                      if (err == null) {
                        Navigator.pop(ctx);
                      } else {
                        setD(() {
                          busy = false;
                          errMsg = err;
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFE45290), foregroundColor: Colors.white),
              child: Text(busy ? 'Đang xử lý...' : (isRegister ? 'Đăng ký' : 'Đăng nhập')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final list = _filtered;
        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFF5F9), Color(0xFFFCE7F3), Color(0xFFFDF2F8)],
            ),
          ),
          child: Column(
            children: [
              // Top bar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.72),
                  border: const Border(bottom: BorderSide(color: Color(0x33E45290))),
                ),
                child: Row(
                  children: [
                    ElevatedButton.icon(
                      onPressed: widget.onBackToPlayer,
                      icon: const Icon(Icons.movie_rounded, size: 17),
                      label: const Text('Quay lại xem phim'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E1622),
                        foregroundColor: const Color(0xFFFBCFE8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Text(
                      '🌸 Sakura Kotoba',
                      style: TextStyle(color: Color(0xFF831843), fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(width: 16),
                    SegmentedButton<int>(
                      segments: [
                        ButtonSegment(value: 0, label: Text('Từ vựng (${widget.store.words.length})')),
                        const ButtonSegment(value: 1, label: Text('Thẻ ghi nhớ')),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (s) => setState(() {
                        _mode = s.first;
                        _flipped = false;
                      }),
                    ),
                    const Spacer(),
                    if (widget.store.isLoggedIn) ...[
                      Text(widget.store.cloudEmail, style: const TextStyle(color: Color(0xFF9D174D), fontSize: 12.5)),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Đồng bộ Cloud',
                        onPressed: widget.store.syncNow,
                        icon: widget.store.syncing
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.sync_rounded, color: Color(0xFFBE185D)),
                      ),
                      TextButton(
                        onPressed: widget.store.logout,
                        child: const Text('Đăng xuất', style: TextStyle(color: Color(0xFF9D174D), fontSize: 12)),
                      ),
                    ] else
                      ElevatedButton.icon(
                        onPressed: _showAuthDialog,
                        icon: const Icon(Icons.cloud_done_rounded, size: 16),
                        label: const Text('Đăng nhập đồng bộ Cloud'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE45290),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: _mode == 0 ? _buildWordList(list) : _buildFlashcards(list),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWordList(List<SavedWord> list) {
    final movies = ['Tất cả', ...widget.store.uniqueMovies];
    final topics = ['Tất cả', ...widget.store.uniqueTopics];
    if (!movies.contains(_movieFilter)) _movieFilter = 'Tất cả';
    if (!topics.contains(_topicFilter)) _topicFilter = 'Tất cả';

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: 'Tìm từ tiếng Nhật, cách đọc, nghĩa hoặc tên phim...',
                    prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFFBE185D)),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.85),
                    contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0x44E45290)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              DropdownButton<String>(
                value: _movieFilter,
                items: movies.map((m) => DropdownMenuItem(value: m, child: Text('🎬 $m', overflow: TextOverflow.ellipsis))).toList(),
                onChanged: (v) => setState(() => _movieFilter = v ?? 'Tất cả'),
              ),
              const SizedBox(width: 10),
              DropdownButton<String>(
                value: _topicFilter,
                items: topics.map((t) => DropdownMenuItem(value: t, child: Text('🏷 $t', overflow: TextOverflow.ellipsis))).toList(),
                onChanged: (v) => setState(() => _topicFilter = v ?? 'Tất cả'),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('⭐ Quan trọng'),
                selected: _onlyStarred,
                onSelected: (v) => setState(() => _onlyStarred = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text(
                      'Chưa có từ vựng nào.\nKhi xem phim, rê chuột vào từ tiếng Nhật rồi bấm ＋ để lưu nhé!',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF9D174D), fontSize: 15, height: 1.6),
                    ),
                  )
                : GridView.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 380,
                      mainAxisExtent: 146,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    itemCount: list.length,
                    itemBuilder: (ctx, i) {
                      final w = list[i];
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.82),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0x40F472B6)),
                          boxShadow: [
                            BoxShadow(color: const Color(0x14E45290), blurRadius: 14, offset: const Offset(0, 6)),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${w.word}  ${w.reading.isNotEmpty ? "(${w.reading})" : ""}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Color(0xFF831843), fontSize: 17, fontWeight: FontWeight.w800),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => widget.store.speakJapanese(w.word),
                                  icon: const Icon(Icons.volume_up_rounded, color: Color(0xFFE45290), size: 19),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                ),
                                IconButton(
                                  onPressed: () => widget.store.toggleStar(w.word),
                                  icon: Icon(
                                    w.starred ? Icons.star_rounded : Icons.star_border_rounded,
                                    color: w.starred ? const Color(0xFFF59E0B) : const Color(0xFF94A3B8),
                                    size: 19,
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                ),
                                IconButton(
                                  onPressed: () => widget.store.deleteWord(w.word),
                                  icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFF94A3B8), size: 18),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                ),
                              ],
                            ),
                            Text(
                              w.meaning,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xFF334155), fontSize: 13.5, height: 1.35),
                            ),
                            const Spacer(),
                            Row(
                              children: [
                                if (w.sourceTitle.isNotEmpty)
                                  Flexible(
                                    child: Text(
                                      '🎬 ${w.sourceTitle}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Color(0xFF9D174D), fontSize: 11),
                                    ),
                                  ),
                                const Spacer(),
                                Text(w.topic, style: const TextStyle(color: Color(0xFF64748B), fontSize: 11)),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFlashcards(List<SavedWord> list) {
    if (list.isEmpty) {
      return const Center(
        child: Text('Chưa có thẻ nào để ôn tập.', style: TextStyle(color: Color(0xFF9D174D), fontSize: 16)),
      );
    }
    final safeIdx = _cardIdx % list.length;
    final cur = list[safeIdx];

    void answer(int quality) {
      widget.store.reviewWord(cur.word, quality);
      setState(() {
        _cardIdx = (safeIdx + 1) % list.length;
        _flipped = false;
      });
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Thẻ ${safeIdx + 1} / ${list.length}',
            style: const TextStyle(color: Color(0xFF9D174D), fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 14),
          Dismissible(
            key: ValueKey('${cur.word}_$safeIdx'),
            onDismissed: (dir) => answer(dir == DismissDirection.startToEnd ? 4 : 1),
            background: Container(
              width: 480,
              height: 290,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 28),
              decoration: BoxDecoration(color: const Color(0x3310B981), borderRadius: BorderRadius.circular(24)),
              child: const Text('✓ Đã thuộc', style: TextStyle(color: Color(0xFF047857), fontSize: 20, fontWeight: FontWeight.w800)),
            ),
            secondaryBackground: Container(
              width: 480,
              height: 290,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 28),
              decoration: BoxDecoration(color: const Color(0x33EF4444), borderRadius: BorderRadius.circular(24)),
              child: const Text('✗ Chưa thuộc', style: TextStyle(color: Color(0xFFB91C1C), fontSize: 20, fontWeight: FontWeight.w800)),
            ),
            child: GestureDetector(
              onTap: () => setState(() => _flipped = !_flipped),
              child: Container(
                width: 480,
                height: 290,
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.90),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0x66F472B6), width: 1.5),
                  boxShadow: [
                    BoxShadow(color: const Color(0x24E45290), blurRadius: 28, offset: const Offset(0, 12)),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      cur.word,
                      style: const TextStyle(color: Color(0xFF831843), fontSize: 40, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    IconButton(
                      onPressed: () => widget.store.speakJapanese(cur.word),
                      icon: const Icon(Icons.volume_up_rounded, color: Color(0xFFE45290), size: 28),
                    ),
                    if (_flipped) ...[
                      if (cur.reading.isNotEmpty)
                        Text(cur.reading, style: const TextStyle(color: Color(0xFFBE185D), fontSize: 18)),
                      const SizedBox(height: 10),
                      Text(
                        cur.meaning,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF1E293B), fontSize: 17, height: 1.4),
                      ),
                      if (cur.contextSentence.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          cur.contextSentence,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFF64748B), fontSize: 12.5),
                        ),
                      ],
                    ] else
                      const Padding(
                        padding: EdgeInsets.only(top: 14),
                        child: Text('Nhấn vào thẻ để xem nghĩa (hoặc vuốt trái/phải)', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13)),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton.icon(
                onPressed: () => answer(1),
                icon: const Icon(Icons.close_rounded),
                label: const Text('Chưa thuộc'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFEE2E2),
                  foregroundColor: const Color(0xFFB91C1C),
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
                ),
              ),
              const SizedBox(width: 16),
              ElevatedButton.icon(
                onPressed: () => answer(4),
                icon: const Icon(Icons.check_rounded),
                label: const Text('Đã thuộc'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD1FAE5),
                  foregroundColor: const Color(0xFF047857),
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
