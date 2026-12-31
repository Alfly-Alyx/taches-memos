#include "sftp.h"
#include "erreurs.h"
#include "langue.h"

#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <libssh2.h>
#include <libssh2_sftp.h>
#include <mutex>
#include <netdb.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>

namespace {
constexpr int kDelaiConnexion = 15000;
constexpr int kDelaiEchange = 30000;

/// Réponse aux serveurs qui demandent le mot de passe en « clavier
/// interactif » plutôt que par la méthode « password ».
void repondre(const char *, int, const char *, int, int n, const LIBSSH2_USERAUTH_KBDINT_PROMPT *,
              LIBSSH2_USERAUTH_KBDINT_RESPONSE *reponses, void **abstrait)
{
    const auto *mdp = static_cast<const QByteArray *>(*abstrait);
    for (int i = 0; i < n; ++i) {
        reponses[i].text = strdup(mdp->constData());
        reponses[i].length = static_cast<unsigned int>(mdp->size());
    }
}

struct Poignee {
    LIBSSH2_SFTP_HANDLE *h;
    ~Poignee() { fermer(); }
    int fermer()
    {
        const int r = h ? libssh2_sftp_close_handle(h) : 0;
        h = nullptr;
        return r;
    }
};
}

StockageSftp::~StockageSftp() { fermer(); }

void StockageSftp::fermer()
{
    if (m_sftp)
        libssh2_sftp_shutdown(m_sftp);
    if (m_session) {
        libssh2_session_disconnect(m_session, "fin");
        libssh2_session_free(m_session);
    }
    if (m_socket >= 0)
        ::close(m_socket);
    m_sftp = nullptr;
    m_session = nullptr;
    m_socket = -1;
}

void StockageSftp::echec(const QString &quoi)
{
    char *msg = nullptr;
    if (m_session)
        libssh2_session_last_error(m_session, &msg, nullptr, 0);
    throw ErreurStockage(tr_("Erreur SFTP (%1) : %2").arg(quoi, QString::fromUtf8(msg ? msg : "?")));
}

bool StockageSftp::absent() const
{
    return libssh2_session_last_errno(m_session) == LIBSSH2_ERROR_SFTP_PROTOCOL
        && libssh2_sftp_last_error(m_sftp) == LIBSSH2_FX_NO_SUCH_FILE;
}

void StockageSftp::ouvrirSocket()
{
    addrinfo criteres{};
    criteres.ai_socktype = SOCK_STREAM;
    addrinfo *liste = nullptr;
    const QByteArray port = QByteArray::number(m_compte.port);
    if (getaddrinfo(m_compte.hote.toUtf8().constData(), port.constData(), &criteres, &liste) == 0) {
        for (addrinfo *a = liste; a && m_socket < 0; a = a->ai_next) {
            const int s = ::socket(a->ai_family, a->ai_socktype | SOCK_CLOEXEC, a->ai_protocol);
            if (s < 0)
                continue;
            const int drapeaux = fcntl(s, F_GETFL);
            fcntl(s, F_SETFL, drapeaux | O_NONBLOCK);
            int r = ::connect(s, a->ai_addr, a->ai_addrlen);
            if (r < 0 && errno == EINPROGRESS) {
                pollfd p{s, POLLOUT, 0};
                int erreur = ETIMEDOUT;
                socklen_t taille = sizeof erreur;
                if (::poll(&p, 1, kDelaiConnexion) == 1)
                    getsockopt(s, SOL_SOCKET, SO_ERROR, &erreur, &taille);
                r = erreur == 0 ? 0 : -1;
            }
            if (r == 0) {
                fcntl(s, F_SETFL, drapeaux);
                m_socket = s;
            } else {
                ::close(s);
            }
        }
        freeaddrinfo(liste);
    }
    if (m_socket < 0)
        throw ErreurStockage(
            tr_("Impossible de joindre %1:%2. Vérifiez l'adresse, le port et la connexion Internet.")
                .arg(m_compte.hote)
                .arg(m_compte.port));
}

