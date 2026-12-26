[Setup]
AppId={{FD06F9C2-75BE-4EA6-9E50-A05CB1E8D3CB}
AppName=WatchBridge Diagnostics
AppVersion=1.1.0
AppPublisher=AXIOMZERO-lab
DefaultDirName={localappdata}\Programs\AXIOMZERO\WatchBridge Diagnostics
DefaultGroupName=WatchBridge Diagnostics
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputDir=dist
OutputBaseFilename=WatchBridge-Diagnostics-Setup
SetupIconFile=build\WatchBridge.ico
UninstallDisplayName=WatchBridge Diagnostics
UninstallDisplayIcon={app}\WatchBridge-Diagnostics.exe
CloseApplications=yes
RestartApplications=no
DisableWelcomePage=no
[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
[Files]
Source: "build\WatchBridge-Diagnostics.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "LEEME.txt"; DestDir: "{app}"; Flags: ignoreversion
[Icons]
Name: "{group}\WatchBridge Diagnostics"; Filename: "{app}\WatchBridge-Diagnostics.exe"
Name: "{group}\Desinstalar WatchBridge Diagnostics"; Filename: "{uninstallexe}"
[Run]
Filename: "{app}\WatchBridge-Diagnostics.exe"; Description: "Abrir WatchBridge Diagnostics"; Flags: nowait postinstall skipifsilent
