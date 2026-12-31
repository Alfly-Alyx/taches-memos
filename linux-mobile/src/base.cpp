#include "base.h"
#include "erreurs.h"
#include "langue.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QSqlError>
#include <QSqlQuery>
#include <QSqlRecord>
#include <QUuid>

namespace {
constexpr int kSchema = 8;
constexpr qint64 kDureeReservation = 24LL * 3600 * 1000;

/// Champs d'un élément fusionnés séparément (nom → colonnes), comme dans
/// AppDatabase.itemFields.
const QList<QPair<QString, QStringList>> &champs()
{
    static const QList<QPair<QString, QStringList>> c = {
        {"kind", {"kind"}},
        {"list", {"list_id"}},
        {"title", {"title"}},
        {"body", {"body"}},
        {"done", {"done", "completed_at"}},
        {"due", {"due_date"}},
        {"importance", {"importance"}},
        {"estimate", {"estimate_minutes"}},
        {"position", {"position"}},
        {"deleted", {"deleted"}},
        {"steps", {"steps"}},
        {"reminders", {"reminders"}},
    };
    return c;
}

bool pareil(const QVariant &a, const QVariant &b)
{
    if (a.isNull() || b.isNull())
        return a.isNull() && b.isNull();
    return a.toString() == b.toString();
}

QMap<QString, qint64> heures(const QVariant &brut)
{
    QMap<QString, qint64> r;
    const QJsonObject o = QJsonDocument::fromJson(brut.toString().toUtf8()).object();
    for (auto it = o.begin(); it != o.end(); ++it)
        if (it.value().isDouble())
            r[it.key()] = it.value().toInteger();
    return r;
}

QString heuresTexte(const QMap<QString, qint64> &h)
{
    QJsonObject o;
    for (auto it = h.begin(); it != h.end(); ++it)
        o[it.key()] = it.value();
    return QString::fromUtf8(QJsonDocument(o).toJson(QJsonDocument::Compact));
}

/// À date égale, l'identifiant d'appareil le plus grand l'emporte.
bool plusRecente(const Ligne &a, const Ligne &b)
{
    const qint64 ta = a["updated_at"].toLongLong(), tb = b["updated_at"].toLongLong();
    return ta != tb ? ta > tb : a["updated_by"].toString() > b["updated_by"].toString();
}

/// Voir AppDatabase._refWins.
bool associationGagne(const Ligne &r, const Ligne &l)
{
    const auto est = [](const Ligne &m, const char *etat) {
        return m["state"].toString() == QLatin1String(etat) && m["deleted"].toInt() == 0;
    };
    if (est(r, "claim") && est(l, "claim")) {
        const qint64 d = r["created_at"].toLongLong() - l["created_at"].toLongLong();
        if (qAbs(d) > kDureeReservation)
            return d > 0;
        return d != 0 ? d < 0 : r["updated_by"].toString() < l["updated_by"].toString();
    }
    if (est(r, "claim") && est(l, "live"))
        return false;
    if (est(r, "live") && est(l, "claim"))
        return true;
    return plusRecente(r, l);
}
}

const QStringList &Base::tables()
{
    static const QStringList t = {"lists", "items", "links", "deps", "suggestions", "refs"};
    return t;
}

Base::Base(const QString &fichier)
    : m_connexion(QUuid::createUuid().toString(QUuid::WithoutBraces))
{
    m_db = QSqlDatabase::addDatabase("QSQLITE", m_connexion);
    m_db.setDatabaseName(fichier);
    m_db.setConnectOptions("QSQLITE_BUSY_TIMEOUT=8000");
    if (!m_db.open())
        throw Erreur(m_db.lastError().text());
    requete("PRAGMA journal_mode = WAL");
    requete("PRAGMA synchronous = NORMAL");
    creer();
}

Base::~Base()
{
    m_db.close();
    m_db = QSqlDatabase();
    QSqlDatabase::removeDatabase(m_connexion);
}

