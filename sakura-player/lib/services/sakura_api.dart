import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/subtitle_models.dart';

class SakuraApi {
  static const String baseUrl = 'https://sakura-kotoba.longnguyenthanh0710.workers.dev';
  static final Map<String, LookupResult> _lookupCache = {};

  static Future<LookupResult> lookupWord(String surface) async {
    final q = surface.trim();
    if (q.isEmpty) {
      return const LookupResult(surface: '', word: '', meaning: '');
    }
    final hit = _lookupCache[q];
    if (hit != null) return hit;

    try {
      final uri = Uri.parse('$baseUrl/api/lookup?word=${Uri.encodeQueryComponent(q)}');
      final res = await http.get(uri).timeout(const Duration(seconds: 7));
      if (res.statusCode == 200) {
        final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final lr = LookupResult.fromJson(j, q);
        if (lr.meaning.isNotEmpty && lr.meaning != 'Không tìm thấy nghĩa') {
          if (_lookupCache.length > 800) _lookupCache.clear();
          _lookupCache[q] = lr;
        }
        return lr;
      }
    } catch (_) {}
    return LookupResult(surface: q, word: q, meaning: 'Không tìm thấy nghĩa');
  }

  static Future<({bool ok, String? token, String? email, String? error})> auth({
    required bool isRegister,
    required String email,
    required String password,
  }) async {
    try {
      final path = isRegister ? '/api/auth/register' : '/api/auth/login';
      final res = await http
          .post(
            Uri.parse('$baseUrl$path'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'email': email.trim(), 'password': password}),
          )
          .timeout(const Duration(seconds: 10));
      final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      if (res.statusCode >= 200 && res.statusCode < 300 && j['token'] != null) {
        return (
          ok: true,
          token: j['token'].toString(),
          email: (j['user']?['email'] ?? email).toString(),
          error: null,
        );
      }
      return (ok: false, token: null, email: null, error: (j['error'] ?? 'Đăng nhập thất bại').toString());
    } catch (e) {
      return (ok: false, token: null, email: null, error: 'Lỗi mạng: $e');
    }
  }

  static Future<bool> saveWordCloud(String token, SavedWord w) async {
    if (token.isEmpty) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/words'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(w.toJson()),
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<List<SavedWord>?> syncWords(String token, List<SavedWord> localWords) async {
    if (token.isEmpty) return null;
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/sync'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'words': localWords.map((w) => w.toJson()).toList(),
              'deleted_words': [],
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final list = (j['words'] as List<dynamic>?) ?? [];
        return list.map((e) => SavedWord.fromJson(e as Map<String, dynamic>)).toList();
      }
    } catch (_) {}
    return null;
  }

  static Future<bool> reviewWordCloud(String token, String word, int quality) async {
    if (token.isEmpty) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/words/${Uri.encodeComponent(word)}/review'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'quality': quality}),
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> toggleStarCloud(String token, String word, bool starred) async {
    if (token.isEmpty) return false;
    try {
      final res = await http
          .patch(
            Uri.parse('$baseUrl/api/words/${Uri.encodeComponent(word)}'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'starred': starred}),
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> deleteWordCloud(String token, String word) async {
    if (token.isEmpty) return false;
    try {
      final res = await http
          .delete(
            Uri.parse('$baseUrl/api/words/${Uri.encodeComponent(word)}'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<({bool ok, List<SubCue> segments, String? error})> transcribeAudioChunk(
    Uint8List audioBytes, {
    String contentType = 'audio/mp4',
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/transcribe'),
            headers: {'Content-Type': contentType},
            body: audioBytes,
          )
          .timeout(const Duration(seconds: 50));
      if (res.statusCode == 200) {
        final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        if (j['ok'] == true) {
          final rawSegs = (j['segments'] as List<dynamic>?) ?? [];
          final segs = rawSegs.map((e) => SubCue.fromJson(e as Map<String, dynamic>)).toList();
          return (ok: true, segments: segs, error: null);
        }
        return (ok: false, segments: const <SubCue>[], error: (j['error'] ?? 'transcribe_failed').toString());
      }
      return (ok: false, segments: const <SubCue>[], error: 'HTTP ${res.statusCode}');
    } catch (e) {
      return (ok: false, segments: const <SubCue>[], error: e.toString());
    }
  }

  static Future<({bool ok, List<SubCue> cues, String model})> resegmentAndTranslateBatch({
    required String movieTitle,
    required List<String> prevContext,
    required List<SubCue> batch,
  }) async {
    try {
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/translate-sub'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'mode': 'resegment',
              'movie_title': movieTitle,
              'prev_context': prevContext.length > 5 ? prevContext.sublist(prevContext.length - 5) : prevContext,
              'lines': [
                for (var i = 0; i < batch.length; i++)
                  {
                    'id': i,
                    'start': batch[i].start,
                    'end': batch[i].end,
                    'ja': batch[i].text,
                  }
              ],
              'fix_ja': true,
            }),
          )
          .timeout(const Duration(seconds: 75));
      if (res.statusCode == 200) {
        final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        if (j['ok'] == true && j['cues'] is List) {
          final cues = (j['cues'] as List<dynamic>)
              .map((e) => SubCue.fromJson(e as Map<String, dynamic>))
              .where((c) => c.text.isNotEmpty && c.end > c.start)
              .toList();
          if (cues.isNotEmpty) {
            return (ok: true, cues: cues, model: (j['model'] ?? 'llm').toString());
          }
        }
      }
    } catch (_) {}
    return (ok: false, cues: batch, model: 'fallback');
  }

  /// Fast direct Google Translate fallback from local device (works when Cloudflare AI hits 10k free neuron cap).
  static Future<List<String>> translateJaBatchDirect(List<String> lines) async {
    if (lines.isEmpty) return [];
    final out = <String>[];
    for (var i = 0; i < lines.length; i += 20) {
      final slice = lines.sublist(i, (i + 20 > lines.length) ? lines.length : i + 20);
      final joined = slice.map((s) => s.replaceAll('\n', ' ').trim()).join('\n');
      List<String>? batchRes;
      try {
        final uri = Uri.parse(
          'https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=ja&tl=vi&q=${Uri.encodeQueryComponent(joined)}',
        );
        final res = await http.get(uri, headers: {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 9));
        if (res.statusCode == 200) {
          final data = jsonDecode(utf8.decode(res.bodyBytes));
          var raw = '';
          if (data is List && data.isNotEmpty) {
            if (data[0] is String) {
              raw = data[0] as String;
            } else if (data[0] is List && (data[0] as List).isNotEmpty) {
              raw = (data[0] as List)[0].toString();
            }
          }
          if (raw.isNotEmpty) {
            final parts = raw.split('\n').map((s) => s.trim()).toList();
            if (parts.length == slice.length) batchRes = parts;
          }
        }
      } catch (_) {}
      out.addAll(batchRes ?? List.filled(slice.length, ''));
    }
    return out;
  }

  static String ttsUrl(String word) => '$baseUrl/api/tts?text=${Uri.encodeQueryComponent(word)}';
}
