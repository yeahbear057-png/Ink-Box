import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/data/models/book.dart';
import 'package:moxiap/domain/deconstruct/deconstruction_models.dart';
import 'package:moxiap/features/deconstruct/deconstruction_exporter.dart';

Map<String, dynamic> _sampleJson() => {
      'title': '长夜行',
      'genre': '东方玄幻',
      'oneLiner': '边城少年为寻失踪的师父踏入修行界，却发现自己是被安排好的祭品。',
      'tone': '阴郁热血',
      'pov': '第三人称限知',
      'style': '短句为主，对白占比高，战斗描写偏写意。',
      'audience': '偏好成长流与反套路的男频读者',
      'sellingPoints': ['师徒情', '反套路献祭设定'],
      'themes': ['命运与选择'],
      'characters': [
        {
          'name': '沈砚',
          'role': '主角',
          'identity': '边城铁匠之子',
          'personality': '执拗、记仇、护短',
          'background': '幼年失怙，由师父养大',
          'arc': '边城少年 → 宗门弃徒 → 破局者',
          'motivation': '找回师父，活下去',
          'relations': ['与师父：表面疏离，实则依赖'],
          'firstAppear': '第一章',
          'ending': '原文未明确',
        }
      ],
      'mainPlot': [
        {'stage': '开端', 'title': '边城惊变', 'summary': '师父失踪，沈砚被迫离城。'}
      ],
      'subThreads': [
        {'kind': '身世线', 'title': '祭品血脉', 'summary': '每卷透露一层。'}
      ],
      'timeline': [
        {'order': 1, 'when': '第一章', 'event': '师父失踪', 'cause': '被宗门带走', 'effect': '主角下山'}
      ],
      'settings': [
        {'category': '力量体系', 'name': '照夜境', 'detail': '以灯火为引的修行法门。'}
      ],
      'arcs': [
        {
          'title': '第一卷 边城',
          'summary': '交代处境与动机',
          'beats': [
            {'title': '铁匠铺', 'summary': '日常被打破'}
          ]
        }
      ],
      'foreshadows': [
        {'setup': '师父留下的半枚铜钱', 'payoff': '第二卷开启秘境', 'status': '已回收'}
      ],
      'hooks': ['每章结尾抛出一个未解之谜'],
      'risks': ['中段升级节奏偏慢'],
    };

void main() {
  test('拆解结果可从模型 JSON 还原并保持字段', () {
    final result = DeconstructionResult.fromAiJson(
      _sampleJson(),
      id: 'test-id',
      sourceName: '长夜行.txt',
      sourceChars: 123456,
    );

    expect(result.title, '长夜行');
    expect(result.characters.single.name, '沈砚');
    expect(result.characters.single.relations.single, contains('师父'));
    expect(result.mainPlot.single.kind, '开端');
    expect(result.timeline.single.event, '师父失踪');
    expect(result.arcs.single.beats.single.title, '铁匠铺');
    expect(result.isEmpty, isFalse);

    final roundTrip = DeconstructionResult.fromMap(result.toMap());
    expect(roundTrip.characters.single.personality, result.characters.single.personality);
    expect(roundTrip.sourceChars, 123456);
  });

  test('缺字段时降级为空而不是抛异常', () {
    final result = DeconstructionResult.fromAiJson(
      {'title': '残缺结果'},
      id: 'x',
      sourceName: 'x.txt',
      sourceChars: 100,
    );
    expect(result.title, '残缺结果');
    expect(result.characters, isEmpty);
    expect(result.mainPlot, isEmpty);
    expect(result.isEmpty, isTrue);
  });

  test('Markdown 导出包含全部主要章节', () {
    final result = DeconstructionResult.fromAiJson(
      _sampleJson(),
      id: 'md',
      sourceName: '长夜行.txt',
      sourceChars: 1000,
    );
    final md = DeconstructionExporter.buildMarkdown(result);
    for (final heading in ['作品概览', '人物图谱', '故事主线', '暗线', '时间线', '世界观设定', '分卷大纲', '伏笔与钩子', '风险与建议']) {
      expect(md.contains(heading), isTrue, reason: '缺少章节：$heading');
    }
    expect(md.contains('沈砚'), isTrue);
  });

  test('OPML 导出结构闭合且转义尖括号', () {
    final result = DeconstructionResult.fromAiJson(
      {..._sampleJson(), 'title': '长夜<行>'},
      id: 'opml',
      sourceName: 'a.txt',
      sourceChars: 1000,
    );
    final opml = DeconstructionExporter.buildOpml(result);
    expect(opml.startsWith('<?xml version="1.0" encoding="UTF-8"?>'), isTrue);
    expect(opml.contains('&lt;行&gt;'), isTrue);
    expect('<outline'.allMatches(opml).length, '</outline>'.allMatches(opml).length + RegExp(r'<outline[^>]*/>').allMatches(opml).length);
  });

  test('书籍标签可序列化并兼容旧数据', () {
    final now = DateTime.now();
    final book = Book(
      id: 'b1',
      title: '长夜行',
      author: '佚名',
      genre: '玄幻',
      tags: const ['重生', '群像'],
      createdAt: now,
      updatedAt: now,
    );
    final restored = Book.fromMap(book.toMap());
    expect(restored.tags, ['重生', '群像']);

    final legacy = Book.fromMap({
      'id': 'b2',
      'title': '旧书',
      'author': '',
      'genre': '都市',
      'description': '',
      'createdAt': now.millisecondsSinceEpoch,
      'updatedAt': now.millisecondsSinceEpoch,
    });
    expect(legacy.tags, isEmpty);

    final commaSeparated = Book.fromMap({
      'id': 'b3',
      'title': '旧书',
      'author': '',
      'genre': '都市',
      'tags': '重生, 群像',
      'description': '',
      'createdAt': now.millisecondsSinceEpoch,
      'updatedAt': now.millisecondsSinceEpoch,
    });
    expect(commaSeparated.tags, ['重生', '群像']);
  });
}
