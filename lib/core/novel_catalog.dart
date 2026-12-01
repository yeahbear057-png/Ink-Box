/// 小说类型与标签库：类型用于驱动内核命名与设定，标签用于书架检索与推荐。
///
/// 类型名称与 [NovelTypeLibrary] 保持同名，便于 `NovelTypeLibrary.guess` 命中；
/// 标签体系参照主流网文平台（起点）的分类习惯，按题材、人物、风格、剧情分组。
class NovelCatalog {
  const NovelCatalog._();

  /// 可选小说类型（下拉框）。
  static const List<String> genres = [
    '玄幻',
    '仙侠',
    '都市',
    '科幻',
    '奇幻',
    '武侠',
    '历史',
    '军事',
    '游戏竞技',
    '悬疑',
    '言情',
    '现实',
    '轻小说',
    '短篇',
    '其他',
  ];

  /// 类型说明，用于下拉项副标题。
  static const Map<String, String> genreHints = {
    '玄幻': '异世大陆 · 修炼突破 · 宗门争霸',
    '仙侠': '修真求道 · 飞升成仙 · 门派恩怨',
    '都市': '现代都市 · 职场商战 · 异能',
    '科幻': '未来科技 · 星际文明 · 末世',
    '奇幻': '魔法世界 · 种族共存 · 史诗冒险',
    '武侠': '江湖恩怨 · 快意恩仇 · 家国大义',
    '历史': '历史架空 · 朝堂权谋 · 群像',
    '军事': '战争谋略 · 军旅生涯 · 家国情怀',
    '游戏竞技': '虚拟网游 · 电竞比赛 · 系统流',
    '悬疑': '推理破案 · 心理博弈 · 反转',
    '言情': '情感关系 · 人物成长 · 细腻心理',
    '现实': '现实题材 · 小人物 · 时代切片',
    '轻小说': '轻松日常 · 二次元 · 幻想设定',
    '短篇': '单点爆发 · 完整闭环 · 精悍',
    '其他': '未归类或跨类型',
  };

  /// 标签分组。单个标签上限 [maxTags]。
  static const List<NovelTagGroup> tagGroups = [
    NovelTagGroup('题材流派', [
      '东方玄幻',
      '异世大陆',
      '王朝争霸',
      '高武世界',
      '修真文明',
      '现代修真',
      '洪荒封神',
      '都市异能',
      '灵气复苏',
      '末世危机',
      '无限流',
      '诸天万界',
      '系统流',
      '签到流',
      '直播流',
      '规则怪谈',
      '克苏鲁',
      '赛博朋克',
      '蒸汽朋克',
      '星际文明',
      '机甲',
      '御兽',
      '国运',
      '快穿',
      '穿书',
      '重生',
      '穿越',
      '网游',
      '电竞',
      '娱乐圈',
      '盗墓',
      '探案',
      '商战',
      '校园',
      '职场',
      '种田',
      '经营',
      '美食',
      '医术',
      '兵王',
      '赘婿',
      '战神',
      '神豪',
    ]),
    NovelTagGroup('人物设定', [
      '天才流',
      '废柴流',
      '扮猪吃虎',
      '无敌流',
      '稳健流',
      '苟道流',
      '腹黑',
      '热血',
      '冷静理智',
      '沙雕搞笑',
      '群像',
      '单女主',
      '双男主',
      '无CP',
      '后宫',
      '女强',
      '男主视角',
      '女主视角',
      '双视角',
      '少年成长',
      '反派主角',
      '老六',
    ]),
    NovelTagGroup('风格情绪', [
      '轻松',
      '搞笑',
      '热血',
      '暗黑',
      '治愈',
      '虐心',
      '爽文',
      '慢热',
      '悬疑烧脑',
      '催泪',
      '日常',
      '硬核',
      '史诗',
      '甜宠',
      '破镜重圆',
      '追妻火葬场',
      '意难平',
      '群像史诗',
    ]),
    NovelTagGroup('剧情元素', [
      '升级流',
      '打脸',
      '复仇',
      '争霸',
      '冒险',
      '学院',
      '宗门',
      '国战',
      '末世求生',
      '星际战争',
      '时间循环',
      '悬疑推理',
      '无限恐怖',
      '双强',
      '救赎',
      '逆袭',
      '权谋',
      '朝堂',
      '江湖',
      '炼丹',
      '炼器',
      '召唤',
      '契约',
      '位面',
      '平行世界',
      '科幻设定',
      '金手指',
    ]),
  ];

  /// 单本书最多可选标签数。
  static const int maxTags = 6;

  static List<String> get allTags =>
      tagGroups.expand((g) => g.tags).toList(growable: false);

  /// 按关键词过滤，返回命中的标签分组（保持分组顺序）。
  static List<NovelTagGroup> search(String keyword) {
    final q = keyword.trim();
    if (q.isEmpty) return tagGroups;
    return tagGroups
        .map((g) => NovelTagGroup(
              g.title,
              g.tags.where((t) => t.contains(q)).toList(growable: false),
            ))
        .where((g) => g.tags.isNotEmpty)
        .toList(growable: false);
  }
}

class NovelTagGroup {
  final String title;
  final List<String> tags;
  const NovelTagGroup(this.title, this.tags);
}
