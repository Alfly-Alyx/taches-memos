#include "rappels.h"

#include <windows.h>

#include <shellapi.h>
#include <shlobj.h>
#include <taskschd.h>
#include <unknwn.h>

#include <winrt/Windows.Data.Json.h>
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.UI.Notifications.h>

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <system_error>

#define SECURITY_WIN32
#include <security.h>

namespace rappels {
namespace {

using winrt::Windows::Data::Json::JsonArray;
using winrt::Windows::Data::Json::JsonObject;
using winrt::Windows::Data::Xml::Dom::XmlDocument;
using winrt::Windows::Foundation::Uri;
using winrt::Windows::UI::Notifications::NotificationSetting;
using winrt::Windows::UI::Notifications::ToastNotification;
using winrt::Windows::UI::Notifications::ToastNotificationManager;

constexpr wchar_t kAppId[] = L"io.github.alfly_alyx.taches_memos";
constexpr wchar_t kGroupe[] = L"rappel";
constexpr wchar_t kCleAppli[] =
    L"Software\\Classes\\AppUserModelId\\io.github.alfly_alyx.taches_memos";
constexpr wchar_t kCleLien[] = L"Software\\Classes\\taches-memos";

struct Rappel {
  std::wstring quand;  // aaaa-MM-jjTHH:mm, heure d'horloge
  std::wstring id;
  std::wstring titre;
  std::wstring texte;
};

// L'appli et « --rappels » peuvent tourner en même temps.
class Verrou {
 public:
  Verrou() : mutex_(::CreateMutexW(nullptr, FALSE, L"Local\\TachesMemosRappels")) {
    if (mutex_) ::WaitForSingleObject(mutex_, 10000);
  }
  ~Verrou() {
    if (mutex_) {
      ::ReleaseMutex(mutex_);
      ::CloseHandle(mutex_);
    }
  }
  Verrou(const Verrou&) = delete;
  Verrou& operator=(const Verrou&) = delete;

 private:
  HANDLE mutex_;
};

// Chaîne COM libérée automatiquement.
class Bstr {
 public:
  explicit Bstr(const std::wstring& s) : valeur_(::SysAllocString(s.c_str())) {}
  ~Bstr() { ::SysFreeString(valeur_); }
  Bstr(const Bstr&) = delete;
  Bstr& operator=(const Bstr&) = delete;
  operator BSTR() const { return valeur_; }

 private:
  BSTR valeur_;
};

std::filesystem::path Dossier() {
  PWSTR chemin = nullptr;
  std::filesystem::path dossier;
  if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &chemin))) {
    dossier = std::filesystem::path(chemin) / L"TachesMemos";
  }
  ::CoTaskMemFree(chemin);
  return dossier;
}

std::filesystem::path Fichier() { return Dossier() / L"rappels.json"; }

std::wstring Executable() {
  std::wstring chemin(MAX_PATH, L'\0');
  for (;;) {
    const DWORD n = ::GetModuleFileNameW(nullptr, chemin.data(),
                                         static_cast<DWORD>(chemin.size()));
    if (n < chemin.size()) {
      chemin.resize(n);
      return chemin;
    }
    chemin.resize(chemin.size() * 2);
  }
}

// Heure locale, avec les secondes : aaaa-MM-jjTHH:mm:ss. Ce format se compare
// comme du texte.
std::wstring Heure(unsigned secondes_en_plus = 0) {
  SYSTEMTIME st;
  ::GetLocalTime(&st);
  FILETIME ft;
  ::SystemTimeToFileTime(&st, &ft);
  ULARGE_INTEGER t{};
  t.LowPart = ft.dwLowDateTime;
  t.HighPart = ft.dwHighDateTime;
  t.QuadPart += secondes_en_plus * 10000000ULL;
  ft.dwLowDateTime = t.LowPart;
  ft.dwHighDateTime = t.HighPart;
  ::FileTimeToSystemTime(&ft, &st);
  wchar_t texte[32];
  swprintf_s(texte, L"%04u-%02u-%02uT%02u:%02u:%02u", st.wYear, st.wMonth, st.wDay,
             st.wHour, st.wMinute, st.wSecond);
  return texte;
}

