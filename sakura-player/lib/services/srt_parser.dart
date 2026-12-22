import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/subtitle_models.dart';

class SrtParser {
  static final RegExp _jpRegex = RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]');
  static final RegExp _tsRegex = RegExp(r'^\s*(?:(\d+):)?(\d+):(\d+)[,.](\d+)\s*$');

  static bool hasJapanese(String s) => _jpRegex.hasMatch(s);

  static String cleanText(String raw) {
    return raw
        .replaceAll(RegExp(r'\{\\[^}]*\}'), '')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll(r'\N', '\n')
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\h', ' ')
        .trim();
  }

  static double? _parseTs(String s) {
    final m = _tsRegex.firstMatch(s);
    if (m == null) return null;
    final h = int.tryParse(m.group(1) ?? '0') ?? 0;
    final mi = int.tryParse(m.group(2) ?? '0') ?? 0;
    final sec = int.tryParse(m.group(3) ?? '0') ?? 0;
    final msRaw = (m.group(4) ?? '0').padRight(3, '0').substring(0, 3);
    final ms = int.tryParse(msRaw) ?? 0;
    return h * 3600.0 + mi * 60.0 + sec + ms / 1000.0;
  }

  static Future<List<SubCue>> parseFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) return [];
    final bytes = await file.readAsBytes();
    String text;
    try {
      text = utf8.decode(bytes, allowMalformed: false);
    } catch (_) {
      text = latin1.decode(bytes);
    }
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    final ext = p.extension(filePath).toLowerCase();
    if (ext == '.ass' || ext == '.ssa') {
      return parseAss(text);
    }
    return parseSrtOrVtt(text);
  }

  static List<SubCue> parseSrtOrVtt(String raw) {
    final norm = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final blocks = norm.split(RegExp(r'\n\s*\n'));
    final cues = <SubCue>[];
    for (final block in blocks) {
      final lines = block.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      if (lines.isEmpty) continue;
      final tsIdx = lines.indexWhere((l) => l.contains('-->'));
      if (tsIdx < 0) continue;
      final parts = lines[tsIdx].split('-->');
      if (parts.length < 2) continue;
      final start = _parseTs(parts[0].trim().split(RegExp(r'\s+')).first);
      final end = _parseTs(parts[1].trim().split(RegExp(r'\s+')).first);
      if (start == null || end == null || end <= start) continue;
      final body = cleanText(lines.sublist(tsIdx + 1).join('\n'));
      if (body.isEmpty) continue;
      cues.add(SubCue(start: start, end: end, text: body));
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  static List<SubCue> parseAss(String raw) {
    final norm = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final cues = <SubCue>[];
    for (final line in norm.split('\n')) {
      if (!line.startsWith('Dialogue:')) continue;
      final rest = line.substring('Dialogue:'.length).trim();
      final cols = rest.split(',');
      if (cols.length < 10) continue;
      final start = _parseTs(cols[1].trim());
      final end = _parseTs(cols[2].trim());
      if (start == null || end == null || end <= start) continue;
      final body = cleanText(cols.sublist(9).join(','));
      if (body.isEmpty) continue;
      cues.add(SubCue(start: start, end: end, text: body));
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  static String formatSrtTime(double sec) {
    final clamped = sec < 0 ? 0.0 : sec;
    var msTotal = (clamped * 1000).round();
    final h = msTotal ~/ 3600000;
    msTotal %= 3600000;
    final m = msTotal ~/ 60000;
    msTotal %= 60000;
    final s = msTotal ~/ 1000;
    final ms = msTotal % 1000;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')},${ms.toString().padLeft(3, '0')}';
  }

  static String buildSrt(List<SubCue> cues, {bool useVi = false}) {
    final buf = StringBuffer();
    var idx = 0;
    for (final c in cues) {
      final val = (useVi ? c.vi : c.text).trim();
      if (val.isEmpty) continue;
      idx++;
      buf.writeln(idx);
      buf.writeln('${formatSrtTime(c.start)} --> ${formatSrtTime(c.end)}');
      buf.writeln(val);
      buf.writeln();
    }
    return buf.toString();
  }

  static Future<void> writeCompanionSrts(String moviePath, List<SubCue> cues) async {
    try {
      final stem = p.withoutExtension(moviePath);
      final jaContent = buildSrt(cues, useVi: false);
      if (jaContent.isNotEmpty) {
        await File('$stem.ja.sakura.srt').writeAsString(jaContent, encoding: utf8);
      }
      final viContent = buildSrt(cues, useVi: true);
      if (viContent.isNotEmpty) {
        await File('$stem.vi.sakura.srt').writeAsString(viContent, encoding: utf8);
      }
    } catch (_) {}
  }

  /// Auto-discover companion Japanese and Vietnamese SRT files next to a movie.
  static Future<({String? jaPath, String? viPath})> discoverCompanionSubs(String moviePath) async {
    final dir = Directory(p.dirname(moviePath));
    if (!await dir.exists()) return (jaPath: null, viPath: null);
    final stem = p.basenameWithoutExtension(moviePath);
    final stemLower = stem.toLowerCase();

    final jaCandidates = <String>[
      '$stem.ja.sakura.srt',
      '$stem.pgs.ja.srt',
      '$stem.ai.ja.srt',
      '$stem.ja.srt',
      '$stem.jp.srt',
      '$stem.jpn.srt',
    ];
    final viCandidates = <String>[
      '$stem.vi.sakura.srt',
      '$stem.ai.vi.srt',
      '$stem.vi.srt',
      '$stem.vie.srt',
      '$stem.vn.srt',
    ];

    String? jaPath;
    String? viPath;

    for (final name in jaCandidates) {
      final full = p.join(dir.path, name);
      if (await File(full).exists()) {
        jaPath = full;
        break;
      }
    }
    for (final name in viCandidates) {
      final full = p.join(dir.path, name);
      if (await File(full).exists()) {
        viPath = full;
        break;
      }
    }

    // Fallback scan for any matching .srt/.ass/.vtt starting with movie stem
    if (jaPath == null || viPath == null) {
      try {
        await for (final entity in dir.list()) {
          if (entity is! File) continue;
          final ext = p.extension(entity.path).toLowerCase();
          if (ext != '.srt' && ext != '.vtt' && ext != '.ass') continue;
          final nameLower = p.basename(entity.path).toLowerCase();
          if (!nameLower.startsWith(stemLower)) continue;
          if (entity.path == jaPath || entity.path == viPath) continue;
          final sample = await parseFile(entity.path);
          if (sample.isEmpty) continue;
          final sampleText = sample.take(12).map((c) => c.text).join(' ');
          if (hasJapanese(sampleText)) {
            jaPath ??= entity.path;
          } else {
            viPath ??= entity.path;
          }
        }
      } catch (_) {}
    }

    return (jaPath: jaPath, viPath: viPath);
  }

  /// Binary search cue active at [sec].
  static SubCue? findCueAt(List<SubCue> cues, double sec) {
    if (cues.isEmpty || sec < 0) return null;
    var lo = 0;
    var hi = cues.length - 1;
    var candidate = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (cues[mid].start <= sec + 0.08) {
        candidate = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (candidate >= 0) {
      final cue = cues[candidate];
      if (sec >= cue.start - 0.08 && sec <= cue.end + 0.22) {
        return cue;
      }
    }
    return null;
  }
}
