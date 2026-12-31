#pragma once
#include <QByteArray>
#include <QList>
#include <QString>
#include <atomic>
#include <memory>
#include <optional>

/// Espace de fichiers distant : mêmes opérations que StorageBackend dans
/// l'appli Android et Windows. Il ne voit que des octets déjà chiffrés.
/// Utilisé depuis le fil de synchronisation seulement (appels bloquants).
class Stockage {
public:
    virtual ~Stockage() = default;
    /// Joignable et accessible en écriture, dossier créé au besoin.
    virtual void verifier() = 0;
    /// Chemins des fichiers sous [dossier], récursivement.
    virtual QStringList lister(const QString &dossier) = 0;
    /// Vide (nullopt) si le fichier n'existe pas.
    virtual std::optional<QByteArray> lire(const QString &chemin) = 0;
    /// Écriture dans un fichier temporaire, puis renommage.
    virtual void ecrire(const QString &chemin, const QByteArray &donnees) = 0;
};

/// Dossier local : essais automatiques seulement.
class StockageDossier : public Stockage {
public:
    explicit StockageDossier(QString racine) : m_racine(std::move(racine)) {}
    void verifier() override;
    QStringList lister(const QString &dossier) override;
    std::optional<QByteArray> lire(const QString &chemin) override;
    void ecrire(const QString &chemin, const QByteArray &donnees) override;

private:
    QString m_racine;
};

struct Compte {
    enum Type { Sftp, WebDav, Nextcloud, Dossier };
    Type type = Sftp;
    QString hote; ///< SFTP
    int port = 22;
    QString adresse; ///< WebDAV et Nextcloud
    QString identifiant;
    QString pseudo;
    QString motDePasse;
    QString clePrivee; ///< SFTP : remplace le mot de passe
    QString phraseCle;
    QString empreinte; ///< clé du serveur SFTP, mémorisée à la 1re connexion

    /// Dossier de l'appli sur le serveur, le même pour tous.
    static constexpr const char *kDossier = "taches-memos";

    QString texte() const;
    /// Secret qui verrouille la clé de l'espace (accessSecret en Dart).
    QString secretAcces() const;
    /// Réglages sans secret, pour la base locale.
    QString versJson() const;
    static Compte depuisJson(const QString &json);
};

/// « https://ftp.exemple.fr/ » → « ftp.exemple.fr ».
QString nettoyerHote(const QString &saisie);
/// « Léa B. » → « lea-b ».
QString dossierPseudo(const QString &pseudo);
/// Minuscules sans accents.
QString sansAccents(const QString &s);

/// Connecteur du compte, limité au sous-dossier du pseudo. L'empreinte vue à
/// la première connexion SFTP est écrite dans [compte].
std::unique_ptr<Stockage> ouvrirStockage(Compte &compte);
