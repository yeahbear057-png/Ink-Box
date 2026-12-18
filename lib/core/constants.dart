/// 全局常量与枚举定义。
class AppConstants {
  static const String appName = '墨匣';
  static const String appVersion = '1.5.0.2.1';
  static const int buildNumber = 32;
  static const String dbName = 'moxiap.db';
  static const int dbVersion = 5;

  /// 内置的云同步服务地址。用户不需要填写：开启「云同步」开关即自动使用。
  static const String defaultSyncEndpoint =
      'https://massive-macaw-d6gwy5m4d567716af-1547249469.ap-shanghai.app.tcloudbase.com/moxiap-sync';

  /// 更新清单的内置地址，按顺序尝试，第一个成功即用。
  ///
  /// 清单托管在仓库的 `update/version.json`：
  /// - raw.githubusercontent 直连、不缓存，能最快看到新版本；
  /// - jsDelivr 走 CDN，raw 不通时的兜底；
  /// - GitHub Contents API 作为第三道保险，域名通常比 raw 更容易连通。
  static const List<String> updateManifestUrls = [
    'https://raw.githubusercontent.com/yeahbear057-png/Ink-Box/main/update/version.json',
    'https://cdn.jsdelivr.net/gh/yeahbear057-png/Ink-Box@main/update/version.json',
    'https://api.github.com/repos/yeahbear057-png/Ink-Box/contents/update/version.json',
  ];

  static const String prefCurrentUserId = 'current_user_id';
  static const String prefNavPosition = 'nav_position';
  static const String prefNavOrder = 'nav_order';
  static const String prefSyncEnabled = 'sync_enabled';
  static const String prefSyncEndpoint = 'sync_endpoint';
  static const String prefDailyTokenLimit = 'daily_token_limit';
  static const String prefThemeMode = 'theme_mode';
  static const String prefUpdateEndpoint = 'update_endpoint';
  static const String prefUpdateSkippedVersion = 'update_skipped_version';
  static const String prefUpdateLastPromptAt = 'update_last_prompt_at';
  static const String prefUpdateLastCheckAt = 'update_last_check_at';
  static const String prefEditorFontSize = 'editor_font_size';
  static const String prefEditorLineHeight = 'editor_line_height';
  static const String prefEditorPaper = 'editor_paper';
  static const String prefEditorSerif = 'editor_serif';
  static const String prefEditorIndent = 'editor_indent';
  static const String prefReaderPaper = 'reader_paper';
  static const String prefReaderFontSize = 'reader_font_size';
  static const String prefReaderParagraphSpacing = 'reader_paragraph_spacing';
  static const String prefReaderAutoSeconds = 'reader_auto_seconds';
  static const String prefReaderTurnMode = 'reader_turn_mode';
  static const String prefReaderAutoSpeed = 'reader_auto_speed';

  /// 导航入口的默认顺序（id 与 AdaptiveShell 中的目录对应）。
  static const List<String> defaultNavOrder = [
    'works',
    'deconstruct',
    'market',
    'shelf',
    'settings',
  ];

