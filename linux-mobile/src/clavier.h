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
public:
    explicit Clavier(QObject *parent = nullptr);
    ~Clavier() override;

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

protected:
    bool eventFilter(QObject *objet, QEvent *evenement) override;

private:
    void lireEvenements();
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
    bool m_dedans = false;
    bool m_actif = false;
};
