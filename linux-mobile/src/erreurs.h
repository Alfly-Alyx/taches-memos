#pragma once
#include <QString>
#include <exception>

/// Erreur au message lisible par l'utilisateur.
class Erreur : public std::exception {
public:
    explicit Erreur(QString message) : m_message(std::move(message)), m_utf8(m_message.toUtf8()) {}
    const QString &message() const { return m_message; }
    const char *what() const noexcept override { return m_utf8.constData(); }

private:
    QString m_message;
    QByteArray m_utf8;
};

/// Serveur injoignable, accès refusé… : la synchronisation s'arrête.
class ErreurStockage : public Erreur {
public:
    using Erreur::Erreur;
};

/// Fichier illisible : mauvaise clé, fichier altéré ou incohérent.
class ErreurFichier : public Erreur {
public:
    using Erreur::Erreur;
};

/// Enregistrement écrit par une version plus récente (colonne inconnue).
class ErreurVersion : public Erreur {
public:
    using Erreur::Erreur;
};
