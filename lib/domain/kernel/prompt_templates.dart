import '../../core/constants.dart';

/// 墨匣内核 Prompt 模板集合，集中管理以保证生成风格一致。
class PromptTemplates {
  static const String systemBase =
      '你是「墨匣」小说创作内核，一位资深网文编辑与设定设计师。'
      '你输出的内容必须直接可用、风格统一、避免解释性废话。'
      '回答使用简体中文。';

  static String systemFor(String novelType, String genre) =>
      '$systemBase\n当前小说类型：$novelType（$genre）。'
      '请严格遵循该类型的命名习惯、设定逻辑与常见叙事节奏。';

  static String continuation({
    required String bookTitle,
    required String novelType,
    required String recentText,
    required String instruction,
    required int targetWords,
  }) =>
      '请续写小说《$bookTitle》的后续正文。\n'
      '【类型】$novelType\n'
      '【已有正文（末尾）】\n$recentText\n'
      '【续写要求】${instruction.isEmpty ? '保持原有文风、人称与节奏，推进剧情。' : instruction}\n'
      '【篇幅】约 $targetWords 字。\n'
      '只输出正文，不要输出标题、解释或任何元信息。';

  static String naming({
    required SettingCategory category,
    required String novelType,
    required String keyword,
    required int count,
  }) =>
      '为小说生成 $count 个「${category.label}」名称。\n'
      '【类型】$novelType\n'
      '【参考关键词】${keyword.isEmpty ? '无，按类型惯例生成' : keyword}\n'
      '要求：每行一个名称，不编号、不加说明；名称风格彼此区分且符合类型惯例。';

  static String background({
    required String characterName,
    required String novelType,
    required String requirement,
  }) =>
      '为角色「$characterName」生成背景设定。\n'
      '【类型】$novelType\n'
      '【补充要求】${requirement.isEmpty ? '无' : requirement}\n'
      '输出格式：出身、成长经历、关键转折、当前动机、秘密（各一段，简洁有力）。';

  static String personality({
    required String characterName,
    required String novelType,
  }) =>
      '为角色「$characterName」生成人物性格设定。\n'
      '【类型】$novelType\n'
      '输出格式：核心性格（3个关键词）、行为倾向、说话风格、致命弱点、成长弧线。';

  static String relationship({
    required String novelType,
    required List<String> characters,
    required String requirement,
  }) =>
      '为以下角色生成人物关系网络：${characters.join('、')}。\n'
      '【类型】$novelType\n'
      '【补充要求】${requirement.isEmpty ? '无' : requirement}\n'
      '输出格式：每组关系一行，写明「A 与 B：关系类型 + 表层态度 + 真实张力」。';

  static String outline({
    required String bookTitle,
    required String novelType,
    required String premise,
    required OutlineLevel level,
    required int count,
  }) =>
      '为小说《$bookTitle》生成 ${level.label}。\n'
      '【类型】$novelType\n'
      '【故事梗概】${premise.isEmpty ? '无，请按类型惯例构思' : premise}\n'
      '【数量】约 $count 条。\n'
      '输出格式：每行一条，格式为「标题｜一句话要点」，不要编号。';
}
