; Aura Windows installer (Inno Setup 6).
; Built in CI: ISCC.exe /DMyAppVersion=1.0.4 /DSourceDir=<Release dir> installer\aura.iss
#ifndef MyAppVersion
  #define MyAppVersion "1.0.4"
#endif
#ifndef SourceDir
  #define SourceDir "..\apps\aura_windows\build\windows\x64\runner\Release"
#endif

#define MyAppName "Aura"
#define MyAppExeName "aura_windows.exe"
#define MyAppPublisher "Mohamed El Sayed"

[Setup]
AppId={{8F4A2C1E-7B3D-4E5A-9C6F-1A2B3C4D5E6F}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={autopf}\Aura
DefaultGroupName=Aura
DisableProgramGroupPage=yes
OutputDir=..\dist-installer
OutputBaseFilename=Aura-Setup-{#MyAppVersion}
SetupIconFile=..\assets\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Aura"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\Uninstall Aura"; Filename: "{uninstallexe}"
Name: "{autodesktop}\Aura"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,Aura}"; Flags: nowait postinstall skipifsilent
