#pragma once
#include "base.h"

#include <QAbstractListModel>
#include <QDate>
#include <QTimer>

/// Données de l'appli, en mémoire et en base. Mêmes règles que
/// lib/state/app_state.dart (tri, suppression, liens, dépendances).
class Magasin : public QObject {
    Q_OBJECT
    Q_PROPERTY(int revision READ revision NOTIFY change)
    Q_PROPERTY(QString listeId MEMBER m_listeId WRITE choisirListe NOTIFY change)
    Q_PROPERTY(bool planifie MEMBER m_planifie NOTIFY change)
    Q_PROPERTY(QString titre READ titre NOTIFY change)
    Q_PROPERTY(QString filtre MEMBER m_filtre WRITE filtrer NOTIFY change)
    /// Importances gardées par le filtre : un bit par niveau (1 << importance).
    Q_PROPERTY(int filtreImportance MEMBER m_filtreImportance WRITE filtrerImportance NOTIFY change)
    /// Période de la vue Planifié : 0 en retard, 1 aujourd'hui, 2 demain,
    /// 3 cette semaine, 4 plus tard ; -1 : toutes.
    Q_PROPERTY(int periode MEMBER m_periode WRITE choisirPeriode NOTIFY change)
    Q_PROPERTY(bool parPriorite MEMBER m_parPriorite WRITE trierParPriorite NOTIFY change)
    Q_PROPERTY(bool montrerTerminees MEMBER m_montrerTerminees WRITE montrerTerminees NOTIFY change)
    Q_PROPERTY(int nbTaches READ nbTaches NOTIFY change)
    Q_PROPERTY(int nbTerminees READ nbTerminees NOTIFY change)
    Q_PROPERTY(int nbMemos READ nbMemos NOTIFY change)
    Q_PROPERTY(int nbPlanifie READ nbPlanifie NOTIFY change)
    Q_PROPERTY(int nbTout READ nbTout NOTIFY change)
    Q_PROPERTY(QVariantList listes READ listes NOTIFY change)
    Q_PROPERTY(bool annulable READ annulable NOTIFY change)

public:
    explicit Magasin(Base &base, QObject *parent = nullptr);

    int revision() const { return m_revision; }
    QString titre() const;
    int nbTaches() const { return int(taches(false, false).size()); }
    int nbTerminees() const { return int(taches(true).size()); }
    int nbMemos() const { return int(memos(false).size()); }
    int nbPlanifie() const;
    int nbTout() const { return nbOuvertes({}); }
    QVariantList listes() const;
    bool annulable() const { return !m_supprimes.isEmpty(); }

    void choisirListe(const QString &id);
    void filtrer(const QString &texte);
    void filtrerImportance(int bits);
    void choisirPeriode(int p);
    void trierParPriorite(bool oui);
    void montrerTerminees(bool oui);

    /// Relit la base, après une synchronisation.
    void relire();
    /// Identifiants affichés, dans l'ordre.
    QStringList taches(bool terminees, bool filtre = true) const;
    QStringList memos(bool filtre = true) const;
    static int periodeDe(const QString &echeance);
    static QString nomPeriode(int periode);
    const Ligne *element(const QString &id) const;
    Q_INVOKABLE QVariantMap apercu(const QString &id) const;

