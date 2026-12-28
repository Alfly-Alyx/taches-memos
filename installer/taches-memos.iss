; Installateur Windows de « Tâches et mémos » (Inno Setup 6).
;
;   flutter build windows --release
;   iscc /DAppVersion=0.2.4 installer\taches-memos.iss
;
; Installation pour tous les utilisateurs dans Program Files (choix,
; 06/12/2026) : droits d'administrateur demandés (UAC) à l'installation et
; à chaque mise à jour. Pas de choix du dossier.
;
; Mise à jour depuis l'application : l'installateur est lancé avec /SILENT ;
; Windows demande l'autorisation, l'installateur remplace les fichiers puis
; relance l'application avec les droits normaux de l'utilisateur.
;
; Une ancienne installation sans droits d'administrateur
; (%LOCALAPPDATA%\Programs\TachesMemos, versions 0.1.x) est désinstallée
; automatiquement. Le modèle d'IA n'est pas inclus : l'application le
; télécharge à son premier lancement. La désinstallation garde les données
; (tâches, mémos, modèle) dans %APPDATA%\fr.alyx\taches_memos.
;
; Langue : celle de Windows (français, sinon anglais).

#ifndef AppVersion
  #define AppVersion "0.2.4"
#endif
#ifndef SourceDir
  #define SourceDir "..\build\windows\x64\runner\Release"
#endif
#define AppGuid "{8F4C2A1E-6B3D-4E7A-9C51-2D7F0B9E4A63}"

[Setup]
AppId={{8F4C2A1E-6B3D-4E7A-9C51-2D7F0B9E4A63}
AppName={cm:NomAppli}
AppVersion={#AppVersion}
AppVerName={cm:NomAppli} {#AppVersion}
AppPublisher=Alfly-Alyx
AppPublisherURL=https://github.com/Alfly-Alyx/taches-memos
AppSupportURL=https://github.com/Alfly-Alyx/taches-memos/issues
DefaultDirName={autopf}\TachesMemos
DisableDirPage=yes
DefaultGroupName={cm:NomAppli}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=taches-memos-{#AppVersion}-windows-installation
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\taches_memos.exe
UninstallDisplayName={cm:NomAppli}
LicenseFile=..\LICENSE
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
ShowLanguageDialog=no
LanguageDetectionMethod=uilanguage

[Languages]
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
fr.NomAppli=Tâches et mémos
en.NomAppli=Tasks and memos
fr.Bureau=Créer un raccourci sur le bureau
en.Bureau=Create a desktop shortcut
fr.Raccourcis=Raccourcis :
en.Raccourcis=Shortcuts:
fr.Lancer=Lancer Tâches et mémos
en.Lancer=Start Tasks and memos

[Tasks]
Name: "bureau"; Description: "{cm:Bureau}"; GroupDescription: "{cm:Raccourcis}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

; « Ouvrir avec » de l'Explorateur : le fichier s'ouvre dans l'écran Importer.
; L'appli n'est jamais choisie par défaut pour ces fichiers.
[Registry]
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "{cm:NomAppli}"; Flags: uninsdeletekey
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\shell\open\command"; ValueType: string; ValueData: """{app}\taches_memos.exe"" ""%1"""
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\SupportedTypes"; ValueType: string; ValueName: ".pdf"; ValueData: ""
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\SupportedTypes"; ValueType: string; ValueName: ".txt"; ValueData: ""
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\SupportedTypes"; ValueType: string; ValueName: ".md"; ValueData: ""
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\SupportedTypes"; ValueType: string; ValueName: ".csv"; ValueData: ""
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\SupportedTypes"; ValueType: string; ValueName: ".tsv"; ValueData: ""
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\SupportedTypes"; ValueType: string; ValueName: ".docx"; ValueData: ""
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\SupportedTypes"; ValueType: string; ValueName: ".odt"; ValueData: ""
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\SupportedTypes"; ValueType: string; ValueName: ".html"; ValueData: ""
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\SupportedTypes"; ValueType: string; ValueName: ".htm"; ValueData: ""
Root: HKLM; Subkey: "Software\Classes\Applications\taches_memos.exe\SupportedTypes"; ValueType: string; ValueName: ".ics"; ValueData: ""

[Icons]
Name: "{group}\{cm:NomAppli}"; Filename: "{app}\taches_memos.exe"
Name: "{autodesktop}\{cm:NomAppli}"; Filename: "{app}\taches_memos.exe"; Tasks: bureau

[Run]
; runasoriginaluser : l'application ne tourne jamais en administrateur.
Filename: "{app}\taches_memos.exe"; Description: "{cm:Lancer}"; Flags: nowait postinstall runasoriginaluser

; Rappels : tâche du Planificateur, notifications et clés de l'utilisateur.
[UninstallRun]
Filename: "{app}\taches_memos.exe"; Parameters: "--retirer-rappels"; RunOnceId: "Rappels"; Flags: runhidden

[Code]
const
  AncienneCle = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{#AppGuid}_is1';

{ Désinstalle l'ancienne version installée pour l'utilisateur seul. }
procedure RetirerAncienneInstallation();
var
  Desinstalleur: String;
  Code: Integer;
begin
  if RegQueryStringValue(HKCU, AncienneCle, 'UninstallString', Desinstalleur) then
  begin
    Desinstalleur := RemoveQuotes(Desinstalleur);
    if FileExists(Desinstalleur) then
      Exec(Desinstalleur, '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART', '',
        SW_HIDE, ewWaitUntilTerminated, Code);
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
    RetirerAncienneInstallation();
end;
