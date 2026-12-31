#include "crypto.h"
#include "erreurs.h"
#include "langue.h"

#include <argon2.h>
#include <memory>
#include <openssl/evp.h>
#include <openssl/rand.h>

namespace {
constexpr int kNonce = 12;
constexpr int kCode = 16;
const QByteArray kMagie = QByteArrayLiteral("TM1");

using Contexte = std::unique_ptr<EVP_CIPHER_CTX, decltype(&EVP_CIPHER_CTX_free)>;

unsigned char *u(QByteArray &b) { return reinterpret_cast<unsigned char *>(b.data()); }
const unsigned char *u(const QByteArray &b)
{
    return reinterpret_cast<const unsigned char *>(b.constData());
}

void verifier(int ok)
{
    if (ok != 1)
        throw Erreur(tr_("Erreur de chiffrement."));
}
}

QByteArray octetsAleatoires(int n)
{
    QByteArray b(n, Qt::Uninitialized);
    verifier(RAND_bytes(u(b), n));
    return b;
}

ParametresCle ParametresCle::nouveaux()
{
    ParametresCle p;
    p.sel = octetsAleatoires(16);
    return p;
}

ParametresCle ParametresCle::depuisJson(const QJsonObject &j)
{
    ParametresCle p;
    p.sel = QByteArray::fromBase64(j[u"salt"].toString().toLatin1());
    p.memoireKio = j[u"memory_kib"].toInt();
    p.iterations = j[u"iterations"].toInt();
    p.parallelisme = j[u"parallelism"].toInt();
    // Bornes : un fichier abîmé ne doit pas épuiser la mémoire du téléphone.
    if (j[u"alg"].toString() != u"argon2id" || p.sel.size() < 8 || p.memoireKio < 8
        || p.memoireKio > 512 * 1024 || p.iterations < 1 || p.iterations > 100
        || p.parallelisme < 1 || p.parallelisme > 16)
        throw ErreurFichier(tr_("Paramètres de clé inconnus."));
    return p;
}

QJsonObject ParametresCle::versJson() const
{
    return {{"alg", "argon2id"},
            {"salt", QString::fromLatin1(sel.toBase64())},
            {"memory_kib", memoireKio},
            {"iterations", iterations},
            {"parallelism", parallelisme}};
}

Chiffreur Chiffreur::deriver(const QString &secret, const ParametresCle &p)
{
    const QByteArray s = secret.toUtf8();
    QByteArray cle(32, Qt::Uninitialized);
    const int r = argon2id_hash_raw(p.iterations, p.memoireKio, p.parallelisme, s.constData(),
                                    s.size(), p.sel.constData(), p.sel.size(), cle.data(),
                                    cle.size());
    if (r != ARGON2_OK)
        throw Erreur(tr_("Erreur de chiffrement."));
    return Chiffreur(cle);
}

QByteArray Chiffreur::chiffrer(const QByteArray &clair, const QString &chemin) const
{
    const QByteArray nonce = octetsAleatoires(kNonce);
    const QByteArray aad = chemin.toUtf8();
    QByteArray sortie(clair.size(), Qt::Uninitialized);
    QByteArray code(kCode, Qt::Uninitialized);
    Contexte c(EVP_CIPHER_CTX_new(), EVP_CIPHER_CTX_free);
    int n = 0;
    verifier(EVP_EncryptInit_ex(c.get(), EVP_aes_256_gcm(), nullptr, u(m_cle), u(nonce)));
    verifier(EVP_EncryptUpdate(c.get(), nullptr, &n, u(aad), int(aad.size())));
    if (!clair.isEmpty())
        verifier(EVP_EncryptUpdate(c.get(), u(sortie), &n, u(clair), int(clair.size())));
    unsigned char fin[16];
    verifier(EVP_EncryptFinal_ex(c.get(), fin, &n));
    verifier(EVP_CIPHER_CTX_ctrl(c.get(), EVP_CTRL_GCM_GET_TAG, kCode, code.data()));
    return kMagie + nonce + sortie + code;
}

QByteArray Chiffreur::dechiffrer(const QByteArray &d, const QString &chemin) const
{
    if (d.size() < kMagie.size() + kNonce + kCode || !d.startsWith(kMagie))
        throw ErreurFichier(tr_("Fichier non reconnu : %1").arg(chemin));
    const QByteArray nonce = d.mid(kMagie.size(), kNonce);
    QByteArray code = d.right(kCode);
    const QByteArray corps = d.mid(kMagie.size() + kNonce, d.size() - kMagie.size() - kNonce - kCode);
    const QByteArray aad = chemin.toUtf8();
    QByteArray clair(corps.size(), Qt::Uninitialized);
    Contexte c(EVP_CIPHER_CTX_new(), EVP_CIPHER_CTX_free);
    int n = 0;
    verifier(EVP_DecryptInit_ex(c.get(), EVP_aes_256_gcm(), nullptr, u(m_cle), u(nonce)));
    verifier(EVP_DecryptUpdate(c.get(), nullptr, &n, u(aad), int(aad.size())));
    if (!corps.isEmpty())
        verifier(EVP_DecryptUpdate(c.get(), u(clair), &n, u(corps), int(corps.size())));
    verifier(EVP_CIPHER_CTX_ctrl(c.get(), EVP_CTRL_GCM_SET_TAG, kCode, code.data()));
    unsigned char fin[16];
    if (EVP_DecryptFinal_ex(c.get(), fin, &n) != 1)
        throw ErreurFichier(
            tr_("Impossible de déchiffrer %1 : clé différente ou fichier altéré.").arg(chemin));
    return clair;
}
