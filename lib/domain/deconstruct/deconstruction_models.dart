/// 拆书结果的数据模型：可直接序列化为 JSON 归档，也可还原为大纲树导出 Xmind。
library;

String _s(dynamic v) => v == null ? '' : v.toString().trim();

int _i(dynamic v, int fallback) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(_s(v)) ?? fallback;
}

List<String> _strList(dynamic v) {
  if (v == null) return const [];
  if (v is List) {
    return v.map(_s).where((e) => e.isNotEmpty).toList(growable: false);
  }
  final text = _s(v);
  if (text.isEmpty) return const [];
  return text
      .split(RegExp(r'[\n；;]+'))
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList(growable: false);
}

List<Map<String, dynamic>> _mapList(dynamic v) {
  if (v is List) {
    return v
        .whereType<Map>()
        .map((e) => e.map((k, val) => MapEntry(k.toString(), val)))
        .toList(growable: false);
  }
  return const [];
}

/// 人物档案。
class DcCharacter {
  final String name;
  final String role; // 主角 / 反派 / 配角 / 龙套
  final String identity;
  final String personality;
  final String background;
  final String arc;
  final String motivation;
  final List<String> relations;
  final String firstAppear;
  final String ending;

  const DcCharacter({
    required this.name,
    this.role = '',
    this.identity = '',
    this.personality = '',
    this.background = '',
    this.arc = '',
    this.motivation = '',
    this.relations = const [],
    this.firstAppear = '',
    this.ending = '',
  });

  factory DcCharacter.fromMap(Map<String, dynamic> m) => DcCharacter(
        name: _s(m['name']),
        role: _s(m['role']),
        identity: _s(m['identity']),
        personality: _s(m['personality']),
        background: _s(m['background']),
        arc: _s(m['arc'] ?? m['experience']),
        motivation: _s(m['motivation']),
        relations: _strList(m['relations']),
        firstAppear: _s(m['firstAppear']),
        ending: _s(m['ending']),
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'role': role,
        'identity': identity,
        'personality': personality,
        'background': background,
        'arc': arc,
        'motivation': motivation,
        'relations': relations,
        'firstAppear': firstAppear,
        'ending': ending,
      };
}

/// 情节线程：主线阶段或暗线。
class DcThread {
  final String title;
  final String summary;
  final String kind;

  const DcThread({required this.title, this.summary = '', this.kind = ''});

  factory DcThread.fromMap(Map<String, dynamic> m) => DcThread(
        title: _s(m['title'] ?? m['stage'] ?? m['name']),
        summary: _s(m['summary'] ?? m['detail']),
        kind: _s(m['kind'] ?? m['stage']),
      );

  Map<String, dynamic> toMap() => {'title': title, 'summary': summary, 'kind': kind};
}

/// 时间线事件。
class DcEvent {
  final int order;
  final String when;
  final String event;
  final String cause;
  final String effect;

  const DcEvent({
    this.order = 0,
    this.when = '',
    this.event = '',
    this.cause = '',
    this.effect = '',
  });

  factory DcEvent.fromMap(Map<String, dynamic> m) => DcEvent(
        order: _i(m['order'], 0),
        when: _s(m['when']),
        event: _s(m['event']),
        cause: _s(m['cause']),
        effect: _s(m['effect']),
      );

  Map<String, dynamic> toMap() =>
      {'order': order, 'when': when, 'event': event, 'cause': cause, 'effect': effect};
}

/// 世界观设定条目。
class DcSetting {
  final String category;
  final String name;
  final String detail;

  const DcSetting({required this.category, required this.name, this.detail = ''});

  factory DcSetting.fromMap(Map<String, dynamic> m) => DcSetting(
        category: _s(m['category']),
        name: _s(m['name']),
        detail: _s(m['detail']),
      );

  Map<String, dynamic> toMap() => {'category': category, 'name': name, 'detail': detail};
}

/// 章节节拍。
class DcBeat {
  final String title;
  final String summary;

  const DcBeat({required this.title, this.summary = ''});

  factory DcBeat.fromMap(Map<String, dynamic> m) => DcBeat(
        title: _s(m['title']),
        summary: _s(m['summary']),
      );

  Map<String, dynamic> toMap() => {'title': title, 'summary': summary};
}

/// 分卷 / 阶段性大纲。
class DcArc {
  final String title;
  final String summary;
  final List<DcBeat> beats;

  const DcArc({required this.title, this.summary = '', this.beats = const []});

  factory DcArc.fromMap(Map<String, dynamic> m) => DcArc(
        title: _s(m['title']),
        summary: _s(m['summary']),
        beats: _mapList(m['beats']).map(DcBeat.fromMap).toList(growable: false),
      );

  Map<String, dynamic> toMap() => {
        'title': title,
        'summary': summary,
        'beats': beats.map((b) => b.toMap()).toList(),
      };
}

/// 伏笔与回收。
class DcForeshadow {
  final String setup;
  final String payoff;
  final String status;

  const DcForeshadow({required this.setup, this.payoff = '', this.status = ''});

  factory DcForeshadow.fromMap(Map<String, dynamic> m) => DcForeshadow(
        setup: _s(m['setup']),
        payoff: _s(m['payoff']),
        status: _s(m['status']),
      );

  Map<String, dynamic> toMap() => {'setup': setup, 'payoff': payoff, 'status': status};
}

