import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';

class SubCue {
  final double start;
  final double end;
  final String text;
  final String vi;

  const SubCue({
    required this.start,
    required this.end,
    required this.text,
    this.vi = '',
  });

  SubCue copyWith({double? start, double? end, String? text, String? vi}) => SubCue(
        start: start ?? this.start,
        end: end ?? this.end,
        text: text ?? this.text,
        vi: vi ?? this.vi,
      );

  Map<String, dynamic> toJson() => {
        'start': start,
        'end': end,
        'text': text,
        'vi': vi,
      };

  factory SubCue.fromJson(Map<String, dynamic> j) => SubCue(
        start: (j['start'] as num?)?.toDouble() ?? 0.0,
        end: (j['end'] as num?)?.toDouble() ?? 0.0,
        text: (j['text'] ?? j['ja'] ?? '').toString().trim(),
        vi: (j['vi'] ?? '').toString().trim(),
      );
}

class JpTokenPart {
  final String text;
  final String reading;
  const JpTokenPart(this.text, [this.reading = '']);
}

class JpToken {
  final String surface;
  final String reading;
  final bool isWord;
  final List<JpTokenPart> parts;

  const JpToken({
    required this.surface,
    this.reading = '',
    this.isWord = true,
    this.parts = const [],
  });
}

class LookupResult {
  final String surface;
  final String word;
  final String reading;
  final String meaning;
  final String meaningEn;
  final String pos;
  final String jlpt;
  final String topic;

  const LookupResult({
    required this.surface,
    required this.word,
    this.reading = '',
    this.meaning = '',
    this.meaningEn = '',
    this.pos = '',
    this.jlpt = '',
    this.topic = 'Khác',
  });

  factory LookupResult.fromJson(Map<String, dynamic> j, String fallbackSurface) => LookupResult(
        surface: (j['surface'] ?? fallbackSurface).toString(),
        word: (j['word'] ?? fallbackSurface).toString(),
        reading: (j['reading'] ?? '').toString(),
        meaning: (j['meaning'] ?? 'Không tìm thấy nghĩa').toString(),
        meaningEn: (j['meaning_en'] ?? '').toString(),
        pos: (j['pos'] ?? '').toString(),
        jlpt: (j['jlpt'] ?? '').toString(),
        topic: (j['topic'] ?? 'Khác').toString(),
      );
}

class FontOption {
  final String id;
  final String label;
  final String? macFamily;
  final String? winFamily;
  final List<String> fallbacks;

  const FontOption({
    required this.id,
    required this.label,
    required this.macFamily,
    required this.winFamily,
    required this.fallbacks,
  });

  String? get resolvedFamily => Platform.isWindows ? winFamily : macFamily;
}

const List<FontOption> kFontOptions = [
  FontOption(
    id: 'system',
    label: 'Mặc định hệ thống',
    macFamily: null,
    winFamily: 'Segoe UI',
    fallbacks: ['Hiragino Sans', 'Yu Gothic UI', 'Meiryo', 'sans-serif'],
  ),
  FontOption(
    id: 'hiragino',
    label: 'Hiragino Sans / Yu Gothic (Hiện đại)',
    macFamily: 'Hiragino Sans',
    winFamily: 'Yu Gothic UI',
    fallbacks: ['Hiragino Kaku Gothic ProN', 'Meiryo', 'MS PGothic'],
  ),
  FontOption(
    id: 'maru',
    label: 'Hiragino Maru / Meiryo (Tròn mềm)',
    macFamily: 'Hiragino Maru Gothic ProN',
    winFamily: 'Meiryo',
    fallbacks: ['SF Pro Rounded', 'Yu Gothic UI'],
  ),
  FontOption(
    id: 'mincho',
    label: 'Mincho (Có chân điện ảnh)',
    macFamily: 'Hiragino Mincho ProN',
    winFamily: 'Yu Mincho',
    fallbacks: ['YuMincho', 'MS PMincho', 'Georgia', 'serif'],
  ),
  FontOption(
    id: 'yugothic',
    label: 'YuGothic (Gọn sắc nét)',
    macFamily: 'YuGothic',
    winFamily: 'Yu Gothic',
    fallbacks: ['BIZ UDPGothic', 'Hiragino Sans', 'Meiryo'],
  ),
  FontOption(
    id: 'klee',
    label: 'Klee / UD Digi (Nét viết tay)',
    macFamily: 'Klee',
    winFamily: 'UD Digi Kyokasho N-R',
    fallbacks: ['Hiragino Maru Gothic ProN', 'Meiryo'],
  ),
  FontOption(
    id: 'tsukushi',
    label: 'Tsukushi / BIZ Gothic (Thanh lịch)',
    macFamily: 'Tsukushi A Round Gothic',
    winFamily: 'BIZ UDPGothic',
    fallbacks: ['Hiragino Maru Gothic ProN', 'Yu Gothic UI'],
  ),
];

