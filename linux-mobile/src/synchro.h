#pragma once
#include "stockage.h"

#include <QDateTime>
#include <QObject>
#include <QThread>
#include <QTimer>
#include <QVariantMap>

class Base;
class Magasin;

/// Pilote la synchronisation, dans un fil à part (l'écran ne se fige pas).
///
/// Déclenchée au lancement, au retour au premier plan, 10 secondes après une
/// modification, à la demande, et toutes les 5 à 30 minutes quand l'appli
/// est affichée. En arrière-plan : un dernier envoi, puis plus rien, pour la
/// batterie.
class Synchro : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool configuree READ configuree NOTIFY change)
    Q_PROPERTY(bool enCours READ enCours NOTIFY change)
    Q_PROPERTY(QString erreur READ erreur NOTIFY change)
    Q_PROPERTY(QString compte READ texteCompte NOTIFY change)
    Q_PROPERTY(QString derniere READ derniere NOTIFY change)

public:
    Synchro(Base &base, Magasin &magasin, QString fichierBase, QObject *parent = nullptr);
    ~Synchro() override;

    bool configuree() const { return m_configuree; }
    bool enCours() const { return m_fil != nullptr; }
    QString erreur() const { return m_erreur; }
    QString texteCompte() const { return m_configuree ? m_compte.texte() : QString(); }
    QString derniere() const;

    void demarrer();
    /// À la fermeture : envoie ce qui reste, en attendant au plus [ms].
    void viderAvantFermeture(int ms);

    /// [demande] : par l'utilisateur, et non d'elle-même.
    Q_INVOKABLE void synchroniser(bool demande = false);
    /// {type: "sftp"|"webdav"|"nextcloud", serveur, port, identifiant,
    ///  motDePasse, clePrivee, phraseCle, pseudo}
    Q_INVOKABLE void connecter(const QVariantMap &saisie);
    Q_INVOKABLE void changerMotDePasse(const QString &motDePasse);
    Q_INVOKABLE void deconnecter();

signals:
    void change();
    /// Fin de connecter() ou changerMotDePasse() ; message vide : réussite.
    void connexionFinie(const QString &message);

private:
    struct Travail;
    void lancer(std::shared_ptr<Travail> t);
    void finir(std::shared_ptr<Travail> t);
    void programmer();
    void etatAppli(Qt::ApplicationState etat);

    Base &m_base;
    Magasin &m_magasin;
    QString m_fichier;
    QString m_appareil;
    Compte m_compte;
    QByteArray m_cle;
    bool m_configuree = false;
    bool m_encore = false;
    bool m_secretsRefuses = false;
    bool m_actif = true;
    int m_calmes = 0;
    QString m_erreur;
    QThread *m_fil = nullptr;
    QTimer m_apresModif;
    QTimer m_periodique;
};
