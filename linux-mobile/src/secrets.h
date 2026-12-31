#pragma once
#include <QString>

/// Secrets du compte, dans le trousseau du système (Secret Service :
/// GNOME Keyring sous Phosh, KWallet sous Plasma). Jamais dans la base.
///
/// Un trousseau verrouillé fait afficher par le système une demande de mot
/// de passe : à appeler hors du fil de l'écran, qui se figerait.
namespace Secrets {
/// Vide si rien n'est enregistré. Lève Erreur si le trousseau reste fermé.
QString lire();
/// Vide : efface. Lève Erreur si le trousseau refuse.
void ecrire(const QString &secrets);
/// Abandonne une demande en cours, à la fermeture de l'appli.
void abandonner();
}
