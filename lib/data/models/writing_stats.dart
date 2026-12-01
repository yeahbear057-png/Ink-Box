/// 单本书的写作统计。
class BookStat {
  final int chapters;
  final int words;
  final DateTime? lastUpdated;

  const BookStat({this.chapters = 0, this.words = 0, this.lastUpdated});

  bool get hasContent => words > 0;
}

/// 全局写作统计（今日码字 / 连续创作 / 累计字数）。
class WritingStats {
  final int books;
  final int chapters;
  final int totalWords;
  final int todayWords;
  final int streakDays;

  const WritingStats({
    this.books = 0,
    this.chapters = 0,
    this.totalWords = 0,
    this.todayWords = 0,
    this.streakDays = 0,
  });

  static const WritingStats empty = WritingStats();
}
