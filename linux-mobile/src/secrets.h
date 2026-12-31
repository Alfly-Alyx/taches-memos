#pragma once
#include <QString>

/// Secrets du compte, dans le trousseau du système (Secret Service :
/// GNOME Keyring sous Phosh, KWallet sous Plasma). Jamais dans la base.
namespace Secrets {
QString lire(const QString &cle);
/// Vide : efface. Lève Erreur si le trousseau refuse.
void ecrire(const QString &cle, const QString &valeur);
}