void StockageSftp::connecter()
{
    if (m_sftp)
        return;
    static std::once_flag une;
    std::call_once(une, [] { libssh2_init(0); });
    try {
        ouvrirSocket();
        m_session = libssh2_session_init();
        libssh2_session_set_blocking(m_session, 1);
        libssh2_session_set_timeout(m_session, kDelaiEchange);
        if (libssh2_session_handshake(m_session, m_socket))
            echec(tr_("connexion"));
        const char *h = libssh2_hostkey_hash(m_session, LIBSSH2_HOSTKEY_HASH_SHA256);
        if (!h)
            echec(tr_("identité du serveur"));
        const QString vue = QString::fromLatin1(QByteArray(h, 32).toBase64());
        if (m_compte.empreinte.isEmpty())
            m_compte.empreinte = vue;
        else if (m_compte.empreinte != vue)
            throw ErreurStockage(tr_("L'identité du serveur a changé depuis la première connexion. "
                                     "Connexion bloquée par sécurité."));
        authentifier();
        m_sftp = libssh2_sftp_init(m_session);
        if (!m_sftp)
            echec("SFTP");
    } catch (...) {
        fermer();
        throw;
    }
}

void StockageSftp::authentifier()
{
    const QByteArray id = m_compte.identifiant.toUtf8();
    if (!m_compte.clePrivee.isEmpty()) {
        const QByteArray cle = QString(m_compte.clePrivee).replace("\r\n", "\n").trimmed().toUtf8() + "\n";
        const QByteArray phrase = m_compte.phraseCle.toUtf8();
        if (libssh2_userauth_publickey_frommemory(m_session, id.constData(), id.size(), nullptr, 0,
                                                  cle.constData(), cle.size(), phrase.constData()))
            throw ErreurStockage(tr_("Identifiant ou clé refusés par le serveur, ou clé illisible."));
        return;
    }
    QByteArray mdp = m_compte.motDePasse.toUtf8();
    if (libssh2_userauth_password_ex(m_session, id.constData(), id.size(), mdp.constData(),
                                     mdp.size(), nullptr) == 0)
        return;
    *libssh2_session_abstract(m_session) = &mdp;
    const int r = libssh2_userauth_keyboard_interactive_ex(m_session, id.constData(), id.size(), repondre);
    *libssh2_session_abstract(m_session) = nullptr;
    if (r)
        throw ErreurStockage(tr_("Identifiant ou mot de passe refusés par le serveur."));
}

QString StockageSftp::complet(const QString &chemin)
{
    return chemin.isEmpty() ? QString(Compte::kDossier) : QString(Compte::kDossier) + "/" + chemin;
}

bool StockageSftp::existe(const QByteArray &chemin)
{
    LIBSSH2_SFTP_ATTRIBUTES a;
    if (libssh2_sftp_stat_ex(m_sftp, chemin.constData(), chemin.size(), LIBSSH2_SFTP_STAT, &a) == 0)
        return true;
    if (absent())
        return false;
    echec(QString::fromUtf8(chemin));
}

void StockageSftp::creerDossiers(const QString &chemin)
{
    QString courant;
    for (const QString &partie : chemin.split('/', Qt::SkipEmptyParts)) {
        courant += (courant.isEmpty() ? "" : "/") + partie;
        const QByteArray c = courant.toUtf8();
        // Un autre appareil a pu créer le dossier entre-temps.
        if (!existe(c) && libssh2_sftp_mkdir_ex(m_sftp, c.constData(), c.size(), 0755) && !existe(c))
            echec(courant);
    }
}

