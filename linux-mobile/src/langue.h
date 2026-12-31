#pragma once
#include <QObject>
#include <QString>

/// Textes de l'appli : français, ou anglais si le système n'est pas en
/// français. La clé est le texte français ; la traduction est dans
/// traductions/en.json.
QString tr_(const char *francais);
QString tr_(const QString &francais);

namespace Langue {
void charger(const QString &code = {});
bool anglais();
}

class Traducteur : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;
    Q_INVOKABLE QString t(const QString &francais) const { return tr_(francais); }
};
