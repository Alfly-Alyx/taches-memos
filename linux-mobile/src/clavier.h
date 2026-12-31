#pragma once
#include <QElapsedTimer>
#include <QObject>
#include <QPointer>
#include <QTimer>

struct wl_event_queue;
struct wl_seat;
struct zwp_text_input_manager_v3;
struct zwp_text_input_v3;

/// Clavier à l'écran des bureaux mobiles GNOME et Phosh.
///
/// Ils ne connaissent que le protocole Wayland text-input v3, absent de
/// Qt 6.4 (PureOS Crimson, Debian 12) : sans lui, leur clavier ne s'ouvre
/// jamais. Cette classe le parle à la place de Qt, sur la même connexion.
/// Elle reste inactive si Qt s'en charge : version de Qt qui le connaît, ou
/// bureau qui accepte un protocole connu de Qt (Plasma Mobile).
class Clavier : public QObject {
    Q_OBJECT
    /// Une saisie est en cours sur un bureau dont le clavier recouvre
    /// l'appli : GNOME Shell mobile ne réduit pas la fenêtre, il la pousse
    /// hors de l'écran si le curseur est trop bas.
    Q_PROPERTY(bool recouvre READ recouvre NOTIFY recouvreChange)
    /// Bas de la fenêtre caché par ce clavier : les pages gardent la saisie
    /// juste au-dessus. 0 si rien n'est caché, ou si la hauteur est inconnue
    /// (Qt parle lui-même au clavier) : la saisie passe alors en haut.
    Q_PROPERTY(qreal hauteur READ hauteur NOTIFY recouvreChange)
public:
    explicit Clavier(QObject *parent = nullptr);
    ~Clavier() override;

    bool recouvre() const { return m_recouvre; }
    qreal hauteur() const;

    /// Valide le texte proposé par le clavier et pas encore confirmé.
    Q_INVOKABLE void valider();

    // Reçu du compositeur.
    struct Recu {
        QString propose;
        int curseur = -1;
        QString valide;
        quint32 avant = 0;
        quint32 apres = 0;
    } recu;
    void entrer(bool dedans);
    void appliquer();

signals:
    void recouvreChange();

protected:
    bool eventFilter(QObject *objet, QEvent *evenement) override;

private:
    void lireEvenements();
    void suivre();
    void actualiser(bool redemander);
    void envoyerEtat();

    wl_event_queue *m_file = nullptr;
    wl_seat *m_siege = nullptr;
    zwp_text_input_manager_v3 *m_gestionnaire = nullptr;
    zwp_text_input_v3 *m_saisie = nullptr;
    QPointer<QObject> m_champ;
    QString m_propose;
    QElapsedTimer m_demande;
    QTimer m_etat;
    /// Bureau dont le clavier recouvre l'appli.
    bool m_pousse = false;
    bool m_recouvre = false;
    /// Doigt posé : rien ne bouge avant qu'il se lève.
    bool m_appui = false;
    bool m_dedans = false;
    bool m_actif = false;
};
