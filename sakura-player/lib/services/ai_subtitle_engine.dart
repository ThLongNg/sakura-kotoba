import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../models/subtitle_models.dart';
import 'sakura_api.dart';
import 'srt_parser.dart';

class AiSubtitleEngine extends ChangeNotifier {
  bool running = false;
  bool cancelled = false;
  String stage = ''; // '', 'transcribe', 'translate', 'done', 'error'
  String statusLabel = '';
  String lastError = '';
  int doneChunks = 0;
  int totalChunks = 0;
  int translatedBatches = 0;
  int totalBatches = 0;
  int percent = 0;

  final Map<int, List<SubCue>> _chunks = {};
  List<SubCue> cues = [];

  static const int chunkSec = 25;

  void reset() {
    cancelled = true;
    running = false;
    stage = '';
    statusLabel = '';
    lastError = '';
    doneChunks = 0;
    totalChunks = 0;
    translatedBatches = 0;
    totalBatches = 0;
    percent = 0;
    _chunks.clear();
    cues = [];
    notifyListeners();
  }

  void stop() {
    cancelled = true;
    running = false;
    statusLabel = 'Đã tạm dừng';
    notifyListeners();
  }

  Future<String?> _findExtractor() async {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final ffmpegName = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
    final candidates = [
      p.join(exeDir, ffmpegName),
      if (Platform.isMacOS) '/opt/homebrew/bin/ffmpeg',
      if (Platform.isMacOS) '/usr/local/bin/ffmpeg',
      ffmpegName,
    ];
    for (final c in candidates) {
      if (c == ffmpegName) {
        try {
          final r = await Process.run(c, ['-version']).timeout(const Duration(seconds: 3));
          if (r.exitCode == 0) return c;
        } catch (_) {}
      } else if (await File(c).exists()) {
        return c;
      }
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? '';
      final jpExt = '$home/Library/Application Support/com.colliderli.iina/plugins/jp-popup.iinaplugin/jp_audio_extract';
      if (await File(jpExt).exists()) return jpExt;
    }
    return null;
  }

