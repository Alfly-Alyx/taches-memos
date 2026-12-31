#include "synchro.h"
#include "base.h"
#include "erreurs.h"
#include "langue.h"
#include "magasin.h"
#include "moteur.h"
#include "secrets.h"

#include <QEventLoop>
#include <QGuiApplication>
#include <QLocale>

namespace {
constexpr int kApresModif = 10 * 1000;
constexpr int kPeriode = 5 * 60 * 1000;
constexpr int kPeriodeMax = 30 * 60 * 1000;
}

/// Ce qui passe au fil de synchronisation, et ce qui en revient.
struct Synchro::Travail {
    Compte compte;
    QByteArray cle;
    QString idConnu;
    bool connexion = false;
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
    connect(&m_apresModif, &QTimer::timeout, this, &Synchro::synchroniser);
    connect(&m_periodique, &QTimer::timeout, this, &Synchro::synchroniser);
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
    try {
        m_cle = QByteArray::fromBase64(Secrets::lire("cle_espace").toLatin1());
        m_compte.motDePasse = Secrets::lire("mot_de_passe");
        m_compte.clePrivee = Secrets::lire("cle_privee");
        m_compte.phraseCle = Secrets::lire("phrase_cle");
        if (m_cle.size() != 32)
            m_erreur = tr_("Mot de passe introuvable dans le trousseau : reconnectez le compte.");
    } catch (const Erreur &e) {
        m_erreur = e.message();
    }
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

void Synchro::synchroniser()
{
    if (!m_configuree || m_cle.size() != 32)
        return;
    if (m_fil) {
        m_encore = true;
        return;
    }
    auto t = std::make_shared<Travail>();
    t->compte = m_compte;
    t->cle = m_cle;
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
            const auto stockage = ouvrirStockage(t->compte);
            Base base(fichier);
            if (t->connexion) {
                stockage->verifier();
                const Espace e = ouvrirEspace(*stockage, t->compte.secretAcces(), t->cle, t->idConnu);
                t->cle = e.chiffreur.cle();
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
    QString erreur = t->erreur;
    // Connecté, même si le premier échange a échoué : le compte est bon.
    if (t->connexion && !t->idEspace.isEmpty()) {
        try {
            enregistrerCompte(*t);
        } catch (const Erreur &e) {
            erreur = e.message();
        }
    }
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

void Synchro::enregistrerCompte(const Travail &t)
{
    Secrets::ecrire("cle_espace", QString::fromLatin1(t.cle.toBase64()));
    Secrets::ecrire("mot_de_passe", t.compte.motDePasse);
    Secrets::ecrire("cle_privee", t.compte.clePrivee);
    Secrets::ecrire("phrase_cle", t.compte.phraseCle);
    m_base.ecrireReglage("compte", t.compte.versJson());
    m_compte = t.compte;
    m_cle = t.cle;
    m_configuree = true;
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
        for (const char *c : {"cle_espace", "mot_de_passe", "cle_privee", "phrase_cle"})
            Secrets::ecrire(c, {});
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
    if (!m_configuree || m_cle.size() != 32)
        return;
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
