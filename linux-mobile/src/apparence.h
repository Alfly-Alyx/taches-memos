#pragma once
#include <QDBusVariant>
#include <QObject>

/// Thème sombre choisi dans les réglages de Phosh ou de GNOME, lu par le
/// portail du système (org.freedesktop.appearance). Qt ne le suit pas de
/// lui-même avant la 6.5. Sans portail, `connu` reste faux et les couleurs
/// suivent la palette de Qt.
class Apparence : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool connu MEMBER m_connu NOTIFY change)
    Q_PROPERTY(bool sombre MEMBER m_sombre NOTIFY change)
public:
    explicit Apparence(QObject *parent = nullptr);
signals:
    void change();
private slots:
    void regle(const QString &espace, const QString &cle, const QDBusVariant &valeur);
private:
    bool m_connu = false;
    bool m_sombre = false;
};
