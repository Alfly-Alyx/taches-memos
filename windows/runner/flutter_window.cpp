#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <winrt/base.h>

#include <optional>
#include <utility>

#include "flutter/generated_plugin_registrant.h"
#include "rappels.h"
#include "reseau.h"
#include "utils.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

// Valeur |cle| des arguments d'un appel, ou nullptr.
template <typename T>
const T* Argument(const flutter::MethodCall<EncodableValue>& appel,
                  const char* cle) {
  const auto* args = std::get_if<EncodableMap>(appel.arguments());
  if (args == nullptr) return nullptr;
  const auto it = args->find(EncodableValue(cle));
  return it == args->end() ? nullptr : std::get_if<T>(&it->second);
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             Demande demande)
    : demande_(std::move(demande)), project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  OuvrirCanaux();
  Marquer(GetHandle());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OuvrirCanaux() {
  auto* messager = flutter_controller_->engine()->messenger();
  const auto* codec = &flutter::StandardMethodCodec::GetInstance();

  rappels_ = std::make_unique<Canal>(messager, "fr.alyx.taches_memos/rappels", codec);
  rappels_->SetMethodCallHandler([this](const auto& appel, auto resultat) {
    const std::string& methode = appel.method_name();
    try {
      if (methode == "programmer") {
        const auto* liste = Argument<std::string>(appel, "liste");
        const auto* actives = Argument<EncodableList>(appel, "actives");
        const auto* nom = Argument<std::string>(appel, "appli");
        std::vector<std::string> ids;
        if (actives != nullptr) {
          for (const EncodableValue& v : *actives) {
            if (const auto* id = std::get_if<std::string>(&v)) ids.push_back(*id);
          }
        }
        rappels::Programmer(liste ? *liste : "[]", ids, nom ? *nom : "Taches et memos");
        resultat->Success();
      } else if (methode == "autorise") {
        resultat->Success(EncodableValue(rappels::Autorises()));
      } else if (methode == "demander") {
        rappels::OuvrirReglages();
        resultat->Success();
      } else if (methode == "exacts") {
        // Le Planificateur de Windows n'exige aucune autorisation.
        resultat->Success(EncodableValue(true));
      } else if (methode == "ouverte") {
        const std::wstring id = std::exchange(demande_.tache, L"");
        if (id.empty()) {
          resultat->Success();
        } else {
          resultat->Success(EncodableValue(Utf8FromUtf16(id.c_str())));
        }
      } else {
        resultat->NotImplemented();
      }
    } catch (const winrt::hresult_error& e) {
      resultat->Error("rappels", winrt::to_string(e.message()));
    }
  });

  partage_ = std::make_unique<Canal>(messager, "fr.alyx.taches_memos/partage", codec);
  partage_->SetMethodCallHandler([this](const auto& appel, auto resultat) {
    if (appel.method_name() != "recuperer") {
      resultat->NotImplemented();
      return;
    }
    const auto fichiers = std::exchange(demande_.fichiers, {});
    if (fichiers.empty()) {
      resultat->Success();
      return;
    }
    EncodableList chemins;
    for (const std::wstring& f : fichiers) {
      chemins.push_back(EncodableValue(Utf8FromUtf16(f.c_str())));
    }
    resultat->Success(EncodableValue(EncodableMap{
        {EncodableValue("fichiers"), EncodableValue(chemins)},
    }));
  });

  reseau_ = std::make_unique<Canal>(messager, "fr.alyx.taches_memos/reseau", codec);
  reseau_->SetMethodCallHandler([](const auto& appel, auto resultat) {
    if (appel.method_name() != "limitee") {
      resultat->NotImplemented();
      return;
    }
    resultat->Success(EncodableValue(ConnexionLimitee()));
  });
}

void FlutterWindow::Recevoir(Demande demande) {
  if (::IsIconic(GetHandle())) ::ShowWindow(GetHandle(), SW_RESTORE);
  ::SetForegroundWindow(GetHandle());
  if (!demande.tache.empty()) {
    demande_.tache = std::move(demande.tache);
    rappels_->InvokeMethod("nouvelle", nullptr);
  }
  if (!demande.fichiers.empty()) {
    for (std::wstring& f : demande.fichiers) {
      demande_.fichiers.push_back(std::move(f));
    }
    partage_->InvokeMethod("nouveau", nullptr);
  }
}

void FlutterWindow::OnDestroy() {
  rappels_ = nullptr;
  partage_ = nullptr;
  reseau_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_COPYDATA && flutter_controller_) {
    if (auto demande = LireMessage(lparam)) {
      Recevoir(std::move(*demande));
      return TRUE;
    }
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
