import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/theme.dart';
import 'package:moxiap/domain/deconstruct/deconstruction_models.dart';
import 'package:moxiap/features/deconstruct/deconstruction_screen.dart';

DeconstructionResult _result() => DeconstructionResult.fromAiJson(
      {
        'title': '长夜行',
        'genre': '东方玄幻',
        'oneLiner': '边城少年为寻师父踏入修行界，却发现自己是被安排好的祭品。',
        'tone': '阴郁热血',
        'pov': '第三人称限知',
        'style': '短句为主，对白占比高，战斗描写偏写意。',
        'audience': '偏好成长流的男频读者',
        'sellingPoints': ['师徒情', '反套路献祭'],
        'themes': ['命运与选择'],
        'characters': [
          {
            'name': '沈砚',
            'role': '主角',
            'identity': '边城铁匠之子',
            'personality': '执拗、记仇、护短',
            'background': '幼年失怙，由师父养大',
            'arc': '边城少年 → 宗门弃徒 → 破局者',
            'motivation': '找回师父',
            'relations': ['与师父：表面疏离，实则依赖'],
            'firstAppear': '第一章',
            'ending': '原文未明确',
          },
          {
            'name': '裴照',
            'role': '反派',
            'identity': '宗门执事',
            'personality': '温和、克制、偏执',
            'background': '宗门内门出身',
            'arc': '守序者 → 献祭执行者',
            'motivation': '维持宗门秩序',
            'relations': ['与沈砚：恩人，也是推手'],
            'firstAppear': '第三章',
            'ending': '原文未明确',
          },
        ],
        'mainPlot': [
          {'stage': '开端', 'title': '边城惊变', 'summary': '师父失踪，沈砚被迫离城。'},
          {'stage': '发展', 'title': '宗门弃徒', 'summary': '入门被逐，结识同伴。'},
        ],
        'subThreads': [
          {'kind': '身世线', 'title': '祭品血脉', 'summary': '每卷透露一层。'}
        ],
        'timeline': [
          {'order': 1, 'when': '第一章', 'event': '师父失踪', 'cause': '被宗门带走', 'effect': '主角下山'},
          {'order': 2, 'when': '第三章', 'event': '入宗门', 'cause': '寻师', 'effect': '被逐'},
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
      },
      id: 'ui-test',
      sourceName: '长夜行.txt',
      sourceChars: 200000,
    );

Widget _app() => ProviderScope(
      child: MaterialApp(
        theme: MoxiapTheme.light,
        home: DeconstructionScreen(initialResult: _result()),
      ),
    );

void main() {
  testWidgets('拆书结果九个分栏都能渲染且不溢出（桌面宽屏）', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('《长夜行》'), findsOneWidget);

    for (final tab in ['概览', '人物', '主线', '暗线', '时间线', '设定', '大纲', '伏笔', '风险']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '分栏「$tab」渲染异常');
    }

    // 回到人物分栏，确认展开卡片里有角色信息。
    await tester.tap(find.text('人物'));
    await tester.pumpAndSettle();
    expect(find.text('沈砚'), findsWidgets);
    expect(find.textContaining('铁匠之子'), findsWidgets);
  });

  testWidgets('窄屏下拆书页不溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (final tab in ['人物', '时间线', '大纲']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '窄屏分栏「$tab」溢出');
    }
  });
}
