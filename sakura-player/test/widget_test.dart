import 'package:flutter_test/flutter_test.dart';
import 'package:sakura_player/models/subtitle_models.dart';
import 'package:sakura_player/services/jp_tokenizer.dart';
import 'package:sakura_player/services/srt_parser.dart';

void main() {
  test('SRT parser parses cues and binary searches accurately', () {
    const sample = '''
1
00:00:13,680 --> 00:00:15,660
お人形遊びするの

2
00:00:15,660 --> 00:00:16,920
うーん、いいね。
''';
    final cues = SrtParser.parseSrtOrVtt(sample);
    expect(cues.length, 2);
    expect(cues.first.text, 'お人形遊びするの');
    expect(SrtParser.findCueAt(cues, 14.5)?.text, 'お人形遊びするの');
    expect(SrtParser.findCueAt(cues, 16.0)?.text, 'うーん、いいね。');
    expect(SrtParser.findCueAt(cues, 20.0), isNull);
  });

  test('Pure-Dart Japanese tokenizer preserves compound verbs and phrases', () {
    final tokens = JpTokenizer.tokenizePureDart('支え合った記憶を大切にする');
    final surfaces = tokens.map((t) => t.surface).toList();
    expect(surfaces, contains('支え合った'));
    expect(surfaces, contains('記憶'));
  });

  test('PlayerPrefs round-trip JSON encode/decode preserves custom style', () {
    const orig = PlayerPrefs(
      jpSize: 38,
      viSize: 24,
      jpStyle: SubStyle(
        fontFamily: 'mincho',
        textOpacity: 85,
        strokeWidth: 2.2,
        boxStyle: 'glass',
        bgOpacity: 60,
      ),
    );
    final decoded = PlayerPrefs.decode(orig.encode());
    expect(decoded.jpSize, 38);
    expect(decoded.viSize, 24);
    expect(decoded.jpStyle.fontFamily, 'mincho');
    expect(decoded.jpStyle.textOpacity, 85);
    expect(decoded.jpStyle.strokeWidth, 2.2);
    expect(decoded.jpStyle.boxStyle, 'glass');
  });
}
