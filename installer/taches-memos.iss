; Installateur Windows de « Tâches et mémos » (Inno Setup 6).
;
;   flutter build windows --release
;   iscc /DAppVersion=0.1.0 installer\taches-memos.iss
;
; Mise à jour depuis l'application : l'installateur est lancé avec /SILENT ;
; il remplace les fichiers puis relance l'application (pas de
; « skipifsilent » ci-dessous).
;
; Installation pour l'utilisateur seul (sans droits d'administrateur) dans
; %LOCALAPPDATA%\Programs\TachesMemos, raccourcis dans le menu Démarrer et,
; au choix, sur le bureau. Le modèle d'IA n'est pas inclus : l'application
; le télécharge à son premier lancement. La désinstallation garde les
; données (tâches, mémos, modèle) dans %APPDATA%\fr.alyx\taches_memos.

#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{8F4C2A1E-6B3D-4E7A-9C51-2D7F0B9E4A63}
AppName=Tâches et mémos
AppVersion={#AppVersion}
AppVerName=Tâches et mémos {#AppVersion}
AppPublisher=Alfly-Alyx
AppPublisherURL=https://github.com/Alfly-Alyx/taches-memos
AppSupportURL=https://github.com/Alfly-Alyx/taches-memos/issues
DefaultDirName={localappdata}\Programs\TachesMemos
DefaultGroupName=Tâches et mémos
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=taches-memos-{#AppVersion}-windows-installation
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\taches_memos.exe
LicenseFile=..\LICENSE
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes

[Languages]
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "bureau"; Description: "Créer un raccourci sur le bureau"; GroupDescription: "Raccourcis :"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Tâches et mémos"; Filename: "{app}\taches_memos.exe"
Name: "{autodesktop}\Tâches et mémos"; Filename: "{app}\taches_memos.exe"; Tasks: bureau

[Run]
Filename: "{app}\taches_memos.exe"; Description: "Lancer Tâches et mémos"; Flags: nowait postinstall