void StockageSftp::ecrireFichier(const QByteArray &c, const QByteArray &donnees)
{
    Poignee f{libssh2_sftp_open_ex(m_sftp, c.constData(), c.size(),
                                   LIBSSH2_FXF_WRITE | LIBSSH2_FXF_CREAT | LIBSSH2_FXF_TRUNC, 0644,
                                   LIBSSH2_SFTP_OPENFILE)};
    if (!f.h)
        echec(QString::fromUtf8(c));
    for (qsizetype fait = 0; fait < donnees.size();) {
        const ssize_t n = libssh2_sftp_write(f.h, donnees.constData() + fait, donnees.size() - fait);
        if (n <= 0)
            echec(QString::fromUtf8(c));
        fait += n;
    }
    if (f.fermer())
        echec(QString::fromUtf8(c));
}

void StockageSftp::verifier()
{
    connecter();
    creerDossiers(complet({}));
    const QByteArray essai = complet(".test-ecriture").toUtf8();
    ecrireFichier(essai, "ok");
    libssh2_sftp_unlink_ex(m_sftp, essai.constData(), essai.size());
}

QStringList StockageSftp::lister(const QString &dossier)
{
    connecter();
    QStringList r;
    parcourir(dossier, r);
    r.sort();
    return r;
}

void StockageSftp::parcourir(const QString &dossier, QStringList &r)
{
    const QByteArray c = complet(dossier).toUtf8();
    QStringList sous;
    {
        Poignee d{libssh2_sftp_open_ex(m_sftp, c.constData(), c.size(), 0, 0, LIBSSH2_SFTP_OPENDIR)};
        if (!d.h) {
            if (absent())
                return;
            echec(dossier);
        }
        char nom[1024];
        LIBSSH2_SFTP_ATTRIBUTES a;
        int n;
        while ((n = libssh2_sftp_readdir_ex(d.h, nom, sizeof nom, nullptr, 0, &a)) > 0) {
            const QString s = QString::fromUtf8(nom, n);
            if (s == u"." || s == u"..")
                continue;
            const QString rel = dossier.isEmpty() ? s : dossier + "/" + s;
            if ((a.flags & LIBSSH2_SFTP_ATTR_PERMISSIONS) && LIBSSH2_SFTP_S_ISDIR(a.permissions))
                sous << rel;
            else if (!s.endsWith(u".tmp"))
                r << rel;
        }
        if (n < 0)
            echec(dossier);
    }
    for (const QString &s : sous)
        parcourir(s, r);
}

std::optional<QByteArray> StockageSftp::lire(const QString &chemin)
{
    connecter();
    const QByteArray c = complet(chemin).toUtf8();
    Poignee f{libssh2_sftp_open_ex(m_sftp, c.constData(), c.size(), LIBSSH2_FXF_READ, 0,
                                   LIBSSH2_SFTP_OPENFILE)};
    if (!f.h) {
        if (absent())
            return std::nullopt;
        echec(chemin);
    }
    QByteArray r, tampon(32768, Qt::Uninitialized);
    ssize_t n;
    while ((n = libssh2_sftp_read(f.h, tampon.data(), tampon.size())) > 0)
        r.append(tampon.constData(), n);
    if (n < 0)
        echec(chemin);
    return r;
}

void StockageSftp::ecrire(const QString &chemin, const QByteArray &donnees)
{
    connecter();
    const QString cible = complet(chemin);
    creerDossiers(cible.section('/', 0, -2));
    const QByteArray c = cible.toUtf8(), tmp = c + ".tmp";
    ecrireFichier(tmp, donnees);
    const auto renommer = [&] {
        return libssh2_sftp_rename_ex(m_sftp, tmp.constData(), tmp.size(), c.constData(), c.size(),
                                      LIBSSH2_SFTP_RENAME_OVERWRITE | LIBSSH2_SFTP_RENAME_ATOMIC
                                          | LIBSSH2_SFTP_RENAME_NATIVE);
    };
    if (renommer() == 0)
        return;
    // Serveur sans renommage avec remplacement : on supprime d'abord.
    if (existe(c))
        libssh2_sftp_unlink_ex(m_sftp, c.constData(), c.size());
    if (renommer())
        echec(chemin);
}
