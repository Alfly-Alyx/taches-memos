#include "moteur.h"
#include "erreurs.h"
#include "langue.h"

#include <QDateTime>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QRegularExpression>
#include <QSet>
#include <QUuid>
#include <algorithm>

namespace {
const QString kEspace = QStringLiteral("espace.json");

QString cheminCle(const QString &id) { return kEspace + "#cle:" + id; }

void verrouiller(Stockage &s, const QString &id, const QByteArray &cle, const QString &secret)
{
    const ParametresCle p = ParametresCle::nouveaux();
    const QByteArray verrouillee = Chiffreur::deriver(secret, p).chiffrer(cle, cheminCle(id));
    const QJsonObject o{{"application", "taches-memos"},
                        {"format", 2},
                        {"space_id", id},
                        {"kdf", p.versJson()},
                        {"key", QString::fromLatin1(verrouillee.toBase64())}};
    s.ecrire(kEspace, QJsonDocument(o).toJson());
}

Ligne depuisJson(const QJsonObject &o)
{
    Ligne l;
    for (auto it = o.begin(); it != o.end(); ++it) {
        const QJsonValue v = it.value();
        if (v.isNull())
            l.insert(it.key(), QVariant());
        else if (v.isDouble())
            l.insert(it.key(), v.toInteger());
        else if (v.isString())
            l.insert(it.key(), v.toString());
        else
            throw ErreurFichier(tr_("Journal incohérent."));
    }
    return l;
}

/// Applique un fichier de journal ; renvoie le nombre de lignes appliquées.
int appliquer(Base &base, const Chiffreur &c, const QByteArray &brut, const QString &chemin,
              const QString &appareil)
{
    const QJsonObject o = QJsonDocument::fromJson(c.dechiffrer(brut, chemin)).object();
    if (o["device"].toString() != appareil || !o["records"].isObject())
        throw ErreurFichier(tr_("Journal incohérent."));
    const QJsonObject lignes = o["records"].toObject();
    int n = 0;
    base.transaction([&] {
        for (const QString &t : Base::tables())
            for (const QJsonValue &v : lignes[t].toArray())
                n += base.fusionner(t, depuisJson(v.toObject()));
    });
    return n;
}
}

Espace ouvrirEspace(Stockage &s, const QString &secret, const QByteArray &cleConnue, const QString &idConnu)
{
    const auto brut = s.lire(kEspace);
    if (!brut) {
        const QString id = QUuid::createUuid().toString(QUuid::WithoutBraces);
        const QByteArray cle = octetsAleatoires(32);
        verrouiller(s, id, cle, secret);
        return {id, Chiffreur(cle), true};
    }
    const QJsonObject o = QJsonDocument::fromJson(*brut).object();
    if (o["format"].toInt() > 2)
        throw Erreur(tr_("Cet espace a été créé par une version plus récente de l'application. "
                         "Mettez l'application à jour."));
    const QString id = o["space_id"].toString();
    if (o["format"].toInt() != 2 || id.isEmpty())
        throw Erreur(tr_("Le fichier %1 du dossier distant est illisible.").arg(kEspace));
    const Chiffreur verrou = Chiffreur::deriver(secret, ParametresCle::depuisJson(o["kdf"].toObject()));
    try {
        const Chiffreur c(verrou.dechiffrer(QByteArray::fromBase64(o["key"].toString().toLatin1()),
                                            cheminCle(id)));
        if (c.valide())
            return {id, c, false};
    } catch (const ErreurFichier &) {
        // Accès différent de celui qui a verrouillé la clé.
    }
    if (cleConnue.size() == 32 && idConnu == id) {
        verrouiller(s, id, cleConnue, secret);
        return {id, Chiffreur(cleConnue), false};
    }
    throw Erreur(tr_("Les données de ce dossier ont été verrouillées avec un autre mot de passe. Si le "
                     "mot de passe du serveur a changé, modifiez-le d'abord sur un appareil déjà "
                     "connecté, puis réessayez ici."));
}