  Future<Uint8List?> _extractAudioChunk(String extractor, String moviePath, double startSec, double lenSec) async {
    final tmpDir = Directory.systemTemp;
    final id = '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(9999)}';
    final isFfmpeg = p.basename(extractor).toLowerCase().startsWith('ffmpeg');
    final outPath = p.join(tmpDir.path, 'sakura_chunk_$id.${isFfmpeg ? "m4a" : "wav"}');
    try {
      ProcessResult proc;
      if (isFfmpeg) {
        proc = await Process.run(extractor, [
          '-y',
          '-ss', startSec.toStringAsFixed(2),
          '-t', lenSec.toStringAsFixed(2),
          '-i', moviePath,
          '-vn',
          '-ac', '1',
          '-ar', '16000',
          '-c:a', 'aac',
          '-b:a', '48k',
          outPath,
        ]).timeout(const Duration(seconds: 35));
      } else {
        proc = await Process.run(extractor, [
          moviePath,
          startSec.toStringAsFixed(2),
          lenSec.toStringAsFixed(2),
          outPath,
        ]).timeout(const Duration(seconds: 35));
      }
      final f = File(outPath);
      if (proc.exitCode == 0 && await f.exists()) {
        final bytes = await f.readAsBytes();
        if (bytes.length > 512) return bytes;
      }
    } catch (_) {
    } finally {
      try {
        final f = File(outPath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    return null;
  }

  Future<void> startFullMovie({
    required String moviePath,
    required double durationSec,
    required double focusSec,
    void Function(List<SubCue> updated)? onCuesUpdated,
  }) async {
    if (running) return;
    final extractor = await _findExtractor();
    if (extractor == null) {
      stage = 'error';
      lastError = Platform.isWindows
          ? 'Cần cài ffmpeg.exe (đặt cùng thư mục app hoặc trong PATH) để tách âm thanh AI.'
          : 'Cần ffmpeg hoặc jp_audio_extract để tách âm thanh AI.';
      statusLabel = lastError;
      notifyListeners();
      return;
    }
    if (durationSec <= 0) {
      stage = 'error';
      lastError = 'Chưa đo được thời lượng phim — hãy đợi phim tải 1 giây rồi thử lại.';
      statusLabel = lastError;
      notifyListeners();
      return;
    }

    cancelled = false;
    running = true;
    lastError = '';
    stage = 'transcribe';
    totalChunks = max(1, (durationSec / chunkSec).ceil());
    final startIdx = (focusSec / chunkSec).floor().clamp(0, totalChunks - 1);
    final ordered = List<int>.generate(totalChunks, (i) => (startIdx + i) % totalChunks);
    final isFfmpeg = p.basename(extractor).toLowerCase().startsWith('ffmpeg');
    final ct = isFfmpeg ? 'audio/mp4' : 'audio/wav';

    statusLabel = 'Bước 1/2 • Đang nghe thoại ($doneChunks/$totalChunks)...';
    notifyListeners();

    for (final idx in ordered) {
      if (cancelled) break;
      if (_chunks.containsKey(idx)) continue;

      final startSec = idx * chunkSec.toDouble();
      final bytes = await _extractAudioChunk(extractor, moviePath, startSec, chunkSec + 5.0);
      if (cancelled) break;
      if (bytes == null) {
        _chunks[idx] = [];
        doneChunks = _chunks.length;
        percent = min(80, ((doneChunks / totalChunks) * 80).round());
        notifyListeners();
        continue;
      }

      List<SubCue> segs = [];
      for (var attempt = 0; attempt < 3; attempt++) {
        if (cancelled) break;
        final res = await SakuraApi.transcribeAudioChunk(bytes, contentType: ct);
        if (res.ok) {
          final limit = startSec + chunkSec + 4.8;
          for (final s in res.segments) {
            final absStart = double.parse((startSec + s.start).toStringAsFixed(2));
            var absEnd = double.parse(min(limit, startSec + s.end).toStringAsFixed(2));
            if (absStart >= startSec + chunkSec) continue;
            if (absEnd <= absStart) absEnd = absStart + 1.0;
            segs.add(SubCue(start: absStart, end: absEnd, text: s.text, vi: s.vi));
          }
          break;
        }
        await Future<void>.delayed(Duration(seconds: 2 * (attempt + 1)));
      }

      // Quick local Vietnamese backfill for immediate preview
      final missingViIdx = <int>[];
      for (var i = 0; i < segs.length; i++) {
        if (segs[i].vi.isEmpty) missingViIdx.add(i);
      }
      if (missingViIdx.isNotEmpty) {
        final translated = await SakuraApi.translateJaBatchDirect([for (final i in missingViIdx) segs[i].text]);
        for (var k = 0; k < missingViIdx.length && k < translated.length; k++) {
          if (translated[k].isNotEmpty) {
            final idxS = missingViIdx[k];
            segs[idxS] = segs[idxS].copyWith(vi: translated[k]);
          }
        }
      }

      _chunks[idx] = segs;
      doneChunks = _chunks.length;
      cues = _stitchAllChunks();
      percent = min(80, ((doneChunks / totalChunks) * 80).round());
      statusLabel = 'Bước 1/2 • Nghe $doneChunks/$totalChunks ($percent%)';
      onCuesUpdated?.call(cues);
      await SrtParser.writeCompanionSrts(moviePath, cues);
      notifyListeners();
    }

    if (cancelled) {
      running = false;
      notifyListeners();
      return;
    }

    // Stage 2: Joint Re-segmentation + Context-Aware Vietnamese Translation (Worker v4.0)
    stage = 'translate';
    final stitched = _stitchAllChunks();
    final batches = _sliceBatches(stitched, targetSize: 20);
    totalBatches = batches.length;
    translatedBatches = 0;
    final polished = <SubCue>[];
    var prevCtx = <String>[];
    var fallbackStreak = 0;
    final movieTitle = p.basenameWithoutExtension(moviePath);

    for (var bIdx = 0; bIdx < batches.length; bIdx++) {
      if (cancelled) break;
      final batch = batches[bIdx];
      List<SubCue> outBatch;
      if (fallbackStreak >= 2) {
        outBatch = List<SubCue>.from(batch);
      } else {
        final r = await SakuraApi.resegmentAndTranslateBatch(
          movieTitle: movieTitle,
          prevContext: prevCtx,
          batch: batch,
        );
        if (r.ok && !r.model.startsWith('google-fallback')) {
          fallbackStreak = 0;
          outBatch = r.cues;
        } else {
          fallbackStreak++;
          outBatch = List<SubCue>.from(batch);
        }
      }

      // Guarantee zero empty Vietnamese lines
      final needVi = <int>[];
      for (var i = 0; i < outBatch.length; i++) {
        if (outBatch[i].vi.isEmpty) needVi.add(i);
      }
      if (needVi.isNotEmpty) {
        final viList = await SakuraApi.translateJaBatchDirect([for (final i in needVi) outBatch[i].text]);
        for (var k = 0; k < needVi.length && k < viList.length; k++) {
          if (viList[k].isNotEmpty) {
            outBatch[needVi[k]] = outBatch[needVi[k]].copyWith(vi: viList[k]);
          }
        }
      }

      polished.addAll(outBatch);
      prevCtx = outBatch.map((c) => '${c.text} -> ${c.vi}').toList();
      translatedBatches = bIdx + 1;
      percent = 80 + ((translatedBatches / max(1, totalBatches)) * 19).round();
      statusLabel = 'Bước 2/2 • Dịch & sửa câu $translatedBatches/$totalBatches ($percent%)';
      cues = List<SubCue>.from(polished);
      onCuesUpdated?.call(cues);
      await SrtParser.writeCompanionSrts(moviePath, cues);
      notifyListeners();
    }

    if (!cancelled) {
      stage = 'done';
      percent = 100;
      statusLabel = '✓ Hoàn tất 100% (${cues.length} câu)';
    }
    running = false;
    notifyListeners();
  }

  List<SubCue> _stitchAllChunks() {
    final raw = <({int ck, SubCue cue})>[];
    final keys = _chunks.keys.toList()..sort();
    for (final k in keys) {
      for (final c in _chunks[k] ?? const <SubCue>[]) {
        raw.add((ck: k, cue: c));
      }
    }
    raw.sort((a, b) => a.cue.start.compareTo(b.cue.start));
    final out = <({int ck, SubCue cue})>[];
    final punctRe = RegExp(r'[\s。、！？!?…「」『』]');
    for (final item in raw) {
      if (out.isNotEmpty) {
        final prev = out.last;
        final diffChunk = prev.ck != item.ck;
        final pn = prev.cue.text.replaceAll(punctRe, '');
        final cn = item.cue.text.replaceAll(punctRe, '');
        if (diffChunk && item.cue.start < prev.cue.end + 0.35) {
          if (cn.isNotEmpty && pn.contains(cn)) {
            continue;
          }
          if (pn.isNotEmpty && cn.contains(pn)) {
            out[out.length - 1] = (
              ck: item.ck,
              cue: item.cue.copyWith(start: min(prev.cue.start, item.cue.start)),
            );
            continue;
          }
        }
        if (item.cue.start < prev.cue.end) {
          out[out.length - 1] = (
            ck: prev.ck,
            cue: prev.cue.copyWith(end: max(prev.cue.start + 0.25, item.cue.start - 0.04)),
          );
        }
      }
      out.add(item);
    }
    return out.map((e) => e.cue).toList();
  }

  List<List<SubCue>> _sliceBatches(List<SubCue> segs, {int targetSize = 20}) {
    final batches = <List<SubCue>>[];
    var i = 0;
    while (i < segs.length) {
      final rem = segs.length - i;
      if (rem <= targetSize + 4) {
        batches.add(segs.sublist(i));
        break;
      }
      var bestCut = i + targetSize;
      var bestGap = -1.0;
      for (var cut = i + 14; cut <= min(segs.length - 1, i + targetSize + 4); cut++) {
        final gap = segs[cut].start - segs[cut - 1].end;
        if (gap > bestGap) {
          bestGap = gap;
          bestCut = cut;
        }
      }
      batches.add(segs.sublist(i, bestCut));
      i = bestCut;
    }
    return batches;
  }
}