/// 一本书的完整拆解结果。
class DeconstructionResult {
  final String id;
  final String title;
  final String sourceName;
  final String genre;
  final String oneLiner;
  final String tone;
  final String pov;
  final String style;
  final String audience;
  final List<String> sellingPoints;
  final List<String> themes;
  final List<String> hooks;
  final List<String> risks;
  final List<DcCharacter> characters;
  final List<DcThread> mainPlot;
  final List<DcThread> subThreads;
  final List<DcEvent> timeline;
  final List<DcSetting> settings;
  final List<DcArc> arcs;
  final List<DcForeshadow> foreshadows;
  final int sourceChars;
  final DateTime createdAt;

  const DeconstructionResult({
    required this.id,
    required this.title,
    this.sourceName = '',
    this.genre = '',
    this.oneLiner = '',
    this.tone = '',
    this.pov = '',
    this.style = '',
    this.audience = '',
    this.sellingPoints = const [],
    this.themes = const [],
    this.hooks = const [],
    this.risks = const [],
    this.characters = const [],
    this.mainPlot = const [],
    this.subThreads = const [],
    this.timeline = const [],
    this.settings = const [],
    this.arcs = const [],
    this.foreshadows = const [],
    this.sourceChars = 0,
    required this.createdAt,
  });

  bool get isEmpty => characters.isEmpty && mainPlot.isEmpty && timeline.isEmpty;

  /// 从模型返回的 JSON 构造；字段缺失时降级为空，避免整个流程失败。
  factory DeconstructionResult.fromAiJson(
    Map<String, dynamic> json, {
    required String id,
    required String sourceName,
    required int sourceChars,
    DateTime? createdAt,
  }) {
    final title = _s(json['title']);
    return DeconstructionResult(
      id: id,
      title: title.isEmpty ? sourceName : title,
      sourceName: sourceName,
      genre: _s(json['genre']),
      oneLiner: _s(json['oneLiner']),
      tone: _s(json['tone']),
      pov: _s(json['pov']),
      style: _s(json['style']),
      audience: _s(json['audience']),
      sellingPoints: _strList(json['sellingPoints']),
      themes: _strList(json['themes']),
      hooks: _strList(json['hooks']),
      risks: _strList(json['risks']),
      characters: _mapList(json['characters'])
          .map(DcCharacter.fromMap)
          .where((c) => c.name.isNotEmpty)
          .toList(growable: false),
      mainPlot: _mapList(json['mainPlot'])
          .map(DcThread.fromMap)
          .where((t) => t.title.isNotEmpty || t.summary.isNotEmpty)
          .toList(growable: false),
      subThreads: _mapList(json['subThreads'])
          .map(DcThread.fromMap)
          .where((t) => t.title.isNotEmpty || t.summary.isNotEmpty)
          .toList(growable: false),
      timeline: _mapList(json['timeline'])
          .map(DcEvent.fromMap)
          .where((e) => e.event.isNotEmpty)
          .toList(growable: false),
      settings: _mapList(json['settings'])
          .map(DcSetting.fromMap)
          .where((s) => s.name.isNotEmpty)
          .toList(growable: false),
      arcs: _mapList(json['arcs'])
          .map(DcArc.fromMap)
          .where((a) => a.title.isNotEmpty)
          .toList(growable: false),
      foreshadows: _mapList(json['foreshadows'])
          .map(DcForeshadow.fromMap)
          .where((f) => f.setup.isNotEmpty)
          .toList(growable: false),
      sourceChars: sourceChars,
      createdAt: createdAt ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'sourceName': sourceName,
        'genre': genre,
        'oneLiner': oneLiner,
        'tone': tone,
        'pov': pov,
        'style': style,
        'audience': audience,
        'sellingPoints': sellingPoints,
        'themes': themes,
        'hooks': hooks,
        'risks': risks,
        'characters': characters.map((c) => c.toMap()).toList(),
        'mainPlot': mainPlot.map((t) => t.toMap()).toList(),
        'subThreads': subThreads.map((t) => t.toMap()).toList(),
        'timeline': timeline.map((e) => e.toMap()).toList(),
        'settings': settings.map((s) => s.toMap()).toList(),
        'arcs': arcs.map((a) => a.toMap()).toList(),
        'foreshadows': foreshadows.map((f) => f.toMap()).toList(),
        'sourceChars': sourceChars,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  factory DeconstructionResult.fromMap(Map<String, dynamic> m) => DeconstructionResult(
        id: _s(m['id']),
        title: _s(m['title']),
        sourceName: _s(m['sourceName']),
        genre: _s(m['genre']),
        oneLiner: _s(m['oneLiner']),
        tone: _s(m['tone']),
        pov: _s(m['pov']),
        style: _s(m['style']),
        audience: _s(m['audience']),
        sellingPoints: _strList(m['sellingPoints']),
        themes: _strList(m['themes']),
        hooks: _strList(m['hooks']),
        risks: _strList(m['risks']),
        characters: _mapList(m['characters']).map(DcCharacter.fromMap).toList(growable: false),
        mainPlot: _mapList(m['mainPlot']).map(DcThread.fromMap).toList(growable: false),
        subThreads: _mapList(m['subThreads']).map(DcThread.fromMap).toList(growable: false),
        timeline: _mapList(m['timeline']).map(DcEvent.fromMap).toList(growable: false),
        settings: _mapList(m['settings']).map(DcSetting.fromMap).toList(growable: false),
        arcs: _mapList(m['arcs']).map(DcArc.fromMap).toList(growable: false),
        foreshadows:
            _mapList(m['foreshadows']).map(DcForeshadow.fromMap).toList(growable: false),
        sourceChars: _i(m['sourceChars'], 0),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          _i(m['createdAt'], DateTime.now().millisecondsSinceEpoch),
        ),
      );
}
