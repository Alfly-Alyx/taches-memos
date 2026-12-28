#include "instance_unique.h"

#include <shellapi.h>

#include <filesystem>
#include <system_error>

#include "rappels.h"

namespace {

constexpr wchar_t kMutex[] = L"Local\\TachesMemosFenetre";
constexpr wchar_t kMarque[] = L"TachesMemosFenetre";
constexpr ULONG_PTR kSignature = 0x544D3031;  // « TM01 »

BOOL CALLBACK Chercher(HWND fenetre, LPARAM resultat) {
  if (::GetPropW(fenetre, kMarque) == nullptr) return TRUE;
  *reinterpret_cast<HWND*>(resultat) = fenetre;
  return FALSE;
}

// Le message : la tâche, puis un fichier par ligne (un retour à la ligne est
// interdit dans un nom de fichier Windows).
std::wstring EnTexte(const Demande& d) {
  std::wstring s = d.tache;
  for (const std::wstring& f : d.fichiers) s += L"\n" + f;
  return s;
}

}  // namespace

Demande LireLigneDeCommande() {
  Demande d;
  int n = 0;
  wchar_t** args = ::CommandLineToArgvW(::GetCommandLineW(), &n);
  if (args == nullptr) return d;
  for (int i = 1; i < n; i++) {
    const std::wstring arg = args[i];
    if (const std::wstring id = rappels::TacheDuLien(arg); !id.empty()) {
      d.tache = id;
      continue;
    }
    std::error_code erreur;
    const std::filesystem::path chemin = std::filesystem::absolute(arg, erreur);
    if (!erreur && std::filesystem::is_regular_file(chemin, erreur)) {
      d.fichiers.push_back(chemin.wstring());
    }
  }
  ::LocalFree(args);
  return d;
}

bool ConfierALaPremiere(const Demande& demande) {
  // Gardé jusqu'à la fin du programme.
  const HANDLE mutex = ::CreateMutexW(nullptr, FALSE, kMutex);
  if (mutex == nullptr || ::GetLastError() != ERROR_ALREADY_EXISTS) return false;
  // La première démarre peut-être encore : sa fenêtre est attendue 5 s.
  HWND premiere = nullptr;
  for (int i = 0; i < 50 && premiere == nullptr; i++) {
    if (i > 0) ::Sleep(100);
    ::EnumWindows(Chercher, reinterpret_cast<LPARAM>(&premiere));
  }
  if (premiere == nullptr) return false;
  DWORD processus = 0;
  ::GetWindowThreadProcessId(premiere, &processus);
  ::AllowSetForegroundWindow(processus);
  std::wstring texte = EnTexte(demande);
  COPYDATASTRUCT message{};
  message.dwData = kSignature;
  message.cbData = static_cast<DWORD>(texte.size() * sizeof(wchar_t));
  message.lpData = texte.data();
  DWORD_PTR recu = 0;
  return ::SendMessageTimeoutW(premiere, WM_COPYDATA, 0,
                               reinterpret_cast<LPARAM>(&message), SMTO_NORMAL,
                               10000, &recu) != 0 &&
         recu == TRUE;
}

void Marquer(HWND fenetre) {
  ::SetPropW(fenetre, kMarque, reinterpret_cast<HANDLE>(1));
}

std::optional<Demande> LireMessage(LPARAM lparam) {
  const auto* message = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
  if (message == nullptr || message->dwData != kSignature) return std::nullopt;
  const std::wstring texte(static_cast<const wchar_t*>(message->lpData),
                           message->cbData / sizeof(wchar_t));
  Demande d;
  size_t debut = texte.find(L'\n');
  d.tache = texte.substr(0, debut);
  while (debut != std::wstring::npos) {
    const size_t fin = texte.find(L'\n', ++debut);
    d.fichiers.push_back(texte.substr(
        debut, fin == std::wstring::npos ? fin : fin - debut));
    debut = fin;
  }
  return d;
}
