#include "magasin.h"
#include "langue.h"
#include "stockage.h"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLocale>
#include <QSet>
#include <QUuid>
#include <algorithm>

namespace {
QString uuid() { return QUuid::createUuid().toString(QUuid::WithoutBraces); }
qint64 maintenant() { return QDateTime::currentMSecsSinceEpoch(); }
bool supprime(const Ligne &l) { return l["deleted"].toInt() == 1; }
bool estTache(const Ligne &l) { return l["kind"].toString() == u"task"; }
bool faite(const Ligne &l) { return l["done"].toInt() == 1; }

QVariantList etapes(const Ligne &l)
{
    return QJsonDocument::fromJson(l["steps"].toString().toUtf8()).array().toVariantList();
}

QLocale locale() { return Langue::anglais() ? QLocale(QLocale::English) : QLocale(QLocale::French); }
}

Magasin::Magasin(Base &base, QObject *parent)
    : QObject(parent), m_base(base), m_appareil(base.idAppareil())
{
    m_parPriorite = base.reglage("tri") != u"creation";
    relire();
}

void Magasin::relire()
{
    m_base.transaction([this] {
        for (const QString &t : Base::tables()) {
            Table table;
            for (Ligne &l : m_base.lire(t)) {
                l.remove("dirty");
                table.insert(l["id"].toString(), l);
            }
            m_tables[t] = table;
        }
    });
    if (!liste(m_listeId))
        m_listeId.clear();
    notifier(false);
}

void Magasin::notifier(bool local)
{
    ++m_revision;
    emit change();
    if (local)
        emit modifie();
}

const Magasin::Table &Magasin::table(const char *nom) const
{
    // Toutes les tables sont remplies par relire(), dès la construction.
    return *m_tables.constFind(QLatin1String(nom));
}

const Ligne *Magasin::element(const QString &id) const
{
    const Table &t = table("items");
    const auto it = t.constFind(id);
    return it == t.constEnd() || supprime(*it) ? nullptr : &*it;
}

const Ligne *Magasin::liste(const QString &id) const
{
    const Table &t = table("lists");
    const auto it = t.constFind(id);
    return it == t.constEnd() || supprime(*it) ? nullptr : &*it;
}

// ---------------------------------------------------------------- Affichage

QString Magasin::titre() const
{
    if (m_planifie)
        return tr_("Planifié");
    const Ligne *l = liste(m_listeId);
    return l ? (*l)["name"].toString() : tr_("Tout");
}

int Magasin::nbOuvertes(const QString &idListe) const
{
    int n = 0;
    for (const Ligne &i : m_tables["items"])
        n += !supprime(i) && estTache(i) && !faite(i)
            && (idListe.isEmpty() || i["list_id"].toString() == idListe);
    return n;
}

int Magasin::nbPlanifie() const
{
    int n = 0;
    for (const Ligne &i : m_tables["items"])
        n += !supprime(i) && estTache(i) && !faite(i) && !i["due_date"].isNull();
    return n;
}

QVariantList Magasin::listes() const
{
    QList<Ligne> r;
    for (const Ligne &l : m_tables["lists"])
        if (!supprime(l))
            r << l;
    std::sort(r.begin(), r.end(), [](const Ligne &a, const Ligne &b) {
        const int pa = a["position"].toInt(), pb = b["position"].toInt();
        return pa != pb ? pa < pb : a["created_at"].toLongLong() < b["created_at"].toLongLong();
    });
    QVariantList v;
    for (const Ligne &l : r) {
        int faites = 0;
        for (const Ligne &i : m_tables["items"])
            faites += !supprime(i) && estTache(i) && faite(i) && i["list_id"].toString() == l["id"].toString();
        const int ouvertes = nbOuvertes(l["id"].toString());
        v << QVariantMap{{"id", l["id"]}, {"nom", l["name"]}, {"nombre", ouvertes},
                         {"avancement", faites ? double(faites) / (faites + ouvertes) : 0.0}};
    }
    return v;
}