bool Passe(const Rappel& r, const std::wstring& maintenant) {
  return r.quand + L":00" <= maintenant;
}

// Texte placé dans du XML ; les caractères de contrôle y sont interdits.
std::wstring Xml(const std::wstring& s) {
  std::wstring r;
  for (const wchar_t c : s) {
    switch (c) {
      case L'&': r += L"&amp;"; break;
      case L'<': r += L"&lt;"; break;
      case L'>': r += L"&gt;"; break;
      case L'"': r += L"&quot;"; break;
      default: r += (c < 0x20 || c >= 0xFFFE) ? L' ' : c;
    }
  }
  return r;
}

std::vector<Rappel> Lire() {
  std::vector<Rappel> liste;
  std::ifstream f(Fichier(), std::ios::binary);
  if (!f) return liste;
  const std::string contenu((std::istreambuf_iterator<char>(f)),
                            std::istreambuf_iterator<char>());
  try {
    for (const auto& v : JsonArray::Parse(winrt::to_hstring(contenu))) {
      const JsonObject o = v.GetObject();
      liste.push_back({std::wstring(o.GetNamedString(L"quand")),
                       std::wstring(o.GetNamedString(L"id")),
                       std::wstring(o.GetNamedString(L"titre")),
                       std::wstring(o.GetNamedString(L"texte"))});
    }
  } catch (const winrt::hresult_error&) {
    // Liste illisible : l'appli l'écrira de nouveau à sa prochaine ouverture.
    liste.clear();
  }
  return liste;
}

// Fichier écrit à côté puis renommé : jamais à moitié écrit.
void Ecrire(const std::string& json) {
  std::error_code erreur;
  std::filesystem::create_directories(Dossier(), erreur);
  const std::filesystem::path essai = Dossier() / L"rappels.tmp";
  {
    std::ofstream f(essai, std::ios::binary | std::ios::trunc);
    f << json;
    f.close();
    if (!f) winrt::throw_hresult(E_FAIL);
  }
  winrt::check_bool(::MoveFileExW(essai.c_str(), Fichier().c_str(),
                                  MOVEFILE_REPLACE_EXISTING));
}

std::string EnJson(const std::vector<Rappel>& liste) {
  JsonArray a;
  for (const Rappel& r : liste) {
    JsonObject o;
    const auto texte = [](const std::wstring& s) {
      return winrt::Windows::Data::Json::JsonValue::CreateStringValue(s);
    };
    o.Insert(L"quand", texte(r.quand));
    o.Insert(L"id", texte(r.id));
    o.Insert(L"titre", texte(r.titre));
    o.Insert(L"texte", texte(r.texte));
    a.Append(o);
  }
  return winrt::to_string(a.Stringify());
}

void EcrireRegistre(const std::wstring& cle, const wchar_t* nom,
                    const std::wstring& valeur) {
  winrt::check_win32(::RegSetKeyValueW(
      HKEY_CURRENT_USER, cle.c_str(), nom, REG_SZ, valeur.c_str(),
      static_cast<DWORD>((valeur.size() + 1) * sizeof(wchar_t))));
}

// Windows n'affiche les notifications d'une appli que si elle est déclarée :
// nom, icône, et adresse « taches-memos: » ouverte par un clic.
void Declarer(const std::wstring& nom) {
  const std::wstring exe = Executable();
  const std::filesystem::path icone =
      std::filesystem::path(exe).parent_path() / L"data" / L"notification.png";
  EcrireRegistre(kCleAppli, L"DisplayName", nom);
  EcrireRegistre(kCleAppli, L"IconUri", icone.wstring());
  EcrireRegistre(kCleLien, nullptr, L"URL:" + nom);
  EcrireRegistre(kCleLien, L"URL Protocol", L"");
  EcrireRegistre(std::wstring(kCleLien) + L"\\shell\\open\\command", nullptr,
                 L"\"" + exe + L"\" \"%1\"");
}

