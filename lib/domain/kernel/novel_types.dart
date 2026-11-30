import '../../core/constants.dart';

/// 小说类型定义：驱动命名风格、设定范畴与大纲模板。
class NovelType {
  final String id;
  final String name;
  final String description;
  final List<String> namingStyles;
  final List<SettingCategory> settingCategories;
  final String outlineTemplate;

  const NovelType({
    required this.id,
    required this.name,
    required this.description,
    required this.namingStyles,
    required this.settingCategories,
    required this.outlineTemplate,
  });
}

/// 内置小说类型库，可在设置中扩展。
class NovelTypeLibrary {
  static const List<NovelType> builtin = [
    NovelType(
      id: 'xuanhuan',
      name: '玄幻',
      description: '异世大陆、修炼突破、宗门纷争',
      namingStyles: ['古风二字/三字名', '宗门称号 + 排行', '地名取山川星象'],
      settingCategories: [
        SettingCategory.characterName,
        SettingCategory.characterBackground,
        SettingCategory.characterPersonality,
        SettingCategory.characterRelationship,
        SettingCategory.placeName,
        SettingCategory.faction,
        SettingCategory.skill,
        SettingCategory.elixir,
        SettingCategory.weapon,
      ],
      outlineTemplate: '修炼体系 → 宗门格局 → 主线奇遇 → 境界突破节点 → 最终决战',
    ),
    NovelType(
      id: 'xianxia',
      name: '仙侠',
      description: '修真求道、飞升成仙、门派恩怨',
      namingStyles: ['道号 + 法号', '清雅意象字词', '洞天福地命名'],
      settingCategories: [
        SettingCategory.characterName,
        SettingCategory.characterBackground,
        SettingCategory.characterPersonality,
        SettingCategory.characterRelationship,
        SettingCategory.placeName,
        SettingCategory.faction,
        SettingCategory.skill,
        SettingCategory.elixir,
        SettingCategory.weapon,
      ],
      outlineTemplate: '修真境界 → 宗门层级 → 机缘争夺 → 心魔劫 → 飞升',
    ),
    NovelType(
      id: 'urban',
      name: '都市',
      description: '现代都市、职场商战、情感生活',
      namingStyles: ['现代真实姓名', '职业 + 身份标签', '地标街区命名'],
      settingCategories: [
        SettingCategory.characterName,
        SettingCategory.characterBackground,
        SettingCategory.characterPersonality,
        SettingCategory.characterRelationship,
        SettingCategory.placeName,
        SettingCategory.faction,
      ],
      outlineTemplate: '人物身份 → 职场/商圈格局 → 冲突事件 → 情感线 → 事业巅峰',
    ),
    NovelType(
      id: 'scifi',
      name: '科幻',
      description: '未来科技、星际文明、人工智能',
      namingStyles: ['编号 + 代号', '音译科技名词', '星系编号命名'],
      settingCategories: [
        SettingCategory.characterName,
        SettingCategory.characterBackground,
        SettingCategory.characterPersonality,
        SettingCategory.characterRelationship,
        SettingCategory.placeName,
        SettingCategory.faction,
        SettingCategory.weapon,
        SettingCategory.skill,
      ],
      outlineTemplate: '科技设定 → 社会形态 → 主角任务 → 文明冲突 → 终极命题',
    ),
    NovelType(
      id: 'history',
      name: '历史',
      description: '历史架空、朝堂权谋、群像史诗',
      namingStyles: ['符合时代姓名', '官职 + 封号', '古地名'],
      settingCategories: [
        SettingCategory.characterName,
        SettingCategory.characterBackground,
        SettingCategory.characterPersonality,
        SettingCategory.characterRelationship,
        SettingCategory.placeName,
        SettingCategory.faction,
        SettingCategory.weapon,
      ],
      outlineTemplate: '时代背景 → 势力分布 → 关键人物 → 重大事件 → 历史走向改写',
    ),
    NovelType(
      id: 'mystery',
      name: '悬疑',
      description: '推理破案、心理博弈、反转真相',
      namingStyles: ['平实姓名', '职业身份标签', '案件代号'],
      settingCategories: [
        SettingCategory.characterName,
        SettingCategory.characterBackground,
        SettingCategory.characterPersonality,
        SettingCategory.characterRelationship,
        SettingCategory.placeName,
      ],
      outlineTemplate: '案件引入 → 线索链 → 嫌疑人矩阵 → 误导与反转 → 真相揭晓',
    ),
    NovelType(
      id: 'romance',
      name: '言情',
      description: '情感关系、人物成长、细腻心理',
      namingStyles: ['柔美二字名', '昵称 + 身份', '诗意场景命名'],
      settingCategories: [
        SettingCategory.characterName,
        SettingCategory.characterBackground,
        SettingCategory.characterPersonality,
        SettingCategory.characterRelationship,
        SettingCategory.placeName,
      ],
      outlineTemplate: '人物相遇 → 关系推进 → 情感危机 → 抉择 → 结局走向',
    ),
    NovelType(
      id: 'fantasy',
      name: '奇幻',
      description: '魔法世界、种族共存、史诗冒险',
      namingStyles: ['音译奇幻名', '种族 + 称号', '古语音译地名'],
      settingCategories: [
        SettingCategory.characterName,
        SettingCategory.characterBackground,
        SettingCategory.characterPersonality,
        SettingCategory.characterRelationship,
        SettingCategory.placeName,
        SettingCategory.faction,
        SettingCategory.skill,
        SettingCategory.weapon,
      ],
      outlineTemplate: '世界设定 → 种族关系 → 冒险组队 → 主线任务 → 最终决战',
    ),
    NovelType(
      id: 'military',
      name: '军事',
      description: '战争谋略、军旅生涯、家国情怀',
      namingStyles: ['军衔 + 姓名', '部队代号', '战略要地'],
      settingCategories: [
        SettingCategory.characterName,
        SettingCategory.characterBackground,
        SettingCategory.characterPersonality,
        SettingCategory.characterRelationship,
        SettingCategory.placeName,
        SettingCategory.faction,
        SettingCategory.weapon,
      ],
      outlineTemplate: '战争背景 → 阵营对比 → 关键战役 → 战术博弈 → 结局',
    ),
    NovelType(
      id: 'game',
      name: '游戏竞技',
      description: '虚拟游戏、电竞比赛、系统流',
      namingStyles: ['游戏 ID', '职业 + 昵称', '副本/公会命名'],
      settingCategories: [
        SettingCategory.characterName,
        SettingCategory.characterBackground,
        SettingCategory.characterPersonality,
        SettingCategory.characterRelationship,
        SettingCategory.faction,
        SettingCategory.skill,
        SettingCategory.weapon,
      ],
      outlineTemplate: '游戏系统 → 职业体系 → 新手期 → 关键赛事 → 巅峰对决',
    ),
  ];

  static NovelType byId(String? id) {
    for (final type in builtin) {
      if (type.id == id) return type;
    }
    return builtin.first;
  }

  /// 根据书籍的 genre 字段智能匹配类型。
  static NovelType guess(String genre) {
    for (final type in builtin) {
      if (genre.contains(type.name)) return type;
    }
    return builtin.first;
  }
}
