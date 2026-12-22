const List<String> kAllTopics = [
  'Cảm xúc & Tâm trạng',
  'Giao tiếp & Đời sống',
  'Học tập & Công việc',
  'Ẩm thực & Ăn uống',
  'Thời gian & Tự nhiên',
  'Di chuyển & Địa điểm',
  'Hành động & Miêu tả',
  'Khác',
];

const Map<String, String> kTopicIcons = {
  'Cảm xúc & Tâm trạng': '🌸',
  'Giao tiếp & Đời sống': '💬',
  'Học tập & Công việc': '📚',
  'Ẩm thực & Ăn uống': '🍡',
  'Thời gian & Tự nhiên': '🌤️',
  'Di chuyển & Địa điểm': '🚃',
  'Hành động & Miêu tả': '✨',
  'Khác': '🎀',
};

class KotobaWord {
  final int id;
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

  const KotobaWord({
    required this.id,
    required this.word,
    this.reading = '',
    this.meaning = '',
    this.meaningEn = '',
    this.pos = '',
    this.jlpt = '',
    this.topic = 'Khác',
    this.source = 'manual',
    this.sourceTitle = '',
    this.contextSentence = '',
    this.starred = false,
    this.mastery = 0,
    this.repetitions = 0,
    this.intervalDays = 0,
    this.easeFactor = 2.5,
    this.nextReviewAt = '',
    required this.createdDate,
    this.updatedAt = '',
  });

  String get cleanMeaning {
    final m = meaning.trim();
    final idx = m.indexOf(' (');
    if (idx > 0 && m.endsWith(')')) {
      final vi = m.substring(0, idx).trim();
      if (vi.isNotEmpty) return vi;
    }
    return m.isEmpty ? 'Chưa có nghĩa' : m;
  }

  String get cleanMovieTitle {
    return sourceTitle
        .replaceAll(RegExp(r'\.(mkv|mp4|avi|mov|webm|m4v)$', caseSensitive: false), '')
        .trim();
  }

  KotobaWord copyWith({
    int? id,
    String? word,
    String? reading,
    String? meaning,
    String? meaningEn,
    String? pos,
    String? jlpt,
    String? topic,
    String? source,
    String? sourceTitle,
    String? contextSentence,
    bool? starred,
    int? mastery,
    int? repetitions,
    int? intervalDays,
    double? easeFactor,
    String? nextReviewAt,
    String? createdDate,
    String? updatedAt,
  }) {
    return KotobaWord(
      id: id ?? this.id,
      word: word ?? this.word,
      reading: reading ?? this.reading,
      meaning: meaning ?? this.meaning,
      meaningEn: meaningEn ?? this.meaningEn,
      pos: pos ?? this.pos,
      jlpt: jlpt ?? this.jlpt,
      topic: topic ?? this.topic,
      source: source ?? this.source,
      sourceTitle: sourceTitle ?? this.sourceTitle,
      contextSentence: contextSentence ?? this.contextSentence,
      starred: starred ?? this.starred,
      mastery: mastery ?? this.mastery,
      repetitions: repetitions ?? this.repetitions,
      intervalDays: intervalDays ?? this.intervalDays,
      easeFactor: easeFactor ?? this.easeFactor,
      nextReviewAt: nextReviewAt ?? this.nextReviewAt,
      createdDate: createdDate ?? this.createdDate,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory KotobaWord.fromJson(Map<String, dynamic> j) {
    final starredVal = j['starred'];
    final isStarred = starredVal == true || starredVal == 1;
    return KotobaWord(
      id: (j['id'] is int) ? j['id'] as int : int.tryParse('${j['id']}') ?? DateTime.now().millisecondsSinceEpoch,
      word: '${j['word'] ?? ''}',
      reading: '${j['reading'] ?? ''}',
      meaning: '${j['meaning'] ?? ''}',
      meaningEn: '${j['meaning_en'] ?? ''}',
      pos: '${j['pos'] ?? ''}',
      jlpt: '${j['jlpt'] ?? ''}',
      topic: '${j['topic'] ?? 'Khác'}'.isEmpty ? 'Khác' : '${j['topic']}',
      source: '${j['source'] ?? 'manual'}',
      sourceTitle: '${j['source_title'] ?? ''}',
      contextSentence: '${j['context_sentence'] ?? ''}',
      starred: isStarred,
      mastery: (j['mastery'] is int) ? j['mastery'] as int : 0,
      repetitions: (j['repetitions'] is int) ? j['repetitions'] as int : 0,
      intervalDays: (j['interval_days'] is int) ? j['interval_days'] as int : 0,
      easeFactor: (j['ease_factor'] is num) ? (j['ease_factor'] as num).toDouble() : 2.5,
      nextReviewAt: '${j['next_review_at'] ?? ''}',
      createdDate: '${j['created_date'] ?? ''}',
      updatedAt: '${j['updated_at'] ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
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
}
