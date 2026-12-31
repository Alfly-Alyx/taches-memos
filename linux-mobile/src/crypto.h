#pragma once
#include <QByteArray>
#include <QJsonObject>
#include <QString>

/// Paramètres Argon2id, en clair dans `espace.json`.
struct ParametresCle {
    QByteArray sel;
    int memoireKio = 19456;
    int iterations = 2;
    int parallelisme = 1;

    static ParametresCle nouveaux();
    static ParametresCle depuisJson(const QJsonObject &j);
    QJsonObject versJson() const;
};

QByteArray octetsAleatoires(int n);

/// Chiffrement des fichiers de synchronisation (AES-256-GCM), identique à
/// celui de l'appli Android et Windows (lib/sync/crypto.dart) :
/// `TM1` | nonce (12) | données chiffrées | code d'authentification (16).
/// Le chemin du fichier est authentifié.
class Chiffreur {
public:
    Chiffreur() = default;
    explicit Chiffreur(QByteArray cle) : m_cle(std::move(cle)) {}
    static Chiffreur deriver(const QString &secret, const ParametresCle &p);

    const QByteArray &cle() const { return m_cle; }
    bool valide() const { return m_cle.size() == 32; }
    QByteArray chiffrer(const QByteArray &clair, const QString &chemin) const;
    QByteArray dechiffrer(const QByteArray &donnees, const QString &chemin) const;

private:
    QByteArray m_cle;
};