void Magasin::choisirListe(const QString &id)
{
    m_planifie = false;
    m_listeId = liste(id) ? id : QString();
    notifier(false);
}

void Magasin::choisirPlanifie()
{
    m_planifie = true;
    m_periode = -1;
    m_listeId.clear();
    notifier(false);
}

void Magasin::filtrer(const QString &texte)
{
    if (texte == m_filtre)
        return;
    m_filtre = texte;
    m_mots = sansAccents(texte).split(' ', Qt::SkipEmptyParts);
    notifier(false);
}

void Magasin::filtrerImportance(int bits)
{
    m_filtreImportance = bits;
    notifier(false);
}

void Magasin::choisirPeriode(int p)
{
    m_periode = p;
    notifier(false);
}

int Magasin::periodeDe(const QString &echeance)
{
    const QDate auj = QDate::currentDate();
    const qint64 j = auj.daysTo(QDate::fromString(echeance, Qt::ISODate));
    return j < 0 ? 0 : j == 0 ? 1 : j == 1 ? 2 : j <= 7 - auj.dayOfWeek() ? 3 : 4;
}

QString Magasin::nomPeriode(int p)
{
    return p == 0 ? tr_("En retard")
        : p == 1  ? tr_("Aujourd'hui")
        : p == 2  ? tr_("Demain")
        : p == 3  ? tr_("Cette semaine")
                  : tr_("Plus tard");
}

void Magasin::trierParPriorite(bool oui)
{
    m_parPriorite = oui;
    m_base.ecrireReglage("tri", oui ? "priorite" : "creation");
    notifier(false);
}

void Magasin::montrerTerminees(bool oui)
{
    m_montrerTerminees = oui;
    notifier(false);
}

bool Magasin::visible(const Ligne &i) const
{
    if (supprime(i))
        return false;
    if (m_planifie)
        return !estTache(i) || !i["due_date"].isNull();
    return m_listeId.isEmpty() || i["list_id"].toString() == m_listeId;
}

bool Magasin::correspond(const Ligne &i) const
{
    if (estTache(i) && m_filtreImportance && !(m_filtreImportance & 1 << i["importance"].toInt()))
        return false;
    if (m_planifie && m_periode >= 0 && estTache(i) && !faite(i) && periodeDe(i["due_date"].toString()) != m_periode)
        return false;
    if (m_mots.isEmpty())
        return true;
    QString foin = i["title"].toString() + " " + i["body"].toString();
    for (const QVariant &e : etapes(i))
        foin += " " + e.toMap()["t"].toString();
    foin = sansAccents(foin);
    return std::all_of(m_mots.begin(), m_mots.end(), [&](const QString &m) { return foin.contains(m); });
}

/// Importance et urgence, comme lib/state/priority.dart.
int Magasin::score(const Ligne &i) const
{
    int s = i["importance"].toInt() * 10;
    const QDate d = QDate::fromString(i["due_date"].toString(), Qt::ISODate);
    if (d.isValid()) {
        const qint64 j = QDate::currentDate().daysTo(d);
        s += j < 0 ? 40 : j == 0 ? 30 : j <= 2 ? 20 : j <= 7 ? 10 : 2;
    }
    return s;
}

bool Magasin::avant(const Ligne &a, const Ligne &b) const
{
    const int sa = score(a), sb = score(b);
    if (sa != sb)
        return sa > sb;
    const auto date = [](const Ligne &l) {
        return l["due_date"].isNull() ? QString("9999-99-99") : l["due_date"].toString();
    };
    const QString da = date(a), db = date(b);
    if (da != db)
        return da < db;
    const qint64 ca = a["created_at"].toLongLong(), cb = b["created_at"].toLongLong();
    return ca != cb ? ca < cb : a["id"].toString() < b["id"].toString();
}