FontOption getFontOption(String id) {
  return kFontOptions.firstWhere((f) => f.id == id, orElse: () => kFontOptions.first);
}

class SubStyle {
  final String fontFamily;
  final int fontWeight; // 400, 500, 600, 700
  final double letterSpacing; // -0.5 .. 3.0
  final int textColor; // ARGB hex (RGB used + textOpacity)
  final int textOpacity; // 20 .. 100
  final int furiColor;
  final double strokeWidth; // 0 .. 4.0
  final int strokeColor;
  final int shadowLevel; // 0, 1, 2
  final String boxStyle; // none, dark, glass, pill
  final int bgColor;
  final int bgOpacity; // 0 .. 100
  final double boxRadius; // 0 .. 28
  final double boxPad; // 2 .. 22
  final bool boxBorder;
  final double boxBorderWidth; // 1 .. 3
  final int boxBorderColor;
  final int boxBorderOpacity; // 0 .. 100

  const SubStyle({
    this.fontFamily = 'system',
    this.fontWeight = 500,
    this.letterSpacing = 0.0,
    this.textColor = 0xFFFFFFFF,
    this.textOpacity = 100,
    this.furiColor = 0xFFCBD5E1,
    this.strokeWidth = 1.0,
    this.strokeColor = 0xFF000000,
    this.shadowLevel = 1,
    this.boxStyle = 'dark',
    this.bgColor = 0xFF0F1115,
    this.bgOpacity = 84,
    this.boxRadius = 12.0,
    this.boxPad = 8.0,
    this.boxBorder = true,
    this.boxBorderWidth = 1.0,
    this.boxBorderColor = 0xFFFFFFFF,
    this.boxBorderOpacity = 18,
  });

  static const SubStyle defaultJp = SubStyle();

  static const SubStyle defaultVi = SubStyle(
    textColor: 0xFFFFE4F1,
    strokeWidth: 0.8,
    bgColor: 0xFF141016,
    bgOpacity: 78,
    boxPad: 7.0,
    boxBorderColor: 0xFFF9A8D4,
    boxBorderOpacity: 28,
  );

  FontWeight get resolvedWeight {
    switch (fontWeight) {
      case 400:
        return FontWeight.w400;
      case 600:
        return FontWeight.w600;
      case 700:
        return FontWeight.w700;
      default:
        return FontWeight.w500;
    }
  }

