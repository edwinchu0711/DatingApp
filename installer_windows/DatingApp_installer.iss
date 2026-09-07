; DatingApp Windows installer.
; The Flutter build output is packaged as a single x64 installer.

#define MyAppName "DatingApp"
#ifndef MyAppVersion
#define MyAppVersion "1.0.0+9"
#endif
#define MyAppPublisher "MIS Project"
#define MyAppExeName "dating_app.exe"

[Setup]
AppId={{A9C4B9D0-1B42-4C67-9A1D-7D69D5D9D4A5}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
UninstallDisplayIcon={app}\{#MyAppExeName}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
OutputDir=..\build\windows\installer
OutputBaseFilename=DatingApp-Windows-Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
SolidCompression=yes
WizardStyle=modern
UsedUserAreasWarning=no

[Tasks]
Name: "desktopicon"; Description: "建立桌面捷徑"; GroupDescription: "附加圖示："; Flags: unchecked

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "啟動 {#MyAppName}"; Flags: nowait postinstall skipifsilent