QStringList Magasin::taches(bool terminees, bool filtre) const
{
    struct Cle {
        const Ligne *l;
        bool bloquee;
    };
    QList<Cle> r;
    const Table &t = table("items");
    for (auto it = t.cbegin(); it != t.cend(); ++it)
        if (estTache(*it) && faite(*it) == terminees && visible(*it) && (!filtre || correspond(*it)))
            r.append({&*it, !terminees && bloquee(it.key())});
    std::sort(r.begin(), r.end(), [&](const Cle &x, const Cle &y) {
        const Ligne &a = *x.l, &b = *y.l;
        if (terminees)
            return a["completed_at"].toLongLong() > b["completed_at"].toLongLong();
        if (m_planifie && a["due_date"] != b["due_date"])
            return a["due_date"].toString() < b["due_date"].toString();
        if (!m_planifie && !m_parPriorite)
            return a["created_at"].toLongLong() < b["created_at"].toLongLong();
        // Une tâche qui en attend une autre passe après.
        if (!m_planifie && x.bloquee != y.bloquee)
            return y.bloquee;
        return avant(a, b);
    });
    QStringList ids;
    for (const Cle &c : r)
        ids << (*c.l)["id"].toString();
    return ids;
}

QStringList Magasin::memos(bool filtre) const
{
    QList<const Ligne *> r;
    const Table &t = table("items");
    for (auto it = t.cbegin(); it != t.cend(); ++it)
        if (!estTache(*it) && visible(*it) && (!filtre || correspond(*it)))
            r << &*it;
    std::sort(r.begin(), r.end(), [](const Ligne *a, const Ligne *b) {
        return (*a)["updated_at"].toLongLong() > (*b)["updated_at"].toLongLong();
    });
    QStringList ids;
    for (const Ligne *l : r)
        ids << (*l)["id"].toString();
    return ids;
}

QVariantMap Magasin::apercu(const QString &id) const
{
    const Ligne *p = element(id);
    if (!p)
        return {};
    const Ligne &i = *p;
    const QString due = i["due_date"].toString();
    const Ligne *l = liste(i["list_id"].toString());
    QStringList attend;
    if (estTache(i) && !faite(i))
        for (const QString &a : attendues(id))
            if (!faite(*element(a)))
                attend << (*element(a))["title"].toString();
    const int liens = int(liesA(id).size());
    const QDateTime modifie = QDateTime::fromMSecsSinceEpoch(i["updated_at"].toLongLong());
    const QDate auj = QDate::currentDate(), jour = modifie.date();
    return {{"id", id},
            {"dateCourte", jour == auj ? modifie.toString("HH:mm")
                 : locale().toString(jour, Langue::anglais() ? (jour.year() == auj.year() ? "MMM d" : "MMM d, yyyy")
                                                             : (jour.year() == auj.year() ? "d MMM" : "d MMM yyyy"))},
            {"attend", attend.isEmpty() ? QString() : tr_("Attend : %1").arg(attend.join(", "))},
            {"tache", estTache(i)},
            {"titre", i["title"]},
            {"extrait", i["body"].toString().simplified().left(160)},
            {"faite", faite(i)},
            {"echeance", due},
            {"echeanceTexte", due.isEmpty() ? QString() : texteEcheance(due)},
            {"enRetard", !due.isEmpty() && due < QDate::currentDate().toString(Qt::ISODate)},
            {"importance", i["importance"].toInt()},
            {"duree", i["estimate_minutes"].toInt()},
            {"etapes", etapes(i)},
            {"liste", l && m_listeId.isEmpty() ? (*l)["name"].toString() : QString()},
            {"liens", liens == 0 ? QString() : liens == 1 ? tr_("1 lien") : tr_("%1 liens").arg(liens)},
            {"bloquee", bloquee(id)}};
}

