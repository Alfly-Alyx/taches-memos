#ifndef RUNNER_INSTANCE_UNIQUE_H_
#define RUNNER_INSTANCE_UNIQUE_H_

#include <windows.h>

#include <optional>
#include <string>
#include <vector>

// Une seule fenêtre de l'appli : deux fenêtres ouvertes sur la même base ne
// verraient pas les changements l'une de l'autre. Un second lancement (clic
// sur un rappel, « Ouvrir avec », raccourci) passe sa demande à la première
// fenêtre et s'arrête.

// Ce que la ligne de commande demande d'ouvrir.
struct Demande {
  std::wstring tache;                  // identifiant d'une tâche, ou vide
  std::vector<std::wstring> fichiers;  // chemins complets à importer
};

Demande LireLigneDeCommande();

// Vrai si une fenêtre déjà ouverte a pris la demande en charge.
bool ConfierALaPremiere(const Demande& demande);

// Désigne |fenetre| comme celle qui reçoit les demandes.
void Marquer(HWND fenetre);

// Demande contenue dans un message WM_COPYDATA, ou rien s'il est étranger.
std::optional<Demande> LireMessage(LPARAM lparam);

#endif  // RUNNER_INSTANCE_UNIQUE_H_
