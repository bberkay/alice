; The Windows installer of Alice, made by Inno Setup (https://jrsoftware.org/isinfo.php)
; from the Windows build. tool/make_windows_packages.ps1 runs it, with the version.
;
; It installs for one user and asks for no administrator. Alice offers itself
; under "Open with" for EPUB and PDF files, without changing what they open
; with. Removing it leaves the library, in %LOCALAPPDATA%\Alice, where it is.

#ifndef Version
  #error Run tool/make_windows_packages.ps1, which passes the version
#endif

[Setup]
; What Windows knows the app by: with another one, an update would be a second app.
AppId={{B3F0B6B5-6C0E-4D0B-9C1E-7A51F2D8E6A4}
AppName=Alice
AppVersion={#Version}
AppPublisher=Berkay Kaya
AppPublisherURL=https://github.com/bberkay/alice
DefaultDirName={localappdata}\Programs\Alice
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
; Held by Alice while it runs (windows/runner/single_instance.cpp).
AppMutex=io.github.bberkay.alice
ChangesAssociations=yes
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\alice.exe
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputDir=..\..\build\packaging
OutputBaseFilename=Alice-{#Version}-x64-setup

[InstallDelete]
; What an older version had and this one has not is not left behind.
Type: filesandordirs; Name: "{app}\data"
Type: files; Name: "{app}\*.dll"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Alice"; Filename: "{app}\alice.exe"

[Registry]
Root: HKCU; Subkey: "Software\Classes\Alice.epub"; ValueType: string; ValueData: "EPUB book"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Alice.epub\DefaultIcon"; ValueType: string; ValueData: """{app}\alice.exe"",0"
Root: HKCU; Subkey: "Software\Classes\Alice.epub\shell\open\command"; ValueType: string; ValueData: """{app}\alice.exe"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\.epub\OpenWithProgids"; ValueType: string; ValueName: "Alice.epub"; ValueData: ""; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\Alice.pdf"; ValueType: string; ValueData: "PDF document"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\Alice.pdf\DefaultIcon"; ValueType: string; ValueData: """{app}\alice.exe"",0"
Root: HKCU; Subkey: "Software\Classes\Alice.pdf\shell\open\command"; ValueType: string; ValueData: """{app}\alice.exe"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\.pdf\OpenWithProgids"; ValueType: string; ValueName: "Alice.pdf"; ValueData: ""; Flags: uninsdeletevalue

[Run]
Filename: "{app}\alice.exe"; Description: "{cm:LaunchProgram,Alice}"; Flags: nowait postinstall skipifsilent