void Base::creer()
{
    const int version = requete("PRAGMA user_version").value(0).value("user_version").toInt();
    if (version > kSchema)
        throw Erreur(tr_("Base écrite par une version plus récente."));
    if (version == kSchema)
        return;
    transaction([this] {
        const QString fin = "created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,"
                            "updated_by TEXT NOT NULL, deleted INTEGER NOT NULL DEFAULT 0,"
                            "dirty INTEGER NOT NULL DEFAULT 1)";
        const QString t = "CREATE TABLE IF NOT EXISTS ";
        requete(t + "meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)");
        requete(t + "lists (id TEXT PRIMARY KEY, name TEXT NOT NULL, position INTEGER NOT NULL," + fin);
        requete(t
                + "items (id TEXT PRIMARY KEY, kind TEXT NOT NULL CHECK (kind IN ('task','memo')),"
                  "list_id TEXT, title TEXT NOT NULL, body TEXT NOT NULL DEFAULT '',"
                  "done INTEGER NOT NULL DEFAULT 0, due_date TEXT,"
                  "importance INTEGER NOT NULL DEFAULT 0, estimate_minutes INTEGER,"
                  "position INTEGER NOT NULL DEFAULT 0, completed_at INTEGER, steps TEXT,"
                  "field_times TEXT, reminders TEXT," + fin);
        requete(t + "links (id TEXT PRIMARY KEY, a_id TEXT NOT NULL, b_id TEXT NOT NULL," + fin);
        requete(t + "deps (id TEXT PRIMARY KEY, task_id TEXT NOT NULL, depends_on_id TEXT NOT NULL," + fin);
        requete(t + "suggestions (id TEXT PRIMARY KEY, data TEXT NOT NULL," + fin);
        requete(t
                + "refs (id TEXT PRIMARY KEY, support TEXT NOT NULL, item_id TEXT NOT NULL,"
                  "state TEXT NOT NULL, remote_id TEXT," + fin);
        requete(QString("PRAGMA user_version = %1").arg(kSchema));
    });
}

QList<Ligne> Base::requete(const QString &sql, const QVariantList &valeurs)
{
    QSqlQuery q(m_db);
    q.setForwardOnly(true);
    if (!q.prepare(sql))
        throw Erreur(q.lastError().text());
    for (const QVariant &v : valeurs)
        q.addBindValue(v);
    if (!q.exec())
        throw Erreur(q.lastError().text());
    QList<Ligne> r;
    while (q.next()) {
        const QSqlRecord rec = q.record();
        Ligne l;
        for (int i = 0; i < rec.count(); ++i)
            l.insert(rec.fieldName(i), rec.isNull(i) ? QVariant() : rec.value(i));
        r.append(l);
    }
    return r;
}

void Base::transaction(const std::function<void()> &travail)
{
    if (m_enTransaction)
        return travail();
    // IMMEDIATE : l'écran et la synchronisation ont chacun leur connexion.
    requete("BEGIN IMMEDIATE");
    m_enTransaction = true;
    try {
        travail();
        requete("COMMIT");
        m_enTransaction = false;
    } catch (...) {
        m_enTransaction = false;
        QSqlQuery(m_db).exec("ROLLBACK");
        throw;
    }
}

const QStringList &Base::colonnes(const QString &table)
{
    QStringList &c = m_colonnes[table];
    if (c.isEmpty())
        for (const Ligne &l : requete(QString("PRAGMA table_info(%1)").arg(table)))
            c << l["name"].toString();
    return c;
}

void Base::remplacer(const QString &table, const Ligne &ligne)
{
    QStringList noms, marques;
    QVariantList valeurs;
    for (auto it = ligne.begin(); it != ligne.end(); ++it) {
        noms << it.key();
        marques << "?";
        // Un QString vide mais « nul » serait enregistré NULL par Qt.
        const QVariant &v = it.value();
        valeurs << (v.typeId() == QMetaType::QString && v.toString().isNull() ? QVariant(QString(""))
                                                                              : v);
    }
    requete(QString("INSERT OR REPLACE INTO %1 (%2) VALUES (%3)")
                .arg(table, noms.join(','), marques.join(',')),
            valeurs);
}

QString Base::reglage(const QString &cle)
{
    return requete("SELECT value FROM meta WHERE key = ?", {cle}).value(0).value("value").toString();
}

void Base::ecrireReglage(const QString &cle, const QString &valeur)
{
    if (valeur.isNull())
        requete("DELETE FROM meta WHERE key = ?", {cle});
    else
        remplacer("meta", {{"key", cle}, {"value", valeur}});
}

QString Base::idAppareil()
{
    QString id = reglage("device_id");
    if (id.isEmpty()) {
        id = QUuid::createUuid().toString(QUuid::WithoutBraces);
        ecrireReglage("device_id", id);
    }
    return id;
}

QList<Ligne> Base::lire(const QString &table) { return requete("SELECT * FROM " + table); }

void Base::ecrire(const QString &table, const Ligne &ligne)
{
    Ligne l = ligne;
    l["dirty"] = 1;
    remplacer(table, l);
}