void Afficher(const Rappel& r) {
  const std::wstring lien =
      kLien + std::wstring(Uri::EscapeComponent(r.id));
  XmlDocument xml;
  xml.LoadXml(L"<toast activationType=\"protocol\" launch=\"" + Xml(lien) +
              L"\"><visual><binding template=\"ToastGeneric\"><text>" +
              Xml(r.titre) + L"</text><text>" + Xml(r.texte) +
              L"</text></binding></visual>"
              L"<audio src=\"ms-winsoundevent:Notification.Reminder\"/></toast>");
  ToastNotification toast(xml);
  // Une seule notification par tâche : la suivante remplace la précédente.
  // Windows limite l'étiquette à 64 caractères.
  toast.Tag(r.id.substr(0, 64));
  toast.Group(kGroupe);
  ToastNotificationManager::CreateToastNotifier(kAppId).Show(toast);
}

// Un échec (notifications coupées…) ne doit pas empêcher les suivantes.
void AfficherDerniers(const std::vector<Rappel>& passes) {
  // PC éteint pendant plusieurs rappels d'une même tâche : seul le dernier est
  // affiché.
  std::map<std::wstring, Rappel> derniers;
  for (const Rappel& r : passes) derniers[r.id] = r;
  for (const auto& [id, r] : derniers) {
    try {
      Afficher(r);
    } catch (const winrt::hresult_error&) {
    }
  }
}

void RetirerNotifications(const std::vector<std::wstring>& actives) {
  try {
    const auto historique = ToastNotificationManager::History();
    for (const ToastNotification& t : historique.GetHistory(kAppId)) {
      const std::wstring id(t.Tag());
      if (std::none_of(actives.begin(), actives.end(), [&](const std::wstring& a) {
            return a.substr(0, 64) == id;
          })) {
        historique.Remove(id, kGroupe, kAppId);
      }
    }
  } catch (const winrt::hresult_error&) {
    // Aucune notification affichée jusqu'ici.
  }
}

std::wstring Utilisateur() {
  wchar_t nom[512];
  ULONG taille = ARRAYSIZE(nom);
  winrt::check_bool(::GetUserNameExW(NameSamCompatible, nom, &taille) != 0);
  return nom;
}

// Le dossier du Planificateur est commun à tous les utilisateurs du PC : une
// tâche par personne.
std::wstring NomTache() {
  std::wstring nom = L"TachesMemos rappels " + Utilisateur();
  std::replace(nom.begin(), nom.end(), L'\\', L'-');
  return nom;
}

winrt::com_ptr<ITaskFolder> Planificateur() {
  const auto service = winrt::create_instance<ITaskService>(CLSID_TaskScheduler);
  VARIANT vide;
  ::VariantInit(&vide);
  winrt::check_hresult(service->Connect(vide, vide, vide, vide));
  winrt::com_ptr<ITaskFolder> racine;
  winrt::check_hresult(service->GetFolder(Bstr(L"\\"), racine.put()));
  return racine;
}

