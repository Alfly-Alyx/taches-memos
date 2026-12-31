#include "base.h"
#include "crypto.h"
#include "erreurs.h"
#include "magasin.h"
#include "moteur.h"

#include <QAbstractItemModelTester>
#include <QTemporaryDir>
#include <QtTest>

/// Un appareil d'essai : sa base, ses données, le dossier partagé.
struct Appareil {
    Appareil(const QTemporaryDir &d, const QString &nom)
        : base(d.filePath(nom + ".db")), m(base), stockage(d.filePath("serveur")) {}
    Bilan synchro()
    {
        stockage.verifier();
        const Bilan b = synchroniser(stockage, base, ouvrirEspace(stockage, "secret").chiffreur, base.idAppareil());
        m.relire();
        return b;
    }
    Base base;
    Magasin m;
    StockageDossier stockage;
};

class Essais : public QObject {
    Q_OBJECT
private slots:
    void chiffrement();
    void argon2id();
    void espaceMotDePasse();
    void noms();
    void deuxAppareils();
    void champParChamp();
    void suppressionEtAnnulation();
    void colonneInconnue();
    void fichierAbime();
    void rappelsConserves();
    void dependances();
    void triEtFiltre();
    void modele();
};

void Essais::chiffrement()
{
    const Chiffreur c(QByteArray(32, 'k'));
    const QByteArray d = c.chiffrer("bonjour", "a/b");
    QVERIFY(d.startsWith("TM1"));
    QCOMPARE(d.size(), 3 + 12 + 7 + 16);
    QCOMPARE(c.dechiffrer(d, "a/b"), QByteArray("bonjour"));
    QCOMPARE(c.dechiffrer(c.chiffrer("", "x"), "x"), QByteArray());
    QVERIFY_EXCEPTION_THROWN(c.dechiffrer(d, "a/c"), ErreurFichier);
    QByteArray altere = d;
    altere[20] = char(altere[20] ^ 1);
    QVERIFY_EXCEPTION_THROWN(c.dechiffrer(altere, "a/b"), ErreurFichier);
    QVERIFY_EXCEPTION_THROWN(c.dechiffrer("TM1court", "a/b"), ErreurFichier);
}

void Essais::argon2id()
{
    ParametresCle p;
    p.sel = "0123456789abcdef";
    p.memoireKio = 64;
    p.iterations = 1;
    const QByteArray a = Chiffreur::deriver("é", p).cle();
    QCOMPARE(a.size(), 32);
    QCOMPARE(Chiffreur::deriver("é", ParametresCle::depuisJson(p.versJson())).cle(), a);
    QVERIFY(Chiffreur::deriver("e", p).cle() != a);
}

void Essais::espaceMotDePasse()
{
    QTemporaryDir d;
    StockageDossier s(d.path());
    const Espace e = ouvrirEspace(s, "ancien");
    QVERIFY(e.cree);
    QCOMPARE(ouvrirEspace(s, "ancien").chiffreur.cle(), e.chiffreur.cle());
    QVERIFY_EXCEPTION_THROWN(ouvrirEspace(s, "nouveau"), Erreur);
    // Appareil déjà connecté : la clé est reverrouillée.
    QCOMPARE(ouvrirEspace(s, "nouveau", e.chiffreur.cle(), e.id).chiffreur.cle(), e.chiffreur.cle());
    QCOMPARE(ouvrirEspace(s, "nouveau").chiffreur.cle(), e.chiffreur.cle());
}

void Essais::noms()
{
    QCOMPARE(dossierPseudo(" Léa B. "), QString("lea-b"));
    QCOMPARE(dossierPseudo("ALYX"), dossierPseudo("alyx"));
    QCOMPARE(dossierPseudo("Cœur"), QString("coeur"));
    QCOMPARE(dossierPseudo("!!"), QString());
    QCOMPARE(nettoyerHote("https://moi@FTP.exemple.fr:22/www"), QString("ftp.exemple.fr"));
    QCOMPARE(nettoyerHote("net2ftp.cluster010.hosting.ovh.net"), QString("ftp.cluster010.hosting.ovh.net"));
}

void Essais::deuxAppareils()
{
    QTemporaryDir d;
    Appareil a(d, "a"), b(d, "b");
    const QString t = a.m.ajouter("task", "Pain");
    const QString memo = a.m.ajouter("memo", "Code");
    a.m.lier(t, memo);
    a.m.creerListe("Maison");
    a.m.changer(t, "list_id", a.m.property("listeId"));
    QCOMPARE(a.synchro().envoyes, 4);
    QCOMPARE(a.synchro().envoyes, 0);
    QCOMPARE(b.synchro().recus, 4);
    QCOMPARE(b.m.fiche(t)["listeNom"].toString(), QString("Maison"));
    QCOMPARE(b.m.fiche(t)["relations"].toList().size(), 1);
    // Rien n'est renvoyé à celui qui a écrit.
    QCOMPARE(b.synchro().envoyes, 0);
    b.m.basculerFaite(t);
    b.synchro();
    a.synchro();
    QVERIFY(a.m.fiche(t)["faite"].toBool());
}

