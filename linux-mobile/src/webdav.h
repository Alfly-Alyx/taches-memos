#pragma once
#include "stockage.h"

#include <QNetworkAccessManager>
#include <QSet>
#include <QUrl>

/// Nextcloud ou autre serveur WebDAV, en https avec un certificat reconnu.
class StockageWebDav : public Stockage {
public:
    explicit StockageWebDav(const Compte &compte);
    void verifier() override;
    QStringList lister(const QString &dossier) override;
    std::optional<QByteArray> lire(const QString &chemin) override;
    void ecrire(const QString &chemin, const QByteArray &donnees) override;

private:
    struct Reponse {
        int code;
        QByteArray corps;
    };
    Reponse envoyer(const QByteArray &methode, const QUrl &url, const QByteArray &corps = {},
                    const QList<QPair<QByteArray, QByteArray>> &entetes = {});
    void controler(const Reponse &r, const QString &quoi, int accepte = 0) const;
    QUrl url(const QString &chemin, bool dossier = false) const;
    void creerDossiers(const QString &chemin);
    void parcourir(const QString &dossier, QStringList &r);

    Compte m_compte;
    QByteArray m_base;   ///< adresse encodée du dossier personnel, finie par « / »
    QNetworkAccessManager m_http;
    QSet<QString> m_connus;
};
