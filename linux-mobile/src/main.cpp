#include "apparence.h"
#include "base.h"
#include "clavier.h"
#include "erreurs.h"
#include "langue.h"
#include "magasin.h"
#include "synchro.h"

#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QFont>
#include <QFontDatabase>
#include <QScreen>
#include <QStandardPaths>

int main(int argc, char **argv)
{
    QGuiApplication::setApplicationName("taches-memos");
    QGuiApplication::setApplicationVersion(VERSION_APPLI);
    QGuiApplication::setDesktopFileName("io.github.alfly_alyx.taches_memos");
    QGuiApplication app(argc, argv);

    // Sur un téléphone, la fenêtre occupe tout l'écran : pas de barre de
    // titre dessinée par Qt.
    const QSize ecran = app.primaryScreen()->size();
    if (qMin(ecran.width(), ecran.height()) < 600)
        qputenv("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1");

    Langue::charger();
    // Même police que l'appli Android et Windows.
    for (const char *f : {"Inter-Regular", "Inter-Medium", "Inter-SemiBold", "InterDisplay-SemiBold"})
        QFontDatabase::addApplicationFont(QString(":/qml/polices/%1.ttf").arg(f));
    QFont police("Inter");
    police.setPixelSize(14);
    police.setLetterSpacing(QFont::AbsoluteSpacing, -0.1);
    app.setFont(police);
    // Style de base de Qt : le plus léger, les couleurs sont dans Theme.qml.
    QQuickStyle::setStyle("Basic");

    const QString dossier = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + "/taches-memos";
    QDir().mkpath(dossier);
    QFile::setPermissions(dossier, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    const QString fichier = dossier + "/taches.db";
    try {
        Base base(fichier);
        Magasin magasin(base);
        ModeleElements taches(magasin, false), memos(magasin, true);
        Synchro synchro(base, magasin, fichier);
        Traducteur traducteur;
        Clavier clavier;
        Apparence apparence;

        QQmlApplicationEngine moteur;
        QQmlContext *c = moteur.rootContext();
        c->setContextProperty("magasin", &magasin);
        c->setContextProperty("modeleTaches", &taches);
        c->setContextProperty("modeleMemos", &memos);
        c->setContextProperty("synchro", &synchro);
        c->setContextProperty("clavier", &clavier);
        c->setContextProperty("apparence", &apparence);
        c->setContextProperty("L", &traducteur);
        c->setContextProperty("versionAppli", app.applicationVersion());
        moteur.load(QUrl("qrc:/qml/Main.qml"));
        if (moteur.rootObjects().isEmpty())
            return 1;
        synchro.demarrer();
        const int code = app.exec();
        synchro.viderAvantFermeture(8000);
        return code;
    } catch (const Erreur &e) {
        qCritical("%s", e.what());
        return 1;
    }
}
