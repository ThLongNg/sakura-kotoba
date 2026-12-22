import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../models/subtitle_models.dart';
import '../services/word_store.dart';
import 'cinema_osc.dart';

/// System-adaptive (Light & Dark) macOS/Windows native-feel Vocabulary & Flashcard workspace.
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
  int _mode = 0; // 0 = Từ vựng, 1 = Thẻ ghi nhớ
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFFF27CA4) : const Color(0xFFD94A7A);
    final emailCtrl = TextEditingController(text: widget.store.cloudEmail);
    final passCtrl = TextEditingController();
    var isRegister = false;
    String? errMsg;
    var busy = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: Text(
            isRegister ? 'Đăng ký Sakura Cloud' : 'Đăng nhập Sakura Cloud',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          content: SizedBox(
            width: 330,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(labelText: 'Email', isDense: true),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Mật khẩu (tối thiểu 6 ký tự)', isDense: true),
                ),
                if (errMsg != null) ...[
                  const SizedBox(height: 10),
                  Text(errMsg!, style: const TextStyle(color: Color(0xFFEF4444), fontSize: 12)),
                ],
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => setD(() {
                    isRegister = !isRegister;
                    errMsg = null;
                  }),
                  child: Text(
                    isRegister ? 'Đã có tài khoản? Đăng nhập' : 'Chưa có tài khoản? Đăng ký mới',
                    style: TextStyle(color: accent, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')),
            FilledButton(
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
              style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.white),
              child: Text(busy ? 'Đang xử lý...' : (isRegister ? 'Đăng ký' : 'Đăng nhập')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF141416) : const Color(0xFFF5F5F7);
    final surface = isDark ? const Color(0xFF1D1D21) : Colors.white;
    final border = isDark ? Colors.white.withValues(alpha: 0.08) : Colors.black.withValues(alpha: 0.08);
    final ink = isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1D1D1F);
    final muted = isDark ? const Color(0xFF8E8E93) : const Color(0xFF6E6E73);
    final accent = isDark ? const Color(0xFFF27CA4) : const Color(0xFFD94A7A);

    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final list = _filtered;
        return Container(
          color: bg,
          child: Column(
            children: [
              UnifiedTitleBar(
                title: 'Kho từ vựng · Sakura Kotoba',
                cinemaOverlay: false,
                trailing: [
                  TextButton.icon(
                    onPressed: widget.onBackToPlayer,
                    icon: Icon(CupertinoIcons.film, size: 15, color: ink),
                    label: Text('Trình phát phim', style: TextStyle(color: ink, fontSize: 12.2, fontWeight: FontWeight.w500)),
                  ),
                ],
              ),
              // Clean macOS-style toolbar
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  color: surface,
                  border: Border(
                    top: BorderSide(color: border),
                    bottom: BorderSide(color: border),
                  ),
                ),
                child: Row(
                  children: [
                    SegmentedButton<int>(
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      ),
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
                      Icon(CupertinoIcons.cloud_upload, size: 15, color: muted),
                      const SizedBox(width: 6),
                      Text(widget.store.cloudEmail, style: TextStyle(color: muted, fontSize: 12)),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Đồng bộ ngay',
                        onPressed: widget.store.syncNow,
                        icon: widget.store.syncing
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(CupertinoIcons.refresh, size: 16, color: accent),
                      ),
                      TextButton(
                        onPressed: widget.store.logout,
                        child: Text('Đăng xuất', style: TextStyle(color: muted, fontSize: 12)),
                      ),
                    ] else
                      FilledButton.tonalIcon(
                        onPressed: _showAuthDialog,
                        icon: Icon(CupertinoIcons.cloud, size: 15, color: accent),
                        label: Text('Đồng bộ Cloud', style: TextStyle(color: accent, fontSize: 12.2, fontWeight: FontWeight.w600)),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: _mode == 0
                    ? _buildWordList(list, surface: surface, border: border, ink: ink, muted: muted, accent: accent)
                    : _buildFlashcards(list, surface: surface, border: border, ink: ink, muted: muted, accent: accent),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildWordList(
    List<SavedWord> list, {
    required Color surface,
    required Color border,
    required Color ink,
    required Color muted,
    required Color accent,
  }) {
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
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(color: ink, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Tìm từ tiếng Nhật, cách đọc, nghĩa hoặc phim…',
                      hintStyle: TextStyle(color: muted, fontSize: 12.5),
                      prefixIcon: Icon(CupertinoIcons.search, size: 16, color: muted),
                      filled: true,
                      fillColor: surface,
                      contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 12),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: BorderSide(color: border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: BorderSide(color: accent),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              DropdownButton<String>(
                value: _movieFilter,
                style: TextStyle(color: ink, fontSize: 12.5),
                items: movies.map((m) => DropdownMenuItem(value: m, child: Text(m, overflow: TextOverflow.ellipsis))).toList(),
                onChanged: (v) => setState(() => _movieFilter = v ?? 'Tất cả'),
              ),
              const SizedBox(width: 10),
              DropdownButton<String>(
                value: _topicFilter,
                style: TextStyle(color: ink, fontSize: 12.5),
                items: topics.map((t) => DropdownMenuItem(value: t, child: Text(t, overflow: TextOverflow.ellipsis))).toList(),
                onChanged: (v) => setState(() => _topicFilter = v ?? 'Tất cả'),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('Quan trọng', style: TextStyle(fontSize: 12)),
                selected: _onlyStarred,
                onSelected: (v) => setState(() => _onlyStarred = v),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.book, size: 36, color: muted.withValues(alpha: 0.45)),
                        const SizedBox(height: 10),
                        Text(
                          'Chưa có từ vựng nào.\nKhi xem phim, rê chuột vào từ tiếng Nhật và bấm Lưu.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: muted, fontSize: 13.5, height: 1.5),
                        ),
                      ],
                    ),
                  )
                : GridView.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 370,
                      mainAxisExtent: 138,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    itemCount: list.length,
                    itemBuilder: (ctx, i) {
                      final w = list[i];
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    w.reading.isNotEmpty ? '${w.word}  (${w.reading})' : w.word,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: ink, fontSize: 16, fontWeight: FontWeight.w700),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => widget.store.speakJapanese(w.word),
                                  icon: Icon(CupertinoIcons.volume_up, color: accent, size: 17),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                ),
                                IconButton(
                                  onPressed: () => widget.store.toggleStar(w.word),
                                  icon: Icon(
                                    w.starred ? CupertinoIcons.star_fill : CupertinoIcons.star,
                                    color: w.starred ? const Color(0xFFF59E0B) : muted,
                                    size: 16,
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                ),
                                IconButton(
                                  onPressed: () => widget.store.deleteWord(w.word),
                                  icon: Icon(CupertinoIcons.trash, color: muted, size: 15),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              w.meaning,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: ink.withValues(alpha: 0.78), fontSize: 13, height: 1.35),
                            ),
                            const Spacer(),
                            Row(
                              children: [
                                if (w.sourceTitle.isNotEmpty)
                                  Flexible(
                                    child: Text(
                                      w.sourceTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                const Spacer(),
                                Text(w.topic, style: TextStyle(color: muted, fontSize: 11)),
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

  Widget _buildFlashcards(
    List<SavedWord> list, {
    required Color surface,
    required Color border,
    required Color ink,
    required Color muted,
    required Color accent,
  }) {
    if (list.isEmpty) {
      return Center(child: Text('Chưa có thẻ nào để ôn tập.', style: TextStyle(color: muted, fontSize: 15)));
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
          Text('${safeIdx + 1} / ${list.length}', style: TextStyle(color: muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          Dismissible(
            key: ValueKey('${cur.word}_$safeIdx'),
            onDismissed: (dir) => answer(dir == DismissDirection.startToEnd ? 4 : 1),
            background: Container(
              width: 470,
              height: 280,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.only(left: 28),
              decoration: BoxDecoration(color: const Color(0x2210B981), borderRadius: BorderRadius.circular(18)),
              child: const Text('Đã thuộc', style: TextStyle(color: Color(0xFF10B981), fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            secondaryBackground: Container(
              width: 470,
              height: 280,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 28),
              decoration: BoxDecoration(color: const Color(0x22EF4444), borderRadius: BorderRadius.circular(18)),
              child: const Text('Chưa thuộc', style: TextStyle(color: Color(0xFFEF4444), fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            child: GestureDetector(
              onTap: () => setState(() => _flipped = !_flipped),
              child: Container(
                width: 470,
                height: 280,
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: border),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 24, offset: const Offset(0, 10)),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(cur.word, style: TextStyle(color: ink, fontSize: 38, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    IconButton(
                      onPressed: () => widget.store.speakJapanese(cur.word),
                      icon: Icon(CupertinoIcons.volume_up, color: accent, size: 24),
                    ),
                    if (_flipped) ...[
                      if (cur.reading.isNotEmpty) Text(cur.reading, style: TextStyle(color: accent, fontSize: 16)),
                      const SizedBox(height: 8),
                      Text(cur.meaning, textAlign: TextAlign.center, style: TextStyle(color: ink, fontSize: 16, height: 1.4)),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text('Nhấn vào thẻ để xem nghĩa (hoặc vuốt trái / phải)', style: TextStyle(color: muted, fontSize: 12.5)),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton.icon(
                onPressed: () => answer(1),
                icon: const Icon(CupertinoIcons.xmark, size: 15, color: Color(0xFFEF4444)),
                label: const Text('Chưa thuộc', style: TextStyle(color: Color(0xFFEF4444))),
              ),
              const SizedBox(width: 14),
              FilledButton.icon(
                onPressed: () => answer(4),
                icon: const Icon(CupertinoIcons.checkmark, size: 15),
                label: const Text('Đã thuộc'),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.white),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
