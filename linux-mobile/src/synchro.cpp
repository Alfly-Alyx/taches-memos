#include "synchro.h"
#include "base.h"
#include "erreurs.h"
#include "langue.h"
#include "magasin.h"
#include "moteur.h"
#include "secrets.h"

#include <QEventLoop>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>

namespace {
constexpr int kApresModif = 10 * 1000;
constexpr int kPeriode = 5 * 60 * 1000;
constexpr int kPeriodeMax = 30 * 60 * 1000;

void enregistrerSecrets(const Compte &c, const QByteArray &cle)
{
    Secrets::ecrire(QString::fromUtf8(QJsonDocument(QJsonObject{
        {"cle", QString::fromLatin1(cle.toBase64())},
        {"mot_de_passe", c.motDePasse},
        {"cle_privee", c.clePrivee},
        {"phrase_cle", c.phraseCle}}).toJson(QJsonDocument::Compact)));
}

/// Complète le compte avec ses secrets et rend la clé de l'espace.
QByteArray lireSecrets(Compte &c, bool motDePasseAussi)
{
    const QJsonObject o = QJsonDocument::fromJson(Secrets::lire().toUtf8()).object();
    const QByteArray cle = QByteArray::fromBase64(o["cle"].toString().toLatin1());
    if (cle.size() != 32)
        throw Erreur(tr_("Mot de passe introuvable dans le trousseau : reconnectez le compte."));
    if (motDePasseAussi)
        c.motDePasse = o["mot_de_passe"].toString();
    c.clePrivee = o["cle_privee"].toString();
    c.phraseCle = o["phrase_cle"].toString();
    return cle;
}
}

/// Ce qui passe au fil de synchronisation, et ce qui en revient.
struct Synchro::Travail {
    Compte compte;
    QByteArray cle;
    QString idConnu;
    bool connexion = false;
    /// Compte déjà connecté dont les secrets sont encore dans le trousseau.
    bool lireSecrets = false;
    // Résultat.
    Bilan bilan;
    QString idEspace;
    QString erreur;
};

Synchro::Synchro(Base &base, Magasin &magasin, QString fichierBase, QObject *parent)
    : QObject(parent), m_base(base), m_magasin(magasin), m_fichier(std::move(fichierBase)),
      m_appareil(base.idAppareil())
{
    m_apresModif.setSingleShot(true);
    m_apresModif.setInterval(kApresModif);
    m_periodique.setSingleShot(true);
    // Quelques secondes d'écart sont sans importance : moins de réveils.
    m_periodique.setTimerType(Qt::VeryCoarseTimer);
    connect(&m_apresModif, &QTimer::timeout, this, [this] { synchroniser(); });
    connect(&m_periodique, &QTimer::timeout, this, [this] { synchroniser(); });
    connect(&magasin, &Magasin::modifie, this, [this] {
        if (m_configuree)
            m_apresModif.start();
    });
}

Synchro::~Synchro()
{
    if (m_fil)
        m_fil->wait();
}

void Synchro::demarrer()
{
    if (auto *a = qobject_cast<QGuiApplication *>(QCoreApplication::instance()))
        connect(a, &QGuiApplication::applicationStateChanged, this, &Synchro::etatAppli);
    const QString compte = m_base.reglage("compte");
    if (compte.isEmpty())
        return;
    m_compte = Compte::depuisJson(compte);
    m_configuree = true;
    emit change();
    synchroniser();
}

QString Synchro::derniere() const
{
    const qint64 t = m_base.reglage("sync_last_success").toLongLong();
    if (!t)
        return tr_("Jamais");
    return QLocale(Langue::anglais() ? QLocale::English : QLocale::French)
        .toString(QDateTime::fromMSecsSinceEpoch(t), QLocale::ShortFormat);
}

void Synchro::synchroniser(bool demande)
{
    // Trousseau resté fermé : ne pas redemander sans cesse son mot de passe.
    if (!m_configuree || (m_secretsRefuses && !demande))
        return;
    if (m_fil) {
        m_encore = true;
        return;
    }
    auto t = std::make_shared<Travail>();
    t->compte = m_compte;
    t->cle = m_cle;
    t->lireSecrets = m_cle.isEmpty();
    lancer(t);
}

void Synchro::connecter(const QVariantMap &s)
{
    if (m_fil) {
        emit connexionFinie(tr_("Une synchronisation est en cours, réessayez dans un instant."));
        return;
    }
    auto t = std::make_shared<Travail>();
    Compte &c = t->compte;
    const QString type = s["type"].toString();
    c.type = type == u"nextcloud" ? Compte::Nextcloud : type == u"webdav" ? Compte::WebDav : Compte::Sftp;
    if (c.type == Compte::Sftp)
        c.hote = nettoyerHote(s["serveur"].toString());
    else
        c.adresse = s["serveur"].toString().trimmed();
    c.port = s["port"].toInt() > 0 ? s["port"].toInt() : 22;
    c.identifiant = s["identifiant"].toString().trimmed();
    c.pseudo = s["pseudo"].toString().trimmed();
    c.motDePasse = s["motDePasse"].toString();
    c.clePrivee = s["clePrivee"].toString();
    c.phraseCle = s["phraseCle"].toString();
    if (dossierPseudo(c.pseudo).isEmpty() || c.identifiant.isEmpty()
        || (c.type == Compte::Sftp ? c.hote : c.adresse).isEmpty()) {
        emit connexionFinie(tr_("Serveur, identifiant et pseudo sont obligatoires."));
        return;
    }
    t->connexion = true;
    lancer(t);
}

