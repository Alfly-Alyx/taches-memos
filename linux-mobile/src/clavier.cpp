#include "clavier.h"

#include "text-input-unstable-v3-client-protocol.h"

#include <QAbstractEventDispatcher>
#include <QEvent>
#include <QFile>
#include <QGuiApplication>
#include <QScreen>
#include <QInputMethod>
#include <QInputMethodEvent>
#include <dlfcn.h>
#include <wayland-client.h>

namespace {
wl_display *connexionDeQt = nullptr;
}

// Qt ne donne sa connexion Wayland que par des interfaces privées, liées à
// une version précise. L'appli se place donc devant cette fonction de
// libwayland, que Qt appelle, et retient ce qu'elle rend.
extern "C" __attribute__((visibility("default"))) wl_display *wl_display_connect(const char *nom)
{
    using Fonction = wl_display *(*)(const char *);
    static const auto vraie = reinterpret_cast<Fonction>(dlsym(RTLD_NEXT, "wl_display_connect"));
    wl_display *d = vraie ? vraie(nom) : nullptr;
    if (!connexionDeQt)
        connexionDeQt = d;
    return d;
}

namespace {
/// La bibliothèque Wayland de Qt chargée connaît-elle text-input v3 ?
bool qtLeConnait()
{
    QFile cartes("/proc/self/maps");
    if (!cartes.open(QIODevice::ReadOnly))
        return true;
    for (const QByteArray &ligne : cartes.readAll().split('\n')) {
        const int i = ligne.indexOf('/');
        if (i < 0 || !ligne.contains("libQt6WaylandClient"))
            continue;
        QFile f(QString::fromLocal8Bit(ligne.mid(i)));
        return !f.open(QIODevice::ReadOnly) || f.readAll().contains("zwp_text_input_manager_v3");
    }
    return true;
}

struct Offre {
    quint32 siege = 0;
    quint32 v3 = 0;
    bool autre = false;
};

void annonce(void *d, wl_registry *, uint32_t nom, const char *interface, uint32_t)
{
    auto *o = static_cast<Offre *>(d);
    const QByteArray i(interface);
    if (i == "wl_seat" && !o->siege)
        o->siege = nom;
    else if (i == "zwp_text_input_manager_v3")
        o->v3 = nom;
    else if (i.startsWith("zwp_text_input_manager_v") || i.startsWith("qt_text_input_method_manager"))
        o->autre = true;
}
void retrait(void *, wl_registry *, uint32_t) {}
const wl_registry_listener kRegistre = {annonce, retrait};

Clavier *clavier(void *d) { return static_cast<Clavier *>(d); }
void entree(void *d, zwp_text_input_v3 *, wl_surface *) { clavier(d)->entrer(true); }
void sortie(void *d, zwp_text_input_v3 *, wl_surface *) { clavier(d)->entrer(false); }
void propose(void *d, zwp_text_input_v3 *, const char *texte, int32_t debut, int32_t)
{
    clavier(d)->recu.propose = QString::fromUtf8(texte);
    clavier(d)->recu.curseur = texte && debut >= 0 ? QString::fromUtf8(texte, debut).size() : -1;
}
void valide(void *d, zwp_text_input_v3 *, const char *texte) { clavier(d)->recu.valide = QString::fromUtf8(texte); }
void efface(void *d, zwp_text_input_v3 *, uint32_t avant, uint32_t apres)
{
    clavier(d)->recu.avant = avant;
    clavier(d)->recu.apres = apres;
}
void fini(void *d, zwp_text_input_v3 *, uint32_t) { clavier(d)->appliquer(); }
const zwp_text_input_v3_listener kSaisie = {entree, sortie, propose, valide, efface, fini};

QVariant demander(QObject *o, Qt::InputMethodQuery quoi)
{
    QInputMethodQueryEvent q(quoi);
    QCoreApplication::sendEvent(o, &q);
    return q.value(quoi);
}
}

