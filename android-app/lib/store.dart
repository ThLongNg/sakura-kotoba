import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'models.dart';

const String kCloudSyncUrl = 'https://sakura-kotoba.longnguyenthanh0710.workers.dev';

class KotobaStore {
  static const MethodChannel _channel = MethodChannel('sakura_kotoba/native');

  String _storageDir = '';
  String cloudToken = '';
  String cloudEmail = '';
  String lastSyncedAt = '';
  List<KotobaWord> words = [];
  List<Map<String, String>> pendingDeletes = [];

  bool get isLoggedIn => cloudToken.isNotEmpty && cloudEmail.isNotEmpty;

  Future<void> init() async {
    try {
      final path = await _channel.invokeMethod<String>('getStoragePath');
      if (path != null && path.isNotEmpty) {
        _storageDir = path;
      }
    } catch (_) {
      _storageDir = Directory.systemTemp.path;
    }
    await _loadLocal();
  }

  Future<String?> consumeSharedText() async {
    try {
      return await _channel.invokeMethod<String>('consumeSharedText');
    } catch (_) {
      return null;
    }
  }

  void listenSharedText(void Function(String text) onShared) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sharedText' && call.arguments is String) {
        onShared(call.arguments as String);
      }
    });
  }

  Future<void> speak(String text, {String reading = ''}) async {
    try {
      await _channel.invokeMethod('speak', {'text': text, 'reading': reading});
    } catch (_) {}
  }

  File get _dataFile => File('$_storageDir/sakura_kotoba_data.json');

  Future<void> _loadLocal() async {
    try {
      if (await _dataFile.exists()) {
        final raw = await _dataFile.readAsString();
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        cloudToken = '${decoded['cloudToken'] ?? ''}';
        cloudEmail = '${decoded['cloudEmail'] ?? ''}';
        lastSyncedAt = '${decoded['lastSyncedAt'] ?? ''}';
        final list = (decoded['words'] as List<dynamic>? ?? []);
        words = list.map((e) => KotobaWord.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        final dels = (decoded['pendingDeletes'] as List<dynamic>? ?? []);
        pendingDeletes = dels
            .map((e) => Map<String, String>.from((e as Map).map((k, v) => MapEntry('$k', '$v'))))
            .toList();
      }
    } catch (_) {}
  }

  Future<void> saveLocal() async {
    if (_storageDir.isEmpty) return;
    try {
      final payload = jsonEncode({
        'cloudToken': cloudToken,
        'cloudEmail': cloudEmail,
        'lastSyncedAt': lastSyncedAt,
        'words': words.map((w) => w.toJson()).toList(),
        'pendingDeletes': pendingDeletes,
      });
      await _dataFile.writeAsString(payload);
    } catch (_) {}
  }

  String todayStr() {
    final now = DateTime.now();
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '${now.year}-$m-$d';
  }

  String isoNow() => DateTime.now().toUtc().toIso8601String();

  Future<Map<String, dynamic>?> _httpJson(
    String url, {
    String method = 'GET',
    Map<String, dynamic>? body,
    String? bearerToken,
    int timeoutSec = 10,
  }) async {
    final client = HttpClient()..connectionTimeout = Duration(seconds: timeoutSec);
    try {
      final uri = Uri.parse(url);
      final req = await client.openUrl(method, uri).timeout(Duration(seconds: timeoutSec));
      req.headers.set('User-Agent', 'SakuraKotoba-Android/1.1');
      if (bearerToken != null && bearerToken.isNotEmpty) {
        req.headers.set('Authorization', 'Bearer $bearerToken');
      }
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final resp = await req.close().timeout(Duration(seconds: timeoutSec));
      final raw = await resp.transform(utf8.decoder).join();
      if (raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
        return {'_rawList': decoded};
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> cloudAuth({
    required String email,
    required String password,
    required bool isRegister,
  }) async {
    final endpoint = isRegister ? '/api/auth/register' : '/api/auth/login';
    final resp = await _httpJson(
      '$kCloudSyncUrl$endpoint',
      method: 'POST',
      body: {'email': email.trim(), 'password': password},
      timeoutSec: 12,
    );
    if (resp == null) {
      return 'Không kết nối được Cloudflare (kiểm tra mạng)';
    }
    if (resp['ok'] != true) {
      return '${resp['error'] ?? 'Đăng nhập thất bại'}';
    }
    cloudToken = '${resp['token'] ?? ''}';
    final user = resp['user'] as Map? ?? {};
    cloudEmail = '${user['email'] ?? email.trim()}';
    lastSyncedAt = '';
    await saveLocal();
    await syncWithCloud(forceFull: true);
    return null; // null = success
  }

  Future<void> logoutCloud() async {
    cloudToken = '';
    cloudEmail = '';
    lastSyncedAt = '';
    await saveLocal();
  }

  Future<bool> syncWithCloud({bool forceFull = false}) async {
    if (!isLoggedIn) return false;

    final since = forceFull ? '' : lastSyncedAt;
    final outgoingWords = since.isEmpty
        ? words.map((w) => w.toJson()).toList()
        : words
            .where((w) => w.updatedAt.isEmpty || w.updatedAt.compareTo(since) > 0)
            .map((w) => w.toJson())
            .toList();

    final resp = await _httpJson(
      '$kCloudSyncUrl/api/sync',
      method: 'POST',
      bearerToken: cloudToken,
      body: {
        'words': outgoingWords,
        'deleted_words': pendingDeletes,
        'since': since,
      },
      timeoutSec: 12,
    );

    if (resp == null || resp['ok'] != true || resp['words'] is! List) {
      return false;
    }

    final incoming = (resp['words'] as List)
        .map((e) => KotobaWord.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final tombstones = (resp['deleted'] as List? ?? []);

    if (resp['delta'] == true && since.isNotEmpty) {
      // Delta merge: only apply changed rows & tombstones
      final byWord = <String, KotobaWord>{for (final w in words) w.word: w};
      for (final item in incoming) {
        final cur = byWord[item.word];
        if (cur == null || item.updatedAt.compareTo(cur.updatedAt) >= 0) {
          byWord[item.word] = item;
        }
      }
      for (final del in tombstones) {
        if (del is Map) {
          final dw = '${del['word'] ?? ''}';
          final dupd = '${del['updated_at'] ?? ''}';
          final cur = byWord[dw];
          if (cur != null && cur.updatedAt.compareTo(dupd) <= 0) {
            byWord.remove(dw);
          }
        }
      }
      words = byWord.values.toList()
        ..sort((a, b) {
          final dc = b.createdDate.compareTo(a.createdDate);
          return dc != 0 ? dc : b.updatedAt.compareTo(a.updatedAt);
        });
    } else {
      words = incoming;
    }

    pendingDeletes.clear();
    lastSyncedAt = '${resp['synced_at'] ?? isoNow()}';
    await saveLocal();
    return true;
  }

  Future<Map<String, String>> lookupWord(String rawWord) async {
    final q = rawWord.trim();
    if (q.isEmpty) return {'word': '', 'reading': '', 'meaning': '', 'topic': 'Khác'};

    // Fast Cloudflare D1 cached parallel lookup (<50-200ms)
    final cloudRes = await _httpJson(
      '$kCloudSyncUrl/api/lookup?word=${Uri.encodeComponent(q)}',
      timeoutSec: 6,
    );
    if (cloudRes != null && (cloudRes['meaning'] ?? '').toString().isNotEmpty) {
      return {
        'word': '${cloudRes['word'] ?? q}',
        'reading': '${cloudRes['reading'] ?? ''}',
        'meaning': '${cloudRes['meaning'] ?? ''}',
        'topic': '${cloudRes['topic'] ?? 'Khác'}',
      };
    }

    String dictWord = q;
    String reading = '';
    String eng = '';
    String vi = '';

    final jisho = await _httpJson(
      'https://jisho.org/api/v1/search/words?keyword=${Uri.encodeComponent(q)}',
      timeoutSec: 8,
    );
    if (jisho != null && jisho['data'] is List && (jisho['data'] as List).isNotEmpty) {
      final entry = (jisho['data'] as List).first as Map;
      final jpList = entry['japanese'] as List? ?? [];
      if (jpList.isNotEmpty) {
        final jp0 = jpList.first as Map;
        if ((jp0['word'] ?? '').toString().isNotEmpty) {
          dictWord = '${jp0['word']}';
        }
        reading = '${jp0['reading'] ?? ''}';
      }
      final senses = entry['senses'] as List? ?? [];
      if (senses.isNotEmpty) {
        final defs = (senses.first as Map)['english_definitions'] as List? ?? [];
        eng = defs.take(3).join('; ');
      }
    }

    // 1. Try native Mazii JP->VN dictionary first
    final mazii = await _httpJson(
      'https://mazii.net/api/search',
      method: 'POST',
      body: {'dict': 'javi', 'type': 'word', 'query': dictWord, 'limit': 5, 'page': 1},
      timeoutSec: 7,
    );
    if (mazii != null && mazii['found'] == true && mazii['data'] is List && (mazii['data'] as List).isNotEmpty) {
      final list = mazii['data'] as List;
      Map chosen = list.first as Map;
      for (final item in list) {
        if (item is Map && (item['word'] == dictWord || item['phonetic'] == dictWord)) {
          chosen = item;
          break;
        }
      }
      final means = <String>[];
      for (final m in (chosen['means'] as List? ?? [])) {
        final t = '${(m as Map)['mean'] ?? ''}'.trim();
        if (t.isNotEmpty && !means.contains(t)) means.add(t);
        if (means.length >= 3) break;
      }
      vi = means.isNotEmpty ? means.join('; ') : '${chosen['short_mean'] ?? ''}'.trim();
      final han = '${chosen['han'] ?? ''}'.trim();
      if (han.isNotEmpty && vi.isNotEmpty && !vi.contains(han)) {
        vi = '$vi [$han]';
      }
      if (reading.isEmpty) {
        reading = '${chosen['phonetic'] ?? ''}';
      }
    }

    // 2. Fallback to clients5 Google Translate if Mazii missed
    if (vi.isEmpty) {
      final trSource = eng.isNotEmpty ? eng : dictWord;
      final sl = eng.isNotEmpty ? 'en' : 'ja';
      final trResp = await _httpJson(
        'https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=$sl&tl=vi&q=${Uri.encodeComponent(trSource)}',
        timeoutSec: 6,
      );
      final rawList = trResp?['_rawList'];
      if (rawList is List && rawList.isNotEmpty) {
        if (rawList.first is String) {
          vi = '${rawList.first}'.trim();
        } else if (rawList.first is List && (rawList.first as List).isNotEmpty) {
          vi = '${(rawList.first as List).first}'.trim();
        }
      }
    }

    final meaning = vi.isNotEmpty ? vi : (eng.isNotEmpty ? eng : 'Không tìm thấy nghĩa');

    return {
      'word': dictWord,
      'reading': reading,
      'meaning': meaning,
      'topic': 'Khác',
    };
  }

  Future<void> addOrUpdateWord({
    required String word,
    required String reading,
    required String meaning,
    required String topic,
    String contextSentence = '',
    String source = 'web',
    String sourceTitle = 'Android',
  }) async {
    final trimmed = word.trim();
    if (trimmed.isEmpty) return;

    final today = todayStr();
    final now = isoNow();
    pendingDeletes.removeWhere((d) => d['word'] == trimmed);

    final idx = words.indexWhere((w) => w.word == trimmed);
    if (idx >= 0) {
      words[idx] = words[idx].copyWith(
        reading: reading.isNotEmpty ? reading : words[idx].reading,
        meaning: meaning.isNotEmpty ? meaning : words[idx].meaning,
        topic: topic.isNotEmpty ? topic : words[idx].topic,
        contextSentence: contextSentence.isNotEmpty ? contextSentence : words[idx].contextSentence,
        updatedAt: now,
      );
    } else {
      words.insert(
        0,
        KotobaWord(
          id: DateTime.now().millisecondsSinceEpoch,
          word: trimmed,
          reading: reading,
          meaning: meaning,
          topic: topic.isEmpty ? 'Khác' : topic,
          source: source,
          sourceTitle: sourceTitle,
          contextSentence: contextSentence,
          nextReviewAt: today,
          createdDate: today,
          updatedAt: now,
        ),
      );
    }
    await saveLocal();
    if (isLoggedIn) {
      syncWithCloud();
    }
  }

  Future<void> toggleStar(KotobaWord target) async {
    final idx = words.indexWhere((w) => w.word == target.word);
    if (idx < 0) return;
    words[idx] = target.copyWith(starred: !target.starred, updatedAt: isoNow());
    await saveLocal();
    if (isLoggedIn) {
      syncWithCloud();
    }
  }

  Future<void> deleteWord(KotobaWord target) async {
    words.removeWhere((w) => w.word == target.word);
    pendingDeletes.add({'word': target.word, 'deleted_at': isoNow()});
    await saveLocal();
    if (isLoggedIn) {
      syncWithCloud();
    }
  }

  Future<void> reviewCard(KotobaWord target, int quality) async {
    final idx = words.indexWhere((w) => w.word == target.word);
    if (idx >= 0) {
      int reps = target.repetitions;
      int interval = target.intervalDays;
      double ef = target.easeFactor;
      int mastery = target.mastery;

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
      } else if (quality == 3) {
        reps += 1;
        interval = reps == 1 ? 1 : (reps == 2 ? 4 : (interval * ef).round());
        mastery = reps >= 3 ? 2 : 1;
      } else {
        reps += 1;
        interval = reps == 1 ? 3 : (reps == 2 ? 7 : (interval * ef * 1.3).round());
        ef = (ef + 0.15).clamp(1.3, 3.0);
        mastery = 2;
      }

      final nextDate = DateTime.now().add(Duration(days: interval));
      final nextStr =
          '${nextDate.year}-${nextDate.month.toString().padLeft(2, '0')}-${nextDate.day.toString().padLeft(2, '0')}';

      words[idx] = target.copyWith(
        mastery: mastery,
        repetitions: reps,
        intervalDays: interval,
        easeFactor: ef,
        nextReviewAt: nextStr,
        updatedAt: isoNow(),
      );
      await saveLocal();
    }
    if (isLoggedIn) {
      syncWithCloud();
    }
  }
}
