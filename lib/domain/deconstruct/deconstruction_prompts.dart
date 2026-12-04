/// 拆书内核 Prompt：片段提炼 → 整体汇总 → JSON 修复。
class DeconstructionPrompts {
  const DeconstructionPrompts._();

  static const String system =
      '你是「墨匣」拆书内核，一位做过十年网文责编、擅长结构与人物拆解的故事分析师。\n'
      '你的工作是逆向工程一部小说：还原作者的人物设计、主线与暗线、时间线、世界观、节奏与伏笔。\n'
      '规则：\n'
      '1. 只依据给定原文与片段笔记推断，不得凭空捏造原文没有的人物、事件或设定；信息缺失时写「原文未明确」。\n'
      '2. 结论要具体到可复用——写清「作者怎么写的」，而不只是「写了什么」。\n'
      '3. 术语统一使用中文，人名、地名、功法名等专有名词保持原文写法。\n'
      '4. 最终结果只输出 JSON，不要 Markdown 代码块，不要任何解释性文字。';

  /// 分段提炼专用系统词。
  ///
  /// 这里刻意不复用 [system]：那段结尾要求「只输出 JSON」，与片段提炼要的纯文本冲突，
  /// 思考型模型容易因此只输出思考过程、正文留空。
  static const String chunkSystem =
      '你是「墨匣」拆书内核，一位做过十年网文责编的故事分析师。\n'
      '现在只要做分段笔记，不要做整体分析。\n'
      '规则：\n'
      '1. 只记录原文真实出现的信息，不推测、不补写；缺失就不写。\n'
      '2. 输出纯文本，按用户给出的小标题分条，每条一行，不要 JSON、不要代码块。\n'
      '3. 人名、地名、功法名等专有名词保持原文写法。\n'
      '4. 直接开始写笔记，不要复述原文，不要解释你在做什么。';

  /// 片段级提炼：为长文抽样后逐段调用。
  static String chunkNotes({
    required String bookTitle,
    required int index,
    required int total,
    required String chapterHint,
    required String text,
  }) =>
      '下面是《$bookTitle》的第 $index/$total 段原文，约 ${text.length} 字。\n'
      '${chapterHint.isEmpty ? '' : '【本段章节范围】$chapterHint\n'}'
      '请做片段级提炼，供后续整体拆解使用。只记录本段真实出现的信息，事件按发生顺序，专有名词保持原样。\n'
      '输出纯文本，按下列小标题分条，每条一行：\n'
      '【人物】姓名｜身份｜性格关键词｜本段关键行为\n'
      '【事件】一件一行，写清「因为什么→发生了什么→导致什么」\n'
      '【线索】推进的主线或暗线，一行一条\n'
      '【设定】出现的世界设定、势力、功法、道具及含义\n'
      '【伏笔】埋下的悬念、预言、反常细节\n'
      '【文风】一句能代表本段文风的原句\n'
      '【原文】\n$text';

  /// 整体汇总：输出严格 JSON。
  static String finalAnalysis({
    required String bookTitle,
    required String sourceName,
    required int totalChars,
    required String chapterList,
    String volumeList = '',
    required String notes,
    required String opening,
    required String ending,
    required int chunkCount,
  }) =>
      '请基于下列材料，对《$bookTitle》做一次完整的拆书分析。\n'
      '【来源文件】$sourceName\n'
      '【全文字数】约 $totalChars 字\n'
      '【章节清单】\n${chapterList.isEmpty ? '（原文未标章节）' : chapterList}\n'
      '${volumeList.isEmpty ? '' : '【分卷结构】$volumeList\n'}'
      '\n'
      '【分段提炼笔记（共 $chunkCount 段）】\n$notes\n\n'
      '【开头原文样本】\n$opening\n\n'
      '【结尾原文样本】\n$ending\n\n'
      '请严格按下面的 JSON 结构输出，字段名不可改动、不可增删，值用简体中文：\n'
      '{\n'
      '  "title": "书名（能从原文判断就用原文书名，否则用来源文件名）",\n'
      '  "genre": "题材类型，如 东方玄幻/都市异能/悬疑推理",\n'
      '  "oneLiner": "一句话故事：谁，在什么处境下，要什么，被什么阻挡",\n'
      '  "tone": "整体基调，如 热血爽快/阴郁压抑/轻松诙谐",\n'
      '  "pov": "叙事视角与人称，如 第三人称限知（主角视角）",\n'
      '  "style": "文风特征：句式、对白比例、描写密度、节奏，80 字内",\n'
      '  "audience": "目标读者与核心爽点人群",\n'
      '  "sellingPoints": ["核心卖点，3-5 条，每条 20 字内"],\n'
      '  "themes": ["主题与母题，2-4 条"],\n'
      '  "characters": [\n'
      '    {"name":"姓名","role":"主角/女主/反派/配角","identity":"身份与阵营",'
      '"personality":"性格：3 个关键词 + 一句行为逻辑","background":"出身与背景故事",'
      '"arc":"人物经历与成长弧线：起点→转折→终点","motivation":"核心欲望与恐惧",'
      '"relations":["与某人的关系：表层态度 + 真实张力"],"firstAppear":"首次出场的位置或情境",'
      '"ending":"结局或当前状态"}\n'
      '  ],\n'
      '  "mainPlot": [{"stage":"开端/发展/转折/高潮/结局","title":"阶段名","summary":"这一阶段发生什么、推动什么"}],\n'
      '  "subThreads": [{"kind":"感情线/复仇线/身世线/势力线","title":"暗线名","summary":"埋设方式、推进节奏、与主线的交汇点"}],\n'
      '  "timeline": [{"order":1,"when":"故事内时间或章节位置","event":"发生了什么","cause":"起因","effect":"后果与影响"}],\n'
      '  "settings": [{"category":"力量体系/地理/势力/规则/道具","name":"名称","detail":"设定内容与叙事作用"}],\n'
      '  "arcs": [{"title":"第一卷/第一阶段名","summary":"本卷目标与结束状态","beats":[{"title":"节点名","summary":"关键事件与转折"}]}],\n'
      '  "foreshadows": [{"setup":"伏笔埋设处","payoff":"如何回收/是否回收","status":"已回收/未回收/疑似弃坑"}],\n'
      '  "hooks": ["钩子与爽点设计：每章结尾怎么留人，5-8 条"],\n'
      '  "risks": ["结构与逻辑风险：节奏拖沓处、人设崩塌点、设定漏洞，3-6 条"]\n'
      '}\n'
      '数量要求：characters 6-12 个主要人物；mainPlot 4-6 个阶段；subThreads 3-6 条；'
      'timeline 10-18 个事件；settings 6-12 条；arcs 3-6 卷、每卷 3-5 个节拍；foreshadows 4-8 条。\n'
      '再次强调：只输出 JSON 本体，不要代码块标记，不要前后说明。';

  /// 修复非法 JSON：只要求重排格式，不许改内容。
  static String repair(String badOutput) =>
      '你上一次的输出不是合法 JSON，解析失败。请在完全不改变信息内容的前提下，'
      '把它重新输出为严格合法的 JSON：双引号、无尾逗号、无注释、无 Markdown 代码块、无前后说明。\n'
      '【上一次输出】\n$badOutput';
}
