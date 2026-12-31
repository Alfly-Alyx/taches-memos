#include "webdav.h"
#include "erreurs.h"
#include "langue.h"

#include <QEventLoop>
#include <QNetworkReply>
#include <QUuid>
#include <QXmlStreamReader>

StockageWebDav::StockageWebDav(const Compte &compte) : m_compte(compte)
{
    QString a = compte.adresse.trimmed();
    if (!a.contains("://"))
        a = "https://" + a;
    if (!a.endsWith('/'))
        a += '/';
    const QUrl u(a);
    // Le mot de passe partirait en clair ; http n'est admis qu'en local.
    if (!u.isValid() || (u.scheme() != u"https" && u.host() != u"127.0.0.1" && u.host() != u"localhost"))
        throw ErreurStockage(tr_("L'adresse du serveur doit commencer par https://"));
    m_base = u.toEncoded();
    if (compte.type == Compte::Nextcloud && !u.path().contains("/remote.php/") && !u.path().contains("/dav"))
        m_base += "remote.php/dav/files/" + QUrl::toPercentEncoding(compte.identifiant) + "/";
}

QUrl StockageWebDav::url(const QString &chemin, bool dossier) const
{
    QByteArray e = m_base;
    const QStringList parties = (QString(Compte::kDossier) + "/" + chemin).split('/', Qt::SkipEmptyParts);
    for (qsizetype i = 0; i < parties.size(); ++i)
        e += (i ? "/" : "") + QUrl::toPercentEncoding(parties[i]);
    return QUrl::fromEncoded(dossier ? e + "/" : e);
}

StockageWebDav::Reponse StockageWebDav::envoyer(const QByteArray &methode, const QUrl &url,
                                                const QByteArray &corps,
                                                const QList<QPair<QByteArray, QByteArray>> &entetes)
{
    QNetworkRequest q(url);
    q.setTransferTimeout(60000);
    q.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    q.setRawHeader("Authorization",
                   "Basic " + (m_compte.identifiant + ":" + m_compte.motDePasse).toUtf8().toBase64());
    for (const auto &e : entetes)
        q.setRawHeader(e.first, e.second);
    std::unique_ptr<QNetworkReply> r(m_http.sendCustomRequest(q, methode, corps));
    if (!r->isFinished()) {
        QEventLoop boucle;
        QObject::connect(r.get(), &QNetworkReply::finished, &boucle, &QEventLoop::quit);
        boucle.exec();
    }
    const QVariant code = r->attribute(QNetworkRequest::HttpStatusCodeAttribute);
    if (!code.isValid())
        throw ErreurStockage(tr_("Serveur injoignable (%1) : %2").arg(url.host(), r->errorString()));
    // Coupé en route : le corps est incomplet, ce n'est pas un fichier abîmé.
    if (code.toInt() < 300 && r->error() != QNetworkReply::NoError)
        throw ErreurStockage(tr_("Serveur injoignable (%1) : %2").arg(url.host(), r->errorString()));
    return {code.toInt(), r->readAll()};
}

void StockageWebDav::controler(const Reponse &r, const QString &quoi, int accepte) const
{
    if ((r.code >= 200 && r.code < 300) || r.code == accepte)
        return;
    if (r.code == 401)
        throw ErreurStockage(
            m_compte.type == Compte::Nextcloud
                ? tr_("Identifiant ou mot de passe refusé. Avec Nextcloud, utilisez un mot de passe "
                      "d'application (Paramètres › Sécurité).")
                : tr_("Identifiant ou mot de passe refusé."));
    if (r.code == 507)
        throw ErreurStockage(tr_("Espace de stockage plein."));
    throw ErreurStockage(tr_("Erreur du serveur (%1) : %2").arg(r.code).arg(quoi));
}

void StockageWebDav::creerDossiers(const QString &chemin)
{
    QStringList parties = chemin.split('/', Qt::SkipEmptyParts);
    parties.prepend({});
    QString courant;
    for (const QString &p : parties) {
        courant += (courant.isEmpty() ? "" : "/") + p;
        if (m_connus.contains(courant))
            continue;
        // 405 : existe déjà.
        controler(envoyer("MKCOL", url(courant, true)), tr_("création du dossier"), 405);
        m_connus.insert(courant);
    }
}

void StockageWebDav::verifier()
{
    creerDossiers({});
    const QString essai = ".essai-" + QUuid::createUuid().toString(QUuid::WithoutBraces);
    ecrire(essai, "ok");
    controler(envoyer("DELETE", url(essai)), essai, 404);
}

QStringList StockageWebDav::lister(const QString &dossier)
{
    QStringList r;
    parcourir(dossier, r);
    r.sort();
    return r;
}

void StockageWebDav::parcourir(const QString &dossier, QStringList &r)
{
    const QUrl u = url(dossier, true);
    const Reponse rep = envoyer("PROPFIND", u,
                                "<?xml version=\"1.0\"?><d:propfind xmlns:d=\"DAV:\"><d:prop>"
                                "<d:resourcetype/></d:prop></d:propfind>",
                                {{"Depth", "1"}, {"Content-Type", "application/xml"}});
    if (rep.code == 404)
        return;
    controler(rep, tr_("liste de %1").arg(dossier));
    const auto net = [](QString p) {
        while (p.endsWith('/'))
            p.chop(1);
        return p;
    };
    const QString soi = net(u.path(QUrl::FullyDecoded));
    QStringList sous;
    QXmlStreamReader x(rep.corps);
    QString href;
    bool estDossier = false;
    while (!x.atEnd()) {
        x.readNext();
        if (x.namespaceUri() != u"DAV:")
            continue;
        if (x.isStartElement()) {
            if (x.name() == u"response") {
                href.clear();
                estDossier = false;
            } else if (x.name() == u"href" && href.isEmpty()) {
                href = x.readElementText();
            } else if (x.name() == u"collection") {
                estDossier = true;
            }
        } else if (x.isEndElement() && x.name() == u"response") {
            const QString p = net(QUrl::fromEncoded(href.toUtf8()).path(QUrl::FullyDecoded));
            if (p == soi || p.isEmpty())
                continue;
            const QString nom = p.section('/', -1);
            const QString rel = dossier.isEmpty() ? nom : net(dossier) + "/" + nom;
            if (estDossier)
                sous << rel;
            else if (!nom.endsWith(".tmp") && !nom.startsWith(".essai-"))
                r << rel;
        }
    }
    if (x.hasError())
        throw ErreurStockage(tr_("Réponse du serveur illisible : %1").arg(x.errorString()));
    for (const QString &s : sous)
        parcourir(s, r);
}

std::optional<QByteArray> StockageWebDav::lire(const QString &chemin)
{
    const Reponse r = envoyer("GET", url(chemin));
    if (r.code == 404)
        return std::nullopt;
    controler(r, chemin);
    return r.corps;
}

void StockageWebDav::ecrire(const QString &chemin, const QByteArray &donnees)
{
    creerDossiers(chemin.contains('/') ? chemin.section('/', 0, -2) : QString());
    const QString tmp = chemin + "." + QUuid::createUuid().toString(QUuid::WithoutBraces).left(8) + ".tmp";
    controler(envoyer("PUT", url(tmp), donnees, {{"Content-Type", "application/octet-stream"}}), chemin);
    const Reponse m = envoyer("MOVE", url(tmp), {},
                              {{"Destination", url(chemin).toEncoded()}, {"Overwrite", "T"}});
    if (m.code >= 300)
        envoyer("DELETE", url(tmp));
    controler(m, chemin);
}