    Q_INVOKABLE void choisirPlanifie();
    Q_INVOKABLE QVariantMap fiche(const QString &id) const;
    Q_INVOKABLE QString ajouter(const QString &type, const QString &titre);
    /// Change un champ : title, body, due_date, importance, estimate_minutes,
    /// list_id. `undefined` ou `null` efface la valeur.
    Q_INVOKABLE void changer(const QString &id, const QString &champ, const QVariant &valeur);
    Q_INVOKABLE void basculerFaite(const QString &id);
    Q_INVOKABLE void supprimer(const QString &id) { supprimerTous({id}); }
    Q_INVOKABLE void supprimerTous(const QStringList &ids);
    Q_INVOKABLE void annulerSuppression();
    /// La dernière suppression n'est plus annulable.
    Q_INVOKABLE void oublierSuppression();
    Q_INVOKABLE void transformer(const QString &id);
    Q_INVOKABLE QString creerLie(const QString &id);
    Q_INVOKABLE void lier(const QString &a, const QString &b);
    Q_INVOKABLE void delier(const QString &a, const QString &b);
    Q_INVOKABLE bool attendre(const QString &tache, const QString &autre);
    Q_INVOKABLE void nePlusAttendre(const QString &tache, const QString &autre);
    /// Éléments qu'on peut lier ([attente] : tâches qu'on peut attendre).
    Q_INVOKABLE QVariantList candidats(const QString &id, bool attente, const QString &texte) const;

    Q_INVOKABLE void ajouterEtape(const QString &id, const QString &titre);
    Q_INVOKABLE void basculerEtape(const QString &id, const QString &etape);
    Q_INVOKABLE void renommerEtape(const QString &id, const QString &etape, const QString &titre);

    Q_INVOKABLE void creerListe(const QString &nom);
    Q_INVOKABLE void renommerListe(const QString &id, const QString &nom);
    Q_INVOKABLE void supprimerListe(const QString &id);

    Q_INVOKABLE QString texteEcheance(const QString &iso) const;
    Q_INVOKABLE QString texteDuree(int minutes) const;
    /// Date dans [jours] jours, au format AAAA-MM-JJ ; -1 : lundi prochain.
    Q_INVOKABLE QString dateDans(int jours) const;

signals:
    void change();
    /// Modification faite ici, à envoyer.
    void modifie();

private:
    using Table = QHash<QString, Ligne>;
    const Table &table(const char *nom) const;
    void notifier(bool local = true);
    void enregistrer(const Ligne &apres, const Ligne &avant);
    void enregistrerAutre(const QString &table, Ligne &l);
    void effacer(const QString &id);
    void suppressionLogique(const QString &table, Ligne &l, bool supprime);
    Ligne nouvelle(const QString &id = {}) const;
    void modifierEtapes(const QString &id, const std::function<void(QVariantList &)> &f);
    bool visible(const Ligne &i) const;
    bool correspond(const Ligne &i) const;
    bool avant(const Ligne &a, const Ligne &b) const;
    int score(const Ligne &i) const;
    bool bloquee(const QString &id) const;
    QStringList attendues(const QString &id) const;
    QStringList liesA(const QString &id) const;
    Ligne *trouver(const QString &table, const char *ca, const QString &a, const char *cb, const QString &b);
    int nbOuvertes(const QString &liste) const;
    const Ligne *liste(const QString &id) const;

    Base &m_base;
    QString m_appareil;
    QHash<QString, Table> m_tables;
    int m_revision = 0;
    mutable qint64 m_dernierAjout = 0;
    QString m_listeId;
    bool m_planifie = false;
    QString m_filtre;
    QStringList m_mots;
    int m_filtreImportance = 0;
    int m_periode = -1;
    bool m_parPriorite = true;
    bool m_montrerTerminees = false;
    /// Dernière suppression, annulable : (table, identifiant).
    QList<QPair<QString, QString>> m_supprimes;
};

/// Lignes d'une liste à l'écran (tâches ou mémos). Les différences seules
/// sont signalées à la vue : pas de reconstruction complète.
class ModeleElements : public QAbstractListModel {
    Q_OBJECT
public:
    ModeleElements(Magasin &m, bool memos, QObject *parent = nullptr);
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    Q_INVOKABLE int rang(const QString &id) const { return int(m_ids.indexOf(id)); }

private:
    enum Role { Id = Qt::UserRole + 1, Donnees, Section };
    void actualiser();
    Magasin &m_magasin;
    bool m_memos;
    QStringList m_ids;
    QHash<QString, QVariantMap> m_apercus;
};