QVariantMap Magasin::fiche(const QString &id) const
{
    const Ligne *i = element(id);
    if (!i)
        return {};
    QVariantMap f = apercu(id);
    const Ligne *l = liste((*i)["list_id"].toString());
    f["note"] = (*i)["body"];
    f["listeId"] = l ? (*l)["id"] : QString();
    f["listeNom"] = l ? (*l)["name"].toString() : QString();
    const QDateTime d = QDateTime::fromMSecsSinceEpoch((*i)["updated_at"].toLongLong());
    const QString heure = d.toString("HH:mm");
    f["modifie"] = d.date() == QDate::currentDate()
        ? tr_("Modifié aujourd'hui à %1").arg(heure)
        : tr_("Modifié le %1 à %2").arg(locale().toString(d.date(), Langue::anglais() ? "MMMM d, yyyy" : "d MMMM yyyy"), heure);
    QStringList bloque;
    for (const Ligne &x : m_tables["deps"])
        if (!supprime(x) && x["depends_on_id"].toString() == id)
            if (const Ligne *t = element(x["task_id"].toString()); t && !faite(*t))
                bloque << (*t)["title"].toString();
    f["bloque"] = bloque.isEmpty() ? QString() : tr_("Bloque : %1").arg(bloque.join(", "));
    QVariantList liens;
    for (const QString &a : attendues(id))
        liens << QVariantMap{{"id", a}, {"titre", (*element(a))["title"]}, {"attente", true}, {"tache", true}};
    for (const QString &o : liesA(id))
        liens << QVariantMap{{"id", o},
                             {"titre", (*element(o))["title"]},
                             {"attente", false},
                             {"tache", estTache(*element(o))},
                             {"faite", faite(*element(o))}};
    f["relations"] = liens;
    return f;
}

QString Magasin::texteEcheance(const QString &iso) const
{
    const QDate d = QDate::fromString(iso, Qt::ISODate);
    if (!d.isValid())
        return {};
    const qint64 j = QDate::currentDate().daysTo(d);
    if (j == 0)
        return tr_("Aujourd'hui");
    if (j == 1)
        return tr_("Demain");
    QString t = locale().toString(d, Langue::anglais() ? "ddd, MMM d" : "ddd d MMM");
    return j < 0 ? tr_("En retard · %1").arg(t) : t;
}

QString Magasin::texteDuree(int m) const
{
    const QChar e(0xa0);
    if (m < 60)
        return QString::number(m) + e + "min";
    return QString::number(m / 60) + e + "h"
        + (m % 60 ? e + QString("%1").arg(m % 60, 2, 10, QChar('0')) : QString());
}

QString Magasin::dateDans(int jours) const
{
    const QDate a = QDate::currentDate();
    return a.addDays(jours < 0 ? 8 - a.dayOfWeek() : jours).toString(Qt::ISODate);
}

// ------------------------------------------------------------- Modifications

Ligne Magasin::nouvelle(const QString &id) const
{
    // Jamais deux éléments à la même milliseconde : l'ordre de création
    // reste celui de la saisie.
    m_dernierAjout = qMax(maintenant(), m_dernierAjout + 1);
    const qint64 t = m_dernierAjout;
    return {{"id", id.isEmpty() ? uuid() : id}, {"created_at", t}, {"updated_at", t},
            {"updated_by", m_appareil}, {"deleted", 0}};
}

void Magasin::enregistrer(const Ligne &apres, const Ligne &avant)
{
    Ligne l = m_base.ecrireElement(apres, avant, maintenant(), m_appareil);
    l.remove("dirty");
    m_tables["items"][l["id"].toString()] = l;
}

void Magasin::enregistrerAutre(const QString &table, Ligne &l)
{
    l["updated_at"] = qMax(maintenant(), l["updated_at"].toLongLong() + 1);
    l["updated_by"] = m_appareil;
    m_base.ecrire(table, l);
    m_tables[table][l["id"].toString()] = l;
}

QString Magasin::ajouter(const QString &type, const QString &titre)
{
    if (titre.trimmed().isEmpty())
        return {};
    Ligne i = nouvelle();
    i.insert({{"kind", type}, {"title", titre.trimmed()}, {"body", ""}, {"done", 0},
              {"importance", 0}, {"position", 0},
              {"list_id", m_listeId.isEmpty() ? QVariant() : QVariant(m_listeId)},
              // Vue Planifié : sans échéance, la tâche n'y apparaîtrait pas.
              {"due_date", m_planifie && type == u"task" ? QVariant(dateDans(0)) : QVariant()},
              {"estimate_minutes", QVariant()}, {"completed_at", QVariant()},
              {"steps", QVariant()}, {"reminders", QVariant()}});
    // Période du filtre qui cacherait la nouvelle tâche, datée d'aujourd'hui.
    if (m_periode != 1)
        m_periode = -1;
    enregistrer(i, {});
    notifier();
    return i["id"].toString();
}

