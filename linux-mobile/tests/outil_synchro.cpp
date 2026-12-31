// Outil d'essai : une modification puis une synchronisation, sans écran.
// Sert à vérifier l'échange avec l'appli Android et Windows
// (test/linux_mobile_echange_test.dart).
//
// outil-synchro <compte.json> <base.db> [ajouter <titre> | memo <titre> |
//   faite <titre> | note <titre> <texte> | echeance <titre> <AAAA-MM-JJ> |
//   etape <titre> <étape> | supprimer <titre> | lier <titre> <titre>]
// Affiche les éléments en JSON.
#include "base.h"
#include "erreurs.h"
#include "magasin.h"
#include "moteur.h"

#include <QCoreApplication>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <cstdio>

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    const QStringList a = app.arguments();
    if (a.size() < 3)
        return 2;
    try {
        QFile f(a[1]);
        if (!f.open(QIODevice::ReadOnly))
            return 2;
        const QByteArray json = f.readAll();
        Compte compte = Compte::depuisJson(QString::fromUtf8(json));
        const QJsonObject o = QJsonDocument::fromJson(json).object();
        compte.motDePasse = o["motDePasse"].toString();
        compte.clePrivee = o["clePrivee"].toString();

        Base base(a[2]);
        Magasin m(base);
        const auto id = [&](const QString &titre) {
            for (const Ligne &l : base.lire("items"))
                if (l["title"].toString() == titre && l["deleted"].toInt() == 0)
                    return l["id"].toString();
            throw Erreur("introuvable : " + titre);
        };
        const QString cmd = a.value(3);
        if (cmd == "ajouter") m.ajouter("task", a[4]);
        else if (cmd == "memo") m.ajouter("memo", a[4]);
        else if (cmd == "faite") m.basculerFaite(id(a[4]));
        else if (cmd == "note") m.changer(id(a[4]), "body", a[5]);
        else if (cmd == "echeance") m.changer(id(a[4]), "due_date", a[5]);
        else if (cmd == "etape") m.ajouterEtape(id(a[4]), a[5]);
        else if (cmd == "supprimer") m.supprimer(id(a[4]));
        else if (cmd == "lier") m.lier(id(a[4]), id(a[5]));

        const auto stockage = ouvrirStockage(compte);
        stockage->verifier();
        const Espace e = ouvrirEspace(*stockage, compte.secretAcces());
        const Bilan b = synchroniser(*stockage, base, e.chiffreur, base.idAppareil());
        m.relire();
        QJsonArray elements;
        for (const Ligne &l : base.lire("items"))
            if (l["deleted"].toInt() == 0) {
                QJsonObject x = QJsonObject::fromVariantMap(l);
                x["liens"] = m.fiche(l["id"].toString())["relations"].toList().size();
                elements.append(x);
            }
        const QJsonObject r{{"envoyes", b.envoyes}, {"recus", b.recus}, {"illisibles", b.illisibles},
                            {"cree", e.cree}, {"empreinte", compte.empreinte}, {"elements", elements}};
        std::puts(QJsonDocument(r).toJson(QJsonDocument::Compact).constData());
        return 0;
    } catch (const Erreur &e) {
        std::fprintf(stderr, "%s\n", e.what());
        return 1;
    }
}
