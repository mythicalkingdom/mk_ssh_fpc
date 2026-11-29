; Inno Setup 6 script for mk_ssh (the Free Pascal version).
; Build it with installer\build-installer.bat (see installer\README.md); it needs a 64 bit build in ..\build.

#ifndef MyVersion
  #define MyVersion "0.0.0"
#endif
#define MyName "mk_ssh"
#define MyExe "mk_ssh.exe"

#if !FileExists(SourcePath + "..\build\" + MyExe)
  #error "..\build\mk_ssh.exe is missing: run build.bat first (a 64 bit compiler)."
#endif

[Setup]
; the id of the Python version's installer too: this one upgrades it in place.  Never change it.
AppId={{A1B2C3D4-E5F6-7890-ABCD-EF1234567890}
AppName={#MyName}
AppVersion={#MyVersion}
AppVerName={#MyName} {#MyVersion}
AppPublisher=mythicalkingdom
AppPublisherURL=https://github.com/mythicalkingdom/mk_ssh
AppSupportURL=https://github.com/mythicalkingdom/mk_ssh/issues
AppUpdatesURL=https://github.com/mythicalkingdom/mk_ssh/releases
DefaultDirName={autopf}\{#MyName}
DefaultGroupName={#MyName}
DisableProgramGroupPage=yes
DisableDirPage=yes
UsePreviousAppDir=no
LicenseFile=..\LICENSE
OutputDir=Output
OutputBaseFilename=mk_ssh-{#MyVersion}-setup
SetupIconFile=..\gui\mk_ssh.ico
UninstallDisplayIcon={app}\{#MyExe}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; as the Python version's installer: for all users
PrivilegesRequired=admin

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; Flags: unchecked

[Files]
Source: "..\build\{#MyExe}"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\gui\mk_ssh.ico"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; DestName: "README.txt"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyName}"; Filename: "{app}\{#MyExe}"; WorkingDir: "{app}"
Name: "{autodesktop}\{#MyName}"; Filename: "{app}\{#MyExe}"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyExe}"; Description: "Start mk_ssh"; Flags: nowait postinstall skipifsilent

; The user's ssh config is never touched.
