#define Root "..\flutter\build\windows\x64\runner\Release"
[Setup]
AppId=me.aluvien.miaodesk
AppName=MiaoDesk
AppVersion={#ReleaseVersion}
AppPublisher=MiaoDesk
AppPublisherURL=https://github.com/aluvien/MiaoDesk
AppUpdatesURL=https://github.com/aluvien/MiaoDesk/releases/latest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\MiaoDesk
DefaultGroupName=MiaoDesk
DisableProgramGroupPage=yes
UninstallDisplayIcon={app}\MiaoDesk.exe
OutputDir=..\dist
OutputBaseFilename=MiaoDesk-Windows-x64
SetupIconFile=icon.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
[Files]
Source: "{#Root}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\LICENCE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\NOTICE.md"; DestDir: "{app}"; Flags: ignoreversion
[Icons]
Name: "{autoprograms}\MiaoDesk"; Filename: "{app}\MiaoDesk.exe"
Name: "{autoprograms}\MiaoDesk - Prepare virtual display"; Filename: "{app}\MiaoDeskDisplay.exe"; Parameters: "--prepare"
[Run]
Filename: "{app}\MiaoDeskDisplay.exe"; Parameters: "--prepare"; Description: "Prepare virtual display for headless sessions (requires administrator approval)"; Flags: shellexec nowait postinstall skipifsilent unchecked
Filename: "{app}\MiaoDesk.exe"; Description: "MiaoDesk"; Flags: nowait postinstall skipifsilent