  static const List<String> versionLog = [
    '1.5.0.2.1 — 书架导入的书籍新增「下载到本机」按钮：点击弹出系统另存为，默认保存为 TXT 文本，PC 上可直接保存到你选择的位置。',
    '1.5.0.2.0 — 大纲改为真正的父子层级：大纲 → 卷纲 → 章纲，可展开收起、逐层新增，删除父级会连带子级；左侧模块精简为大纲 / 设定 / 人物卡，人物卡并入工作台；作品页重新设计为书籍概览 + 继续码字 + 模块入口，并移除外层人物卡卡片。',
    '1.5.0.1.1 — 移除左侧外层「设定」「大纲」两个入口：这两块已并入作品内的大纲工作台，侧栏只保留作品、拆书、市场、书架与设置。',
    '1.5.0.1.0 — 大纲模块整体重构：大纲、卷纲、章纲、设定合并为一个工作台，左栏切换、中栏条目、右栏编辑，带返回按钮；支持新增/删除/保存、AI 生成与 Markdown 导出；版本记录页的版本号固定单行显示，不再折行。',
    '1.5.0.0.9 — 自动阅读重做为滚屏阅读：文字一行一行连续上移（不再整页翻），速度按「行/秒」在设置里调节；点屏幕或「停止」即可暂停，章节读完自动接下一章。',
    '1.5.0.0.8 — 自动阅读改为「从下往上缓缓移动」：整页缓慢上移、下一页从底部升起，节奏更放松；手动翻页或拖动会立即停止自动阅读。',
    '1.5.0.0.7 — 修复自动阅读点了没反应：现在点击立即翻一页并有「已开启，每 N 秒翻一页」提示，底栏改用 Material 容器改善点击反馈；读到最后一页会自动停止并提示，点「停止」立即暂停。',
    '1.5.0.0.6 — 新增「仿真卷页」并设为默认：纸页边缘卷曲、带柔和投影与纸边高光，手指拖动时页面跟手卷起，拖过一半松手自动翻页、不到一半弹回；设置里仍可切回覆盖/平移/淡入淡出/3D 翻书/无动画。',
    '1.5.0.0.5 — 翻页效果可自选：覆盖、平移、淡入淡出、3D 翻书、无动画，设置里切换立即生效并记住；跨章翻页会预先排好下一章那一页，动画不再透出空白。',
    '1.5.0.0.4 — 修复阅读器翻页丢字：改为按真实排版测量分页，超长段落自动切分到下一页；翻页改为单次 3D 翻书动画，不再出现重影；桌面端目录默认收起、可一键唤出；点正文中间显示或隐藏工具栏，新增自动阅读与翻页间隔设置；书架移除副标题与筛选条，导入按钮右对齐。',
    '1.5.0.0.3 — 阅读界面净化：隐藏底部「上一章/下一章」操作栏，顶部标题栏压缩到最小，正文区域更大；翻页改为带透视与阴影的翻书效果；新增段落间距可调，并记住背景与字号。',
    '1.5.0.0.2 — 作品改为工作台：打开作品先看到正文码字、大纲、卷纲、章纲、人物卡与设定，不再直接进入码字页；书架去掉平台授权，市场点书签直接加入；导入书支持一键改名；阅读器新增自定义背景与字号、左右翻页，读到本章最后一页继续翻会自动进入下一章。',
    '1.5.0.0.1 — 云同步改为全自动：服务地址内置，用户只需打开「云同步」开关；开启后自动绑定云端身份并在每次改动后自动同步，不再需要手动填地址或点按钮。',
    '1.5.0.0.0 — 新增跨设备云同步：手机与 PC 用同一账号登录会自动绑定同一云端身份，作品、章节、大纲、设定、AI 配置、书架、书签、阅读进度、拆书档案与导入的书籍正文都可互通；本地优先，断网照常写作，联网自动同步；设置-云同步可查看绑定状态与立即同步。',
    '1.4.3.0.0 — 修复应用内更新下载失败：github.com 被网络或代理阻断时，改用 GitHub API 解析安装包并下载；两条通道都失败时给出明确原因，不再只报 SocketException。',
    '1.4.2.0.0 — 账号数据隔离：作品、章节、大纲、设定、写作统计、拆书档案、书架收藏、书签与阅读进度、AI 模型配置都只属于当前账号，其他账号看不到；升级时旧数据归到最早创建的账号。',
    '1.4.1.0.0 — 移除内置初始账号与登录页提示，首次启动由用户自己创建管理员；书架目录识别支持「正文」前缀，能正确列出第一章等章节名；码字界面新增字号、行距、四种背景、宋体/黑体与首行缩进；版本更新记录页加入安卓安装包二维码。版本号从此扩展为四段式（1.4.1.0.0）。',
    '1.4.0 — 应用内自动转码：导入 txt 时识别 GBK / GB18030 并转成 Unicode，不再需要先另存为 UTF-8；书名、正文、目录一起还原。同名书重新导入会覆盖原条目并保留书签与阅读进度。',
    '1.3.1 — 修复点开书架里的导入书后卡死、Windows 显示「未响应」：阅读改为按目录分章、章内再分块渲染，不再把整本书一次性排版；阅读器新增目录（宽屏常驻 / 窄屏抽屉）、书签（可增删、跳转、标记）与阅读进度记忆，下次打开回到上次章节。',
    '1.3.0 — 新增「书架」：市场里的书可一键收藏，支持导入本机 TXT / EPUB 等文件，导入后可直接拆解；市场新增跨平台搜索，平台扩充到 9 家（新增 17K、塔读、纵横、飞卢、刺猬猫）；拆书导入后自动识别目录，可按章或按卷勾选分析范围；「书籍库」更名为「作品」并移除搜索框；全站页头字号统一；左侧导航长按 5 秒后可拖动排序。',
    '1.2.0 — 新增「市场」板块：内置起点、番茄、七猫、晋江等平台的畅销与热门榜单，可看排名、题材分布、字数与新书占比；拆书支持自定义分段数与按卷拆分，超长文本改为连续切块逐一分析，不再只取头尾；更新日志改为完整保留所有历史版本。',
    '1.1.5 — 修复拆书「全部片段提炼失败」：模型返回空正文时不再静默丢弃，会自动缩短原文并加大输出预算重试；全部分段失败时改用原文摘录直接汇总，不再因为一句笼统提示白跑一遍。失败原因现在会明确指出是输出被截断、思考链耗尽预算，还是上下文超限。',
    '1.1.4 — 修复拆书被「切断」的问题：拆解任务改为后台持续运行，切到书籍库、设定、大纲等板块不会中断，回来后进度和结果都在；完成时会有提示，也可点「停止」主动中止。',
    '1.1.3 — 更新清单增加到三路地址（raw / jsDelivr / GitHub API），前一个连不上会自动换下一个；网络不通时会明确列出试过的地址。',
    '1.1.2 — 更新检查改为内置地址，不再需要填写端点：点「检查更新」即自动查询，有新版本会弹窗询问是否更新。',
    '1.1.1 — 修复更新检查的误导提示：检查失败时不再显示「已是最新版本」，而是明确说明是域名解析失败、超时、404 还是返回内容不对；示例地址会当场拦下并提示替换。',
    '1.1.0 — 新增拆书：导入全文拆解人物、主线、暗线、时间线与分卷大纲，可导出 Xmind / Markdown / OPML；书籍新增标签体系，新建书籍改为类型下拉 + 标签多选。',
    '1.0.3 — 界面改版「宣纸书阁」：宋体标题、朱砂书脊、细线分隔；新增今日码字 / 连续创作 / 累计字数统计条。',
    '1.0.2 — 修正腾讯 TokenHub 预设域名；模型配置新增「测试连接」，可当场定位 401/404；保存时清理 Key 空白并显示 Key 指纹。',
    '1.0.1 — 新增应用内更新：启动自动检查、每 6 小时后台检查，可在应用内下载并调起安装。',
    '1.0.0 — 首个正式版本：书籍创作、AI 续写、设定生成、三级大纲、内核与权限体系。',
  ];
}