Ligne Base::ecrireElement(const Ligne &apres, const Ligne &avant, qint64 maintenant,
                          const QString &appareil)
{
    Ligne ligne;
    transaction([&] {
        const QList<Ligne> cur = requete("SELECT * FROM items WHERE id = ?", {apres["id"]});
        if (cur.isEmpty()) {
            const qint64 t = qMax(maintenant, apres["updated_at"].toLongLong());
            QMap<QString, qint64> h;
            for (const auto &c : champs())
                h[c.first] = t;
            ligne = apres;
            ligne["updated_at"] = t;
            ligne["updated_by"] = appareil;
            ligne["field_times"] = heuresTexte(h);
        } else {
            ligne = cur.first();
            const Ligne reference = avant.isEmpty() ? ligne : avant;
            // Au moins 1 ms après la version connue : une horloge en retard
            // ne doit pas faire perdre la modification.
            const qint64 t = qMax(maintenant, ligne["updated_at"].toLongLong() + 1);
            QMap<QString, qint64> h = heures(ligne["field_times"]);
            bool change = false;
            for (const auto &c : champs()) {
                bool different = false;
                for (const QString &col : c.second)
                    different |= !pareil(apres[col], reference[col]);
                if (!different)
                    continue;
                for (const QString &col : c.second)
                    ligne[col] = apres[col];
                h[c.first] = t;
                change = true;
            }
            if (!change)
                return;
            ligne["updated_at"] = t;
            ligne["updated_by"] = appareil;
            ligne["field_times"] = heuresTexte(h);
        }
        ligne["dirty"] = 1;
        remplacer("items", ligne);
    });
    return ligne;
}

QList<Ligne> Base::aEnvoyer(const QString &table)
{
    QList<Ligne> r = requete("SELECT * FROM " + table + " WHERE dirty = 1");
    for (Ligne &l : r) {
        l.remove("dirty");
        // Jamais de rappel réglé : colonne omise, pour les versions sans
        // rappels (0.3.9 et avant).
        if (table == u"items" && l["reminders"].isNull())
            l.remove("reminders");
    }
    return r;
}

int Base::nombreAEnvoyer()
{
    int n = 0;
    for (const QString &t : tables())
        n += requete("SELECT COUNT(*) AS n FROM " + t + " WHERE dirty = 1").first()["n"].toInt();
    return n;
}

void Base::marquerEnvoye(const QString &table, const QString &id, qint64 modifieLe)
{
    requete("UPDATE " + table + " SET dirty = 0 WHERE id = ? AND updated_at = ?", {id, modifieLe});
}

void Base::oublierSynchro()
{
    transaction([this] {
        requete("DELETE FROM meta WHERE key LIKE 'sync\\_%' ESCAPE '\\'");
        for (const QString &t : tables())
            requete("UPDATE " + t + " SET dirty = 1");
    });
}

bool Base::fusionner(const QString &table, const Ligne &recue)
{
    if (!tables().contains(table))
        return false;
    const QStringList &connues = colonnes(table);
    for (auto it = recue.begin(); it != recue.end(); ++it)
        if (!connues.contains(it.key()))
            throw ErreurVersion(table + "." + it.key());
    for (const char *c : {"id", "created_at", "updated_at", "updated_by"})
        if (recue[c].isNull())
            throw ErreurFichier(table);
    bool applique = false;
    transaction([&] {
        const QList<Ligne> cur = requete("SELECT * FROM " + table + " WHERE id = ?", {recue["id"]});
        if (!cur.isEmpty()) {
            if (table == u"items") {
                applique = fusionnerElement(cur.first(), recue);
                return;
            }
            if (!(table == u"refs" ? associationGagne(recue, cur.first())
                                   : plusRecente(recue, cur.first())))
                return;
        }
        Ligne l = recue;
        l["dirty"] = 0;
        remplacer(table, l);
        applique = true;
    });
    return applique;
}

/// Pour chaque champ, la modification la plus récente l'emporte (à égalité,
/// celle de la version la plus récente de l'élément).
bool Base::fusionnerElement(const Ligne &locale, const Ligne &recue)
{
    const bool recente = plusRecente(recue, locale);
    const QMap<QString, qint64> hl = heures(locale["field_times"]), hr = heures(recue["field_times"]);
    Ligne f = locale;
    QMap<QString, qint64> h;
    bool change = false;
    for (const auto &c : champs()) {
        bool present = true;
        for (const QString &col : c.second)
            present &= recue.contains(col);
        if (!present) {
            if (hl.contains(c.first))
                h[c.first] = hl[c.first];
            continue;
        }
        const qint64 tl = hl.value(c.first), tr = hr.value(c.first);
        if (tr > tl || (tr == tl && recente)) {
            for (const QString &col : c.second) {
                if (!pareil(f[col], recue[col])) {
                    f[col] = recue[col];
                    change = true;
                }
            }
            h[c.first] = tr;
        } else {
            h[c.first] = tl;
        }
    }
    if (recente) {
        f["updated_at"] = recue["updated_at"];
        f["updated_by"] = recue["updated_by"];
    }
    if (!change && !recente && h == hl)
        return false;
    f["field_times"] = heuresTexte(h);
    remplacer("items", f);
    return change;
}
