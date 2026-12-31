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
constexpr const char *kCompte = "compte";

GCancellable *abandon()
{
    static GCancellable *c = g_cancellable_new();
    return c;
}

void controler(GError *e)
{
    if (!e)
        return;
    const QString m = QString::fromUtf8(e->message);
    g_error_free(e);
    throw Erreur(tr_("Trousseau de mots de passe du système indisponible : %1").arg(m));
}

char *chercher()
{
    GError *e = nullptr;
    char *v = secret_password_lookup_sync(&kSchema, abandon(), &e, "cle", kCompte, nullptr);
    controler(e);
    return v;
}

/// Demande au système d'ouvrir le trousseau s'il est verrouillé : Phosh ne
/// l'ouvre pas toujours avec la session. Rend faux s'il était déjà ouvert.
bool deverrouiller()
{
    GError *e = nullptr;
    SecretService *s = secret_service_get_sync(SECRET_SERVICE_NONE, abandon(), &e);
    controler(e);
    SecretCollection *c = secret_collection_for_alias_sync(s, SECRET_COLLECTION_DEFAULT,
                                                           SECRET_COLLECTION_NONE, abandon(), &e);
    int ouverts = 0;
    const bool verrouille = c && secret_collection_get_locked(c);
    if (verrouille) {
        GList *liste = g_list_append(nullptr, c);
        ouverts = secret_service_unlock_sync(s, liste, abandon(), nullptr, &e);
        g_list_free(liste);
    }
    g_clear_object(&c);
    g_object_unref(s);
    controler(e);
    if (verrouille && ouverts < 1)
        throw Erreur(tr_("Trousseau de mots de passe verrouillé : ouvrez-le pour synchroniser."));
    return verrouille;
}
}

QString Secrets::lire()
{
    char *v = chercher();
    if (!v && deverrouiller())
        v = chercher();
    const QString r = QString::fromUtf8(v);
    secret_password_free(v);
    return r;
}

void Secrets::ecrire(const QString &secrets)
{
    GError *e = nullptr;
    if (secrets.isEmpty())
        secret_password_clear_sync(&kSchema, abandon(), &e, "cle", kCompte, nullptr);
    else
        secret_password_store_sync(&kSchema, SECRET_COLLECTION_DEFAULT, "Tâches et mémos",
                                   secrets.toUtf8().constData(), abandon(), &e, "cle", kCompte, nullptr);
    controler(e);
}

void Secrets::abandonner() { g_cancellable_cancel(abandon()); }