/// 用户角色：权限从高到低。
enum UserRole { superAdmin, admin, user }

extension UserRoleX on UserRole {
  String get label => switch (this) {
        UserRole.superAdmin => '超级管理员',
        UserRole.admin => '管理员',
        UserRole.user => '普通用户',
      };

  int get level => switch (this) {
        UserRole.superAdmin => 3,
        UserRole.admin => 2,
        UserRole.user => 1,
      };

  bool get canManageUsers => this == UserRole.superAdmin;
  bool get canManageAiConfig => level >= UserRole.admin.level;
}

/// 设定条目分类，对应需求中的角色 / 地名 / 势力 / 功法 / 丹药 / 武器等。
enum SettingCategory {
  characterName('角色取名'),
  characterBackground('角色背景'),
  characterPersonality('人物性格'),
  characterRelationship('人物关系'),
  bookName('书名'),
  placeName('地名'),
  faction('势力'),
  skill('功法'),
  elixir('丹药'),
  weapon('武器'),
  other('其他');

  final String label;
  const SettingCategory(this.label);
}

/// 大纲层级：大纲 → 细纲 → 章节纲。
enum OutlineLevel { outline, detail, chapter }

extension OutlineLevelX on OutlineLevel {
  String get label => switch (this) {
        OutlineLevel.outline => '大纲',
        OutlineLevel.detail => '细纲',
        OutlineLevel.chapter => '章节纲',
      };

  int get value => switch (this) {
        OutlineLevel.outline => 0,
        OutlineLevel.detail => 1,
        OutlineLevel.chapter => 2,
      };
}

/// 功能栏位置（仅桌面端可自定义）。
enum NavPosition { left, bottom }
