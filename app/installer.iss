#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

#define AppName "spoffline"
#define AppExeName "spoffline.exe"

[Setup]
AppId={{2F142A82-971E-41C6-A22C-0B6BF3C442E2}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=Umut Bektas
DefaultDirName={localappdata}\Programs\spoffline
UsePreviousAppDir=yes
DefaultGroupName=spoffline
UninstallDisplayIcon={app}\{#AppExeName}
LicenseFile=..\LICENSE
SetupIconFile=windows\runner\resources\app_icon.ico
OutputDir=build\installer
OutputBaseFilename=spoffline-setup-{#AppVersion}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
CloseApplications=yes
RestartApplications=no

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: unchecked

[Files]
Source: "build\windows\x64\runner\Release\spoffline.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "spoffline.exe"
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\spoffline"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"
Name: "{autodesktop}\spoffline"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "Launch spoffline"; Flags: postinstall nowait