Bilan synchroniser(Stockage &s, Base &base, const Chiffreur &c, const QString &appareil)
{
    static const QRegularExpression motif("^journaux/([0-9a-fA-F-]{8,64})/(\\d{10})\\.bin$");
    Bilan bilan;

    // 1. Réception des fichiers des autres appareils, pas encore lus.
    QMap<QString, QMap<qint64, QString>> parAppareil;
    qint64 dernierIci = 0;
    for (const QString &f : s.lister("journaux")) {
        const auto m = motif.match(f);
        if (!m.hasMatch())
            continue;
        const qint64 n = m.captured(2).toLongLong();
        if (m.captured(1) == appareil)
            dernierIci = qMax(dernierIci, n);
        else
            parAppareil[m.captured(1)][n] = f;
    }
    for (auto a = parAppareil.cbegin(); a != parAppareil.cend(); ++a) {
        const QString cleVu = "sync_seen:" + a.key(), cleEchecs = "sync_failed:" + a.key();
        qint64 vu = base.reglage(cleVu).toLongLong();
        QSet<qint64> echecs;
        for (const QString &e : base.reglage(cleEchecs).split(',', Qt::SkipEmptyParts))
            echecs << e.toLongLong();
        for (auto f = a->cbegin(); f != a->cend(); ++f) {
            if (f.key() <= vu && !echecs.contains(f.key()))
                continue;
            bool ok = false;
            try {
                if (const auto brut = s.lire(f.value())) {
                    bilan.recus += appliquer(base, c, *brut, f.value(), a.key());
                    ok = true;
                }
            } catch (const ErreurStockage &) {
                throw;
            } catch (const ErreurVersion &) {
                bilan.versionPlusRecente = true;
            } catch (const Erreur &) {
                // Un fichier abîmé ne bloque ni les autres ni l'envoi.
            }
            // L'échec est noté avant d'avancer le compteur : une coupure
            // entre les deux ne fait pas oublier le fichier.
            if (ok ? echecs.remove(f.key()) : !echecs.contains(f.key())) {
                if (!ok)
                    echecs << f.key();
                QList<qint64> tries(echecs.cbegin(), echecs.cend());
                std::sort(tries.begin(), tries.end());
                QStringList t;
                for (const qint64 n : tries)
                    t << QString::number(n);
                base.ecrireReglage(cleEchecs, t.isEmpty() ? QString() : t.join(','));
            }
            if (!ok)
                ++bilan.illisibles;
            if (f.key() > vu) {
                vu = f.key();
                base.ecrireReglage(cleVu, QString::number(vu));
            }
        }
    }

    // 2. Envoi des modifications locales, dans un nouveau fichier.
    QJsonObject lignes;
    QList<std::tuple<QString, QString, qint64>> envoyees;
    base.transaction([&] {
        for (const QString &t : Base::tables()) {
            QJsonArray liste;
            for (const Ligne &l : base.aEnvoyer(t)) {
                liste.append(QJsonObject::fromVariantMap(l));
                envoyees.append({t, l["id"].toString(), l["updated_at"].toLongLong()});
            }
            lignes[t] = liste;
        }
    });
    const qint64 maintenant = QDateTime::currentMSecsSinceEpoch();
    if (!envoyees.isEmpty()) {
        // Un fichier publié n'est jamais réécrit : il a peut-être été lu.
        const qint64 n = qMax(qMax<qint64>(base.reglage("sync_next_seq").toLongLong(), 1), dernierIci + 1);
        const QString chemin = QString("journaux/%1/%2.bin").arg(appareil).arg(n, 10, 10, QChar('0'));
        const QJsonObject o{{"format", 1},
                            {"device", appareil},
                            {"seq", n},
                            {"created_at", maintenant},
                            {"records", lignes}};
        s.ecrire(chemin, c.chiffrer(QJsonDocument(o).toJson(QJsonDocument::Compact), chemin));
        base.transaction([&] {
            base.ecrireReglage("sync_next_seq", QString::number(n + 1));
            for (const auto &[t, id, le] : envoyees)
                base.marquerEnvoye(t, id, le);
        });
        bilan.envoyes = int(envoyees.size());
    }
    base.ecrireReglage("sync_last_success", QString::number(maintenant));
    return bilan;
}
