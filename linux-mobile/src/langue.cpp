#include "langue.h"

#include <QFile>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>

namespace {
QHash<QString, QString> textes;
bool enAnglais = false;
}

void Langue::charger(const QString &code)
{
    const QString l = code.isEmpty() ? QLocale::system().uiLanguages().value(0) : code;
    enAnglais = !l.startsWith(u"fr");
    textes.clear();
    if (!enAnglais)
        return;
    QFile f(QStringLiteral(":/traductions/en.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    for (auto it = o.begin(); it != o.end(); ++it)
        textes.insert(it.key(), it.value().toString());
}

bool Langue::anglais() { return enAnglais; }

QString tr_(const QString &francais) { return textes.value(francais, francais); }
QString tr_(const char *francais) { return tr_(QString::fromUtf8(francais)); }
