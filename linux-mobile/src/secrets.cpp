#undef signals
#include <libsecret/secret.h>

#include "erreurs.h"
#include "langue.h"
#include "secrets.h"

namespace {
const SecretSchema kSchema = {
    "io.github.alfly_alyx.taches_memos", SECRET_SCHEMA_NONE,
    {{"cle", SECRET_SCHEMA_ATTRIBUTE_STRING}, {nullptr, SecretSchemaAttributeType(0)}},
    0, 0, 0, 0, 0, 0, 0, 0};

void controler(GError *e)
{
    if (!e)
        return;
    const QString m = QString::fromUtf8(e->message);
    g_error_free(e);
    throw Erreur(tr_("Trousseau de mots de passe du système indisponible : %1").arg(m));
}
}

QString Secrets::lire(const QString &cle)
{
    GError *e = nullptr;
    char *v = secret_password_lookup_sync(&kSchema, nullptr, &e, "cle", cle.toUtf8().constData(), nullptr);
    controler(e);
    const QString r = QString::fromUtf8(v);
    secret_password_free(v);
    return r;
}

void Secrets::ecrire(const QString &cle, const QString &valeur)
{
    GError *e = nullptr;
    if (valeur.isEmpty())
        secret_password_clear_sync(&kSchema, nullptr, &e, "cle", cle.toUtf8().constData(), nullptr);
    else
        secret_password_store_sync(&kSchema, SECRET_COLLECTION_DEFAULT, "Tâches et mémos",
                                   valeur.toUtf8().constData(), nullptr, &e, "cle",
                                   cle.toUtf8().constData(), nullptr);
    controler(e);
}