Clavier::Clavier(QObject *parent) : QObject(parent)
{
    const QStringList bureau = qEnvironmentVariable("XDG_CURRENT_DESKTOP").split(u':');
    const QSize ecran = QGuiApplication::primaryScreen()->size();
    m_pousse = bureau.contains(u"GNOME") && !bureau.contains(u"Phosh") && qMin(ecran.width(), ecran.height()) < 600;
    if (m_pousse) {
        connect(qApp, &QGuiApplication::focusObjectChanged, this, &Clavier::suivre);
        qApp->installEventFilter(this);
    }
    if (!connexionDeQt || !QGuiApplication::platformName().startsWith(u"wayland")
        || !qEnvironmentVariableIsEmpty("QT_IM_MODULE") || qtLeConnait())
        return;
    // File à part : les évènements de Qt ne sont pas touchés.
    m_file = wl_display_create_queue(connexionDeQt);
    auto *d = static_cast<wl_display *>(wl_proxy_create_wrapper(connexionDeQt));
    wl_proxy_set_queue(reinterpret_cast<wl_proxy *>(d), m_file);
    wl_registry *registre = wl_display_get_registry(d);
    wl_proxy_wrapper_destroy(d);
    Offre o;
    wl_registry_add_listener(registre, &kRegistre, &o);
    wl_display_roundtrip_queue(connexionDeQt, m_file);
    if (o.v3 && o.siege && !o.autre) {
        m_siege = static_cast<wl_seat *>(wl_registry_bind(registre, o.siege, &wl_seat_interface, 1));
        m_gestionnaire = static_cast<zwp_text_input_manager_v3 *>(
            wl_registry_bind(registre, o.v3, &zwp_text_input_manager_v3_interface, 1));
        m_saisie = zwp_text_input_manager_v3_get_text_input(m_gestionnaire, m_siege);
        zwp_text_input_v3_add_listener(m_saisie, &kSaisie, this);
        wl_display_flush(connexionDeQt);
    }
    wl_registry_destroy(registre);
    if (!m_saisie)
        return;
    // Qt lit la connexion et réveille la boucle à chaque arrivée.
    connect(QAbstractEventDispatcher::instance(), &QAbstractEventDispatcher::aboutToBlock,
            this, &Clavier::lireEvenements);
    connect(qApp, &QGuiApplication::focusObjectChanged, this, [this] { actualiser(false); });
    connect(QGuiApplication::inputMethod(), &QInputMethod::cursorRectangleChanged, this, [this] {
        if (m_actif && !m_etat.isActive())
            m_etat.start();
    });
    // Une lettre bouge le curseur plusieurs fois : un seul envoi.
    m_etat.setSingleShot(true);
    m_etat.setInterval(20);
    connect(&m_etat, &QTimer::timeout, this, [this] {
        if (m_actif)
            envoyerEtat();
    });
    qApp->installEventFilter(this);
}

Clavier::~Clavier()
{
    if (m_saisie) {
        zwp_text_input_v3_destroy(m_saisie);
        zwp_text_input_manager_v3_destroy(m_gestionnaire);
        wl_seat_destroy(m_siege);
    }
    if (m_file)
        wl_event_queue_destroy(m_file);
}

void Clavier::lireEvenements() { wl_display_dispatch_queue_pending(connexionDeQt, m_file); }

bool Clavier::eventFilter(QObject *objet, QEvent *e)
{
    // Un appui sur le champ déjà actif rouvre le clavier s'il a été replié.
    if (!objet->isWindowType())
        return false;
    switch (e->type()) {
    case QEvent::TouchBegin:
    case QEvent::MouseButtonPress:
        m_appui = true;
        break;
    case QEvent::TouchEnd:
    case QEvent::TouchCancel:
    case QEvent::MouseButtonRelease:
        m_appui = false;
        QTimer::singleShot(0, this, [this] {
            suivre();
            actualiser(true);
        });
        break;
    default:
        break;
    }
    return false;
}

void Clavier::suivre()
{
    QObject *f = qGuiApp->focusObject();
    const bool saisie = m_pousse && f && demander(f, Qt::ImEnabled).toBool() && !demander(f, Qt::ImReadOnly).toBool();
    if (saisie == m_recouvre || (saisie && m_appui))
        return;
    m_recouvre = saisie;
    emit recouvreChange();
}

// GNOME Shell ne dit pas à l'appli quelle place prend son clavier. Le calcul
// est le même que le sien (js/ui/keyboard.js, version mobile) : des touches une
// fois et demie plus hautes que larges, et 8 points au-dessus.
qreal Clavier::hauteur() const
{
    if (!m_recouvre || !m_saisie)
        return 0;
    const QSizeF e = QGuiApplication::primaryScreen()->geometry().size();
    // Linux Mobile Shell 3 : clavier de 11,5 colonnes sans rangée de
    // suggestions. Ailleurs, le cas le plus haut : 10 colonnes et suggestions.
    static const bool lms = qEnvironmentVariable("XDG_CURRENT_DESKTOP").contains(u"LinuxMobileShell");
    const qreal touches = e.width() * 4 / (lms ? 11.5 : 10);
    const qreal barre = 18; // barre du bas de l'écran, la fenêtre passe dessous
    return qMin(barre + (lms ? 8 : 44) + (e.width() > e.height() ? touches / 1.5 : touches * 1.5), e.height() * 0.55);
}

void Clavier::entrer(bool dedans)
{
    m_dedans = dedans;
    m_appui = false;
    if (dedans) {
        actualiser(false);
        return;
    }
    valider();
    if (m_actif) {
        m_actif = false;
        zwp_text_input_v3_disable(m_saisie);
        zwp_text_input_v3_commit(m_saisie);
    }
}

void Clavier::actualiser(bool redemander)
{
    QObject *f = qGuiApp->focusObject();
    const bool nouveau = f != m_champ;
    if (nouveau)
        valider();
    QObject *avant = m_champ;
    m_champ = f;
    const bool texte = f && demander(f, Qt::ImEnabled).toBool() && !demander(f, Qt::ImReadOnly).toBool();
    if (texte && m_pousse && m_appui) {
        // Le clavier s'ouvre quand le doigt se lève, avec le champ qui monte.
        m_champ = avant;
        return;
    }
    // L'appui qui vient d'activer le champ ne compte pas deux fois : certains
    // compositeurs replient le clavier à la seconde demande.
    const bool encore = redemander && !(m_demande.isValid() && m_demande.elapsed() < 400);
    if (!m_dedans || (!texte && !m_actif) || (texte && m_actif && !nouveau && !encore))
        return;
    m_actif = texte;
    if (texte) {
        m_demande.start();
        zwp_text_input_v3_enable(m_saisie);
        envoyerEtat();
    } else {
        zwp_text_input_v3_disable(m_saisie);
        zwp_text_input_v3_commit(m_saisie);
        wl_display_flush(connexionDeQt);
    }
}

