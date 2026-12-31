#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <winrt/base.h>

#include "flutter_window.h"
#include "instance_unique.h"
#include "rappels.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // Lancé par le Planificateur de Windows ou par la désinstallation : pas de
  // fenêtre.
  std::wstring options = command_line;
  // Selon le mode de lancement, Windows ajoute une espace à la fin.
  options.erase(options.find_last_not_of(L' ') + 1);
  if (options == rappels::kOptionDeclencher || options == rappels::kOptionRetirer) {
    int code = EXIT_SUCCESS;
    try {
      if (options == rappels::kOptionRetirer) {
        rappels::Retirer();
      } else {
        rappels::Declencher();
      }
    } catch (const winrt::hresult_error &e) {
      code = e.code();
    }
    ::CoUninitialize();
    return code;
  }

  Demande demande = LireLigneDeCommande();
#ifdef NDEBUG
  // Pas en mode débogage : les essais se lancent à côté de l'appli installée.
  if (ConfierALaPremiere(demande)) {
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }
#endif

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project, std::move(demande));
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"T\u00e2ches et m\u00e9mos", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
