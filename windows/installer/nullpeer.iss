#ifndef AppVersion
  #error Pass the version with /DAppVersion=X.Y.Z
#endif

[Setup]
AppId={{484C3C76-903E-4F8E-929D-EF3719EB54D1}
AppName=NullPeer
AppVersion={#AppVersion}
AppVerName=NullPeer {#AppVersion}
AppPublisher=NullPeer
VersionInfoVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\NullPeer
DisableDirPage=no
UsePreviousAppDir=yes
AppendDefaultDirName=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir=..\..\build\windows\installer
OutputBaseFilename=NullPeer-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\nullpeer.exe
UninstallDisplayName=NullPeer
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
RestartApplications=no

[Languages]
Name: "pt"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\NullPeer"; Filename: "{app}\nullpeer.exe"
Name: "{autodesktop}\NullPeer"; Filename: "{app}\nullpeer.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\nullpeer.exe"; Description: "{cm:LaunchProgram,NullPeer}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
Type: filesandordirs; Name: "{app}"
