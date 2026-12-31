#pragma once
#include "base.h"
#include "crypto.h"
#include "stockage.h"

/// Espace de données d'une personne, décrit par `espace.json` : clé tirée au
/// hasard, verrouillée par l'accès au serveur (lib/sync/space.dart).
struct Espace {
    QString id;
    Chiffreur chiffreur;
    bool cree = false;
};

/// Ouvre l'espace, ou le crée si le dossier est vide. [cleConnue] : clé déjà
/// sur cet appareil pour [idConnu], reverrouillée si le mot de passe a changé.
Espace ouvrirEspace(Stockage &s, const QString &secret, const QByteArray &cleConnue = {},
                    const QString &idConnu = {});

struct Bilan {
    int envoyes = 0;
    int recus = 0;
    int illisibles = 0;
    bool versionPlusRecente = false;
};

/// Synchronisation par journaux, au format de lib/sync/sync_engine.dart :
/// chaque appareil n'écrit que dans `journaux/<appareil>/`.
Bilan synchroniser(Stockage &s, Base &base, const Chiffreur &c, const QString &appareil);