void Essais::champParChamp()
{
    QTemporaryDir d;
    Appareil a(d, "a"), b(d, "b");
    const QString t = a.m.ajouter("task", "Pain");
    a.synchro();
    b.synchro();
    a.m.changer(t, "title", "Pain complet");
    b.m.changer(t, "importance", 3);
    a.synchro();
    b.synchro();
    a.synchro();
    for (Appareil *x : {&a, &b}) {
        QCOMPARE(x->m.fiche(t)["titre"].toString(), QString("Pain complet"));
        QCOMPARE(x->m.fiche(t)["importance"].toInt(), 3);
    }
}

void Essais::suppressionEtAnnulation()
{
    QTemporaryDir d;
    Appareil a(d, "a"), b(d, "b");
    const QString t = a.m.ajouter("task", "Pain"), memo = a.m.ajouter("memo", "Note");
    a.m.lier(t, memo);
    a.synchro();
    b.synchro();
    a.m.supprimer(t);
    QVERIFY(a.m.annulable());
    QVERIFY(a.m.fiche(memo)["relations"].toList().isEmpty());
    a.synchro();
    b.synchro();
    QVERIFY(b.m.fiche(t).isEmpty());
    a.m.annulerSuppression();
    a.synchro();
    b.synchro();
    QCOMPARE(b.m.fiche(t)["relations"].toList().size(), 1);
}

void Essais::colonneInconnue()
{
    QTemporaryDir d;
    Appareil a(d, "a");
    QVERIFY_EXCEPTION_THROWN(a.base.fusionner("items", {{"id", "x"}, {"couleur", 1}}), ErreurVersion);
}

void Essais::fichierAbime()
{
    QTemporaryDir d;
    Appareil a(d, "a"), b(d, "b");
    a.m.ajouter("task", "Un");
    a.synchro();
    const QString un = "journaux/" + a.base.idAppareil() + "/0000000001.bin";
    const QByteArray bon = *a.stockage.lire(un);
    a.stockage.ecrire(un, "abime");
    a.m.ajouter("task", "Deux");
    a.synchro();
    const Bilan r = b.synchro();
    QCOMPARE(r.illisibles, 1);
    QCOMPARE(r.recus, 1);
    // Réparé sur le serveur : relu à la synchronisation suivante.
    a.stockage.ecrire(un, bon);
    const Bilan r2 = b.synchro();
    QCOMPARE(r2.illisibles, 0);
    QCOMPARE(r2.recus, 1);
    QCOMPARE(b.m.nbTaches(), 2);
}

/// Les rappels réglés sur Android ne sont pas affichés ici : ils doivent
/// survivre à une modification.
void Essais::rappelsConserves()
{
    QTemporaryDir d;
    Appareil a(d, "a");
    const QString t = a.m.ajouter("task", "Pain");
    QVERIFY(!a.base.aEnvoyer("items").first().contains("reminders"));
    Ligne l = a.base.lire("items").first();
    l["reminders"] = "{\"h\":540,\"r\":[]}";
    a.base.ecrire("items", l);
    a.m.relire();
    a.m.changer(t, "title", "Lait");
    QCOMPARE(a.base.aEnvoyer("items").first()["reminders"].toString(), l["reminders"].toString());
}

void Essais::dependances()
{
    QTemporaryDir d;
    Appareil a(d, "a");
    const QString x = a.m.ajouter("task", "X"), y = a.m.ajouter("task", "Y"), z = a.m.ajouter("task", "Z");
    QVERIFY(a.m.attendre(x, y));
    QVERIFY(a.m.attendre(y, z));
    QVERIFY(!a.m.attendre(z, x)); // boucle
    QVERIFY(!a.m.attendre(x, x));
    QCOMPARE(a.m.taches(false), QStringList({z, x, y}));
    a.m.basculerFaite(z);
    QCOMPARE(a.m.taches(false), QStringList({y, x}));
}

void Essais::triEtFiltre()
{
    QTemporaryDir d;
    Appareil a(d, "a");
    const QString x = a.m.ajouter("task", "Été à préparer"), y = a.m.ajouter("task", "Payer");
    a.m.changer(y, "due_date", a.m.dateDans(-1));
    a.m.changer(x, "importance", 3);
    QCOMPARE(a.m.taches(false), QStringList({x, y}));
    a.m.changer(y, "due_date", QDate::currentDate().addDays(-2).toString(Qt::ISODate));
    QCOMPARE(a.m.taches(false), QStringList({y, x}));
    a.m.filtrer("ete PREP");
    QCOMPARE(a.m.taches(false), QStringList({x}));
    a.m.filtrer("");
    a.m.choisirPlanifie();
    QCOMPARE(a.m.taches(false), QStringList({y}));
}

void Essais::modele()
{
    QTemporaryDir d;
    Appareil a(d, "a");
    ModeleElements m(a.m, false);
    // Vérifie la cohérence des signaux d'insertion, de retrait et d'ordre.
    QAbstractItemModelTester testeur(&m, QAbstractItemModelTester::FailureReportingMode::QtTest);
    const QString x = a.m.ajouter("task", "X");
    a.m.ajouter("task", "Y");
    const QString z = a.m.ajouter("task", "Z");
    a.m.changer(z, "importance", 3);
    QCOMPARE(m.rowCount(), 3);
    QCOMPARE(m.data(m.index(0), Qt::UserRole + 1).toString(), z);
    a.m.basculerFaite(x);
    QCOMPARE(m.rowCount(), 2);
    a.m.montrerTerminees(true);
    QCOMPARE(m.rowCount(), 3);
}

QTEST_GUILESS_MAIN(Essais)
#include "essais.moc"