void Magasin::changer(const QString &id, const QString &champ, const QVariant &valeur)
{
    static const QStringList permis = {"title", "body", "due_date", "importance", "estimate_minutes", "list_id"};
    const Ligne *p = element(id);
    if (!p || !permis.contains(champ))
        return;
    const Ligne avant = *p;
    Ligne apres = avant;
    QVariant v = valeur;
    if (!v.isValid() || v.isNull() || (champ != u"body" && v.toString().isEmpty()))
        v = QVariant();
    if (champ == u"title") {
        v = v.toString().trimmed();
        if (v.toString().isEmpty())
            return;
    } else if (champ == u"importance") {
        v = v.toInt();
    } else if (champ == u"estimate_minutes" && v.isValid()) {
        v = v.toInt();
    } else if (champ == u"body") {
        v = v.toString();
    }
    if (v == avant[champ])
        return;
    apres[champ] = v;
    enregistrer(apres, avant);
    notifier();
}

void Magasin::basculerFaite(const QString &id)
{
    const Ligne *p = element(id);
    if (!p || !estTache(*p))
        return;
    const Ligne avant = *p;
    Ligne apres = avant;
    apres["done"] = faite(avant) ? 0 : 1;
    apres["completed_at"] = faite(avant) ? QVariant() : QVariant(maintenant());
    enregistrer(apres, avant);
    notifier();
}

void Magasin::transformer(const QString &id)
{
    const Ligne *p = element(id);
    if (!p)
        return;
    const Ligne avant = *p;
    Ligne apres = avant;
    apres["kind"] = estTache(avant) ? "memo" : "task";
    apres["done"] = 0;
    apres["completed_at"] = QVariant();
    enregistrer(apres, avant);
    notifier();
}

void Magasin::suppressionLogique(const QString &table, Ligne &l, bool oui)
{
    if (table == u"items") {
        const Ligne avant = l;
        Ligne apres = l;
        apres["deleted"] = oui ? 1 : 0;
        enregistrer(apres, avant);
    } else {
        Ligne n = l;
        n["deleted"] = oui ? 1 : 0;
        enregistrerAutre(table, n);
    }
}

void Magasin::effacer(const QString &id)
{
    // Liens, dépendances et suggestion d'IA (d'un autre appareil) partent
    // avec l'élément, et reviennent avec lui.
    QList<QPair<QString, QString>> cibles{{"items", id}};
    const auto ajouter = [&](const QString &nom, const char *a, const char *b) {
        for (const Ligne &l : m_tables[nom])
            if (!supprime(l) && (l[a].toString() == id || l[b].toString() == id))
                cibles.append({nom, l["id"].toString()});
    };
    ajouter("links", "a_id", "b_id");
    ajouter("deps", "task_id", "depends_on_id");
    ajouter("suggestions", "id", "id");
    for (const auto &[table, cle] : cibles) {
        Ligne l = m_tables[table][cle];
        suppressionLogique(table, l, true);
    }
    m_supprimes += cibles;
}

void Magasin::supprimerTous(const QStringList &ids)
{
    m_supprimes.clear();
    m_base.transaction([&] {
        for (const QString &id : ids)
            if (element(id))
                effacer(id);
    });
    notifier();
}

void Magasin::annulerSuppression()
{
    m_base.transaction([&] {
        for (const auto &[table, cle] : std::as_const(m_supprimes)) {
            Ligne l = m_tables[table][cle];
            suppressionLogique(table, l, false);
        }
    });
    m_supprimes.clear();
    notifier();
}

