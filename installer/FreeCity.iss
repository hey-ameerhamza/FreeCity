; Windows installer. The result, build\installer\FreeCity.exe, is what players download.
; Build: ISCC.exe /DVersion=0.2.0 installer\FreeCity.iss
#ifndef Src
  #define Src "..\build\windows"
#endif
#ifndef Version
  #define Version "0.2.0"
#endif
[Setup]
AppId={{6E1B7C52-6A0B-4E57-9B7E-3F0C4D7A21F6}
AppName=FreeCity
AppVersion={#Version}
AppVerName=FreeCity {#Version}
AppPublisher=FreeCity
AppPublisherURL=https://github.com/hey-ameerhamza/FreeCity
VersionInfoVersion={#Version}
VersionInfoDescription=FreeCity Setup
DefaultDirName={autopf}\FreeCity
DefaultGroupName=FreeCity
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir=..\build\installer
OutputBaseFilename=FreeCity
SetupIconFile=..\game\assets\icon.ico
UninstallDisplayIcon={app}\FreeCity.exe
Compression=lzma2/normal
SolidCompression=yes
LZMANumBlockThreads=4
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#Src}\FreeCity.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Src}\FreeCity.pck"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\game\CREDITS.txt"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\FreeCity"; Filename: "{app}\FreeCity.exe"
Name: "{autodesktop}\FreeCity"; Filename: "{app}\FreeCity.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\FreeCity.exe"; Description: "{cm:LaunchProgram,FreeCity}"; Flags: nowait postinstall skipifsilent
