import 'dart:convert';
import 'dart:io';
import '../models/subtitle_models.dart';

/// Cross-platform Japanese tokenizer with optional macOS native `jp_furigana`
/// acceleration (and clean pure-Dart morphological chunker on Windows & fallback).
class JpTokenizer {
  static final Map<String, List<JpToken>> _cache = {};
  static String? _macFuriganaBin;
  static bool _checkedBin = false;

  static final RegExp _kanjiRe = RegExp(r'[\u4E00-\u9FFF\u3400-\u4DBF\u3005]');
  static final RegExp _hiraRe = RegExp(r'[\u3040-\u309F]');
  static final RegExp _kataRe = RegExp(r'[\u30A0-\u30FF\u30FC]');
  static final RegExp _punctRe = RegExp(r'[\s。、！？!?…「」『』（）(),.・\-\—〜~]');

  static bool hasKanji(String s) => _kanjiRe.hasMatch(s);

  static String? _findMacFuriganaBin() {
    if (_checkedBin) return _macFuriganaBin;
    _checkedBin = true;
    if (!Platform.isMacOS) return null;
    final home = Platform.environment['HOME'] ?? '';
    final candidates = [
      '$home/Library/Application Support/com.colliderli.iina/plugins/jp-popup.iinaplugin/jp_furigana',
      '${File(Platform.resolvedExecutable).parent.path}/jp_furigana',
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) {
        _macFuriganaBin = c;
        break;
      }
    }
    return _macFuriganaBin;
  }

  static Future<List<JpToken>> tokenize(String text) async {
    final clean = text.trim();
    if (clean.isEmpty) return [];
    final cached = _cache[clean];
    if (cached != null) return cached;

    // 1. On macOS, use compiled Apple CFStringTokenizer `jp_furigana` if available (exact kanji->kana ruby!)
    final bin = _findMacFuriganaBin();
    if (bin != null) {
      try {
        final res = await Process.run(bin, [clean]).timeout(const Duration(seconds: 2));
        if (res.exitCode == 0 && (res.stdout as String).trim().startsWith('[')) {
          final arr = jsonDecode(res.stdout as String) as List<dynamic>;
          final tokens = arr.map((e) {
            final m = e as Map<String, dynamic>;
            final partsRaw = (m['parts'] as List<dynamic>?) ?? [];
            final parts = partsRaw.map((p) {
              final pm = p as Map<String, dynamic>;
              return JpTokenPart((pm['t'] ?? '').toString(), (pm['r'] ?? '').toString());
            }).toList();
            return JpToken(
              surface: (m['surface'] ?? '').toString(),
              reading: (m['reading'] ?? '').toString(),
              isWord: m['word'] == true,
              parts: parts.isEmpty ? [JpTokenPart((m['surface'] ?? '').toString())] : parts,
            );
          }).toList();
          if (tokens.isNotEmpty) {
            if (_cache.length > 500) _cache.clear();
            _cache[clean] = tokens;
            return tokens;
          }
        }
      } catch (_) {}
    }

    // 2. Pure-Dart cross-platform Japanese phrase & okurigana tokenizer (Windows + macOS fallback)
    final tokens = tokenizePureDart(clean);
    if (_cache.length > 500) _cache.clear();
    _cache[clean] = tokens;
    return tokens;
  }

  static List<JpToken> tokenizePureDart(String text) {
    final out = <JpToken>[];
    final chars = text.runes.map((r) => String.fromCharCode(r)).toList();
    var i = 0;

    // Common multi-char grammar/conjugation tails that attach cleanly to Kanji stems
    const okuriganaTails = [
      'ていませんでした', 'ていました', 'ていません', 'ています', 'ていない',
      'でいました', 'でいません', 'でいます', 'でいない',
      'てしまった', 'てしまう', 'でしまった', 'でしまう',
      'られなかった', 'られませんでした', 'られました', 'られない', 'られる', 'られた',
      'ませんでした', 'なかった', 'ました', 'ません', 'ている', 'ていた', 'でいる', 'でいた',
      'くなかった', 'たかった', 'かった', 'くない', 'くて', 'たい', 'ない', 'ます',
      'った', 'って', 'んだ', 'んで', 'いた', 'いて', 'した', 'して', 'する', 'した',
      'れる', 'せる', 'なく', 'ない', 'い', 'う', 'く', 'ぐ', 'す', 'つ', 'ぬ', 'ぶ', 'む', 'る', 'た', 'て',
    ];

    const standaloneParticles = {'は', 'が', 'を', 'に', 'へ', 'で', 'と', 'も', 'や', 'の', 'か', 'ね', 'よ', 'わ', 'な', 'さ', 'ぞ'};

    while (i < chars.length) {
      final ch = chars[i];
      if (ch == '\n') {
        out.add(const JpToken(surface: '\n', isWord: false, parts: [JpTokenPart('\n')]));
        i++;
        continue;
      }
      if (_punctRe.hasMatch(ch)) {
        out.add(JpToken(surface: ch, isWord: false, parts: [JpTokenPart(ch)]));
        i++;
        continue;
      }
      // Kanji compound + optional okurigana tail (e.g. 支え合った, 打ち合わせ, 確認して, 程なく)
      if (_kanjiRe.hasMatch(ch)) {
        var j = i + 1;
        while (j < chars.length && _kanjiRe.hasMatch(chars[j])) {
          j++;
        }
        // Handle compound kanji + 1 linking hiragana + kanji (e.g. 支え合った, 打ち合わせ, 受け取る, 話し合う)
        if (j + 1 < chars.length &&
            _hiraRe.hasMatch(chars[j]) &&
            !standaloneParticles.contains(chars[j]) &&
            _kanjiRe.hasMatch(chars[j + 1])) {
          var k = j + 2;
          while (k < chars.length && _kanjiRe.hasMatch(chars[k])) {
            k++;
          }
          final rem2 = chars.sublist(k).join();
          for (final tail in okuriganaTails) {
            if (rem2.startsWith(tail)) {
              k += tail.runes.length;
              break;
            }
          }
          final surf = chars.sublist(i, k).join();
          out.add(JpToken(surface: surf, isWord: true, parts: [JpTokenPart(surf)]));
          i = k;
          continue;
        }
        // Check for verb/adj okurigana directly following Kanji stem
        final rem = chars.sublist(j).join();
        var okuriLen = 0;
        for (final tail in okuriganaTails) {
          if (rem.startsWith(tail)) {
            okuriLen = tail.runes.length;
            break;
          }
        }
        final end = j + okuriLen;
        final surf = chars.sublist(i, end).join();
        out.add(JpToken(surface: surf, isWord: true, parts: [JpTokenPart(surf)]));
        i = end;
        continue;
      }
      // Katakana run (e.g. インターン, レアキャラ, スカウト)
      if (_kataRe.hasMatch(ch)) {
        var j = i + 1;
        while (j < chars.length && _kataRe.hasMatch(chars[j])) {
          j++;
        }
        final surf = chars.sublist(i, j).join();
        out.add(JpToken(surface: surf, isWord: true, parts: [JpTokenPart(surf)]));
        i = j;
        continue;
      }
      // Hiragana: isolate particles, group multi-char hiragana words (e.g. やっぱり, すみません, ございます)
      if (_hiraRe.hasMatch(ch)) {
        final rem = chars.sublist(i).join();
        const commonHira = [
          'かもしれません', 'かもしれない', 'なければなりません', 'なければならない',
          'ありがとうございます', 'ありがとうございました', 'すみません', 'すいません',
          'ごめんなさい', 'ございます', 'いたします', 'ください', 'でしょう', 'でしょうか',
          'じゃないですか', 'ですから', 'ですか', 'ますか', 'ました', 'ません', 'ですよ', 'ですね',
          'やっぱり', 'いきなり', 'すごく', 'とても', 'ちょっと', 'だから', 'だけど', 'けれど',
          'しかし', 'それで', 'それに', 'ところで', 'あの', 'その', 'この', 'どの',
          'これ', 'それ', 'あれ', 'どれ', 'ここ', 'そこ', 'あそこ', 'どこ', 'はい', 'いいえ',
        ];
        String? hit;
        for (final w in commonHira) {
          if (rem.startsWith(w)) {
            hit = w;
            break;
          }
        }
        if (hit != null) {
          out.add(JpToken(surface: hit, isWord: true, parts: [JpTokenPart(hit)]));
          i += hit.runes.length;
          continue;
        }
        if (standaloneParticles.contains(ch)) {
          out.add(JpToken(surface: ch, isWord: true, parts: [JpTokenPart(ch)]));
          i++;
          continue;
        }
        var j = i + 1;
        while (j < chars.length && _hiraRe.hasMatch(chars[j]) && !standaloneParticles.contains(chars[j]) && (j - i) < 5) {
          j++;
        }
        final surf = chars.sublist(i, j).join();
        out.add(JpToken(surface: surf, isWord: true, parts: [JpTokenPart(surf)]));
        i = j;
        continue;
      }
      // Latin / digits run
      var j = i + 1;
      while (j < chars.length && RegExp(r'[A-Za-z0-9]').hasMatch(chars[j])) {
        j++;
      }
      final surf = chars.sublist(i, j).join();
      out.add(JpToken(surface: surf, isWord: RegExp(r'[A-Za-z]').hasMatch(surf), parts: [JpTokenPart(surf)]));
      i = j;
    }
    return out;
  }
}