  SubStyle copyWith({
    String? fontFamily,
    int? fontWeight,
    double? letterSpacing,
    int? textColor,
    int? textOpacity,
    int? furiColor,
    double? strokeWidth,
    int? strokeColor,
    int? shadowLevel,
    String? boxStyle,
    int? bgColor,
    int? bgOpacity,
    double? boxRadius,
    double? boxPad,
    bool? boxBorder,
    double? boxBorderWidth,
    int? boxBorderColor,
    int? boxBorderOpacity,
  }) =>
      SubStyle(
        fontFamily: fontFamily ?? this.fontFamily,
        fontWeight: fontWeight ?? this.fontWeight,
        letterSpacing: letterSpacing ?? this.letterSpacing,
        textColor: textColor ?? this.textColor,
        textOpacity: textOpacity ?? this.textOpacity,
        furiColor: furiColor ?? this.furiColor,
        strokeWidth: strokeWidth ?? this.strokeWidth,
        strokeColor: strokeColor ?? this.strokeColor,
        shadowLevel: shadowLevel ?? this.shadowLevel,
        boxStyle: boxStyle ?? this.boxStyle,
        bgColor: bgColor ?? this.bgColor,
        bgOpacity: bgOpacity ?? this.bgOpacity,
        boxRadius: boxRadius ?? this.boxRadius,
        boxPad: boxPad ?? this.boxPad,
        boxBorder: boxBorder ?? this.boxBorder,
        boxBorderWidth: boxBorderWidth ?? this.boxBorderWidth,
        boxBorderColor: boxBorderColor ?? this.boxBorderColor,
        boxBorderOpacity: boxBorderOpacity ?? this.boxBorderOpacity,
      );

  Map<String, dynamic> toJson() => {
        'fontFamily': fontFamily,
        'fontWeight': fontWeight,
        'letterSpacing': letterSpacing,
        'textColor': textColor,
        'textOpacity': textOpacity,
        'furiColor': furiColor,
        'strokeWidth': strokeWidth,
        'strokeColor': strokeColor,
        'shadowLevel': shadowLevel,
        'boxStyle': boxStyle,
        'bgColor': bgColor,
        'bgOpacity': bgOpacity,
        'boxRadius': boxRadius,
        'boxPad': boxPad,
        'boxBorder': boxBorder,
        'boxBorderWidth': boxBorderWidth,
        'boxBorderColor': boxBorderColor,
        'boxBorderOpacity': boxBorderOpacity,
      };

  factory SubStyle.fromJson(Map<String, dynamic>? j, SubStyle fallback) {
    if (j == null) return fallback;
    return SubStyle(
      fontFamily: (j['fontFamily'] as String?) ?? fallback.fontFamily,
      fontWeight: (j['fontWeight'] as num?)?.toInt() ?? fallback.fontWeight,
      letterSpacing: (j['letterSpacing'] as num?)?.toDouble() ?? fallback.letterSpacing,
      textColor: (j['textColor'] as num?)?.toInt() ?? fallback.textColor,
      textOpacity: ((j['textOpacity'] as num?)?.toInt() ?? fallback.textOpacity).clamp(20, 100),
      furiColor: (j['furiColor'] as num?)?.toInt() ?? fallback.furiColor,
      strokeWidth: ((j['strokeWidth'] as num?)?.toDouble() ?? fallback.strokeWidth).clamp(0.0, 4.0),
      strokeColor: (j['strokeColor'] as num?)?.toInt() ?? fallback.strokeColor,
      shadowLevel: ((j['shadowLevel'] as num?)?.toInt() ?? fallback.shadowLevel).clamp(0, 2),
      boxStyle: (j['boxStyle'] as String?) ?? fallback.boxStyle,
      bgColor: (j['bgColor'] as num?)?.toInt() ?? fallback.bgColor,
      bgOpacity: ((j['bgOpacity'] as num?)?.toInt() ?? fallback.bgOpacity).clamp(0, 100),
      boxRadius: ((j['boxRadius'] as num?)?.toDouble() ?? fallback.boxRadius).clamp(0.0, 28.0),
      boxPad: ((j['boxPad'] as num?)?.toDouble() ?? fallback.boxPad).clamp(2.0, 22.0),
      boxBorder: (j['boxBorder'] as bool?) ?? fallback.boxBorder,
      boxBorderWidth: ((j['boxBorderWidth'] as num?)?.toDouble() ?? fallback.boxBorderWidth).clamp(1.0, 3.0),
      boxBorderColor: (j['boxBorderColor'] as num?)?.toInt() ?? fallback.boxBorderColor,
      boxBorderOpacity: ((j['boxBorderOpacity'] as num?)?.toInt() ?? fallback.boxBorderOpacity).clamp(0, 100),
    );
  }
}

