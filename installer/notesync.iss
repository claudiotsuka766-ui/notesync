; Instalador do NoteSync para Windows (Inno Setup 6.3+)
; Compilar: iscc /DAppVersion=1.1.0 installer\notesync.iss

#ifndef AppVersion
  #define AppVersion "1.1.0"
#endif

[Setup]
AppId={{8C1F2E7A-5B3D-4E9A-9F21-6D4C3B2A1E10}
AppName=NoteSync
AppVersion={#AppVersion}
AppVerName=NoteSync {#AppVersion}
AppPublisher=Claudio Otsuka
DefaultDirName={autopf}\NoteSync
DefaultGroupName=NoteSync
DisableProgramGroupPage=yes
OutputDir=..\dist
OutputBaseFilename=NoteSync-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\notesync.exe
UninstallDisplayName=NoteSync

[Languages]
Name: "brazilianportuguese"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\NoteSync"; Filename: "{app}\notesync.exe"
Name: "{autodesktop}\NoteSync"; Filename: "{app}\notesync.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\notesync.exe"; Description: "{cm:LaunchProgram,NoteSync}"; Flags: nowait postinstall skipifsilent
