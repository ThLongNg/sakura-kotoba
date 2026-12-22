import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/subtitle_models.dart';
import 'sakura_api.dart';

class WordStore extends ChangeNotifier {
  static const _kWordsKey = 'sakura_player_words_v1';
  static const _kTokenKey = 'sakura_player_cloud_token';
  static const _kEmailKey = 'sakura_player_cloud_email';

  List<SavedWord> words = [];
  String cloudToken = '';
  String cloudEmail = '';
  bool syncing = false;
  String syncNote = '';

  Player? _ttsPlayer;

  bool get isLoggedIn => cloudToken.isNotEmpty;

  Future<void> init() async {
    final sp = await SharedPreferences.getInstance();
    cloudToken = sp.getString(_kTokenKey) ?? '';
    cloudEmail = sp.getString(_kEmailKey) ?? '';
    final raw = sp.getString(_kWordsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        words = list.map((e) => SavedWord.fromJson(e as Map<String, dynamic>)).toList();
      } catch (_) {}
    }
    notifyListeners();
    if (isLoggedIn) {
      syncNow();
    }
  }

  Future<void> _persistLocal() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kWordsKey, jsonEncode(words.map((w) => w.toJson()).toList()));
    await sp.setString(_kTokenKey, cloudToken);
    await sp.setString(_kEmailKey, cloudEmail);
  }

  bool hasWord(String dictWord) => words.any((w) => w.word == dictWord);

  Future<void> saveFromLookup(
    LookupResult res, {
    required String movieTitle,
    required String contextSentence,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final today = nowIso.substring(0, 10);
    final item = SavedWord(
      word: res.word.isNotEmpty ? res.word : res.surface,
      reading: res.reading,
      meaning: res.meaning,
      meaningEn: res.meaningEn,
      pos: res.pos,
      jlpt: res.jlpt,
      topic: res.topic.isNotEmpty ? res.topic : 'Khác',
      source: 'sakura-player',
      sourceTitle: movieTitle,
      contextSentence: contextSentence,
      nextReviewAt: today,
      createdDate: today,
      updatedAt: nowIso,
    );
    words.removeWhere((w) => w.word == item.word);
    words.insert(0, item);
    notifyListeners();
    await _persistLocal();
    if (isLoggedIn) {
      await SakuraApi.saveWordCloud(cloudToken, item);
    }
  }

  Future<void> toggleStar(String word) async {
    final idx = words.indexWhere((w) => w.word == word);
    if (idx < 0) return;
    final nextVal = !words[idx].starred;
    words[idx] = words[idx].copyWith(starred: nextVal, updatedAt: DateTime.now().toUtc().toIso8601String());
    notifyListeners();
    await _persistLocal();
    if (isLoggedIn) {
      await SakuraApi.toggleStarCloud(cloudToken, word, nextVal);
    }
  }

  Future<void> deleteWord(String word) async {
    words.removeWhere((w) => w.word == word);
    notifyListeners();
    await _persistLocal();
    if (isLoggedIn) {
      await SakuraApi.deleteWordCloud(cloudToken, word);
    }
  }

  Future<void> reviewWord(String word, int quality) async {
    final idx = words.indexWhere((w) => w.word == word);
    if (idx < 0) return;
    final cur = words[idx];
    var reps = cur.repetitions;
    var interval = cur.intervalDays;
    var ef = cur.easeFactor;
    var mastery = cur.mastery;
    if (quality <= 1) {
      reps = 0;
      interval = 0;
      mastery = 0;
      ef = (ef - 0.2).clamp(1.3, 3.0);
    } else if (quality == 2) {
      reps = reps < 1 ? 1 : reps;
      interval = interval <= 1 ? 1 : (interval * 1.2).round();
      mastery = 1;
      ef = (ef - 0.1).clamp(1.3, 3.0);
    } else {
      reps += 1;
      interval = reps == 1 ? 1 : (reps == 2 ? 4 : (interval * ef).round());
      mastery = reps >= 3 ? 2 : 1;
    }
    final nextDate = DateTime.now().add(Duration(days: interval)).toUtc().toIso8601String().substring(0, 10);
    words[idx] = cur.copyWith(
      mastery: mastery,
      repetitions: reps,
      intervalDays: interval,
      easeFactor: ef,
      nextReviewAt: nextDate,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    notifyListeners();
    await _persistLocal();
    if (isLoggedIn) {
      await SakuraApi.reviewWordCloud(cloudToken, word, quality);
    }
  }

  Future<String?> loginOrRegister({
    required bool isRegister,
    required String email,
    required String password,
  }) async {
    final r = await SakuraApi.auth(isRegister: isRegister, email: email, password: password);
    if (r.ok && r.token != null) {
      cloudToken = r.token!;
      cloudEmail = r.email ?? email;
      await _persistLocal();
      notifyListeners();
      await syncNow();
      return null;
    }
    return r.error ?? 'Đăng nhập thất bại';
  }

  Future<void> logout() async {
    cloudToken = '';
    cloudEmail = '';
    syncNote = '';
    await _persistLocal();
    notifyListeners();
  }

  Future<void> syncNow() async {
    if (!isLoggedIn || syncing) return;
    syncing = true;
    syncNote = 'Đang đồng bộ Cloud...';
    notifyListeners();
    final remote = await SakuraApi.syncWords(cloudToken, words);
    if (remote != null) {
      words = remote;
      syncNote = 'Đã đồng bộ (${words.length} từ)';
      await _persistLocal();
    } else {
      syncNote = 'Không thể kết nối Cloud';
    }
    syncing = false;
    notifyListeners();
  }

  Future<void> speakJapanese(String word) async {
    final q = word.trim();
    if (q.isEmpty) return;
    try {
      _ttsPlayer ??= Player();
      await _ttsPlayer!.open(Media(SakuraApi.ttsUrl(q)), play: true);
    } catch (_) {}
  }

  List<String> get uniqueMovies {
    final s = words.map((w) => w.sourceTitle.trim()).where((e) => e.isNotEmpty).toSet().toList();
    s.sort();
    return s;
  }

  List<String> get uniqueTopics {
    final s = words.map((w) => w.topic.trim()).where((e) => e.isNotEmpty).toSet().toList();
    s.sort();
    return s;
  }

  @override
  void dispose() {
    _ttsPlayer?.dispose();
    super.dispose();
  }
}
