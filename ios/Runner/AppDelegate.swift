import Flutter
import Network
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    exclureDesSauvegardes()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    FlutterMethodChannel(
      name: "fr.alyx.taches_memos/reseau",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    ).setMethodCallHandler { call, result in
      guard call.method == "limitee" else {
        result(FlutterMethodNotImplemented)
        return
      }
      connexionLimitee { limitee in
        DispatchQueue.main.async { result(limitee) }
      }
    }
  }
}

/// Données mobiles, partage de connexion, mode « données réduites » ou pas
/// de réseau : le modèle d'IA (2,7 Go) n'est pas téléchargé tout seul.
private func connexionLimitee(_ reponse: @escaping (Bool) -> Void) {
  let moniteur = NWPathMonitor()
  moniteur.pathUpdateHandler = { chemin in
    moniteur.cancel()
    reponse(chemin.status != .satisfied || chemin.isExpensive || chemin.isConstrained)
  }
  moniteur.start(queue: DispatchQueue(label: "reseau"))
}

/// Tâches, mémos et modèle d'IA restent hors des sauvegardes iCloud, comme
/// sur Android (allowBackup="false").
private func exclureDesSauvegardes() {
  let fichiers = FileManager.default
  guard
    var dossier = try? fichiers.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
  else { return }
  var valeurs = URLResourceValues()
  valeurs.isExcludedFromBackup = true
  try? dossier.setResourceValues(valeurs)
}