void Magasin::oublierSuppression()
{
    if (m_supprimes.isEmpty())
        return;
    m_supprimes.clear();
    notifier(false);
}

// ----------------------------------------------------------- Liens, attentes

QStringList Magasin::liesA(const QString &id) const
{
    QStringList r;
    for (const Ligne &l : m_tables["links"]) {
        if (supprime(l))
            continue;
        const QString a = l["a_id"].toString(), b = l["b_id"].toString();
        if ((a == id || b == id) && element(a == id ? b : a))
            r << (a == id ? b : a);
    }
    std::sort(r.begin(), r.end(), [&](const QString &x, const QString &y) {
        return (*element(x))["title"].toString() < (*element(y))["title"].toString();
    });
    return r;
}

QStringList Magasin::attendues(const QString &id) const
{
    QStringList r;
    for (const Ligne &d : m_tables["deps"])
        if (!supprime(d) && d["task_id"].toString() == id && element(d["depends_on_id"].toString()))
            r << d["depends_on_id"].toString();
    r.sort();
    return r;
}

bool Magasin::bloquee(const QString &id) const
{
    for (const Ligne &d : m_tables["deps"]) {
        if (supprime(d) || d["task_id"].toString() != id)
            continue;
        const Ligne *a = element(d["depends_on_id"].toString());
        if (a && estTache(*a) && !faite(*a))
            return true;
    }
    return false;
}

Ligne *Magasin::trouver(const QString &table, const char *ca, const QString &a, const char *cb, const QString &b)
{
    for (Ligne &l : m_tables[table])
        if (l[ca].toString() == a && l[cb].toString() == b)
            return &l;
    return nullptr;
}

void Magasin::lier(const QString &x, const QString &y)
{
    if (x == y || !element(x) || !element(y))
        return;
    // Identifiants triés : un même lien n'existe qu'une fois.
    const QString a = qMin(x, y), b = qMax(x, y);
    const Ligne *l = trouver("links", "a_id", a, "b_id", b);
    if (l && !supprime(*l))
        return;
    Ligne n = l ? *l : nouvelle();
    n["a_id"] = a;
    n["b_id"] = b;
    n["deleted"] = 0;
    enregistrerAutre("links", n);
    notifier();
}

void Magasin::delier(const QString &x, const QString &y)
{
    const Ligne *l = trouver("links", "a_id", qMin(x, y), "b_id", qMax(x, y));
    if (!l || supprime(*l))
        return;
    Ligne n = *l;
    n["deleted"] = 1;
    enregistrerAutre("links", n);
    notifier();
}

QString Magasin::creerLie(const QString &id)
{
    const Ligne *p = element(id);
    if (!p)
        return {};
    Ligne n = nouvelle();
    n.insert({{"kind", estTache(*p) ? "memo" : "task"}, {"title", (*p)["title"]}, {"body", (*p)["body"]},
              {"list_id", (*p)["list_id"]}, {"done", 0}, {"importance", 0}, {"position", 0},
              {"due_date", QVariant()}, {"estimate_minutes", QVariant()}, {"completed_at", QVariant()},
              {"steps", QVariant()}, {"reminders", QVariant()}});
    enregistrer(n, {});
    lier(id, n["id"].toString());
    return n["id"].toString();
}

bool Magasin::attendre(const QString &tache, const QString &autre)
{
    const Ligne *t = element(tache), *o = element(autre);
    if (!t || !o || !estTache(*t) || !estTache(*o))
        return false;
    // Refusé si l'autre attend déjà celle-ci, même indirectement.
    QSet<QString> vus;
    QStringList pile{autre};
    while (!pile.isEmpty()) {
        const QString id = pile.takeLast();
        if (id == tache)
            return false;
        if (vus.contains(id))
            continue;
        vus << id;
        pile += attendues(id);
    }
    const Ligne *d = trouver("deps", "task_id", tache, "depends_on_id", autre);
    if (d && !supprime(*d))
        return true;
    Ligne n = d ? *d : nouvelle();
    n["task_id"] = tache;
    n["depends_on_id"] = autre;
    n["deleted"] = 0;
    enregistrerAutre("deps", n);
    notifier();
    return true;
}

