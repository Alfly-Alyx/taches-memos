#pragma once
#include <QObject>

/// Clavier à l'écran de Phosh (squeekboard, phosh-osk-stub).
///
/// Qt 6.4 (PureOS Crimson, Debian 12) ne connaît pas le protocole Wayland
/// text-input v3, le seul que Phosh utilise : le clavier ne s'ouvrirait
/// jamais. L'appli le demande donc par D-Bus (sm.puri.OSK0) quand un champ
/// de texte est actif. Sans ce service (Plasma Mobile…), rien n'est envoyé
/// et le système s'en charge.
class Clavier : public QObject {
public:
    explicit Clavier(QObject *parent = nullptr);

protected:
    bool eventFilter(QObject *objet, QEvent *evenement) override;

private:
    void actualiser(bool redemander);
    bool m_visible = false;
};
