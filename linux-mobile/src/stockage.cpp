#include "stockage.h"
#include "erreurs.h"
#include "langue.h"
#include "sftp.h"
#include "webdav.h"

#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QUrl>

void StockageDossier::verifier()
{
    if (!QDir().mkpath(m_racine))
        throw ErreurStockage(m_racine);
}

QStringList StockageDossier::lister(const QString &dossier)
{
    QStringList r;
    const QDir racine(m_racine);
    QDirIterator it(racine.filePath(dossier), QDir::Files | QDir::Hidden, QDirIterator::Subdirectories);
    while (it.hasNext())
        r << racine.relativeFilePath(it.next());
    r.sort();
    return r;
}

std::optional<QByteArray> StockageDossier::lire(const QString &chemin)
{
    QFile f(QDir(m_racine).filePath(chemin));
    if (!f.open(QIODevice::ReadOnly))
        return std::nullopt;
    return f.readAll();
}

void StockageDossier::ecrire(const QString &chemin, const QByteArray &donnees)
{
    const QString cible = QDir(m_racine).filePath(chemin);
    QDir().mkpath(QFileInfo(cible).path());
    QSaveFile f(cible);
    if (!f.open(QIODevice::WriteOnly) || f.write(donnees) != donnees.size() || !f.commit())
        throw ErreurStockage(f.errorString());
}

QString sansAccents(const QString &s)
{
    static const QString de = QStringLiteral("àâäáãåçéèêëíìîïñóòôöõúùûüýÿ");
    static const QString vers = QStringLiteral("aaaaaaceeeeiiiinooooouuuuyy");
    QString r;
    for (const QChar c : s.toLower()) {
        const qsizetype k = de.indexOf(c);
        if (c == u'œ')
            r += u"oe";
        else if (c == u'æ')
            r += u"ae";
        else
            r += k < 0 ? c : vers[k];
    }
    return r;
}

QString dossierPseudo(const QString &pseudo)
{
    static const QRegularExpression autres("[^a-z0-9]+"), bords("^-|-$");
    QString s = sansAccents(pseudo.trimmed());
    s.replace(autres, "-");
    s.remove(bords);
    return s.left(40);
}

QString nettoyerHote(const QString &saisie)
{
    static const QRegularExpression schema("^[a-zA-Z][a-zA-Z0-9+.-]*://"), port(":\\d*$"),
        points("\\.+$"), ovh("^net2ftp\\.(cluster\\d+\\.hosting\\.ovh\\.net)$");
    QString h = saisie.trimmed().remove(schema);
    h = h.section('/', 0, 0);
    h = h.mid(h.lastIndexOf('@') + 1).remove(port).remove(points).toLower();
    const auto m = ovh.match(h);
    return m.hasMatch() ? "ftp." + m.captured(1) : h;
}

QString Compte::texte() const
{
    const QString serveur = type == Sftp ? hote
                                         : QUrl(adresse.contains("://") ? adresse : "https://" + adresse).host();
    const QString nom = type == Sftp ? "SFTP" : type == WebDav ? "WebDAV" : type == Nextcloud ? "Nextcloud" : "Dossier";
    return QString("%1 · %2 · %3@%4").arg(pseudo, nom, identifiant, serveur);
}

QString Compte::secretAcces() const
{
    switch (type) {
    case Sftp:
        if (!clePrivee.isEmpty())
            return "sftp-cle\n" + QString(clePrivee).replace("\r\n", "\n").trimmed();
        return "sftp-mdp\n" + motDePasse;
    case Nextcloud:
        return "nextcloud\n" + motDePasse;
    case WebDav:
        return "webdav\n" + motDePasse;
    case Dossier:
        break;
    }
    return "sans-secret\nlocalFolder";
}

QString Compte::versJson() const
{
    const QJsonObject o{{"type", int(type)},       {"hote", hote},
                        {"port", port},            {"adresse", adresse},
                        {"identifiant", identifiant}, {"pseudo", pseudo},
                        {"empreinte", empreinte}};
    return QString::fromUtf8(QJsonDocument(o).toJson(QJsonDocument::Compact));
}

Compte Compte::depuisJson(const QString &json)
{
    const QJsonObject o = QJsonDocument::fromJson(json.toUtf8()).object();
    Compte c;
    c.type = Type(o["type"].toInt());
    c.hote = o["hote"].toString();
    c.port = o["port"].toInt(22);
    c.adresse = o["adresse"].toString();
    c.identifiant = o["identifiant"].toString();
    c.pseudo = o["pseudo"].toString();
    c.empreinte = o["empreinte"].toString();
    return c;
}

namespace {
/// Limite un stockage au dossier d'une personne.
class SousDossier : public Stockage {
public:
    SousDossier(std::unique_ptr<Stockage> dedans, QString dossier)
        : m_dedans(std::move(dedans)), m_debut(std::move(dossier) + "/") {}
    void verifier() override { m_dedans->verifier(); }
    QStringList lister(const QString &dossier) override
    {
        QStringList r;
        for (const QString &f : m_dedans->lister(m_debut + dossier))
            if (f.startsWith(m_debut))
                r << f.mid(m_debut.size());
        return r;
    }
    std::optional<QByteArray> lire(const QString &c) override { return m_dedans->lire(m_debut + c); }
    void ecrire(const QString &c, const QByteArray &d) override { m_dedans->ecrire(m_debut + c, d); }

private:
    std::unique_ptr<Stockage> m_dedans;
    QString m_debut;
};
}

std::unique_ptr<Stockage> ouvrirStockage(Compte &c)
{
    std::unique_ptr<Stockage> s;
    switch (c.type) {
    case Compte::Sftp:
        s = std::make_unique<StockageSftp>(c);
        break;
    case Compte::WebDav:
    case Compte::Nextcloud:
        s = std::make_unique<StockageWebDav>(c);
        break;
    case Compte::Dossier:
        s = std::make_unique<StockageDossier>(c.adresse);
        break;
    }
    const QString p = dossierPseudo(c.pseudo);
    if (p.isEmpty()) {
        if (!c.pseudo.trimmed().isEmpty())
            throw ErreurStockage(tr_("Le pseudo doit contenir au moins une lettre ou un chiffre."));
        return s;
    }
    return std::make_unique<SousDossier>(std::move(s), "personnes/" + p);
}