void Synchro::changerMotDePasse(const QString &mdp)
{
    if (!m_configuree || m_fil)
        return;
    auto t = std::make_shared<Travail>();
    t->compte = m_compte;
    t->compte.motDePasse = mdp;
    t->cle = m_cle;
    t->lireSecrets = m_cle.isEmpty();
    t->idConnu = m_base.reglage("sync_space_id");
    t->connexion = true;
    lancer(t);
}

void Synchro::lancer(std::shared_ptr<Travail> t)
{
    m_apresModif.stop();
    m_periodique.stop();
    m_encore = false;
    m_fil = QThread::create([t, fichier = m_fichier, appareil = m_appareil] {
        try {
            if (t->lireSecrets)
                t->cle = lireSecrets(t->compte, !t->connexion);
            const auto stockage = ouvrirStockage(t->compte);
            Base base(fichier);
            if (t->connexion) {
                stockage->verifier();
                const Espace e = ouvrirEspace(*stockage, t->compte.secretAcces(), t->cle, t->idConnu);
                t->cle = e.chiffreur.cle();
                enregistrerSecrets(t->compte, t->cle);
                t->idEspace = e.id;
                // Autre espace qu'avant : tout est à lire et à envoyer.
                if (base.reglage("sync_space_id") != e.id) {
                    base.oublierSynchro();
                    base.ecrireReglage("sync_space_id", e.id);
                }
            }
            t->bilan = ::synchroniser(*stockage, base, Chiffreur(t->cle), appareil);
        } catch (const Erreur &e) {
            t->erreur = e.message();
        } catch (const std::exception &e) {
            t->erreur = QString::fromUtf8(e.what());
        }
    });
    connect(m_fil, &QThread::finished, this, [this, t] { finir(t); });
    m_fil->start(QThread::LowPriority);
    emit change();
}

void Synchro::finir(std::shared_ptr<Travail> t)
{
    m_fil->deleteLater();
    m_fil = nullptr;
    const QString erreur = t->erreur;
    // Connecté, même si le premier échange a échoué : le compte est bon.
    if (t->connexion && !t->idEspace.isEmpty()) {
        m_base.ecrireReglage("compte", t->compte.versJson());
        m_configuree = true;
    }
    if (t->cle.size() == 32 && (!t->connexion || !t->idEspace.isEmpty())) {
        m_compte = t->compte;
        m_cle = t->cle;
    }
    m_secretsRefuses = m_configuree && m_cle.isEmpty();
    if (t->bilan.recus > 0)
        m_magasin.relire();
    m_calmes = t->bilan.recus + t->bilan.envoyes == 0 ? m_calmes + 1 : 0;
    if (t->connexion && t->idEspace.isEmpty()) {
        // Connexion refusée : le compte précédent, s'il existe, ne change pas.
        emit change();
        emit connexionFinie(erreur);
        programmer();
        return;
    }
    m_erreur = !erreur.isEmpty() ? erreur
        : t->bilan.versionPlusRecente
        ? tr_("Un autre appareil utilise une version plus récente de l'appli. Mettez cette appli à jour "
              "pour recevoir ses modifications.")
        : t->bilan.illisibles
        ? tr_("%1 fichier(s) de synchronisation illisible(s), réessayé(s) à chaque fois.")
              .arg(t->bilan.illisibles)
        : QString();
    emit change();
    if (t->connexion)
        emit connexionFinie(erreur);
    if (m_encore)
        synchroniser();
    else
        programmer();
}

void Synchro::deconnecter()
{
    if (m_fil)
        m_fil->wait();
    m_apresModif.stop();
    m_periodique.stop();
    m_base.ecrireReglage("compte", QString());
    m_configuree = false;
    m_compte = {};
    m_cle.clear();
    m_erreur.clear();
    try {
        Secrets::ecrire({});
    } catch (const Erreur &e) {
        m_erreur = e.message();
    }
    emit change();
}

void Synchro::programmer()
{
    if (!m_configuree || !m_actif)
        return;
    int d = kPeriode;
    for (int i = 0; i < m_calmes && d < kPeriodeMax; ++i)
        d *= 2;
    m_periodique.start(qMin(d, kPeriodeMax));
}

void Synchro::etatAppli(Qt::ApplicationState etat)
{
    const bool actif = etat == Qt::ApplicationActive;
    if (actif == m_actif)
        return;
    m_actif = actif;
    if (actif) {
        synchroniser();
    } else {
        m_periodique.stop();
        if (m_apresModif.isActive())
            synchroniser();
    }
}

void Synchro::viderAvantFermeture(int ms)
{
    if (!m_configuree || m_cle.isEmpty()) {
        Secrets::abandonner();
        return;
    }
    QEventLoop boucle;
    QTimer::singleShot(ms, &boucle, &QEventLoop::quit);
    const auto suite = [this, &boucle] {
        if (m_fil)
            return;
        if (m_erreur.isEmpty() && m_base.nombreAEnvoyer() > 0)
            synchroniser();
        else
            boucle.quit();
    };
    const auto lien = connect(this, &Synchro::change, &boucle, suite);
    if (!m_fil && m_base.nombreAEnvoyer() == 0)
        return;
    m_erreur.clear();
    QTimer::singleShot(0, &boucle, suite);
    boucle.exec();
    disconnect(lien);
}