void Magasin::nePlusAttendre(const QString &tache, const QString &autre)
{
    const Ligne *d = trouver("deps", "task_id", tache, "depends_on_id", autre);
    if (!d || supprime(*d))
        return;
    Ligne n = *d;
    n["deleted"] = 1;
    enregistrerAutre("deps", n);
    notifier();
}

QVariantList Magasin::candidats(const QString &id, bool attente, const QString &texte) const
{
    const Ligne *p = element(id);
    if (!p)
        return {};
    QSet<QString> exclus{id};
    for (const QString &x : attente ? attendues(id) : liesA(id))
        exclus << x;
    const QString q = sansAccents(texte.trimmed());
    QList<const Ligne *> r;
    const Table &t = table("items");
    for (auto it = t.cbegin(); it != t.cend(); ++it) {
        const bool type = attente ? estTache(*it) && !faite(*it) : estTache(*it) != estTache(*p);
        if (!supprime(*it) && type && !exclus.contains(it.key())
            && sansAccents((*it)["title"].toString()).contains(q))
            r << &*it;
    }
    std::sort(r.begin(), r.end(), [](const Ligne *a, const Ligne *b) {
        return (*a)["updated_at"].toLongLong() > (*b)["updated_at"].toLongLong();
    });
    QVariantList v;
    for (const Ligne *l : r.mid(0, 100))
        v << QVariantMap{{"id", (*l)["id"]}, {"titre", (*l)["title"]}};
    return v;
}

// -------------------------------------------------------------------- Étapes

void Magasin::modifierEtapes(const QString &id, const std::function<void(QVariantList &)> &f)
{
    const Ligne *p = element(id);
    if (!p)
        return;
    const Ligne avant = *p;
    QVariantList e = etapes(avant);
    f(e);
    Ligne apres = avant;
    apres["steps"] = e.isEmpty()
        ? QVariant()
        : QVariant(QString::fromUtf8(QJsonDocument(QJsonArray::fromVariantList(e)).toJson(QJsonDocument::Compact)));
    if (apres["steps"] == avant["steps"])
        return;
    enregistrer(apres, avant);
    notifier();
}

void Magasin::ajouterEtape(const QString &id, const QString &titre)
{
    if (titre.trimmed().isEmpty())
        return;
    modifierEtapes(id, [&](QVariantList &e) {
        e << QVariantMap{{"id", uuid()}, {"t", titre.trimmed()}, {"f", false}};
    });
}

void Magasin::basculerEtape(const QString &id, const QString &etape)
{
    modifierEtapes(id, [&](QVariantList &e) {
        for (QVariant &v : e) {
            QVariantMap m = v.toMap();
            if (m["id"].toString() == etape)
                m["f"] = !m["f"].toBool();
            v = m;
        }
    });
}

/// Titre vide : l'étape est supprimée.
void Magasin::renommerEtape(const QString &id, const QString &etape, const QString &titre)
{
    modifierEtapes(id, [&](QVariantList &e) {
        QVariantList r;
        for (const QVariant &v : std::as_const(e)) {
            QVariantMap m = v.toMap();
            if (m["id"].toString() == etape) {
                if (titre.trimmed().isEmpty())
                    continue;
                m["t"] = titre.trimmed();
            }
            r << m;
        }
        e = r;
    });
}

// -------------------------------------------------------------------- Listes

void Magasin::creerListe(const QString &nom)
{
    if (nom.trimmed().isEmpty())
        return;
    int position = 0;
    for (const Ligne &l : m_tables["lists"])
        if (!supprime(l))
            position = qMax(position, l["position"].toInt() + 1);
    Ligne l = nouvelle();
    l["name"] = nom.trimmed();
    l["position"] = position;
    enregistrerAutre("lists", l);
    m_listeId = l["id"].toString();
    m_planifie = false;
    notifier();
}

