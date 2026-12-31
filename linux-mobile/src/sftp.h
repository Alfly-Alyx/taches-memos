#pragma once
#include "stockage.h"

typedef struct _LIBSSH2_SESSION LIBSSH2_SESSION;
typedef struct _LIBSSH2_SFTP LIBSSH2_SFTP;

/// SFTP par libssh2. La connexion s'ouvre au premier appel et se ferme avec
/// l'objet : elle ne reste pas ouverte entre deux synchronisations.
class StockageSftp : public Stockage {
public:
    explicit StockageSftp(Compte &compte) : m_compte(compte) {}
    ~StockageSftp() override;
    void verifier() override;
    QStringList lister(const QString &dossier) override;
    std::optional<QByteArray> lire(const QString &chemin) override;
    void ecrire(const QString &chemin, const QByteArray &donnees) override;

private:
    void connecter();
    void ouvrirSocket();
    void authentifier();
    void fermer();
    [[noreturn]] void echec(const QString &quoi);
    bool absent() const;
    bool existe(const QByteArray &chemin);
    void creerDossiers(const QString &chemin);
    void parcourir(const QString &dossier, QStringList &r);
    void ecrireFichier(const QByteArray &chemin, const QByteArray &donnees);
    static QString complet(const QString &chemin);

    Compte &m_compte;
    int m_socket = -1;
    LIBSSH2_SESSION *m_session = nullptr;
    LIBSSH2_SFTP *m_sftp = nullptr;
};