void Armer(const std::vector<Rappel>& liste) {
  const auto racine = Planificateur();
  const Bstr nom(NomTache());
  if (liste.empty()) {
    racine->DeleteTask(nom, 0);  // absente : rien à faire
    return;
  }
  // Une heure déjà atteinte pendant l'enregistrement ne se déclencherait pas.
  const std::wstring quand = std::max(liste.front().quand + L":00", Heure(5));
  const std::wstring xml =
      L"<Task version=\"1.2\" "
      L"xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\">"
      L"<Triggers><TimeTrigger><StartBoundary>" + quand +
      L"</StartBoundary></TimeTrigger></Triggers>"
      L"<Principals><Principal id=\"Utilisateur\"><UserId>" + Xml(Utilisateur()) +
      L"</UserId><LogonType>InteractiveToken</LogonType>"
      L"<RunLevel>LeastPrivilege</RunLevel></Principal></Principals>"
      L"<Settings><MultipleInstancesPolicy>Queue</MultipleInstancesPolicy>"
      L"<DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>"
      L"<StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>"
      L"<StartWhenAvailable>true</StartWhenAvailable>"
      L"<ExecutionTimeLimit>PT5M</ExecutionTimeLimit></Settings>"
      L"<Actions Context=\"Utilisateur\"><Exec><Command>" + Xml(Executable()) +
      L"</Command><Arguments>" + kOptionDeclencher +
      L"</Arguments></Exec></Actions></Task>";
  VARIANT vide;
  ::VariantInit(&vide);
  winrt::com_ptr<IRegisteredTask> tache;
  winrt::check_hresult(racine->RegisterTask(nom, Bstr(xml), TASK_CREATE_OR_UPDATE,
                                            vide, vide, TASK_LOGON_INTERACTIVE_TOKEN,
                                            vide, tache.put()));
}

void DeclencherVerrouille() {
  const std::wstring maintenant = Heure();
  std::vector<Rappel> passes;
  std::vector<Rappel> suivants;
  for (Rappel& r : Lire()) {
    (Passe(r, maintenant) ? passes : suivants).push_back(std::move(r));
  }
  if (!passes.empty()) {
    Ecrire(EnJson(suivants));
    AfficherDerniers(passes);
  }
  Armer(suivants);
}

}  // namespace

void Programmer(const std::string& liste, const std::vector<std::string>& actives,
                const std::string& nom) {
  const Verrou verrou;
  std::error_code erreur;
  // Aucun rappel, ni maintenant ni avant : ne rien inscrire dans Windows.
  if (actives.empty() && !std::filesystem::exists(Fichier(), erreur)) return;
  Declarer(std::wstring(winrt::to_hstring(nom)));
  std::vector<std::wstring> ids;
  for (const std::string& a : actives) ids.emplace_back(winrt::to_hstring(a));

  // Appli ouverte avant que le Planificateur ait rattrapé un rappel manqué :
  // ce rappel ne doit pas être perdu.
  const std::wstring maintenant = Heure();
  std::vector<Rappel> dus;
  for (Rappel& r : Lire()) {
    if (Passe(r, maintenant) && std::find(ids.begin(), ids.end(), r.id) != ids.end()) {
      dus.push_back(std::move(r));
    }
  }
  Ecrire(liste);
  RetirerNotifications(ids);
  AfficherDerniers(dus);
  DeclencherVerrouille();
}

void Declencher() {
  const Verrou verrou;
  DeclencherVerrouille();
}

void Retirer() {
  const Verrou verrou;
  try {
    Planificateur()->DeleteTask(Bstr(NomTache()), 0);
  } catch (const winrt::hresult_error&) {
  }
  RetirerNotifications({});
  ::RegDeleteTreeW(HKEY_CURRENT_USER, kCleAppli);
  ::RegDeleteTreeW(HKEY_CURRENT_USER, kCleLien);
  std::error_code erreur;
  std::filesystem::remove(Fichier(), erreur);
  std::filesystem::remove(Dossier(), erreur);  // seulement s'il est vide
}

bool Autorises() {
  try {
    return ToastNotificationManager::CreateToastNotifier(kAppId).Setting() ==
           NotificationSetting::Enabled;
  } catch (const winrt::hresult_error&) {
    return true;  // appli pas encore déclarée : rien n'est bloqué
  }
}

void OuvrirReglages() {
  ::ShellExecuteW(nullptr, L"open", L"ms-settings:notifications", nullptr, nullptr,
                  SW_SHOWNORMAL);
}

std::wstring TacheDuLien(const std::wstring& lien) {
  const std::wstring debut(kLien);
  if (lien.compare(0, debut.size(), debut) != 0) return L"";
  try {
    return std::wstring(Uri::UnescapeComponent(lien.substr(debut.size())));
  } catch (const winrt::hresult_error&) {
    return L"";
  }
}

}  // namespace rappels
