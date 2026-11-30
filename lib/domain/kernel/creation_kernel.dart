import '../../core/constants.dart';
import '../../data/models/book.dart';
import 'novel_types.dart';
import 'prompt_templates.dart';

/// 自研墨匣内核：把书籍上下文与小说类型转换为结构化 AI 指令。
class CreationKernel {
  final Book book;
  final NovelType novelType;

  CreationKernel(this.book, {NovelType? type})
      : novelType = type ?? NovelTypeLibrary.guess(book.genre);

  String get systemPrompt => PromptTemplates.systemFor(novelType.name, book.genre);

  String continuationPrompt({
    required String recentText,
    String instruction = '',
    int targetWords = 800,
  }) =>
      PromptTemplates.continuation(
        bookTitle: book.title,
        novelType: novelType.name,
        recentText: recentText,
        instruction: instruction,
        targetWords: targetWords,
      );

  String namingPrompt({
    required SettingCategory category,
    String keyword = '',
    int count = 10,
  }) =>
      PromptTemplates.naming(
        category: category,
        novelType: novelType.name,
        keyword: keyword,
        count: count,
      );

  String backgroundPrompt(String characterName, {String requirement = ''}) =>
      PromptTemplates.background(
        characterName: characterName,
        novelType: novelType.name,
        requirement: requirement,
      );

  String personalityPrompt(String characterName) =>
      PromptTemplates.personality(
        characterName: characterName,
        novelType: novelType.name,
      );

  String relationshipPrompt(List<String> characters, {String requirement = ''}) =>
      PromptTemplates.relationship(
        novelType: novelType.name,
        characters: characters,
        requirement: requirement,
      );

  String outlinePrompt({
    required String premise,
    required OutlineLevel level,
    int count = 8,
  }) =>
      PromptTemplates.outline(
        bookTitle: book.title,
        novelType: novelType.name,
        premise: premise,
        level: level,
        count: count,
      );

  /// 从 AI 输出中逐行提取有效条目（兼容编号、破折号等前缀）。
  static List<String> parseLines(String text) {
    return text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .map((line) => line.replaceFirst(RegExp(r'^\s*(?:\d+[.、)]|[-•*])\s*'), ''))
        .where((line) => line.isNotEmpty)
        .toList();
  }

  /// 从「标题｜要点」格式中拆分大纲条目。
  static List<(String, String)> parseOutlineLines(String text) {
    return parseLines(text).map((line) {
      final parts = line.split(RegExp(r'[｜|：:]'));
      if (parts.length < 2) return (line, '');
      return (parts.first.trim(), parts.sublist(1).join(' ').trim());
    }).toList();
  }
}