void Magasin::renommerListe(const QString &id, const QString &nom)
{
    const Ligne *p = liste(id);
    if (!p || nom.trimmed().isEmpty())
        return;
    Ligne l = *p;
    l["name"] = nom.trimmed();
    enregistrerAutre("lists", l);
    notifier();
}

/// La liste, ses tâches et ses mémos.
void Magasin::supprimerListe(const QString &id)
{
    const Ligne *p = liste(id);
    if (!p)
        return;
    Ligne l = *p;
    m_supprimes.clear();
    m_base.transaction([&] {
        suppressionLogique("lists", l, true);
        m_supprimes.append({"lists", id});
        QStringList ids;
        for (const Ligne &i : m_tables["items"])
            if (!supprime(i) && i["list_id"].toString() == id)
                ids << i["id"].toString();
        for (const QString &i : ids)
            effacer(i);
    });
    if (m_listeId == id)
        m_listeId.clear();
    notifier();
}

// -------------------------------------------------------------------- Modèle

ModeleElements::ModeleElements(Magasin &m, bool memos, QObject *parent)
    : QAbstractListModel(parent), m_magasin(m), m_memos(memos)
{
    connect(&m, &Magasin::change, this, &ModeleElements::actualiser);
    actualiser();
}

int ModeleElements::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_ids.size());
}

QHash<int, QByteArray> ModeleElements::roleNames() const
{
    return {{Id, "elementId"}, {Donnees, "donnees"}, {Section, "section"}};
}

QVariant ModeleElements::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_ids.size())
        return {};
    const QString &id = m_ids[index.row()];
    const QVariantMap a = m_apercus.value(id);
    switch (role) {
    case Id:
        return id;
    case Donnees:
        return a;
    case Section:
        return a["section"];
    }
    return {};
}

void ModeleElements::actualiser()
{
    QStringList cible = m_memos ? m_magasin.memos() : m_magasin.taches(false);
    if (!m_memos && m_magasin.property("montrerTerminees").toBool())
        cible += m_magasin.taches(true);

    const bool planifie = m_magasin.property("planifie").toBool();
    QHash<QString, QVariantMap> apercus;
    for (const QString &id : cible) {
        QVariantMap a = m_magasin.apercu(id);
        QString section;
        if (a["faite"].toBool()) {
            section = tr_("Terminées");
        } else if (planifie && !m_memos) {
            section = Magasin::nomPeriode(Magasin::periodeDe(a["echeance"].toString()));
        }
        a["section"] = section;
        apercus.insert(id, a);
    }

    const QSet<QString> gardes(cible.cbegin(), cible.cend());
    // Autre liste affichée : tout est remplacé, sans animation.
    const bool rien = std::none_of(m_ids.cbegin(), m_ids.cend(), [&](const QString &i) { return gardes.contains(i); });
    if (rien || qAbs(m_ids.size() - cible.size()) > 50) {
        beginResetModel();
        m_ids = cible;
        m_apercus = apercus;
        endResetModel();
        return;
    }
    const QHash<QString, QVariantMap> anciens = m_apercus;
    m_apercus.insert(apercus);
    for (int i = int(m_ids.size()) - 1; i >= 0; --i) {
        if (!gardes.contains(m_ids[i])) {
            beginRemoveRows({}, i, i);
            m_ids.removeAt(i);
            endRemoveRows();
        }
    }
    for (int i = 0; i < cible.size(); ++i) {
        const int j = int(m_ids.indexOf(cible[i], i));
        if (j < 0) {
            beginInsertRows({}, i, i);
            m_ids.insert(i, cible[i]);
            endInsertRows();
        } else if (j != i) {
            beginMoveRows({}, j, j, {}, i);
            m_ids.move(j, i);
            endMoveRows();
        }
    }
    m_apercus = apercus;
    for (int i = 0; i < m_ids.size(); ++i) {
        const auto a = anciens.constFind(m_ids[i]);
        if (a != anciens.cend() && *a != apercus[m_ids[i]])
            emit dataChanged(index(i), index(i));
    }
}
