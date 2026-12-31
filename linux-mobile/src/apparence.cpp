#include "apparence.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>

namespace {
const QString kEspace = QStringLiteral("org.freedesktop.appearance");
const QString kCle = QStringLiteral("color-scheme");
}

Apparence::Apparence(QObject *parent) : QObject(parent)
{
    const QString service = QStringLiteral("org.freedesktop.portal.Desktop");
    const QString chemin = QStringLiteral("/org/freedesktop/portal/desktop");
    const QString interface = QStringLiteral("org.freedesktop.portal.Settings");
    // Sinon Qt ne reconnaît pas encore ce type et refuse la connexion.
    qRegisterMetaType<QDBusVariant>("QDBusVariant");
    QDBusConnection bus = QDBusConnection::sessionBus();
    bus.connect(service, chemin, interface, QStringLiteral("SettingChanged"), this,
                SLOT(regle(QString, QString, QDBusVariant)));
    QDBusMessage m = QDBusMessage::createMethodCall(service, chemin, interface, QStringLiteral("Read"));
    m << kEspace << kCle;
    // Sans attendre : l'affichage ne doit pas dépendre du portail.
    auto *w = new QDBusPendingCallWatcher(bus.asyncCall(m), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, w] {
        const QDBusPendingReply<QDBusVariant> r = *w;
        if (!r.isError())
            regle(kEspace, kCle, r.value());
        w->deleteLater();
    });
}

void Apparence::regle(const QString &espace, const QString &cle, const QDBusVariant &valeur)
{
    if (espace != kEspace || cle != kCle)
        return;
    // « Read » rend un variant dans un variant.
    QVariant v = valeur.variant();
    if (v.canConvert<QDBusVariant>())
        v = v.value<QDBusVariant>().variant();
    m_connu = true;
    m_sombre = v.toUInt() == 1;
    emit change();
}
