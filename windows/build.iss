#define MyAppPublisher "gallhall"
#define MyAppURL "https://github.com/gallhall/venera-v"
#define MyAppExeName "venera-v.exe"
#ifdef ArmBuild
#define MyAppName "Venera-V ARM64 Test"
#define MyModelId "Gallhall.VeneraV.Desktop.Arm64Test"
#define MyArchLabel "ARM64"
#define ArchSuffix "-arm64"
#define TargetArch "arm64"
#else
#define MyAppName "Venera-V"
#define MyModelId "Gallhall.VeneraV.Desktop"
#define MyArchLabel "x64"
#define ArchSuffix ""
#define TargetArch "x64compatible"
#endif

[Setup]
#ifdef ArmBuild
AppId={{A4E77F15-8658-4099-BEBC-91890D26EA23}
#else
AppId={{CF527932-D0D5-4323-A7A9-5759CA5E2898}
#endif
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequiredOverridesAllowed=dialog
DisableWelcomePage=yes
DisableDirPage=no
DisableReadyPage=yes
ShowLanguageDialog=yes
OutputBaseFilename=Venera-V-{#MyAppVersion}-windows{#ArchSuffix}-installer
SetupIconFile={#RootPath}\windows\runner\resources\app_icon.ico
Compression=lzma
SolidCompression=yes
WizardStyle=modern
ArchitecturesInstallIn64BitMode={#TargetArch}
ArchitecturesAllowed={#TargetArch}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"
Name: "startmenuicon"; Description: "{cm:StartMenuShortcut}"

[Files]
Source: "{#RootPath}\windows\runner\resources\app_icon.ico"; Flags: dontcopy
Source: "{#Payload}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; AppUserModelID: "{#MyModelId}"; Tasks: startmenuicon
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; AppUserModelID: "{#MyModelId}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#MyAppName}}"; Flags: nowait postinstall unchecked skipifsilent

[CustomMessages]
english.StartMenuShortcut=Start Menu shortcut
chinesesimplified.StartMenuShortcut=创建开始菜单快捷方式

#include RootPath + "\windows\installer_ui.iss"