void Clavier::envoyerEtat()
{
    if (!m_champ)
        return;
    const auto h = Qt::InputMethodHints(demander(m_champ, Qt::ImHints).toInt());
    const bool secret = h & (Qt::ImhHiddenText | Qt::ImhSensitiveData);
    quint32 indices = 0;
    if (!(h & Qt::ImhNoPredictiveText) && !secret)
        indices |= ZWP_TEXT_INPUT_V3_CONTENT_HINT_COMPLETION | ZWP_TEXT_INPUT_V3_CONTENT_HINT_SPELLCHECK;
    if (!(h & Qt::ImhNoAutoUppercase) && !secret)
        indices |= ZWP_TEXT_INPUT_V3_CONTENT_HINT_AUTO_CAPITALIZATION;
    if (h & Qt::ImhHiddenText)
        indices |= ZWP_TEXT_INPUT_V3_CONTENT_HINT_HIDDEN_TEXT;
    if (secret)
        indices |= ZWP_TEXT_INPUT_V3_CONTENT_HINT_SENSITIVE_DATA;
    if (h & Qt::ImhMultiLine)
        indices |= ZWP_TEXT_INPUT_V3_CONTENT_HINT_MULTILINE;
    const quint32 usage = h & Qt::ImhHiddenText ? ZWP_TEXT_INPUT_V3_CONTENT_PURPOSE_PASSWORD
        : h & Qt::ImhDigitsOnly                 ? ZWP_TEXT_INPUT_V3_CONTENT_PURPOSE_DIGITS
        : h & Qt::ImhUrlCharactersOnly          ? ZWP_TEXT_INPUT_V3_CONTENT_PURPOSE_URL
                                                : ZWP_TEXT_INPUT_V3_CONTENT_PURPOSE_NORMAL;
    zwp_text_input_v3_set_content_type(m_saisie, indices, usage);

    const QString autour = demander(m_champ, Qt::ImSurroundingText).toString();
    const int curseur = demander(m_champ, Qt::ImCursorPosition).toInt();
    const int ancre = demander(m_champ, Qt::ImAnchorPosition).toInt();
    const QByteArray octets = autour.toUtf8();
    // Le protocole limite ce texte à 4000 octets.
    if (!secret && octets.size() <= 4000)
        zwp_text_input_v3_set_surrounding_text(m_saisie, octets.constData(), autour.left(curseur).toUtf8().size(),
                                               autour.left(ancre).toUtf8().size());

    const QRect r = QGuiApplication::inputMethod()->cursorRectangle().toRect();
    // GNOME Shell pousse la fenêtre si le curseur est sous le clavier. L'appli
    // place déjà la saisie au-dessus : elle annonce une position haute.
    const int y = m_pousse ? qMin(r.y(), 80) : r.y();
    zwp_text_input_v3_set_cursor_rectangle(m_saisie, r.x(), y, qMax(1, r.width()), qMax(1, r.height()));
    zwp_text_input_v3_commit(m_saisie);
    wl_display_flush(connexionDeQt);
}

void Clavier::appliquer()
{
    const Recu r = std::exchange(recu, {});
    if (!m_champ || !m_actif)
        return;
    if (r.valide.isEmpty() && r.propose.isEmpty() && m_propose.isEmpty() && !r.avant && !r.apres)
        return;
    QList<QInputMethodEvent::Attribute> a;
    if (r.curseur >= 0)
        a << QInputMethodEvent::Attribute(QInputMethodEvent::Cursor, r.curseur, 1);
    QInputMethodEvent e(r.propose, a);
    // Les longueurs à effacer sont en octets UTF-8, celles de Qt en unités
    // UTF-16.
    int avant = 0, apres = 0;
    if (r.avant || r.apres) {
        const QString autour = demander(m_champ, Qt::ImSurroundingText).toString();
        const int c = demander(m_champ, Qt::ImCursorPosition).toInt();
        avant = QString::fromUtf8(autour.left(c).toUtf8().right(r.avant)).size();
        apres = QString::fromUtf8(autour.mid(c).toUtf8().left(r.apres)).size();
    }
    e.setCommitString(r.valide, -avant, avant + apres);
    m_propose = r.propose;
    QCoreApplication::sendEvent(m_champ, &e);
}

void Clavier::valider()
{
    if (m_propose.isEmpty())
        return;
    const QString texte = std::exchange(m_propose, {});
    if (!m_champ)
        return;
    QInputMethodEvent e;
    e.setCommitString(texte);
    QCoreApplication::sendEvent(m_champ, &e);
}
