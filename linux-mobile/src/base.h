#pragma once
#include <QHash>
#include <QSqlDatabase>
#include <QStringList>
#include <QVariantMap>
#include <functional>

using Ligne = QVariantMap;

/// Base SQLite locale, au même schéma que l'appli Android et Windows
/// (lib/data/database.dart, version 8) : les lignes échangées à la
/// synchronisation sont celles des tables.
///
/// Les suppressions sont logiques (colonne `deleted`), pour être propagées.
/// Un objet par fil d'exécution (une connexion chacun).
class Base {
public:
    explicit Base(const QString &fichier);
    ~Base();
    Base(const Base &) = delete;
    Base &operator=(const Base &) = delete;

    static const QStringList &tables();

    QString idAppareil();
    QString reglage(const QString &cle);
    void ecrireReglage(const QString &cle, const QString &valeur); // nul : efface

    QList<Ligne> lire(const QString &table);
    /// Écriture locale : la ligne est marquée à envoyer.
    void ecrire(const QString &table, const Ligne &ligne);
    /// Élément modifié ici : seuls les champs changés depuis [avant] sont
    /// écrits (vide : nouvel élément). Renvoie la ligne enregistrée.
    Ligne ecrireElement(const Ligne &apres, const Ligne &avant, qint64 maintenant,
                        const QString &appareil);

    QList<Ligne> aEnvoyer(const QString &table);
    int nombreAEnvoyer();
    void marquerEnvoye(const QString &table, const QString &id, qint64 modifieLe);
    /// Applique une ligne reçue si elle l'emporte ; vrai si appliquée.
    bool fusionner(const QString &table, const Ligne &recue);
    void oublierSynchro();
    void transaction(const std::function<void()> &travail);

private:
    void creer();
    QList<Ligne> requete(const QString &sql, const QVariantList &valeurs = {});
    void remplacer(const QString &table, const Ligne &ligne);
    bool fusionnerElement(const Ligne &locale, const Ligne &recue);
    const QStringList &colonnes(const QString &table);

    QString m_connexion;
    QSqlDatabase m_db;
    QHash<QString, QStringList> m_colonnes;
    bool m_enTransaction = false;
};
