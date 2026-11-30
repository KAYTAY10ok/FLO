; Installateur Windows de FLŌ (Inno Setup 6).
; Compilé par GitHub Actions : iscc /DAppVersion=1.0.0 /DSourceDir=...\Release flo.iss

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{8E3F6B2A-4C1D-4E7A-9B5F-1F0A2D3C4B5E}
AppName=FLŌ
AppVersion={#AppVersion}
AppPublisher=FLŌ
AppPublisherURL=https://github.com/KAYTAY10ok/FLO
DefaultDirName={localappdata}\Programs\FLO
DefaultGroupName=FLŌ
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputBaseFilename=FLO-Setup-{#AppVersion}-windows-x64
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\flo.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "french"; MessagesFile: "compiler:Languages\French.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\FLŌ"; Filename: "{app}\flo.exe"
Name: "{autodesktop}\FLŌ"; Filename: "{app}\flo.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\flo.exe"; Description: "{cm:LaunchProgram,FLŌ}"; Flags: nowait postinstall skipifsilent
