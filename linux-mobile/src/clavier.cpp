#include "clavier.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QEvent>
#include <QGuiApplication>
#include <QInputMethodQueryEvent>
#include <QTimer>

Clavier::Clavier(QObject *parent) : QObject(parent)
{
    if (!QGuiApplication::platformName().startsWith(u"wayland"))
        return;
    qApp->installEventFilter(this);
    connect(qApp, &QGuiApplication::focusObjectChanged, this, [this] { actualiser(false); });
}

bool Clavier::eventFilter(QObject *objet, QEvent *e)
{
    // Un appui sur le champ déjà actif rouvre le clavier s'il a été replié.
    if (objet->isWindowType() && (e->type() == QEvent::TouchEnd || e->type() == QEvent::MouseButtonRelease))
        QTimer::singleShot(0, this, [this] { actualiser(true); });
    return false;
}

void Clavier::actualiser(bool redemander)
{
    bool texte = false;
    if (QObject *f = qGuiApp->focusObject()) {
        QInputMethodQueryEvent q(Qt::ImEnabled | Qt::ImReadOnly);
        QCoreApplication::sendEvent(f, &q);
        texte = q.value(Qt::ImEnabled).toBool() && !q.value(Qt::ImReadOnly).toBool();
    }
    if (texte == m_visible && !(texte && redemander))
        return;
    m_visible = texte;
    QDBusMessage m = QDBusMessage::createMethodCall("sm.puri.OSK0", "/sm/puri/OSK0", "sm.puri.OSK0", "SetVisible");
    m.setAutoStartService(false);
    m << texte;
    QDBusConnection::sessionBus().send(m);
}