class StylePreset {
  final String id;
  final String label;
  final SubStyle jp;
  final SubStyle vi;
  const StylePreset({required this.id, required this.label, required this.jp, required this.vi});
}

const List<StylePreset> kStylePresets = [
  StylePreset(
    id: 'cinema',
    label: '🎬 Rạp chiếu',
    jp: SubStyle(
      fontFamily: 'hiragino',
      fontWeight: 600,
      letterSpacing: 0.2,
      textColor: 0xFFFFFFFF,
      textOpacity: 100,
      furiColor: 0xFFFEF08A,
      strokeWidth: 2.2,
      strokeColor: 0xFF000000,
      shadowLevel: 2,
      boxStyle: 'none',
      bgOpacity: 0,
      boxBorder: false,
    ),
    vi: SubStyle(
      fontFamily: 'hiragino',
      fontWeight: 600,
      textColor: 0xFFFDE047,
      textOpacity: 100,
      strokeWidth: 2.0,
      strokeColor: 0xFF000000,
      shadowLevel: 2,
      boxStyle: 'none',
      bgOpacity: 0,
      boxBorder: false,
    ),
  ),
  StylePreset(
    id: 'glass',
    label: '🌸 Kính mờ Sakura',
    jp: SubStyle(
      fontFamily: 'maru',
      fontWeight: 500,
      letterSpacing: 0.2,
      textColor: 0xFFFFFFFF,
      textOpacity: 100,
      furiColor: 0xFFF9A8D4,
      strokeWidth: 0.8,
      strokeColor: 0xFF000000,
      shadowLevel: 1,
      boxStyle: 'glass',
      bgColor: 0xFF141016,
      bgOpacity: 62,
      boxRadius: 16,
      boxPad: 10,
      boxBorder: true,
      boxBorderWidth: 1,
      boxBorderColor: 0xFFF9A8D4,
      boxBorderOpacity: 44,
    ),
    vi: SubStyle(
      fontFamily: 'maru',
      fontWeight: 500,
      textColor: 0xFFFFE4F1,
      textOpacity: 98,
      strokeWidth: 0.6,
      strokeColor: 0xFF000000,
      shadowLevel: 1,
      boxStyle: 'glass',
      bgColor: 0xFF141016,
      bgOpacity: 56,
      boxRadius: 16,
      boxPad: 8,
      boxBorder: true,
      boxBorderWidth: 1,
      boxBorderColor: 0xFFF9A8D4,
      boxBorderOpacity: 36,
    ),
  ),
  StylePreset(
    id: 'minimal',
    label: '🖤 Tối giản sắc nét',
    jp: SubStyle(
      fontFamily: 'system',
      fontWeight: 500,
      textColor: 0xFFFFFFFF,
      textOpacity: 96,
      furiColor: 0xFFCBD5E1,
      strokeWidth: 0,
      shadowLevel: 0,
      boxStyle: 'dark',
      bgColor: 0xFF0F1115,
      bgOpacity: 74,
      boxRadius: 10,
      boxPad: 8,
      boxBorder: false,
    ),
    vi: SubStyle(
      fontFamily: 'system',
      fontWeight: 400,
      textColor: 0xFFF1F5F9,
      textOpacity: 92,
      strokeWidth: 0,
      shadowLevel: 0,
      boxStyle: 'dark',
      bgColor: 0xFF0F1115,
      bgOpacity: 68,
      boxRadius: 10,
      boxPad: 6,
      boxBorder: false,
    ),
  ),
  StylePreset(
    id: 'jpfilm',
    label: '🎞️ Phim Nhật (Mincho)',
    jp: SubStyle(
      fontFamily: 'mincho',
      fontWeight: 600,
      letterSpacing: 0.8,
      textColor: 0xFFFEF3C7,
      textOpacity: 100,
      furiColor: 0xFFFEF08A,
      strokeWidth: 1.6,
      strokeColor: 0xFF000000,
      shadowLevel: 2,
      boxStyle: 'none',
      bgOpacity: 0,
      boxBorder: false,
    ),
    vi: SubStyle(
      fontFamily: 'mincho',
      fontWeight: 500,
      letterSpacing: 0.3,
      textColor: 0xFFFFFFFF,
      textOpacity: 96,
      strokeWidth: 1.4,
      strokeColor: 0xFF000000,
      shadowLevel: 2,
      boxStyle: 'none',
      bgOpacity: 0,
      boxBorder: false,
    ),
  ),
];

