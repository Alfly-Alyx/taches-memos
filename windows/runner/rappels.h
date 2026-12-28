#ifndef RUNNER_RAPPELS_H_
#define RUNNER_RAPPELS_H_

#include <string>
#include <vector>

// Rappels d'échéance sous Windows, équivalent de Rappels.kt (Android).
//
// Flutter calcule la liste des prochains rappels (reminder_scheduler.dart) et
// la confie ici ; elle est gardée dans %LOCALAPPDATA%\TachesMemos. Une seule
// tâche du Planificateur de Windows existe à la fois, pour le rappel suivant :
// rien ne tourne entre deux rappels, et l'appli peut être fermée. À l'heure
// dite, Windows lance « taches_memos.exe --rappels », qui affiche la
// notification sans ouvrir de fenêtre, prépare le rappel suivant et s'arrête.
//
// Les notifications programmées de Windows (ScheduledToastNotification) ne
// conviennent pas : elles sont perdues si le PC est éteint plus de 5 minutes
// à l'heure du rappel. Le Planificateur, lui, rattrape l'heure manquée.
namespace rappels {

inline constexpr wchar_t kOptionDeclencher[] = L"--rappels";
inline constexpr wchar_t kOptionRetirer[] = L"--retirer-rappels";

// Adresse ouverte en cliquant sur une notification : taches-memos:tache/<id>
inline constexpr wchar_t kLien[] = L"taches-memos:tache/";

// Remplace la liste (JSON, en UTF-8) ; retire les notifications des tâches
// absentes de |actives|. |nom| : nom de l'appli affiché par Windows.
void Programmer(const std::string& liste, const std::vector<std::string>& actives,
                const std::string& nom);

// Affiche les rappels arrivés à l'heure, puis prépare le suivant.
void Declencher();

// Désinstallation : retire la tâche planifiée, la liste et les clés du registre.
void Retirer();

// Les notifications de l'appli peuvent s'afficher.
bool Autorises();

// Ouvre la page « Notifications » des paramètres de Windows.
void OuvrirReglages();

// Identifiant de la tâche désignée par |lien|, vide si ce n'en est pas un.
std::wstring TacheDuLien(const std::wstring& lien);

}  // namespace rappels

#endif  // RUNNER_RAPPELS_H_
