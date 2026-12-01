; Moxiap - Inno Setup installer script
; CI 通过 /DMyAppVersion=1.0.0 /DRelativeReleaseDir=build\windows\runner\Release 传入参数

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif
#ifndef RelativeReleaseDir
  #define RelativeReleaseDir "build\windows\runner\Release"
#endif

#define MyAppName "墨匣"
#define MyAppPublisher "墨匣"
#define MyAppExeName "moxiap.exe"

[Setup]
AppId={{8F3C2A10-6B7D-4E9A-9C11-2D5E7A0B4F31}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
; 相对路径以本 .iss 文件所在目录为基准，因此用 ..\dist 输出到仓库根目录，
; 确保 CI 的 dist\*.exe 上传规则能收集到安装包。
OutputDir=..\dist
OutputBaseFilename=Moxiap-{#MyAppVersion}-Setup-win-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\{#MyAppExeName}

[Languages]
; CI 环境的 Inno Setup 6 默认不含中文语言包，使用内置英文保证出包成功。
; 需要中文向导时，把 ChineseSimplified.isl 放到脚本同目录并改回下面这行：
; Name: "chinesesimplified"; MessagesFile: "ChineseSimplified.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "其他:"

[Files]
Source: "{#RelativeReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "立即启动{#MyAppName}"; Flags: nowait postinstall skipifsilent
