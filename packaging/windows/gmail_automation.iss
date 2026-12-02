; Gmail Auto — Windows Installer (Inno Setup 6)
; Compiled in CI: ISCC.exe /DAPP_VERSION=<ver> packaging/windows/gmail_automation.iss

[Setup]
AppName=Gmail Auto
AppVersion={#APP_VERSION}
AppVerName=Gmail Auto {#APP_VERSION}
AppPublisher=Meta Monjurul
DefaultDirName={autopf}\GmailAuto
DefaultGroupName=Gmail Auto
OutputDir=..\..\installer
OutputBaseFilename=GmailAuto-Setup-{#APP_VERSION}
Compression=lzma2/ultra64
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
SetupIconFile=..\..\app\assets\icon\windows\app_icon.ico
UninstallDisplayIcon={app}\gmail_automation.exe
UninstallDisplayName=Gmail Auto
PrivilegesRequired=lowest

[Files]
Source: "..\..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Gmail Auto"; Filename: "{app}\gmail_automation.exe"
Name: "{autodesktop}\Gmail Auto"; Filename: "{app}\gmail_automation.exe"; Tasks: desktopicon

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional shortcuts:"

[Run]
Filename: "{app}\gmail_automation.exe"; Description: "Launch Gmail Auto"; Flags: nowait postinstall skipifsilent