class PlayerPrefs {
  final double jpSize;
  final double viSize;
  final double jpPosX; // 0.05 .. 0.95
  final double jpPosY; // 0.06 .. 0.95
  final double viPosX;
  final double viPosY;
  final bool jpEnabled;
  final bool viEnabled;
  final bool furiganaEnabled;
  final SubStyle jpStyle;
  final SubStyle viStyle;

  const PlayerPrefs({
    this.jpSize = 32.0,
    this.viSize = 22.0,
    this.jpPosX = 0.5,
    this.jpPosY = 0.87,
    this.viPosX = 0.5,
    this.viPosY = 0.74,
    this.jpEnabled = true,
    this.viEnabled = true,
    this.furiganaEnabled = true,
    this.jpStyle = SubStyle.defaultJp,
    this.viStyle = SubStyle.defaultVi,
  });

  PlayerPrefs copyWith({
    double? jpSize,
    double? viSize,
    double? jpPosX,
    double? jpPosY,
    double? viPosX,
    double? viPosY,
    bool? jpEnabled,
    bool? viEnabled,
    bool? furiganaEnabled,
    SubStyle? jpStyle,
    SubStyle? viStyle,
  }) =>
      PlayerPrefs(
        jpSize: jpSize ?? this.jpSize,
        viSize: viSize ?? this.viSize,
        jpPosX: jpPosX ?? this.jpPosX,
        jpPosY: jpPosY ?? this.jpPosY,
        viPosX: viPosX ?? this.viPosX,
        viPosY: viPosY ?? this.viPosY,
        jpEnabled: jpEnabled ?? this.jpEnabled,
        viEnabled: viEnabled ?? this.viEnabled,
        furiganaEnabled: furiganaEnabled ?? this.furiganaEnabled,
        jpStyle: jpStyle ?? this.jpStyle,
        viStyle: viStyle ?? this.viStyle,
      );

  String encode() => jsonEncode({
        'jpSize': jpSize,
        'viSize': viSize,
        'jpPosX': jpPosX,
        'jpPosY': jpPosY,
        'viPosX': viPosX,
        'viPosY': viPosY,
        'jpEnabled': jpEnabled,
        'viEnabled': viEnabled,
        'furiganaEnabled': furiganaEnabled,
        'jpStyle': jpStyle.toJson(),
        'viStyle': viStyle.toJson(),
      });

  factory PlayerPrefs.decode(String? raw) {
    if (raw == null || raw.isEmpty) return const PlayerPrefs();
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return PlayerPrefs(
        jpSize: ((j['jpSize'] as num?)?.toDouble() ?? 32.0).clamp(16.0, 64.0),
        viSize: ((j['viSize'] as num?)?.toDouble() ?? 22.0).clamp(14.0, 52.0),
        jpPosX: ((j['jpPosX'] as num?)?.toDouble() ?? 0.5).clamp(0.05, 0.95),
        jpPosY: ((j['jpPosY'] as num?)?.toDouble() ?? 0.87).clamp(0.06, 0.96),
        viPosX: ((j['viPosX'] as num?)?.toDouble() ?? 0.5).clamp(0.05, 0.95),
        viPosY: ((j['viPosY'] as num?)?.toDouble() ?? 0.74).clamp(0.06, 0.96),
        jpEnabled: (j['jpEnabled'] as bool?) ?? true,
        viEnabled: (j['viEnabled'] as bool?) ?? true,
        furiganaEnabled: (j['furiganaEnabled'] as bool?) ?? true,
        jpStyle: SubStyle.fromJson(j['jpStyle'] as Map<String, dynamic>?, SubStyle.defaultJp),
        viStyle: SubStyle.fromJson(j['viStyle'] as Map<String, dynamic>?, SubStyle.defaultVi),
      );
    } catch (_) {
      return const PlayerPrefs();
    }
  }
}

