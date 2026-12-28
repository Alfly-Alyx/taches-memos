#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "instance_unique.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  // |demande| : tâche ou fichiers à ouvrir au lancement.
  FlutterWindow(const flutter::DartProject& project, Demande demande);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  using Canal = flutter::MethodChannel<flutter::EncodableValue>;

  // Canaux « rappels », « partage » et « reseau », comme MainActivity.kt.
  void OuvrirCanaux();

  // Demande d'un second lancement de l'appli.
  void Recevoir(Demande demande);

  // Tâche et fichiers à ouvrir, pas encore lus par Flutter.
  Demande demande_;
  std::unique_ptr<Canal> rappels_;
  std::unique_ptr<Canal> partage_;
  std::unique_ptr<Canal> reseau_;

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