class SavedWord {
  final String word;
  final String reading;
  final String meaning;
  final String meaningEn;
  final String pos;
  final String jlpt;
  final String topic;
  final String source;
  final String sourceTitle;
  final String contextSentence;
  final bool starred;
  final int mastery;
  final int repetitions;
  final int intervalDays;
  final double easeFactor;
  final String nextReviewAt;
  final String createdDate;
  final String updatedAt;

  const SavedWord({
    required this.word,
    this.reading = '',
    this.meaning = '',
    this.meaningEn = '',
    this.pos = '',
    this.jlpt = '',
    this.topic = 'Khác',
    this.source = 'sakura-player',
    this.sourceTitle = '',
    this.contextSentence = '',
    this.starred = false,
    this.mastery = 0,
    this.repetitions = 0,
    this.intervalDays = 0,
    this.easeFactor = 2.5,
    this.nextReviewAt = '',
    this.createdDate = '',
    this.updatedAt = '',
  });

  SavedWord copyWith({
    bool? starred,
    int? mastery,
    int? repetitions,
    int? intervalDays,
    double? easeFactor,
    String? nextReviewAt,
    String? updatedAt,
  }) =>
      SavedWord(
        word: word,
        reading: reading,
        meaning: meaning,
        meaningEn: meaningEn,
        pos: pos,
        jlpt: jlpt,
        topic: topic,
        source: source,
        sourceTitle: sourceTitle,
        contextSentence: contextSentence,
        starred: starred ?? this.starred,
        mastery: mastery ?? this.mastery,
        repetitions: repetitions ?? this.repetitions,
        intervalDays: intervalDays ?? this.intervalDays,
        easeFactor: easeFactor ?? this.easeFactor,
        nextReviewAt: nextReviewAt ?? this.nextReviewAt,
        createdDate: createdDate,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'word': word,
        'reading': reading,
        'meaning': meaning,
        'meaning_en': meaningEn,
        'pos': pos,
        'jlpt': jlpt,
        'topic': topic,
        'source': source,
        'source_title': sourceTitle,
        'context_sentence': contextSentence,
        'starred': starred ? 1 : 0,
        'mastery': mastery,
        'repetitions': repetitions,
        'interval_days': intervalDays,
        'ease_factor': easeFactor,
        'next_review_at': nextReviewAt,
        'created_date': createdDate,
        'updated_at': updatedAt,
      };

  factory SavedWord.fromJson(Map<String, dynamic> j) => SavedWord(
        word: (j['word'] ?? '').toString(),
        reading: (j['reading'] ?? '').toString(),
        meaning: (j['meaning'] ?? '').toString(),
        meaningEn: (j['meaning_en'] ?? '').toString(),
        pos: (j['pos'] ?? '').toString(),
        jlpt: (j['jlpt'] ?? '').toString(),
        topic: (j['topic'] ?? 'Khác').toString(),
        source: (j['source'] ?? 'sakura-player').toString(),
        sourceTitle: (j['source_title'] ?? '').toString(),
        contextSentence: (j['context_sentence'] ?? '').toString(),
        starred: j['starred'] == true || j['starred'] == 1,
        mastery: (j['mastery'] as num?)?.toInt() ?? 0,
        repetitions: (j['repetitions'] as num?)?.toInt() ?? 0,
        intervalDays: (j['interval_days'] as num?)?.toInt() ?? 0,
        easeFactor: (j['ease_factor'] as num?)?.toDouble() ?? 2.5,
        nextReviewAt: (j['next_review_at'] ?? '').toString(),
        createdDate: (j['created_date'] ?? '').toString(),
        updatedAt: (j['updated_at'] ?? '').toString(),
      );
}
